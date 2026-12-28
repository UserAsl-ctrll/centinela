/// Lector de archivos ZIM (el formato de Kiwix: Wikipedia, manuales, guías… sin conexión).
///
/// Lee directamente del archivo, sin cargarlo entero: un ZIM puede pesar varios GB. Formato:
/// https://wiki.openzim.org/wiki/ZIM_file_format. Soporta el esquema de espacios de nombres
/// nuevo (libzim 7+, todo el contenido en "C") y el antiguo ("A" artículos, "I" imágenes…), y
/// clusters sin comprimir, xz y zstd (Dart puro, paquete `archive`).
///
/// La búsqueda es por título (como la de Kiwix sin índice de texto): [ZimTitleIndex].
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' as hashing;

import 'plants.dart' show fold;

/// De dónde se leen los bytes: un archivo, o memoria en los tests.
abstract interface class ZimSource {
  int get length;
  Future<Uint8List> read(int offset, int length);
  Future<void> close();
}

class FileZimSource implements ZimSource {
  FileZimSource._(this._file, this.length);
  final RandomAccessFile _file;
  @override
  final int length;

  /// Las lecturas van en cola: un RandomAccessFile no admite dos a la vez.
  Future<void> _queue = Future.value();

  static Future<FileZimSource> open(String path) async {
    final f = await File(path).open();
    return FileZimSource._(f, await f.length());
  }

  @override
  Future<Uint8List> read(int offset, int length) {
    final done = _queue.then((_) async {
      await _file.setPosition(offset);
      return _file.read(length);
    });
    _queue = done.then((_) {}, onError: (_) {});
    return done;
  }

  @override
  Future<void> close() => _queue.then((_) => _file.close());
}

class MemoryZimSource implements ZimSource {
  MemoryZimSource(this.bytes);
  final Uint8List bytes;
  @override
  int get length => bytes.length;
  @override
  Future<Uint8List> read(int offset, int length) async =>
      Uint8List.sublistView(bytes, offset, (offset + length).clamp(0, bytes.length));
  @override
  Future<void> close() async {}
}

class ZimFormatException implements Exception {
  ZimFormatException(this.message);
  final String message;
  @override
  String toString() => 'ZIM no válido: $message';
}

/// Una entrada del directorio: un artículo, una imagen, una redirección…
class ZimEntry {
  ZimEntry({
    required this.index,
    required this.namespace,
    required this.path,
    required this.title,
    this.mime,
    this.cluster = -1,
    this.blob = -1,
    this.redirect = -1,
  });

  /// Posición en la lista de rutas (orden de espacio de nombres + ruta).
  final int index;
  final String namespace;
  final String path;
  final String title;

  /// null en redirecciones.
  final String? mime;
  final int cluster;
  final int blob;

  /// Índice de la entrada destino, o -1.
  final int redirect;

  bool get isRedirect => redirect >= 0;
  @override
  String toString() => '$namespace/$path';
}

class ZimArchive {
  ZimArchive._(this._src, this._header, this.mimes);

  final ZimSource _src;
  final _Header _header;
  final List<String> mimes;

  int get entryCount => _header.entryCount;

  /// libzim 7+: todo el contenido en "C", metadatos en "M". Antes: "A", "I", "-", "M"…
  bool get newNamespaceScheme => _header.minor >= 1;

  /// Espacio de nombres de los artículos.
  String get articleNamespace => newNamespaceScheme ? 'C' : 'A';

