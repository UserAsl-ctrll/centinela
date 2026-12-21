/// Teselas del recuadro de un sitio: cuáles hacen falta a un zoom, bajarlas,
/// decodificar los PNG, montar el mosaico y recortarlo exactamente al
/// recuadro. La transparencia (alfa 0) es «sin datos».
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../../../core/imagery.dart';
import '../../../core/imint.dart';
import '../net.dart';

/// Las teselas Web Mercator de 256 px que cubren un recuadro a un zoom, y el
/// recorte exacto del recuadro en píxeles globales de ese zoom.
class TileWindow {
  const TileWindow({required this.z, required this.left, required this.top, required this.width, required this.height});

  /// El recuadro (sur, oeste, norte, este) a [z].
  factory TileWindow.of((double, double, double, double) box, int z) {
    final (s, w, n, e) = box;
    final size = tileSize * math.pow(2, z).toDouble();
    final (x0, y0) = WebMercator.norm(n, w);
    final (x1, y1) = WebMercator.norm(s, e);
    final left = (x0 * size).round();
    final top = (y0 * size).round();
    final right = (x1 * size).round();
    final bottom = (y1 * size).round();
    return TileWindow(
      z: z,
      left: left,
      top: top,
      width: right > left ? right - left : 1,
      height: bottom > top ? bottom - top : 1,
    );
  }

  static const tileSize = 256;

  final int z;

  /// Esquina noroeste del recorte, en píxeles globales del zoom.
  final int left;
  final int top;

  /// Tamaño del recorte en píxeles.
  final int width;
  final int height;

  int get right => left + width;
  int get bottom => top + height;

  /// Teselas (x, y) que tocan el recorte, de noroeste a sureste.
  List<(int, int)> get tiles => [
    for (var y = top ~/ tileSize; y <= (bottom - 1) ~/ tileSize; y++)
      for (var x = left ~/ tileSize; x <= (right - 1) ~/ tileSize; x++) (x, y),
  ];

  /// La tesela que contiene el píxel (x, y) del recorte.
  (int, int) tileOf(int x, int y) => ((left + x) ~/ tileSize, (top + y) ~/ tileSize);
}

/// Rectángulo de la celda [cell] de [ImintGrid] en una imagen de
/// [width] × [height]: (x0, y0, x1, y1), con x1 e y1 fuera.
(int, int, int, int) imintCellRect(int width, int height, int cell) {
  final (r, c) = ImintGrid.rowCol(cell);
  const n = ImintGrid.n;
  return (c * width ~/ n, r * height ~/ n, (c + 1) * width ~/ n, (r + 1) * height ~/ n);
}

/// Un canal del recuadro, píxel a píxel (fila 0 = norte): el valor (0–255)
/// y el alfa (0 = sin datos).
class BoxBand {
  BoxBand(this.width, this.height, this.value, this.alpha);

  /// El canal rojo (o el gris) y el alfa de una imagen.
  factory BoxBand.fromImage(img.Image im) {
    final w = im.width, h = im.height;
    final v = Uint8List(w * h), a = Uint8List(w * h);
    for (final p in im) {
      final i = p.y * w + p.x;
      v[i] = p.r.toInt();
      a[i] = p.a.toInt();
    }
    return BoxBand(w, h, v, a);
  }

  final int width;
  final int height;
  final Uint8List value;
  final Uint8List alpha;

  int get length => width * height;

  /// ¿Tiene datos el píxel i (fila · ancho + columna)?
  bool has(int i) => alpha[i] > 0;

  /// Píxeles con datos.
  int get count {
    var n = 0;
    for (final a in alpha) {
      if (a > 0) n++;
    }
    return n;
  }

  /// Fracción del recuadro con datos (0–1).
  double get coverage => length == 0 ? 0 : count / length;
}

/// Baja y monta teselas de Planetary Computer (o de cualquier fuente XYZ).
class ImintTiles {
  ImintTiles(this.net);
  final WatchNet net;

  /// Zoom de la medida rutinaria (~20 m por píxel a 55° N, 1–4 teselas).
  static const measureZoom = 12;

  /// Una tesela decodificada; null si el servidor dice que cae fuera de la
  /// escena (404) o viene vacía.
  Future<img.Image?> tile(Uri uri) async {
    final Uint8List b;
    try {
      b = await net.bytes(uri, accept: 'image/png');
    } on WatchNetError catch (e) {
      if (e.status == 404 || e.status == 204) return null;
      rethrow;
    }
    if (b.isEmpty) return null;
    final im = img.decodeImage(b);
    if (im == null) throw const WatchNetError('Tesela ilegible');
    return im.format == img.Format.uint8 ? im : im.convert(format: img.Format.uint8);
  }

  /// Mosaico RGBA del recuadro. Las [sources] van por orden: los huecos
  /// (alfa 0) que deja la primera se rellenan con la siguiente, y así (los
  /// cortes seguidos de una misma pasada). Con [need], solo se bajan las
  /// teselas para las que devuelve true; el resto queda sin datos.
  Future<img.Image> mosaic(TileWindow w, List<TileSource> sources, {bool Function(int x, int y)? need}) async {
    final out = img.Image(width: w.width, height: w.height, numChannels: 4);
    const t = TileWindow.tileSize;
    for (final (tx, ty) in w.tiles) {
      if (need != null && !need(tx, ty)) continue;
      final x0 = math.max(w.left, tx * t), x1 = math.min(w.right, (tx + 1) * t);
      final y0 = math.max(w.top, ty * t), y1 = math.min(w.bottom, (ty + 1) * t);
      for (final src in sources) {
        if (!_holes(out, w, x0, x1, y0, y1)) break;
        final im = await tile(Uri.parse(src.url(w.z, tx, ty)));
        if (im == null) continue;
        _paint(out, im, w, tx, ty, x0, x1, y0, y1);
      }
    }
    return out;
  }

  /// Un canal del recuadro (el gris de las teselas sin paleta).
  Future<BoxBand> band(TileWindow w, List<TileSource> sources, {bool Function(int x, int y)? need}) async =>
      BoxBand.fromImage(await mosaic(w, sources, need: need));

  static bool _holes(img.Image out, TileWindow w, int x0, int x1, int y0, int y1) {
    for (var gy = y0; gy < y1; gy++) {
      for (var gx = x0; gx < x1; gx++) {
        if (out.getPixel(gx - w.left, gy - w.top).a == 0) return true;
      }
    }
    return false;
  }

  static int _within(int v, int size) => v < 0 ? 0 : (v >= size ? size - 1 : v);

  static void _paint(img.Image out, img.Image tile, TileWindow w, int tx, int ty, int x0, int x1, int y0, int y1) {
    const t = TileWindow.tileSize;
    final sx = tile.width / t, sy = tile.height / t;
    final gray = tile.numChannels <= 2 && !tile.hasPalette;
    for (var gy = y0; gy < y1; gy++) {
      final py = _within(((gy - ty * t) * sy).floor(), tile.height);
      for (var gx = x0; gx < x1; gx++) {
        final ox = gx - w.left, oy = gy - w.top;
        if (out.getPixel(ox, oy).a > 0) continue;
        final p = tile.getPixel(_within(((gx - tx * t) * sx).floor(), tile.width), py);
        final a = p.a.toInt();
        if (a == 0) continue;
        final r = p.r.toInt();
        out.setPixelRgba(ox, oy, r, gray ? r : p.g.toInt(), gray ? r : p.b.toInt(), a);
      }
    }
  }
}
