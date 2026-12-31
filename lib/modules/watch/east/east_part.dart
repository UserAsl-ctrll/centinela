import 'dart:math';

import '../../../core/countries.dart';
import '../../../core/events.dart';
import '../../../core/strategic_filter.dart';
import '../../../core/watch.dart';
import '../../../core/watch_east.dart';
import '../part.dart';
import '../store.dart';
import '../common/chain.dart';
import '../common/gdelt.dart';
import '../common/routes.dart';
import 'cables.dart';
import 'classify.dart';
import 'feeds.dart';
import 'gnss.dart';
import 'ministries.dart';

/// Flanco Este: recoge (ministerios de defensa, agencias, GPS, barcos sobre
/// cables), lee también lo que traen las demás partes (prensa, voces) y lo
/// que vigila el módulo OSINT (aviones militares), separa el ruido crónico
/// de un cambio de régimen, y avisa.
class EastPart implements WatchPart, WatchReload {
  EastPart({List<Collector>? collectors}) : collectors = collectors ?? defaultCollectors();

  @override
  String get id => 'east';
  @override
  final List<Collector> collectors;

  // ── Fuentes ────────────────────────────────────────────────────────────

  static const tass = IntelSource(
    id: 'east-tass',
    name: 'TASS (agencia estatal rusa)',
    bloc: Bloc.russia,
    kind: WatchSourceKind.agency,
    reliability: Reliability.c,
    url: 'https://tass.com',
    country: 'RU',
    license: 'Titular y enlace',
  );
  static const bmvg = IntelSource(
    id: 'east-bmvg',
    name: 'Ministerio de Defensa de Alemania (BMVg)',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.official,
    reliability: Reliability.b,
    url: 'https://www.bmvg.de',
    country: 'DE',
    lang: 'de',
  );
  static const mil = IntelSource(
    id: 'east-mil-ee',
    name: 'Fuerzas de Defensa de Estonia',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.official,
    reliability: Reliability.b,
    url: 'https://mil.ee',
    country: 'EE',
    lang: 'et',
  );
  static const kam = IntelSource(
    id: 'east-kam-lt',
    name: 'Ministerio de Defensa de Lituania',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.official,
    reliability: Reliability.b,
    url: 'https://kam.lt/en/',
    country: 'LT',
  );
  static const mapn = IntelSource(
    id: 'east-mapn-ro',
    name: 'Ministerio de Defensa de Rumanía',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.official,
    reliability: Reliability.b,
    url: 'https://english.mapn.ro',
    country: 'RO',
  );

  /// Respaldo común de último recurso (una consulta a GDELT por hora).
  static GdeltDomainPool gdelt() => GdeltDomainPool();

  static List<Collector> defaultCollectors([GdeltDomainPool? pool]) {
    final g = pool ?? gdelt();
    return [
      // TASS: agencia; solo lo que trata del flanco.
      ChainCollector(
        source: tass,
        routes: [RssRoute(Uri.parse('https://tass.com/rss/v2.xml'))],
        keep: (i) => Ministries.flank(i),
        stale: const Duration(days: 2),
      ),
      ChainCollector(
        source: bmvg,
        routes: [RssRoute(Uri.parse('https://www.bmvg.de/service/rss/de/17680/feed')), GdeltRoute(g, 'bmvg.de')],
      ),
      ChainCollector(source: mil, routes: [RssRoute(Uri.parse('https://mil.ee/feed/')), GdeltRoute(g, 'mil.ee')]),
      // Convención de WordPress (el sitio es WordPress); si falla, su página y GDELT.
      ChainCollector(
        source: kam,
        routes: [
          RssRoute(Uri.parse('https://kam.lt/en/feed/')),
          HtmlListRoute(Uri.parse('https://kam.lt/en/news/'), link: RegExp(r'^https://kam\.lt/en/[a-z0-9-]{20,}/?$')),
          GdeltRoute(g, 'kam.lt'),
        ],
      ),
      ChainCollector(
        source: mapn,
        routes: [
          HtmlListRoute(MapnCollector.page, link: RegExp(r'mapn\.ro/cpresa/\d+_')),
          GdeltRoute(g, 'mapn.ro'),
        ],
      ),
      ...Ministries.collectors(g),
      GnssCollector(),
      CablesCollector(),
    ];
  }

  late final Map<String, IntelSource> _sources = {
    for (final c in collectors)
      for (final s in c.sources) s.id: s,
  };

  // ── Umbrales ───────────────────────────────────────────────────────────

