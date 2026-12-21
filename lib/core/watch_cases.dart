/// Casos abiertos (L4–L6 de la ontología), fichas de actor y calidad de los
/// pronósticos. Todo determinista: la IA puede proponer clasificaciones,
/// pero las probabilidades, la matriz ACH y la confianza las calcula este
/// código, y cada número se puede explicar.
///
/// Reglas de oro (PLAN_MAESTRO.md, secciones 0 y 4):
/// - Gana la hipótesis con MENOS inconsistencias (ACH, Heuer), no la que
///   tiene más apoyos.
/// - Cui bono (móvil) solo genera hipótesis: sin pruebas técnicas,
///   judiciales o de patrón, ninguna pasa de «tan probable como no».
/// - Independencia: tres medios que citan el mismo artículo son una fuente.
/// - Quien niega lo que se le atribuye lo diría tanto si fuera verdad como si
///   no: su negación pesa poco (diagnosticidad baja).
library;

import 'dart:math' as math;

import 'events.dart';
import 'watch.dart';
import 'watch_ai.dart';

// ─────────────────────────────────────────────────────────── Pesos ──

abstract final class CaseMath {
  /// Pendiente con la que la evidencia neta separa hipótesis. Sin ninguna
  /// prueba técnica ni judicial en el caso, el reparto se aplana: no hay base
  /// para separar mucho las hipótesis.
  static const slope = 0.6;
  static const slopeWeak = 0.4;

  /// Ninguna hipótesis baja de aquí (nada es imposible con pocas pruebas).
  static const floor = 0.02;

  static double evidenceWeight(EvidenceType e) => switch (e) {
    EvidenceType.judicial => 4,
    EvidenceType.technical => 3,
    EvidenceType.pattern => 2,
    EvidenceType.motive => 1,
    EvidenceType.unauthenticatedMedia => 0.5,
    EvidenceType.none => 0.5,
  };

  static double reliabilityFactor(Reliability r) => switch (r) {
    Reliability.a => 1,
    Reliability.b => 0.85,
    Reliability.c => 0.7,
    Reliability.d => 0.45,
    Reliability.e => 0.25,
    Reliability.f => 0.5,
  };

  static double credibilityFactor(Credibility c) => switch (c) {
    Credibility.confirmed => 1,
    Credibility.probable => 0.85,
    Credibility.possible => 0.7,
    Credibility.doubtful => 0.45,
    Credibility.improbable => 0.2,
    Credibility.unknown => 0.5,
  };

  static double statusFactor(ClaimStatus s) => switch (s) {
    ClaimStatus.unverified => 1,
    ClaimStatus.corroborated => 1.15,
    ClaimStatus.official => 1.25,
    ClaimStatus.denied => 0.3,
    ClaimStatus.retracted => 0,
  };

  /// Peso de una afirmación (sin contar a qué hipótesis toca).
  static double weight(IntelClaim c) =>
      evidenceWeight(c.evidence) *
      reliabilityFactor(c.reliability) *
      credibilityFactor(c.credibility) *
      statusFactor(c.status);

  /// Bloques a los que pertenece el actor de una hipótesis ("RU", "UA,US").
  static Set<Bloc> blocsOf(String? actor) => {
    for (final a in (actor ?? '').split(',').map((s) => s.trim().toUpperCase()))
      if (a.isNotEmpty) blocOfActor(a),
  };

  static Bloc blocOfActor(String code) => switch (code) {
    'RU' || 'BY' => Bloc.russia,
    'US' => Bloc.us,
    'CN' => Bloc.china,
    'IR' => Bloc.iran,
    'TR' => Bloc.turkey,
    'IN' => Bloc.india,
    'SA' || 'AE' || 'QA' || 'EG' || 'SY' || 'IQ' || 'LB' || 'JO' || 'YE' => Bloc.arab,
    _ when _euNato.contains(code) => Bloc.euNato,
    _ => Bloc.intl,
  };

  /// UE, OTAN y Ucrania (sus declaraciones van alineadas en estos casos).
  static const _euNato = {
    'EU', 'NATO', 'UA', 'GB', 'FR', 'DE', 'BE', 'NL', 'LU', 'PL', 'LT', 'LV', 'EE', 'FI', 'SE', 'DK', 'NO', 'IS',
    'IT', 'ES', 'PT', 'GR', 'CZ', 'SK', 'HU', 'RO', 'BG', 'SI', 'HR', 'AT', 'IE', 'CY', 'MT', 'AL', 'ME', 'MK', 'CA',
  };

