/// Detección de cambios del vigía por satélite (Dart puro, sin red).
///
/// Sigue la sección 4 de `docs/IMINT.md`, inspirada en el Pixel-Wise T-Test
/// de Ballinger sobre Sentinel-1 y en la detección por celdas y por órbita:
///
///  1. Una serie por `seriesKey` (cada órbita de radar aparte; el óptico en
///     una sola).
///  2. Cada celda se mide relativa a la mediana del recuadro en su pasada:
///     la lluvia, la helada o la nieve húmeda, que tocan todo el recuadro,
///     no cuentan como cambio.
///  3. Línea base: pasadas de entre 120 y 14 días antes de la última (al
///     menos 5). Ventana reciente: las 2 o 3 últimas.
///  4. Por celda, desviación robusta (mediana y MAD) y t de Welch. Hay cambio
///     si las dos pasan de 3, si se ve en al menos 2 pasadas recientes y si
///     lo apoyan celdas vecinas (o la magnitud es muy grande).
///  5. Fecha de inicio por CUSUM.
///  6. Óptico: se compara también con la misma época del año anterior.
///  7. Clasificación, nivel y confianza según las reglas del diseño.
///
/// Cada [SiteChange] lleva una frase determinista y los números en los que se
/// apoya: los únicos que la IA podrá citar.
library;

import 'dart:math' as math;

import 'imint.dart';

/// Ajustes de la detección. Los valores por defecto son los del diseño.
class ImintDetectConfig {
  const ImintDetectConfig({
    this.baselineDays = 120,
    this.gapDays = 14,
    this.minBaseline = 5,
    this.recentMax = 3,
    this.minPersist = 2,
    this.zMin = 3,
    this.tMin = 3,
    this.zRelax = 2,
    this.zStrong = 6,
    this.minCells = 16,
    this.minValid = 0.3,
    this.maxCloud = 0.6,
    this.maxSnow = 0.3,
    this.seasonDays = 30,
    this.staleDays = 45,
  });

  /// La línea base empieza tantos días antes de la última pasada…
  final int baselineDays;

  /// …y acaba tantos días antes: lo más nuevo es la ventana reciente.
  final int gapDays;

  /// Pasadas mínimas en la línea base.
  final int minBaseline;

  /// Pasadas de la ventana reciente (las últimas).
  final int recentMax;

  /// Pasadas recientes en las que se tiene que ver el cambio.
  final int minPersist;

  /// Umbrales de la desviación robusta y de la t de Welch.
  final double zMin;
  final double tMin;

  /// Umbral rebajado de las celdas vecinas que apoyan un cambio.
  final double zRelax;

  /// Desviación con la que basta una sola celda.
  final double zStrong;

  /// Celdas con dato que hacen falta para la mediana del recuadro.
  final int minCells;

  /// Pasadas que no se usan: poca cobertura, muchas nubes o nieve.
  final double minValid;
  final double maxCloud;
  final double maxSnow;

  /// Óptico: margen en días para buscar la misma época del año anterior.
  final int seasonDays;

  /// Si la última pasada tiene más días que esto, la serie no se evalúa.
  final int staleDays;
}

