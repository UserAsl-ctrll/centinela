import 'dart:convert';

import '../../../core/ai.dart';
import '../../../core/watch.dart';
import '../../../core/watch_ai.dart';
import '../part.dart';
import 'ai_claims.dart';
import 'extract.dart';

/// Un titular esperando a la IA.
class _AiJob {
  const _AiJob({
    required this.id,
    required this.caseId,
    required this.obsId,
    required this.title,
    required this.text,
    required this.at,
    required this.sourceId,
    this.url,
    this.lang = 'en',
    this.origin,
    this.replaces,
  });
  final String id;
  final String caseId;
  final String obsId;

  /// Lo que se enseña (el titular).
  final String title;

  /// Lo que ve el modelo (limpio y recortado).
  final String text;
  final DateTime at;
  final String sourceId;
  final String? url;
  final String lang;
  final String? origin;
  final String? replaces;

  Map<String, Object?> toJson() => {
    'id': id,
    'case': caseId,
    'obs': obsId,
    'title': title,
    'text': text,
    'at': at.toIso8601String(),
    'source': sourceId,
    'url': ?url,
    'lang': lang,
    'origin': ?origin,
    'replaces': ?replaces,
  };

  static _AiJob? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String || j['text'] is! String) return null;
    final at = DateTime.tryParse('${j['at']}');
    if (at == null) return null;
    return _AiJob(
      id: j['id'] as String,
      caseId: '${j['case']}',
      obsId: '${j['obs']}',
      title: '${j['title'] ?? j['text']}',
      text: j['text'] as String,
      at: at,
      sourceId: '${j['source']}',
      url: j['url'] as String?,
      lang: '${j['lang'] ?? 'en'}',
      origin: j['origin'] as String?,
      replaces: j['replaces'] as String?,
    );
  }
}

/// La mesa de la IA dentro de los casos: decide qué titulares se le
/// mandan, valida lo que contesta, guarda sus propuestas y tus revisiones,
/// y dice en qué modo está. La IA propone; cuenta solo lo que pasa la
/// validación con un modelo que aprobó la prueba, o lo que tú confirmas.
class CaseAiDesk {
  /// Titulares por petición.
  static const batch = 6;
  static const queueMax = 60;

  /// Sin respuesta en este tiempo, se vuelve a pedir.
  static const wait = Duration(hours: 2);

  /// Si la IA no pudo (sin modelo, modo ahorro), espera antes de reintentar.
  static const retry = Duration(hours: 1);
  static const maxProposals = 400;
  static const maxDone = 800;

  /// Problema que impide que una propuesta cuente sola.
  static const orphan = 'No señala a ninguna hipótesis de este caso';

  final _queue = <String, _AiJob>{};
  final _proposals = <String, AiProposal>{};
  final _done = <String>{};
  final _evals = <String, AiCenterEval>{};
  final _gold = <String, GoldClaim>{};
  int _blocked = 0;
  String? _pending;
  DateTime? _pendingAt;
  DateTime? _retryAt;
  String? _model;
  CenterAiMode mode = CenterAiMode.noModel;

  /// El conjunto de oro que trae la app y cómo lo leen las reglas.
  List<GoldClaim> gold = const [];
  String goldVersion = '';
  AiFieldScores? rules;

  void loadGold(String raw) {
    final set = GoldClaim.parseSet(jsonDecode(raw));
    gold = set.items;
    goldVersion = set.version;
    rules = AiFieldScores.score([for (final g in gold) (g, AiClaims.readByRules(g.text))]);
  }

  // ───────────────────────────────────────────────────── Estado ──

  void restore(Object? s) {
    if (s is! Map) return;
    for (final j in (s['queue'] as List? ?? const [])) {
      if (_AiJob.fromJson(j) case final x?) _queue[x.id] = x;
    }
    for (final j in (s['proposals'] as List? ?? const [])) {
      if (AiProposal.fromJson(j) case final x?) _proposals[x.id] = x;
    }
    _done.addAll([for (final d in (s['done'] as List? ?? const [])) '$d']);
    for (final j in (s['evals'] as List? ?? const [])) {
      if (AiCenterEval.fromJson(j) case final x?) _evals[_key(x.modelId, x.promptVersion)] = x;
    }
    for (final j in (s['gold'] as List? ?? const [])) {
      if (GoldClaim.fromJson(j, local: true) case final x?) _gold[x.id] = x;
    }
    _blocked = s['blocked'] is int ? s['blocked'] as int : 0;
    _retryAt = DateTime.tryParse('${s['retry']}');
  }

  Map<String, Object?> state() => {
    'queue': [for (final j in _queue.values) j.toJson()],
    'proposals': [for (final p in _proposals.values) p.toJson()],
    'done': _done.toList(),
    'evals': [for (final e in _evals.values) e.toJson()],
    'gold': [for (final g in _gold.values) g.toJson()],
    'blocked': _blocked,
    'retry': _retryAt?.toIso8601String(),
  };