  /// Diagnosticidad de una afirmación para una hipótesis: si quien la hace es
  /// el propio acusado (o su bloque) y la contradice, pesa un cuarto.
  static double diagnosticity(IntelClaim c, Hypothesis h) =>
      c.contradicts.contains(h.id) && blocsOf(h.actor).contains(c.claimantBloc) ? 0.25 : 1;

  static const _hard = {EvidenceType.judicial, EvidenceType.technical};

  /// Techo de probabilidad según la mejor prueba que la apoya.
  static double cap(Hypothesis h, List<IntelClaim> claims) {
    final sup = claims.where((c) => c.supports.contains(h.id) && weight(c) > 0 && c.status != ClaimStatus.denied).toList();
    if (sup.isEmpty) return 0.20;
    if (sup.any((c) => _hard.contains(c.evidence) && (c.status == ClaimStatus.official || c.status == ClaimStatus.corroborated))) {
      return 0.95;
    }
    if (sup.any((c) => _hard.contains(c.evidence))) return 0.80;
    if (sup.any((c) => c.evidence == EvidenceType.pattern)) return 0.70;
    return 0.50;
  }

  static String capReason(double cap) => switch (cap) {
    >= 0.95 => 'hay prueba técnica o judicial confirmada',
    >= 0.80 => 'hay prueba técnica o judicial aún sin confirmar',
    >= 0.70 => 'la mejor prueba es de patrón (coincide con operaciones previas)',
    >= 0.50 => 'solo hay móvil, declaraciones o imágenes sin autenticar: no puede pasar de «tan probable como no»',
    _ => 'nada la apoya',
  };

  // ───────────────────────────────────────── Admiralty: corroboración ──

  /// Credibilidad y estado efectivos: confirmada oficialmente → 1;
  /// corroborada por ≥2 orígenes independientes → 2 (y estado
  /// «corroborada»); por 1 → 3; desmentida o retractada → 5. Solo corroboran
  /// pruebas de patrón, técnicas o judiciales: el móvil, las declaraciones y
  /// las imágenes sin autenticar no. Nunca empeora lo que dice la propia
  /// afirmación salvo al desmentirse.
  static List<IntelClaim> effective(List<IntelClaim> claims) => [
    for (final c in claims) _effective(c, claims),
  ];

  static IntelClaim _effective(IntelClaim c, List<IntelClaim> all) {
    if (c.status == ClaimStatus.denied || c.status == ClaimStatus.retracted) {
      return withAdmiralty(c, credibility: Credibility.improbable);
    }
    if (c.status == ClaimStatus.official) return withAdmiralty(c, credibility: Credibility.confirmed);
    final others = <String>{
      for (final o in all)
        if (o.id != c.id &&
            o.originKey != c.originKey &&
            o.status != ClaimStatus.denied &&
            o.status != ClaimStatus.retracted &&
            c.supports.isNotEmpty &&
            o.supports.containsAll(c.supports) &&
            o.evidence.weight >= EvidenceType.pattern.weight)
          o.originKey,
    };
    final byCorroboration = switch (others.length) {
      0 => Credibility.unknown,
      1 => Credibility.possible,
      _ => Credibility.probable,
    };
    final best = byCorroboration.n < c.credibility.n ? byCorroboration : c.credibility;
    return withAdmiralty(
      c,
      credibility: best,
      status: others.length >= 2 && c.status == ClaimStatus.unverified ? ClaimStatus.corroborated : c.status,
    );
  }

  static IntelClaim withAdmiralty(IntelClaim c, {Credibility? credibility, ClaimStatus? status}) => IntelClaim(
    id: c.id,
    caseId: c.caseId,
    text: c.text,
    claimant: c.claimant,
    at: c.at,
    sourceId: c.sourceId,
    claimantBloc: c.claimantBloc,
    url: c.url,
    lang: c.lang,
    evidence: c.evidence,
    reliability: c.reliability,
    credibility: credibility ?? c.credibility,
    status: status ?? c.status,
    supports: c.supports,
    contradicts: c.contradicts,
    origin: c.origin,
    byAi: c.byAi,
  );
}

