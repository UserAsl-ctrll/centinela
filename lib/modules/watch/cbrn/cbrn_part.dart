import 'dart:math';

import '../../../core/cbrn.dart';
import '../../../core/countries.dart';
import '../../../core/events.dart';
import '../../../core/geo.dart';
import '../../../core/situation.dart';
import '../../../core/watch.dart';
import '../part.dart';
import 'costly.dart';
import 'notices.dart';
import 'radiation.dart';
import 'sources.dart';
import 'travel.dart';

/// Radiación, avisos químicos y biológicos oficiales, y decisiones costosas
/// (consejos de viaje, espacio aéreo, seguros marítimos).
///
/// Detecta y repite avisos oficiales; no predice. No avisa por su cuenta:
/// publica cada hecho como [StrategicSignal] y el tablero [CbrnBoard].
///
/// Regla para la clase de prueba: solo es [EvidenceKind.official] la alerta
/// de una autoridad que pide protegerse cerca de ti. Un comunicado que
/// informa (OIEA, OPAQ, OMS, ECDC, o una alerta lejana) va como
/// [EvidenceKind.words], para que nunca haga sonar el teléfono por sí solo.
class CbrnPart implements WatchPart {
  /// [telerad]: la red belga es solo para uso personal. Antes de distribuir la
  /// app o cobrar por ella, permiso de la FANC o `telerad: false`.
  CbrnPart({List<Collector>? collectors, this.telerad = true}) : collectors = collectors ?? defaultCollectors(telerad: telerad);

  final bool telerad;
  late final networks = networksFor(telerad: telerad);

  static List<RadNetwork> networksFor({required bool telerad}) => [
    for (final n in RadParse.all)
      if (telerad || n.key != RadParse.telerad.key) n,
  ];

  @override
  String get id => 'cbrn';
  @override
  final List<Collector> collectors;

  static List<Collector> defaultCollectors({bool telerad = true}) => [
    for (final n in networksFor(telerad: telerad)) RadiationCollector(n),
    RainCollector(),
    CapCollector(),
    NlAlertCollector(),
    UkAlertCollector(),
    BulletinCollector(
      source: CbrnSources.iaea,
      feeds: [Uri.parse('https://www.iaea.org/feeds/topnews')],
      keep: CbrnText.iaeaRelevant,
      kind: CbrnKind.nuclear,
      dimension: Dimension.world,
    ),
    BulletinCollector(
      source: CbrnSources.opcw,
      feeds: [Uri.parse('https://www.opcw.org/rss.xml')],
      keep: CbrnText.opcwRelevant,
      kind: CbrnKind.chemical,
      dimension: Dimension.world,
    ),
    BulletinCollector(
      source: CbrnSources.ecdc,
      feeds: [
        for (final t in const [1307, 1310, 1295]) Uri.parse('https://www.ecdc.europa.eu/en/taxonomy/term/$t/feed'),
      ],
      keep: CbrnText.ecdcRelevant,
      kind: CbrnKind.biological,
      dimension: Dimension.belgium,
    ),
    WhoCollector(),
    TravelCollector.usa,
    TravelCollector.germany,
    TravelCollector.netherlands,
    UkTravelCollector(),
    BeTravelCollector(),
    EasaCollector(),
    JwcCollector(),
  ];

  /// Alerta oficial «cerca»: a menos de esto de ti.
  static const warnKm = 60.0;

  /// Los comunicados se publican como señal estos días.
  static const signalFor = Duration(hours: 72);

  /// Países europeos en los que cualquier subida de consejo de viaje cuenta.
  static const europe = {
    'AL', 'AD', 'AT', 'BE', 'BA', 'BG', 'BY', 'CH', 'CY', 'CZ', 'DE', 'DK', 'EE', 'ES', 'FI', 'FR', 'GB', 'GE', 'GR', 'HR',
    'HU', 'IE', 'IS', 'IT', 'LI', 'LT', 'LU', 'LV', 'MC', 'MD', 'ME', 'MK', 'MT', 'NL', 'NO', 'PL', 'PT', 'RO', 'RS', 'RU',
    'SE', 'SI', 'SK', 'SM', 'TR', 'UA', 'XK',
  };

  static const _clustersKey = 'cbrn:clusters';

  /// Señales publicadas desde que arrancó la app: id → si estaba resuelta.
  final _sent = <String, String>{};

