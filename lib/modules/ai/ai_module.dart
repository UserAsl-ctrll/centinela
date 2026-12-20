import 'dart:async';

import '../../core/ai.dart';
import '../../core/events.dart';
import '../../core/module.dart';
import '../../core/personal.dart';
import '../../core/search.dart';
import '../../core/tension.dart';
import '../../core/warning.dart';
import '../../core/watch.dart';
import '../../core/watch_brief.dart';
import 'briefing_prompt.dart';
import 'intel_prompt.dart';
import 'library_index.dart';
import 'runtime.dart';
import 'scheduler.dart';
import 'search_prompt.dart';
import 'vector_cache.dart';

/// IA local: gestiona los modelos (descargar, quitar, elegir uno por tarea)
/// y hace el trabajo de cada uno.
///
/// Arquitectura:
///  - Un solo planificador ([AiScheduler]) con prioridades: la pregunta que
///    alguien escribe pasa delante de la respuesta, del resumen y del
///    trabajo de fondo. Nada se rechaza por "ocupado": se pone en la cola.
///  - La biblioteca por significado ([LibraryIndex]) se prepara sola, por
///    detrás y en tandas pequeñas, en cuanto hay modelo y documentos nuevos
///    (Saber al arrancar, el vigía en cada vuelta). Se para en modo ahorro.
///  - Los modelos se quedan cargados un rato tras usarse ([keepWarm]) para
///    que la siguiente pregunta no espere a cargarlos, y se liberan solos.
class AiModule implements SurvivalModule {
  AiModule({
    required AiRuntime runtime,
    VectorCache? vectors,
    this.autoEvery = const Duration(hours: 3),
    this.timeout = const Duration(minutes: 4),
    this.keepWarm = const Duration(minutes: 3),
    this.startDelay = const Duration(seconds: 20),
  }) : _rt = runtime,
       _cache = vectors ?? MemoryVectorCache();

  final AiRuntime _rt;
  final VectorCache _cache;

  /// Cada cuánto, como mucho, explica solo (sin que se lo pidan).
  final Duration autoEvery;
  final Duration timeout;

  /// Cuánto sigue cargado un modelo tras su último uso.
  final Duration keepWarm;

  /// Espera antes de empezar a preparar la biblioteca: el arranque de la app
  /// va primero.
  final Duration startDelay;
  Timer? _startTimer;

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
  DateTime? _lastBrief;
  String? _lastDigest;
  bool _briefQueued = false;

