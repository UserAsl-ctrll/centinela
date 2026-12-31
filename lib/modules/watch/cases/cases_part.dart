import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../../../core/rule_quality.dart';
import '../../../core/strategic_filter.dart';
import '../../../core/watch.dart';
import '../../../core/watch_cases.dart';
import '../part.dart';
import 'ai_desk.dart';
import 'extract.dart';

typedef AssetLoader = Future<String> Function(String path);

/// Casos abiertos: sucesos con atribución o interpretación en disputa
/// (sabotajes, explosiones, ciberataques, incursiones). Para cada uno:
/// quién afirma qué, hipótesis competidoras, matriz ACH, probabilidad ICD
/// 203 con confianza, abogado del diablo y lo que falta. Además, las
/// fichas de actor y la calidad de los pronósticos.
class CasesPart implements WatchPart, WatchReload {
  CasesPart({
    AssetLoader? load,
    this.extractor = const RuleClaimExtractor(),
    this.resolveAfter = const Duration(days: 120),
    this.maxClaimsPerCase = 200,
  }) : _load = load ?? rootBundle.loadString;

  static const casesAsset = 'assets/intel/cases.json';
  static const actorsAsset = 'assets/intel/actors.json';
  static const goldAsset = 'assets/intel/gold_claims.json';

  final AssetLoader _load;
  final ClaimExtractor extractor;

  /// Plazo para que una investigación confirme una hipótesis.
  final Duration resolveAfter;
  final int maxClaimsPerCase;

  @override
  String get id => 'cases';

  /// No recoge: trabaja con lo que traen las demás partes.
  @override
  List<Collector> get collectors => const [];

  bool _loaded = false;
  var _pack = <IntelCase>[];
  final _match = <String, List<String>>{};
  String _packVersion = '';
  ActorBook? _actors;
  final _auto = <String, IntelCase>{};
  final _extra = <String, Map<String, IntelClaim>>{};
  final _overrides = <String, ClaimStatus>{};
  final _seen = <String, ClaimStatus>{};
  final _forecasts = <String, Forecast>{};
  DateTime? _read;

  List<CaseView> views = const [];

  /// La IA local: qué se le pide, qué propone y tus revisiones.
  final ai = CaseAiDesk();

  /// Cambia el estado de una afirmación (la interfaz o la IA lo proponen;
  /// si pasa a desmentida o retractada, sale una rectificación).
  void setStatus(String claimId, ClaimStatus status) => _overrides[claimId] = status;

  /// Añade una afirmación a un caso (p. ej., propuesta por la IA local).
  void addClaim(IntelClaim c) {
    final m = _extra[c.caseId] ??= {};
    if (m.length < maxClaimsPerCase) m[c.id] = c;
  }

  Future<void> _ensureLoaded(WatchRun run) async {
    if (_loaded) {
      if (_stale) _restore(run.store.part(id));
      _stale = false;
      return;
    }
    _loaded = true;
    try {
      final j = jsonDecode(await _load(casesAsset));
      if (j is Map) {
        _packVersion = '${j['version'] ?? ''}';
        _pack = [
          for (final c in (j['cases'] as List? ?? const [])) ?CaseCodec.caseFromJson(c),
        ];
        for (final c in (j['cases'] as List? ?? const [])) {
          if (c is Map && c['id'] is String) {
            _match[c['id'] as String] = [for (final m in (c['match'] as List? ?? const [])) '$m'.toLowerCase()];
          }
        }
      }
    } catch (_) {
      _pack = [];
    }
    try {
      final j = jsonDecode(await _load(actorsAsset));
      if (j is Map) {
        _actors = ActorBook(
          source: 'watch',
          at: run.now,
          version: '${j['version'] ?? ''}',
          cards: [
            for (final a in (j['actors'] as List? ?? const [])) ?ActorCard.fromJson(a),
          ],
        );
      }
    } catch (_) {}
    try {
      ai.loadGold(await _load(goldAsset));
    } catch (_) {}
    _restore(run.store.part(id));
    _stale = false;
  }

  /// Lo de la central se suma a lo que ya se tenía.
  @override
  void reload() => _stale = true;
  bool _stale = false;