  @override
  Future<void> analyze(WatchRun run) async {
    final now = run.now;
    final fix = run.board.latest<LocationFix>()?.point;
    final here = fix ?? Countries.byCode(run.home)?.center;

    // ── Radiación ──
    final tracks = [for (final n in networks) ...RadMemory.of(run.store, n.key).tracks(n.label)];
    final suspicious = RadRules.suspicious(tracks, now);
    final verdicts = [
      for (final g in RadRules.groups(tracks, now))
        (g, RadRules.judge(g, mm: RainCollector.known(run.store, g.key, now), suspicious: suspicious)),
    ];
    // La lluvia se pide donde haga falta saberla.
    run.store.setPart(RainCollector.wantKey, {
      for (final (g, _) in verdicts.take(5)) g.key: [g.center.lat, g.center.lon],
    });
    final clusters = _clusters(run, verdicts, tracks, here);
    final near = _near(tracks, here, now);
    final state = _state(near, clusters, here);

    // ── Avisos oficiales ──
    final notices = _notices(run, here);

    // ── Decisiones costosas ──
    final travel = TravelBook.of(run.store).moves;
    final moves = [
      for (final m in travel) m.move,
      ...CostlyJson.stored(run.store, now),
    ]..sort((a, b) => b.at.compareTo(a.at));

    _signals(run, notices, travel);

    run.publish(
      CbrnBoard(
        source: 'watch',
        at: now,
        radiation: state,
        note: _note(state, near, verdicts, here, run),
        nearby: [for (final t in near.take(12)) t.station(here)],
        clusters: clusters,
        notices: notices,
        moves: moves.take(40).toList(),
        silent: _silent(run),
        stationsAlive: tracks.where((t) => t.fresh(now)).length,
        learning: near.isNotEmpty && near.where((t) => t.usual == null).length * 2 > near.length,
        usesLocation: fix != null,
      ),
    );
    _brief(run, clusters, notices, travel);
  }

  /// Estaciones con lectura reciente a menos de [RadRules.nearKm], de la más
  /// cercana a la más lejana.
  static List<RadTrack> _near(List<RadTrack> tracks, GeoPoint? here, DateTime now) {
    if (here == null) return const [];
    final d = {
      for (final t in tracks)
        if (t.fresh(now)) t: Geo.distanceM(here, t.point) / 1000,
    };
    return [
      for (final t in d.keys)
        if (d[t]! <= RadRules.nearKm) t,
    ]..sort((a, b) => d[a]!.compareTo(d[b]!));
  }

  static RadiationState _state(List<RadTrack> near, List<RadCluster> clusters, GeoPoint? here) {
    if (clusters.any((c) => (c.km ?? double.infinity) <= RadRules.nearKm)) return RadiationState.elevated;
    if (here == null || near.length < RadRules.minStations) return RadiationState.noData;
    if (Geo.distanceM(here, near.first.point) / 1000 > RadRules.blindKm) return RadiationState.noData;
    return RadiationState.normal;
  }

