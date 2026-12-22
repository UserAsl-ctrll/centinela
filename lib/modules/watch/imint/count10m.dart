/// Recuento de objetos grandes a 10 m en cada pasada (gratis, sin comprar
/// imágenes): aviones de 30 m o más en las plataformas de los aeródromos y
/// barcos en el agua de los puertos, con sus recuadros.
///
/// - Radar Sentinel-1 VV (sirve siempre, de día, de noche y con nubes): el
///   metal sobre asfalto liso o sobre agua da puntos muy brillantes. Un
///   píxel cuenta si pasa en más de [Count10mConfig.radarDb] dB la mediana
///   local de la máscara (bloques de 250 m con sus vecinos) y un brillo
///   mínimo absoluto. Los píxeles a menos de 15 m se juntan en un objeto; se
///   queda si su área es plausible: aviones de 1 a 25 píxeles de 10 m en el
///   asfalto, barcos de 2 a 300 en el agua.
/// - Óptico Sentinel-2 (solo con la máscara despejada según el SCL): en el
///   asfalto, manchas que contrastan con el fondo, claras u oscuras
///   (desviación robusta |z| > 3 del rojo B04), de 3 a 40 píxeles y poco
///   alargadas (las líneas pintadas y los bordes no son aviones).
/// - Reflectores fijos (grúas, muelles, hangares, farolas): lo que sale en
///   más del 80 % de las pasadas de los últimos 60 días en el mismo sitio (en
///   radar, en la misma órbita) no cuenta. Se recalcula con cada pasada nueva
///   para toda la serie, así los recuentos de antes y de ahora se comparan
///   con el mismo criterio.
/// - Radar y óptico del mismo día se juntan: lo que ven los dos (a menos de
///   50 m) cuenta una vez y con más confianza.
/// - Cambio duradero: la última pasada difiere de la mediana de la línea base
///   (pasadas de entre 120 y 14 días antes) en al menos max(3, 50 %) y lo
///   mantiene en al menos 2 pasadas seguidas.
///
/// Los cazas (unos 20 m, 2 píxeles) no se cuentan: a 10 m no se distinguen de
/// un vehículo grande. Las teselas se piden al zoom del recuento (14; 13 por
/// encima de 65° N) y solo las de la máscara, con un tope por pasada.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../../core/imagery.dart';
import '../../../core/imint.dart';
import '../../../core/imint_detect.dart';
import '../../../core/vhr.dart';
import '../net.dart';
import 'masks.dart';
import 'scenes.dart';
import 'tiles.dart';

/// Ajustes del recuento. Los valores por defecto son los del diseño.
class Count10mConfig {
  const Count10mConfig({
    this.radarDb = 10,
    this.floorDn = 90,
    this.planeMin = 1,
    this.planeMax = 25,
    this.shipMin = 2,
    this.shipMax = 300,
    this.opticalZ = 3,
    this.opticalMin = 3,
    this.opticalMax = 40,
    this.minSigma = 3,
    this.maxElongation = 3,
    this.joinM = 15,
    this.blockM = 250,
    this.minValid = 0.8,
    this.minClear = 0.9,
    this.fixedShare = 0.8,
    this.fixedDays = 60,
    this.fixedMinPasses = 5,
    this.fixedM = 20,
    this.fuseM = 50,
    this.baselineDays = 120,
    this.gapDays = 14,
    this.minBaseline = 4,
    this.minDelta = 3,
    this.minShare = 0.5,
    this.persist = 2,
    this.staleDays = 45,
  });

  /// Radar: un píxel es «muy brillante» si pasa en esto (dB) la mediana local.
  final double radarDb;

  /// Radar: y nunca por debajo de esta amplitud (DN del GRD; con 90, unos
  /// 39 dB): el agua en calma y el cuantizado a 8 bits no dan falsos puntos.
  final double floorDn;

  /// Área plausible en píxeles de 10 m: aviones grandes en el asfalto y
  /// barcos en el agua (radar).
  final double planeMin, planeMax;
  final double shipMin, shipMax;

  /// Óptico: desviación robusta, área (píxeles de 10 m) y alargamiento.
  final double opticalZ;
  final double opticalMin, opticalMax;

  /// Óptico: desviación mínima del fondo, en grises (no dividir por casi 0
  /// en un asfalto muy uniforme).
  final double minSigma;
  final double maxElongation;

  /// Píxeles brillantes a menos de esto (m) son el mismo objeto.
  final double joinM;

  /// Lado de los bloques del fondo local (m).
  final double blockM;

  /// Fracción mínima de la máscara con datos y, en óptico, despejada.
  final double minValid;
  final double minClear;

  /// Reflectores fijos: presentes en más de [fixedShare] de las pasadas de
  /// los últimos [fixedDays] días (al menos [fixedMinPasses]) a menos de
  /// [fixedM] m.
  final double fixedShare;
  final int fixedDays;
  final int fixedMinPasses;
  final double fixedM;

  /// Radar y óptico del mismo día: el mismo objeto si están a menos de esto (m).
  final double fuseM;