  static Future<ZimArchive> open(ZimSource src) async {
    if (src.length < 80) throw ZimFormatException('más pequeño que la cabecera');
    final h = _Header.parse(await src.read(0, 80));
    if (h.magic != 72173914) throw ZimFormatException('no es un archivo ZIM');
    if (h.major != 5 && h.major != 6) throw ZimFormatException('versión ${h.major} no soportada');
    for (final pos in [h.pathPtrPos, h.clusterPtrPos, h.mimeListPos]) {
      if (pos <= 0 || pos >= src.length) throw ZimFormatException('puntero fuera del archivo');
    }
    // Lista de tipos MIME: cadenas terminadas en 0 hasta una vacía.
    final raw = await src.read(h.mimeListPos, (h.pathPtrPos - h.mimeListPos).clamp(1, 8192));
    final mimes = <String>[];
    var start = 0;
    for (var i = 0; i < raw.length; i++) {
      if (raw[i] != 0) continue;
      if (i == start) break;
      mimes.add(utf8.decode(raw.sublist(start, i)));
      start = i + 1;
    }
    return ZimArchive._(src, h, mimes);
  }

  static Future<ZimArchive> openFile(String path) async => open(await FileZimSource.open(path));

  /// Comprueba la suma MD5 que todo ZIM lleva al final (los 16 bytes en
  /// `checksumPos` son el MD5 de todo lo anterior). Lee el archivo entero, en
  /// un isolate aparte: tras una descarga o una copia, dice si llegó intacto.
  static Future<bool> verifyFile(String path) => Isolate.run(() async {
    final f = await File(path).open();
    try {
      final length = await f.length();
      if (length < 80) return false;
      final h = _Header.parse(await f.read(80));
      if (h.magic != 72173914 || h.checksumPos <= 0 || h.checksumPos + 16 > length) return false;
      await f.setPosition(h.checksumPos);
      final expected = await f.read(16);
      final sink = _DigestSink();
      final md5 = hashing.md5.startChunkedConversion(sink);
      await f.setPosition(0);
      var left = h.checksumPos;
      while (left > 0) {
        final chunk = await f.read(left < 1 << 20 ? left : 1 << 20);
        if (chunk.isEmpty) return false;
        md5.add(chunk);
        left -= chunk.length;
      }
      md5.close();
      final got = sink.value!.bytes;
      for (var i = 0; i < 16; i++) {
        if (got[i] != expected[i]) return false;
      }
      return true;
    } finally {
      await f.close();
    }
  });

  Future<void> close() => _src.close();

  // ---------------------------------------------------------------- directorio

  Future<int> _u64(int pos) async => ByteData.sublistView(await _src.read(pos, 8)).getUint64(0, Endian.little);

  Future<ZimEntry> entryAt(int index) async {
    if (index < 0 || index >= entryCount) throw RangeError.range(index, 0, entryCount - 1);
    final pos = await _u64(_header.pathPtrPos + 8 * index);
    // Una entrada mide 16 bytes + ruta + título: se lee un trozo y, si no basta, más.
    for (var size = 512; ; size *= 4) {
      final b = await _src.read(pos, size);
      final e = _parseEntry(index, b);
      if (e != null) return e;
      if (pos + size >= _src.length) throw ZimFormatException('entrada $index cortada');
    }
  }

  ZimEntry? _parseEntry(int index, Uint8List b) {
    if (b.length < 16) return null;
    final d = ByteData.sublistView(b);
    final mime = d.getUint16(0, Endian.little);
    final ns = String.fromCharCode(b[3]);
    final redirect = mime == 0xffff;
    var p = redirect ? 12 : 16;
    if (b.length <= p) return null;
    final pathEnd = b.indexOf(0, p);
    if (pathEnd < 0) return null;
    final titleEnd = b.indexOf(0, pathEnd + 1);
    if (titleEnd < 0) return null;
    final path = utf8.decode(b.sublist(p, pathEnd), allowMalformed: true);
    final title = utf8.decode(b.sublist(pathEnd + 1, titleEnd), allowMalformed: true);
    return ZimEntry(
      index: index,
      namespace: ns,
      path: path,
      title: title.isEmpty ? path : title,
      mime: redirect || mime >= mimes.length ? null : mimes[mime],
      cluster: redirect ? -1 : d.getUint32(8, Endian.little),
      blob: redirect ? -1 : d.getUint32(12, Endian.little),
      redirect: redirect ? d.getUint32(8, Endian.little) : -1,
    );
  }

