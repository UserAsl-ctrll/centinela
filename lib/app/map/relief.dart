import 'dart:isolate';
import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../core/geo.dart';
import '../../core/terrain.dart';

/// Relieve sombreado (como el de OsmAnd u Organic Maps) a partir de la rejilla
/// de alturas del paquete: luz del noroeste a 45°, que es como se lee un mapa
/// topográfico. Es una imagen semitransparente, ya en Mercator, que se pinta
/// sobre la vegetación y debajo de curvas y caminos.
class ReliefImage {
  ReliefImage(this.image, this.grid);
  final ui.Image image;
  final ElevationGrid grid;

  /// Lado máximo de la imagen: 1.600 px son ~16 MB a lo sumo y de sobra para
  /// celdas de 90 m en paquetes de hasta 2° de lado.
  static const maxSide = 1600;

  // Una por rejilla y tema: la comparten todos los mapas abiertos.
  static final _cache = <(ElevationGrid, bool), Future<ReliefImage>>{};
  static final _done = <(ElevationGrid, bool), ReliefImage>{};

  /// La imagen ya calculada, o null si aún no está.
  static ReliefImage? cached(ElevationGrid g, {required bool dark}) => _done[(g, dark)];

  /// La calcula (una sola vez) y la guarda.
  static Future<ReliefImage> obtain(ElevationGrid g, {required bool dark}) =>
      _cache.putIfAbsent((g, dark), () => build(g, dark: dark).then((r) => _done[(g, dark)] = r));

  /// Calcula la imagen fuera del hilo de la interfaz.
  static Future<ReliefImage> build(ElevationGrid g, {required bool dark}) async {
    final (pixels, w, h) = await Isolate.run(() => shade(g, dark: dark));
    final img = await _decode(pixels, w, h);
    return ReliefImage(img, g);
  }

  static Future<ui.Image> _decode(Uint8List px, int w, int h) {
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(px, w, h, ui.PixelFormat.rgba8888, done.complete);
    return done.future;
  }

  /// Píxeles RGBA del sombreado: negro translúcido en las laderas en sombra,
  /// blanco tenue en las que dan a la luz, nada en el llano.
  static (Uint8List, int, int) shade(ElevationGrid g, {required bool dark}) {
    final cols = g.cols, rows = g.rows;
    // Alturas suavizadas (media 3×3): en terreno suave el metro entero de la
    // rejilla haría escalones.
    final hf = Float32List(cols * rows);
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        var sum = 0;
        for (var dr = -1; dr <= 1; dr++) {
          for (var dc = -1; dc <= 1; dc++) {
            sum += g.heightAt(c + dc, r + dr);
          }
        }
        hf[r * cols + c] = sum / 9;
      }
    }
    double hAt(int c, int r) => hf[r.clamp(0, rows - 1) * cols + c.clamp(0, cols - 1)];
    // Pendiente por celda, en metros, con el relieve algo exagerado para que se lea.
    const z = 1.6;
    final midLat = (g.north + g.south) / 2;
    final dx = g.cellLon * 111320 * cos(midLat * pi / 180), dy = g.cellLat * 110540;
    // Luz: acimut 315° (noroeste), 45° de altura. x al este, y al norte.
    const lx = -0.5, ly = 0.5, lz = 0.70710678;
    final hs = Float32List(cols * rows);
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final gx = (hAt(c + 1, r) - hAt(c - 1, r)) * z / (2 * dx);
        final gy = (hAt(c, r - 1) - hAt(c, r + 1)) * z / (2 * dy);
        final len = sqrt(gx * gx + gy * gy + 1);
        hs[r * cols + c] = max(0, (-gx * lx - gy * ly + lz) / len);
      }
    }
    double hsAt(double fx, double fy) {
      final x0 = fx.floor().clamp(0, cols - 1), y0 = fy.floor().clamp(0, rows - 1);
      final x1 = min(x0 + 1, cols - 1), y1 = min(y0 + 1, rows - 1);
      final tx = (fx - x0).clamp(0.0, 1.0), ty = (fy - y0).clamp(0.0, 1.0);
      final a = hs[y0 * cols + x0], b = hs[y0 * cols + x1], c = hs[y1 * cols + x0], d = hs[y1 * cols + x1];
      return (a * (1 - tx) + b * tx) * (1 - ty) + (c * (1 - tx) + d * tx) * ty;
    }

    // El doble de píxeles que celdas, interpolados: sin escalones al acercar.
    final scale = min(2.0, maxSide / max(cols, rows));
    final w = (cols * scale).round(), h = (rows * scale).round();
    final (_, yN) = Geo.toMercator(GeoPoint(g.north, g.west));
    final (_, yS) = Geo.toMercator(GeoPoint(g.south, g.west));
    final px = Uint8List(w * h * 4);
    final darkMax = dark ? 0.6 : 0.34, lightMax = dark ? 0.06 : 0.12;
    for (var j = 0; j < h; j++) {
      // Fila de la imagen → latitud (la imagen va en Mercator) → fila de la rejilla.
      final lat = Geo.fromMercator(0.5, yN + (j + 0.5) / h * (yS - yN)).lat;
      final fy = (g.north - lat) / g.cellLat - 0.5;
      for (var i = 0; i < w; i++) {
        final d = hsAt((i + 0.5) / w * cols - 0.5, fy) - lz;
        final o = (j * w + i) * 4;
        if (d < 0) {
          px[o + 3] = (min(1.0, -d / lz * 1.6) * darkMax * 255).round();
        } else {
          // Color premultiplicado (lo que espera decodeImageFromPixels): blanco = alfa.
          final a = (min(1.0, d / (1 - lz)) * lightMax * 255).round();
          px[o] = px[o + 1] = px[o + 2] = px[o + 3] = a;
        }
      }
    }
    return (px, w, h);
  }
}