  /// Cambio duradero: línea base entre [baselineDays] y [gapDays] días antes
  /// de la última pasada (al menos [minBaseline]); diferencia de al menos
  /// max([minDelta], [minShare] × mediana) en [persist] pasadas seguidas.
  final int baselineDays;
  final int gapDays;
  final int minBaseline;
  final double minDelta;
  final double minShare;
  final int persist;

  /// Si la última pasada tiene más días que esto, no se evalúa.
  final int staleDays;
}

/// Un objeto candidato en el recorte (píxeles del recorte; x1 e y1 incluidos).
class CountBlob {
  const CountBlob({
    required this.x0,
    required this.y0,
    required this.x1,
    required this.y1,
    required this.cx,
    required this.cy,
    required this.pixels,
    required this.area10,
    required this.strength,
    required this.elongation,
  });
  final int x0, y0, x1, y1;
  final double cx, cy;
  final int pixels;

  /// Área en píxeles de 10 m.
  final double area10;

  /// Radar: dB por encima del fondo en el píxel más brillante. Óptico: |z| máximo.
  final double strength;
  final double elongation;
}

/// Cómo está la serie de recuentos de una clase en un sitio.
class CountStatus {
  const CountStatus({required this.series, this.base = const [], this.median, this.tail = const [], this.threshold = 0});

  /// La serie que se evalúa (radar; óptico si no hay radar suficiente).
  final List<ObjectCount> series;
  final List<ObjectCount> base;

  /// Mediana de la línea base (null si no hay bastantes pasadas).
  final double? median;

  /// Las últimas pasadas seguidas que se apartan de la mediana (mismo signo).
  final List<ObjectCount> tail;
  final double threshold;
}

/// El recuento en Dart puro: máscaras y teselas ya decodificadas.
abstract final class Count10m {
  /// Nota de los recuadros descartados por ser reflectores fijos.
  static const fixedNote = 'Reflector fijo (grúa, muelle, hangar o farola): sale en casi todas las pasadas.';

  /// Quién propone los recuadros.
  static const byRadar = 'radar 10 m';
  static const byOptical = 'óptico 10 m';
  static const byBoth = 'radar y óptico 10 m';

  /// Lado mínimo de un recuadro al dibujarlo (m): el de un avión grande.
  static const minBoxM = 30.0;

  /// Las clases que se cuentan en un sitio, según sus señales.
  static List<VhrClass> classesFor(ImintSite s) => [
    if (s.signals.contains(ImintSignal.aircraft)) VhrClass.largeAircraft,
    if (s.signals.contains(ImintSignal.ships)) VhrClass.ship,
  ];

  static MaskKind maskFor(VhrClass c) => c == VhrClass.ship ? MaskKind.water : MaskKind.airfield;

  static ChangeKind kindFor(VhrClass c) => c == VhrClass.ship ? ChangeKind.ships : ChangeKind.aircraft;

  /// Zoom del recuento: 14 (unos 5,5 m por píxel a 55° N, así cada píxel de
  /// 10 m sale entero); 13 donde ese ya da 8 m o menos (por encima de 65° N).
  static int zoomFor(double lat) => WebMercator.metersPerPixel(lat, 13) <= 8 ? 13 : 14;

  /// La rejilla del recuadro del sitio al zoom del recuento.
  static TileWindow gridOf(ImintSite site) => TileWindow.of(site.box, zoomFor(site.lat));

  /// Metros por píxel de la rejilla del sitio.
  static double mppOf(ImintSite site) => WebMercator.metersPerPixel(site.lat, zoomFor(site.lat).toDouble());

  /// Lado del recuadro del sitio en metros.
  static double sideM(ImintSite site) => 2 * site.halfKm * 1000;

  // ─────────────────────────────────────────────────────── Radar ──

  /// Objetos brillantes del radar (gris de PlanetaryComputer.radarMeasure)
  /// dentro de [mask] (mismo tamaño que [vv]). [valid]: fracción de la
  /// máscara con datos.
  static ({List<CountBlob> blobs, double valid}) radar(
    BoxBand vv,
    Uint8List mask,
    double mpp,
    VhrClass cls, {
    Count10mConfig cfg = const Count10mConfig(),
  }) {
    final n = vv.length;
    var inMask = 0, withData = 0;
    for (var i = 0; i < n; i++) {
      if (mask[i] == 0) continue;
      inMask++;
      if (vv.has(i)) withData++;
    }
    if (withData == 0) return (blobs: const [], valid: 0);
    bool use(int i) => mask[i] != 0 && vv.has(i);
    final bg = _Background(vv.width, vv.height, vv.value, use, _blockPx(cfg.blockM, mpp));
    final db = [for (var g = 0; g < 256; g++) PlanetaryComputer.radarDb(g)];
    final floor = 20 * math.log(cfg.floorDn) / math.ln10;
    final hot = <int>[];
    final excess = <int, double>{};
    for (var i = 0; i < n; i++) {
      if (!use(i)) continue;
      final x = i % vv.width, y = i ~/ vv.width;
      final base = PlanetaryComputer.radarDb(bg.median(x, y));
      final limit = math.max(base + cfg.radarDb, floor);
      final v = db[vv.value[i]];
      if (v > limit) {
        hot.add(i);
        excess[i] = v - base;
      }
    }
    final (lo, hi) = cls == VhrClass.ship ? (cfg.shipMin, cfg.shipMax) : (cfg.planeMin, cfg.planeMax);
    final blobs = [
      for (final b in _group(hot, vv.width, mpp, cfg.joinM, (i) => excess[i]!))
        if (b.area10 >= lo && b.area10 <= hi) b,
    ];
    return (blobs: blobs, valid: withData / inMask);
  }

