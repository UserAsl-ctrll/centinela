import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/atlas.dart';
import '../../core/imagery.dart';
import '../sat/photo_tiles.dart';
import 'map_packs.dart';
import 'street_tile.dart';

/// Las fuentes de foto aérea que van en la app.
abstract final class AerialAsset {
  static Future<AerialBook>? _book;
  static Future<AerialBook> load() =>
      _book ??= rootBundle.loadString('assets/mapa/fuentes.json').then(AerialBook.parse);
}

/// Lo que se ha visto del mapa, aparte de la caché del satélite: así mirar el
/// mapa no echa fuera las fotos del vigía, ni al revés.
abstract final class MapCache {
  static TileCache shared = TileCache(dir: _dir, maxBytes: 300 << 20);

  static Future<Directory?> _dir() async {
    try {
      final d = Directory('${(await getApplicationCacheDirectory()).path}/mapa');
      await d.create(recursive: true);
      return d;
    } on Object {
      return null;
    }
  }
}

/// El plan de una zona ya empezada, con las fuentes de hoy.
Future<MapPlan> planOf(MapPack p) async {
  if (StreetTiles.source.template.isEmpty) await StreetTiles.resolve(MapCache.shared);
  final s = StreetTiles.source;
  // Sin las calles faltaría parte y se daría por entera: se espera a la red.
  if (s.template.isEmpty) throw const TileError('sin red');
  return MapPlan(await AerialAsset.load(), p.box, p.detail, streets: s);
}

int tileKey(int z, int x, int y) => (z << 42) | (x << 21) | y;

/// Fotos del mapa ya decodificadas. Se buscan en las zonas descargadas, luego
/// en lo ya visto y, con red, en el servidor.
class TileImages extends ChangeNotifier {
  TileImages({MapPacks? packs, TileCache? cache}) : packs = packs ?? MapPacks.shared, cache = cache ?? MapCache.shared;

  final MapPacks packs;
  final TileCache cache;

  /// Memoria para fotos: unas cuatro pantallas.
  static const maxBytes = 110 << 20;
  static const _parallel = 8;

  final _images = <(String, int), ui.Image>{}; // en orden de uso
  int _bytes = 0;
  final _loading = <(String, int)>{};
  final _failedAt = <(String, int), DateTime>{};
  final _wanted = <(String, int), TileJob>{};
  bool _disposed = false;

  /// Fuentes que ahora no contestan (para decirlo en el mapa).
  final failing = <String>{};

  /// Al empezar a pintar: lo que se pidió para otra vista ya no corre prisa.
  void begin() => _wanted.clear();

  ui.Image? get(TileSource src, int z, int x, int y) {
    final k = (src.id, tileKey(z, x, y));
    final img = _images.remove(k);
    if (img != null) _images[k] = img;
    return img;
  }

  void want(TileSource src, int z, int x, int y) {
    final k = (src.id, tileKey(z, x, y));
    if (_images.containsKey(k) || _loading.contains(k)) return;
    final f = _failedAt[k];
    if (f != null && DateTime.now().difference(f) < const Duration(seconds: 20)) return;
    _wanted[k] = (src: src, z: z, x: x, y: y);
    scheduleMicrotask(_pump);
  }

  void _pump() {
    while (!_disposed && _loading.length < _parallel && _wanted.isNotEmpty) {
      final k = _wanted.keys.first;
      final t = _wanted.remove(k)!;
      _loading.add(k);
      unawaited(_load(k, t));
    }
  }

  Future<void> _load((String, int) k, TileJob t) async {
    try {
      final b = await packs.read(t.src.id, t.z, t.x, t.y) ?? await _seen(t);
      if (b == null || b.isEmpty) throw const TileError('sin tesela');
      final codec = await ui.instantiateImageCodec(b);
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (_disposed) return frame.image.dispose();
      _images[k] = frame.image;
      _bytes += frame.image.width * frame.image.height * 4;
      while (_bytes > maxBytes && _images.length > 1) {
        final old = _images.remove(_images.keys.first)!;
        _bytes -= old.width * old.height * 4;
        old.dispose();
      }
      _failedAt.remove(k);
      failing.remove(t.src.id);
    } on Object catch (e) {
      _failedAt[k] = DateTime.now();
      if (e is! TileError || e.status != 404) failing.add(t.src.id);
    } finally {
      _loading.remove(k);
      if (!_disposed) {
        notifyListeners();
        _pump();
      }
    }
  }

