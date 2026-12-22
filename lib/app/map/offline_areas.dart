import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/imagery.dart';
import 'tile_cache.dart';

/// Una zona guardada en el móvil para usar sus mapas sin conexión.
class OfflineArea {
  const OfflineArea({
    required this.id,
    required this.name,
    required this.west,
    required this.south,
    required this.east,
    required this.north,
    required this.layers,
    required this.tiles,
    required this.bytes,
    required this.date,
    this.complete = true,
  });

  final String id;
  final String name;
  final double west, south, east, north;

  /// Capa (id de la fuente) → zoom máximo guardado.
  final Map<String, int> layers;
  final int tiles;
  final int bytes;
  final DateTime date;

  /// False si se canceló o fallaron teselas: se ve lo que haya.
  final bool complete;

  bool contains(double lat, double lon) => lon >= west && lon <= east && lat >= south && lat <= north;

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'bbox': [west, south, east, north],
    'layers': layers,
    'tiles': tiles,
    'bytes': bytes,
    'date': date.toIso8601String(),
    'complete': complete,
  };

  static OfflineArea fromJson(Map<String, dynamic> j) {
    final b = (j['bbox'] as List).cast<num>();
    return OfflineArea(
      id: j['id'] as String,
      name: j['name'] as String,
      west: b[0].toDouble(),
      south: b[1].toDouble(),
      east: b[2].toDouble(),
      north: b[3].toDouble(),
      layers: (j['layers'] as Map).map((k, v) => MapEntry(k as String, (v as num).toInt())),
      tiles: (j['tiles'] as num).toInt(),
      bytes: (j['bytes'] as num).toInt(),
      date: DateTime.parse(j['date'] as String),
      complete: j['complete'] as bool? ?? true,
    );
  }
}

/// Cuentas de teselas XYZ (Web Mercator).
abstract final class TileMath {
  /// Desde este zoom se guardan las zonas: lo de más lejos son pocas teselas.
  static const minZoom = 6;

  static int x(double lon, int z) => ((lon + 180) / 360 * (1 << z)).floor().clamp(0, (1 << z) - 1);

  static int y(double lat, int z) {
    final r = lat.clamp(-WebMercator.maxLat, WebMercator.maxLat) * pi / 180;
    return ((1 - log(tan(r) + 1 / cos(r)) / pi) / 2 * (1 << z)).floor().clamp(0, (1 << z) - 1);
  }

  /// Las teselas que cubren la caja, del zoom [minZoom] al [maxZ].
  static Iterable<(int, int, int)> cover(double w, double s, double e, double n, int maxZ) sync* {
    for (var z = minZoom; z <= maxZ; z++) {
      for (var tx = x(w, z); tx <= x(e, z); tx++) {
        for (var ty = y(n, z); ty <= y(s, z); ty++) {
          yield (z, tx, ty);
        }
      }
    }
  }

  static int count(double w, double s, double e, double n, int maxZ) {
    var c = 0;
    for (var z = minZoom; z <= maxZ; z++) {
      c += (x(e, z) - x(w, z) + 1) * (y(s, z) - y(n, z) + 1);
    }
    return c;
  }
}

/// Cómo va una descarga.
class AreaJob extends ChangeNotifier {
  AreaJob(this.name, this.total);
  final String name;
  final int total;
  int done = 0;
  int failed = 0;
  int bytes = 0;
  bool cancelled = false;
  bool finished = false;

  void cancel() {
    cancelled = true;
    notifyListeners();
  }
}

/// Zonas descargadas: las teselas en una carpeta propia que nunca se recorta
/// (la caché normal sí), compartidas entre zonas que se solapan.
///
/// - `zonas/indice.json`: la lista de zonas.
/// - `zonas/<capa>/<z>/<x>/<y>`: cada tesela, tal cual la da el servidor.
class OfflineAreas extends ChangeNotifier {
  OfflineAreas({Future<Directory?> Function()? dir, TileFetch? fetch})
    : _dirFn = dir ?? _defaultDir,
      fetch = fetch ?? TileCache.httpFetch;