  /// Los grupos confirmados, con id estable, y su señal al empezar y al
  /// acabar.
  List<RadCluster> _clusters(WatchRun run, List<(RadGroup, RadVerdict)> verdicts, List<RadTrack> tracks, GeoPoint? here) {
    final now = run.now;
    final stored = run.store.part(_clustersKey);
    final old = <String, Map<String, Object?>>{
      if (stored is Map)
        for (final e in stored.entries)
          if (e.value case final Map v) '${e.key}': {for (final x in v.entries) '${x.key}': x.value},
    };
    final next = <String, Map<String, Object?>>{};
    final out = <RadCluster>[];
    final byId = {for (final t in tracks) t.id: t};
    final hot = {for (final (g, _) in verdicts) g: {for (final t in g.tracks) t.id}};

    for (final (g, v) in verdicts) {
      final prev = old.entries
          .where((e) => !next.containsKey(e.key) && (e.value['s'] as List? ?? const []).any(hot[g]!.contains))
          .firstOrNull;
      // Ya confirmado: que ahora llueva no lo borra.
      if (v != RadVerdict.confirmed && prev == null) continue;
      final top = g.tracks.reduce((a, b) => a.nsv >= b.nsv ? a : b);
      final since = DateTime.tryParse('${prev?.value['at']}') ?? g.tracks.map((t) => t.highSince ?? t.at).reduce((a, b) => a.isBefore(b) ? a : b);
      final cid = prev?.key ?? 'cbrn:rad:${g.key}:${since.toUtc().toIso8601String().substring(0, 10)}';
      final cluster = RadCluster(
        id: cid,
        place: top.name,
        country: top.country,
        lat: g.center.lat,
        lon: g.center.lon,
        stations: g.tracks.length,
        maxNsv: top.nsv,
        usual: top.usual ?? CbrnBoard.naturalHigh,
        since: since,
        at: g.tracks.map((t) => t.at).reduce((a, b) => a.isAfter(b) ? a : b),
        networks: {for (final t in g.tracks) t.network},
        km: here == null ? null : Geo.distanceM(here, g.center) / 1000,
      );
      out.add(cluster);
      next[cid] = {
        'at': since.toUtc().toIso8601String(),
        's': hot[g]!.toList(),
        'la': g.center.lat,
        'lo': g.center.lon,
        'n': top.name,
        'c': top.country,
      };
      _publishCluster(run, cluster);
    }

    // Los que ya no aparecen: acabados solo si sus estaciones responden y
    // han vuelto a lo suyo. Si callan, siguen abiertos (no sabemos).
    for (final e in old.entries) {
      if (next.containsKey(e.key)) continue;
      final members = [
        for (final s in (e.value['s'] as List? ?? const [])) ?byId['$s'],
      ];
      final alive = members.where((t) => t.fresh(now)).toList();
      final back = alive.length >= RadRules.minStations && alive.every((t) => !t.high);
      final since = DateTime.tryParse('${e.value['at']}') ?? now;
      if (back || now.difference(since).inDays > 30) {
        _publishCleared(run, e.key, e.value);
        continue;
      }
      next[e.key] = e.value;
      if (members.isEmpty) continue;
      final top = members.reduce((a, b) => a.nsv >= b.nsv ? a : b);
      final la = (e.value['la'] as num?)?.toDouble() ?? top.point.lat;
      final lo = (e.value['lo'] as num?)?.toDouble() ?? top.point.lon;
      out.add(
        RadCluster(
          id: e.key,
          place: '${e.value['n'] ?? top.name}',
          country: '${e.value['c'] ?? top.country}',
          lat: la,
          lon: lo,
          stations: members.length,
          maxNsv: top.nsv,
          usual: top.usual ?? CbrnBoard.naturalHigh,
          since: since,
          at: top.at,
          networks: {for (final t in members) t.network},
          km: here == null ? null : Geo.distanceM(here, GeoPoint(la, lo)) / 1000,
        ),
      );
    }
    run.store
      ..setPart(_clustersKey, next)
      ..setPart(RadiationCollector.lockedKey, [
        for (final c in next.values) ...(c['s'] as List? ?? const []),
      ]);
    return out..sort((a, b) => (a.km ?? 1e9).compareTo(b.km ?? 1e9));
  }

  void _publishCluster(WatchRun run, RadCluster c) => _send(
    run,
    StrategicSignal(
      source: 'watch',
      at: run.now,
      id: c.id,
      domain: SituationDomain.cbrn,
      evidence: SituationEvidence(
        id: '${c.id}:${c.stations}:${c.maxNsv}',
        kind: EvidenceKind.measurement,
        origin: (c.networks.toList()..sort()).join(' y '),
        outlet: c.networks.join(', '),
        title:
            '${c.stations} estaciones vecinas a ${c.place} miden más radiación de lo suyo: hasta ${c.maxNsv} nSv/h '
            '(lo suyo, ${c.usual}). La lluvia no lo explica. Causa desconocida.',
        at: c.at,
        url: _networkUrl(c.networks),
      ),
      places: {c.country},
      lat: c.lat,
      lon: c.lon,
      headline: 'Radiación por encima de lo normal cerca de ${c.place}, causa desconocida',
    ),
    '${c.stations}:${c.maxNsv ~/ 50}',
  );

  void _publishCleared(WatchRun run, String cid, Map<String, Object?> v) => _send(
    run,
    StrategicSignal(
      source: 'watch',
      at: run.now,
      id: cid,
      domain: SituationDomain.cbrn,
      evidence: SituationEvidence(
        id: '$cid:fin',
        kind: EvidenceKind.measurement,
        origin: 'Redes de radiación',
        title: 'Las estaciones cerca de ${v['n']} han vuelto a medir lo suyo.',
        at: run.now,
        against: true,
      ),
      places: {if (v['c'] != null) '${v['c']}'},
      lat: (v['la'] as num?)?.toDouble(),
      lon: (v['lo'] as num?)?.toDouble(),
      resolved: true,
    ),
    'fin',
  );

  static String? _networkUrl(Set<String> labels) =>
      RadParse.all.where((n) => labels.contains(n.label)).firstOrNull?.source.url;

