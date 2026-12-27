/// Buscar los problemas antes de que pasen.
///
/// Tres fuentes, siempre distinguibles:
/// 1. Situaciones que van a más o que ya están pasando.
/// 2. El horizonte: puntos débiles conocidos de Bélgica y Europa, con su
///    fuente y su fecha (assets/intel/weaknesses.json). Duermen hasta que un
///    indicador que la app ya mide los despierta.
/// 3. Lo que propone la inteligencia al leer: sin confirmar, caduca solo, y
///    solo sube si lo respaldan dos orígenes.
///
/// Gravedad (cuánto daño te haría) y probabilidad (cuántas veces pasa) van
/// siempre por separado. Sin una frecuencia comprobada no hay número.
library;

import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import 'advice.dart';
import 'base_rates.dart';
import 'brain.dart';
import 'crisis_topics.dart';
import 'events.dart';
import 'forecast.dart';
import 'personal.dart';
import 'rings.dart';
import 'situation.dart';
import 'situation_theatres.dart';
import 'strategic_filter.dart';
import 'warning.dart';
import 'watch.dart' show Dimension;
import 'watch_dims.dart';
import 'watch_east.dart';

enum WakeKind {
  /// Una situación abierta (también las débiles) que va de esto.
  situation,

  /// Una dimensión del flanco este por encima de lo normal.
  east,

  /// Un suceso del mundo de cierta gravedad, cerca.
  world,

  /// Un indicador del centro (gas almacenado, avisos del CCB…).
  dim,

  /// Señales que se juntan en un país.
  warning,
}

/// Algo que la app ya mide y que despierta un punto débil.
class Wake {
  const Wake({required this.kind, this.topics = const [], this.words = const [], this.places = const {}, this.ref = '', this.level = 0, this.origins = 1});
  final WakeKind kind;
  final List<CrisisTopic> topics;

  /// Una palabra del título (vacío: basta el tema).
  final List<String> words;
  final Set<String> places;

  /// Según el tipo: la dimensión, el peligro, el indicador o el país.
  final String ref;

  /// Desde qué nivel cuenta (el índice de la escala de cada tipo).
  final int level;

  /// Orígenes independientes que hacen falta.
  final int origins;

  static Wake? fromJson(Object? j) {
    if (j is! Map) return null;
    final kind = WakeKind.values.where((k) => k.name == j['kind']).firstOrNull;
    if (kind == null) return null;
    return Wake(
      kind: kind,
      topics: [for (final t in (j['topics'] as List? ?? const [])) ?CrisisTopic.named(t)],
      words: [for (final w in (j['words'] as List? ?? const [])) '$w'.toLowerCase()],
      places: {for (final p in (j['places'] as List? ?? const [])) '$p'},
      ref: '${j['ref'] ?? ''}',
      level: (j['level'] as num?)?.toInt() ?? 0,
      origins: (j['origins'] as num?)?.toInt() ?? 1,
    );
  }
}

/// Un punto débil estructural: no es una noticia, es algo que se sabe.
class Weakness {
  const Weakness({
    required this.id,
    required this.title,
    required this.weakness,
    required this.domain,
    required this.severity,
    required this.reach,
    required this.topics,
    required this.source,
    required this.published,
    required this.wakes,
    this.rate,
  });
  final String id;

  /// Lo que podría pasar.
  final String title;

  /// Por qué podría pasar: el punto débil.
  final String weakness;
  final SituationDomain domain;
  final int severity;
  final int reach;
  final List<CrisisTopic> topics;
  final BookSource source;

  /// Fecha del informe (`2025-06`).
  final String published;
  final List<Wake> wakes;

  /// Id de la tasa base que lo mide, si la hay.
  final String? rate;

  static Weakness? fromJson(Object? j) {
    if (j is! Map) return null;
    final domain = SituationDomain.values.where((d) => d.name == j['domain']).firstOrNull;
    final source = BookSource.fromJson(j['source']);
    if (domain == null || source == null || j['id'] is! String) return null;
    return Weakness(
      id: j['id'] as String,
      title: '${j['title']}',
      weakness: '${j['weakness']}',
      domain: domain,
      severity: ((j['severity'] as num?)?.toInt() ?? 1).clamp(1, 3),
      reach: ((j['reach'] as num?)?.toInt() ?? 1).clamp(0, 2),
      topics: [for (final t in (j['topics'] as List? ?? const [])) ?CrisisTopic.named(t)],
      source: source,
      published: '${j['date'] ?? ''}',
      wakes: [for (final w in (j['wakes'] as List? ?? const [])) ?Wake.fromJson(w)],
      rate: j['rate'] as String?,
    );
  }
}