// ──────────────────────────────────────────────────────────────── ACH ──

enum AchCell {
  consistent('C'),
  inconsistent('I'),
  neutral('N');

  const AchCell(this.mark);
  final String mark;
}

/// La matriz de hipótesis competidoras, ya calculada.
class AchResult {
  const AchResult({
    required this.hypotheses,
    required this.rows,
    required this.inconsistency,
    required this.support,
  });
  final List<Hypothesis> hypotheses;

  /// Una fila por afirmación: su marca en cada hipótesis.
  final List<({IntelClaim claim, Map<String, AchCell> cells})> rows;

  /// Por hipótesis: inconsistencias ponderadas (máximo por origen
  /// independiente, sumado entre orígenes) y apoyos igual.
  final Map<String, double> inconsistency;
  final Map<String, double> support;

  /// La de menos inconsistencias (a igualdad, la de más apoyos).
  Hypothesis? get leader {
    if (hypotheses.isEmpty) return null;
    final s = [...hypotheses]
      ..sort((a, b) {
        final d = (inconsistency[a.id] ?? 0).compareTo(inconsistency[b.id] ?? 0);
        return d != 0 ? d : (support[b.id] ?? 0).compareTo(support[a.id] ?? 0);
      });
    return s.first;
  }

  double net(String h) => (support[h] ?? 0) - (inconsistency[h] ?? 0);
}

abstract final class Ach {
  static AchResult matrix(List<Hypothesis> hypotheses, List<IntelClaim> claims) {
    final rows = [
      for (final c in claims)
        (
          claim: c,
          cells: {
            for (final h in hypotheses)
              h.id: c.supports.contains(h.id)
                  ? AchCell.consistent
                  : c.contradicts.contains(h.id)
                  ? AchCell.inconsistent
                  : AchCell.neutral,
          },
        ),
    ];
    Map<String, double> sum(bool Function(IntelClaim, Hypothesis) touches, {bool diag = false}) => {
      for (final h in hypotheses)
        h.id: () {
          final byOrigin = <String, double>{};
          for (final c in claims.where((c) => touches(c, h))) {
            final w = CaseMath.weight(c) * (diag ? CaseMath.diagnosticity(c, h) : 1);
            byOrigin[c.originKey] = math.max(byOrigin[c.originKey] ?? 0, w);
          }
          return byOrigin.values.fold<double>(0, (a, b) => a + b);
        }(),
    };
    return AchResult(
      hypotheses: hypotheses,
      rows: rows,
      inconsistency: sum((c, h) => c.contradicts.contains(h.id), diag: true),
      support: sum((c, h) => c.supports.contains(h.id)),
    );
  }

  /// Probabilidad ICD 203 de cada hipótesis: reparto según la evidencia
  /// neta (apoyos − inconsistencias), con techo por tipo de prueba. Lo que
  /// el techo recorta no se reparte: queda como «otra explicación».
  static List<Assessment> assess(List<Hypothesis> hypotheses, List<IntelClaim> claims) {
    if (hypotheses.isEmpty) return const [];
    final eff = CaseMath.effective(claims);
    final m = matrix(hypotheses, eff);
    final hardAny = eff.any((c) => CaseMath._hard.contains(c.evidence) && CaseMath.weight(c) > 0);
    final k = hardAny ? CaseMath.slope : CaseMath.slopeWeak;
    final exps = {for (final h in hypotheses) h.id: math.exp(k * m.net(h.id))};
    final total = exps.values.fold<double>(0, (a, b) => a + b);
    return [
      for (final h in hypotheses)
        () {
          final share = exps[h.id]! / total;
          final cap = CaseMath.cap(h, eff);
          final p = math.max(CaseMath.floor, math.min(cap, share));
          final sup = eff.where((c) => c.supports.contains(h.id) && CaseMath.weight(c) > 0).toList();
          final origins = {for (final c in sup) c.originKey};
          final best = sup.isEmpty ? null : (sup.map((c) => c.evidence).toList()..sort((a, b) => b.weight - a.weight)).first;
          return Assessment(
            hypothesisId: h.id,
            probability: p,
            confidence: confidence(h, eff),
            rationale: [
              'Apoyos de ${origins.length} ${origins.length == 1 ? 'fuente independiente' : 'fuentes independientes'}'
                  '${best == null ? '' : ' (mejor prueba: ${best.label.toLowerCase()})'}',
              'inconsistencias ponderadas ${m.inconsistency[h.id]!.toStringAsFixed(2)}',
              'techo ${(cap * 100).round()} %: ${CaseMath.capReason(cap)}',
            ].join('; '),
            missing: missing(h, eff),
          );
        }(),
    ];
  }

