import '../../../core/watch.dart';
import '../../../core/watch_dims.dart';
import '../part.dart';
import '../store.dart';
import 'cyber.dart';
import 'markets.dart';
import 'resources.dart';
import 'sources.dart';
import 'space.dart';
import 'tech.dart';

/// Detectores de texto que se aplican a TODO lo que entra (de cualquier
/// parte del centro), sin consultas nuevas.
abstract final class DimDetect {
  static final _cut = RegExp(
    r'layoff|laid off|job cuts|cuts? \d[\d,.]* jobs|despid|recorte de (empleo|plantilla)|licenci|suppression[s]? de postes|stellenabbau|entlass',
    caseSensitive: false,
  );
  static final _aiWord = RegExp(r'\bAI\b|\bIA\b|\bKI\b');
  static final _aiText = RegExp(
    r'artificial intelligence|inteligencia artificial|intelligence artificielle|künstliche intelligenz|automation|automatiz|automatis|robot',
    caseSensitive: false,
  );

  /// Despidos atribuidos a la IA o a la automatización.
  static bool labor(String t) => _cut.hasMatch(t) && (_aiWord.hasMatch(t) || _aiText.hasMatch(t));

  static final _control = RegExp(
    r'export control|export ban|export restriction|export curb|controles? (a|de) la exportaci|restricci[oó]n(es)? a la exportaci|contr[oô]les? (à|des|de) l.exportation|exportkontroll|exportverbot|exportbeschr[aä]nk|embargo',
    caseSensitive: false,
  );
  static final _strategic = RegExp(
    r'chip|semiconductor|gallium|galio|germanium|germanio|antimony|antimonio|graphite|grafito|rare earth|tierras raras|terres rares|seltene erden|lithium|litio|fertili|potash|urea|pharma|medicine|medicament|medicamento|drug|helium|tungsten|cobalt',
    caseSensitive: false,
  );

  /// Controles de exportación de bienes estratégicos.
  static bool exportControl(String t) => _control.hasMatch(t) && _strategic.hasMatch(t);
}

/// Umbrales razonados del gas almacenado: lo normal en invierno es empezar
/// noviembre por encima del 80–90 % e ir bajando; por debajo de este suelo
/// el riesgo de precios altos o de restricciones en una ola de frío sube.
abstract final class GasFloor {
  static double? of(int month) => switch (month) {
    11 => 70,
    12 => 55,
    1 => 40,
    2 => 30,
    3 => 20,
    _ => null,
  };
}

/// La parte «dims»: tecnología, IA y empleo; recursos, energía y
/// suministro; ciber; espacio; y mercados de predicción.
class DimsPart implements WatchPart {
  DimsPart({List<Collector>? collectors}) : collectors = collectors ?? defaults();

  static List<Collector> defaults() => [
    ArxivCollector(),
    HnCollector(),
    LabFeedsCollector(),
    EnergyChartsCollector(),
    AgsiCollector(),
    KevCollector(),
    CertFeedCollector.certEu(),
    CertFeedCollector.ccb(),
    // La prensa de ciberseguridad la trae el catálogo (NewsPart), con la misma
    // etiqueta «cyberpress».
    RansomwareCollector(),
    CloudflareOutagesCollector(),
    LaunchCollector(),
    SwpcScalesCollector(),
    SwpcAlertsCollector(),
    PolymarketCollector(),
    ManifoldCollector(),
  ];

  @override
  String get id => 'dims';
  @override
  final List<Collector> collectors;

  static const gasCountries = ['BE', 'DE', 'NL', 'FR'];

  @override
  Future<void> analyze(WatchRun run) async {
    _record(run);
    final boards = {
      Dimension.tech: _tech(run),
      Dimension.resources: _resources(run),
      Dimension.cyber: _cyber(run),
      Dimension.space: _space(run),
      Dimension.markets: _markets(run),
    };
    run.publish(DimensionsBoard(source: 'watch', at: run.now, boards: boards));
    _alerts(run);
    run.publish(BriefContribution(source: 'watch', at: run.now, part: id, items: brief(run, boards)));
  }

  // ── Recuentos diarios (para tendencias de más de 7 días) ──────────────

  void _record(WatchRun run) {
    final s = run.store;
    for (final o in run.fresh) {
      final text = '${o.title} ${o.summary}';
      if (o.tags.contains('arxiv')) {
        for (final t in ['robot', 'agent']) {
          if (o.tags.contains(t)) s.bump('dims:arxiv:$t', o.at);
        }
      }
      if (DimDetect.labor(text)) {
        s.bump('dims:labor', o.at);
        _remember(s, 'labor', o.id, run.now);
      }
      if (DimDetect.exportControl(text)) {
        s.bump('dims:exportctl', o.at);
        _remember(s, 'exportctl', o.id, run.now);
      }
      if (o.tags.contains('price')) {
        if (o.values['today'] case final v?) s.put('dims:price:${o.countries.firstOrNull ?? 'BE'}', o.at, v);
      }
      if (o.tags.contains('gas')) {
        if (o.values['full'] case final v?) s.put('dims:gas:${o.countries.firstOrNull ?? '?'}', o.at, v);
      }
    }
  }