abstract final class Weaknesses {
  static const asset = 'assets/intel/weaknesses.json';
  static List<Weakness> _all = const [];
  static List<Weakness> get all => _all;

  static Future<void> load([Future<String> Function(String path)? read]) async {
    if (_all.isNotEmpty) return;
    use(await (read ?? rootBundle.loadString)(asset).timeout(const Duration(seconds: 10)));
  }

  static void use(String raw) {
    final j = jsonDecode(raw);
    _all = [for (final w in (j is Map ? j['weaknesses'] : null) as List? ?? const []) ?Weakness.fromJson(w)];
  }

  static Weakness? byId(String id) => _all.where((w) => w.id == id).firstOrNull;
}

/// Lo último de cada parte que mira el tablero.
class ThreatInputs {
  const ThreatInputs({
    required this.now,
    this.profile = const PersonalProfile(),
    this.board,
    this.world,
    this.east,
    this.dims,
    this.warning,
    this.coverage,
    this.home = 'BE',
  });
  final DateTime now;
  final PersonalProfile profile;
  final SituationBoard? board;
  final WorldSnapshot? world;
  final EastFlankBoard? east;
  final DimensionsBoard? dims;
  final WarningBoard? warning;
  final CoverageBoard? coverage;
  final String home;
}

/// Lo que ha despertado un punto débil.
class _Hit {
  const _Hit(this.text, {this.evidence = const [], this.situation, this.at});
  final String text;
  final List<SituationEvidence> evidence;
  final Situation? situation;
  final DateTime? at;
}

/// Una propuesta de la inteligencia, guardada mientras no caduque.
class _Proposal {
  _Proposal(this.id, this.first, this.p);
  final String id;
  final DateTime first;
  ThreatProposal p;
}

/// Una comprobación abierta: ¿acabó pasando lo que se dijo?
class _Check {
  _Check({required this.id, required this.key, required this.title, required this.kind, required this.at, required this.due, Set<int>? seen}) : seen = seen ?? {};
  final String id;

  /// El punto débil o la propuesta.
  final String key;
  final String title;
  final String kind;
  final DateTime at;
  final DateTime due;

  /// Días en que se pudo mirar.
  final Set<int> seen;
}

/// Hace el tablero. Sin bus, sin red y sin IA: lo mismo da siempre lo mismo.
class ThreatEngine {
  /// Un punto débil despierto sigue así este tiempo tras la última señal.
  static const staysAwake = Duration(days: 2);

  /// Una propuesta de la IA que nadie renueva se va.
  static const proposalLife = Duration(days: 10);
  static const maxProposals = 8;

  /// Plazos de las comprobaciones.
  static const horizonCheck = Duration(days: 90);
  static const buildingCheck = Duration(days: 30);
  static const minSeen = 0.9;

  final _first = <String, DateTime>{};
  final _awake = <String, ({DateTime last, String text})>{};
  final _proposals = <String, _Proposal>{};
  final _checks = <String, _Check>{};

  int get proposals => _proposals.length;

  /// Apunta una propuesta. Sin cita, sin pruebas con enlace o sin título no
  /// entra. Devuelve si ha entrado.
  bool propose(ThreatProposal p) {
    final title = p.title.trim();
    if (title.length < 8 || title.length > 160 || p.quote.trim().length < 12 || p.weakness.trim().isEmpty) return false;
    if (!p.evidence.any((e) => (e.url ?? '').startsWith('http'))) return false;
    if (p.id.isEmpty) return false;
    final id = 'ia:${p.id}';
    final had = _proposals[id] ?? _proposals.values.where((x) => x.p.domain == p.domain && _alike(x.p.title, title)).firstOrNull;
    if (had != null) {
      // La misma idea otra vez: suma sus pruebas.
      final ids = {for (final e in p.evidence) e.id};
      had.p = ThreatProposal(
        source: p.source,
        at: p.at,
        id: had.p.id,
        byAi: p.byAi || had.p.byAi,
        title: had.p.title,
        domain: p.domain,
        weakness: p.weakness,
        quote: p.quote,
        countries: {...had.p.countries, ...p.countries},
        evidence: [...p.evidence, for (final e in had.p.evidence) if (!ids.contains(e.id)) e].take(12).toList(),
      );
      return true;
    }
    _proposals[id] = _Proposal(id, p.at, p);
    if (_proposals.length > maxProposals) {
      final old = _proposals.values.reduce((a, b) => a.p.at.isBefore(b.p.at) ? a : b);
      _proposals.remove(old.id);
    }
    return true;
  }