  /// Días de historia que hacen falta para hablar de "cambio de régimen".
  static const minDays = 14;
  static const baselineDays = 90;

  /// Mínimo absoluto para salirse de lo normal (incidentes al día; % GPS).
  static double minAbs(EastDim d) => d == EastDim.gnss ? 5 : 2;

  static String countKey(EastDim d) => 'east:${d.name}';
  static const aliveKey = 'east:alive';

  // ── Estado propio ──────────────────────────────────────────────────────

  List<EastIncident> _incidents = [];
  Map<String, String> _lastStates = {};
  String? _snapshotAt;
  bool _loaded = false;

  @override
  void reload() => _loaded = false;

  void _load(WatchStore s) {
    if (_loaded) return;
    _loaded = true;
    final j = s.part(id);
    if (j is! Map) return;
    _incidents = [for (final x in (j['incidents'] as List? ?? const [])) ?EastIncident.fromJson(x)];
    _lastStates = {
      for (final e in ((j['states'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}',
    };
    _snapshotAt = j['snap'] as String?;
  }

  void _save(WatchStore s, DateTime now) {
    _incidents.removeWhere((i) => now.difference(i.at).inDays > 60);
    _incidents.sort((a, b) => b.at.compareTo(a.at));
    if (_incidents.length > 300) _incidents = _incidents.sublist(0, 300);
    s.setPart(id, {
      'incidents': [for (final i in _incidents) i.toJson()],
      'states': _lastStates,
      'snap': ?_snapshotAt,
    });
  }

  // ── Fusión de incidentes ───────────────────────────────────────────────

  static final _stop = RegExp(r'^(the|and|with|from|that|this|over|after|near|into|their|have|been|were|said|says)$');

  static Set<String> _tokens(String s) => {
    for (final w in s.toLowerCase().split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)))
      if (w.length >= 4 && !_stop.hasMatch(w)) w,
  };

  static double _jaccard(Set<String> a, Set<String> b) {
    if (a.isEmpty || b.isEmpty) return 0;
    final inter = a.intersection(b).length;
    return inter / (a.length + b.length - inter);
  }

  /// Añade un incidente o, si ya está (misma dimensión, país, 36 h y
  /// titular parecido), suma la fuente. Devuelve el incidente nuevo o null.
  EastIncident? _merge(EastIncident n) {
    final t = _tokens(n.title);
    for (var k = 0; k < _incidents.length; k++) {
      final o = _incidents[k];
      if (o.id == n.id) return null;
      if (o.dim != n.dim || o.country != n.country || o.at.difference(n.at).inHours.abs() > 36) continue;
      if (_jaccard(t, _tokens(o.title)) < 0.2) continue;
      if (o.sourceId == n.sourceId) return null;
      _incidents[k] = o.copyWith(
        sources: o.sources + 1,
        officialSources: o.officialSources + (n.official ? 1 : 0),
        attribution: n.attribution.index < o.attribution.index ? n.attribution : null,
        blamed: o.blamed ?? n.blamed,
        damage: o.damage || n.damage,
      );
      return null;
    }
    _incidents.insert(0, n);
    return n;
  }

  // ── Análisis ───────────────────────────────────────────────────────────

  @override
  Future<void> analyze(WatchRun run) async {
    final s = run.store;
    final now = run.now;
    _load(s);
    var added = 0;
    if (run.fresh.isNotEmpty) s.put(aliveKey, now, 1);
    final names = {for (final x in run.board.latest<SourceHealthReport>()?.sources ?? const <IntelSource>[]) x.id: x};

    for (final o in run.fresh) {
      if (o.sourceId == GnssCollector.source.id) {
        final pct = o.values['pct'];
        if (pct != null) {
          s.put(countKey(EastDim.gnss), o.at, pct, keepMax: true);
          for (final t in o.tags.where((t) => t.startsWith('area:'))) {
            s.put('east:gnss:${t.substring(5)}', o.at, pct, keepMax: true);
          }
        }
        continue;
      }
      // Una apuesta sobre lo que podría pasar no es un incidente.
      if (o.tags.contains('market')) continue;
      final src = _sources[o.sourceId] ?? names[o.sourceId];
      // De quien no vigila el flanco (la voz de un ministerio) solo entra lo
      // que ya desde el titular va de esto: no una felicitación de Año Nuevo.
      if (!_sources.containsKey(o.sourceId) && !o.tags.contains('cable') && !StrategicFilter.judgeBoth(o.title, o.titleEs).kept) continue;
      final official = o.tags.contains('official') || src?.kind == WatchSourceKind.official;
      final EastIncident? inc;
      if (o.tags.contains('cable')) {
        inc = EastIncident(
          id: o.id,
          at: o.at,
          country: 'FI',
          dim: EastDim.seabed,
          type: EventType.other,
          title: o.title,
          sourceId: o.sourceId,
          source: src?.name ?? o.sourceId,
          url: o.url,
          claimantBloc: src?.bloc ?? Bloc.intl,
          attribution: EastAttribution.unknown,
        );
      } else {
        final r = EastClassifier.read(o.title, summary: o.summary, countries: o.countries, official: official);
        inc = r == null
            ? null
            : EastIncident(
                id: o.id,
                at: o.at,
                country: r.country,
                dim: r.dim,
                type: r.type,
                title: o.title,
                sourceId: o.sourceId,
                source: src?.name ?? o.sourceId,
                url: o.url,
                claimantBloc: src?.bloc ?? Bloc.intl,
                official: official,
                attribution: r.attribution,
                blamed: r.blamed,
                damage: r.damage,
                officialSources: official ? 1 : 0,
              );
      }
      if (inc == null) continue;
      if (_merge(inc) case final n?) {
        s.bump(countKey(n.dim), n.at);
        added++;
      }
    }

    // Aviones militares de apoyo y cielos que se vacían (módulo OSINT).
    final snap = run.board.latest<WorldSnapshot>();
    if (snap != null && snap.checkedAt.toIso8601String() != _snapshotAt) {
      _snapshotAt = snap.checkedAt.toIso8601String();
      for (final i in snap.items) {
        if (i.feed != 'adsb' && i.feed != 'sky') continue;
        final p = i.point;
        final cc = i.country ?? (p == null ? null : _nearest(p.lat, p.lon));
        final inBox = p != null && p.lat >= 43 && p.lat <= 71 && p.lon >= 9 && p.lon <= 45;
        if (cc == null || (!EastFlankBoard.countries.contains(cc) && !inBox)) continue;
        final n = _merge(
          EastIncident(
            id: '${i.id}:${WatchStore.dayOf(i.at)}',
            at: i.at,
            country: cc,
            dim: EastDim.military,
            type: EventType.mobilize,
            title: i.title,
            sourceId: 'osint-${i.feed}',
            source: 'adsb.lol (recuentos de Centinela)',
            url: i.url,
          ),
        );
        if (n != null) {
          s.bump(countKey(n.dim), n.at);
          s.put(aliveKey, now, 1);
          added++;
        }
      }
    }

    final indicators = [for (final d in EastDim.values) indicator(s, d, now)];
    final recent = _incidents.where((i) => now.difference(i.at).inDays <= 30).toList()
      ..sort((a, b) => b.at.compareTo(a.at));
    run.publish(EastFlankBoard(source: 'watch', at: now, indicators: indicators, incidents: recent.take(150).toList()));

    _alerts(run, indicators, recent);
    _brief(run, indicators, recent);
    for (final i in indicators) {
      _lastStates[i.dim.name] = i.state.name;
    }
    if (added > 0 || run.fresh.isNotEmpty) _save(s, now);
  }

  static String? _nearest(double lat, double lon) {
    const centers = {
      'EE': (58.7, 25.0), 'LV': (56.9, 24.6), 'LT': (55.3, 23.9), 'PL': (52.1, 19.4), 'FI': (62.0, 25.5),
      'RO': (45.9, 24.9), 'DE': (51.2, 10.4), 'SE': (60.1, 15.0), 'BY': (53.7, 28.0), 'RU': (56.0, 38.0),
      'MD': (47.0, 28.5), 'NO': (64.5, 12.0), 'DK': (56.0, 10.0),
    };
    String? best;
    var bd = double.infinity;
    for (final e in centers.entries) {
      final d = pow(e.value.$1 - lat, 2) + pow((e.value.$2 - lon) * cos(lat * pi / 180), 2);
      if (d < bd) {
        bd = d.toDouble();
        best = e.key;
      }
    }
    return best;
  }

  /// El indicador de una dimensión hoy, frente a sus 90 días.
  static EastIndicator indicator(WatchStore s, EastDim d, DateTime now) {
    final key = countKey(d);
    final today = s.daily(key, now, now).first;
    final alive = s.daily(aliveKey, now.subtract(const Duration(days: baselineDays)), now.subtract(const Duration(days: 1)));
    final raw = s.daily(key, now.subtract(const Duration(days: baselineDays)), now.subtract(const Duration(days: 1)));
    // Para recuentos, un día vivo sin incidentes vale 0; para el GPS, solo los días medidos.
    final base = <double>[];
    for (var i = 0; i < raw.length; i++) {
      final v = raw[i];
      if (d == EastDim.gnss) {
        if (v != null) base.add(v);
      } else if (v != null || alive[i] != null) {
        base.add(v ?? 0);
      }
    }
    final value = today ?? 0;
    final unit = d == EastDim.gnss ? '% de aviones' : 'incidentes hoy';
    double? sum(int from, int to) {
      final v = s.daily(key, now.subtract(Duration(days: to)), now.subtract(Duration(days: from)));
      final have = v.whereType<double>().toList();
      if (d == EastDim.gnss) return have.isEmpty ? null : have.reduce((a, b) => a + b) / have.length;
      return have.fold<double>(0, (a, b) => a + b);
    }

    final last7 = sum(0, 6), prev7 = sum(7, 13), last30 = sum(0, 29), prev60 = sum(30, 89);
    final trend7 = last7 != null && prev7 != null && prev7 > 0 ? last7 / prev7 : null;
    final trend30 = last30 != null && prev60 != null && prev60 > 0
        ? (d == EastDim.gnss ? last30 / prev60 : (last30 / 30) / (prev60 / 60))
        : null;

    if (base.isEmpty) {
      return EastIndicator(
        dim: d,
        value: value,
        state: value >= minAbs(d) ? EastState.elevated : (value > 0 ? EastState.chronic : EastState.calm),
        unit: unit,
        trend7: trend7,
        trend30: trend30,
        detail: 'Línea base en construcción: aún no hay historia.',
      );
    }
    final sorted = [...base]..sort();
    double q(double p) => sorted[min(sorted.length - 1, max(0, (p * sorted.length).ceil() - 1))];
    final median = q(0.5), p75 = q(0.75), p95 = q(0.95);
    final below = sorted.where((x) => x < value).length;
    final equal = sorted.where((x) => x == value).length;
    final percentile = 100 * (below + equal / 2) / sorted.length;
    final yesterday = s.daily(key, now.subtract(const Duration(days: 1)), now.subtract(const Duration(days: 1))).first ?? 0;
    final enough = base.length >= minDays;
    final over = value >= minAbs(d);
    final EastState state;
    if (enough && over && value > p95 && yesterday > p95) {
      state = EastState.regime;
    } else if (over && (enough ? value > max(p75, median * 1.5) : value > max(2 * median, median + 2))) {
      state = EastState.elevated;
    } else if (median > 0 || value > 0) {
      state = EastState.chronic;
    } else {
      state = EastState.calm;
    }
    return EastIndicator(
      dim: d,
      value: value,
      state: state,
      unit: unit,
      baseline: median,
      p95: p95,
      percentile: percentile,
      trend7: trend7,
      trend30: trend30,
      days: base.length,
      detail: enough ? '' : 'Línea base en construcción (${base.length} de $minDays días): aún no hay «cambio de régimen».',
    );
  }

  // ── Alertas ────────────────────────────────────────────────────────────

  static const _actions = [
    'Sigue los avisos oficiales (OCAM y crisiscentrum.be).',
    'Repasa el plan familiar y ten la mochila a mano.',
    'Desconfía de vídeos sin fuente: espera a la confirmación oficial.',
  ];

  static String _week(DateTime t) {
    final d = t.toUtc();
    final jan1 = DateTime.utc(d.year);
    return '${d.year}-${((d.difference(jan1).inDays + jan1.weekday) / 7).ceil()}';
  }

  void _alerts(WatchRun run, List<EastIndicator> ind, List<EastIncident> recent) {
    final now = run.now;
    for (final i in recent.where((i) => now.difference(i.at).inHours <= 48)) {
      if (!i.confirmed || !EastFlankBoard.frontline.contains(i.country)) continue;
      if (i.dim != EastDim.incursion && i.dim != EastDim.sabotage && i.dim != EastDim.seabed) continue;
      final country = Countries.byCode(i.country)?.name ?? i.country;
      run.alert(
        IntelAlert(
          source: 'watch',
          at: now,
          key: 'east:p0:${i.id}',
          priority: IntelPriority.p0,
          official: i.officialSources > 0,
          origins: i.sources,
          country: i.country,
          topic: i.dim == EastDim.seabed || i.dim == EastDim.sabotage ? 'hybrid' : 'military',
          reach: 1,
          title: '${i.dim.label} con daños en $country',
          what: i.title,
          why: [
            'Lo confirma una fuente oficial (${i.officialSources}) y lo cuentan ${i.sources} fuentes distintas.',
            'Fuente: ${i.source}.',
            'Atribución: ${i.attribution.label.toLowerCase()}${i.blamed == null ? '' : ' (se señala a ${i.blamed})'}.',
          ],
          meaning:
              'Un hecho con daños en un país de la UE y la OTAN. No es una guerra abierta, pero sube la presión '
              'híbrida en Europa; Bélgica alberga la OTAN y el SHAPE.',
          actions: _actions,
          dimension: Dimension.eastFlank,
          basis: [i.id],
          url: i.url,
          level: 1,
        ),
      );
    }
    for (final x in ind.where((x) => x.state == EastState.regime)) {
      run.alert(
        IntelAlert(
          source: 'watch',
          at: now,
          key: 'east:regime:${x.dim.name}:${_week(now)}',
          priority: IntelPriority.p1,
          // Una estadística propia sobre lo recogido: un origen.
          originKeys: const {'centinela-este'},
          topic: 'military',
          reach: 1,
          title: 'Flanco Este: cambio de régimen en ${x.dim.label.toLowerCase()}',
          what:
              '${x.dim.what}. Hoy ${_fmt(x.value)} ${x.unit}; lo normal, ${_fmt(x.baseline ?? 0)}; '
              'por encima del percentil 95 dos días seguidos.',
          why: [
            'Percentil ${x.percentile?.round() ?? '—'} frente a ${x.days} días de historia.',
            if (x.trend7 != null) 'Últimos 7 días: ×${x.trend7!.toStringAsFixed(1)} frente a los 7 anteriores.',
          ],
          meaning: 'No es una señal suelta: algo ha cambiado de forma sostenida en el flanco este.',
          actions: const ['Mira la cronología del Flanco Este para ver qué incidentes lo explican.'],
          dimension: Dimension.eastFlank,
          level: 1,
        ),
      );
    }
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  // ── Briefing ───────────────────────────────────────────────────────────

  void _brief(WatchRun run, List<EastIndicator> ind, List<EastIncident> recent) {
    final now = run.now;
    final hot = ind.where((x) => x.state.index >= EastState.elevated.index).toList();
    final items = <BriefItem>[
      BriefItem(
        section: BriefSection.eastFlank,
        at: now,
        weight: hot.any((x) => x.state == EastState.regime) ? 0.95 : (hot.isEmpty ? 0.3 : 0.7),
        text: hot.isEmpty
            ? 'Flanco Este: todo dentro de lo normal de los últimos 90 días (que ya es un ruido híbrido alto).'
            : 'Flanco Este: ${hot.map((x) => '${x.dim.label.toLowerCase()} (${x.state.label.toLowerCase()})').join(', ')}; '
                  'lo demás, lo de siempre.',
      ),
      for (final i in recent.where((i) => now.difference(i.at).inHours <= 48).take(3))
        BriefItem(
          section: BriefSection.eastFlank,
          at: i.at,
          weight: i.confirmed ? 0.9 : (i.damage ? 0.7 : 0.5),
          text:
              '${Countries.byCode(i.country)?.name ?? i.country}: ${i.title} — ${i.source}'
              '${i.sources > 1 ? ' y ${i.sources - 1} más' : ''}; ${i.attribution.label.toLowerCase()}.',
          basis: [i.id],
          url: i.url,
          bloc: i.claimantBloc,
        ),
      for (final x in ind)
        if (_lastStates[x.dim.name] case final prev? when prev != x.state.name)
          BriefItem(
            section: BriefSection.changes,
            at: now,
            weight: x.state.index > (EastState.values.where((e) => e.name == prev).firstOrNull?.index ?? 0) ? 0.7 : 0.4,
            text:
                'Flanco Este, ${x.dim.label.toLowerCase()}: de «${EastState.values.where((e) => e.name == prev).firstOrNull?.label.toLowerCase() ?? prev}» '
                'a «${x.state.label.toLowerCase()}».',
          ),
      for (final x in hot)
        BriefItem(
          section: BriefSection.watch72h,
          at: now,
          weight: x.state == EastState.regime ? 0.8 : 0.5,
          text:
              'Vigilar ${x.dim.label.toLowerCase()} en el flanco este: si sigue por encima del percentil 95, '
              'el cambio es sostenido.',
        ),
    ];
    run.publish(BriefContribution(source: 'watch', at: now, part: id, items: items));
  }
}