  /// Guarda ids de observaciones detectadas (en el estado de la parte).
  static void _remember(WatchStore s, String key, String id, DateTime now) {
    final st = s.part('dims');
    final m = st is Map ? Map<String, Object?>.from(st) : <String, Object?>{};
    final list = [...((m[key] as List?) ?? const []).map((e) => '$e'), id];
    m[key] = list.length > 60 ? list.sublist(list.length - 60) : list;
    s.setPart('dims', m);
  }

  static List<String> _remembered(WatchStore s, String key) {
    final st = s.part('dims');
    return st is Map ? [for (final e in (st[key] as List?) ?? const []) '$e'] : const [];
  }

  static double _sum(WatchStore s, String key, DateTime from, DateTime to) =>
      s.daily(key, from, to).fold(0.0, (a, b) => a + (b ?? 0));

  /// Últimos 7 días frente a la media semanal de las 3 semanas anteriores.
  static (double now, double? base) _week(WatchStore s, String key, DateTime t) {
    final last = _sum(s, key, t.subtract(const Duration(days: 6)), t);
    final prev = s.daily(key, t.subtract(const Duration(days: 27)), t.subtract(const Duration(days: 7)));
    final known = prev.whereType<double>().length;
    return (last, known < 7 ? null : prev.fold(0.0, (a, b) => a + (b ?? 0)) / 3);
  }

  static IndicatorState _ratio(double now, double? base, {double watch = 1.5, double alert = 2.5, double min = 3}) {
    if (base == null) return now >= min ? IndicatorState.watch : IndicatorState.normal;
    if (now < min) return IndicatorState.normal;
    if (now >= alert * (base < 1 ? 1 : base)) return IndicatorState.alert;
    if (now >= watch * (base < 1 ? 1 : base)) return IndicatorState.watch;
    return IndicatorState.normal;
  }

  static Iterable<Observation> _obs(WatchRun run, {String? tag, Dimension? dim, Duration within = const Duration(days: 7)}) =>
      run.store.observations(since: run.now.subtract(within), tag: tag, dimension: dim);

  static Observation? _latest(Iterable<Observation> l) =>
      l.isEmpty ? null : l.reduce((a, b) => b.at.isAfter(a.at) ? b : a);

  // ── Tecnología, IA y empleo ───────────────────────────────────────────

  DimensionBoard _tech(WatchRun run) {
    final s = run.store;
    final (robots, robotsBase) = _week(s, 'dims:arxiv:robot', run.now);
    final (agents, agentsBase) = _week(s, 'dims:arxiv:agent', run.now);
    final (labor, laborBase) = _week(s, 'dims:labor', run.now);
    final indicators = [
      DimIndicator(
        id: 'labor',
        label: 'Despidos atribuidos a la IA o la automatización (noticias, 7 días)',
        state: _ratio(labor, laborBase, min: 2),
        value: labor,
        change: laborBase == null ? null : labor - laborBase,
        source: 'Todo lo que entra al centro',
        note: 'Impacto laboral: sube cuando más empresas atribuyen recortes a la IA.',
      ),
      DimIndicator(
        id: 'robots',
        label: 'Artículos nuevos sobre robots humanoides (arXiv, 7 días)',
        state: _ratio(robots, robotsBase, min: 10),
        value: robots,
        change: robotsBase == null ? null : robots - robotsBase,
        source: DimSources.arxiv.name,
        url: 'https://arxiv.org/list/cs.RO/recent',
      ),
      DimIndicator(
        id: 'agents',
        label: 'Artículos nuevos sobre agentes de IA autónomos (arXiv, 7 días)',
        state: _ratio(agents, agentsBase, min: 10),
        value: agents,
        change: agentsBase == null ? null : agents - agentsBase,
        source: DimSources.arxiv.name,
        url: 'https://arxiv.org/list/cs.AI/recent',
      ),
    ];
    final items = <DimItem>[];
    for (final o in _obs(run, dim: Dimension.tech)) {
      final points = (o.values['points'] ?? 0).toDouble();
      final (label, weight) = o.tags.contains('lab')
          ? ('Afirmación corporativa', 0.55)
          : o.tags.contains('hn')
          ? ('Hacker News · ${points.round()} puntos', (0.3 + points / 800).clamp(0.3, 1.0).toDouble())
          : ('Artículo científico', 0.3);
      items.add(
        DimItem(id: o.id, title: o.title, at: o.at, source: o.sourceId, url: o.url, label: label, detail: o.summary, weight: weight),
      );
    }
    for (final id in _remembered(s, 'labor')) {
      final o = s.observation(id);
      if (o == null || items.any((i) => i.id == o.id)) continue;
      items.add(DimItem(id: o.id, title: o.title, at: o.at, source: o.sourceId, url: o.url, label: 'Empleo', weight: 0.6));
    }
    items.sort((a, b) => b.weight != a.weight ? b.weight.compareTo(a.weight) : b.at.compareTo(a.at));
    return DimensionBoard(
      dimension: Dimension.tech,
      indicators: indicators,
      items: items.take(20).toList(),
      summary: labor > 0
          ? '${labor.round()} noticias de despidos atribuidos a la IA esta semana.'
          : 'Sin despidos atribuidos a la IA en lo recogido esta semana.',
    );
  }