  static List<String> _words(String s) => [
    for (final m in RegExp(r'[\p{L}\p{N}]+', unicode: true).allMatches(s.toLowerCase()))
      if (m[0]!.length > 3) m[0]!,
  ];

  /// Dos títulos que dicen lo mismo: comparten la mayoría de las palabras.
  static bool _alike(String a, String b) {
    final x = _words(a).toSet(), y = _words(b).toSet();
    if (x.isEmpty || y.isEmpty) return false;
    return x.intersection(y).length * 3 >= (x.length < y.length ? x.length : y.length) * 2;
  }

  // ─────────────────────────────────────────────────────────── El tablero ──

  List<Threat> build(ThreatInputs i) {
    final open = [for (final s in i.board?.situations ?? const <Situation>[]) if (!s.closed) s];
    final used = <String>{};
    final out = <Threat>[];

    // 1. Situaciones que van a más o que ya pasan.
    final rising = [for (final s in open) if (_counts(s)) s];
    final hits = {for (final w in Weaknesses.all) w.id: _hits(w, i)};
    for (final s in rising) {
      final w = _best(s, hits, used);
      if (w != null) used.add(w.id);
      out.add(_ofSituation(s, w, i));
    }

    // 2. El horizonte.
    for (final w in Weaknesses.all) {
      final h = hits[w.id]!;
      if (h.isNotEmpty) _awake[w.id] = (last: i.now, text: h.first.text);
      if (used.contains(w.id)) continue;
      out.add(_ofWeakness(w, h, i));
    }
    _awake.removeWhere((_, v) => i.now.difference(v.last) > staysAwake);

    // 3. Lo que propone la inteligencia.
    _proposals.removeWhere((_, p) => i.now.difference(p.p.at) > proposalLife);
    for (final p in _proposals.values) {
      if (Weaknesses.all.any((w) => _alike(w.title, p.p.title)) || out.any((t) => t.situationId != null && _alike(t.title, p.p.title))) continue;
      out.add(_ofProposal(p, i));
    }

    final alive = {for (final t in out) t.id};
    _first.removeWhere((k, _) => !alive.contains(k));
    out.sort((a, b) {
      final c = weigh(b, i.profile).compareTo(weigh(a, i.profile));
      return c != 0 ? c : a.id.compareTo(b.id);
    });
    return out;
  }

  /// ¿Es ya una amenaza, y no algo que solo se sigue?
  /// Lo lejano se sigue en su sitio, y si te puede llegar lo cuenta su punto
  /// débil (petróleo, chips, rutas).
  static bool _counts(Situation s) =>
      s.tier.index >= ActionTier.prepare.index || (s.trend > 0 && s.origins.length >= 3 && s.reach >= 1 && _hard(s));

  /// En un tablero que se sigue siempre, que haya más noticias no basta: unas
  /// elecciones no son una amenaza. Tiene que haber pasado algo de fuerza.
  static bool _hard(Situation s) =>
      Theatres.ofSituation(s.id) == null ||
      s.events.isEmpty ||
      s.events.any((e) => StrategicFilter.judge(e.title).ideas.any(_force.contains));

  static const _force = {
    'weapon', 'battle', 'terror', 'kinetic', 'violation', 'airspace', 'mobilize', 'nucpost', 'troops', 'drills', //
    'cbrn', 'sabotage', 'seabed', 'gnss', 'cyber', 'shadowfleet', 'seized', 'outage', 'ultimatum', 'borderclose', 'coup',
  };