  /// Confianza: alta con prueba técnica/judicial confirmada y ≥3 fuentes
  /// independientes (alguna A–B); moderada con prueba de patrón o mejor y
  /// ≥2 fuentes, o confirmación oficial; baja en el resto.
  static Confidence confidence(Hypothesis h, List<IntelClaim> eff) {
    final sup = eff.where((c) => c.supports.contains(h.id) && CaseMath.weight(c) > 0).toList();
    final origins = {for (final c in sup) c.originKey}.length;
    final hard = sup.where((c) => CaseMath._hard.contains(c.evidence));
    final good = sup.any((c) => c.reliability == Reliability.a || c.reliability == Reliability.b);
    if (hard.any((c) => c.status == ClaimStatus.official || c.status == ClaimStatus.corroborated) && origins >= 3 && good) {
      return Confidence.high;
    }
    final patternOrBetter = sup.any((c) => c.evidence.weight >= EvidenceType.pattern.weight);
    if ((patternOrBetter && origins >= 2) || sup.any((c) => c.status == ClaimStatus.official)) return Confidence.moderate;
    return Confidence.low;
  }

  /// Lo que falta para estar más seguros.
  static String missing(Hypothesis h, List<IntelClaim> eff) {
    final out = <String>[];
    final sup = eff.where((c) => c.supports.contains(h.id) && CaseMath.weight(c) > 0).toList();
    if (!eff.any((c) => CaseMath._hard.contains(c.evidence) && CaseMath.weight(c) > 0)) {
      out.add('No hay pruebas técnicas ni judiciales públicas: falta el resultado de la investigación (forense, detenciones, informe oficial).');
    }
    final origins = {for (final c in sup) c.originKey};
    if (origins.length == 1) out.add('Se apoya en una sola fuente independiente (${sup.first.claimant}).');
    if (sup.any((c) => c.evidence == EvidenceType.unauthenticatedMedia)) {
      out.add('Hay vídeos o imágenes sin autenticar.');
    }
    if (sup.isEmpty) out.add('Ninguna afirmación la apoya todavía.');
    return out.join(' ');
  }

  /// Abogado del diablo: la mejor prueba contra la hipótesis líder y la
  /// mejor alternativa.
  static String devil(Hypothesis leader, List<Hypothesis> all, List<IntelClaim> claims, List<Assessment> assessments) {
    final eff = CaseMath.effective(claims);
    final against = eff.where((c) => c.contradicts.contains(leader.id) && CaseMath.weight(c) > 0).toList()
      ..sort(
        (a, b) => (CaseMath.weight(b) * CaseMath.diagnosticity(b, leader)).compareTo(
          CaseMath.weight(a) * CaseMath.diagnosticity(a, leader),
        ),
      );
    final alt = ([...assessments]..sort((a, b) => b.probability.compareTo(a.probability)))
        .where((a) => a.hypothesisId != leader.id)
        .firstOrNull;
    final altH = alt == null ? null : all.where((h) => h.id == alt.hypothesisId).firstOrNull;
    final first = against.isEmpty
        ? 'Nada contradice «${leader.label}» todavía, pero eso no la confirma.'
        : 'Contra «${leader.label}»: ${against.first.claimant} (${against.first.code}, '
              '${against.first.evidence.label.toLowerCase()}): ${against.first.text}'
              '${CaseMath.diagnosticity(against.first, leader) < 1 ? ' (lo dice la parte señalada: pesa poco)' : ''}';
    final second = altH == null ? '' : ' La mejor alternativa: «${altH.label}» (${alt!.band.label.toLowerCase()}).';
    return '$first$second';
  }
}

// ─────────────────────────────────────────────── Vista de un caso ──

/// Un caso ya evaluado, listo para enseñar.
class CaseView {
  const CaseView({required this.data, required this.ach, required this.devil, this.missing = '', this.leaderId, this.auto = false});

  /// Con afirmaciones efectivas (Admiralty recalculado) y evaluaciones.
  final IntelCase data;
  final AchResult ach;
  final String devil;
  final String missing;