  // ────────────────────────────────────────────────────── Óptico ──

  /// Datos y cielo en la máscara: fracción con datos y, de esa, la despejada
  /// (sin nube, sombra ni nieve).
  static ({double valid, double clear}) sky(BoxBand scl, Uint8List mask) {
    var inMask = 0, withData = 0, clear = 0;
    for (var i = 0; i < scl.length; i++) {
      if (mask[i] == 0) continue;
      inMask++;
      if (!scl.has(i)) continue;
      withData++;
      if (PlanetaryComputer.sclUsable.contains(scl.value[i])) clear++;
    }
    return (valid: inMask == 0 ? 0 : withData / inMask, clear: withData == 0 ? 0 : clear / withData);
  }

  /// Manchas claras u oscuras en el asfalto despejado (rojo B04 de
  /// PlanetaryComputer.redMeasure).
  static List<CountBlob> optical(
    BoxBand red,
    BoxBand scl,
    Uint8List mask,
    double mpp, {
    Count10mConfig cfg = const Count10mConfig(),
  }) {
    bool use(int i) =>
        mask[i] != 0 && red.has(i) && scl.has(i) && PlanetaryComputer.sclUsable.contains(scl.value[i]);
    final bg = _Background(red.width, red.height, red.value, use, _blockPx(cfg.blockM, mpp), mad: true);
    final hot = <int>[];
    final z = <int, double>{};
    for (var i = 0; i < red.length; i++) {
      if (!use(i)) continue;
      final x = i % red.width, y = i ~/ red.width;
      final sigma = math.max(1.4826 * bg.mad(x, y), cfg.minSigma);
      final v = (red.value[i] - bg.median(x, y)).abs() / sigma;
      if (v > cfg.opticalZ) {
        hot.add(i);
        z[i] = v;
      }
    }
    return [
      for (final b in _group(hot, red.width, mpp, cfg.joinM, (i) => z[i]!))
        if (b.area10 >= cfg.opticalMin && b.area10 <= cfg.opticalMax && b.elongation <= cfg.maxElongation) b,
    ];
  }

  // ───────────────────────────────────────────── Objetos y recuadros ──

  /// El recuento de una pasada: los objetos en coordenadas 0–1 del recuadro
  /// del sitio ([grid]: la rejilla entera; [window]: el recorte medido).
  static ObjectCount toCount({
    required ImintSite site,
    required ImintPass pass,
    required VhrClass cls,
    required TileWindow grid,
    required TileWindow window,
    required List<CountBlob> blobs,
    required double valid,
    required double mpp,
    Count10mConfig cfg = const Count10mConfig(),
  }) {
    final radar = pass.sensor == ImintSensor.s1;
    final minPx = minBoxM / mpp;
    final ordered = [...blobs]..sort((a, b) {
      final y = a.cy.compareTo(b.cy);
      return y != 0 ? y : a.cx.compareTo(b.cx);
    });
    final boxes = <VhrBox>[];
    for (final b in ordered) {
      var w = (b.x1 - b.x0 + 1).toDouble(), h = (b.y1 - b.y0 + 1).toDouble();
      var x = (window.left - grid.left + b.x0).toDouble(), y = (window.top - grid.top + b.y0).toDouble();
      if (w < minPx) {
        x -= (minPx - w) / 2;
        w = minPx;
      }
      if (h < minPx) {
        y -= (minPx - h) / 2;
        h = minPx;
      }
      final conf = radar
          ? 0.5 + (b.strength - cfg.radarDb) / 20
          : 0.5 + (b.strength - cfg.opticalZ) / 10;
      boxes.add(
        VhrBox(
          id: '${radar ? 'r' : 'o'}${boxes.length + 1}',
          cls: cls,
          x: _r4(x / grid.width),
          y: _r4(y / grid.height),
          w: _r4(w / grid.width),
          h: _r4(h / grid.height),
          conf: _r2(conf.clamp(0.5, 0.9)),
          by: radar ? byRadar : byOptical,
        ),
      );
    }
    return ObjectCount(
      siteId: site.id,
      sceneId: pass.id,
      at: pass.at,
      sensor: pass.sensor,
      cls: cls,
      count: boxes.length,
      boxes: boxes,
      track: pass.track,
      valid: _r2(valid),
    );
  }

  // ─────────────────────────────────────────────── Reflectores fijos ──