  /// Muchas entradas de una vez, leyendo el directorio por bloques en orden (para el índice de
  /// títulos: 70 000 lecturas sueltas tardarían ~20 s en un móvil; así, uno o dos).
  Future<List<ZimEntry>> entriesAt(List<int> indexes) async {
    if (indexes.isEmpty) return const [];
    final ptrs = ByteData.sublistView(await _src.read(_header.pathPtrPos, 8 * entryCount));
    final pos = [for (final i in indexes) ptrs.getUint64(8 * i, Endian.little)];
    final order = List.generate(indexes.length, (k) => k)..sort((a, b) => pos[a].compareTo(pos[b]));
    final out = List<ZimEntry?>.filled(indexes.length, null);
    const window = 1 << 20;
    Uint8List? buf;
    var bufStart = 0;
    for (final k in order) {
      final p = pos[k];
      ZimEntry? e;
      if (buf != null && p >= bufStart && p < bufStart + buf.length) {
        e = _parseEntry(indexes[k], Uint8List.sublistView(buf, p - bufStart));
      }
      if (e == null) {
        bufStart = p;
        buf = await _src.read(p, window);
        e = _parseEntry(indexes[k], buf) ?? await entryAt(indexes[k]);
      }
      out[k] = e;
    }
    return out.cast<ZimEntry>();
  }