  /// La de más probabilidad.
  final String? leaderId;

  /// Lo detectó el vigía (no viene del pack curado).
  final bool auto;

  Hypothesis? get leader => data.hypotheses.where((h) => h.id == leaderId).firstOrNull;
  Assessment? assessmentOf(String h) => data.assessments.where((a) => a.hypothesisId == h).firstOrNull;
}

abstract final class CaseEval {
  static CaseView evaluate(IntelCase c, {bool auto = false}) {
    final eff = CaseMath.effective(c.claims);
    final ach = Ach.matrix(c.hypotheses, eff);
    final assessments = Ach.assess(c.hypotheses, c.claims);
    final sorted = [...assessments]
      ..sort((a, b) {
        final d = b.probability.compareTo(a.probability);
        return d != 0 ? d : (ach.inconsistency[a.hypothesisId] ?? 0).compareTo(ach.inconsistency[b.hypothesisId] ?? 0);
      });
    final leaderId = sorted.firstOrNull?.hypothesisId;
    final leader = c.hypotheses.where((h) => h.id == leaderId).firstOrNull;
    return CaseView(
      data: IntelCase(
        id: c.id,
        title: c.title,
        at: c.at,
        summary: c.summary,
        countries: c.countries,
        hypotheses: c.hypotheses,
        claims: eff,
        assessments: assessments,
        eventIds: c.eventIds,
        interests: c.interests,
      ),
      ach: ach,
      leaderId: leaderId,
      devil: leader == null ? '' : Ach.devil(leader, c.hypotheses, c.claims, assessments),
      missing: leader == null ? '' : Ach.missing(leader, eff),
      auto: auto,
    );
  }
}

class CasesBoard extends AppEvent {
  const CasesBoard({required super.source, required super.at, required this.cases, this.ai = const CenterAi()});

  /// De más reciente a más antiguo.
  final List<CaseView> cases;

  /// La IA local dentro de los casos: modo, prueba y sus propuestas.
  final CenterAi ai;

  @override
  bool get keepHistory => false;
}

// ──────────────────────────────────────────────── Fichas de actor ──

/// Qué mueve a un actor: intereses, miedos, presiones internas,
/// capacidades, dependencias, emoción y estatus, y qué cambiaría su cálculo.
/// Solo Estados y organizaciones.
class ActorCard {
  const ActorCard({
    required this.id,
    required this.name,
    required this.bloc,
    this.kind = 'state',
    this.wants = const [],
    this.fears = const [],
    this.domestic = const [],
    this.capabilities = const [],
    this.dependencies = const [],
    this.emotion = const [],
    this.changers = const [],
    this.sources = const [],
  });
  final String id;
  final String name;
  final Bloc bloc;
  final String kind;

  /// Qué quiere (objetivos declarados e inferidos, intereses materiales).
  final List<String> wants;

  /// Qué teme (dominio de pérdidas: quien teme perder arriesga más).
  final List<String> fears;

  /// Qué le obliga en casa (elecciones, economía, élites, protestas).
  final List<String> domestic;
  final List<String> capabilities;
  final List<String> dependencies;

  /// Honor, estatus, agravios en juego.
  final List<String> emotion;

  /// Qué cambiaría su cálculo.
  final List<String> changers;
  final List<({String title, String url})> sources;

  static ActorCard? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String || j['name'] is! String) return null;
    List<String> l(String k) => [for (final x in (j[k] as List? ?? const [])) '$x'];
    return ActorCard(
      id: j['id'] as String,
      name: j['name'] as String,
      bloc: Bloc.values.where((b) => b.name == j['bloc']).firstOrNull ?? Bloc.intl,
      kind: '${j['kind'] ?? 'state'}',
      wants: l('wants'),
      fears: l('fears'),
      domestic: l('domestic'),
      capabilities: l('capabilities'),
      dependencies: l('dependencies'),
      emotion: l('emotion'),
      changers: l('changers'),
      sources: [
        for (final s in (j['sources'] as List? ?? const []))
          if (s is Map && s['url'] is String) (title: '${s['title'] ?? s['url']}', url: s['url'] as String),
      ],
    );
  }
}

class ActorBook extends AppEvent {
  const ActorBook({required super.source, required super.at, required this.cards, required this.version});
  final List<ActorCard> cards;