  /// Marca los reflectores fijos de [counts] (un sitio y una clase; las
  /// series se separan solas por seriesKey): en cada serie, lo que sale en
  /// más de [Count10mConfig.fixedShare] de las pasadas de los últimos
  /// [Count10mConfig.fixedDays] días. Devuelve los recuentos con su
  /// [ObjectCount.count] y el estado de sus recuadros al día, en el mismo
  /// orden. Las pasadas más viejas que la ventana se quedan como estaban.
  static List<ObjectCount> markFixed(
    List<ObjectCount> counts, {
    required double sideM,
    Count10mConfig cfg = const Count10mConfig(),
  }) {
    final out = [...counts];
    final groups = <String, List<int>>{};
    for (var i = 0; i < counts.length; i++) {
      (groups['${counts[i].cls.name}|${counts[i].seriesKey}'] ??= []).add(i);
    }
    for (final idx in groups.values) {
      idx.sort((a, b) => counts[a].at.compareTo(counts[b].at));
      final last = counts[idx.last].at;
      final from = last.subtract(Duration(days: cfg.fixedDays));
      final window = [
        for (final i in idx)
          if (!counts[i].at.isBefore(from)) i,
      ];
      final enough = window.length >= cfg.fixedMinPasses;
      final centers = {
        for (final i in window) i: [for (final b in counts[i].boxes) _center(b, sideM)],
      };
      for (final i in window) {
        final c = counts[i];
        final boxes = <VhrBox>[];
        for (final b in c.boxes) {
          var fixed = false;
          if (enough) {
            final (x, y) = _center(b, sideM);
            var hits = 0;
            for (final j in window) {
              if (centers[j]!.any((p) => _near(p, x, y, cfg.fixedM))) hits++;
            }
            fixed = hits / window.length > cfg.fixedShare;
          }
          boxes.add(
            fixed
                ? b.copyWith(status: VhrBoxStatus.rejected, note: fixedNote)
                : VhrBox(id: b.id, cls: b.cls, x: b.x, y: b.y, w: b.w, h: b.h, conf: b.conf, by: b.by),
          );
        }
        final n = boxes.where((b) => b.status != VhrBoxStatus.rejected).length;
        out[i] = c.copyWith(count: n, boxes: boxes);
      }
    }
    return out;
  }

  static (double, double) _center(VhrBox b, double sideM) => ((b.x + b.w / 2) * sideM, (b.y + b.h / 2) * sideM);

  static bool _near((double, double) p, double x, double y, double m) {
    final dx = p.$1 - x, dy = p.$2 - y;
    return dx * dx + dy * dy <= m * m;
  }

  // ────────────────────────────────────────────── Radar y óptico juntos ──

  /// Radar y óptico del mismo día juntos: lo que ven los dos (a menos de
  /// [Count10mConfig.fuseM]) cuenta una vez y con más confianza; lo que solo
  /// ve uno, también cuenta.
  static ObjectCount fuse(
    ObjectCount radar,
    ObjectCount optical, {
    required double sideM,
    Count10mConfig cfg = const Count10mConfig(),
  }) {
    final boxes = [...radar.boxes];
    final used = <int>{};
    for (final o in optical.counted) {
      final (x, y) = _center(o, sideM);
      var match = -1;
      var best = cfg.fuseM * cfg.fuseM;
      for (var i = 0; i < boxes.length; i++) {
        final b = boxes[i];
        if (b.status == VhrBoxStatus.rejected || used.contains(i)) continue;
        final (bx, by) = _center(b, sideM);
        final d = (bx - x) * (bx - x) + (by - y) * (by - y);
        if (d <= best) {
          best = d;
          match = i;
        }
      }
      if (match >= 0) {
        used.add(match);
        final b = boxes[match];
        boxes[match] = VhrBox(
          id: b.id,
          cls: b.cls,
          x: b.x,
          y: b.y,
          w: b.w,
          h: b.h,
          conf: math.max(b.conf, 0.9),
          by: byBoth,
        );
      } else {
        boxes.add(o);
      }
    }
    final n = boxes.where((b) => b.status != VhrBoxStatus.rejected).length;
    return radar.copyWith(count: n, boxes: boxes, joinedScene: optical.sceneId);
  }

  /// El último recuento de [cls]: radar y óptico juntos si son del mismo día
  /// (UTC); si no, el más reciente.
  static ObjectCount? latest(
    List<ObjectCount> counts,
    VhrClass cls, {
    required double sideM,
    Count10mConfig cfg = const Count10mConfig(),
  }) {
    ObjectCount? r, o;
    for (final c in counts) {
      if (c.cls != cls) continue;
      if (c.sensor == ImintSensor.s1) {
        if (r == null || c.at.isAfter(r.at)) r = c;
      } else if (o == null || c.at.isAfter(o.at)) {
        o = c;
      }
    }
    if (r == null) return o;
    if (o == null) return r;
    final a = r.at.toUtc(), b = o.at.toUtc();
    if (a.year == b.year && a.month == b.month && a.day == b.day) return fuse(r, o, sideM: sideM, cfg: cfg);
    return a.isAfter(b) ? r : o;
  }

  // ─────────────────────────────────────────────────── Cambio duradero ──

