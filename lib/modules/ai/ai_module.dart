import 'dart:async';
import 'dart:math';

import '../../core/ai.dart';
import '../../core/events.dart';
import '../../core/module.dart';
import '../../core/personal.dart';
import '../../core/search.dart';
import '../../core/tension.dart';
import 'intel_prompt.dart';
import 'runtime.dart';
import 'search_prompt.dart';
import 'vector_cache.dart';

/// IA local: gestiona los modelos (descargar, quitar, elegir uno por tarea)
/// y hace el trabajo de cada uno. Hoy, el de inteligencia: cuando el vigía
/// publica una vuelta nueva y ha cambiado algo, o cuando se le pide, lee la
/// evidencia y la explica. Nunca con batería baja.
class AiModule implements SurvivalModule {
  AiModule({
    required AiRuntime runtime,
    VectorCache? vectors,
    this.autoEvery = const Duration(hours: 3),
    this.timeout = const Duration(minutes: 4),
  }) : _rt = runtime,
       _cache = vectors ?? MemoryVectorCache();

  final AiRuntime _rt;
  final VectorCache _cache;

  /// Documentos que se convierten en vectores de una vez.
  static const embedBatch = 16;

  /// Cada cuánto, como mucho, explica solo (sin que se lo pidan).
  final Duration autoEvery;
  final Duration timeout;

  @override
  String get id => 'ai';
  @override
  String get name => 'IA local';
  @override
  String get description => 'Modelos pequeños dentro del móvil que explican lo que vigila Centinela';
  @override
  EnergyCost get energyCost => EnergyCost.high;

  final _subs = <StreamSubscription<dynamic>>[];
  late ModuleContext _ctx;
  bool _supported = true;
  String? _reason;
  final _models = <String, AiModelState>{};
  final _active = <AiTask, String>{};
  bool _busy = false;
  DateTime? _lastBrief;
  String? _lastDigest;

  /// Vectores ya calculados (clave: huella del texto), del modelo [_vectorsOf].
  Map<String, List<double>> _vectors = {};
  String? _vectorsOf;

  /// Última búsqueda pedida: si llega otra mientras se prepara, gana la nueva.
  AiSearchRequest? _pendingSearch;
  bool _searching = false;

  @override
  Future<Availability> checkAvailability() async => const Availability.ok();

  @override
  Future<void> start(ModuleContext ctx) async {
    _ctx = ctx;
    try {
      await _rt.init();
      for (final m in AiCatalog.all.where((m) => m.available)) {
        final ok = await _rt.isInstalled(m.id);
        _models[m.id] = AiModelState(status: ok ? AiModelStatus.ready : AiModelStatus.absent);
      }
      _pickActive();
    } catch (e) {
      _supported = false;
      _reason = e is AiUnsupported ? e.reason : 'No se pudo preparar la IA local ($e)';
    }
    _publish();
    _subs
      ..add(ctx.bus.on<AiInstallRequest>().listen((e) => unawaited(_install(e.modelId))))
      ..add(ctx.bus.on<AiRemoveRequest>().listen((e) => unawaited(_remove(e.modelId))))
      ..add(ctx.bus.on<AiBriefRequest>().listen((_) => unawaited(brief(force: true))))
      ..add(ctx.bus.on<AiSearchRequest>().listen(_queueSearch))
      ..add(ctx.bus.on<AiAnswerRequest>().listen((e) => unawaited(answer(e))))
      ..add(ctx.bus.on<WorldSnapshot>().where((s) => !s.fromCache).listen((_) => unawaited(brief())));
  }

  /// Para cada tarea, el primero instalado según el orden del catálogo (el
  /// recomendado va antes).
  void _pickActive() {
    _active.clear();
    for (final t in AiTask.values) {
      for (final m in AiCatalog.forTask(t)) {
        if (_models[m.id]?.status == AiModelStatus.ready || _models[m.id]?.status == AiModelStatus.working) {
          _active[t] = m.id;
          break;
        }
      }
    }
  }

  void _publish() => _ctx.bus.publish(
    AiState(source: id, at: _ctx.now(), supported: _supported, reason: _reason, models: Map.of(_models), active: Map.of(_active)),
  );

  Future<void> _install(String modelId) async {
    final spec = AiCatalog.byId(modelId);
    if (!_supported || spec == null || !spec.available) return;
    if (_models[modelId]?.status == AiModelStatus.downloading) return;
    _models[modelId] = const AiModelState(status: AiModelStatus.downloading);
    _publish();
    var last = -1;
    try {
      await for (final p in _rt.install(modelId)) {
        if (p - last < 2 && p != 100) continue; // no inundar la interfaz
        last = p;
        _models[modelId] = AiModelState(status: AiModelStatus.downloading, progress: p);
        _publish();
      }
      _models[modelId] = const AiModelState(status: AiModelStatus.ready);
    } catch (e) {
      _models[modelId] = AiModelState(status: AiModelStatus.error, error: 'No se pudo descargar: $e');
    }
    _pickActive();
    _publish();
  }