  // ── Recursos, energía y suministro ────────────────────────────────────

  static IndicatorState gasState(double full, int month) {
    final floor = GasFloor.of(month);
    if (floor == null) return full < 30 ? IndicatorState.watch : IndicatorState.normal;
    if (full < floor) return IndicatorState.alert;
    if (full < floor + 10) return IndicatorState.watch;
    return IndicatorState.normal;
  }

  static IndicatorState priceState(double eurMwh) => eurMwh >= 350
      ? IndicatorState.alert
      : eurMwh >= 200
      ? IndicatorState.watch
      : IndicatorState.normal;

  DimensionBoard _resources(WatchRun run) {
    final s = run.store;
    final indicators = <DimIndicator>[];
    final price = _latest(_obs(run, tag: 'price', within: const Duration(days: 2)));
    final tomorrow = price?.values['tomorrow']?.toDouble();
    final today = price?.values['today']?.toDouble();
    final shown = tomorrow ?? today;
    final negative = price?.values['tomorrowNegative'];
    indicators.add(
      DimIndicator(
        id: 'price',
        label: tomorrow != null ? 'Electricidad en Bélgica mañana (media mayorista)' : 'Electricidad en Bélgica hoy (media mayorista)',
        state: shown == null ? IndicatorState.unknown : priceState(shown),
        value: shown,
        unit: '€/MWh',
        threshold: 200,
        change: tomorrow != null && today != null ? tomorrow - today : null,
        source: DimSources.energyCharts.name,
        url: price?.url,
        at: price?.at,
        note: (negative ?? 0) > 0
            ? '${negative!.round()} horas con precio negativo mañana.'
            : 'Precio del mercado diario; la factura depende de tu contrato.',
      ),
    );
    for (final cc in gasCountries) {
      final o = _latest(_obs(run, tag: 'gas', within: const Duration(days: 7)).where((o) => o.countries.contains(cc)));
      final full = o?.values['full']?.toDouble();
      if (full == null && cc != 'BE') continue;
      indicators.add(
        DimIndicator(
          id: 'gas:$cc',
          label: 'Gas almacenado ($cc)',
          state: full == null ? IndicatorState.unknown : gasState(full, run.now.month),
          value: full,
          unit: '%',
          threshold: GasFloor.of(run.now.month),
          change: o?.values['trend']?.toDouble(),
          source: DimSources.agsi.name,
          url: 'https://agsi.gie.eu',
          at: o?.at,
          note: full == null ? 'Añade tu clave gratuita de AGSI en Fuentes y claves para verlo.' : '',
        ),
      );
    }
    final (ctl, ctlBase) = _week(s, 'dims:exportctl', run.now);
    indicators.add(
      DimIndicator(
        id: 'exportctl',
        label: 'Controles de exportación de bienes estratégicos (noticias, 7 días)',
        state: _ratio(ctl, ctlBase, min: 2),
        value: ctl,
        change: ctlBase == null ? null : ctl - ctlBase,
        source: 'Todo lo que entra al centro',
        note: 'Chips, tierras raras, fármacos, fertilizantes: un embargo suele preceder al conflicto económico.',
      ),
    );
    final items = <DimItem>[
      for (final id in _remembered(s, 'exportctl').reversed)
        if (s.observation(id) case final o?)
          DimItem(
            id: o.id,
            title: o.title,
            at: o.at,
            source: o.sourceId,
            url: o.url,
            label: 'Control de exportación',
            detail: o.summary,
            weight: 0.7,
            countries: o.countries,
          ),
    ];
    return DimensionBoard(
      dimension: Dimension.resources,
      indicators: indicators,
      items: items.take(15).toList(),
      summary: shown == null
          ? 'Sin precio de la electricidad todavía.'
          : 'Electricidad ${tomorrow != null ? 'mañana' : 'hoy'}: ${shown.round()} €/MWh de media.',
    );
  }

  // ── Ciber ─────────────────────────────────────────────────────────────