  /// Cuánto te importa: gravedad × cercanía × etapa × confianza, y un poco más
  /// si tu casa depende de ello.
  static double weigh(Threat t, PersonalProfile p) {
    final near = const [0.35, 0.7, 1.0][t.reach.clamp(0, 2)];
    final stage = switch (t.stage) {
      ThreatStage.horizon => 0.3,
      ThreatStage.building => 0.75,
      ThreatStage.active => 1.0,
    };
    final sure = switch (t.confidence) {
      Confidence.low => 0.6,
      Confidence.medium => 0.8,
      Confidence.high => 1.0,
    };
    final mine = [for (final n in t.topics) ?CrisisTopic.named(n)].any((x) => x.deps.any(p.deps.contains));
    return t.severity * near * stage * sure * (mine ? 1.25 : 1);
  }

  /// Cuánto daño te haría, por capa y cercanía. No depende de lo probable.
  static int severityOf(Situation s) {
    // Un tablero lleva la suya: unas elecciones tensas en los Balcanes no son
    // el flanco este.
    final board = Theatres.ofSituation(s.id);
    if (board != null && s.tier.index < ActionTier.act.index) return board.severity;
    final base = switch (s.domain) {
      SituationDomain.military || SituationDomain.cbrn => 3,
      SituationDomain.hybrid ||
      SituationDomain.cyber ||
      SituationDomain.energy ||
      SituationDomain.health ||
      SituationDomain.economic ||
      SituationDomain.natural => 2,
      SituationDomain.political || SituationDomain.social || SituationDomain.space => 1,
    };
    final here = s.reach == 2 && s.tier.index >= ActionTier.act.index ? 1 : 0;
    final far = s.reach == 0 ? 1 : 0;
    return (base + here - far).clamp(1, 3);
  }

  DateTime _since(String id, DateTime now) => _first.putIfAbsent(id, () => now);

  Threat _finish(Threat t, PersonalProfile p, DateTime now, {List<Advice>? advice}) => Threat(
    id: t.id,
    title: t.title,
    domain: t.domain,
    severity: t.severity,
    stage: t.stage,
    why: t.why,
    weakness: t.weakness,
    outlook: t.outlook,
    confidence: t.confidence,
    advice: advice ?? AdviceBook.forThreat(t, p, now),
    evidence: t.evidence,
    situationId: t.situationId,
    firstAt: t.firstAt,
    updatedAt: t.updatedAt,
    reach: t.reach,
    noOutlook: t.noOutlook,
    unconfirmed: t.unconfirmed,
    topics: t.topics,
  );

  Threat _ofSituation(Situation s, Weakness? w, ThreatInputs i) {
    final outlook = BaseRates.outlookFor(s, i.now) ?? s.outlook;
    final n = s.origins.length;
    final topics = CrisisTopic.of(
      domains: {s.domain, ...s.also},
      title: s.title,
      summary: s.summary.split('Lo último:').first,
      headlines: [for (final e in s.evidence) if (!e.against) e.title],
    );
    final t = Threat(
      id: 'amenaza:${s.id}',
      title: s.title,
      domain: s.domain,
      severity: severityOf(s),
      stage: s.tier.index >= ActionTier.act.index ? ThreatStage.active : ThreatStage.building,
      why: [
        if (s.trend > 0) 'Va a más.',
        n == 1 ? 'Lo cuenta un solo origen.' : 'Lo cuentan $n orígenes independientes.',
        ...s.impact.take(2),
        if (w != null) 'Toca un punto débil conocido: ${w.source.name}${w.published.isEmpty ? '' : ' (${w.published})'}.',
      ],
      weakness: w?.weakness ?? '',
      outlook: outlook,
      noOutlook: outlook == null ? _noNumber(BaseRates.reasonWithout(s)) : null,
      confidence: s.confidence,
      evidence: s.evidence,
      situationId: s.id,
      firstAt: s.firstAt,
      updatedAt: s.updatedAt,
      reach: s.reach,
      topics: {for (final x in topics) x.name},
    );
    // Aquí la situación está entera: los consejos salen de ella, con su lugar.
    return _finish(t, i.profile, i.now, advice: AdviceBook.forSituation(s, i.profile, i.now));
  }

  static String _noNumber(String? reason) => 'No hay una cifra honesta. ${reason ?? 'No tenemos una frecuencia comprobada para algo así.'}';