  /// La serie de [cls] que se evalúa (radar; óptico si el radar no llega a
  /// línea base y persistencia) y cómo está frente a su línea base.
  static CountStatus status(
    List<ObjectCount> counts,
    VhrClass cls, {
    required DateTime now,
    Count10mConfig cfg = const Count10mConfig(),
  }) {
    List<ObjectCount> of(ImintSensor s) => [
      for (final c in counts)
        if (c.cls == cls && c.sensor == s && !c.at.isAfter(now)) c,
    ]..sort((a, b) => a.at.compareTo(b.at));
    final need = cfg.minBaseline + cfg.persist;
    var series = of(ImintSensor.s1);
    if (series.length < need) {
      final o = of(ImintSensor.s2);
      if (o.length >= need) series = o;
    }
    if (series.isEmpty) return CountStatus(series: series);
    final last = series.last.at;
    final from = last.subtract(Duration(days: cfg.baselineDays));
    final gap = last.subtract(Duration(days: cfg.gapDays));
    var tail = <ObjectCount>[];
    var base = [
      for (final c in series)
        if (!c.at.isBefore(from) && c.at.isBefore(gap)) c,
    ];
    var med = 0.0, thr = 0.0;
    // La cola se aparta de la mediana y la línea base no incluye la cola: se
    // repite hasta que se estabiliza (dos o tres vueltas).
    for (var k = 0; k < 4; k++) {
      if (base.length < cfg.minBaseline) return CountStatus(series: series, base: base);
      med = _median([for (final c in base) c.count.toDouble()]);
      thr = math.max(cfg.minDelta, cfg.minShare * med);
      tail = [];
      var sign = 0;
      for (final c in series.reversed) {
        final d = c.count - med;
        if (d.abs() < thr) break;
        final s = d > 0 ? 1 : -1;
        if (sign != 0 && s != sign) break;
        sign = s;
        tail.insert(0, c);
      }
      final next = [
        for (final c in series)
          if (!c.at.isBefore(from) && c.at.isBefore(gap) && !tail.contains(c)) c,
      ];
      if (next.length == base.length || k == 3) break;
      base = next;
    }
    return CountStatus(series: series, base: base, median: med, tail: tail, threshold: thr);
  }

  /// Los cambios duraderos de los recuentos de [site] (uno por clase como
  /// mucho). [fallbackCells]: dónde marcar el cambio si no hay recuadros.
  static List<SiteChange> changes(
    ImintSite site,
    List<ObjectCount> counts, {
    required DateTime now,
    List<int> fallbackCells = const [],
    Count10mConfig cfg = const Count10mConfig(),
  }) {
    final out = <SiteChange>[];
    for (final cls in [VhrClass.largeAircraft, VhrClass.ship]) {
      final st = status(counts, cls, now: now, cfg: cfg);
      final med = st.median;
      if (med == null || st.tail.length < cfg.persist) continue;
      final last = st.series.last;
      if (now.difference(last.at).inDays > cfg.staleDays) continue;
      final delta = last.count - med;
      final up = delta > 0;
      // La otra serie (óptico si se evalúa el radar, y al revés) en las mismas fechas.
      final other = [
        for (final c in counts)
          if (c.cls == cls &&
              c.sensor != last.sensor &&
              !c.at.isAfter(now) &&
              !c.at.isBefore(st.tail.first.at.subtract(const Duration(days: 1))))
            c,
      ];
      final agree = other.any((c) => (c.count - med).abs() >= st.threshold && (c.count - med > 0) == up);
      final excess = (delta.abs() - st.threshold) / st.threshold;
      final conf = math.min(
        0.95,
        0.45 +
            0.1 * math.min(st.tail.length, 4) +
            0.1 * math.min(1.0, math.max(0.0, excess)) +
            (st.base.length >= 8 ? 0.05 : 0) +
            (agree ? 0.1 : 0),
      );
      // Antes: la pasada de referencia más cercana a la mediana (la de la
      // misma órbita que la última, si la hay; la más reciente a igualdad).
      final pool = [
        for (final c in st.base)
          if (c.track == last.track) c,
      ];
      final ref = [...(pool.isEmpty ? st.base : pool)]
        ..sort((a, b) {
          final d = (a.count - med).abs().compareTo((b.count - med).abs());
          return d != 0 ? d : b.at.compareTo(a.at);
        });
      final before = ref.first;
      final shown = up ? last : before;
      var cells = {
        for (final b in shown.counted) _cell(b),
      }.toList()..sort();
      if (cells.isEmpty) cells = [...fallbackCells];
      if (cells.isEmpty) cells = const [27, 28, 35, 36];
      final ha = _r1(cells.length * ImintDetector.cellAreaHa(site));
      final kind = kindFor(cls);
      final since = st.tail.first.at;
      final measures = <String, num>{
        'base': _r1(med),
        'ahora': last.count,
        'delta': _r1(delta),
        'passes': st.tail.length,
        'baseline': st.base.length,
        'umbral': _r1(st.threshold),
        if (agree) 'agree': 1,
      };
      final confidence = _r2(conf);
      out.add(
        SiteChange(
          id: '${site.id}:${kind.name}:cuenta:${up ? 'sube' : 'baja'}:${_ymd(since)}',
          siteId: site.id,
          kind: kind,
          level: ImintDetector.levelFor(site, ha, confidence),
          sensor: last.sensor,
          track: last.track,
          since: since,
          at: last.at,
          cells: cells,
          areaHa: ha,
          magnitude: _r1(delta.abs() / st.threshold),
          confidence: confidence,
          summary: ImintDetector.countSentence(kind, last.sensor, since, last.at, measures),
          beforeScene: before.sceneId,
          afterScene: last.sceneId,
          beforeAt: before.at,
          afterAt: last.at,
          measures: measures,
        ),
      );
    }
    return out;
  }