  DimensionBoard _cyber(WatchRun run) {
    final kev = _obs(run, tag: 'kev', within: const Duration(days: 7)).toList();
    final ccb = _obs(run, tag: 'ccb', within: const Duration(days: 7)).toList();
    final certeu = _obs(run, tag: 'certeu', within: const Duration(days: 7)).toList();
    final rw = _obs(run, tag: 'ransomware', within: const Duration(days: 7)).toList();
    final outages = _obs(run, tag: 'outage', within: const Duration(days: 7)).toList();
    final rwBe = rw.where((o) => o.countries.contains('BE')).length;
    const near = {'BE', 'NL', 'FR', 'DE', 'LU'};
    final rwNear = rw.where((o) => o.countries.any(near.contains)).length;
    final groups = <String, int>{};
    for (final o in rw.where((o) => o.countries.any(near.contains))) {
      for (final t in o.tags.where((t) => t.startsWith('group:'))) {
        groups[t.substring(6)] = (groups[t.substring(6)] ?? 0) + 1;
      }
    }
    final topGroups = (groups.entries.toList()..sort((a, b) => b.value - a.value)).take(3);
    final consumer = kev.where((o) => o.tags.contains('consumer')).length;
    final indicators = [
      DimIndicator(
        id: 'kev',
        label: 'Fallos explotados nuevos (CISA KEV, 7 días)',
        state: consumer > 0 ? IndicatorState.watch : IndicatorState.normal,
        value: kev.length.toDouble(),
        source: DimSources.kev.name,
        url: DimSources.kev.url,
        note: consumer > 0 ? '$consumer en software de uso común: actualiza.' : '',
      ),
      DimIndicator(
        id: 'ccb',
        label: 'Avisos críticos del CCB Bélgica (7 días)',
        state: ccb.any((o) => o.tags.contains('critical')) ? IndicatorState.alert : IndicatorState.normal,
        value: ccb.where((o) => o.tags.contains('critical')).length.toDouble(),
        source: DimSources.ccb.name,
        url: DimSources.ccb.url,
      ),
      DimIndicator(
        id: 'ransom',
        label: 'Ataques de ransomware reivindicados en Bélgica (7 días)',
        state: rwBe >= 5 ? IndicatorState.alert : rwBe >= 2 ? IndicatorState.watch : IndicatorState.normal,
        value: rwBe.toDouble(),
        source: DimSources.ransomware.name,
        url: DimSources.ransomware.url,
        note: rwNear > 0
            ? '$rwNear en Bélgica y vecinos${topGroups.isEmpty ? '' : '; grupos más activos: ${topGroups.map((e) => '${e.key} (${e.value})').join(', ')}'}. Reivindicaciones de los propios grupos: sin verificar.'
            : 'Reivindicaciones de los propios grupos: sin verificar.',
      ),
      if (outages.isNotEmpty)
        DimIndicator(
          id: 'outages',
          label: 'Cortes de internet en Bélgica (Cloudflare, 7 días)',
          state: IndicatorState.watch,
          value: outages.length.toDouble(),
          source: DimSources.cloudflare.name,
          url: DimSources.cloudflare.url,
        ),
    ];
    final items = <DimItem>[
      for (final o in ccb)
        DimItem(id: o.id, title: o.title, at: o.at, source: o.sourceId, url: o.url, label: o.tags.contains('critical') ? 'CCB · crítico' : 'CCB', detail: o.summary, weight: o.tags.contains('critical') ? 0.9 : 0.6, countries: const {'BE'}),
      for (final o in certeu)
        DimItem(id: o.id, title: o.title, at: o.at, source: o.sourceId, url: o.url, label: o.tags.contains('critical') ? 'CERT-EU · crítico' : 'CERT-EU', detail: o.summary, weight: o.tags.contains('critical') ? 0.7 : 0.45),
      for (final o in kev)
        DimItem(id: o.id, title: o.title, at: o.at, source: o.sourceId, url: o.url, label: o.tags.contains('consumer') ? 'Explotado · uso común' : 'Explotado', detail: o.summary, weight: o.tags.contains('consumer') ? 0.8 : o.tags.contains('enterprise') ? 0.5 : 0.35),
      for (final o in outages)
        DimItem(id: o.id, title: o.title, at: o.at, source: o.sourceId, url: o.url, label: 'Corte', detail: o.summary, weight: 0.6, countries: o.countries),
    ]..sort((a, b) => b.weight != a.weight ? b.weight.compareTo(a.weight) : b.at.compareTo(a.at));
    return DimensionBoard(
      dimension: Dimension.cyber,
      indicators: indicators,
      items: items.take(20).toList(),
      summary: '${kev.length} fallos explotados nuevos esta semana; $rwBe ataques de ransomware reivindicados en Bélgica.',
    );
  }

  // ── Espacio ───────────────────────────────────────────────────────────

  /// Nivel G ahora y el máximo previsto a 3 días (escalas NOAA y avisos).
  static (int? now, int? forecast) geomagnetic(WatchRun run) {
    final sc = _latest(_obs(run, tag: 'swpc', within: const Duration(days: 1)));
    final now = sc?.values['G0']?.toInt();
    final f = [for (final k in ['G1', 'G2', 'G3']) ?sc?.values[k]?.toInt()];
    final alerts = _obs(run, tag: 'swpc-alert', within: const Duration(days: 2)).map((o) => (o.values['G'] ?? 0).toInt());
    final all = [...f, ...alerts];
    return (now, all.isEmpty ? null : all.reduce((a, b) => a > b ? a : b));
  }