  /// Busca por espacio de nombres y ruta (búsqueda binaria: la lista va ordenada así).
  Future<ZimEntry?> find(String namespace, String path) async {
    final key = '$namespace/$path';
    var lo = 0, hi = entryCount - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final e = await entryAt(mid);
      final c = _cmp('${e.namespace}/${e.path}', key);
      if (c == 0) return e;
      if (c < 0) {
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return null;
  }

  /// Sigue las redirecciones (como mucho 10, por si hay un bucle).
  Future<ZimEntry> resolve(ZimEntry e) async {
    for (var i = 0; e.isRedirect && i < 10; i++) {
      e = await entryAt(e.redirect);
    }
    return e;
  }

  /// Página de inicio, ya resuelta.
  Future<ZimEntry?> mainEntry() async {
    if (_header.mainPage != 0xffffffff && _header.mainPage < entryCount) {
      return resolve(await entryAt(_header.mainPage));
    }
    final w = await find('W', 'mainPage');
    return w == null ? null : resolve(w);
  }

  /// Metadato del libro ("Title", "Description", "Language"…).
  Future<String?> metadata(String key) async {
    final e = await find('M', key);
    if (e == null || e.isRedirect) return null;
    return utf8.decode(await content(e), allowMalformed: true);
  }

  Future<Uint8List?> metadataBytes(String key) async {
    final e = await find('M', key);
    return e == null || e.isRedirect ? null : content(e);
  }

  // ---------------------------------------------------------------- contenido

  final _clusters = <int, Future<_Cluster>>{};
  final _order = <int>[];

  /// Bytes de una entrada (siguiendo redirecciones).
  Future<Uint8List> content(ZimEntry e) async {
    e = await resolve(e);
    if (e.cluster < 0) throw ZimFormatException('$e no tiene contenido');
    final c = await _cluster(e.cluster);
    return c.blob(e.blob);
  }

  /// Dónde está el contenido dentro del archivo, si va sin comprimir (los
  /// vídeos y las fotos): se puede leer a trozos sin cargarlo entero. Null si
  /// va comprimido.
  Future<({int offset, int length})?> raw(ZimEntry e) async {
    e = await resolve(e);
    if (e.cluster < 0 || e.cluster >= _header.clusterCount) return null;
    final start = await _u64(_header.clusterPtrPos + 8 * e.cluster);
    final info = (await _src.read(start, 1))[0];
    if ((info & 0x0f) > 1) return null;
    final size = (info & 0x10) != 0 ? 8 : 4;
    final at = ByteData.sublistView(await _src.read(start + 1 + e.blob * size, size * 2));
    int ptr(int i) => size == 8 ? at.getUint64(i * 8, Endian.little) : at.getUint32(i * 4, Endian.little);
    return (offset: start + 1 + ptr(0), length: ptr(1) - ptr(0));
  }

  /// Un trozo del archivo tal cual ([raw] dice cuál).
  Future<Uint8List> slice(int offset, int length) => _src.read(offset, length);

  Future<_Cluster> _cluster(int n) {
    final hit = _clusters[n];
    if (hit != null) {
      _order
        ..remove(n)
        ..add(n);
      return hit;
    }
    final f = _loadCluster(n);
    _clusters[n] = f;
    _order.add(n);
    // Los clusters descomprimidos pesan ~1-2 MB: se guardan los últimos 6.
    while (_order.length > 6) {
      _clusters.remove(_order.removeAt(0));
    }
    f.catchError((Object _) {
      _clusters.remove(n);
      _order.remove(n);
      return _Cluster(Uint8List(0), 4);
    });
    return f;
  }

  Future<_Cluster> _loadCluster(int n) async {
    if (n >= _header.clusterCount) throw ZimFormatException('cluster $n fuera de rango');
    final start = await _u64(_header.clusterPtrPos + 8 * n);
    final end = n + 1 < _header.clusterCount
        ? await _u64(_header.clusterPtrPos + 8 * (n + 1))
        : (_header.checksumPos > start ? _header.checksumPos : _src.length);
    if (start >= end || end > _src.length) throw ZimFormatException('cluster $n fuera del archivo');
    final raw = await _src.read(start, end - start);
    final info = raw[0];
    final body = Uint8List.sublistView(raw, 1);
    final data = await decompress(info & 0x0f, body);
    return _Cluster(data, (info & 0x10) != 0 ? 8 : 4);
  }

  /// Descomprime un cluster; los grandes, fuera del hilo de la interfaz.
  static Future<Uint8List> decompress(int kind, Uint8List body) async {
    if (kind == 0 || kind == 1) return body;
    if (kind != 4 && kind != 5) throw ZimFormatException('compresión $kind no soportada');
    if (body.length < 32 * 1024) return _decompress(kind, body);
    return Isolate.run(() => _decompress(kind, body));
  }

  static Uint8List _decompress(int kind, Uint8List body) =>
      kind == 5 ? ZstdDecoder().decodeBytes(body) : Uint8List.fromList(XZDecoder().decodeBytes(body));

  // ---------------------------------------------------------------- títulos

  /// Índices (en la lista de rutas) de los artículos ordenados por título: los de
  /// "X/listing/titleOrdered/v1" (solo artículos de verdad) o, en ZIM antiguos, la lista de
  /// títulos de la cabecera filtrada a los artículos.
  Future<List<int>> articleIndexes() async {
    final v1 = await find('X', 'listing/titleOrdered/v1');
    if (v1 != null) {
      final b = await content(v1);
      final d = ByteData.sublistView(b);
      return [for (var i = 0; i + 4 <= b.length; i += 4) d.getUint32(i, Endian.little)];
    }
    final pos = _header.titlePtrPos;
    if (pos <= 0 || pos + 4 * entryCount > _src.length) return const [];
    final b = await _src.read(pos, 4 * entryCount);
    final d = ByteData.sublistView(b);
    final all = [for (var i = 0; i < entryCount; i++) d.getUint32(4 * i, Endian.little)];
    return [
      for (final e in await entriesAt(all))
        if (e.namespace == articleNamespace && (e.isRedirect || (e.mime?.startsWith('text/html') ?? false))) e.index,
    ];
  }
}

/// Títulos de un libro en memoria, para buscar sin tildes y en cualquier parte del título.
/// Se construye una vez por libro (en un isolate): un ZIM médico tiene ~70 000 artículos.
class ZimTitleIndex {
  ZimTitleIndex(this.titles, this.paths, this.redirects);

  final List<String> titles;
  final List<String> paths;

  /// true si la entrada es una redirección (otro nombre del mismo artículo).
  final List<bool> redirects;
  late final List<String> _folded = [for (final t in titles) fold(t)];