  static int _cell(VhrBox b) {
    const n = ImintGrid.n;
    final c = ((b.x + b.w / 2) * n).floor().clamp(0, n - 1);
    final r = ((b.y + b.h / 2) * n).floor().clamp(0, n - 1);
    return ImintGrid.index(r, c);
  }

  static String _ymd(DateTime d) {
    final u = d.toUtc();
    String two(int x) => x.toString().padLeft(2, '0');
    return '${u.year}${two(u.month)}${two(u.day)}';
  }

  static double _median(List<double> v) {
    if (v.isEmpty) return 0;
    final s = [...v]..sort();
    final m = s.length ~/ 2;
    return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
  }

  static double _r1(num x) => double.parse(x.toStringAsFixed(1));
  static double _r2(num x) => double.parse(x.toStringAsFixed(2));
  static double _r4(num x) => double.parse(x.toStringAsFixed(4));

  static int _blockPx(double blockM, double mpp) => math.max(8, (blockM / mpp).round());

  /// Junta los píxeles [hot] (índices) a menos de [joinM] (distancia de
  /// tablero) en objetos. [score] da la fuerza de cada píxel.
  static List<CountBlob> _group(List<int> hot, int width, double mpp, double joinM, double Function(int i) score) {
    if (hot.isEmpty) return const [];
    final r = math.max(1, (joinM / mpp).round());
    final at = <int, int>{for (var k = 0; k < hot.length; k++) hot[k]: k};
    final parent = List<int>.generate(hot.length, (k) => k);
    int find(int k) {
      var a = k;
      while (parent[a] != a) {
        parent[a] = parent[parent[a]];
        a = parent[a];
      }
      return a;
    }

    for (var k = 0; k < hot.length; k++) {
      final x = hot[k] % width, y = hot[k] ~/ width;
      for (var dy = 0; dy <= r; dy++) {
        for (var dx = -r; dx <= r; dx++) {
          if (dy == 0 && dx <= 0) continue;
          final nx = x + dx;
          if (nx < 0 || nx >= width) continue;
          final j = at[(y + dy) * width + nx];
          if (j == null) continue;
          final a = find(k), b = find(j);
          if (a != b) parent[a] = b;
        }
      }
    }
    final groups = <int, List<int>>{};
    for (var k = 0; k < hot.length; k++) {
      (groups[find(k)] ??= []).add(hot[k]);
    }
    final px10 = mpp * mpp / 100;
    final out = <CountBlob>[];
    for (final g in groups.values) {
      var x0 = 1 << 30, y0 = 1 << 30, x1 = -1, y1 = -1;
      var sx = 0.0, sy = 0.0, sxx = 0.0, syy = 0.0, sxy = 0.0, peak = 0.0;
      for (final i in g) {
        final x = i % width, y = i ~/ width;
        x0 = math.min(x0, x);
        y0 = math.min(y0, y);
        x1 = math.max(x1, x);
        y1 = math.max(y1, y);
        sx += x;
        sy += y;
        sxx += x * x;
        syy += y * y;
        sxy += x * y;
        peak = math.max(peak, score(i));
      }
      final n = g.length;
      final mx = sx / n, my = sy / n;
      final a = sxx / n - mx * mx + 1 / 12, c = syy / n - my * my + 1 / 12, b = sxy / n - mx * my;
      final half = math.sqrt(((a - c) / 2) * ((a - c) / 2) + b * b);
      final l1 = (a + c) / 2 + half, l2 = math.max(1e-9, (a + c) / 2 - half);
      out.add(
        CountBlob(
          x0: x0,
          y0: y0,
          x1: x1,
          y1: y1,
          cx: mx,
          cy: my,
          pixels: n,
          area10: n * px10,
          strength: peak,
          elongation: math.sqrt(l1 / l2),
        ),
      );
    }
    return out;
  }
}

/// Fondo local: mediana (y MAD) de los grises de la máscara por bloques,
/// juntando cada bloque con sus 8 vecinos (unos 750 m de lado). Con pocos
/// píxeles, el de toda la máscara.
class _Background {
  _Background(this.width, int height, Uint8List value, bool Function(int i) use, this.block, {bool mad = false}) {
    bw = (width + block - 1) ~/ block;
    bh = (height + block - 1) ~/ block;
    final hist = List.generate(bw * bh, (_) => Int32List(256));
    final all = Int32List(256);
    for (var i = 0; i < value.length; i++) {
      if (!use(i)) continue;
      final b = (i ~/ width) ~/ block * bw + (i % width) ~/ block;
      hist[b][value[i]]++;
      all[value[i]]++;
    }
    final globalMed = _med(all);
    final globalMad = mad ? _mad(all, globalMed) : 0.0;
    medians = Float64List(bw * bh);
    mads = Float64List(bw * bh);
    final pool = Int32List(256);
    for (var by = 0; by < bh; by++) {
      for (var bx = 0; bx < bw; bx++) {
        pool.fillRange(0, 256, 0);
        var count = 0;
        for (var y = math.max(0, by - 1); y <= math.min(bh - 1, by + 1); y++) {
          for (var x = math.max(0, bx - 1); x <= math.min(bw - 1, bx + 1); x++) {
            final h = hist[y * bw + x];
            for (var g = 0; g < 256; g++) {
              if (h[g] == 0) continue;
              pool[g] += h[g];
              count += h[g];
            }
          }
        }
        final k = by * bw + bx;
        if (count < minCount) {
          medians[k] = globalMed;
          mads[k] = globalMad;
        } else {
          medians[k] = _med(pool);
          if (mad) mads[k] = _mad(pool, medians[k]);
        }
      }
    }
  }