  Future<void> _remove(String modelId) async {
    try {
      await _rt.remove(modelId);
      _models[modelId] = const AiModelState(status: AiModelStatus.absent);
    } catch (e) {
      _models[modelId] = AiModelState(status: AiModelStatus.error, error: 'No se pudo quitar: $e');
    }
    _pickActive();
    _publish();
  }

  /// Huella de lo que importa: si no cambia, no hace falta volver a explicar.
  static String digest(WorldSnapshot? w, TensionReport? t) => [
    for (final s in w?.hypotheses.take(4) ?? const <WorldHypothesisSet>[]) '${s.country}:${s.top.id}:${s.top.likelihood.index}',
    for (final i in w?.impacts ?? const <HomeImpact>[])
      if (i.level >= 2) '${i.domain.name}:${i.level}',
    if (t != null) 'tension:${t.level}:${t.stage.index}',
  ].join('|');

  /// Explica la situación con el modelo de inteligencia. Sin [force], solo
  /// si hay modelo, no estamos en ahorro, ha pasado [autoEvery] y ha cambiado
  /// algo importante.
  Future<AiBrief?> brief({bool force = false}) async {
    final modelId = _active[AiTask.intel];
    if (_busy || !_supported || modelId == null) {
      if (force && modelId == null) {
        _ctx.bus.publish(_failed(modelId ?? '', 'Primero descarga un modelo de inteligencia.'));
      }
      return null;
    }
    final board = _ctx.blackboard;
    final world = board.latest<WorldSnapshot>();
    final tension = board.latest<TensionReport>();
    final profile = board.latest<PersonalState>()?.profile;
    final now = _ctx.now();
    final dg = digest(world, tension);
    if (!force) {
      if (_ctx.energyMode.value == EnergyMode.saver) return null;
      if (_lastBrief != null && now.difference(_lastBrief!) < autoEvery) return null;
      if (dg == _lastDigest) return null;
    }
    final ev = IntelPrompt.evidence(world: world, tension: tension, profile: profile);
    if (ev.isEmpty) {
      if (force) _ctx.bus.publish(_failed(modelId, 'Aún no hay datos del vigía que explicar.'));
      return null;
    }
    _busy = true;
    _models[modelId] = const AiModelState(status: AiModelStatus.working);
    _publish();
    final started = DateTime.now();
    AiBrief out;
    try {
      final buf = StringBuffer();
      await _rt
          .generate(modelId, system: IntelPrompt.system, prompt: IntelPrompt.user(ev, world?.home?.name ?? 'tu país'))
          .timeout(timeout)
          .forEach(buf.write);
      final text = buf.toString().trim();
      final s = IntelPrompt.sections(text);
      out = AiBrief(
        source: id,
        at: now,
        modelId: modelId,
        situation: s['situation']!.isEmpty ? text : s['situation']!,
        why: s['why']!,
        watch: s['watch']!,
        doNow: s['doNow']!,
        raw: text,
        evidence: ev,
        unverified: IntelPrompt.unverified(text, ev),
        seconds: DateTime.now().difference(started).inSeconds,
      );
      _lastBrief = now;
      _lastDigest = dg;
    } catch (e) {
      out = _failed(modelId, e is TimeoutException ? 'El modelo tardó demasiado.' : 'El modelo falló: $e');
    } finally {
      _busy = false;
      // Libera la memoria: el modelo vuelve a cargarse en unos segundos.
      try {
        await _rt.unload();
      } catch (_) {}
      _models[modelId] = const AiModelState(status: AiModelStatus.ready);
      _publish();
    }
    _ctx.bus.publish(out);
    return out;
  }

  // ── Buscador ────────────────────────────────────────────────────────────

  void _queueSearch(AiSearchRequest e) {
    _pendingSearch = e;
    if (!_searching) unawaited(_drainSearch());
  }

  Future<void> _drainSearch() async {
    _searching = true;
    try {
      while (true) {
        final e = _pendingSearch;
        if (e == null) break;
        _pendingSearch = null;
        await search(e);
      }
    } finally {
      _searching = false;
    }
  }