  void _restore(Object? s) {
    if (s is! Map) return;
    for (final c in (s['auto'] as List? ?? const [])) {
      // Los que se abrieron sin saber dónde mezclaban sucesos: fuera.
      if (CaseCodec.caseFromJson(c) case final x? when x.countries.isNotEmpty) _auto[x.id] = x;
    }
    for (final e in ((s['extra'] as Map?) ?? const {}).entries) {
      for (final c in (e.value as List? ?? const [])) {
        if (CaseCodec.claimFromJson(c, caseId: '${e.key}') case final x?) (_extra['${e.key}'] ??= {})[x.id] = x;
      }
    }
    ClaimStatus? st(Object? v) => ClaimStatus.values.where((x) => x.name == '$v').firstOrNull;
    for (final e in ((s['overrides'] as Map?) ?? const {}).entries) {
      if (st(e.value) case final v?) _overrides['${e.key}'] = v;
    }
    for (final e in ((s['seen'] as Map?) ?? const {}).entries) {
      if (st(e.value) case final v?) _seen['${e.key}'] = v;
    }
    for (final f in (s['forecasts'] as List? ?? const [])) {
      if (Forecast.fromJson(f) case final x?) _forecasts[x.id] = x;
    }
    _read = DateTime.tryParse('${s['read']}');
    ai.restore(s['ai']);
  }

  Map<String, Object?> _state() => {
    'auto': [for (final c in _auto.values) CaseCodec.caseToJson(c)],
    'extra': {
      for (final e in _extra.entries) e.key: [for (final c in e.value.values) CaseCodec.claimToJson(c)],
    },
    'overrides': {for (final e in _overrides.entries) e.key: e.value.name},
    'seen': {for (final e in _seen.entries) e.key: e.value.name},
    'forecasts': [for (final f in _forecasts.values) f.toJson()],
    'read': _read?.toIso8601String(),
    'ai': ai.state(),
  };

  // ───────────────────────────────────────────────── De lo que entra ──

  static String _kind(String t) {
    final s = t.toLowerCase();
    if (RegExp(r'cyber|hack|кибер|ciber').hasMatch(s)) return 'ciber';
    if (RegExp(r'drone|dron|дрон').hasMatch(s)) return 'dron';
    if (RegExp(r'cable').hasMatch(s)) return 'cable';
    if (RegExp(r'explos|blast|взрыв|eksploz|wybuch').hasMatch(s)) return 'explosión';
    if (RegExp(r'arson|incendi|поджог|fire').hasMatch(s)) return 'incendio';
    return 'sabotaje';
  }

  IntelCase? _packFor(Observation o) {
    final t = '${o.title} ${o.summary}'.toLowerCase();
    for (final c in _pack) {
      if ((_match[c.id] ?? const []).any(t.contains)) return c;
    }
    return null;
  }

  /// Dónde pasa: lo que trae la fuente o, si no lo dice, los países que nombra
  /// el titular.
  static Set<String> _where(Observation o) => o.countries.isNotEmpty
      ? o.countries
      : {...StrategicFilter.places(o.title).states, if (o.titleEs case final es?) ...StrategicFilter.places(es).states};

  static int _week(DateTime at) => at.difference(DateTime.utc(2020)).inDays ~/ 7;

  static String _idFor(Observation o, Set<String> where) =>
      stableId('case', '${(where.toList()..sort()).join(',')}|${_kind('${o.title} ${o.summary}')}|${_week(o.at)}');

  /// Caso nuevo detectado: hipótesis por cada actor señalado y, si es una
  /// explosión, un incendio o un cable, la del accidente.
  IntelCase _autoCase(Observation o) {
    final kind = _kind('${o.title} ${o.summary}');
    final where = _where(o);
    final existing = _autoFor(o);
    final id = existing?.id ?? _idFor(o, where);
    final actors = CaseRules.actorsIn('${o.title} ${o.summary}').map((a) => a.actor).where((a) => !o.countries.contains(a.code));
    final hyps = [
      ...?existing?.hypotheses,
      for (final a in actors)
        if (!(existing?.hypotheses.any((h) => h.actor == a.code) ?? false))
          Hypothesis(id: '$id:h:${a.code}', caseId: id, label: 'Responsabilidad de ${a.name}', actor: a.code),
    ];
    final accidentPossible = {'explosión', 'incendio', 'cable'}.contains(kind);
    if (accidentPossible && !hyps.any((h) => h.id == '$id:h:accidente')) {
      hyps.add(Hypothesis(id: '$id:h:accidente', caseId: id, label: 'Accidente u otra causa no hostil'));
    }
    final c = IntelCase(
      id: id,
      title: existing?.title ?? (o.title.length > 140 ? '${o.title.substring(0, 140)}…' : o.title),
      at: existing?.at ?? o.at,
      summary: existing?.summary ?? 'Detectado por el vigía: $kind con atribución en disputa.',
      countries: {...?existing?.countries, if (existing == null) ...where},
      hypotheses: hyps,
      eventIds: {...?existing?.eventIds, o.id}.toList(),
    );
    _auto[id] = c;
    return c;
  }