  /// Píxeles mínimos para que un bloque (con sus vecinos) tenga fondo propio.
  static const minCount = 60;

  final int width;
  final int block;
  late final int bw, bh;
  late final Float64List medians, mads;

  double median(int x, int y) => medians[(y ~/ block) * bw + x ~/ block];
  double mad(int x, int y) => mads[(y ~/ block) * bw + x ~/ block];

  static double _med(Int32List h) {
    var total = 0;
    for (final c in h) {
      total += c;
    }
    if (total == 0) return 0;
    final half = (total - 1) / 2;
    var seen = 0;
    double? lo;
    for (var g = 0; g < h.length; g++) {
      if (h[g] == 0) continue;
      final next = seen + h[g];
      if (lo == null && next > half.floor()) lo = g.toDouble();
      if (next > half.ceil()) return (lo! + g) / 2;
      seen = next;
    }
    return lo ?? 0;
  }

  static double _mad(Int32List h, double med) {
    final dev = Int32List(256);
    for (var g = 0; g < 256; g++) {
      if (h[g] == 0) continue;
      dev[(g - med).abs().round().clamp(0, 255)] += h[g];
    }
    return _med(dev);
  }
}

// ──────────────────────────────────────────────────────────── Con red ──

/// Lo que dio el recuento de una pasada: el recuento o por qué no lo hay.
class CountOutcome {
  const CountOutcome({this.count, this.skip});
  final ObjectCount? count;
  final String? skip;
}

/// Baja las teselas de la máscara de una pasada y cuenta.
class ImintCounter {
  ImintCounter(WatchNet net, {this.cfg = const Count10mConfig(), this.maxTiles = defaultMaxTiles})
    : tiles = ImintTiles(net);
  final ImintTiles tiles;
  final Count10mConfig cfg;

  /// Teselas por pasada como mucho (las de más máscara primero; en los
  /// puertos, las de la zona portuaria): unos 0,5–1,2 MB de radar.
  final int maxTiles;
  static const defaultMaxTiles = 16;

  /// Para la máscara de agua de reserva (todo el recuadro, una sola vez).
  static const maxFallbackTiles = 36;

  List<TileSource> _sources(ImintPass pass, Map<String, String> params) => [
    for (final id in pass.items) PlanetaryComputer.tiles(pass.collection, id, params),
  ];

  /// Cuenta [cls] en [pass] dentro de [mask].
  Future<CountOutcome> count(ImintSite site, ImintPass pass, SiteMask mask, VhrClass cls) async {
    final chosen = mask.tiles(max: maxTiles).toSet();
    final cut = mask.cut(chosen);
    if (cut == null) return const CountOutcome(skip: 'la máscara está vacía');
    final mpp = WebMercator.metersPerPixel(site.lat, mask.grid.z.toDouble());
    bool need(int x, int y) => chosen.contains((x, y));
    if (pass.sensor == ImintSensor.s1) {
      final vv = await tiles.band(cut.window, _sources(pass, PlanetaryComputer.radarMeasure('vv')), need: need);
      final r = Count10m.radar(vv, cut.mask, mpp, cls, cfg: cfg);
      if (r.valid < cfg.minValid) {
        return CountOutcome(skip: 'la pasada solo cubre el ${(r.valid * 100).round()} % de la máscara');
      }
      return CountOutcome(
        count: Count10m.toCount(
          site: site,
          pass: pass,
          cls: cls,
          grid: mask.grid,
          window: cut.window,
          blobs: r.blobs,
          valid: r.valid,
          mpp: mpp,
          cfg: cfg,
        ),
      );
    }
    if (cls != VhrClass.largeAircraft) return const CountOutcome(skip: 'los barcos se cuentan solo con radar');
    final scl = await tiles.band(cut.window, _sources(pass, PlanetaryComputer.sclMeasure), need: need);
    final sky = Count10m.sky(scl, cut.mask);
    if (sky.valid < cfg.minValid) {
      return CountOutcome(skip: 'la pasada solo cubre el ${(sky.valid * 100).round()} % de las plataformas');
    }
    if (sky.clear < cfg.minClear) {
      return CountOutcome(
        skip: 'nubes, sombras o nieve en el ${((1 - sky.clear) * 100).round()} % de las plataformas',
      );
    }
    final red = await tiles.band(
      cut.window,
      _sources(pass, PlanetaryComputer.redMeasure(offset: pass.offset)),
      need: need,
    );
    final blobs = Count10m.optical(red, scl, cut.mask, mpp, cfg: cfg);
    return CountOutcome(
      count: Count10m.toCount(
        site: site,
        pass: pass,
        cls: cls,
        grid: mask.grid,
        window: cut.window,
        blobs: blobs,
        valid: sky.valid * sky.clear,
        mpp: mpp,
        cfg: cfg,
      ),
    );
  }