  /// Lanzamientos futuros, la última versión de cada uno.
  static List<Observation> upcoming(WatchRun run, {Duration within = const Duration(days: 7)}) {
    final byLaunch = <String, Observation>{};
    for (final o in run.store.observations(tag: 'launch')) {
      final key = o.tags.firstWhere((t) => t.startsWith('launch:'), orElse: () => o.id);
      final prev = byLaunch[key];
      if (prev == null || o.id.compareTo(prev.id) > 0) byLaunch[key] = o;
    }
    return byLaunch.values.where((o) => o.at.isAfter(run.now) && o.at.isBefore(run.now.add(within))).toList()
      ..sort((a, b) => a.at.compareTo(b.at));
  }

  DimensionBoard _space(WatchRun run) {
    final (gNow, gMax) = geomagnetic(run);
    IndicatorState gs(int? g) => g == null
        ? IndicatorState.unknown
        : g >= 4
        ? IndicatorState.alert
        : g >= 3
        ? IndicatorState.watch
        : IndicatorState.normal;
    final launches = upcoming(run);
    final in72 = launches.where((o) => o.at.isBefore(run.now.add(const Duration(hours: 72)))).length;
    final indicators = [
      DimIndicator(
        id: 'geomag',
        label: 'Tormenta geomagnética ahora (escala G de NOAA)',
        state: gs(gNow),
        value: gNow?.toDouble(),
        unit: 'G',
        threshold: 4,
        source: DimSources.swpc.name,
        url: DimSources.swpc.url,
        note: 'G4–G5 degradan el GPS y la radio y, en casos extremos, la red eléctrica.',
      ),
      DimIndicator(
        id: 'geomag-forecast',
        label: 'Máximo previsto a 3 días (escala G)',
        state: gs(gMax),
        value: gMax?.toDouble(),
        unit: 'G',
        threshold: 4,
        source: DimSources.swpc.name,
        url: DimSources.swpc.url,
      ),
      DimIndicator(
        id: 'launches',
        label: 'Lanzamientos en las próximas 72 h',
        state: IndicatorState.normal,
        value: in72.toDouble(),
        source: DimSources.launches.name,
        url: DimSources.launches.url,
      ),
    ];
    final items = <DimItem>[
      for (final o in _obs(run, tag: 'swpc-alert', within: const Duration(days: 2)))
        DimItem(id: o.id, title: o.title, at: o.at, source: o.sourceId, url: o.url, label: 'NOAA SWPC', weight: 0.4 + 0.12 * (o.values['G'] ?? 0)),
      for (final o in launches)
        DimItem(
          id: o.id,
          title: o.title,
          at: o.at,
          source: o.sourceId,
          url: o.url,
          label: o.tags.contains('military') ? 'Lanzamiento militar o gubernamental' : o.tags.contains('crewed') ? 'Lanzamiento tripulado' : 'Lanzamiento',
          detail: o.summary,
          weight: o.tags.contains('military') || o.tags.contains('crewed') ? 0.6 : 0.4,
          countries: o.countries,
        ),
    ]..sort((a, b) => b.weight != a.weight ? b.weight.compareTo(a.weight) : a.at.compareTo(b.at));
    return DimensionBoard(
      dimension: Dimension.space,
      indicators: indicators,
      items: items.take(20).toList(),
      summary: gMax != null && gMax >= 3
          ? 'Tormenta geomagnética prevista de nivel G$gMax.'
          : '$in72 lanzamientos en las próximas 72 h; clima espacial tranquilo.',
    );
  }

  // ── Mercados de predicción ────────────────────────────────────────────

  DimensionBoard _markets(WatchRun run) {
    final byEvent = <String, Observation>{};
    for (final o in _obs(run, tag: 'market', within: const Duration(days: 2))) {
      final key = o.tags.firstWhere((t) => t.startsWith('event:'), orElse: () => o.id);
      final prev = byEvent[key];
      if (prev == null || o.at.isAfter(prev.at)) byEvent[key] = o;
    }
    final list = byEvent.values.toList()
      ..sort((a, b) => (b.values['volume'] ?? 0).compareTo(a.values['volume'] ?? 0));
    final items = [
      for (final o in list.take(20))
        DimItem(
          id: o.id,
          title: o.title,
          at: o.at,
          source: o.sourceId,
          url: o.url,
          label: '${o.tags.contains('polymarket') ? 'Polymarket' : 'Manifold (dinero ficticio)'} · ${((o.values['p'] ?? 0) * 100).round()} %',
          weight: o.tags.contains('polymarket') ? 0.5 : 0.3,
        ),
    ];
    return DimensionBoard(
      dimension: Dimension.markets,
      items: items,
      summary: 'Segunda opinión de los mercados de predicción: informan, nunca disparan alertas.',
    );
  }

  // ── Alertas (reglas deterministas) ────────────────────────────────────

