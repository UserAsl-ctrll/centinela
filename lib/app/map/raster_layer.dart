import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../../core/imagery.dart';
import 'map_view.dart';
import 'offline_areas.dart';
import 'tile_cache.dart';

/// Teselas de una capa en imagen (satélite, topográfico) ya decodificadas,
/// listas para pintar. Las busca primero en las zonas descargadas, luego en la
/// caché y, con red, en el servidor (y quedan guardadas para otra vez).
class RasterTiles extends ChangeNotifier {
  RasterTiles(this.source, {OfflineAreas? areas, TileCache? cache})
    : areas = areas ?? OfflineAreas.shared,
      cache = cache ?? TileCache.shared;

  final TileSource source;
  final OfflineAreas areas;
  final TileCache cache;

  /// Las últimas usadas (LRU): ~300 teselas de 256 px son ~80 MB de memoria.
  static const _keep = 300;
  final _images = <int, ui.Image>{}; // en orden de uso: el primero, el más viejo
  final _loading = <int>{};
  final _failedAt = <int, DateTime>{};
  bool _disposed = false;

  static int _key(int z, int x, int y) => (z << 50) | (x << 25) | y;

  ui.Image? image(int z, int x, int y) {
    final k = _key(z, x, y);
    final img = _images.remove(k);
    if (img != null) _images[k] = img; // recién usada
    return img;
  }

  /// Pide la tesela si no está ni se está cargando. Al llegar, avisa.
  void request(int z, int x, int y) {
    final k = _key(z, x, y);
    if (_images.containsKey(k) || _loading.contains(k)) return;
    final failed = _failedAt[k];
    if (failed != null && DateTime.now().difference(failed) < const Duration(seconds: 30)) return;
    _loading.add(k);
    unawaited(_load(k, z, x, y));
  }

  Future<void> _load(int k, int z, int x, int y) async {
    try {
      final bytes = await areas.read(source.id, z, x, y) ?? await cache.tile(source, z, x, y);
      if (bytes == null || _disposed) throw const TileError('sin tesela');
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (_disposed) {
        frame.image.dispose();
        return;
      }
      _images[k] = frame.image;
      _failedAt.remove(k);
      while (_images.length > _keep) {
        _images.remove(_images.keys.first)!.dispose();
      }
      notifyListeners();
    } on Object {
      _failedAt[k] = DateTime.now();
    } finally {
      _loading.remove(k);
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

/// Pinta las teselas visibles de [tiles]. Mientras llega una, se ve la de un
/// zoom menor ampliada: nunca queda un hueco en blanco si ya se vio la zona.
///
/// En pantallas densas ([pixelRatio] ≥ 2) usa la tesela del zoom siguiente a
/// media escala, como Google Maps: letras a su tamaño y trazos nítidos.
void paintRaster(Canvas canvas, Size size, MapController cam, RasterTiles tiles, {double pixelRatio = 1}) {
  final src = tiles.source;
  final boost = pixelRatio >= 2 ? 1 : 0;
  final z = min((cam.zoom + boost).round(), src.maxZoom).clamp(0, 20);
  final n = 1 << z;
  final (left, top) = cam.toMercator(Offset.zero, size);
  final (right, bottom) = cam.toMercator(Offset(size.width, size.height), size);
  final x0 = max(0, (left * n).floor()), x1 = min(n - 1, (right * n).floor());
  final y0 = max(0, (top * n).floor()), y1 = min(n - 1, (bottom * n).floor());
  if ((x1 - x0 + 1) * (y1 - y0 + 1) > 120) return; // demasiado lejos para esta capa
  final side = cam.worldPx / n;
  final paint = Paint()..filterQuality = FilterQuality.medium;
  for (var ty = y0; ty <= y1; ty++) {
    for (var tx = x0; tx <= x1; tx++) {
      // Medio píxel de más por lado: sin rendijas entre teselas.
      final o = cam.toScreen(tx / n, ty / n, size);
      final dst = Rect.fromLTWH(o.dx - 0.5, o.dy - 0.5, side + 1, side + 1);
      final img = tiles.image(z, tx, ty);
      if (img != null) {
        canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), dst, paint);
        continue;
      }
      tiles.request(z, tx, ty);
      // La de un zoom menor que la contiene, recortada.
      for (var d = 1; d <= 6 && z - d >= 0; d++) {
        final parent = tiles.image(z - d, tx >> d, ty >> d);
        if (parent == null) continue;
        final part = parent.width / (1 << d);
        final sx = (tx - ((tx >> d) << d)) * part, sy = (ty - ((ty >> d) << d)) * part;
        canvas.drawImageRect(parent, Rect.fromLTWH(sx, sy, part, part), dst, paint);
        break;
      }
    }
  }
}