  /// El caso abierto al que pertenece: el mismo tipo de suceso, la misma
  /// semana y el mismo sitio (o al menos dos países en común). Sin sitio no
  /// hay caso: juntaría sucesos que no tienen nada que ver.
  IntelCase? _autoFor(Observation o) {
    final where = _where(o);
    if (where.isEmpty) return null;
    final exact = _auto[_idFor(o, where)];
    if (exact != null || where.length < 2) return exact;
    final kind = _kind('${o.title} ${o.summary}'), week = _week(o.at);
    return _auto.values
        .where((c) => c.countries.intersection(where).length >= 2 && _week(c.at) == week && _kind('${c.title} ${c.summary}') == kind)
        .firstOrNull;
  }

  // ─────────────────────────────────────────────────────── Análisis ──

  IntelCase? _caseOf(String id) => _auto[id] ?? _pack.where((c) => c.id == id).firstOrNull;

  List<IntelCase> _all(Map<String, SourceInfo> sources) => [
    for (final c in _merged) ai.apply(c, auto: _auto.containsKey(c.id), source: (s) => sources[s]),
  ];

  List<IntelCase> get _merged => [
    for (final c in [..._pack, ..._auto.values])
      IntelCase(
        id: c.id,
        title: c.title,
        at: c.at,
        summary: c.summary,
        countries: c.countries,
        hypotheses: c.hypotheses,
        eventIds: c.eventIds,
        interests: c.interests,
        claims: [
          for (final cl in {
            for (final x in [...c.claims, ...?_extra[c.id]?.values]) x.id: x,
          }.values)
            _overrides[cl.id] == null ? cl : CaseMath.withAdmiralty(cl, status: _overrides[cl.id]),
        ],
      ),
  ];

  @override
  Future<void> analyze(WatchRun run) async {
    await _ensureLoaded(run);
    final sources = <String, SourceInfo>{
      for (final s in run.board.latest<SourceHealthReport>()?.sources ?? const <IntelSource>[])
        s.id: (reliability: s.reliability, bloc: s.bloc, name: s.name),
    };

    // 0. La IA: su estado, sus respuestas y tus revisiones.
    ai.update(run, caseOf: _caseOf, auto: _auto.containsKey);

    // 1. Lo nuevo: a qué caso va y qué afirma.
    for (final o in run.fresh) {
      if (!CaseRules.isIncident(o)) continue;
      final target = _packFor(o) ?? _autoFor(o) ?? (CaseRules.isDisputed(o) && _where(o).isNotEmpty ? _autoCase(o) : null);
      if (target == null) continue;
      final c = _auto.containsKey(target.id) ? _autoCase(o) : target;
      var byRules = const <IntelClaim>[];
      try {
        byRules = await extractor.extract(o, c, sources[o.sourceId]);
        for (final cl in byRules) {
          addClaim(cl);
        }
      } catch (_) {}
      // Lo que las reglas no resuelven bien, a la IA (si la fuente es fiable).
      ai.consider(o, c, byRules, sources[o.sourceId]);
    }
    ai.send(run);

    // 2. Evaluar todo.
    final cases = _all(sources);
    views = [
      for (final c in cases) CaseEval.evaluate(c, auto: _auto.containsKey(c.id)),
    ]..sort((a, b) => b.data.at.compareTo(a.data.at));

    // 3. Rectificaciones: lo que se desmiente o retracta.
    for (final c in cases) {
      for (final cl in c.claims) {
        final before = _seen[cl.id];
        final now = cl.status;
        final fell = now == ClaimStatus.denied || now == ClaimStatus.retracted;
        if (before != null && before != now && fell) {
          run.alert(
            IntelAlert(
              source: 'watch',
              at: run.now,
              key: 'fix:${cl.id}',
              priority: IntelPriority.correction,
              title: 'Se cae una afirmación del caso «${c.title}»',
              what: '${cl.claimant}: «${cl.text}» pasa a ${now.label.toLowerCase()}.',
              why: ['Afirmación ${cl.code} (${cl.evidence.label.toLowerCase()})', 'Estado anterior: ${before.label}'],
              meaning: 'Las probabilidades del caso se han recalculado sin ella.',
              actions: const ['Revisa el caso: la hipótesis líder puede haber cambiado.'],
              dimension: Dimension.world,
              basis: [cl.id],
              url: cl.url,
              level: 1,
            ),
          );
        }
        _seen[cl.id] = now;
      }
    }

    // 4. Cambios de hipótesis líder (contexto, sin sonido).
    for (final v in views.where((v) => v.leader != null)) {
      final a = v.assessmentOf(v.leaderId!)!;
      run.alert(
        IntelAlert(
          source: 'watch',
          at: run.now,
          key: 'case:${v.data.id}:${v.leaderId}',
          priority: IntelPriority.p2,
          title: v.data.title,
          what: 'Hipótesis más probable: «${v.leader!.label}» (${a.band.label.toLowerCase()}, ${a.band.range}).',
          why: [a.rationale],
          meaning: v.missing,
          dimension: Dimension.world,
          basis: [for (final c in v.data.claims) c.id],
          level: a.band.index + 1,
        ),
      );
    }

    // 5. Pronósticos.
    _updateForecasts(run, views);

    // 6. Publicar.
    run.publish(CasesBoard(source: 'watch', at: run.now, cases: views, ai: ai.board()));
    final actors = _actors;
    if (actors != null) run.publish(actors);
    run.publish(_quality(run));
    run.publish(BriefContribution(source: 'watch', at: run.now, part: id, items: _brief(run.now)));
    run.store.setPart(id, _state());
  }

