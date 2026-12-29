import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/atlas.dart';
import '../../core/depot.dart';
import '../../core/imagery.dart';
import '../sat/photo_tiles.dart';

/// Una tesela de calles, comprimida. Las de ciudad pesan casi 1 MB: fuera del
/// hilo de la pantalla.
Future<Uint8List> zipTile(Uint8List b) async {
  if (b.length > 1 && b[0] == 0x1F && b[1] == 0x8B) return b;
  return b.length < 60000 ? _zip(b) : Isolate.run(() => _zip(b));
}

Uint8List _zip(Uint8List b) => Uint8List.fromList(gzip.encode(b));

/// Una zona guardada en el móvil para verla sin conexión.
class MapPack {
  const MapPack({
    required this.id,
    required this.name,
    required this.box,
    required this.detail,
    required this.total,
    required this.done,
    required this.bytes,
    required this.at,
    this.held = false,
  });

  final String id;
  final String name;
  final GeoBox box;
  final MapDetail detail;
  final int total;
  final int done;
  final int bytes;
  final DateTime at;

  /// La paró la persona: no sigue sola.
  final bool held;

  bool get complete => done >= total;

  MapPack copyWith({String? name, int? total, int? done, int? bytes, DateTime? at, bool? held}) => MapPack(
    held: held ?? this.held,
    id: id,
    name: name ?? this.name,
    box: box,
    detail: detail,
    total: total ?? this.total,
    done: done ?? this.done,
    bytes: bytes ?? this.bytes,
    at: at ?? this.at,
  );

  Map<String, Object> toJson() => {
    'id': id,
    'nombre': name,
    'caja': box.toJson(),
    'detalle': detail.name,
    'total': total,
    'hechas': done,
    'bytes': bytes,
    'fecha': at.millisecondsSinceEpoch,
    if (held) 'parada': true,
  };

  static MapPack fromJson(Map<String, dynamic> j) => MapPack(
    id: j['id'] as String,
    name: j['nombre'] as String,
    box: GeoBox.fromJson(j['caja']),
    detail: MapDetail.values.where((d) => d.name == j['detalle']).firstOrNull ?? MapDetail.high,
    total: j['total'] as int,
    done: j['hechas'] as int,
    bytes: j['bytes'] as int,
    at: DateTime.fromMillisecondsSinceEpoch(j['fecha'] as int),
    held: j['parada'] == true,
  );
}

/// Cómo va una descarga.
class MapDownload extends ChangeNotifier {
  MapDownload(this.packId, this.name, this.total);
  final String packId;
  final String name;
  final int total;
  int done = 0;
  int failed = 0;
  int bytes = 0;
  bool stopped = false;

  /// Por qué se paró sola, si se paró.
  String? problem;

  double get value => total == 0 ? 0 : done / total;

  void stop() {
    stopped = true;
    notifyListeners();
  }

  void _tick() => notifyListeners();
}

/// Las zonas descargadas. Cada una en su carpeta, con todas sus teselas en un
/// solo archivo: decenas de miles de archivos sueltos tardarían minutos en
/// borrarse.
///
/// - `zona.json`: nombre, caja y cuánto lleva.
/// - `datos.bin`: las teselas, una tras otra.
/// - `indice.bin`: 20 bytes por tesela (cuál es, dónde empieza, cuánto mide).
///   Se apunta después de guardar la tesela: si la app se cierra a medias, lo
///   apuntado siempre está entero y la descarga sigue donde iba.
class MapPacks extends ChangeNotifier {
  MapPacks({Future<Directory?> Function()? dir, TileFetch? fetch, this.now = DateTime.now})
    : _dirFn = dir ?? _defaultDir,
      fetch = fetch ?? TileCache.httpFetch;

  static MapPacks shared = MapPacks();

  final Future<Directory?> Function() _dirFn;
  final DateTime Function() now;
  TileFetch fetch;

  Future<Directory?>? _dir;
  Future<void>? _loading;
  final _open = <String, _PackFile>{};
  var _packs = <MapPack>[];

  /// La descarga en curso, si la hay.
  MapDownload? job;

  Depot? _depot;
  Future<MapPlan> Function(MapPack p)? _plan;
  Timer? _again;
  int _cuts = 0;
  int _seen = 0;
  bool _going = false;

  /// Por qué no sigue ahora la que está a medias.
  String? waits;

  /// Desde ahora, lo que se corta sigue solo: al volver la red, cada poco, o
  /// al abrir la app. [plan] rehace la lista de trozos de una zona a medias.
  void keepGoing(Depot depot, Future<MapPlan> Function(MapPack p) plan) {
    _depot = depot;
    _plan = plan;
    depot.onKick.add(() {
      _cuts = 0;
      unawaited(_next());
    });
    unawaited(load().then((_) => _next()));
  }

