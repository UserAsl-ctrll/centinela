/// Medida por celdas de cada pasada (sección 3 de docs/IMINT.md): el
/// recuadro del sitio a zoom 12, partido en 8 × 8 celdas, un número por celda.
///
/// - Radar: `main` = media de VV en dB relativos; `bright` = fracción de
///   píxeles más de 9 dB por encima de la mediana del recuadro (metal);
///   `aux` = media de VH en dB.
/// - Óptico: solo píxeles despejados según SCL; `main` = NDVI medio;
///   `bright` = fracción de suelo desnudo o construido (NDVI por debajo de
///   0,2, sin agua ni nieve); `aux` = textura del rojo (B04) entre vecinos.
///
/// Una celda con menos del 30 % de píxeles válidos vale null.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../../../core/imagery.dart';
import '../../../core/imint.dart';
import '../net.dart';
import 'scenes.dart';
import 'tiles.dart';

/// Mediana (0 si no hay valores).
double imintMedian(Iterable<double> values) {
  final v = values.toList()..sort();
  if (v.isEmpty) return 0;
  final m = v.length ~/ 2;
  return v.length.isOdd ? v[m] : (v[m - 1] + v[m]) / 2;
}

/// Baja las teselas de una pasada y la convierte en un [SceneMeasure].
class ImintMeasurer {
  ImintMeasurer(WatchNet net, {this.zoom = ImintTiles.measureZoom}) : tiles = ImintTiles(net);
  final ImintTiles tiles;
  final int zoom;

  /// Fracción mínima de píxeles válidos para que una celda cuente.
  static const minCell = 0.3;

  /// Radar: «muy brillante» = más de esto por encima de la mediana (dB).
  static const brightDb = 9.0;

  /// Óptico: por debajo de este NDVI, suelo desnudo o construido.
  static const bareNdvi = 0.2;

  /// Mide la pasada; null si no tiene ningún dato en el recuadro.
  Future<SceneMeasure?> measure(ImintSite site, ImintPass pass) =>
      pass.sensor == ImintSensor.s1 ? _radar(site, pass) : _optical(site, pass);

  List<TileSource> _sources(ImintPass pass, Map<String, String> params) => [
    for (final id in pass.items) PlanetaryComputer.tiles(pass.collection, id, params),
  ];

  Future<SceneMeasure?> _radar(ImintSite site, ImintPass pass) async {
    final w = TileWindow.of(site.box, zoom);
    final vv = await tiles.band(w, _sources(pass, PlanetaryComputer.radarMeasure('vv')));
    if (vv.count == 0) return null;
    final have = _tilesWith(w, vv, vv.has);
    final vh = pass.vh
        ? await tiles.band(
            w,
            _sources(pass, PlanetaryComputer.radarMeasure('vh')),
            need: (x, y) => have.contains((x, y)),
          )
        : null;
    return radar(site.id, pass, vv, vh);
  }

  Future<SceneMeasure?> _optical(ImintSite site, ImintPass pass) async {
    final w = TileWindow.of(site.box, zoom);
    final scl = await tiles.band(w, _sources(pass, PlanetaryComputer.sclMeasure));
    if (scl.count == 0) return null;
    bool clear(int i) => scl.has(i) && PlanetaryComputer.sclUsable.contains(scl.value[i]);
    // Sin ninguna celda que pueda valer, no se baja nada más.
    if (!_anyCell(scl, clear)) return optical(site.id, pass, scl);
    // Solo las teselas con algo despejado.
    final have = _tilesWith(w, scl, clear);
    bool need(int x, int y) => have.contains((x, y));
    final ndvi = await tiles.band(w, _sources(pass, PlanetaryComputer.ndviMeasure(offset: pass.offset)), need: need);
    final red = await tiles.band(w, _sources(pass, PlanetaryComputer.redMeasure(offset: pass.offset)), need: need);
    return optical(site.id, pass, scl, ndvi: ndvi, red: red);
  }

  static Set<(int, int)> _tilesWith(TileWindow w, BoxBand b, bool Function(int i) ok) {
    final out = <(int, int)>{};
    for (var y = 0; y < b.height; y++) {
      for (var x = 0; x < b.width; x++) {
        if (ok(y * b.width + x)) out.add(w.tileOf(x, y));
      }
    }
    return out;
  }

  static bool _anyCell(BoxBand b, bool Function(int i) ok) {
    for (var k = 0; k < ImintGrid.cells; k++) {
      final (x0, y0, x1, y1) = imintCellRect(b.width, b.height, k);
      final total = (x1 - x0) * (y1 - y0);
      var n = 0;
      for (var y = y0; y < y1; y++) {
        for (var x = x0; x < x1; x++) {
          if (ok(y * b.width + x)) n++;
        }
      }
      if (total > 0 && n >= minCell * total) return true;
    }
    return false;
  }