  void _updateForecasts(WatchRun run, List<CaseView> views) {
    for (final v in views) {
      final region = v.data.countries.any((c) => CaseMath.blocOfActor(c) == Bloc.euNato) ? 'europa' : 'resto';
      for (final h in v.data.hypotheses) {
        final a = v.assessmentOf(h.id);
        if (a == null) continue;
        final id = 'fc:${v.data.id}:${h.id}';
        final prev = _forecasts[id];
        final f =
            prev ??
            Forecast(
              id: id,
              question: '¿Confirmará una investigación oficial «${h.label}» en «${v.data.title}»?',
              criterion:
                  'Sí: una afirmación confirmada oficialmente apoya esta hipótesis. No: una confirmación oficial apoya otra. '
                  'Si vence sin confirmación, no se puntúa.',
              refClass: 'atribución:$region',
              createdAt: run.now,
              resolveBy: v.data.at.add(resolveAfter),
              history: const [],
              caseId: v.data.id,
              hypothesisId: h.id,
            );
        if (f.resolved || f.voided) {
          _forecasts[id] = f;
          continue;
        }
        var g = f;
        if (g.history.isEmpty || (g.latest - a.probability).abs() >= 0.01) {
          final h2 = [...g.history, (at: run.now, p: a.probability)];
          g = g.copyWith(history: h2.length > 60 ? h2.sublist(h2.length - 60) : h2);
        }
        final official = v.data.claims.where((c) => c.status == ClaimStatus.official);
        if (official.any((c) => c.supports.contains(h.id))) {
          g = g.copyWith(outcome: true, resolvedAt: run.now);
        } else if (official.any((c) => c.supports.isNotEmpty && !c.supports.contains(h.id))) {
          g = g.copyWith(outcome: false, resolvedAt: run.now);
        } else if (run.now.isAfter(g.resolveBy)) {
          g = g.copyWith(voided: true);
        }
        _forecasts[id] = g;
      }
    }
    // Al libro común, si lo hay: lo nuevo y lo que ha cambiado (la primera
    // vez, también lo que estaba guardado aquí de antes).
    final book = run.board.latest<ForecastBook>();
    if (book != null) {
      final kept = {for (final f in book.all) f.id: f};
      for (final f in _forecasts.values) {
        final k = kept[f.id];
        final same = k != null && k.outcome == f.outcome && k.voided == f.voided && k.history.length == f.history.length;
        if (!same) run.publish(RegisterForecast.whole(f, source: 'cases', at: run.now));
      }
      return;
    }
    // Sin libro (en pruebas), los de otras partes se guardan aquí.
    final since = _read == null ? null : run.now.difference(_read!);
    for (final r in run.board.recent<RegisterForecast>(since: since, now: run.now).reversed) {
      final prev = _forecasts[r.id];
      var f =
          prev ??
          Forecast(
            id: r.id,
            question: r.question,
            criterion: r.criterion,
            refClass: r.refClass,
            createdAt: r.at,
            resolveBy: r.resolveBy,
            history: const [],
          );
      if (!f.resolved && (f.history.isEmpty || (f.latest - (r.probability ?? f.latest)).abs() >= 0.01)) {
        if (r.probability case final p?) f = f.copyWith(history: [...f.history, (at: r.at, p: p)]);
      }
      if (r.outcome != null && !f.resolved) f = f.copyWith(outcome: r.outcome, resolvedAt: r.at);
      _forecasts[r.id] = f;
    }
    _read = run.now;
  }