  static String _key(String model, String prompt) => '$model|$prompt';

  // ─────────────────────────────────────────────────── Cada vuelta ──

  /// Lee lo que ha llegado (estado de la IA, prueba, respuestas y tus
  /// revisiones) y fija el modo. [caseOf]: el caso por id; [auto]: si lo
  /// detectó el vigía (sus hipótesis pueden crecer).
  void update(WatchRun run, {required IntelCase? Function(String id) caseOf, required bool Function(String id) auto}) {
    final st = run.board.latest<AiState>();
    _model = st != null && st.supported ? st.active[AiTask.intel] : null;
    final e = run.board.latest<AiCenterEval>();
    if (e != null && e.finished) _evals[_key(e.modelId, e.promptVersion)] = e;
    mode = _modeNow();

    // Respuestas a lo pedido.
    if (_pending case final id?) {
      for (final r in run.board.recent<AiExtractResult>()) {
        if (r.requestId != id) continue;
        _absorb(r, run.now, caseOf: caseOf, auto: auto);
        _pending = null;
        _pendingAt = null;
        break;
      }
      if (_pendingAt != null && run.now.difference(_pendingAt!) > wait) {
        _pending = null;
        _pendingAt = null;
      }
    }

    // Tus revisiones (de la más antigua a la más nueva: manda la última).
    for (final r in run.board.recent<ClaimReview>().reversed) {
      _review(r);
    }

    // Con un modelo aprobado, lo pendiente que ya pasaba la validación cuenta.
    if (mode == CenterAiMode.active) {
      for (final p in _proposals.values.toList()) {
        if (p.status == ProposalStatus.pending && p.reviewedAt == null && p.score >= CenterAi.minScore && !p.problems.contains(orphan)) {
          _proposals[p.id] = p.copyWith(status: ProposalStatus.accepted);
        }
      }
    }
    _prune();
  }

  CenterAiMode _modeNow() {
    final m = _model;
    if (m == null) return CenterAiMode.noModel;
    final e = _evals[_key(m, AiClaimSchema.version)];
    if (e == null) return CenterAiMode.unevaluated;
    return e.scores!.passes ? CenterAiMode.active : CenterAiMode.rulesOnly;
  }

  void _absorb(AiExtractResult r, DateTime now, {required IntelCase? Function(String id) caseOf, required bool Function(String id) auto}) {
    if (r.failed != null) {
      _retryAt = now.add(retry);
      return;
    }
    for (final a in r.answers) {
      final job = _queue.remove(a.key);
      if (job == null) continue;
      if (a.failed != null || a.json == null) {
        _done.add(job.id);
        continue;
      }
      final check = AiClaimSchema.check(a.json, job.text, mentioned: (code) => AiClaims.mentioned(code, job.text));
      final f = check.value;
      if (f == null || f.stance == AiStance.reports || f.stance == AiStance.none) {
        _done.add(job.id);
        continue;
      }
      final problems = [...check.problems];
      var p = AiProposal(
        id: job.id,
        caseId: job.caseId,
        obsId: job.obsId,
        text: job.title,
        at: job.at,
        sourceId: job.sourceId,
        url: job.url,
        lang: job.lang,
        fields: f,
        score: check.score,
        modelId: r.modelId ?? '',
        promptVersion: r.promptVersion,
        problems: problems,
        replaces: job.replaces,
        origin: job.origin,
      );
      final c = caseOf(job.caseId);
      if (c != null && !auto(c.id) && AiClaims.toClaim(p, c) == null) problems.add(orphan);
      final ok = mode == CenterAiMode.active && check.score >= CenterAi.minScore && !problems.contains(orphan);
      p = p.copyWith(problems: problems, status: ok ? ProposalStatus.accepted : ProposalStatus.pending);
      _proposals[p.id] = p;
    }
  }

  void _review(ClaimReview r) {
    final p = _proposals[r.proposalId];
    if (p == null) return;
    switch (r.verdict) {
      case ReviewVerdict.confirm:
        _proposals[p.id] = p.copyWith(status: ProposalStatus.confirmed, reviewedAt: r.at);
        _gold[p.id] = GoldClaim(id: p.id, text: p.text, lang: p.lang, label: p.fields, local: true);
      case ReviewVerdict.fix:
        final f = r.fields;
        if (f == null) return;
        _proposals[p.id] = p.copyWith(fields: f, status: ProposalStatus.corrected, reviewedAt: r.at, problems: const []);
        _gold[p.id] = GoldClaim(id: p.id, text: p.text, lang: p.lang, label: f, local: true);
      case ReviewVerdict.discard:
        _proposals[p.id] = p.copyWith(status: ProposalStatus.discarded, reviewedAt: r.at);
        _gold.remove(p.id);
    }
  }