/// Detecta cambios duraderos en la serie de pasadas de un sitio.
///
/// Uso típico, en cada vuelta del vigía:
///
/// ```dart
/// final nuevos = ImintDetector.detect(sitio, medidas, now: ahora);
/// final todos = ImintDetector.merge(conocidos, nuevos, now: ahora);
/// ```
abstract final class ImintDetector {
  /// Los cambios que se ven hoy en [site], de mayor a menor confianza.
  ///
  /// [series] puede mezclar órbitas y sensores: se separa por `seriesKey`.
  /// Las medidas de otros sitios o posteriores a [now] se ignoran.
  static List<SiteChange> detect(
    ImintSite site,
    List<SceneMeasure> series, {
    DateTime? now,
    ImintDetectConfig config = const ImintDetectConfig(),
  }) {
    final clock = (now ?? DateTime.now()).toUtc();
    final groups = <String, List<SceneMeasure>>{};
    for (final m in series) {
      if (m.siteId != site.id || m.at.toUtc().isAfter(clock)) continue;
      groups.putIfAbsent(m.seriesKey, () => []).add(m);
    }
    final found = <_Found>[];
    for (final key in groups.keys.toList()..sort()) {
      final list = groups[key]!;
      final wide = _Run.of(site, key, list, clock, config, config.recentMax)?.find() ?? const <_Found>[];
      found.addAll(wide);
      // Con 3 pasadas recientes, un cambio que solo se ve en las 2 últimas no
      // llega nunca a t = 3: se mira también la ventana de 2.
      if (config.recentMax <= config.minPersist) continue;
      final narrow = _Run.of(site, key, list, clock, config, config.minPersist)?.find() ?? const <_Found>[];
      for (final f in narrow) {
        if (!wide.any((g) => g.group == f.group && g.cells.any(f.cells.contains))) found.add(f);
      }
    }
    // Acuerdo entre órbitas, o entre radar y óptico, en las mismas celdas.
    for (final f in found) {
      f.agree = {
        for (final g in found)
          if (g.key != f.key && g.group == f.group && g.cells.any(f.cells.contains)) g.key,
      }.length;
    }
    final cellHa = cellAreaHa(site);
    final out = [for (final f in found) _build(site, f, cellHa)];
    out.sort((a, b) {
      final c = b.confidence.compareTo(a.confidence);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
    return out;
  }

  /// Une los cambios [fresh] de esta vuelta con los ya conocidos.
  ///
  /// Un cambio nuevo es el mismo que uno conocido si tiene su id, o si es del
  /// mismo sitio, tipo, sensor y órbita y comparte celdas: entonces conserva
  /// el id y la fecha de inicio (`since`) del conocido y actualiza la última
  /// confirmación (`at`), las celdas y los números. Los conocidos que no se
  /// vuelven a ver se quedan como estaban. Con [now], se quitan los que
  /// llevan más de [keepDays] sin confirmarse. Lo más reciente, primero.
  static List<SiteChange> merge(
    List<SiteChange> known,
    List<SiteChange> fresh, {
    DateTime? now,
    int keepDays = 60,
  }) {
    final out = <String, SiteChange>{for (final k in known) k.id: k};
    final taken = <String>{};
    for (final f in fresh) {
      var match = out[f.id];
      if (match == null || taken.contains(match.id)) {
        match = null;
        var best = 0;
        for (final k in out.values) {
          if (taken.contains(k.id) || !_same(k, f)) continue;
          final common = k.cells.where(f.cells.contains).length;
          if (common > best) {
            best = common;
            match = k;
          }
        }
      }
      if (match == null) {
        out[f.id] = f;
        taken.add(f.id);
      } else {
        out[match.id] = _carry(match, f);
        taken.add(match.id);
      }
    }
    var list = out.values.toList();
    if (now != null) {
      final cut = now.toUtc().subtract(Duration(days: keepDays));
      list = [for (final c in list) if (!c.at.isBefore(cut)) c];
    }
    list.sort((a, b) {
      final c = b.at.compareTo(a.at);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
    return list;
  }

  /// Id estable: el mismo cambio en vueltas sucesivas da el mismo id.
  static String idFor(String siteId, ChangeKind kind, String seriesKey, List<int> cells) {
    final sorted = [...cells]..sort();
    return '$siteId:${kind.name}:$seriesKey:${_fnv(sorted.join(','))}';
  }

  /// Hectáreas de una celda del recuadro del sitio.
  static double cellAreaHa(ImintSite site) {
    final sideKm = 2 * site.halfKm / ImintGrid.n;
    return sideKm * sideKm * 100;
  }

  /// Nivel según el diseño: «importante» si es del lado ruso o bielorruso,
  /// sitio militar, al menos 10 ha y confianza de 0,7 o más; «vigilar» con
  /// confianza de 0,5 o más; «para saber» el resto.
  static ChangeLevel levelFor(ImintSite site, double areaHa, double confidence) {
    final hostile = site.side == ImintSide.russia || site.side == ImintSide.belarus;
    if (hostile && _military.contains(site.kind) && areaHa >= 10 && confidence >= 0.7) {
      return ChangeLevel.warning;
    }
    return confidence >= 0.5 ? ChangeLevel.watch : ChangeLevel.info;
  }

  /// La frase del cambio, rehecha a partir de sus campos y medidas.
  static String summarize(SiteChange c) => isCount(c)
      ? countSentence(c.kind, c.sensor, c.since, c.at, c.measures)
      : _sentence(
          c.kind,
          c.sensor,
          c.since,
          c.at,
          c.cells,
          c.areaHa,
          (c.measures['passes'] ?? 0).toInt(),
          up: (c.measures['z'] ?? 1) >= 0,
        );

  /// ¿Sale de un recuento a 10 m (aviones grandes o barcos) y no de las celdas?
  static bool isCount(SiteChange c) => c.kind == ChangeKind.aircraft || c.measures.containsKey('ahora');

  /// La frase de un cambio de recuento a 10 m, con sus medidas: «base»
  /// (mediana de la línea base), «ahora» (última pasada), «delta» y «passes»
  /// (pasadas seguidas que lo confirman).
  static String countSentence(ChangeKind kind, ImintSensor sensor, DateTime since, DateTime at, Map<String, num> m) {
    final d = since.toUtc();
    final date = d.year == at.toUtc().year ? '${d.day}/${d.month}' : '${d.day}/${d.month}/${d.year}';
    final now = (m['ahora'] ?? 0).toInt();
    final base = m['base'] ?? 0;
    final delta = m['delta'] ?? now - base;
    final passes = (m['passes'] ?? 0).toInt();
    final what = kind == ChangeKind.ships ? 'barcos en el agua del puerto' : 'aviones grandes (30 m o más) en las plataformas';
    final by = switch ((sensor == ImintSensor.s1, passes == 1)) {
      (true, true) => 'pasada de radar lo confirma',
      (true, false) => 'pasadas de radar lo confirman',
      (false, true) => 'pasada óptica lo confirma',
      (false, false) => 'pasadas ópticas lo confirman',
    };
    final b = base == base.roundToDouble() ? '${base.round()}' : base.toStringAsFixed(1).replaceAll('.', ',');
    return 'Desde el $date hay ${delta >= 0 ? 'más' : 'menos'} $what, contados a 10 m: $now en la última pasada '
        'frente a una mediana de $b en las de referencia ($passes $by).';
  }

  static String _sentence(
    ChangeKind kind,
    ImintSensor sensor,
    DateTime since,
    DateTime at,
    List<int> cells,
    double areaHa,
    int passes, {
    required bool up,
  }) {
    final d = since.toUtc();
    final date = d.year == at.toUtc().year ? '${d.day}/${d.month}' : '${d.day}/${d.month}/${d.year}';
    final radar = sensor == ImintSensor.s1;
    final what = switch (kind) {
      ChangeKind.vehiclesUp => 'sube la señal de metal',
      ChangeKind.vehiclesDown => 'baja la señal de metal',
      ChangeKind.construction => radar ? 'sube la señal de radar de estructuras' : 'aparece suelo construido o removido',
      ChangeKind.clearing => 'desaparece la vegetación',
      ChangeKind.ships => up ? 'aumentan los ecos de barcos en el agua' : 'disminuyen los ecos de barcos en el agua',
      ChangeKind.aircraft => up ? 'hay más aviones grandes en las plataformas' : 'hay menos aviones grandes en las plataformas',
      ChangeKind.flooding => 'aparece agua',
      ChangeKind.burn => 'aparece una zona quemada',
      ChangeKind.other => 'cambia la señal',
    };
    final by = switch ((radar, passes == 1)) {
      (true, true) => 'pasada de radar lo confirma',
      (true, false) => 'pasadas de radar lo confirman',
      (false, true) => 'pasada óptica lo confirma',
      (false, false) => 'pasadas ópticas lo confirman',
    };
    return 'Desde el $date $what ${where(cells)} del recuadro '
        '(unas ${_haText(areaHa)} ha, $passes $by).';
  }

  /// Dónde caen las celdas: «al noreste», «al sur», «en el centro»…
  ///
  /// Como `ImintGrid.where`, pero con los compuestos bien escritos
  /// (noreste, noroeste, sureste, suroeste).
  static String where(Iterable<int> cells) {
    final list = cells.toList();
    if (list.isEmpty) return 'en el recuadro';
    var r = 0.0, c = 0.0;
    for (final i in list) {
      final (a, b) = ImintGrid.rowCol(i);
      r += a;
      c += b;
    }
    r /= list.length;
    c /= list.length;
    const third = ImintGrid.n / 3;
    final ns = r < third ? 'nor' : (r >= 2 * third ? 'sur' : '');
    final ew = c < third ? 'oeste' : (c >= 2 * third ? 'este' : '');
    if (ns.isEmpty && ew.isEmpty) return 'en el centro';
    if (ns.isEmpty) return 'al $ew';
    if (ew.isEmpty) return ns == 'nor' ? 'al norte' : 'al sur';
    return 'al $ns$ew';
  }

  static String _haText(double ha) {
    if (ha >= 20) return '${(ha / 10).round() * 10}';
    return '${math.max(1, ha.round())}';
  }

  static SiteChange _build(ImintSite site, _Found f, double cellHa) {
    final conf = _r2(math.min(0.98, f.confidence + 0.1 * math.min(f.agree, 2)));
    final ha = _r1(f.cells.length * cellHa);
    return SiteChange(
      id: idFor(site.id, f.kind, f.key, f.cells),
      siteId: site.id,
      kind: f.kind,
      level: levelFor(site, ha, conf),
      sensor: f.sensor,
      track: f.track,
      since: f.since,
      at: f.at,
      cells: f.cells,
      areaHa: ha,
      magnitude: _r1(f.z),
      confidence: conf,
      summary: _sentence(f.kind, f.sensor, f.since, f.at, f.cells, ha, f.passes, up: f.sign > 0),
      beforeScene: f.before?.m.sceneId,
      afterScene: f.after?.m.sceneId,
      beforeAt: f.before?.at,
      afterAt: f.after?.at,
      measures: {...f.measures, if (f.agree > 0) 'agree': f.agree},
    );
  }

  static bool _same(SiteChange a, SiteChange b) =>
      a.siteId == b.siteId && a.kind == b.kind && a.sensor == b.sensor && a.track == b.track;

  static SiteChange _carry(SiteChange old, SiteChange f) {
    final at = f.at.isAfter(old.at) ? f.at : old.at;
    final passes = math.max((old.measures['passes'] ?? 0).toInt(), (f.measures['passes'] ?? 0).toInt());
    return SiteChange(
      id: old.id,
      siteId: f.siteId,
      kind: f.kind,
      level: f.level,
      sensor: f.sensor,
      track: f.track,
      since: old.since,
      at: at,
      cells: f.cells,
      areaHa: f.areaHa,
      magnitude: f.magnitude,
      confidence: f.confidence,
      summary: isCount(f)
          ? countSentence(f.kind, f.sensor, old.since, at, {...f.measures, 'passes': passes})
          : _sentence(f.kind, f.sensor, old.since, at, f.cells, f.areaHa, passes, up: (f.measures['z'] ?? 1) >= 0),
      beforeScene: old.beforeScene ?? f.beforeScene,
      afterScene: f.afterScene,
      beforeAt: old.beforeAt ?? f.beforeAt,
      afterAt: f.afterAt,
      measures: {...f.measures, 'passes': passes},
    );
  }

  /// Sitios militares (los nudos ferroviarios cuentan: por ahí llega el
  /// material).
  static const _military = {
    SiteKind.base,
    SiteKind.trainingGround,
    SiteKind.storageDepot,
    SiteKind.airfield,
    SiteKind.navalBase,
    SiteKind.railHub,
    SiteKind.borderWorks,
    SiteKind.newCompound,
  };
}

/// El catálogo de sitios (`assets/imint/sites.json`).
abstract final class ImintCatalog {
  static const asset = 'assets/imint/sites.json';

  /// Lee el catálogo: una lista de sitios o un objeto con la lista en
  /// `sites`. Las entradas malas (sin id, zona o coordenadas válidas, o con
  /// el id repetido) se ignoran.
  static List<ImintSite> parse(Object? json) {
    final list = json is Map ? json['sites'] : json;
    if (list is! List) return const [];
    final seen = <String>{};
    final out = <ImintSite>[];
    for (final e in list) {
      ImintSite? s;
      try {
        s = ImintSite.fromJson(e);
      } on TypeError {
        continue;
      }
      if (s == null || s.id.trim().isEmpty || s.name.trim().isEmpty) continue;
      if (!s.lat.isFinite || !s.lon.isFinite || s.lat.abs() > 90 || s.lon.abs() > 180) continue;
      if (!(s.halfKm > 0 && s.halfKm <= 25)) continue;
      if (!seen.add(s.id)) continue;
      out.add(s);
    }
    return out;
  }
}

// ──────────────────────────────────────────────────────────── Interno ──

/// Canales de [SceneMeasure]: main, bright y aux.
const _main = 0;
const _bright = 1;
const _aux = 2;

/// Suelo de ruido y cambio mínimo de un canal.
class _Spec {
  const _Spec(this.floor, this.minDelta);
  final double floor;
  final double minDelta;
}

/// Radar: VV en dB, fracción de metal, VH en dB.
const _radarSpecs = [_Spec(0.5, 1.5), _Spec(0.01, 0.04), _Spec(0.5, 1.5)];

/// Óptico: NDVI y fracción de suelo (la textura depende del recuadro).
const _ndviSpec = _Spec(0.03, 0.12);
const _soilSpec = _Spec(0.02, 0.1);

/// Una celda con NDVI de base a partir de esto tenía vegetación.
const _vegNdvi = 0.3;

/// Radar: el agua queda al menos tantos dB por debajo de la tierra.
const _waterDb = 6.0;

/// Sentido del cambio que se busca.
enum _Dir { up, down, loss, build }

/// Qué canales (y en qué sentido) delatan cada tipo de cambio.
class _Mode {
  const _Mode(this.dir, this.channels, {this.vegetated});
  final _Dir dir;
  final List<(int, int)> channels;

  /// Óptico: solo celdas con vegetación antes (true) o sin ella (false).
  final bool? vegetated;
}

const _radarModes = [
  _Mode(_Dir.up, [(_bright, 1), (_main, 1)]),
  _Mode(_Dir.down, [(_bright, -1), (_main, -1)]),
];

const _opticalModes = [
  _Mode(_Dir.loss, [(_main, -1), (_bright, 1)], vegetated: true),
  _Mode(_Dir.build, [(_bright, 1), (_aux, 1)], vegetated: false),
];

/// Sitios donde subir el radar en tierra es material (si no, es obra).
const _materialKinds = {
  SiteKind.base,
  SiteKind.trainingGround,
  SiteKind.storageDepot,
  SiteKind.railHub,
  SiteKind.airfield,
  SiteKind.navalBase,
  SiteKind.port,
};

/// Una pasada normalizada: crudo y relativo a la mediana del recuadro.
class _Pass {
  _Pass(this.m, this.raw, this.rel);
  final SceneMeasure m;

  /// Por canal y por celda.
  final List<List<double?>> raw;
  final List<List<double?>> rel;

  DateTime get at => m.at.toUtc();
}

/// Lo calculado en una celda y un canal.
class _Stat {
  _Stat({
    required this.base,
    required this.scale,
    required this.delta,
    required this.z,
    required this.zs,
    required this.t,
    required this.recentRel,
    required this.baseRaw,
    required this.recentRaw,
  });

  /// Mediana de la línea base (relativa al recuadro).
  final double base;

  /// Desviación robusta de la base (1,4826 × MAD, con suelo de ruido).
  final double scale;

  /// Mediana reciente menos mediana de la base.
  final double delta;

  /// Mediana de las desviaciones recientes, y cada una.
  final double z;
  final List<double> zs;

  /// t de Welch entre base y recientes.
  final double t;

  final double recentRel;
  final double? baseRaw;
  final double? recentRaw;
}

/// Un cambio encontrado en una serie, antes de darle forma.
class _Found {
  _Found({
    required this.key,
    required this.sensor,
    required this.track,
    required this.kind,
    required this.sign,
    required this.cells,
    required this.since,
    required this.at,
    required this.z,
    required this.confidence,
    required this.passes,
    required this.before,
    required this.after,
    required this.measures,
  });
  final String key;
  final ImintSensor sensor;
  final String? track;
  final ChangeKind kind;
  final int sign;
  final List<int> cells;
  final DateTime since;
  final DateTime at;
  final double z;
  final double confidence;
  final int passes;
  final _Pass? before;
  final _Pass? after;
  final Map<String, num> measures;

  /// Otras series que ven lo mismo en las mismas celdas.
  int agree = 0;

  /// Para el acuerdo: «aparece algo», «se va algo», agua, barcos…
  String get group => switch (kind) {
    ChangeKind.vehiclesUp || ChangeKind.construction || ChangeKind.clearing => 'aparece',
    ChangeKind.vehiclesDown => 'se va',
    ChangeKind.ships => 'barcos$sign',
    _ => kind.name,
  };
}

/// Una serie (un sitio y un `seriesKey`) lista para evaluar.
class _Run {
  _Run({
    required this.site,
    required this.key,
    required this.sensor,
    required this.track,
    required this.cfg,
    required this.window,
    required this.base,
    required this.recent,
    required this.lastYear,
    required this.specs,
    required this.auxRef,
  }) : stats = [
         for (var ch = 0; ch < 3; ch++)
           [for (var i = 0; i < ImintGrid.cells; i++) _stat(base, recent, ch, i, specs[ch], cfg)],
       ];

  final ImintSite site;
  final String key;
  final ImintSensor sensor;
  final String? track;
  final ImintDetectConfig cfg;

  /// Pasadas desde el inicio de la línea base hasta la última.
  final List<_Pass> window;
  final List<_Pass> base;
  final List<_Pass> recent;

  /// Óptico: pasadas de la misma época del año anterior.
  final List<_Pass> lastYear;
  final List<_Spec?> specs;

  /// Óptico: textura típica del recuadro (para expresar su cambio en %).
  final double? auxRef;

  /// Por canal y por celda.
  final List<List<_Stat?>> stats;

  bool get optical => sensor == ImintSensor.s2;

  static _Run? of(
    ImintSite site,
    String key,
    List<SceneMeasure> raw,
    DateTime now,
    ImintDetectConfig cfg,
    int recentMax,
  ) {
    final sensor = raw.first.sensor;
    // Una medida por escena (la última que llegó), en orden de fecha.
    final byScene = <String, SceneMeasure>{for (final m in raw) m.sceneId: m};
    final passes = [
      for (final m in byScene.values)
        if (_usable(m, cfg)) ?_pass(m, cfg),
    ]..sort((a, b) => a.at.compareTo(b.at));
    if (passes.length < cfg.minBaseline + cfg.minPersist) return null;
    final last = passes.last.at;
    if (now.difference(last).inDays > cfg.staleDays) return null;
    final cutoff = last.subtract(Duration(days: cfg.gapDays));
    final start = last.subtract(Duration(days: cfg.baselineDays));
    final newer = [for (final p in passes) if (p.at.isAfter(cutoff)) p];
    final recent = newer.length > recentMax ? newer.sublist(newer.length - recentMax) : newer;
    final base = [for (final p in passes) if (!p.at.isBefore(start) && !p.at.isAfter(cutoff)) p];
    if (recent.length < cfg.minPersist || base.length < cfg.minBaseline) return null;
    final optical = sensor == ImintSensor.s2;
    final yearAgo = last.subtract(const Duration(days: 365));
    final lastYear = optical
        ? [for (final p in passes) if (p.at.difference(yearAgo).inDays.abs() <= cfg.seasonDays) p]
        : const <_Pass>[];
    final auxValues = [for (final p in base) ...p.raw[_aux].nonNulls];
    final auxRef = optical && auxValues.isNotEmpty ? _median(auxValues) : null;
    final List<_Spec?> specs = optical
        ? [_ndviSpec, _soilSpec, auxRef == null || auxRef <= 0 ? null : _Spec(math.max(1e-6, 0.1 * auxRef), 0.3 * auxRef)]
        : _radarSpecs;
    return _Run(
      site: site,
      key: key,
      sensor: sensor,
      track: raw.first.track,
      cfg: cfg,
      window: [for (final p in passes) if (!p.at.isBefore(start)) p],
      base: base,
      recent: recent,
      lastYear: lastYear,
      specs: specs,
      auxRef: auxRef,
    );
  }

  static bool _usable(SceneMeasure m, ImintDetectConfig cfg) {
    if (m.valid < cfg.minValid) return false;
    if (m.sensor == ImintSensor.s2 && (m.cloud > cfg.maxCloud || m.snow > cfg.maxSnow)) return false;
    return true;
  }

  /// Normaliza una pasada: cada celda menos la mediana del recuadro.
  static _Pass? _pass(SceneMeasure m, ImintDetectConfig cfg) {
    final raw = [
      for (final ch in [m.main, m.bright, m.aux])
        [for (var i = 0; i < ImintGrid.cells; i++) _finite(i < ch.length ? ch[i] : null)],
    ];
    final rel = <List<double?>>[];
    for (final ch in raw) {
      final values = ch.nonNulls.toList();
      if (values.length < cfg.minCells) {
        rel.add(List<double?>.filled(ImintGrid.cells, null));
        continue;
      }
      final med = _median(values);
      rel.add([for (final v in ch) v == null ? null : v - med]);
    }
    if (rel[_main].every((v) => v == null)) return null;
    return _Pass(m, raw, rel);
  }

  static _Stat? _stat(List<_Pass> base, List<_Pass> recent, int ch, int cell, _Spec? spec, ImintDetectConfig cfg) {
    if (spec == null) return null;
    final b = [for (final p in base) ?p.rel[ch][cell]];
    final r = [for (final p in recent) ?p.rel[ch][cell]];
    if (b.length < cfg.minBaseline || r.length < cfg.minPersist) return null;
    final med = _median(b);
    final scale = math.max(1.4826 * _median([for (final x in b) (x - med).abs()]), spec.floor);
    final braw = [for (final p in base) ?p.raw[ch][cell]];
    final rraw = [for (final p in recent) ?p.raw[ch][cell]];
    final recentMed = _median(r);
    return _Stat(
      base: med,
      scale: scale,
      delta: recentMed - med,
      z: _median([for (final x in r) (x - med) / scale]),
      zs: [for (final x in r) (x - med) / scale],
      t: _welch(b, r, spec.floor),
      recentRel: recentMed,
      baseRaw: braw.isEmpty ? null : _median(braw),
      recentRaw: rraw.isEmpty ? null : _median(rraw),
    );
  }

  bool _strict(_Stat s, int sign, _Spec spec) =>
      sign * s.z >= cfg.zMin &&
      sign * s.t >= cfg.tMin &&
      s.zs.where((z) => sign * z >= cfg.zMin).length >= cfg.minPersist &&
      sign * s.delta >= spec.minDelta;

  bool _relaxed(_Stat s, int sign, _Spec spec) =>
      sign * s.z >= cfg.zRelax &&
      s.zs.where((z) => sign * z >= cfg.zRelax).length >= cfg.minPersist &&
      sign * s.delta >= spec.minDelta / 2;

  bool _gate(_Mode mode, int cell) {
    final veg = mode.vegetated;
    if (veg == null) return true;
    final ndvi = stats[_main][cell]?.baseRaw;
    if (ndvi == null) return false;
    return veg ? ndvi >= _vegNdvi : ndvi < _vegNdvi;
  }

  List<_Found> find() {
    final out = <_Found>[];
    for (final mode in optical ? _opticalModes : _radarModes) {
      final seeds = <int>[];
      final ok = <int>{};
      for (var i = 0; i < ImintGrid.cells; i++) {
        if (!_gate(mode, i)) continue;
        var strict = false, relaxed = false;
        for (final (ch, sign) in mode.channels) {
          final st = stats[ch][i];
          final spec = specs[ch];
          if (st == null || spec == null) continue;
          if (_strict(st, sign, spec)) strict = true;
          if (_relaxed(st, sign, spec)) relaxed = true;
        }
        if (strict) seeds.add(i);
        if (strict || relaxed) ok.add(i);
      }
      final seen = <int>{};
      for (final seed in seeds) {
        if (seen.contains(seed)) continue;
        final f = _component(mode, _grow(seed, ok, seen));
        if (f != null) out.add(f);
      }
    }
    return out;
  }

  /// Celdas unidas (8 vecinas) a partir de una semilla.
  static List<int> _grow(int seed, Set<int> ok, Set<int> seen) {
    final comp = <int>[];
    final queue = [seed];
    seen.add(seed);
    while (queue.isNotEmpty) {
      final c = queue.removeLast();
      comp.add(c);
      final (row, col) = ImintGrid.rowCol(c);
      for (var dr = -1; dr <= 1; dr++) {
        for (var dc = -1; dc <= 1; dc++) {
          final r = row + dr, k = col + dc;
          if (r < 0 || k < 0 || r >= ImintGrid.n || k >= ImintGrid.n) continue;
          final nb = ImintGrid.index(r, k);
          if (ok.contains(nb) && seen.add(nb)) queue.add(nb);
        }
      }
    }
    return comp..sort();
  }

  _Found? _component(_Mode mode, List<int> cells) {
    // Canal principal: el que más empuja en el sentido buscado.
    var best = 0.0;
    var primary = -1;
    var sign = 1;
    for (final (ch, s) in mode.channels) {
      var score = 0.0;
      for (final i in cells) {
        final st = stats[ch][i];
        if (st != null && s * st.z > 0) score += s * st.z;
      }
      if (score > best) {
        best = score;
        primary = ch;
        sign = s;
      }
    }
    if (primary < 0) return null;
    final spec = specs[primary]!;
    final cellStats = [for (final i in cells) ?stats[primary][i]];
    if (cellStats.isEmpty) return null;
    final zMag = sign * _mean([for (final s in cellStats) s.z]);
    // Una sola celda solo vale si la magnitud es muy grande.
    if (cells.length < 2 && zMag < cfg.zStrong) return null;

    double? zAt(_Pass p) {
      var sum = 0.0;
      var n = 0;
      for (final i in cells) {
        final st = stats[primary][i];
        final v = p.rel[primary][i];
        if (st == null || v == null) continue;
        sum += sign * (v - st.base) / st.scale;
        n++;
      }
      return n == 0 ? null : sum / n;
    }

    final recentZ = [for (final p in recent) ?zAt(p)];
    final persisted = recentZ.where((z) => z >= cfg.zMin).length;
    if (persisted < cfg.minPersist) return null;

    // Óptico: si la misma época del año pasado ya era así, es la estación.
    double? vsYear;
    if (lastYear.length >= 2) {
      final d = <double>[];
      for (final i in cells) {
        final r = [for (final p in recent) ?p.rel[primary][i]];
        final y = [for (final p in lastYear) ?p.rel[primary][i]];
        if (r.isNotEmpty && y.isNotEmpty) d.add(_median(r) - _median(y));
      }
      if (d.isNotEmpty && d.length * 2 >= cells.length) {
        vsYear = _mean(d);
        if (sign * vsYear < spec.minDelta / 2) return null;
      }
    }

    // Fecha de inicio: CUSUM sobre la serie de las celdas afectadas.
    final xs = <(_Pass, double)>[];
    for (final p in window) {
      final z = zAt(p);
      if (z != null) xs.add((p, z));
    }
    var since = recent.first.at;
    if (xs.length >= 3) {
      final mean = _mean([for (final (_, z) in xs) z]);
      var c = 0.0;
      var low = double.infinity;
      var cut = 0;
      for (var k = 0; k < xs.length - 1; k++) {
        c += xs[k].$2 - mean;
        if (c < low) {
          low = c;
          cut = k;
        }
      }
      since = xs[cut + 1].$1.at;
    }
    final firstSeen = [for (final (p, z) in xs) if (recent.contains(p) && z >= cfg.zMin) p].firstOrNull;
    if (firstSeen != null && since.isAfter(firstSeen.at)) since = firstSeen.at;
    final confirm = [for (final (p, z) in xs) if (!p.at.isBefore(since) && z >= cfg.zMin) p];

    bool covers(_Pass p) => cells.where((i) => p.raw[primary][i] != null).length * 2 >= cells.length;
    final before = [for (final p in window) if (p.at.isBefore(since) && covers(p)) p].lastOrNull;
    final after = [for (final p in recent) if (covers(p)) p].lastOrNull;

    final kind = _classify(mode, cells);

    // Confianza: persistencia, celdas, magnitud (el acuerdo se suma luego).
    final p = math.min(1.0, persisted / cfg.recentMax);
    final amount = math.min(1.0, cells.length / 4);
    final strength = math.min(1.0, math.max(0.0, (zMag - cfg.zMin) / 5));
    var conf = 0.2 + 0.3 * p + 0.2 * amount + 0.2 * strength;
    if (base.length < 8) conf *= 0.9;
    if (optical && vsYear == null) conf = math.min(conf, 0.6);

    return _Found(
      key: key,
      sensor: sensor,
      track: track,
      kind: kind,
      sign: sign,
      cells: cells,
      since: since,
      at: confirm.isEmpty ? recent.last.at : confirm.last.at,
      z: zMag,
      confidence: conf,
      passes: math.max(confirm.length, persisted),
      before: before,
      after: after,
      measures: _measures(cells, primary, sign, zMag, cellStats, math.max(confirm.length, persisted), vsYear),
    );
  }

  ChangeKind _classify(_Mode mode, List<int> cells) {
    switch (mode.dir) {
      case _Dir.up || _Dir.down:
        final mains = [for (final i in cells) ?stats[_main][i]];
        final levels = [for (final s in stats[_main]) ?s?.base];
        final land = levels.isEmpty ? 0.0 : _quantile(levels, 0.75);
        final wasWater = mains.isNotEmpty && _mean([for (final s in mains) s.base]) <= land - _waterDb;
        final port = site.kind == SiteKind.navalBase || site.kind == SiteKind.port;
        if (mode.dir == _Dir.up) {
          if (port && wasWater) return ChangeKind.ships;
          return _materialKinds.contains(site.kind) ? ChangeKind.vehiclesUp : ChangeKind.construction;
        }
        final nowWater =
            mains.isNotEmpty &&
            !wasWater &&
            _mean([for (final s in mains) s.recentRel]) <= land - _waterDb &&
            _mean([for (final s in mains) s.delta]) <= -4;
        if (nowWater) return ChangeKind.flooding;
        if (port && wasWater) return ChangeKind.ships;
        return ChangeKind.vehiclesDown;
      case _Dir.loss:
        final ndvi = [for (final i in cells) ?stats[_main][i]?.recentRaw];
        return ndvi.isNotEmpty && _mean(ndvi) <= 0 ? ChangeKind.flooding : ChangeKind.clearing;
      case _Dir.build:
        return ChangeKind.construction;
    }
  }

  Map<String, num> _measures(
    List<int> cells,
    int primary,
    int sign,
    double zMag,
    List<_Stat> cellStats,
    int passes,
    double? vsYear,
  ) {
    double? deltaOf(int ch) {
      final d = [for (final i in cells) ?stats[ch][i]?.delta];
      return d.isNotEmpty && d.length * 2 >= cells.length ? _mean(d) : null;
    }

    final ref = auxRef;
    final main = deltaOf(_main);
    final bright = deltaOf(_bright);
    final aux = deltaOf(_aux);
    // Las mismas unidades que la medida del canal principal.
    final year = vsYear == null
        ? null
        : switch (primary) {
            _main => _r2(vsYear),
            _bright => _r1(vsYear * 100),
            _ => ref == null ? null : _r1(vsYear / ref * 100),
          };
    final yearKey = switch (primary) {
      _main => 'ndviVsYear',
      _bright => 'soilPtsVsYear',
      _ => 'texturePctVsYear',
    };
    return {
      'z': _r1(sign * zMag),
      't': _r1(_mean([for (final s in cellStats) s.t])),
      'cells': cells.length,
      'ha': (cells.length * ImintDetector.cellAreaHa(site)).round(),
      'passes': passes,
      'recent': recent.length,
      'baseline': base.length,
      if (optical) ...{
        'ndvi': ?(main == null ? null : _r2(main)),
        'soilPts': ?(bright == null ? null : _r1(bright * 100)),
        'texturePct': ?(aux == null || ref == null ? null : _r1(aux / ref * 100)),
        yearKey: ?year,
      } else ...{
        'vvDb': ?(main == null ? null : _r1(main)),
        'metalPts': ?(bright == null ? null : _r1(bright * 100)),
        'vhDb': ?(aux == null ? null : _r1(aux)),
      },
    };
  }
}

// ──────────────────────────────────────────────────────── Estadística ──

double _mean(List<double> v) {
  var s = 0.0;
  for (final x in v) {
    s += x;
  }
  return s / v.length;
}

double _median(List<double> v) {
  final s = [...v]..sort();
  final n = s.length;
  return n.isOdd ? s[n ~/ 2] : (s[n ~/ 2 - 1] + s[n ~/ 2]) / 2;
}

double _quantile(List<double> v, double q) {
  final s = [...v]..sort();
  return s[((s.length - 1) * q).round()];
}

/// t de Welch, con un suelo de ruido en las varianzas (con 2 o 3 pasadas
/// recientes la varianza estimada puede salir casi cero).
double _welch(List<double> b, List<double> r, double floor) {
  double variance(List<double> x, double m) {
    if (x.length < 2) return 0;
    var s = 0.0;
    for (final v in x) {
      s += (v - m) * (v - m);
    }
    return s / (x.length - 1);
  }

  final mb = _mean(b), mr = _mean(r);
  final vb = math.max(variance(b, mb), floor * floor);
  final vr = math.max(variance(r, mr), floor * floor);
  return (mr - mb) / math.sqrt(vb / b.length + vr / r.length);
}

double? _finite(double? v) => v != null && v.isFinite ? v : null;

double _r1(double x) => x.isFinite ? (x * 10).round() / 10 : 0;
double _r2(double x) => x.isFinite ? (x * 100).round() / 100 : 0;

/// FNV-1a de 32 bits, en hexadecimal.
String _fnv(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16).padLeft(8, '0');
}