  /// Máscara de agua sin OpenStreetMap, de esta pasada: el SCL (clase agua)
  /// o el radar muy oscuro de todo el recuadro. Null si el recuadro necesita
  /// demasiadas teselas o la pasada no da una máscara clara.
  Future<SiteMask?> waterFrom(ImintSite site, ImintPass pass, DateTime now) async {
    final grid = Count10m.gridOf(site);
    if (grid.tiles.length > maxFallbackTiles) return null;
    if (pass.sensor == ImintSensor.s1) {
      final vv = await tiles.band(grid, _sources(pass, PlanetaryComputer.radarMeasure('vv')));
      return PassMasks.fromRadar(site, grid, vv, now);
    }
    final scl = await tiles.band(grid, _sources(pass, PlanetaryComputer.sclMeasure));
    return PassMasks.fromScl(site, grid, scl, now);
  }
}

// ─────────────────────────────────────────────────────────── Almacén ──

/// Los recuentos en el almacén del vigía, compactos: cada recuadro son 10
/// bytes (x, y, ancho y alto en 16 bits, confianza y marcas) en base64.
abstract final class CountCodec {
  static Map<String, Object?> encode(ObjectCount c) {
    final b = ByteData(c.boxes.length * 10);
    int q(double v) => (v.clamp(-0.5, 1.5) * 32767 + 16384).round().clamp(0, 65535);
    for (var k = 0; k < c.boxes.length; k++) {
      final x = c.boxes[k];
      b
        ..setUint16(k * 10, q(x.x), Endian.little)
        ..setUint16(k * 10 + 2, q(x.y), Endian.little)
        ..setUint16(k * 10 + 4, q(x.w), Endian.little)
        ..setUint16(k * 10 + 6, q(x.h), Endian.little)
        ..setUint8(k * 10 + 8, (x.conf * 100).round().clamp(0, 100))
        ..setUint8(
          k * 10 + 9,
          (x.status == VhrBoxStatus.rejected ? 1 : 0) |
              (x.by == Count10m.byOptical ? 2 : (x.by == Count10m.byBoth ? 4 : 0)),
        );
    }
    return {
      'i': c.sceneId,
      't': c.at.toUtc().toIso8601String(),
      's': c.sensor.name,
      'k': c.cls.name,
      'tr': ?c.track,
      'n': c.count,
      'v': (c.valid * 1000).round(),
      'j': ?c.joinedScene,
      if (c.boxes.isNotEmpty) 'b': base64Encode(b.buffer.asUint8List()),
    };
  }

  static ObjectCount? decode(String siteId, Object? j) {
    if (j is! Map || j['i'] is! String) return null;
    final at = DateTime.tryParse('${j['t']}');
    final sensor = ImintSensor.values.where((s) => s.name == j['s']).firstOrNull;
    final cls = VhrClass.values.where((c) => c.name == j['k']).firstOrNull;
    if (at == null || sensor == null || cls == null) return null;
    final boxes = <VhrBox>[];
    final raw = j['b'];
    if (raw is String) {
      final Uint8List bytes;
      try {
        bytes = base64Decode(raw);
      } on FormatException {
        return null;
      }
      final b = ByteData.sublistView(bytes);
      double q(int off) => (b.getUint16(off, Endian.little) - 16384) / 32767;
      for (var k = 0; k + 9 < bytes.length; k += 10) {
        final flags = b.getUint8(k + 9);
        final by = (flags & 2) != 0 ? Count10m.byOptical : ((flags & 4) != 0 ? Count10m.byBoth : Count10m.byRadar);
        final rejected = (flags & 1) != 0;
        boxes.add(
          VhrBox(
            id: '${by == Count10m.byOptical ? 'o' : 'r'}${boxes.length + 1}',
            cls: cls,
            x: Count10m._r4(q(k)),
            y: Count10m._r4(q(k + 2)),
            w: Count10m._r4(q(k + 4)),
            h: Count10m._r4(q(k + 6)),
            conf: b.getUint8(k + 8) / 100,
            by: by,
            status: rejected ? VhrBoxStatus.rejected : VhrBoxStatus.proposed,
            note: rejected ? Count10m.fixedNote : null,
          ),
        );
      }
    }
    return ObjectCount(
      siteId: siteId,
      sceneId: j['i'] as String,
      at: at,
      sensor: sensor,
      cls: cls,
      count: (j['n'] as num?)?.toInt() ?? boxes.where((b) => b.status != VhrBoxStatus.rejected).length,
      boxes: boxes,
      track: j['tr'] as String?,
      valid: ((j['v'] as num?) ?? 1000) / 1000,
      joinedScene: j['j'] as String?,
    );
  }
}