  static OfflineAreas shared = OfflineAreas();

  /// Una descarga como mucho de esta cantidad (≈1 GB de foto aérea).
  static const maxTiles = 80000;

  /// Peso medio de una tesela, medido en el IGN (JPEG de 256 px).
  static int averageBytes(String layer) => switch (layer) {
    'ign-mtn' => 17000,
    'osm' => 30000, // vectorial, guardada con gzip (medido en campo y en pueblo)
    _ => 12000,
  };

  /// Por qué no se puede descargar así (demasiado grande), o null.
  static String? tooBig(double west, double south, double east, double north, Map<TileSource, int> layers) {
    var total = 0;
    for (final MapEntry(key: src, value: z) in layers.entries) {
      final n = TileMath.count(west, south, east, north, z);
      total += n;
      final cap = src.maxDownloadTiles;
      // El límite en MB (si lo hay) se vigila al bajar: el peso real varía mucho.
      if (cap != null && n > cap) return 'Para «${src.label}», como mucho ${_fmt(cap)} teselas: acerca el mapa.';
    }
    return total > maxTiles ? 'La zona es demasiado grande: acerca el mapa.' : null;
  }

  static String _fmt(int n) => n >= 1000 ? '${n ~/ 1000}.${'${n % 1000}'.padLeft(3, '0')}' : '$n';

  final Future<Directory?> Function() _dirFn;
  TileFetch fetch;
  Future<Directory?>? _dir;
  Future<void>? _loading;
  var _areas = <OfflineArea>[];

  /// La descarga en curso, si hay.
  AreaJob? job;

  List<OfflineArea> get areas => List.unmodifiable(_areas);

  static Future<Directory?> _defaultDir() async {
    try {
      final d = Directory('${(await getApplicationSupportDirectory()).path}/zonas');
      await d.create(recursive: true);
      return d;
    } catch (_) {
      return null;
    }
  }