  void _alerts(WatchRun run) {
    final recent = run.now.subtract(const Duration(days: 3));
    for (final o in _obs(run, tag: 'ccb', within: const Duration(days: 3))) {
      if (!o.tags.contains('critical') || o.at.isBefore(recent)) continue;
      run.alert(
        IntelAlert(
          source: 'watch',
          at: run.now,
          key: 'dims:${o.id}',
          priority: IntelPriority.p1,
          official: true,
          originKeys: const {'ccb'},
          country: 'BE',
          topic: 'cyber',
          reach: 2,
          title: 'Aviso crítico del CCB Bélgica',
          what: o.title,
          why: ['Fuente oficial: ${DimSources.ccb.name} (A1)', 'El título lo marca como crítico o de parche inmediato'],
          meaning: 'Hay un fallo grave en software que se usa en Bélgica, explotado o a punto de serlo.',
          actions: const [
            'Actualiza hoy el sistema y las apps afectadas',
            'Si es software de trabajo, avisa a quien lleve la informática',
            'Abre el aviso para ver si te afecta',
          ],
          dimension: Dimension.cyber,
          basis: [o.id],
          url: o.url,
          level: 1,
        ),
      );
    }
    for (final o in _obs(run, tag: 'certeu', within: const Duration(days: 3))) {
      if (!o.tags.contains('critical')) continue;
      run.alert(
        IntelAlert(
          source: 'watch',
          at: run.now,
          key: 'dims:${o.id}',
          priority: IntelPriority.p2,
          official: true,
          originKeys: const {'cert-eu'},
          topic: 'cyber',
          reach: 1,
          title: 'Aviso crítico de CERT-EU',
          what: o.title,
          why: ['Fuente oficial: ${DimSources.certEu.name} (A1)'],
          meaning: 'Afecta sobre todo a organizaciones; revísalo si gestionas equipos.',
          actions: const ['Abre el aviso y aplica las actualizaciones que indica'],
          dimension: Dimension.cyber,
          basis: [o.id],
          url: o.url,
          level: 1,
        ),
      );
    }
    for (final o in _obs(run, tag: 'kev', within: const Duration(days: 4))) {
      final consumer = o.tags.contains('consumer');
      if (!consumer && !o.tags.contains('enterprise')) continue;
      run.alert(
        IntelAlert(
          source: 'watch',
          at: run.now,
          key: 'dims:${o.id}',
          priority: consumer ? IntelPriority.p1 : IntelPriority.p2,
          official: true,
          originKeys: const {'cisa'},
          topic: 'cyber',
          // Con el nombre del programa: «actualiza» sin decir qué no sirve.
          title: 'Están atacando un fallo de ${o.title.split(':').first}',
          what: o.title,
          why: ['CISA lo ha añadido a su catálogo de vulnerabilidades explotadas (A1)'],
          meaning: 'Hay atacantes usándolo ahora mismo, no es teórico.',
          actions: consumer
              ? const ['Actualiza ese programa o el sistema ya', 'Activa las actualizaciones automáticas']
              : const ['Si lo usas en el trabajo, avisa a quien lleve la informática'],
          dimension: Dimension.cyber,
          basis: [o.id],
          url: o.url,
          level: 1,
        ),
      );
    }
    final rwBe = _obs(run, tag: 'ransomware').where((o) => o.countries.contains('BE')).length;
    if (rwBe >= 5) {
      run.alert(
        IntelAlert(
          source: 'watch',
          at: run.now,
          key: 'dims:ransom:BE:${WatchStore.dayOf(run.now) ~/ 7}',
          priority: IntelPriority.p2,
          country: 'BE',
          topic: 'cyber',
          reach: 2,
          wordsOnly: true, // lo dicen los propios atacantes
          title: 'Más ataques de ransomware reivindicados en Bélgica',
          what: '$rwBe ataques reivindicados en Bélgica en 7 días.',
          why: ['${DimSources.ransomware.name} (C3): reivindicaciones de los propios grupos, sin verificar'],
          meaning: 'Sube el riesgo de filtraciones de datos de empresas y servicios que usas.',
          actions: const ['Vigila correos de phishing que se hagan pasar por empresas belgas', 'Cambia contraseñas reutilizadas'],
          dimension: Dimension.cyber,
          level: 1,
        ),
      );
    }
    final (gNow, gMax) = geomagnetic(run);
    final g = [?gNow, ?gMax].fold(0, (a, b) => a > b ? a : b);
    if (g >= 3) {
      run.alert(
        IntelAlert(
          source: 'watch',
          at: run.now,
          key: 'dims:geomag:${WatchStore.dayOf(run.now)}',
          priority: g >= 4 ? IntelPriority.p1 : IntelPriority.p2,
          official: true,
          originKeys: const {'noaa'},
          topic: 'space',
          title: 'Tormenta geomagnética G$g ${gNow != null && gNow >= g ? 'en curso' : 'prevista'}',
          what: 'NOAA ${gNow != null && gNow >= g ? 'mide' : 'prevé'} una tormenta geomagnética de nivel G$g.',
          why: ['${DimSources.swpc.name} (A1): escalas oficiales y avisos'],
          meaning: g >= 4
              ? 'Puede degradar el GPS y la radio y, en casos extremos, afectar a la red eléctrica.'
              : 'Posibles fallos de GPS y auroras visibles más al sur de lo normal.',
          actions: g >= 4
              ? const ['No dependas solo del GPS: ten un mapa en papel', 'Carga baterías y linternas', 'Revisa tu kit de apagón']
              : const ['Ten en cuenta posibles fallos de GPS'],
          dimension: Dimension.space,
          url: 'https://www.swpc.noaa.gov',
          level: g,
        ),
      );
    }
    final price = _latest(_obs(run, tag: 'price', within: const Duration(days: 1)));
    final tomorrow = price?.values['tomorrow']?.toDouble();
    final max = price?.values['tomorrowMax']?.toDouble();
    if (price != null && tomorrow != null && (tomorrow >= 250 || (max ?? 0) >= 500)) {
      run.alert(
        IntelAlert(
          source: 'watch',
          at: run.now,
          key: 'dims:price:BE:${WatchStore.dayOf(run.now) + 1}',
          priority: IntelPriority.p2,
          originKeys: const {'energy-charts'},
          country: 'BE',
          topic: 'energy',
          reach: 2,
          title: 'Electricidad cara mañana en Bélgica',
          what: 'Media mayorista de ${tomorrow.round()} €/MWh${max == null ? '' : ', con picos de ${max.round()} €/MWh'}.',
          why: ['${DimSources.energyCharts.name} (A1): precio del mercado diario'],
          meaning: 'Si tu tarifa es dinámica, mañana pagarás más; también indica tensión en el sistema eléctrico.',
          actions: const ['Pasa lavadoras y cargas a las horas más baratas', 'Revisa el consumo de la calefacción eléctrica'],
          dimension: Dimension.resources,
          basis: [price.id],
          url: price.url,
          level: 1,
        ),
      );
    }
    final month = run.now.month;
    final lowGas = <String>[];
    for (final cc in gasCountries) {
      final o = _latest(_obs(run, tag: 'gas').where((o) => o.countries.contains(cc)));
      final full = o?.values['full']?.toDouble();
      if (full != null && gasState(full, month) == IndicatorState.alert) lowGas.add('$cc ${full.round()} %');
    }
    if (lowGas.any((s) => s.startsWith('BE')) || lowGas.length >= 2) {
      run.alert(
        IntelAlert(
          source: 'watch',
          at: run.now,
          key: 'dims:gas:${run.now.year}-$month',
          priority: IntelPriority.p1,
          // La medida es de los operadores; el umbral es nuestro: un origen.
          originKeys: const {'agsi'},
          country: lowGas.any((s) => s.startsWith('BE')) ? 'BE' : null,
          topic: 'energy',
          reach: 2,
          title: 'Reservas de gas bajas para la época',
          what: 'Gas almacenado por debajo del suelo de ${GasFloor.of(month)?.round()} % para este mes: ${lowGas.join(', ')}.',
          why: ['${DimSources.agsi.name} (A1)', 'Umbral razonado por mes de invierno'],
          meaning: 'Con reservas bajas sube el riesgo de precios altos y, en una ola de frío, de restricciones.',
          actions: const ['Revisa tu calefacción alternativa y mantas', 'Baja un grado el termostato', 'Sigue los avisos de Fluxys y del Gobierno'],
          dimension: Dimension.resources,
          url: 'https://agsi.gie.eu',
          level: 1,
        ),
      );
    }
    for (final id in _remembered(run.store, 'exportctl')) {
      final o = run.store.observation(id);
      if (o == null || o.at.isBefore(recent)) continue;
      run.alert(
        IntelAlert(
          source: 'watch',
          at: run.now,
          key: 'dims:exportctl:${o.id}',
          priority: IntelPriority.p2,
          topic: 'economic',
          title: 'Control de exportación de un bien estratégico',
          what: o.title,
          why: ['Detectado en ${o.sourceId}', 'Palabras de control de exportación y de bien estratégico'],
          meaning: 'Puede encarecer o retrasar chips, medicinas o fertilizantes, y suele preceder al conflicto económico.',
          actions: const ['Si dependes de un medicamento importado, comprueba que tienes reserva'],
          dimension: Dimension.resources,
          basis: [o.id],
          url: o.url,
          level: 1,
        ),
      );
    }
  }