  static String _note(
    RadiationState state,
    List<RadTrack> near,
    List<(RadGroup, RadVerdict)> verdicts,
    GeoPoint? here,
    WatchRun run,
  ) {
    if (state == RadiationState.noData) {
      final last = RadMemory.of(run.store, RadParse.telerad.key).at;
      return last == null
          ? 'Aún no ha llegado ninguna lectura de tu zona.'
          : 'No hay lecturas de las últimas cuatro horas a menos de ${RadRules.blindKm.round()} km. '
                'Mira la web de la autoridad de tu país.';
    }
    if (state == RadiationState.elevated) {
      return 'Nadie ha dicho aún la causa. Espera a la autoridad: sin su aviso no hay que tomar nada ni marcharse.';
    }
    final by = {
      for (final (g, v) in verdicts)
        if (here != null && Geo.distanceM(here, g.center) / 1000 <= RadRules.nearKm) v,
    };
    if (by.contains(RadVerdict.rain)) {
      return 'Varias estaciones han subido con la lluvia. Es natural: arrastra gas radón del aire y se pasa en unas horas.';
    }
    if (by.contains(RadVerdict.rainUnknown)) {
      return 'Varias estaciones han subido, pero no sabemos si es por la lluvia. Lo comprobamos en la próxima vuelta.';
    }
    if (by.contains(RadVerdict.networkWide)) {
      return 'Casi toda una red ha subido a la vez: suele ser un cambio de cálculo o un fallo. No lo damos por bueno.';
    }
    final single = near.where((t) => t.high).length;
    if (single > 0) {
      return '${single == 1 ? 'Una estación mide' : '$single estaciones miden'} más de lo suyo, sin confirmar: '
          'puede ser lluvia, una avería o una obra.';
    }
    return '';
  }

  List<String> _silent(WatchRun run) => [
    for (final c in collectors)
      if (run.store.health[c.id] case final h? when h.failures > 0 && c.id != CbrnSources.rain.id)
        c.sources.first.name,
  ];

  // ── Avisos oficiales ───────────────────────────────────────────────────

  List<CbrnNotice> _notices(WatchRun run, GeoPoint? here) {
    final now = run.now;
    final names = {
      for (final c in collectors)
        for (final s in c.sources) s.id: s.name,
    };
    final live = {for (final x in (run.store.part(CapCollector.liveKey) as List? ?? const [])) 'cbrn:cap:$x'};
    final all = run.store.observations(since: now.subtract(cbrnWindow), tag: CbrnTag.notice).toList()
      ..sort((a, b) => b.at.compareTo(a.at));
    return [
      for (final o in all)
        () {
          final until = o.values['until'];
          final end = until == null ? null : DateTime.fromMillisecondsSinceEpoch(until.toInt(), isUtc: true);
          final p = o.lat == null || o.lon == null ? null : GeoPoint(o.lat!, o.lon!);
          final km = p == null || here == null ? null : Geo.distanceM(here, p) / 1000;
          final clear = o.tags.contains(CbrnTag.clear);
          return CbrnNotice(
            id: o.id,
            kind: CbrnTag.kindOf(o.tags),
            issuer: names[o.sourceId] ?? o.sourceId,
            title: o.shownTitle,
            summary: o.shownSummary,
            at: o.at,
            until: end,
            url: o.url,
            places: o.countries,
            lat: o.lat,
            lon: o.lon,
            km: km,
            warning: o.tags.contains(CbrnTag.warning),
            ended:
                clear ||
                (end != null && !end.isAfter(now)) ||
                (o.sourceId == CbrnSources.cap.id && !live.contains(o.id)) ||
                _clearedLater(o, all),
          );
        }(),
    ];
  }

  /// Otro mensaje posterior de la misma fuente, en la misma zona, dice que ya
  /// pasó.
  static bool _clearedLater(Observation o, List<Observation> all) {
    if (!o.tags.contains(CbrnTag.warning) || o.lat == null || o.lon == null) return false;
    final p = GeoPoint(o.lat!, o.lon!);
    return all.any(
      (x) =>
          x.sourceId == o.sourceId &&
          x.tags.contains(CbrnTag.clear) &&
          x.at.isAfter(o.at) &&
          x.at.difference(o.at) < const Duration(hours: 24) &&
          x.lat != null &&
          x.lon != null &&
          Geo.distanceM(p, GeoPoint(x.lat!, x.lon!)) < 15000,
    );
  }

  // ── Señales ────────────────────────────────────────────────────────────

  /// Publica si es nueva o ha cambiado. Una resuelta que nunca se anunció no
  /// se publica, salvo las de radiación (se guardan entre arranques).
  void _send(WatchRun run, StrategicSignal s, String version, {bool onlyIfOpen = false}) {
    if (_sent[s.id] == version) return;
    if (onlyIfOpen && !_sent.containsKey(s.id)) return;
    _sent[s.id] = version;
    run.publish(s);
  }