  void _prune() {
    if (_proposals.length > maxProposals) {
      final old = _proposals.values.where((p) => p.reviewedAt == null).toList()..sort((a, b) => a.at.compareTo(b.at));
      for (final p in old.take(_proposals.length - maxProposals)) {
        _proposals.remove(p.id);
        _done.add(p.id);
      }
    }
    while (_done.length > maxDone) {
      _done.remove(_done.first);
    }
  }

  // ───────────────────────────────────────── Qué se manda a la IA ──

  /// Pone en cola un titular de un caso si las reglas no lo resuelven bien,
  /// su fuente es fiable (A–D) y no parece llevar órdenes para un modelo.
  void consider(Observation o, IntelCase c, List<IntelClaim> byRules, SourceInfo? source) {
    final raw = o.summary.isEmpty ? o.title : '${o.title}. ${o.summary}';
    if (!AiClaims.sourceOk(source?.reliability)) return;
    if (!AiClaims.rulesUnsure(raw, byRules.length)) return;
    final id = stableId('aip', '${c.id}|${o.id}');
    if (_proposals.containsKey(id) || _done.contains(id) || _queue.containsKey(id)) return;
    if (AiGuard.suspicious(raw)) {
      _blocked++;
      _done.add(id);
      return;
    }
    final text = AiGuard.clean(raw);
    if (text.length < 12) return;
    _queue[id] = _AiJob(
      id: id,
      caseId: c.id,
      obsId: o.id,
      title: o.title,
      text: text,
      at: o.at,
      sourceId: o.sourceId,
      url: o.url,
      lang: o.lang,
      origin: CaseRules.originOf(o),
      replaces: byRules.isEmpty ? null : byRules.first.id,
    );
    while (_queue.length > queueMax) {
      _queue.remove(_queue.keys.first);
    }
  }

  /// Pide a la IA lo que espera en la cola (una petición cada vez).
  void send(WatchRun run) {
    if (mode != CenterAiMode.active && mode != CenterAiMode.unevaluated) return;
    if (_pending != null || _queue.isEmpty) return;
    if (_retryAt != null && run.now.isBefore(_retryAt!)) return;
    final jobs = _queue.values.take(batch).toList();
    final id = stableId('aix', '${run.now.toIso8601String()}|${jobs.map((j) => j.id).join(',')}');
    _pending = id;
    _pendingAt = run.now;
    run.publish(
      AiExtractRequest(
        source: 'watch',
        at: run.now,
        id: id,
        items: [for (final j in jobs) AiExtractItem(key: j.id, text: j.text, lang: j.lang)],
      ),
    );
  }

  // ─────────────────────────────────────────── Lo que entra al caso ──

  bool counts(AiProposal p) => switch (p.status) {
    ProposalStatus.confirmed || ProposalStatus.corrected => true,
    ProposalStatus.accepted => mode == CenterAiMode.active,
    ProposalStatus.pending || ProposalStatus.discarded => false,
  };

  /// Las propuestas que cuentan en [caseId].
  List<AiProposal> counting(String caseId) => [
    for (final p in _proposals.values)
      if (p.caseId == caseId && counts(p)) p,
  ];

  /// El caso con lo que aporta la IA: hipótesis nuevas (solo en los casos
  /// del vigía), sus afirmaciones y sin las de las reglas que sustituye.
  IntelCase apply(IntelCase c, {required bool auto, required SourceInfo? Function(String sourceId) source}) {
    final props = counting(c.id);
    if (props.isEmpty) return c;
    var hyps = c.hypotheses;
    if (auto) {
      for (final p in props) {
        final h = AiClaims.missingHypothesis(p, _with(c, hyps, c.claims));
        if (h != null) hyps = [...hyps, h];
      }
    }
    final base = _with(c, hyps, c.claims);
    final replaced = {for (final p in props) ?p.replaces};
    final aiClaims = [for (final p in props) ?AiClaims.toClaim(p, base, source: source(p.sourceId))];
    return _with(c, hyps, [
      for (final cl in c.claims)
        if (!replaced.contains(cl.id)) cl,
      ...aiClaims,
    ]);
  }

  static IntelCase _with(IntelCase c, List<Hypothesis> hyps, List<IntelClaim> claims) => IntelCase(
    id: c.id,
    title: c.title,
    at: c.at,
    summary: c.summary,
    countries: c.countries,
    hypotheses: hyps,
    claims: claims,
    eventIds: c.eventIds,
    interests: c.interests,
  );

  CenterAi board() {
    final props = _proposals.values.toList()..sort((a, b) => b.at.compareTo(a.at));
    return CenterAi(
      mode: mode,
      modelId: _model,
      eval: _model == null ? null : _evals[_key(_model!, AiClaimSchema.version)],
      rules: rules,
      goldVersion: goldVersion,
      proposals: props,
      localGold: _gold.values.toList(),
      blocked: _blocked,
      waiting: _queue.length,
    );
  }
}