  final scheduler = AiScheduler();
  late final LibraryIndex library = LibraryIndex(scheduler: scheduler, cache: _cache, onState: _publishIndex);
  Timer? _idleChat;
  Timer? _idleEmbedder;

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
      ..add(ctx.bus.on<AiSearchRequest>().listen((e) => unawaited(search(e))))
      ..add(ctx.bus.on<AiAnswerRequest>().listen((e) => unawaited(answer(e))))
      ..add(ctx.bus.on<AiWarmUp>().listen(_warmUp))
      ..add(ctx.bus.on<SearchCorpus>().listen((c) => library.setDocs(c.name, c.docs)))
      ..add(ctx.bus.on<TensionReport>().listen((t) => library.setDocs('tension', Search.tension(t))))
      ..add(ctx.bus.on<WarningBoard>().listen((w) => library.setDocs('guerra', Search.warnings(w))))
      ..add(
        ctx.bus.on<DailyBriefing>().listen((b) => unawaited(polish(b))),
      )
      ..add(
        ctx.bus.on<WorldSnapshot>().listen((s) {
          library.setDocs('mundo', Search.world(s));
          if (!s.fromCache) unawaited(brief());
        }),
      );
    // Lo que ya estaba publicado antes de escuchar.
    library.setDocs('historia', Search.history());
    if (ctx.blackboard.latest<WorldSnapshot>() case final w?) library.setDocs('mundo', Search.world(w));
    if (ctx.blackboard.latest<TensionReport>() case final t?) library.setDocs('tension', Search.tension(t));
    if (ctx.blackboard.latest<SearchCorpus>() case final c?) library.setDocs(c.name, c.docs);
    if (ctx.blackboard.latest<WarningBoard>() case final w?) library.setDocs('guerra', Search.warnings(w));
    ctx.energyMode.addListener(_energyChanged);
    _energyChanged();
    if (startDelay == Duration.zero) {
      await _useSearchModel();
    } else {
      _startTimer = Timer(startDelay, () => unawaited(_useSearchModel()));
    }
  }

  void _energyChanged() =>
      library.pause(_ctx.energyMode.value == EnergyMode.saver ? 'Modo ahorro: la biblioteca espera.' : null);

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

  Future<void> _useSearchModel() async {
    final m = _supported ? _active[AiTask.search] : null;
    await library.useModel(m, m == null ? null : (texts, {required query}) => _embed(m, texts, query: query));
  }

  /// Todo vector pasa por aquí: tiempo límite y el modelo cargado un rato más.
  Future<List<List<double>>> _embed(String modelId, List<String> texts, {required bool query}) async {
    _idleEmbedder?.cancel();
    try {
      return await _rt.embed(modelId, texts, query: query).timeout(timeout);
    } finally {
      _embedderUsed();
    }
  }

  void _embedderUsed() {
    _idleEmbedder?.cancel();
    _idleEmbedder = Timer(keepWarm, () {
      if (scheduler.idle) unawaited(_rt.unload(chat: false).catchError((_) {}));
    });
  }

  void _chatUsed() {
    _idleChat?.cancel();
    _idleChat = Timer(keepWarm, () {
      if (scheduler.idle) unawaited(_rt.unload(embedder: false).catchError((_) {}));
    });
  }

  void _publish() => _ctx.bus.publish(
    AiState(source: id, at: _ctx.now(), supported: _supported, reason: _reason, models: Map.of(_models), active: Map.of(_active)),
  );

  void _publishIndex(LibraryProgress p) => _ctx.bus.publish(
    SearchIndexState(
      source: id,
      at: _ctx.now(),
      modelId: p.modelId,
      indexed: p.indexed,
      total: p.total,
      building: p.building,
      paused: p.paused,
      msPerDoc: p.msPerDoc,
      backend: p.modelId == null ? null : _rt.backendOf(p.modelId!),
    ),
  );

  void _warmUp(AiWarmUp e) {
    final m = _active[e.task];
    if (!_supported || m == null) return;
    unawaited(
      scheduler.run(AiPriority.interactive, () async {
        await _rt.warm(m);
        if (e.task == AiTask.search) _embedderUsed();
        if (e.task == AiTask.intel) _chatUsed();
      }, key: 'warm:${e.task.name}').then((_) => _publishIndex(library.progress)).catchError((_) {}),
    );
    library.kick();
  }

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
    await _useSearchModel();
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
    await _useSearchModel();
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
  /// algo importante. Va a la cola detrás de lo que alguien esté esperando.
  Future<AiBrief?> brief({bool force = false}) async {
    final modelId = _active[AiTask.intel];
    if (!_supported || modelId == null) {
      if (force) _ctx.bus.publish(_failed('', 'Primero descarga un modelo de inteligencia.'));
      return null;
    }
    if (_briefQueued) return null;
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
    final ev = IntelPrompt.evidence(
      world: world,
      tension: tension,
      profile: profile,
      warning: board.latest<WarningBoard>(),
    );
    if (ev.isEmpty) {
      if (force) _ctx.bus.publish(_failed(modelId, 'Aún no hay datos del vigía que explicar.'));
      return null;
    }
    _briefQueued = true;
    final out = await scheduler.run(AiPriority.brief, () async {
      _working(modelId, true);
      final started = DateTime.now();
      try {
        final buf = StringBuffer();
        await _rt
            .generate(modelId, system: IntelPrompt.system, prompt: IntelPrompt.user(ev, world?.home?.name ?? 'tu país'))
            .timeout(timeout)
            .forEach(buf.write);
        final text = buf.toString().trim();
        final s = IntelPrompt.sections(text);
        _lastBrief = now;
        _lastDigest = dg;
        return AiBrief(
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
      } catch (e) {
        return _failed(modelId, e is TimeoutException ? 'El modelo tardó demasiado.' : 'El modelo falló: $e');
      } finally {
        _briefQueued = false;
        _working(modelId, false);
        _chatUsed();
      }
    });
    _ctx.bus.publish(out);
    return out;
  }

  String? _polishedDigest;
  DateTime? _polishedAt;
  bool _polishQueued = false;

  /// Pule el briefing del centro de inteligencia, bloque a bloque, si hay
  /// modelo de inteligencia, no estamos en ahorro y ha cambiado (como mucho
  /// cada hora). Va a la cola detrás de lo que alguien espera.
  Future<BriefingProse?> polish(DailyBriefing b, {bool force = false}) async {
    final modelId = _active[AiTask.intel];
    if (!_supported || modelId == null || _polishQueued) return null;
    final now = _ctx.now();
    if (!force) {
      if (_ctx.energyMode.value == EnergyMode.saver) return null;
      if (b.digest == _polishedDigest) return null;
      if (_polishedAt != null && now.difference(_polishedAt!) < const Duration(hours: 1)) return null;
    }
    final blocks = BriefingPrompt.of(b);
    if (blocks.isEmpty) return null;
    _polishQueued = true;
    try {
      final out = await scheduler.run(AiPriority.brief, () async {
        _working(modelId, true);
        try {
          final sections = <BriefSection, String>{};
          final unverified = <String>[];
          for (final (s, items) in blocks) {
            final ev = BriefingPrompt.evidence(items);
            final buf = StringBuffer();
            await _rt
                .generate(modelId, system: BriefingPrompt.system, prompt: BriefingPrompt.user(s, ev), maxOutputTokens: 260)
                .timeout(timeout)
                .forEach(buf.write);
            final text = buf.toString().trim();
            final bad = IntelPrompt.unverified(text, ev);
            // Si se inventa cifras, ese bloque se queda con las frases del código.
            if (text.isEmpty || bad.isNotEmpty) {
              unverified.addAll(bad);
              continue;
            }
            sections[s] = text;
          }
          return BriefingProse(
            source: id,
            at: _ctx.now(),
            digest: b.digest,
            sections: sections,
            model: modelId,
            unverified: unverified,
          );
        } finally {
          _working(modelId, false);
          _chatUsed();
        }
      });
      _polishedDigest = b.digest;
      _polishedAt = now;
      _ctx.bus.publish(out);
      return out;
    } catch (_) {
      return null;
    } finally {
      _polishQueued = false;
    }
  }

  void _working(String modelId, bool on) {
    _models[modelId] = AiModelState(status: on ? AiModelStatus.working : AiModelStatus.ready);
    _publish();
  }

  // ── Buscador ────────────────────────────────────────────────────────────

  /// Ordena por significado con lo que ya está preparado. Una búsqueda nueva
  /// sustituye a la que aún no había empezado.
  Future<AiSearchResult?> search(AiSearchRequest e) async {
    AiSearchResult pub(List<String> ids, {String? failed}) {
      final r = AiSearchResult(source: id, at: _ctx.now(), query: e.query, ids: ids, failed: failed);
      _ctx.bus.publish(r);
      return r;
    }

    if (!_supported || library.modelId == null) return pub(const [], failed: 'Sin modelo de búsqueda: solo por palabras.');
    final known = {for (final d in library.docs) d.key};
    try {
      final ids = await library.rank(e.query, extra: [for (final d in e.docs) if (!known.contains(d.key)) d]);
      return pub(ids);
    } on AiSuperseded {
      return null; // ya hay otra pregunta más nueva
    } catch (err) {
      return pub(const [], failed: err is TimeoutException ? 'El modelo de búsqueda tardó demasiado.' : 'Falló la búsqueda por significado: $err');
    }
  }

  /// Contesta con los fragmentos encontrados, citándolos. Si la IA está con
  /// otra cosa, espera su turno (y lo dice); se publica a trozos mientras
  /// escribe.
  Future<AiAnswer> answer(AiAnswerRequest e) async {
    final modelId = _active[AiTask.intel];
    AiAnswer pub(AiAnswer a) {
      _ctx.bus.publish(a);
      return a;
    }

    AiAnswer fail(String why) => pub(AiAnswer(source: id, at: _ctx.now(), query: e.query, failed: why));
    if (!_supported || modelId == null) return fail('Para que conteste, descarga un modelo de inteligencia.');
    if (e.docs.isEmpty) return fail('No hay nada en la biblioteca con lo que contestar.');
    final docs = e.docs.take(SearchPrompt.maxDocs).toList();
    final ev = SearchPrompt.evidence(docs, query: e.query);
    if (!scheduler.idle) pub(AiAnswer(source: id, at: _ctx.now(), query: e.query, docs: docs, working: true, queued: true));
    try {
      return await scheduler.run(AiPriority.answer, () async {
        _working(modelId, true);
        final buf = StringBuffer();
        var last = DateTime.now();
        pub(AiAnswer(source: id, at: _ctx.now(), query: e.query, docs: docs, working: true));
        try {
          await _rt
              .generate(modelId, system: SearchPrompt.system, prompt: SearchPrompt.user(e.query, ev), maxOutputTokens: 320)
              .timeout(timeout)
              .forEach((t) {
                buf.write(t);
                if (DateTime.now().difference(last).inMilliseconds > 200) {
                  last = DateTime.now();
                  pub(AiAnswer(source: id, at: _ctx.now(), query: e.query, text: buf.toString(), docs: docs, working: true));
                }
              });
          final text = buf.toString().trim();
          return pub(
            AiAnswer(source: id, at: _ctx.now(), query: e.query, text: text, docs: docs, unverified: IntelPrompt.unverified(text, ev)),
          );
        } finally {
          _working(modelId, false);
          _chatUsed();
        }
      }, key: 'answer');
    } on AiSuperseded {
      return AiAnswer(source: id, at: _ctx.now(), query: e.query, failed: 'Sustituida por otra pregunta.');
    } catch (err) {
      return fail(err is TimeoutException ? 'El modelo tardó demasiado.' : 'El modelo falló: $err');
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
    _ctx.energyMode.removeListener(_energyChanged);
    _idleChat?.cancel();
    _idleEmbedder?.cancel();
    _startTimer?.cancel();
    await _rt.unload();
  }
}
