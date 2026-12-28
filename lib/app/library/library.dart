import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/zim.dart';
import 'share.dart';
import 'zim_server.dart';

/// Un libro del catálogo de Saber (`assets/saber/biblioteca.json`).
class CatalogBook {
  const CatalogBook({
    required this.id,
    required this.title,
    required this.about,
    required this.topic,
    required this.lang,
    required this.mb,
    this.flavour,
    this.url,
  });

  /// Nombre del libro en Kiwix (y del archivo en el móvil: `<id>.zim`).
  final String id;
  final String title, about, topic, lang;

  /// Tamaño orientativo; el real lo da el servidor al descargar.
  final int mb;

  /// Variante en Kiwix ("nopic", "maxi"…), si el libro tiene varias.
  final String? flavour;

  /// Descarga directa; si falta, se busca la edición más reciente en el catálogo de Kiwix.
  final Uri? url;

  /// Ignora las entradas incompletas: un catálogo con campos nuevos sigue valiendo.
  static List<CatalogBook> parse(String json) {
    final out = <CatalogBook>[];
    for (final e in (jsonDecode(json) as Map)['books'] as List) {
      try {
        final m = (e as Map).cast<String, Object?>();
        final url = m['url'] == null ? null : Uri.parse(m['url']! as String);
        if (url != null && url.scheme != 'https') continue;
        out.add(
          CatalogBook(
            id: m['id']! as String,
            title: m['title']! as String,
            about: m['about']! as String,
            topic: m['topic']! as String,
            lang: m['lang']! as String,
            mb: (m['mb']! as num).toInt(),
            flavour: m['flavour'] as String?,
            url: url,
          ),
        );
      } on Object {
        continue;
      }
    }
    return out;
  }
}

/// Un libro guardado en el móvil.
class InstalledBook {
  const InstalledBook({
    required this.id,
    required this.file,
    required this.bytes,
    required this.title,
    this.description,
    this.language,
  });

  final String id;
  final File file;
  final int bytes;
  final String title;
  final String? description, language;
}

/// Una descarga en marcha o detenida (lo bajado sigue en `<id>.zim.part`).
class BookDownload {
  BookDownload(this.book);
  final CatalogBook book;
  int received = 0;
  int? total;
  String? error;
  bool running = true;
  bool checking = false;
  bool _cancel = false;

  double? get progress => total == null || total == 0 ? null : (received / total!).clamp(0, 1);
}

/// Los libros ZIM de Saber: los que hay en el móvil, las descargas y el servidor local
/// con el que el lector los abre. Todo vive en la carpeta de la app, en `biblioteca/`.
class BookLibrary extends ChangeNotifier {
  BookLibrary({Future<Directory> Function()? directory, HttpClient Function()? client, Uri? kiwix})
    : _directory = directory ?? _defaultDirectory,
      _client = client ?? HttpClient.new,
      _kiwix = kiwix ?? kiwixCatalog;

  /// Catálogo OPDS oficial de Kiwix.
  static final kiwixCatalog = Uri.parse('https://library.kiwix.org/catalog/v2/entries');

  final Future<Directory> Function() _directory;
  final HttpClient Function() _client;
  final Uri _kiwix;

  var _books = <InstalledBook>[];
  final _downloads = <String, BookDownload>{};
  final _indexes = <String, Future<ZimTitleIndex>>{};
  Future<void>? _loading;
  Future<ZimServer>? _server;

  List<InstalledBook> get books => List.unmodifiable(_books);
  BookDownload? download(String id) => _downloads[id];
  Iterable<BookDownload> get downloads => _downloads.values;
  InstalledBook? installed(String id) => _books.where((b) => b.id == id).firstOrNull;

  static Future<Directory> _defaultDirectory() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/biblioteca').create(recursive: true);