  int get length => titles.length;

  static Future<ZimTitleIndex> build(ZimArchive zim) async {
    final entries = await zim.entriesAt(await zim.articleIndexes());
    return ZimTitleIndex(
      [for (final e in entries) e.title],
      [for (final e in entries) e.path],
      [for (final e in entries) e.isRedirect],
    );
  }

  /// Lo mismo, leyendo el archivo en un isolate aparte (no bloquea la interfaz).
  static Future<ZimTitleIndex> buildFromFile(String path) => Isolate.run(() async {
    final zim = await ZimArchive.openFile(path);
    try {
      return await build(zim);
    } finally {
      await zim.close();
    }
  });

  /// Primero los que empiezan así, luego los que tienen una palabra que empieza así y luego
  /// los que lo contienen. Las redirecciones, después de los artículos con el mismo rango.
  List<({String title, String path})> search(String query, {int limit = 60}) {
    final words = fold(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return const [];
    final buckets = List.generate(6, (_) => <int>[]);
    for (var i = 0; i < length; i++) {
      final t = _folded[i];
      if (!words.every(t.contains)) continue;
      final rank = t.startsWith(words.first)
          ? 0
          : words.every((w) => t.contains(' $w') || t.startsWith(w))
          ? 1
          : 2;
      buckets[rank * 2 + (redirects[i] ? 1 : 0)].add(i);
    }
    final seen = <String>{};
    final out = <({String title, String path})>[];
    for (final b in buckets) {
      b.sort((x, y) => titles[x].length.compareTo(titles[y].length));
      for (final i in b) {
        if (seen.add(titles[i])) out.add((title: titles[i], path: paths[i]));
        if (out.length >= limit) return out;
      }
    }
    return out;
  }
}

class _DigestSink implements Sink<hashing.Digest> {
  hashing.Digest? value;
  @override
  void add(hashing.Digest data) => value = data;
  @override
  void close() {}
}

class _Header {
  _Header.parse(Uint8List b)
    : magic = _d(b).getUint32(0, Endian.little),
      major = _d(b).getUint16(4, Endian.little),
      minor = _d(b).getUint16(6, Endian.little),
      entryCount = _d(b).getUint32(24, Endian.little),
      clusterCount = _d(b).getUint32(28, Endian.little),
      pathPtrPos = _d(b).getUint64(32, Endian.little),
      titlePtrPos = _d(b).getUint64(40, Endian.little),
      clusterPtrPos = _d(b).getUint64(48, Endian.little),
      mimeListPos = _d(b).getUint64(56, Endian.little),
      mainPage = _d(b).getUint32(64, Endian.little),
      checksumPos = _d(b).getUint64(72, Endian.little);

  static ByteData _d(Uint8List b) => ByteData.sublistView(b);

  final int magic, major, minor, entryCount, clusterCount;
  final int pathPtrPos, titlePtrPos, clusterPtrPos, mimeListPos, mainPage, checksumPos;
}

class _Cluster {
  _Cluster(this.data, this.offsetSize);
  final Uint8List data;
  final int offsetSize;

  Uint8List blob(int n) {
    final d = ByteData.sublistView(data);
    int off(int i) => offsetSize == 8 ? d.getUint64(i * 8, Endian.little) : d.getUint32(i * 4, Endian.little);
    final count = off(0) ~/ offsetSize - 1;
    if (n < 0 || n >= count) throw ZimFormatException('blob $n fuera del cluster');
    final a = off(n), b = off(n + 1);
    if (a > b || b > data.length) throw ZimFormatException('blob $n con desplazamiento no válido');
    return Uint8List.sublistView(data, a, b);
  }
}

/// Orden de libzim: bytes UTF-8.
int _cmp(String a, String b) {
  final x = utf8.encode(a), y = utf8.encode(b);
  final n = x.length < y.length ? x.length : y.length;
  for (var i = 0; i < n; i++) {
    if (x[i] != y[i]) return x[i] - y[i];
  }
  return x.length - y.length;
}