  Threat _ofWeakness(Weakness w, List<_Hit> hits, ThreatInputs i) {
    final id = 'horizonte:${w.id}';
    final still = _awake[w.id];
    final awake = hits.isNotEmpty || (still != null && i.now.difference(still.last) <= staysAwake);
    final active = [for (final h in hits) if (_happening(w, h.situation)) h].firstOrNull;
    final evidence = <String, SituationEvidence>{for (final h in hits) for (final e in h.evidence) e.id: e};
    final rate = w.rate == null ? null : BaseRates.byId(w.rate!);
    final solid = Situation.corroborated(evidence.values);
    return _finish(
      Threat(
        id: id,
        title: w.title,
        domain: w.domain,
        severity: w.severity,
        stage: active != null
            ? ThreatStage.active
            : awake
            ? ThreatStage.building
            : ThreatStage.horizon,
        why: [
          if (hits.isNotEmpty)
            for (final h in hits.take(3)) h.text
          else if (awake)
            still!.text
          else
            'Es un punto débil conocido. Ahora mismo nada de lo que miramos apunta a que vaya a pasar.',
          'Lo dice ${w.source.name}${w.published.isEmpty ? '' : ' (${w.published})'}.',
        ],
        weakness: w.weakness,
        outlook: rate == null ? null : BaseRates.outlookOf(rate, series: 'amenaza'),
        noOutlook: rate == null ? _noNumber(null) : null,
        confidence: active != null
            ? active.situation!.confidence
            : awake && !solid
            ? Confidence.low
            : Confidence.medium,
        evidence: [
          ...evidence.values.take(8),
          SituationEvidence(
            id: 'fuente:${w.id}',
            kind: EvidenceKind.press,
            origin: w.source.name,
            outlet: w.source.name,
            title: w.weakness,
            at: DateTime.tryParse('${w.published}-01T00:00:00Z') ?? w.source.checked,
            url: w.source.url,
          ),
        ],
        situationId: active?.situation?.id,
        firstAt: _since(id, i.now),
        updatedAt: hits.map((h) => h.at).nonNulls.fold<DateTime?>(still?.last, (a, b) => a == null || b.isAfter(a) ? b : a) ?? i.now,
        reach: w.reach,
        topics: {for (final t in w.topics) t.name},
      ),
      i.profile,
      i.now,
    );
  }

  Threat _ofProposal(_Proposal x, ThreatInputs i) {
    final p = x.p;
    final origins = {for (final e in p.evidence) if (!e.against && !e.interested && !e.kind.cheap) e.origin};
    final backed = origins.length >= 2;
    final reach = p.countries.contains(i.home)
        ? 2
        : p.countries.any(_europe.contains)
        ? 1
        : 0;
    return _finish(
      Threat(
        id: x.id,
        title: p.title,
        domain: p.domain,
        severity: switch (p.domain) {
          SituationDomain.military || SituationDomain.cbrn => 3,
          SituationDomain.political || SituationDomain.social || SituationDomain.space => 1,
          _ => 2,
        },
        stage: backed ? ThreatStage.building : ThreatStage.horizon,
        why: [
          p.byAi ? 'Lo ha visto la inteligencia al leer.' : 'Sale de un informe reciente.',
          backed ? 'Lo respaldan ${origins.length} orígenes distintos.' : 'Sin confirmar: de momento hay un solo origen.',
          'Se apoya en: «${p.quote.trim()}»',
        ],
        weakness: p.weakness,
        noOutlook: _noNumber(null),
        confidence: Confidence.low,
        evidence: p.evidence,
        firstAt: x.first,
        updatedAt: p.at,
        reach: reach,
        unconfirmed: !backed,
        topics: {for (final t in CrisisTopic.of(domains: {p.domain}, title: p.title, summary: p.weakness)) t.name},
      ),
      i.profile,
      i.now,
    );
  }

  static const _europe = {
    'BE', 'NL', 'LU', 'FR', 'DE', 'AT', 'CH', 'IT', 'ES', 'PT', 'IE', 'GB', 'DK', 'SE', 'NO', 'FI', 'IS', 'EE', 'LV', 'LT', 'PL', 'CZ', //
    'SK', 'HU', 'SI', 'HR', 'BA', 'RS', 'ME', 'MK', 'AL', 'XK', 'GR', 'CY', 'MT', 'RO', 'BG', 'MD', 'UA', 'BY',
  };

  // ────────────────────────────────────────────────────── Lo que despierta ──