  /// Fecha de la versión del pack (las fichas se revisan a mano).
  final String version;

  ActorCard? of(String id) => cards.where((c) => c.id == id).firstOrNull;

  @override
  bool get keepHistory => false;
}

// ─────────────────────────────────────────────────────── Pronósticos ──

/// Un pronóstico con criterio y fecha de resolución, para poder puntuarlo.
class Forecast {
  const Forecast({
    required this.id,
    required this.question,
    required this.criterion,
    required this.refClass,
    required this.createdAt,
    required this.resolveBy,
    required this.history,
    this.outcome,
    this.resolvedAt,
    this.voided = false,
    this.caseId,
    this.hypothesisId,
  });
  final String id;
  final String question;

  /// Qué cuenta como «sí».
  final String criterion;

  /// Clase de referencia (tipo de suceso × región) para la tasa base.
  final String refClass;
  final DateTime createdAt;
  final DateTime resolveBy;

  /// Probabilidades dadas a lo largo del tiempo.
  final List<({DateTime at, double p})> history;
  final bool? outcome;
  final DateTime? resolvedAt;

  /// Venció sin resolverse: no se puntúa.
  final bool voided;
  final String? caseId;
  final String? hypothesisId;

  bool get resolved => outcome != null;

  /// La probabilidad que se puntúa: la media de todas las dadas (como en los
  /// torneos de pronóstico), para no premiar cambiar de opinión a última hora.
  double get p => history.isEmpty ? 0.5 : history.map((h) => h.p).reduce((a, b) => a + b) / history.length;

  double get latest => history.isEmpty ? 0.5 : history.last.p;

  Forecast copyWith({List<({DateTime at, double p})>? history, bool? outcome, DateTime? resolvedAt, bool? voided}) =>
      Forecast(
        id: id,
        question: question,
        criterion: criterion,
        refClass: refClass,
        createdAt: createdAt,
        resolveBy: resolveBy,
        history: history ?? this.history,
        outcome: outcome ?? this.outcome,
        resolvedAt: resolvedAt ?? this.resolvedAt,
        voided: voided ?? this.voided,
        caseId: caseId,
        hypothesisId: hypothesisId,
      );

  Map<String, Object?> toJson() => {
    'id': id,
    'q': question,
    'c': criterion,
    'k': refClass,
    'at': createdAt.toIso8601String(),
    'by': resolveBy.toIso8601String(),
    'h': [
      for (final h in history) [h.at.toIso8601String(), h.p],
    ],
    'o': ?outcome,
    'ra': resolvedAt?.toIso8601String(),
    if (voided) 'v': true,
    'case': ?caseId,
    'hyp': ?hypothesisId,
  };

  static Forecast? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse('${j['at']}');
    final by = DateTime.tryParse('${j['by']}');
    if (at == null || by == null || j['id'] is! String) return null;
    return Forecast(
      id: j['id'] as String,
      question: '${j['q'] ?? ''}',
      criterion: '${j['c'] ?? ''}',
      refClass: '${j['k'] ?? 'general'}',
      createdAt: at,
      resolveBy: by,
      history: [
        for (final h in (j['h'] as List? ?? const []))
          if (h is List && h.length == 2 && DateTime.tryParse('${h[0]}') != null && h[1] is num)
            (at: DateTime.parse('${h[0]}'), p: (h[1] as num).toDouble()),
      ],
      outcome: j['o'] as bool?,
      resolvedAt: DateTime.tryParse('${j['ra']}'),
      voided: j['v'] == true,
      caseId: j['case'] as String?,
      hypothesisId: j['hyp'] as String?,
    );
  }
}

/// Otra parte registra (o resuelve) un pronóstico: el registro es común.
class RegisterForecast extends AppEvent {
  const RegisterForecast({
    required super.source,
    required super.at,
    required this.id,
    required this.question,
    required this.criterion,
    required this.refClass,
    required this.probability,
    required this.resolveBy,
    this.outcome,
  });
  final String id;
  final String question;
  final String criterion;
  final String refClass;
  final double probability;
  final DateTime resolveBy;

  /// Si se da, lo resuelve.
  final bool? outcome;
}

/// Un tramo de la curva de calibración.
class CalibrationBin {
  const CalibrationBin({required this.low, required this.high, required this.n, required this.meanP, required this.frequency, required this.enough});
  final double low;
  final double high;
  final int n;
  final double meanP;