  /// De la caché o del servidor; si no contesta, del de reserva.
  Future<Uint8List?> _seen(TileJob t) async {
    final other = t.src.fallback;
    try {
      return await cache.tile(t.src, t.z, t.x, t.y);
    } on Object catch (e) {
      if (other == null || (e is TileError && e.status == 404)) rethrow;
      return cache.tile(other, t.z, t.x, t.y);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final i in _images.values) {
      i.dispose();
    }
    _images.clear();
    super.dispose();
  }
}

/// Calles, nombres y sitios, ya leídos.
class StreetTiles extends ChangeNotifier {
  StreetTiles({MapPacks? packs, TileCache? cache}) : packs = packs ?? MapPacks.shared, cache = cache ?? MapCache.shared;

  final MapPacks packs;
  final TileCache cache;

  /// Con la versión del planeta sin averiguar solo hay lo guardado.
  static TileSource source = Streets.source('');

  static const _keep = 60;
  final _tiles = <int, StreetTile>{};
  final _loading = <int, Future<StreetTile?>>{};
  final _failedAt = <int, DateTime>{};
  bool _disposed = false;

  StreetTile? get(int z, int x, int y) {
    final k = tileKey(z, x, y);
    final t = _tiles.remove(k);
    if (t != null) _tiles[k] = t;
    return t;
  }

  void want(int z, int x, int y) => unawaited(load(z, x, y));

  Future<StreetTile?> load(int z, int x, int y) {
    final k = tileKey(z, x, y);
    if (_tiles[k] case final t?) return Future.value(t);
    final f = _failedAt[k];
    if (f != null && DateTime.now().difference(f) < const Duration(seconds: 20)) return Future.value();
    return _loading[k] ??= _load(k, z, x, y).whenComplete(() {
      _loading.remove(k);
    });
  }

  Future<StreetTile?> _load(int k, int z, int x, int y) async {
    try {
      var b = await packs.read(Streets.id, z, x, y);
      if (b == null) {
        if (source.template.isEmpty) await resolve(cache);
        if (source.template.isEmpty) throw const TileError('sin red');
        b = await _stored(z, x, y);
      }
      final bytes = b;
      // Las de ciudad son grandes: fuera del hilo de la pantalla.
      final t = bytes.length < 12000 ? StreetTile.read(bytes, z, x, y) : await _away(bytes, z, x, y);
      if (_disposed) return t;
      _tiles[k] = t;
      while (_tiles.length > _keep) {
        _tiles.remove(_tiles.keys.first);
      }
      notifyListeners();
      return t;
    } on Object {
      _failedAt[k] = DateTime.now();
      return null;
    }
  }

  static Future<StreetTile> _away(Uint8List b, int z, int x, int y) => Isolate.run(() => StreetTile.read(b, z, x, y));

  Future<Uint8List> _stored(int z, int x, int y) async {
    final key = source.cacheKey(z, x, y);
    final hit = await cache.read(key, ttl: source.cacheFor);
    if (hit != null) return hit;
    try {
      final b = await zipTile(await cache.fetch(source.url(z, x, y)));
      unawaited(cache.write(key, b));
      return b;
    } on Object {
      final old = await cache.read(key, stale: true);
      if (old != null) return old;
      rethrow;
    }
  }

  /// Averigua la versión del planeta que se sirve hoy. Sin red, la última conocida.
  static Future<void> resolve(TileCache cache) async {
    const key = 'calles/tilejson';
    try {
      var b = await cache.read(key, ttl: const Duration(days: 3));
      if (b == null) {
        try {
          b = await cache.fetch(Streets.tileJson);
          unawaited(cache.write(key, b));
        } on Object {
          b = await cache.read(key, stale: true);
        }
      }
      final t = b == null ? null : Streets.templateOf(utf8.decode(b, allowMalformed: true));
      if (t != null) source = Streets.source(t);
    } on Object {
      // Se queda como estaba.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _tiles.clear();
    super.dispose();
  }
}