  QualityBoard _quality(WatchRun run) {
    final all = {
      for (final f in run.board.latest<ForecastBook>()?.all ?? const <Forecast>[]) f.id: f,
      ..._forecasts,
    }.values.toList();
    final s = Scoring.scorable(all);
    final worst = [...s]
      ..sort((a, b) => ((b.p - (b.outcome! ? 1 : 0)).abs()).compareTo((a.p - (a.outcome! ? 1 : 0)).abs()));
    final month = run.store.feedback.where((f) => run.now.difference(f.at).inDays <= 30).toList();
    return QualityBoard(
      source: 'watch',
      at: run.now,
      forecasts: all,
      brier: Scoring.brier(all),
      brierSkill: Scoring.brierSkill(all),
      logScore: Scoring.logScore(all),
      calibration: Scoring.calibration(all),
      worst: worst.take(3).toList(),
      useful: month.where((f) => f.value == AlertFeedback.useful).length,
      noise: month.where((f) => f.value == AlertFeedback.noise).length,
      late: month.where((f) => f.value == AlertFeedback.late).length,
      noisyAlerts: {for (final f in month.where((f) => f.value == AlertFeedback.noise)) f.key}.toList(),
      lowered: RuleQuality.loweredFamilies.toList()..sort(),
    );
  }

  List<BriefItem> _brief(DateTime now) {
    final out = <BriefItem>[];
    final active = views.where((v) => v.data.claims.length >= 3 && v.leader != null).take(2).toList();
    for (final (i, v) in active.indexed) {
      final a = v.assessmentOf(v.leaderId!)!;
      if (i == 0) {
        // Un caso sin nada nuevo en 48 h no encabeza el briefing: deja sitio
        // a lo que está pasando ahora (antes se quedaba arriba días y días).
        final last = v.data.claims.map((c) => c.at).reduce((a, b) => a.isAfter(b) ? a : b);
        final quiet = now.difference(last) > const Duration(hours: 48);
        out.add(
          BriefItem(
            section: BriefSection.topic,
            text:
                '${quiet ? 'Sin novedades desde el ${last.day}/${last.month}. ' : ''}'
                '${v.data.title}: la hipótesis más probable es «${v.leader!.label}» (${a.band.label.toLowerCase()}, '
                '${a.band.range}; ${a.confidence.label.toLowerCase()}). ${v.missing}'.trim(),
            at: quiet ? last : now,
            weight: quiet ? 0.4 : 0.8,
            basis: [for (final c in v.data.claims) c.id],
            confidence: a.confidence,
            probability: a.probability,
          ),
        );
      }
      for (final h in v.data.hypotheses) {
        final x = v.assessmentOf(h.id);
        if (x == null) continue;
        out.add(
          BriefItem(
            section: BriefSection.scenarios,
            text: '${v.data.title} · «${h.label}»: ${x.band.label.toLowerCase()} (${x.band.range}).',
            at: now,
            weight: 0.6 - i * 0.1,
            confidence: x.confidence,
            probability: x.probability,
          ),
        );
      }
    }
    for (final v in views) {
      for (final c in v.data.claims.where((c) => now.difference(c.at).inHours <= 24)) {
        out.add(
          BriefItem(
            section: BriefSection.changes,
            text: 'Nueva afirmación en «${v.data.title}»: ${c.claimant} (${c.code}): ${c.text}${c.byAi ? ' (leída por la IA local)' : ''}',
            at: c.at,
            weight: 0.5,
            basis: [c.id],
            url: c.url,
            bloc: c.claimantBloc,
          ),
        );
      }
    }
    return out;
  }

  /// Versión del pack de casos (para la pantalla de créditos).
  String get packVersion => _packVersion;
}