  Future<Directory?> get dir => _dir ??= _dirFn();

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final d = await dir;
    if (d == null) return;
    final f = File('${d.path}/indice.json');
    try {
      if (await f.exists()) {
        final list = jsonDecode(await f.readAsString()) as List;
        _areas = [for (final j in list) OfflineArea.fromJson(j as Map<String, dynamic>)];
        notifyListeners();
      }
    } on Object {
      // Índice dañado: las teselas siguen ahí, se verán al volver a descargar.
    }
  }

  Future<void> _save() async {
    final d = await dir;
    if (d == null) return;
    final tmp = File('${d.path}/indice.json.tmp');
    await tmp.writeAsString(jsonEncode([for (final a in _areas) a.toJson()]));
    await tmp.rename('${d.path}/indice.json');
  }

  /// Si alguna zona guarda [layer] en este punto.
  bool covers(String layer, double lat, double lon) =>
      _areas.any((a) => a.layers.containsKey(layer) && a.contains(lat, lon));

  String _path(String root, String layer, int z, int x, int y) => '$root/$layer/$z/$x/$y';

  /// La tesela guardada, o null.
  Future<Uint8List?> read(String layer, int z, int x, int y) async {
    final d = await dir;
    if (d == null) return null;
    final f = File(_path(d.path, layer, z, x, y));
    try {
      return await f.readAsBytes();
    } on FileSystemException {
      return null;
    }
  }

  /// Descarga las [layers] (fuente → zoom máximo) de la caja. Se puede seguir
  /// en [job]. Las teselas que ya están no se bajan otra vez.
  Future<OfflineArea> download({
    required String name,
    required double west,
    required double south,
    required double east,
    required double north,
    required Map<TileSource, int> layers,
    DateTime Function() now = DateTime.now,
  }) async {
    await load();
    final d = await dir;
    if (d == null) throw const FileSystemException('No hay sitio para guardar mapas en este móvil.');
    final total = layers.entries.fold(0, (n, l) => n + TileMath.count(west, south, east, north, l.value));
    if (tooBig(west, south, east, north, layers) case final why?) throw FormatException(why);
    final perSource = <String, int>{}; // bytes bajados por fuente, para su límite
    final j = job = AreaJob(name, total);
    notifyListeners();

    final work = <(TileSource, int, int, int)>[
      for (final l in layers.entries)
        for (final (z, x, y) in TileMath.cover(west, south, east, north, l.value)) (l.key, z, x, y),
    ];
    var next = 0;
    var lastNotice = DateTime.now();
    Future<void> worker() async {
      while (!j.cancelled && next < work.length) {
        final (src, z, x, y) = work[next++];
        final f = File(_path(d.path, src.id, z, x, y));
        try {
          if (await f.exists()) {
            j.bytes += await f.length();
          } else {
            Uint8List? b;
            final cap = src.maxDownloadBytes;
            for (var attempt = 0; attempt < 3 && b == null; attempt++) {
              if (cap != null && (perSource[src.id] ?? 0) >= cap) break; // límite del servicio
              try {
                final got = await fetch(src.url(z, x, y));
                // Las vectoriales se guardan comprimidas: un tercio menos.
                if (TileCache.looksValid(src, got)) b = src.vector && got.isNotEmpty && got[0] != 0x1F ? _gzip(got) : got;
              } on TileError catch (e) {
                if (e.status == 404) break; // fuera de la cobertura: no es un fallo
              } on Object {
                await Future<void>.delayed(Duration(milliseconds: 300 * (attempt + 1)));
              }
            }
            if (b == null) {
              j.failed++;
            } else {
              await f.parent.create(recursive: true);
              await f.writeAsBytes(b, flush: false);
              j.bytes += b.length;
              perSource[src.id] = (perSource[src.id] ?? 0) + b.length;
            }
          }
        } on Object {
          j.failed++;
        }
        j.done++;
        if (DateTime.now().difference(lastNotice).inMilliseconds > 150 || j.done == total) {
          lastNotice = DateTime.now();
          j.notifyListeners();
        }
      }
    }

    // Pocas a la vez: es un servicio público y gratuito.
    final parallel = layers.keys.map((s) => s.parallel).reduce(min);
    await Future.wait([for (var i = 0; i < parallel; i++) worker()]);
    final area = OfflineArea(
      id: '${now().millisecondsSinceEpoch}',
      name: name,
      west: west,
      south: south,
      east: east,
      north: north,
      layers: {for (final l in layers.entries) l.key.id: l.value},
      tiles: j.done - j.failed,
      bytes: j.bytes,
      date: now(),
      complete: !j.cancelled && j.failed == 0,
    );
    if (area.tiles > 0) {
      _areas = [..._areas, area];
      await _save();
    }
    j
      ..finished = true
      ..notifyListeners();
    job = null;
    notifyListeners();
    return area;
  }

  /// Borra la zona y sus teselas, menos las que use otra zona.
  Future<void> remove(OfflineArea area) async {
    _areas = [
      for (final a in _areas)
        if (a.id != area.id) a,
    ];
    await _save();
    notifyListeners();
    final d = await dir;
    if (d == null) return;
    for (final MapEntry(key: layer, value: maxZ) in area.layers.entries) {
      final others = [
        for (final a in _areas)
          if (a.layers.containsKey(layer)) a,
      ];
      for (final (z, x, y) in TileMath.cover(area.west, area.south, area.east, area.north, maxZ)) {
        final shared = others.any(
          (o) =>
              z <= o.layers[layer]! &&
              x >= TileMath.x(o.west, z) &&
              x <= TileMath.x(o.east, z) &&
              y >= TileMath.y(o.north, z) &&
              y <= TileMath.y(o.south, z),
        );
        if (shared) continue;
        try {
          await File(_path(d.path, layer, z, x, y)).delete();
        } on FileSystemException {
          // Ya no estaba.
        }
      }
    }
  }
}

Uint8List _gzip(Uint8List b) => Uint8List.fromList(gzip.encode(b));