  /// Cuántas veces pasó de verdad.
  final double frequency;

  /// Hay muestras suficientes para fiarse del tramo.
  final bool enough;
}

abstract final class Scoring {
  /// Muestras mínimas por clase de referencia y por tramo de calibración.
  static const minN = 5;

  static List<Forecast> scorable(Iterable<Forecast> f) => [
    for (final x in f)
      if (x.resolved && !x.voided) x,
  ];

  static double _o(Forecast f) => f.outcome! ? 1 : 0;

  /// Puntuación de Brier: media de (p − resultado)². 0 es perfecto.
  static double? brier(Iterable<Forecast> f) {
    final s = scorable(f);
    if (s.isEmpty) return null;
    return s.map((x) => math.pow(x.p - _o(x), 2).toDouble()).reduce((a, b) => a + b) / s.length;
  }

  /// Tasa base de una clase, sin contar [except] (deja-uno-fuera).
  static double? baseRate(Iterable<Forecast> f, {String? refClass, Forecast? except}) {
    final s = [
      for (final x in scorable(f))
        if (x.id != except?.id && (refClass == null || x.refClass == refClass)) x,
    ];
    if (s.isEmpty) return null;
    return s.where((x) => x.outcome!).length / s.length;
  }

  /// Brier Skill Score frente a la tasa base ingenua: para cada pronóstico,
  /// la referencia es la tasa base de su clase (con ≥[minN] casos; si no, la
  /// global; si no, 50 %). > 0 = aporta algo; ≤ 0 = no mejora a decir
  /// siempre la tasa base.
  static double? brierSkill(Iterable<Forecast> f) {
    final s = scorable(f);
    final b = brier(s);
    if (b == null) return null;
    var ref = 0.0;
    for (final x in s) {
      final inClass = s.where((y) => y.refClass == x.refClass && y.id != x.id).length;
      final r = (inClass >= minN ? baseRate(s, refClass: x.refClass, except: x) : baseRate(s, except: x)) ?? 0.5;
      ref += math.pow(r - _o(x), 2).toDouble();
    }
    ref /= s.length;
    if (ref == 0) return null;
    return 1 - b / ref;
  }

  /// Puntuación logarítmica media (más alta es mejor; 0 es perfecto).
  static double? logScore(Iterable<Forecast> f) {
    final s = scorable(f);
    if (s.isEmpty) return null;
    double ln(Forecast x) {
      final p = x.p.clamp(0.01, 0.99).toDouble();
      return math.log(x.outcome! ? p : 1 - p);
    }

    return s.map(ln).reduce((a, b) => a + b) / s.length;
  }

  /// Curva de calibración en tramos de 10 %.
  static List<CalibrationBin> calibration(Iterable<Forecast> f) {
    final s = scorable(f);
    return [
      for (var i = 0; i < 10; i++)
        () {
          final lo = i / 10, hi = (i + 1) / 10;
          final inBin = s.where((x) => x.p >= lo && (x.p < hi || (i == 9 && x.p <= 1))).toList();
          return CalibrationBin(
            low: lo,
            high: hi,
            n: inBin.length,
            meanP: inBin.isEmpty ? 0 : inBin.map((x) => x.p).reduce((a, b) => a + b) / inBin.length,
            frequency: inBin.isEmpty ? 0 : inBin.where((x) => x.outcome!).length / inBin.length,
            enough: inBin.length >= minN,
          );
        }(),
    ];
  }
}

/// Calidad del centro: pronósticos, puntuaciones, post-mortems y tus
/// valoraciones de las alertas.
class QualityBoard extends AppEvent {
  const QualityBoard({
    required super.source,
    required super.at,
    required this.forecasts,
    this.brier,
    this.brierSkill,
    this.logScore,
    this.calibration = const [],
    this.worst = const [],
    this.useful = 0,
    this.noise = 0,
    this.late = 0,
    this.noisyAlerts = const [],
  });
  final List<Forecast> forecasts;
  final double? brier;
  final double? brierSkill;
  final double? logScore;
  final List<CalibrationBin> calibration;

  /// Post-mortems: los pronósticos resueltos que peor salieron.
  final List<Forecast> worst;

  /// Valoraciones de alertas en los últimos 30 días.
  final int useful;
  final int noise;
  final int late;

