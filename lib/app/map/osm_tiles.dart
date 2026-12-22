import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../../core/imagery.dart';
import 'mvt.dart';
import 'offline_areas.dart';
import 'tile_cache.dart';
import 'world_map.dart';

typedef MvtDecode = Future<MapTile> Function(Uint8List bytes, int z, int x, int y);

/// El mapa mundial de OpenStreetMap: teselas vectoriales que se cargan al
/// mirar (zonas descargadas → caché → red) y se pintan como un paquete más.
/// Se queda en memoria solo lo último visto.
class OsmTiles extends ChangeNotifier {
  OsmTiles({OfflineAreas? areas, TileCache? cache, MvtDecode? decode})
    : areas = areas ?? OfflineAreas.shared,
      cache = cache ?? TileCache.shared,
      _decode = decode ?? _decodeAway;

  final OfflineAreas areas;
  final TileCache cache;
  final MvtDecode _decode;

  /// Unas 160 teselas decodificadas: lo de una pantalla y sus vecinas, ~40 MB.
  static const _keep = 160;
  final _tiles = <int, MapTile>{}; // en orden de uso
  final _loading = <int>{};
  final _failedAt = <int, DateTime>{};
  bool _disposed = false;
  bool _notifyQueued = false;

  late final WorldMap map = _OsmMap(this);

  static int _key(int z, int x, int y) => (z << 50) | (x << 25) | y;

  /// La tesela si ya está en memoria (sin pedirla).
  MapTile? peek(int z, int x, int y) {
    final k = _key(z, x, y);
    final t = _tiles.remove(k);
    if (t != null) _tiles[k] = t;
    return t;
  }

  /// La tesela, o null mientras llega (y se pide).
  MapTile? tile(int z, int x, int y) {
    final t = peek(z, x, y);
    if (t == null) request(z, x, y);
    return t;
  }

  void request(int z, int x, int y) {
    final k = _key(z, x, y);
    if (_disposed || _tiles.containsKey(k) || _loading.contains(k)) return;
    final failed = _failedAt[k];
    if (failed != null && DateTime.now().difference(failed) < const Duration(seconds: 30)) return;
    _loading.add(k);
    unawaited(_load(k, z, x, y));
  }

  Future<void> _load(int k, int z, int x, int y) async {
    try {
      final src = Osm.source;
      final bytes = await areas.read(src.id, z, x, y) ?? await cache.tile(src, z, x, y);
      if (bytes == null || _disposed) throw const TileError('sin tesela');
      final t = await _decode(bytes, z, x, y);
      if (_disposed) return;
      _tiles[k] = t;
      _failedAt.remove(k);
      while (_tiles.length > _keep) {
        _tiles.remove(_tiles.keys.first);
      }
      _queueNotify();
    } on Object {
      _failedAt[k] = DateTime.now();
    } finally {
      _loading.remove(k);
    }
  }

  /// Varias teselas que llegan juntas: un solo repintado.
  void _queueNotify() {
    if (_notifyQueued) return;
    _notifyQueued = true;
    scheduleMicrotask(() {
      _notifyQueued = false;
      if (!_disposed) notifyListeners();
    });
  }

  /// Las grandes (ciudades), fuera del hilo de la pantalla para no dar tirones.
  static Future<MapTile> _decodeAway(Uint8List bytes, int z, int x, int y) => bytes.length < 16000
      ? Future.value(Mvt.toMapTile(bytes, z, x, y))
      : Isolate.run(() => Mvt.toMapTile(bytes, z, x, y));

  /// Lee la versión vigente del planeta (cambia cada semana) y la recuerda
  /// unos días. Sin red, se queda la última conocida.
  static Future<void> resolve(TileCache cache) async {
    const key = 'osm/tilejson';
    try {
      var bytes = await cache.read(key, ttl: const Duration(days: 3));
      if (bytes == null) {
        try {
          bytes = await cache.fetch(Osm.tileJson);
          await cache.write(key, bytes);
        } on Object {
          bytes = await cache.read(key, stale: true);
        }
      }
      if (bytes == null) return;
      final t = Osm.templateFrom(utf8.decode(bytes, allowMalformed: true));
      if (t != null && t != Osm.source.template) Osm.source = Osm.base.withTemplate(t);
    } on Object {
      // Se queda la plantilla de respaldo.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _tiles.clear();
    super.dispose();
  }
}

/// Un nivel de zoom del mapa mundial: pide sus teselas al mirarlas.
class _LiveTileset extends MapTileset {
  _LiveTileset(int z, this.owner) : super(z, z, Mvt.extent, _kinds, const {});
  final OsmTiles owner;

  static const _kinds = {
    MapKind.land,
    MapKind.lake,
    MapKind.stream,
    ...MapKind.cover,
    MapKind.military,
    MapKind.road,
    MapKind.minor,
    MapKind.track,
    MapKind.path,
    MapKind.rail,
    MapKind.border,
    MapKind.building,
    MapKind.cliff,
    MapKind.place,
    MapKind.peak,
    ...MapKind.emergency,
    MapKind.water,
    MapKind.shelter,
  };

  @override
  bool get nonZero => true;

  @override
  MapTile? tile(int x, int y) => owner.tile(tileZ, x, y);
}

class _OsmMap extends WorldMap {
  _OsmMap(OsmTiles owner) : super([for (var z = 0; z <= Osm.base.maxZoom; z++) _LiveTileset(z, owner)]);

  @override
  (MapTileset, MapTile)? standIn(MapTileset set, int x, int y) {
    final owner = (set as _LiveTileset).owner;
    for (var dz = 1; dz <= 6 && dz <= set.tileZ; dz++) {
      final z = set.tileZ - dz;
      final t = owner.peek(z, x >> dz, y >> dz);
      if (t != null) return (tilesets[z], t);
    }
    return null;
  }
}