  List<_Hit> _hits(Weakness w, ThreatInputs i) => [
    for (final k in w.wakes)
      ...switch (k.kind) {
        WakeKind.situation => _situations(k, i),
        WakeKind.east => _east(k, i),
        WakeKind.world => _world(k, i),
        WakeKind.dim => _dim(k, i),
        WakeKind.warning => _warning(k, i),
      },
  ];

  static bool _about(Wake k, Situation s) {
    if (k.places.isNotEmpty && !s.places.any(k.places.contains)) return false;
    // Un punto débil de aquí no lo despierta algo que pasa solo en otro
    // continente, salvo que lo pida su propia regla (Ormuz, Taiwán…).
    final region = Rings.of('BE').region;
    if (k.level > 0 && s.places.isNotEmpty && !s.places.any(region.contains)) return false;
    if (k.words.isNotEmpty) {
      final t = s.title.toLowerCase();
      if (!k.words.any(t.contains)) return false;
    }
    if (k.topics.isEmpty) return k.words.isNotEmpty;
    // Por su capa principal: una mención de paso no despierta nada. Y lo
    // nuclear de los arsenales no dice nada de las centrales.
    final topics = {
      for (final t in CrisisTopic.of(domains: {s.domain}, title: s.title))
        if (t != CrisisTopic.nuclear || s.domain == SituationDomain.cbrn || s.domain == SituationDomain.energy) t,
    };
    return k.topics.any(topics.contains);
  }

  Iterable<_Hit> _situations(Wake k, ThreatInputs i) sync* {
    final b = i.board;
    if (b == null) return;
    for (final s in [...b.situations, ...b.weak]) {
      if (s.closed || s.reach < k.level || s.origins.length < k.origins || !_about(k, s)) continue;
      yield _Hit('Ahora mismo: ${s.title}.', evidence: s.evidence.take(4).toList(), situation: s, at: s.updatedAt);
    }
  }

  Iterable<_Hit> _east(Wake k, ThreatInputs i) sync* {
    final dim = EastDim.values.where((d) => d.name == k.ref).firstOrNull;
    final e = dim == null ? null : i.east?.of(dim);
    if (e == null || e.state.index < k.level || k.level == 0) return;
    yield _Hit('${dim!.label} en el flanco este: ${e.state.label.toLowerCase()}.', at: i.east!.at);
  }

  Iterable<_Hit> _world(Wake k, ThreatInputs i) sync* {
    for (final x in i.world?.items ?? const <WorldItem>[]) {
      if (x.hazard.name != k.ref || x.level.index < k.level) continue;
      final near = x.country == i.home || (x.distanceKm != null && x.distanceKm! <= 400);
      if (!near && !k.places.contains(x.country)) continue;
      yield _Hit(
        'Hay un aviso: ${x.title}.',
        at: x.at,
        evidence: [SituationEvidence(id: x.id, kind: EvidenceKind.official, origin: x.feed, title: x.title, at: x.at, url: x.url)],
      );
      return;
    }
  }

  Iterable<_Hit> _dim(Wake k, ThreatInputs i) sync* {
    for (final d in Dimension.values) {
      for (final x in i.dims?.of(d)?.indicators ?? const <DimIndicator>[]) {
        if (x.id != k.ref || x.state == IndicatorState.unknown || x.state.index < k.level) continue;
        yield _Hit(
          '${x.label}: ${x.valueText}.',
          at: x.at ?? i.dims!.at,
          evidence: [
            SituationEvidence(id: 'dim:${x.id}', kind: EvidenceKind.measurement, origin: x.source, title: '${x.label}: ${x.valueText}', at: x.at ?? i.dims!.at, url: x.url),
          ],
        );
      }
    }
  }

  Iterable<_Hit> _warning(Wake k, ThreatInputs i) sync* {
    final c = i.warning?.of(k.ref);
    if (c == null || c.level.index < k.level) return;
    yield _Hit('Se juntan señales en ${c.name}: ${c.level.label.toLowerCase()}.', at: i.warning!.at);
  }

  /// ¿Está pasando ya lo que se temía? Confirmado, y lo bastante cerca.
  static bool _happening(Weakness w, Situation? s) =>
      s != null && s.tier.index >= ActionTier.act.index && s.reach >= (w.reach == 0 ? 0 : 1) && Situation.corroborated(s.evidence);

  Weakness? _best(Situation s, Map<String, List<_Hit>> hits, Set<String> used) {
    for (final w in Weaknesses.all) {
      if (used.contains(w.id) || w.domain != s.domain) continue;
      if (hits[w.id]!.any((h) => h.situation?.id == s.id)) return w;
    }
    return null;
  }