  /// Carga los libros guardados (una vez). Un archivo dañado se ignora.
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final dir = await _directory();
      final found = <InstalledBook>[];
      for (final f in dir.listSync().whereType<File>().where((f) => f.path.endsWith('.zim'))) {
        final book = await _describe(f);
        if (book != null) found.add(book);
      }
      final parts = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.zim.part'));
      for (final p in parts) {
        final id = _idOf(p.path.substring(0, p.path.length - 5));
        _downloads.putIfAbsent(id, () => _stopped(id, p.lengthSync()));
      }
      _books = found..sort(_byTitle);
      notifyListeners();
    } on Object {
      // Sin carpeta disponible (p. ej. en tests): sin libros.
    }
  }

  /// Descarga a medias de una sesión anterior: se ofrece "Reanudar".
  BookDownload _stopped(String id, int received) =>
      BookDownload(CatalogBook(id: id, title: id, about: '', topic: '', lang: '', mb: 0))
        ..received = received
        ..running = false;

  static int _byTitle(InstalledBook a, InstalledBook b) => a.title.toLowerCase().compareTo(b.title.toLowerCase());
  static String _idOf(String path) => path.split(Platform.pathSeparator).last.replaceAll(RegExp(r'\.zim$'), '');

  static Future<InstalledBook?> _describe(File f) async {
    try {
      final zim = await ZimArchive.openFile(f.path);
      try {
        final id = _idOf(f.path);
        final title = (await zim.metadata('Title'))?.trim();
        return InstalledBook(
          id: id,
          file: f,
          bytes: f.lengthSync(),
          title: title == null || title.isEmpty ? id : title,
          description: (await zim.metadata('Description'))?.trim(),
          language: await zim.metadata('Language'),
        );
      } finally {
        await zim.close();
      }
    } on Object {
      return null;
    }
  }

  // ------------------------------------------------------------------ lector
  /// Servidor local del lector (se arranca la primera vez).
  Future<ZimServer> server() => _server ??= ZimServer.start((id) async {
    final b = installed(id);
    return b == null ? null : ZimArchive.openFile(b.file.path);
  });

  /// Índice de títulos para buscar en un libro (se construye una vez, en otro isolate).
  Future<ZimTitleIndex> index(InstalledBook b) {
    final f = _indexes[b.id] ??= ZimTitleIndex.buildFromFile(b.file.path);
    f.then<void>((_) {}, onError: (Object _) => _indexes.remove(b.id)); // si falla, se reintenta luego
    return f;
  }

  @override
  void dispose() {
    for (final d in _downloads.values) {
      d._cancel = true;
    }
    _server?.then((s) => s.close());
    super.dispose();
  }

  // -------------------------------------------------------------- descargas
  /// Descarga (o reanuda) un libro. No lanza: el error queda en [BookDownload.error].
  Future<void> fetch(CatalogBook book) async {
    if (_downloads[book.id]?.running ?? false) return;
    final d = _downloads[book.id] = BookDownload(book);
    notifyListeners();
    final client = _client()..connectionTimeout = const Duration(seconds: 20);
    try {
      final dir = await _directory();
      final part = File('${dir.path}/${book.id}.zim.part');
      d.received = await part.exists() ? await part.length() : 0;
      final urls = book.url != null ? [book.url!] : await _resolveKiwix(client, book);
      Object? last;
      for (final url in urls) {
        try {
          await _fetchTo(client, url, part, d);
          last = null;
          break;
        } on _Cancelled {
          rethrow;
        } on Object catch (e) {
          last = e;
        }
      }
      if (last != null) throw last;
      d.checking = true;
      notifyListeners();
      if (await _describe(part) == null) {
        await part.delete();
        throw const FormatException('El archivo descargado no es un libro válido. Vuelve a intentarlo.');
      }
      // La suma MD5 del propio ZIM: si algo llegó cambiado (un corte, poca
      // memoria, alguien en medio de la wifi), se descarta.
      if (!await ZimArchive.verifyFile(part.path)) {
        await part.delete();
        throw const FormatException('El libro llegó dañado y se ha descartado. Vuelve a descargarlo.');
      }
      final file = File('${dir.path}/${book.id}.zim');
      await forgetFile(book.id);
      await part.rename(file.path);
      final installed = await _describe(file);
      if (installed == null) {
        await file.delete();
        throw const FormatException('El archivo descargado no es un libro válido. Vuelve a intentarlo.');
      }
      _books = [..._books.where((b) => b.id != book.id), installed]..sort(_byTitle);
      _downloads.remove(book.id);
    } on _Cancelled {
      d.running = false;
    } on Object catch (e) {
      d
        ..running = false
        ..checking = false
        ..error = _message(e);
    } finally {
      client.close(force: true);
    }
    notifyListeners();
  }

  /// Detiene la descarga; lo bajado se queda para reanudar.
  void cancel(String id) => _downloads[id]?._cancel = true;

  /// Borra lo descargado a medias.
  Future<void> discard(String id) async {
    final d = _downloads.remove(id);
    if (d != null) d._cancel = true;
    notifyListeners();
    final part = File('${(await _directory()).path}/$id.zim.part');
    if (await part.exists()) await part.delete();
  }

  static String _message(Object e) => switch (e) {
    FormatException(:final message) => message,
    SocketException() || HandshakeException() => 'Sin conexión. Lo bajado se guarda: reanúdalo cuando tengas internet.',
    TimeoutException() => 'La descarga se ha cortado. Lo bajado se guarda: reanúdalo.',
    FileSystemException() => 'No queda espacio en el móvil o no se pudo escribir.',
    _ => 'No se pudo descargar: $e',
  };

  /// Dirección de la edición más reciente en el catálogo de Kiwix (y su réplica principal).
  Future<List<Uri>> _resolveKiwix(HttpClient client, CatalogBook book) async {
    final query = _kiwix.replace(queryParameters: {'name': book.id, 'count': '20'});
    final res = await follow(client, query);
    if (res.statusCode != 200) {
      await res.drain<void>();
      throw FormatException('El catálogo de Kiwix respondió ${res.statusCode}.');
    }
    final xml = await utf8.decodeStream(res.timeout(const Duration(seconds: 30)));
    final url = kiwixDownloadUrl(xml, book.flavour);
    if (url == null) throw const FormatException('Este libro ya no está en el catálogo de Kiwix.');
    return [url, if (url.host == 'lb.download.kiwix.org') url.replace(host: 'mirror.download.kiwix.org')];
  }

  /// Del Atom de Kiwix, el enlace .zim de la variante pedida (sin el ".meta4" de Metalink).
  @visibleForTesting
  static Uri? kiwixDownloadUrl(String xml, String? flavour) {
    for (final m in RegExp(r'<entry>([\s\S]*?)</entry>').allMatches(xml)) {
      final e = m[1]!;
      final f = RegExp(r'<flavour>([^<]*)</flavour>').firstMatch(e)?[1] ?? '';
      if (flavour != null && f != flavour) continue;
      final link = RegExp(r'<link\b[^>]*type="application/x-zim"[^>]*>').firstMatch(e)?[0];
      final href = link == null ? null : RegExp(r'href="([^"]+)"').firstMatch(link)?[1];
      if (href == null) continue;
      final url = Uri.parse(href.replaceAll('&amp;', '&').replaceFirst(RegExp(r'\.meta4$'), ''));
      if (url.scheme == 'https') return url;
    }
    return null;
  }

  /// GET siguiendo las redirecciones a mano, para que el "Range" llegue a la réplica final.
  static Future<HttpClientResponse> follow(HttpClient client, Uri url, {int from = 0}) async {
    for (var i = 0; i < 6; i++) {
      // Sin cifrar solo dentro de la red local (libros de otro móvil del grupo).
      if (url.scheme != 'https' && !(url.scheme == 'http' && BookShare.isLanHost(url.host))) {
        throw const FormatException('El servidor no ofrece una conexión segura.');
      }
      final req = await client.getUrl(url)
        ..followRedirects = false;
      if (from > 0) req.headers.set(HttpHeaders.rangeHeader, 'bytes=$from-');
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (!res.isRedirect) return res;
      final to = res.headers.value(HttpHeaders.locationHeader);
      await res.drain<void>();
      if (to == null) break;
      url = url.resolve(to);
    }
    throw const FormatException('El servidor redirige demasiadas veces.');
  }

  Future<void> _fetchTo(HttpClient client, Uri url, File part, BookDownload d) async {
    var from = await part.exists() ? await part.length() : 0;
    final res = await follow(client, url, from: from);
    if (res.statusCode == HttpStatus.requestedRangeNotSatisfiable && from > 0) {
      await res.drain<void>(); // ya estaba entero
      return;
    }
    if (res.statusCode == HttpStatus.ok) {
      from = 0; // el servidor no sabe reanudar: se empieza de cero
    } else if (res.statusCode != HttpStatus.partialContent) {
      await res.drain<void>();
      throw FormatException('El servidor respondió ${res.statusCode}.');
    }
    d
      ..received = from
      ..total = res.contentLength >= 0 ? from + res.contentLength : null;
    notifyListeners();
    final sink = part.openWrite(mode: from == 0 ? FileMode.write : FileMode.append);
    var shown = DateTime.now();
    try {
      await for (final chunk in res.timeout(const Duration(seconds: 60))) {
        if (d._cancel) throw _Cancelled();
        sink.add(chunk);
        d.received += chunk.length;
        if (DateTime.now().difference(shown).inMilliseconds > 250) {
          shown = DateTime.now();
          notifyListeners();
        }
      }
    } finally {
      await sink.close();
    }
    if (d.total != null && d.received != d.total) {
      throw TimeoutException('incompleto');
    }
  }

  // --------------------------------------------------- importar y borrar
  /// Copia un .zim elegido por el usuario (de otro móvil, de un pendrive…).
  Future<InstalledBook> import(String path) async {
    final src = File(path);
    final ok = await _describe(src);
    if (ok == null) throw const FormatException('Ese archivo no es un libro ZIM.');
    final dir = await _directory();
    final id = _idOf(path).replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    final file = File('${dir.path}/$id.zim');
    if (src.absolute.path != file.absolute.path) {
      await forgetFile(id);
      final tmp = File('${file.path}.tmp');
      await src.copy(tmp.path);
      await tmp.rename(file.path);
    }
    final book = (await _describe(file))!;
    _books = [..._books.where((b) => b.id != id), book]..sort(_byTitle);
    notifyListeners();
    return book;
  }

  Future<void> remove(InstalledBook b) async {
    _books = [..._books.where((x) => x.id != b.id)];
    notifyListeners();
    await forgetFile(b.id);
    if (await b.file.exists()) await b.file.delete();
  }

  /// Suelta el archivo de un libro (lector e índice) antes de sustituirlo o borrarlo.
  Future<void> forgetFile(String id) async {
    _indexes.remove(id);
    final s = await _server;
    await s?.forget(id);
  }
}

class _Cancelled implements Exception {}

/// Para la interfaz: "1,2 GB", "640 MB".
String fmtSize(int bytes) => bytes >= 1000 << 20
    ? '${(bytes / (1 << 30)).toStringAsFixed(1).replaceAll('.', ',')} GB'
    : '${(bytes / (1 << 20)).ceil()} MB';