  Future<void> _next() async {
    final depot = _depot, plan = _plan;
    final p = _packs.where((p) => !p.complete && !p.held).firstOrNull;
    if (depot == null || plan == null || job != null || p == null || _going) return;
    _going = true;
    try {
      // Sin preguntar, solo con wifi.
      final net = await depot.platform.net?.call();
      final why = net == null || (net.online && net.free)
          ? null
          : net.online
          ? 'Espera al wifi para no gastar tus datos.'
          : 'Sin conexión. Sigue sola cuando vuelva.';
      if (why != waits) {
        waits = why;
        notifyListeners();
      }
      if (why != null) return;
      await download(await plan(p), name: p.name, resume: p);
    } on Object {
      _later();
    } finally {
      _going = false;
    }
  }

  /// Se ha cortado: otra vez en un rato, cada vez más espaciado.
  void _later() {
    if (_depot == null || _cuts > 12) return;
    _again?.cancel();
    _again = Timer(Duration(seconds: const [15, 30, 60, 120, 300][min(_cuts++, 4)]), () => unawaited(_next()));
  }

  List<MapPack> get packs => List.unmodifiable(_packs);
  int get bytes => _packs.fold(0, (a, p) => a + p.bytes);

  static Future<Directory?> _defaultDir() async {
    try {
      final d = Directory('${(await getApplicationSupportDirectory()).path}/mapas');
      await d.create(recursive: true);
      return d;
    } on Object {
      return null;
    }
  }