  // ─────────────────────────────────────── ¿Acaba pasando lo que decimos? ──

  static int _day(DateTime t) => t.toUtc().millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

  /// Abre y cierra las comprobaciones: de cada punto débil, «¿pasará en 90
  /// días?»; del que toma forma y de lo que propone la inteligencia, en 30.
  /// Van en palabras, sin número: así se sabe cuántas veces acierta mirar al
  /// horizonte sin inventar una probabilidad.
  List<RegisterForecast> measure(List<Threat> board, ThreatInputs i, {String source = 'threats'}) {
    final out = <RegisterForecast>[];
    final now = i.now;
    final blind = {for (final c in i.coverage?.blind ?? const <LayerCoverage>[]) c.domain};
    final seen = <String, Threat>{for (final t in board) if (t.id.startsWith('horizonte:') || t.id.startsWith('ia:')) t.id: t};
    // Un punto débil fundido con su situación sigue comprobándose.
    final hits = {for (final w in Weaknesses.all) 'horizonte:${w.id}': _hits(w, i).where((h) => _happening(w, h.situation)).firstOrNull};
    String? happened(String key) {
      if (hits[key] case final h?) return h.situation!.title;
      if (seen[key] case final t? when t.stage == ThreatStage.active) return t.title;
      if (!key.startsWith('ia:')) return null;
      // Lo que propuso la IA pasó si hay ya una situación confirmada que dice lo mismo.
      final p = _checks.values.where((c) => c.key == key).firstOrNull;
      if (p == null) return null;
      return [
        for (final s in i.board?.situations ?? const <Situation>[])
          if (s.tier.index >= ActionTier.act.index && Situation.corroborated(s.evidence) && _alike(s.title, p.title)) s.title,
      ].firstOrNull;
    }

    for (final c in _checks.values.toList()) {
      final domain = Weaknesses.byId(c.key.replaceFirst('horizonte:', ''))?.domain;
      if (i.board != null && !blind.contains(domain)) c.seen.add(_day(now));
      final proof = now.isAfter(c.due) ? null : happened(c.key);
      if (proof != null) {
        out.add(_register(c, now, source, outcome: true));
        _checks.remove(c.id);
      } else if (now.isAfter(c.due)) {
        final span = _day(c.due) - _day(c.at) + 1;
        final ok = c.seen.where((d) => d <= _day(c.due)).length >= span * minSeen;
        out.add(_register(c, now, source, outcome: ok ? false : null, voided: !ok));
        _checks.remove(c.id);
      }
    }
    void open(String kind, String key, String title, Duration span) {
      if (_checks.values.any((c) => c.kind == kind && c.key == key)) return;
      final stamp = now.toUtc().toIso8601String().substring(0, 10).replaceAll('-', '');
      final c = _Check(id: '$kind:$key@$stamp', key: key, title: title, kind: kind, at: now, due: now.add(span), seen: {_day(now)});
      _checks[c.id] = c;
      out.add(_register(c, now, source));
    }

    for (final t in seen.values) {
      if (t.stage == ThreatStage.active) continue;
      final ai = t.id.startsWith('ia:');
      if (!ai && t.stage == ThreatStage.horizon) open('horizonte', t.id, t.title, horizonCheck);
      if (!ai && t.stage == ThreatStage.building) open('forma', t.id, t.title, buildingCheck);
      if (ai) open('ia', t.id, t.title, buildingCheck);
    }
    return out;
  }

  static RegisterForecast _register(_Check c, DateTime now, String source, {bool? outcome, bool voided = false}) => RegisterForecast(
    source: source,
    at: outcome == null && !voided ? c.at : now,
    id: c.id,
    question: '¿Pasará en ${c.due.difference(c.at).inDays} días?: ${c.title}',
    criterion: 'Sí, si una situación confirmada (fuente oficial, o dos orígenes de tipo distinto) dice que está pasando dentro del plazo.',
    refClass: switch (c.kind) {
      'horizonte' => 'amenaza:horizonte',
      'forma' => 'amenaza:tomando-forma',
      _ => 'amenaza:ia',
    },
    probability: null,
    resolveBy: c.due,
    outcome: outcome,
    voided: voided,
    voidReason: voided ? 'No se pudo mirar bastante tiempo: no se sabe si pasó.' : null,
    word: switch (c.kind) {
      'horizonte' => ThreatStage.horizon.label,
      'forma' => ThreatStage.building.label,
      _ => 'Sin confirmar',
    },
    rule: const ResolutionRule(kind: ResolutionKind.other),
    emitter: 'threats',
  );