  // ── Aportes al briefing ───────────────────────────────────────────────

  static List<BriefItem> brief(WatchRun run, Map<Dimension, DimensionBoard> boards) {
    final out = <BriefItem>[];
    final res = boards[Dimension.resources];
    final price = res?.indicators.where((i) => i.id == 'price').firstOrNull;
    if (price?.value case final v?) {
      out.add(
        BriefItem(
          section: BriefSection.belgium,
          text: '${price!.label}: ${v.round()} €/MWh${price.change == null ? '' : ' (${price.change! >= 0 ? '+' : ''}${price.change!.round()} frente a hoy)'}.',
          at: run.now,
          weight: price.state == IndicatorState.alert ? 0.8 : price.state == IndicatorState.watch ? 0.55 : 0.25,
          url: price.url,
        ),
      );
    }
    for (final g in res?.indicators.where((i) => i.id.startsWith('gas:') && i.value != null) ?? const <DimIndicator>[]) {
      if (g.state == IndicatorState.normal && g.id != 'gas:BE') continue;
      out.add(
        BriefItem(
          section: BriefSection.belgium,
          text: '${g.label}: ${g.value!.round()} %${g.threshold == null ? '' : ' (suelo del mes: ${g.threshold!.round()} %)'}.',
          at: run.now,
          weight: g.state == IndicatorState.alert ? 0.85 : g.state == IndicatorState.watch ? 0.5 : 0.2,
          url: g.url,
        ),
      );
    }
    final cyber = boards[Dimension.cyber];
    for (final i in cyber?.items.where((i) => i.label.startsWith('CCB · crítico')).take(1) ?? const <DimItem>[]) {
      out.add(BriefItem(section: BriefSection.belgium, text: 'Ciber: aviso crítico del CCB — ${i.title}.', at: i.at, weight: 0.75, basis: [i.id], url: i.url));
    }
    // Lo gordo del día en ciber (hackeos masivos, DDoS, filtraciones), aunque
    // ningún CERT lo haya publicado todavía.
    for (final s in CyberStories.of(_obs(run, tag: 'cyberpress', within: const Duration(hours: 24)), run.now).take(3)) {
      out.add(
        BriefItem(
          section: s.near ? BriefSection.belgium : BriefSection.offRadar,
          text: 'Ciber: ${s.title}${s.outlets > 1 ? ' (${s.outlets} medios)' : ''}.',
          at: s.at,
          weight: s.weight,
          url: s.url,
        ),
      );
    }
    final ransom = cyber?.indicators.where((i) => i.id == 'ransom').firstOrNull;
    if (ransom?.value case final n? when n > 0) {
      out.add(
        BriefItem(
          section: BriefSection.belgium,
          text: 'Ciber: ${n.round()} ataques de ransomware reivindicados en Bélgica esta semana (según los propios grupos).',
          at: run.now,
          weight: n >= 5 ? 0.6 : 0.3,
          url: ransom!.url,
        ),
      );
    }
    final tech = boards[Dimension.tech];
    final topTech = tech?.items.where((i) => i.label != 'Artículo científico').firstOrNull;
    if (topTech != null) {
      out.add(
        BriefItem(
          section: BriefSection.offRadar,
          text: '${topTech.label == 'Afirmación corporativa' ? 'Anuncio de empresa (afirmación corporativa)' : 'Tecnología'}: ${topTech.title}.',
          at: topTech.at,
          weight: (topTech.weight * 0.8).clamp(0.2, 0.7).toDouble(),
          basis: [topTech.id],
          url: topTech.url,
        ),
      );
    }
    final labor = tech?.indicators.where((i) => i.id == 'labor').firstOrNull;
    if (labor != null && labor.state != IndicatorState.normal && (labor.value ?? 0) > 0) {
      out.add(
        BriefItem(
          section: BriefSection.offRadar,
          text: 'Empleo: ${labor.value!.round()} noticias de despidos atribuidos a la IA o la automatización esta semana.',
          at: run.now,
          weight: labor.state == IndicatorState.alert ? 0.65 : 0.45,
        ),
      );
    }
    final ctl = res?.items.firstOrNull;
    if (ctl != null && ctl.at.isAfter(run.now.subtract(const Duration(days: 3)))) {
      out.add(BriefItem(section: BriefSection.offRadar, text: 'Suministro: ${ctl.title}.', at: ctl.at, weight: 0.55, basis: [ctl.id], url: ctl.url));
    }
    final (gNow, gMax) = geomagnetic(run);
    if (gMax != null && gMax >= 2) {
      out.add(
        BriefItem(
          section: BriefSection.watch72h,
          text: 'Clima espacial: tormenta geomagnética de hasta G$gMax prevista${gNow == null ? '' : ' (ahora G$gNow)'}.',
          at: run.now,
          weight: gMax >= 4 ? 0.8 : gMax >= 3 ? 0.5 : 0.25,
          url: DimSources.swpc.url,
        ),
      );
    }
    for (final o in upcoming(run, within: const Duration(hours: 72)).where((o) => o.tags.contains('military') || o.tags.contains('crewed')).take(2)) {
      out.add(
        BriefItem(
          section: BriefSection.watch72h,
          text: 'Lanzamiento ${o.tags.contains('crewed') ? 'tripulado' : 'militar o gubernamental'}: ${o.title} (${_when(o.at)}).',
          at: o.at,
          weight: 0.3,
          basis: [o.id],
          url: o.url,
        ),
      );
    }
    for (final i in boards[Dimension.markets]?.items.where((i) => i.label.startsWith('Polymarket')).take(3) ?? const <DimItem>[]) {
      out.add(
        BriefItem(
          section: BriefSection.scenarios,
          text: 'Mercados (segunda opinión): ${i.title} — ${i.label.split(' · ').last}.',
          at: i.at,
          weight: 0.15,
          url: i.url,
        ),
      );
    }
    return out;
  }

  static String _when(DateTime t) {
    final l = t.add(const Duration(hours: 1));
    return '${l.day}/${l.month} ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')} hora de Bruselas aprox.';
  }
}