  /// Claves de alerta que marcaste como ruido (para subir umbrales).
  final List<String> noisyAlerts;

  int get open => forecasts.where((f) => !f.resolved && !f.voided).length;
  int get resolvedCount => Scoring.scorable(forecasts).length;
  double? get noiseShare => useful + noise + late == 0 ? null : noise / (useful + noise + late);

  @override
  bool get keepHistory => false;
}

// ─────────────────────────────────────────────── Codificación JSON ──

abstract final class CaseCodec {
  static Map<String, Object?> claimToJson(IntelClaim c) => {
    'id': c.id,
    'case': c.caseId,
    'text': c.text,
    'claimant': c.claimant,
    'bloc': c.claimantBloc.name,
    'at': c.at.toIso8601String(),
    'source': c.sourceId,
    'url': ?c.url,
    'lang': c.lang,
    'evidence': c.evidence.name,
    'reliability': c.reliability.name,
    'credibility': c.credibility.n,
    'status': c.status.name,
    if (c.supports.isNotEmpty) 'supports': c.supports.toList(),
    if (c.contradicts.isNotEmpty) 'contradicts': c.contradicts.toList(),
    'origin': ?c.origin,
    if (c.byAi) 'ai': true,
  };

  static IntelClaim? claimFromJson(Object? j, {String? caseId}) {
    if (j is! Map || j['id'] is! String || j['text'] is! String) return null;
    final at = DateTime.tryParse('${j['at']}');
    if (at == null) return null;
    T pick<T extends Enum>(List<T> values, Object? name, T fallback) =>
        values.where((v) => v.name == '$name').firstOrNull ?? fallback;
    return IntelClaim(
      id: j['id'] as String,
      caseId: (j['case'] as String?) ?? caseId ?? '',
      text: j['text'] as String,
      claimant: '${j['claimant'] ?? '?'}',
      claimantBloc: pick(Bloc.values, j['bloc'], Bloc.intl),
      at: at,
      sourceId: '${j['source'] ?? 'pack'}',
      url: j['url'] as String?,
      lang: '${j['lang'] ?? 'en'}',
      evidence: pick(EvidenceType.values, j['evidence'], EvidenceType.none),
      reliability: pick(Reliability.values, j['reliability'], Reliability.f),
      credibility: Credibility.values.where((c) => c.n == j['credibility']).firstOrNull ?? Credibility.unknown,
      status: pick(ClaimStatus.values, j['status'], ClaimStatus.unverified),
      supports: {for (final s in (j['supports'] as List? ?? const [])) '$s'},
      contradicts: {for (final s in (j['contradicts'] as List? ?? const [])) '$s'},
      origin: j['origin'] as String?,
      byAi: j['ai'] == true,
    );
  }

  static Map<String, Object?> caseToJson(IntelCase c) => {
    'id': c.id,
    'title': c.title,
    'at': c.at.toIso8601String(),
    'summary': c.summary,
    'countries': c.countries.toList(),
    'interests': c.interests,
    'hypotheses': [
      for (final h in c.hypotheses) {'id': h.id, 'label': h.label, 'actor': ?h.actor},
    ],
    'claims': [for (final cl in c.claims) claimToJson(cl)],
    if (c.eventIds.isNotEmpty) 'events': c.eventIds,
  };

  static IntelCase? caseFromJson(Object? j) {
    if (j is! Map || j['id'] is! String || j['title'] is! String) return null;
    final at = DateTime.tryParse('${j['at']}');
    if (at == null) return null;
    final id = j['id'] as String;
    return IntelCase(
      id: id,
      title: j['title'] as String,
      at: at,
      summary: '${j['summary'] ?? ''}',
      countries: {for (final c in (j['countries'] as List? ?? const [])) '$c'},
      interests: [for (final i in (j['interests'] as List? ?? const [])) '$i'],
      hypotheses: [
        for (final h in (j['hypotheses'] as List? ?? const []))
          if (h is Map && h['id'] is String)
            Hypothesis(id: h['id'] as String, caseId: id, label: '${h['label'] ?? h['id']}', actor: h['actor'] as String?),
      ],
      claims: [
        for (final c in (j['claims'] as List? ?? const [])) ?claimFromJson(c, caseId: id),
      ],
      eventIds: [for (final e in (j['events'] as List? ?? const [])) '$e'],
    );
  }
}