  // ────────────────────────────────────────────────────────────── Guardar ──

  static Map<String, Object?> _evidence(SituationEvidence e) => {
    'id': e.id,
    'k': e.kind.name,
    'o': e.origin,
    't': e.title,
    'at': e.at.toIso8601String(),
    'ou': e.outlet,
    'u': ?e.url,
    'l': e.lang,
    if (e.against) 'ag': true,
    if (e.interested) 'in': true,
  };

  static SituationEvidence? _toEvidence(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse('${j['at']}');
    final kind = EvidenceKind.values.where((k) => k.name == j['k']).firstOrNull;
    if (at == null || kind == null) return null;
    return SituationEvidence(
      id: '${j['id']}',
      kind: kind,
      origin: '${j['o']}',
      title: '${j['t']}',
      at: at,
      outlet: '${j['ou'] ?? ''}',
      url: j['u'] as String?,
      lang: '${j['l'] ?? 'es'}',
      against: j['ag'] == true,
      interested: j['in'] == true,
    );
  }

  Map<String, Object?> toJson() => {
    'v': 1,
    'first': {for (final e in _first.entries) e.key: e.value.toIso8601String()},
    'awake': {for (final e in _awake.entries) e.key: [e.value.last.toIso8601String(), e.value.text]},
    'ia': [
      for (final p in _proposals.values)
        {
          'id': p.id,
          'f': p.first.toIso8601String(),
          'at': p.p.at.toIso8601String(),
          't': p.p.title,
          'd': p.p.domain.name,
          'w': p.p.weakness,
          'q': p.p.quote,
          'ai': p.p.byAi,
          'c': p.p.countries.toList(),
          'e': [for (final e in p.p.evidence) _evidence(e)],
        },
    ],
    'checks': [
      for (final c in _checks.values)
        {'id': c.id, 'k': c.key, 't': c.title, 'n': c.kind, 'at': c.at.toIso8601String(), 'by': c.due.toIso8601String(), 's': c.seen.toList()},
    ],
  };

  void load(Object? j) {
    if (j is! Map) return;
    DateTime? t(Object? v) => DateTime.tryParse('$v');
    Iterable<MapEntry<Object?, Object?>> map(String k) => j[k] is Map ? (j[k] as Map).entries : const [];
    Iterable<Object?> list(String k) => j[k] is List ? j[k] as List : const [];
    for (final e in map('first')) {
      if (t(e.value) case final at?) _first['${e.key}'] = at;
    }
    for (final e in map('awake')) {
      if (e.value case [final last, final text]) {
        if (t(last) case final at?) _awake['${e.key}'] = (last: at, text: '$text');
      }
    }
    for (final x in list('ia')) {
      if (x is! Map) continue;
      final at = t(x['at']), first = t(x['f']);
      final domain = SituationDomain.values.where((d) => d.name == x['d']).firstOrNull;
      if (at == null || first == null || domain == null) continue;
      final p = ThreatProposal(
        source: 'threats',
        at: at,
        id: '${x['id']}'.replaceFirst('ia:', ''),
        byAi: x['ai'] == true,
        title: '${x['t']}',
        domain: domain,
        weakness: '${x['w']}',
        quote: '${x['q']}',
        countries: {for (final c in (x['c'] as List? ?? const [])) '$c'},
        evidence: [for (final e in (x['e'] as List? ?? const [])) ?_toEvidence(e)],
      );
      _proposals['${x['id']}'] = _Proposal('${x['id']}', first, p);
    }
    for (final x in list('checks')) {
      if (x is! Map) continue;
      final at = t(x['at']), due = t(x['by']);
      if (at == null || due == null) continue;
      _checks['${x['id']}'] = _Check(
        id: '${x['id']}',
        key: '${x['k']}',
        title: '${x['t']}',
        kind: '${x['n']}',
        at: at,
        due: due,
        seen: {for (final d in (x['s'] as List? ?? const [])) if (d is int) d},
      );
    }
  }
}