  static SituationDomain _domain(CbrnKind k) => switch (k) {
    CbrnKind.biological => SituationDomain.health,
    _ => SituationDomain.cbrn,
  };

  void _signals(WatchRun run, List<CbrnNotice> notices, List<TravelMove> travel) {
    final now = run.now;
    for (final n in notices) {
      // Un aviso local de otra cosa (luz, agua) no es de esta capa.
      if (n.kind == CbrnKind.other || (now.difference(n.at) > signalFor && !_sent.containsKey(n.id))) continue;
      // Con zona, por distancia; sin ella, basta con que sea de tu país.
      final close = n.km == null ? n.places.contains(run.home) : n.km! <= warnKm;
      final official = n.warning && close;
      _send(
        run,
        StrategicSignal(
          source: 'watch',
          at: now,
          id: n.id,
          domain: _domain(n.kind),
          evidence: SituationEvidence(
            id: n.id,
            kind: official ? EvidenceKind.official : EvidenceKind.words,
            origin: n.issuer,
            outlet: n.issuer,
            title: n.title,
            at: n.at,
            url: n.url,
            against: n.ended,
          ),
          places: n.places,
          lat: n.lat,
          lon: n.lon,
          resolved: n.ended,
          headline: n.title,
        ),
        '${n.ended ? 'fin' : 'abierto'}:$official',
        onlyIfOpen: n.ended,
      );
    }

    // Consejos de viaje: solo lo que endurece de verdad, y su vuelta atrás.
    final seen = <String>{};
    for (final m in travel) {
      if (!seen.add(m.id)) continue; // El último de cada gobierno y país.
      final counts = m.to.whole >= 3 || (europe.contains(m.country) && (m.to.part >= 3 || m.to.whole >= 2));
      final raised = m.up && counts;
      if (now.difference(m.at) > const Duration(days: 14)) continue;
      _send(
        run,
        _costly(run, m.move, resolved: !raised),
        '${m.from.code}:${m.to.code}:${m.at.millisecondsSinceEpoch}',
        onlyIfOpen: !raised,
      );
    }
    for (final m in CostlyJson.stored(run.store, now)) {
      if (now.difference(m.at) > const Duration(days: 14)) continue;
      // Una revisión de la EASA puede ser a mejor: no cuenta como señal.
      if (m.up == null && m.kind == CostlyKind.airspace) continue;
      _send(run, _costly(run, m), 'abierto');
    }
  }

  static StrategicSignal _costly(WatchRun run, CostlyMove m, {bool resolved = false}) => StrategicSignal(
    source: 'watch',
    at: run.now,
    id: m.id,
    domain: m.kind == CostlyKind.shipping ? SituationDomain.economic : SituationDomain.political,
    evidence: SituationEvidence(
      id: '${m.id}:${m.at.millisecondsSinceEpoch}',
      kind: EvidenceKind.costly,
      origin: m.issuer,
      outlet: m.issuer,
      title: m.detail.isEmpty ? m.title : '${m.title}. ${m.detail}',
      at: m.at,
      url: m.url,
      against: resolved,
    ),
    places: m.places,
    resolved: resolved,
    headline: m.title,
  );

  // ── Briefing ───────────────────────────────────────────────────────────

  void _brief(WatchRun run, List<RadCluster> clusters, List<CbrnNotice> notices, List<TravelMove> travel) {
    final now = run.now;
    final items = <BriefItem>[
      for (final c in clusters.take(2))
        BriefItem(
          section: BriefSection.belgium,
          at: c.at,
          weight: 0.95,
          text:
              'Radiación: ${c.stations} estaciones vecinas a ${c.place} por encima de lo suyo '
              '(hasta ${c.maxNsv} nSv/h). Causa desconocida; espera a la autoridad.',
          basis: [c.id],
        ),
      for (final n in notices.where((n) => n.warning && !n.ended && (n.km ?? 1e9) <= warnKm).take(2))
        BriefItem(section: BriefSection.belgium, at: n.at, weight: 0.9, text: '${n.issuer}: ${n.title}', basis: [n.id], url: n.url),
      for (final m in travel.where((m) => now.difference(m.at).inHours <= 24).take(3))
        BriefItem(
          section: BriefSection.changes,
          at: m.at,
          weight: min(0.8, 0.4 + 0.1 * m.to.whole),
          text: '${m.title}. Antes: ${m.from.label}.',
          basis: [m.id],
          url: m.issuer.source.url,
        ),
    ];
    run.publish(BriefContribution(source: 'watch', at: now, part: id, items: items));
  }
}