  /// Media de [f] (aplicada al gris) en la celda [k]; null con menos de
  /// [minCell] de píxeles con datos.
  static double? _cellMean(BoxBand b, int k, double Function(int gray) f) {
    final (x0, y0, x1, y1) = imintCellRect(b.width, b.height, k);
    final total = (x1 - x0) * (y1 - y0);
    var n = 0;
    var sum = 0.0;
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x < x1; x++) {
        final i = y * b.width + x;
        if (!b.has(i)) continue;
        n++;
        sum += f(b.value[i]);
      }
    }
    return total > 0 && n >= minCell * total ? sum / n : null;
  }

  /// La medida de radar a partir de los grises de VV (y VH, si hay).
  static SceneMeasure radar(String siteId, ImintPass pass, BoxBand vv, [BoxBand? vh]) {
    final db = Float64List(vv.length);
    final all = <double>[];
    for (var i = 0; i < vv.length; i++) {
      if (!vv.has(i)) continue;
      db[i] = PlanetaryComputer.radarDb(vv.value[i]);
      all.add(db[i]);
    }
    final limit = imintMedian(all) + brightDb;
    final main = <double?>[], bright = <double?>[], aux = <double?>[];
    for (var k = 0; k < ImintGrid.cells; k++) {
      final (x0, y0, x1, y1) = imintCellRect(vv.width, vv.height, k);
      final total = (x1 - x0) * (y1 - y0);
      var n = 0, hi = 0;
      var sum = 0.0;
      for (var y = y0; y < y1; y++) {
        for (var x = x0; x < x1; x++) {
          final i = y * vv.width + x;
          if (!vv.has(i)) continue;
          n++;
          sum += db[i];
          if (db[i] > limit) hi++;
        }
      }
      final ok = total > 0 && n >= minCell * total;
      main.add(ok ? sum / n : null);
      bright.add(ok ? hi / n : null);
      if (vh != null) aux.add(_cellMean(vh, k, PlanetaryComputer.radarDb));
    }
    return SceneMeasure(
      siteId: siteId,
      sceneId: pass.id,
      at: pass.at,
      sensor: ImintSensor.s1,
      track: pass.track,
      valid: vv.coverage,
      main: main,
      bright: bright,
      aux: aux,
    );
  }

  /// La medida óptica a partir de SCL, NDVI y rojo (B04). Sin [ndvi]
  /// (porque no había nada despejado) todas las celdas valen null.
  static SceneMeasure optical(String siteId, ImintPass pass, BoxBand scl, {BoxBand? ndvi, BoxBand? red}) {
    final total = scl.length;
    final ok = Uint8List(total);
    var clouds = 0, snow = 0, usable = 0;
    for (var i = 0; i < total; i++) {
      if (!scl.has(i)) continue;
      final c = scl.value[i];
      if (PlanetaryComputer.sclCloud.contains(c)) {
        clouds++;
      } else if (c == PlanetaryComputer.sclSnow) {
        snow++;
      } else if (PlanetaryComputer.sclUsable.contains(c) && (ndvi == null || ndvi.has(i))) {
        ok[i] = 1;
        usable++;
      }
    }
    final main = <double?>[], bright = <double?>[], aux = <double?>[];
    final width = scl.width;
    for (var k = 0; k < ImintGrid.cells; k++) {
      final (x0, y0, x1, y1) = imintCellRect(width, scl.height, k);
      final cellTotal = (x1 - x0) * (y1 - y0);
      var n = 0, bare = 0, pairs = 0;
      var sum = 0.0, sq = 0.0;
      if (ndvi != null) {
        for (var y = y0; y < y1; y++) {
          for (var x = x0; x < x1; x++) {
            final i = y * width + x;
            if (ok[i] == 0) continue;
            n++;
            final v = PlanetaryComputer.ndviOf(ndvi.value[i]);
            sum += v;
            if (v < bareNdvi && scl.value[i] != PlanetaryComputer.sclWater) bare++;
            if (red == null || !red.has(i)) continue;
            // Textura: diferencias del rojo con el vecino de la derecha y el de abajo.
            for (final j in [if (x + 1 < x1) i + 1, if (y + 1 < y1) i + width]) {
              if (ok[j] == 0 || !red.has(j)) continue;
              final d = PlanetaryComputer.redOf(red.value[i]) - PlanetaryComputer.redOf(red.value[j]);
              sq += d * d;
              pairs++;
            }
          }
        }
      }
      final valid = ndvi != null && cellTotal > 0 && n >= minCell * cellTotal;
      main.add(valid ? sum / n : null);
      bright.add(valid ? bare / n : null);
      aux.add(valid && pairs > 0 ? math.sqrt(sq / pairs) : null);
    }
    return SceneMeasure(
      siteId: siteId,
      sceneId: pass.id,
      at: pass.at,
      sensor: ImintSensor.s2,
      valid: total == 0 ? 0 : usable / total,
      cloud: total == 0 ? 0 : clouds / total,
      snow: total == 0 ? 0 : snow / total,
      main: main,
      bright: bright,
      aux: aux,
    );
  }
}