  Future<Directory?> get dir => _dir ??= _dirFn();

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final d = await dir;
    if (d == null || !await d.exists()) return;
    final found = <MapPack>[];
    await for (final e in d.list()) {
      if (e is! Directory) continue;
      try {
        final p = MapPack.fromJson(jsonDecode(await File('${e.path}/zona.json').readAsString()) as Map<String, dynamic>);
        final f = await _PackFile.open(e);
        _open[p.id] = f;
        found.add(p.copyWith(done: min(p.total, f.count), bytes: f.bytes));
      } on Object {
        // Carpeta a medio crear o dañada: no estorba a las demás.
      }
    }
    found.sort((a, b) => b.at.compareTo(a.at));
    _packs = found;
    notifyListeners();
  }

  /// La tesela guardada, o null.
  Future<Uint8List?> read(String layer, int z, int x, int y) async {
    await load();
    for (final f in _open.values) {
      final b = await f.read(layer, z, x, y);
      if (b != null) return b;
    }
    return null;
  }

  /// Si algún paquete guarda foto de detalle justo ahí.
  bool covers(GeoBox view) => _packs.any(
    (p) => p.box.west <= view.west && p.box.east >= view.east && p.box.south <= view.south && p.box.north >= view.north,
  );

  /// Baja [plan]. Con [resume], sigue una zona a medias. Una a la vez.
  Future<void> download(MapPlan plan, {required String name, MapPack? resume}) async {
    await load();
    final d = await dir;
    if (d == null || job != null || plan.jobs.isEmpty) return;
    final id = resume?.id ?? 'z${now().millisecondsSinceEpoch.toRadixString(36)}';
    final folder = Directory('${d.path}/$id');
    await folder.create(recursive: true);
    final file = _open[id] ??= await _PackFile.open(folder);
    final j = job = MapDownload(id, name, plan.jobs.length);
    var pack = MapPack(
      id: id,
      name: name,
      box: plan.box,
      detail: plan.detail,
      total: plan.jobs.length,
      done: 0,
      bytes: file.bytes,
      at: resume?.at ?? now(),
    );

    // Por servidor: cada uno con su cola y su número de peticiones a la vez.
    final queues = <String, Queue<TileJob>>{};
    for (final t in plan.jobs) {
      if (file.has(t.src.id, t.z, t.x, t.y)) {
        j.done++;
      } else {
        (queues[t.src.id] ??= Queue()).add(t);
      }
    }
    j.bytes = file.bytes;
    pack = pack.copyWith(done: j.done);
    await _put(folder, pack);

    final before = j.done;
    // Fallos seguidos por servidor: es él (o la red), no una tesela suelta.
    final streak = <String, int>{};
    final down = <String>{};
    var streetTiles = 0, streetBytes = 0;
    var told = DateTime.now(), kept = DateTime.now();
    Future<void> worker(Queue<TileJob> q) async {
      while (q.isNotEmpty && !j.stopped) {
        final t = q.removeFirst();
        final street = t.src.id == Streets.id;
        if (street && (streetTiles >= Streets.maxTiles || streetBytes >= Streets.maxBytes)) {
          await file.add(t.src.id, t.z, t.x, t.y, Uint8List(0)); // el tope del servicio
          j.done++;
          continue;
        }
        final other = t.src.fallback;
        // Cuatro seguidas sin contestar: a la reserva sin perder más tiempo.
        final tired = other != null && (streak['${t.src.id}!'] ?? 0) >= 4;
        var got = tired ? null : await _one(t.src, t, street, tries: other == null ? 3 : 2);
        if (other != null) {
          streak['${t.src.id}!'] = got == null ? (streak['${t.src.id}!'] ?? 0) + 1 : 0;
          got ??= await _one(other, t, street);
        }
        if (got == null) {
          j.failed++;
          if ((streak[t.src.id] = (streak[t.src.id] ?? 0) + 1) >= 24) {
            // Que un servidor no conteste no deja sin lo de los demás.
            j.failed += q.length;
            q.clear();
            down.add(t.src.label);
          }
        } else {
          streak[t.src.id] = 0;
          if (street) {
            streetTiles++;
            streetBytes += got.length;
          }
          try {
            await file.add(t.src.id, t.z, t.x, t.y, got);
          } on FileSystemException {
            j
              ..problem = 'No queda sitio en el móvil.'
              ..stopped = true;
            return;
          }
          j.done++;
          j.bytes = file.bytes;
        }
        final t0 = DateTime.now();
        if (t0.difference(told).inMilliseconds > 200) {
          told = t0;
          j._tick();
          _depot?.guest('Mapa «$name»', (j.value * 100).floor());
        }
        if (t0.difference(kept).inSeconds > 10) {
          kept = t0;
          await _put(folder, pack = pack.copyWith(done: j.done, bytes: file.bytes));
        }
      }
    }

    try {
      await Future.wait([
        for (final MapEntry(key: id, value: q) in queues.entries)
          for (var i = 0; i < (id == Streets.id ? Streets.parallel : 6); i++) worker(q),
      ]);
      await _put(folder, pack.copyWith(done: j.done, bytes: file.bytes, held: j.stopped && j.problem == null));
    } finally {
      if (j.failed > 0 && j.problem == null && !j.stopped) {
        final alone = _depot != null;
        j.problem = down.isEmpty
            ? 'Faltan ${j.failed} trozos: ${alone ? 'se vuelve a intentar sola.' : 'toca «Seguir» para volver a intentarlo.'}'
            : j.done == before || down.length == queues.length
            ? 'Se ha cortado la conexión. Lo bajado está guardado${alone ? ' y sigue sola con wifi.' : ': sigue cuando tengas red.'}'
            : 'El servidor de «${down.join(', ')}» no contesta ahora. Lo demás está guardado'
                  '${alone ? ' y lo que falta se pide solo más tarde.' : '.'}';
      }
      _depot?.guest(null);
      if (j.done > before) _cuts = 0;
      if (j.done < j.total && (j.problem != null || !j.stopped)) _later();
      job = null;
      last = j;
      j._tick();
      notifyListeners();
    }
  }

  /// La última descarga terminada, para contar cómo acabó.
  MapDownload? last;

  Future<Uint8List?> _one(TileSource src, TileJob t, bool street, {int tries = 3}) async {
    for (var attempt = 0; attempt < tries; attempt++) {
      try {
        final b = await fetch(src.url(t.z, t.x, t.y));
        if (street) return await zipTile(b);
        if (TileCache.looksLikeImage(b)) return b;
      } on TileError catch (e) {
        if (_seen++ < 12) print('DIAG TESELA ${t.src.id} z${t.z} $e ${e.status}'); // ignore: avoid_print
        if (e.status == 404) return Uint8List(0); // ahí no hay foto: apuntado, y no se vuelve a pedir
      } on Object catch (e) {
        if (_seen++ < 12) print('DIAG TESELA ${t.src.id} z${t.z} $e'); // ignore: avoid_print
        // Red: se reintenta.
      }
      await Future<void>.delayed(Duration(milliseconds: 400 * (attempt + 1)));
    }
    return null;
  }

  Future<void> _put(Directory folder, MapPack p) async {
    final tmp = File('${folder.path}/zona.json.tmp');
    await tmp.writeAsString(jsonEncode(p.toJson()), flush: true);
    await tmp.rename('${folder.path}/zona.json');
    final i = _packs.indexWhere((q) => q.id == p.id);
    _packs = i < 0 ? [p, ..._packs] : ([..._packs]..[i] = p);
    notifyListeners();
  }

  Future<void> rename(String id, String name) async {
    final d = await dir;
    final p = _packs.where((p) => p.id == id).firstOrNull;
    if (d != null && p != null && name.trim().isNotEmpty) {
      await _put(Directory('${d.path}/$id'), p.copyWith(name: name.trim()));
    }
  }

  Future<void> remove(String id) async {
    if (job?.packId == id) return;
    if (_packs.every((p) => p.id == id || p.complete)) _again?.cancel();
    _packs = [..._packs.where((p) => p.id != id)];
    notifyListeners();
    await _open.remove(id)?.close();
    final d = await dir;
    try {
      if (d != null) await Directory('${d.path}/$id').delete(recursive: true);
    } on FileSystemException {
      // Ya no estaba.
    }
  }
}