  /// Ordena los documentos por significado. La primera vez calcula los
  /// vectores de todos (por tandas, publicando el progreso); luego solo los
  /// nuevos. Si mientras tanto llega otra búsqueda, deja esta y sigue con la
  /// otra (los vectores ya hechos se quedan).
  Future<AiSearchResult> search(AiSearchRequest e) async {
    final modelId = _active[AiTask.search];
    AiSearchResult out(List<String> ids, {String? failed, int indexed = 0, int total = 0, bool done = true}) {
      final r = AiSearchResult(
        source: id,
        at: _ctx.now(),
        query: e.query,
        ids: ids,
        failed: failed,
        indexed: indexed,
        total: total,
        done: done,
      );
      _ctx.bus.publish(r);
      return r;
    }

    if (!_supported || modelId == null) return out(const [], failed: 'Sin modelo de búsqueda: solo por palabras.');
    if (_busy) return out(const [], failed: 'La IA está ocupada; busca por palabras de momento.');
    _busy = true;
    try {
      if (_vectorsOf != modelId) {
        _vectors = await _cache.load(modelId);
        _vectorsOf = modelId;
      }
      final missing = <String, SearchDoc>{
        for (final d in e.docs)
          if (!_vectors.containsKey(d.key)) d.key: d,
      }.values.toList();
      final total = e.docs.length;
      if (missing.isNotEmpty) {
        _models[modelId] = const AiModelState(status: AiModelStatus.working);
        _publish();
        for (var i = 0; i < missing.length; i += embedBatch) {
          if (_pendingSearch != null) {
            await _cache.save(modelId, _vectors);
            return out(const [], done: false, indexed: total - missing.length + i, total: total);
          }
          final batch = missing.sublist(i, min(i + embedBatch, missing.length));
          final vs = await _rt.embed(modelId, [for (final d in batch) d.embedText], query: false).timeout(timeout);
          for (final (j, d) in batch.indexed) {
            _vectors[d.key] = vs[j];
          }
          out(const [], done: false, indexed: total - missing.length + i + batch.length, total: total);
        }
        await _cache.save(modelId, _vectors);
      }
      final q = (await _rt.embed(modelId, [e.query], query: true).timeout(timeout)).first;
      final byKey = {for (final d in e.docs) d.key: d.id};
      final ranked = Search.semantic(q, {
        for (final d in e.docs)
          if (_vectors[d.key] case final v?) d.key: v,
      });
      return out([for (final r in ranked) ?byKey[r.id]], total: total, indexed: total);
    } catch (err) {
      return out(const [], failed: err is TimeoutException ? 'El modelo de búsqueda tardó demasiado.' : 'Falló la búsqueda por significado: $err');
    } finally {
      _busy = false;
      _models[modelId] = const AiModelState(status: AiModelStatus.ready);
      _publish();
    }
  }

  /// Contesta con los fragmentos encontrados, citándolos. Se publica a
  /// trozos mientras escribe.
  Future<AiAnswer> answer(AiAnswerRequest e) async {
    final modelId = _active[AiTask.intel];
    AiAnswer pub(AiAnswer a) {
      _ctx.bus.publish(a);
      return a;
    }

    AiAnswer fail(String why) => pub(AiAnswer(source: id, at: _ctx.now(), query: e.query, failed: why));
    if (!_supported || modelId == null) return fail('Para que conteste, descarga un modelo de inteligencia.');
    if (_busy) return fail('La IA está ocupada; prueba en unos segundos.');
    if (e.docs.isEmpty) return fail('No hay nada en la biblioteca con lo que contestar.');
    final docs = e.docs.take(SearchPrompt.maxDocs).toList();
    final ev = SearchPrompt.evidence(docs);
    _busy = true;
    _models[modelId] = const AiModelState(status: AiModelStatus.working);
    _publish();
    final buf = StringBuffer();
    var last = DateTime.now();
    try {
      await _rt
          .generate(modelId, system: SearchPrompt.system, prompt: SearchPrompt.user(e.query, ev), maxOutputTokens: 400)
          .timeout(timeout)
          .forEach((t) {
            buf.write(t);
            if (DateTime.now().difference(last).inMilliseconds > 250) {
              last = DateTime.now();
              pub(AiAnswer(source: id, at: _ctx.now(), query: e.query, text: buf.toString(), docs: docs, working: true));
            }
          });
      final text = buf.toString().trim();
      return pub(
        AiAnswer(source: id, at: _ctx.now(), query: e.query, text: text, docs: docs, unverified: IntelPrompt.unverified(text, ev)),
      );
    } catch (err) {
      return fail(err is TimeoutException ? 'El modelo tardó demasiado.' : 'El modelo falló: $err');
    } finally {
      _busy = false;
      try {
        await _rt.unload();
      } catch (_) {}
      _models[modelId] = const AiModelState(status: AiModelStatus.ready);
      _publish();
    }
  }

  AiBrief _failed(String modelId, String why) => AiBrief(
    source: id,
    at: _ctx.now(),
    modelId: modelId,
    situation: '',
    why: '',
    watch: '',
    doNow: '',
    raw: '',
    evidence: const [],
    failed: why,
  );

  @override
  Future<void> stop() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    await _rt.unload();
  }
}
