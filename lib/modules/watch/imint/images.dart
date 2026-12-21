/// Imágenes del recuadro exacto de un sitio para enseñar y para la IA: color
/// real, NDVI o radar, de unos 512 px a zoom 13–14, y la «diferencia»: la
/// imagen de después con las celdas cambiadas marcadas en rojo.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../../../core/imagery.dart';
import '../../../core/imint.dart';
import '../net.dart';
import 'measure.dart';
import 'scenes.dart';
import 'tiles.dart';

class ImintImages {
  ImintImages(WatchNet net) : tiles = ImintTiles(net);
  final ImintTiles tiles;

  /// Lado largo de las imágenes, en píxeles.
  static const defaultSize = 512;

  /// Radar: negro a la mediana del recuadro menos 10 dB y blanco a la
  /// mediana más 14 dB (lo muy brillante, metal y edificios, satura).
  static const radarBelow = 10.0;
  static const radarAbove = 14.0;

  /// Zoom para enseñar: 13 si el recuadro ya sale de unos 400 px; si no, 14.
  static int zoomFor((double, double, double, double) box) {
    final w = TileWindow.of(box, 13);
    return math.max(w.width, w.height) >= 400 ? 13 : 14;
  }

  /// Las vistas que tiene cada sensor.
  static List<SatView> viewsFor(ImintSensor s) =>
      s == ImintSensor.s1 ? const [SatView.radar] : const [SatView.trueColor, SatView.ndvi];

  /// La vista que se usa si no se pide otra: radar o color real.
  static SatView defaultView(ImintSensor s) => s == ImintSensor.s1 ? SatView.radar : SatView.trueColor;

  /// PNG del recuadro exacto en la vista pedida. Lo que no tiene datos queda
  /// transparente (en óptico con una sola escena, negro).
  Future<Uint8List> render(ImintSite site, ImintPass pass, SatView view, {int px = defaultSize}) async {
    final radar = pass.sensor == ImintSensor.s1;
    if (radar != (view == SatView.radar)) {
      throw ArgumentError('La vista «${view.label}» no sirve para «${pass.label}»');
    }
    final w = TileWindow.of(site.box, zoomFor(site.box));
    final img.Image raw;
    if (radar) {
      final params = PlanetaryComputer.radarMeasure('vv');
      final sources = [for (final id in pass.items) PlanetaryComputer.tiles(pass.collection, id, params)];
      raw = radarImage(BoxBand.fromImage(await tiles.mosaic(w, sources)));
    } else {
      // Pintado en el servidor (como en el mapa de la app). Con una sola
      // escena, en JPEG: varias veces menos bytes que en PNG (lo que no tiene
      // datos sale negro). Con varias, en PNG: el alfa dice qué rellenar.
      final params = PlanetaryComputer.renderParams(view, offset: pass.offset);
      final format = pass.items.length == 1 ? 'jpeg' : 'png';
      final sources = [
        for (final id in pass.items) PlanetaryComputer.tiles(pass.collection, id, params, format: format),
      ];
      raw = await tiles.mosaic(w, sources);
    }
    return img.encodePng(fit(raw, px));
  }

  /// Antes, después y diferencia de un cambio, en la misma vista y tamaño.
  /// Las dos pasadas deben ser del mismo sensor.
  Future<({Uint8List before, Uint8List after, Uint8List diff})> change(
    ImintSite site,
    ImintPass before,
    ImintPass after,
    Iterable<int> cells, {
    SatView? view,
    int px = defaultSize,
  }) async {
    if (before.sensor != after.sensor) throw ArgumentError('Antes y después deben ser del mismo sensor');
    final v = view ?? defaultView(after.sensor);
    final a = await render(site, before, v, px: px);
    final b = await render(site, after, v, px: px);
    return (before: a, after: b, diff: diff(b, cells));
  }

  /// Gris del radar en dB, estirado alrededor de la mediana del recuadro.
  static img.Image radarImage(BoxBand vv) {
    final out = img.Image(width: vv.width, height: vv.height, numChannels: 4);
    final db = [
      for (var i = 0; i < vv.length; i++)
        if (vv.has(i)) PlanetaryComputer.radarDb(vv.value[i]),
    ];
    if (db.isEmpty) return out;
    final low = imintMedian(db) - radarBelow;
    const span = radarBelow + radarAbove;
    for (var i = 0; i < vv.length; i++) {
      if (!vv.has(i)) continue;
      final g = ((PlanetaryComputer.radarDb(vv.value[i]) - low) / span * 255).round();
      final c = g < 0 ? 0 : (g > 255 ? 255 : g);
      out.setPixelRgba(i % vv.width, i ~/ vv.width, c, c, c, 255);
    }
    return out;
  }

  /// La imagen con su lado largo a [px].
  static img.Image fit(img.Image src, int px) {
    final long = math.max(src.width, src.height);
    if (long == px) return src;
    final k = px / long;
    return img.copyResize(
      src,
      width: math.max(1, (src.width * k).round()),
      height: math.max(1, (src.height * k).round()),
      interpolation: k < 1 ? img.Interpolation.average : img.Interpolation.linear,
    );
  }

  /// La imagen de después con las [cells] cambiadas (índices de
  /// [ImintGrid]) en rojo: relleno suave y borde.
  static Uint8List diff(List<int> afterPng, Iterable<int> cells) {
    final im = img.decodeImage(Uint8List.fromList(afterPng));
    if (im == null) throw ArgumentError('La imagen de después no es un PNG legible');
    final out = im.numChannels == 4 && im.format == img.Format.uint8 && !im.hasPalette
        ? im
        : im.convert(format: img.Format.uint8, numChannels: 4);
    final fill = img.ColorRgba8(230, 20, 20, 90);
    final edge = img.ColorRgba8(255, 30, 30, 255);
    for (final k in cells.toSet()) {
      if (k < 0 || k >= ImintGrid.cells) continue;
      final (x0, y0, x1, y1) = imintCellRect(out.width, out.height, k);
      if (x1 <= x0 || y1 <= y0) continue;
      img.fillRect(out, x1: x0, y1: y0, x2: x1 - 1, y2: y1 - 1, color: fill);
      img.drawRect(out, x1: x0, y1: y0, x2: x1 - 1, y2: y1 - 1, color: edge, thickness: 2);
    }
    return img.encodePng(out);
  }
}