/// El archivo de teselas de una zona.
class _PackFile {
  _PackFile._(this._data, this._index, this._layers, this._layerFile, this._at, this._end);

  final RandomAccessFile _data;
  final RandomAccessFile _index;
  final List<String> _layers;
  final File _layerFile;
  final Map<int, (int, int)> _at;
  int _end;

  /// Un archivo abierto hace una cosa cada vez: se ponen en cola.
  Future<void> _turn = Future.value();
  bool _closed = false;

  int get count => _at.length;
  int get bytes => _end;

  static const _row = 20;

  static Future<_PackFile> open(Directory d) async {
    final layerFile = File('${d.path}/capas.json');
    final layers = await layerFile.exists() ? (jsonDecode(await layerFile.readAsString()) as List).cast<String>() : <String>[];
    // «append» deja leer y escribir sin borrar lo que hay.
    final data = await File('${d.path}/datos.bin').open(mode: FileMode.append);
    final index = await File('${d.path}/indice.bin').open(mode: FileMode.append);
    final size = await data.length();
    final rows = await index.length() ~/ _row;
    await index.setPosition(0);
    final raw = ByteData.sublistView(await index.read(rows * _row));
    final at = <int, (int, int)>{};
    var end = 0;
    for (var i = 0; i < rows; i++) {
      final o = i * _row;
      final off = raw.getInt64(o + 8), len = raw.getInt32(o + 16);
      if (off < 0 || len < 0 || off + len > size) break; // a partir de aquí no llegó a escribirse
      at[raw.getInt64(o)] = (off, len);
      end = max(end, off + len);
    }
    if (at.length != rows || await index.length() != rows * _row) await index.truncate(at.length * _row);
    if (size != end) await data.truncate(end);
    return _PackFile._(data, index, [...layers], layerFile, at, end);
  }

  static int _key(int layer, int z, int x, int y) => (layer << 47) | (z << 42) | (x << 21) | y;

  bool has(String layer, int z, int x, int y) {
    final l = _layers.indexOf(layer);
    return l >= 0 && _at.containsKey(_key(l, z, x, y));
  }

  Future<T> _queued<T>(Future<T> Function() f) {
    final done = Completer<T>();
    _turn = _turn.then((_) async {
      try {
        done.complete(await f());
      } on Object catch (e, s) {
        done.completeError(e, s);
      }
    });
    return done.future;
  }

  Future<Uint8List?> read(String layer, int z, int x, int y) async {
    final l = _layers.indexOf(layer);
    final hit = l < 0 ? null : _at[_key(l, z, x, y)];
    if (hit == null || hit.$2 == 0 || _closed) return null;
    return _queued(() async {
      if (_closed) return null;
      await _data.setPosition(hit.$1);
      final b = await _data.read(hit.$2);
      return b.length == hit.$2 ? b : null;
    });
  }

  Future<void> add(String layer, int z, int x, int y, Uint8List b) => _queued(() async {
    if (_closed) return;
    var l = _layers.indexOf(layer);
    if (l < 0) {
      l = _layers.length;
      _layers.add(layer);
      await _layerFile.writeAsString(jsonEncode(_layers), flush: true);
    }
    final off = _end;
    await _data.setPosition(off);
    await _data.writeFrom(b);
    final row = ByteData(_row)
      ..setInt64(0, _key(l, z, x, y))
      ..setInt64(8, off)
      ..setInt32(16, b.length);
    await _index.setPosition(_at.length * _row);
    await _index.writeFrom(row.buffer.asUint8List());
    _end = off + b.length;
    _at[_key(l, z, x, y)] = (off, b.length);
  });

  Future<void> close() async {
    _closed = true;
    await _turn;
    await _data.close();
    await _index.close();
  }
}
