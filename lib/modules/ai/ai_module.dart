import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;

import '../../core/ai.dart';
import '../../core/brain.dart';
import '../../core/brain_work.dart';
import '../../core/events.dart';
import '../../core/imint.dart';
import '../../core/imint_explain.dart';
import '../../core/module.dart';
import '../../core/news.dart';
import '../../core/personal.dart';
import '../../core/saber/look.dart';
import '../../core/search.dart';
import '../../core/tension.dart';
import '../../core/translate.dart';
import '../../core/vhr.dart';
import '../../core/warning.dart';
import '../../core/watch.dart';
import '../../core/watch_ai.dart';
import '../../core/watch_brief.dart';
import 'briefing_prompt.dart';
import 'extract_prompt.dart';
import 'imint_prompt.dart';
import 'imint_report_prompt.dart';
import 'intel_prompt.dart';
import 'library_index.dart';
import 'runtime.dart';
import 'scheduler.dart';
import 'search_prompt.dart';
import 'story_prompt.dart';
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
    Future<String> Function(String path)? loadAsset,
  }) : _rt = runtime,
       _cache = vectors ?? MemoryVectorCache(),
       _loadAsset = loadAsset ?? rootBundle.loadString;

  /// El conjunto de oro con el que se prueba la IA en el centro.
  static const goldAsset = 'assets/intel/gold_claims.json';
  final Future<String> Function(String path) _loadAsset;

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
      for (final m in AiCatalog.all) {
        final ok = await _rt.isInstalled(m.id);
        _models[m.id] = AiModelState(status: ok ? AiModelStatus.ready : AiModelStatus.absent);
      }
      _pickActive();
      // Lo que se quedó a medias sigue solo: aquí se vuelve a mirar cómo va.
      if (_rt case final PatientRuntime p) {
        for (final m in AiCatalog.all) {
          if (_models[m.id]?.status == AiModelStatus.absent && p.pending(m.id)) unawaited(_install(m.id));
        }
      }
    } catch (e) {
      _supported = false;
      _reason = e is AiUnsupported ? e.reason : 'No se pudo preparar la IA local ($e)';
    }
    _publish();
    _subs
      ..add(ctx.bus.on<AiInstallRequest>().listen((e) => unawaited(_install(e.modelId, anyNetwork: e.anyNetwork))))
      ..add(ctx.bus.on<AiRemoveRequest>().listen((e) => unawaited(_remove(e.modelId))))
      ..add(ctx.bus.on<AiBriefRequest>().listen((_) => unawaited(brief(force: true))))
      ..add(ctx.bus.on<AiSearchRequest>().listen((e) => unawaited(search(e))))
      ..add(ctx.bus.on<AiAnswerRequest>().listen((e) => unawaited(answer(e))))
      ..add(ctx.bus.on<AiWarmUp>().listen(_warmUp))
      ..add(ctx.bus.on<AiExtractRequest>().listen((e) => unawaited(extract(e))))
      ..add(ctx.bus.on<AiTranslateRequest>().listen((e) => unawaited(translate(e))))
      ..add(ctx.bus.on<AiTextRequest>().listen((e) => unawaited(write(e))))
      ..add(ctx.bus.on<AiGroupRequest>().listen((e) => unawaited(group(e))))
      ..add(ctx.bus.on<AiCenterEvalRequest>().listen((e) => unawaited(evaluate(e))))
      // La segunda opinión en la nube (cloud) la atiende la app, no la IA local.
      ..add(ctx.bus.on<ImintExplainRequest>().where((e) => !e.cloud).listen((e) => unawaited(explainImint(e))))
      ..add(ctx.bus.on<AiLookRequest>().listen((e) => unawaited(look(e))))
      ..add(ctx.bus.on<ImintReportTextRequest>().listen((e) => unawaited(reportText(e))))
      ..add(ctx.bus.on<SearchCorpus>().listen((c) => library.setDocs(c.name, c.docs)))
      ..add(ctx.bus.on<TensionReport>().listen((t) => library.setDocs('tension', Search.tension(t))))
      ..add(ctx.bus.on<WarningBoard>().listen((w) => library.setDocs('guerra', Search.warnings(w))))
      ..add(ctx.bus.on<StoryInvestigate>().listen((e) => unawaited(investigate(e.storyId, question: e.question, evidence: e.evidence))))
      ..add(ctx.bus.on<NewsBoard>().listen((b) => unawaited(_investigateTop(b))))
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
    // El de visión también escribe, y mejor que los demás (medido en
    // docs/INTELIGENCIA.md): si está, el análisis es suyo.
    if (_active[AiTask.vision] == AiCatalog.visionModel) _active[AiTask.intel] = AiCatalog.visionModel;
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

  Future<void> _install(String modelId, {bool anyNetwork = false}) async {
    final spec = AiCatalog.byId(modelId);
    if (!_supported || spec == null) return;
    final patient = switch (_rt) {
      final PatientRuntime p => p,
      _ => null,
    };
    if (_models[modelId]?.status == AiModelStatus.downloading) {
      patient?.hurry(modelId, anyNetwork: anyNetwork); // ya está en ello: que no espere más
      return;
    }
    _models[modelId] = const AiModelState(status: AiModelStatus.downloading);
    _publish();
    var last = -1;
    String? note;
    try {
      await for (final p in _rt.install(modelId)) {
        if (anyNetwork) {
          anyNetwork = false;
          patient?.hurry(modelId, anyNetwork: true);
        }
        final n = patient?.waiting(modelId);
        if (p == last && n == note) continue; // no inundar la interfaz
        last = p;
        note = n;
        _models[modelId] = AiModelState(status: AiModelStatus.downloading, progress: p, note: n);
        _publish();
      }
      _models[modelId] = const AiModelState(status: AiModelStatus.ready);
    } on AiDropped {
      _models[modelId] = const AiModelState(status: AiModelStatus.absent);
    } catch (e) {
      final why = e is FormatException ? e.message : '$e';
      _models[modelId] = AiModelState(status: AiModelStatus.error, error: 'No se pudo descargar: $why');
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
      if (_brainOn || _ctx.energyMode.value == EnergyMode.saver) return null;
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

  /// Sucesos ya investigados → con cuántos medios (si crece mucho, se repite).
  final _investigated = <String, int>{};
  bool _autoStory = false;

  /// La inteligencia ya hace este trabajo y a su ritmo: que no se haga dos
  /// veces por libre. Lo que pide la persona sigue funcionando.
  bool get _brainOn => switch (_ctx.blackboard.latest<BrainState>()?.phase) {
    BrainPhase.ready || BrainPhase.working || BrainPhase.paused => true,
    _ => false,
  };

  /// Sin que nadie lo pida: los tres sucesos que más importan, de uno en uno.
  Future<void> _investigateTop(NewsBoard b) async {
    if (_brainOn || _autoStory || !_supported || _active[AiTask.intel] == null) return;
    if (_ctx.energyMode.value == EnergyMode.saver) return;
    _autoStory = true;
    try {
      for (final s in b.stories.where((s) => s.outlets.length >= 3).take(3)) {
        final before = _investigated[s.id];
        if (before != null && s.outlets.length < before + 3) continue;
        await investigate(s.id, auto: true);
      }
    } finally {
      _autoStory = false;
    }
  }

  /// Cruza lo que dicen los medios de un suceso (o contesta una pregunta
  /// sobre él). Solo con sus notas: lo que no está en ellas se marca.
  Future<StoryDossier?> investigate(String storyId, {String? question, bool auto = false, List<AiEvidence>? evidence}) async {
    final story = _ctx.blackboard.latest<NewsBoard>()?.story(storyId);
    final modelId = _active[AiTask.intel];
    StoryDossier pub(StoryDossier d) {
      _ctx.bus.publish(d);
      return d;
    }

    StoryDossier fail(String why) =>
        pub(StoryDossier(source: id, at: _ctx.now(), storyId: storyId, question: question, failed: why));
    if (story == null && (evidence == null || evidence.isEmpty)) return auto ? null : fail('Ese suceso ya no está en la lista.');
    if (!_supported || modelId == null) return auto ? null : fail('Para que investigue, descarga un modelo de inteligencia.');
    final ev = evidence != null && evidence.isNotEmpty ? evidence : NewsDesk.evidence(story!);
    if (!auto) pub(StoryDossier(source: id, at: _ctx.now(), storyId: storyId, question: question, working: true));
    try {
      return await scheduler.run(auto ? AiPriority.brief : AiPriority.answer, () async {
        _working(modelId, true);
        final buf = StringBuffer();
        try {
          await _rt
              .generate(
                modelId,
                system: StoryPrompt.system,
                prompt: StoryPrompt.user(ev, question: question),
                maxOutputTokens: question == null ? 420 : 220,
              )
              .timeout(timeout)
              .forEach(buf.write);
          final text = buf.toString().replaceAll(RegExp(r'[*#]+'), '').trim();
          if (question == null && story != null) _investigated[storyId] = story.outlets.length;
          return pub(
            StoryDossier(
              source: id,
              at: _ctx.now(),
              storyId: storyId,
              question: question,
              text: text,
              evidence: ev,
              unverified: IntelPrompt.unverified(text, ev),
              model: modelId,
            ),
          );
        } finally {
          _working(modelId, false);
          _chatUsed();
        }
      });
    } catch (e) {
      return auto ? null : fail(e is TimeoutException ? 'El modelo tardó demasiado.' : 'El modelo falló: $e');
    }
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
      if (_brainOn || _ctx.energyMode.value == EnergyMode.saver) return null;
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
    final docs = e.docs.take(e.strict ? SearchPrompt.strictDocs : SearchPrompt.maxDocs).toList();
    final ev = SearchPrompt.evidence(docs, query: e.query, strict: e.strict);
    if (!scheduler.idle) pub(AiAnswer(source: id, at: _ctx.now(), query: e.query, docs: docs, working: true, queued: true));
    try {
      return await scheduler.run(AiPriority.answer, () async {
        _working(modelId, true);
        final buf = StringBuffer();
        var last = DateTime.now();
        pub(AiAnswer(source: id, at: _ctx.now(), query: e.query, docs: docs, working: true));
        try {
          await _rt
              .generate(
                modelId,
                system: e.strict ? SearchPrompt.strictSystem : SearchPrompt.system,
                prompt: SearchPrompt.user(e.query, ev, before: e.before),
                maxOutputTokens: e.strict ? 420 : 320,
              )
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

  // ── Centro de inteligencia ──────────────────────────────────────────────

  /// Lee un titular: el texto va como dato, la salida es un JSON cerrado que
  /// luego valida quien lo pidió. Lo que parece llevar órdenes no se manda.
  Future<AiExtractAnswer> _extractOne(String modelId, AiExtractItem it, String legend) async {
    if (AiGuard.suspicious(it.text)) {
      return AiExtractAnswer(key: it.key, failed: 'Parece llevar instrucciones para un modelo: no se le manda.');
    }
    final buf = StringBuffer();
    await _rt
        .generate(
          modelId,
          system: ExtractPrompt.system,
          prompt: ExtractPrompt.user(ExtractPrompt.data(it.text), legend),
          maxOutputTokens: 200,
        )
        .timeout(timeout)
        .forEach(buf.write);
    final raw = buf.toString();
    final j = ExtractPrompt.parse(raw);
    return AiExtractAnswer(
      key: it.key,
      json: j,
      raw: raw.length > 300 ? raw.substring(0, 300) : raw,
      failed: j == null ? 'La respuesta no trae un JSON.' : null,
    );
  }

  Future<AiExtractAnswer> _queuedExtract(String modelId, AiExtractItem it, String legend, AiPriority p) =>
      scheduler.run(p, () async {
        _working(modelId, true);
        try {
          return await _extractOne(modelId, it, legend);
        } finally {
          _working(modelId, false);
          _chatUsed();
        }
      });

  /// Propone quién afirma qué en unos titulares del vigía, de uno en uno y
  /// por detrás: lo urgente se cuela entre titular y titular.
  Future<AiExtractResult> extract(AiExtractRequest e) async {
    final modelId = _active[AiTask.intel];
    AiExtractResult pub(AiExtractResult r) {
      _ctx.bus.publish(r);
      return r;
    }

    if (!_supported || modelId == null) {
      return pub(AiExtractResult(source: id, at: _ctx.now(), requestId: e.id, failed: 'Sin modelo de inteligencia.'));
    }
    if (_ctx.energyMode.value == EnergyMode.saver) {
      return pub(AiExtractResult(source: id, at: _ctx.now(), requestId: e.id, modelId: modelId, failed: 'Modo ahorro: la IA espera.'));
    }
    final legend = AiDictionary.legend(e.actors);
    final answers = <AiExtractAnswer>[];
    for (final it in e.items) {
      try {
        answers.add(await _queuedExtract(modelId, it, legend, AiPriority.background));
      } catch (err) {
        answers.add(
          AiExtractAnswer(key: it.key, failed: err is TimeoutException ? 'El modelo tardó demasiado.' : 'El modelo falló: $err'),
        );
      }
    }
    return pub(AiExtractResult(source: id, at: _ctx.now(), requestId: e.id, modelId: modelId, answers: answers));
  }

  /// Escribe lo que pide la inteligencia ([AiTextRequest]). Con forma
  /// obligada si el motor sabe; si falla así, una vez más sin obligar.
  Future<AiTextResult> write(AiTextRequest e) async {
    final modelId = _active[AiTask.intel];
    final started = DateTime.now();
    AiTextResult pub({String text = '', String? failed}) {
      final r = AiTextResult(
        source: id,
        at: _ctx.now(),
        requestId: e.id,
        text: text,
        modelId: modelId,
        seconds: DateTime.now().difference(started).inSeconds,
        failed: failed,
      );
      _ctx.bus.publish(r);
      return r;
    }

    if (!_supported || modelId == null) return pub(failed: 'Sin modelo de inteligencia.');
    try {
      final text = await scheduler.run(e.asked ? AiPriority.answer : AiPriority.background, () async {
        _working(modelId, true);
        Future<String> go(Stream<String> tokens) async {
          final buf = StringBuffer();
          await tokens.timeout(timeout).forEach(buf.write);
          return buf.toString();
        }

        Stream<String> free() => _rt.generate(modelId, system: e.system, prompt: e.prompt, maxOutputTokens: e.maxTokens);
        try {
          final rt = _rt;
          final schema = e.schema;
          if (schema == null || rt is! ShapedRuntime) return await go(free());
          try {
            return await go(
              (rt as ShapedRuntime).generateShaped(modelId, system: e.system, prompt: e.prompt, schema: schema, maxOutputTokens: e.maxTokens),
            );
          } on TimeoutException {
            rethrow;
          } catch (_) {
            return await go(free());
          }
        } finally {
          _working(modelId, false);
          _chatUsed();
        }
      });
      return pub(text: text);
    } catch (err) {
      return pub(failed: err is TimeoutException ? 'Tardó demasiado.' : 'Falló: $err');
    }
  }

  /// Traduce al español lo que el móvil no sabe traducir (idiomas sin
  /// paquete). El texto va como dato; quien lo pidió limpia y valida.
  Future<AiTranslateResult> translate(AiTranslateRequest e) async {
    final modelId = _active[AiTask.intel];
    AiTranslateResult pub(AiTranslateResult r) {
      _ctx.bus.publish(r);
      return r;
    }

    if (!_supported || modelId == null) {
      return pub(AiTranslateResult(source: id, at: _ctx.now(), id: e.id, failed: 'Sin modelo de inteligencia.'));
    }
    if (_ctx.energyMode.value == EnergyMode.saver) {
      return pub(AiTranslateResult(source: id, at: _ctx.now(), id: e.id, failed: 'Modo ahorro: la IA espera.'));
    }
    try {
      final raw = await scheduler.run(AiPriority.background, () async {
        _working(modelId, true);
        try {
          final buf = StringBuffer();
          await _rt
              .generate(
                modelId,
                system: AiTranslatePrompt.system,
                prompt: AiTranslatePrompt.user(e.text, e.lang),
                maxOutputTokens: math.min(400, 40 + e.text.length),
              )
              .timeout(timeout)
              .forEach(buf.write);
          return buf.toString();
        } finally {
          _working(modelId, false);
          _chatUsed();
        }
      });
      return pub(AiTranslateResult(source: id, at: _ctx.now(), id: e.id, text: raw));
    } catch (err) {
      return pub(
        AiTranslateResult(
          source: id,
          at: _ctx.now(),
          id: e.id,
          failed: err is TimeoutException ? 'El modelo tardó demasiado.' : 'El modelo falló: $err',
        ),
      );
    }
  }

  bool _evaluating = false;

  /// [n] ejemplos repartidos por todo el conjunto (todos los idiomas).
  static List<GoldClaim> sample(List<GoldClaim> all, int? n) {
    if (n == null || n <= 0 || n >= all.length) return all;
    final step = all.length / n;
    return [for (var i = 0; i < n; i++) all[(i * step).floor()]];
  }

  /// Prueba el modelo instalado con el conjunto de oro (y tus correcciones)
  /// y publica cómo le va mientras tanto. Se guarda con modelo y versión.
  Future<AiCenterEval?> evaluate(AiCenterEvalRequest e) async {
    final modelId = _active[AiTask.intel];
    AiCenterEval pub(AiCenterEval x) {
      _ctx.bus.publish(x);
      return x;
    }

    if (!_supported || modelId == null) {
      return pub(AiCenterEval(source: id, at: _ctx.now(), modelId: '', failed: 'Primero descarga un modelo de inteligencia.'));
    }
    if (_evaluating) return null;
    _evaluating = true;
    try {
      final List<GoldClaim> gold;
      final String version;
      try {
        final set = GoldClaim.parseSet(jsonDecode(await _loadAsset(goldAsset)));
        gold = set.items;
        version = set.version;
      } catch (err) {
        return pub(AiCenterEval(source: id, at: _ctx.now(), modelId: modelId, failed: 'No se pudo leer el conjunto de oro: $err'));
      }
      final items = [...sample(gold, e.limit), ...e.local];
      if (items.isEmpty) {
        return pub(AiCenterEval(source: id, at: _ctx.now(), modelId: modelId, failed: 'No hay ejemplos con los que probar.'));
      }
      final started = DateTime.now();
      final legend = AiDictionary.legend();
      final pairs = <(GoldClaim, AiExtraction?)>[];
      pub(AiCenterEval(source: id, at: _ctx.now(), modelId: modelId, goldVersion: version, total: items.length, running: true));
      for (final (i, g) in items.indexed) {
        AiExtraction? got;
        try {
          final text = AiGuard.clean(g.text);
          final a = await _queuedExtract(modelId, AiExtractItem(key: g.id, text: text, lang: g.lang), legend, AiPriority.brief);
          got = a.json == null ? null : AiClaimSchema.check(a.json, text).value;
        } catch (_) {}
        pairs.add((g, got));
        if ((i + 1) % 5 == 0 && i + 1 < items.length) {
          pub(
            AiCenterEval(
              source: id,
              at: _ctx.now(),
              modelId: modelId,
              goldVersion: version,
              done: i + 1,
              total: items.length,
              running: true,
              seconds: DateTime.now().difference(started).inSeconds,
            ),
          );
        }
      }
      return pub(
        AiCenterEval(
          source: id,
          at: _ctx.now(),
          modelId: modelId,
          goldVersion: version,
          done: items.length,
          total: items.length,
          scores: AiFieldScores.score(pairs),
          seconds: DateTime.now().difference(started).inSeconds,
        ),
      );
    } finally {
      _evaluating = false;
    }
  }

  // ── Tus fotos ───────────────────────────────────────────────────────────

  /// Mira una foto de la persona y la cuenta. Va delante de casi todo: hay
  /// alguien esperando con el móvil en la mano.
  Future<AiLookAnswer> look(AiLookRequest e) async {
    final modelId = _active[AiTask.vision];
    AiLookAnswer pub(AiLookAnswer a) {
      _ctx.bus.publish(a);
      return a;
    }

    AiLookAnswer fail(String why) => pub(AiLookAnswer(source: id, at: _ctx.now(), id: e.id, failed: why));
    if (!_supported || modelId == null) return fail('Para que mire fotos hace falta activar la inteligencia.');
    pub(AiLookAnswer(source: id, at: _ctx.now(), id: e.id, working: true));
    try {
      return await scheduler.run(AiPriority.answer, () async {
        _working(modelId, true);
        final buf = StringBuffer();
        try {
          await _rt
              .generateVision(
                modelId,
                system: LookPrompt.system,
                prompt: LookPrompt.user(e.question),
                images: [e.image],
                maxOutputTokens: LookPrompt.maxOutputTokens,
              )
              .timeout(timeout)
              .forEach(buf.write);
          return pub(AiLookAnswer(source: id, at: _ctx.now(), id: e.id, text: buf.toString()));
        } finally {
          _working(modelId, false);
          _chatUsed();
        }
      }, key: 'look');
    } on AiSuperseded {
      return AiLookAnswer(source: id, at: _ctx.now(), id: e.id, failed: 'Sustituida por otra foto.');
    } catch (err) {
      return fail(err is TimeoutException ? 'Ha tardado demasiado. Prueba otra vez.' : 'No ha podido mirarla ahora.');
    }
  }

  // ── Vigía por satélite ──────────────────────────────────────────────────

  /// «Cómo estaba y cómo está ahora»: el modelo de visión mira el antes y el
  /// después y su respuesta se valida contra lo medido. Si no hay modelo de
  /// visión, si falla o si estamos en ahorro, la explicación sale de las
  /// reglas: siempre hay explicación ([ImintExplainResult.failed] dice
  /// entonces por qué no la escribió la IA). Va por detrás del resto, salvo
  /// los cambios importantes, que van con el resumen.
  Future<ImintExplainResult?> explainImint(ImintExplainRequest e) async {
    final modelId = _active[AiTask.vision];
    ImintExplainResult pub(ImintExplanation x, {String? failed}) {
      final r = ImintExplainResult(source: id, at: _ctx.now(), id: e.id, explanation: x, failed: failed);
      _ctx.bus.publish(r);
      return r;
    }

    ImintExplainResult rules(String why) => pub(
      ImintExplain.rules(e.site, e.change, beforeLabel: e.beforeLabel, afterLabel: e.afterLabel),
      failed: '$why Explicación por reglas.',
    );

    if (!_supported || modelId == null) return rules('Sin modelo de visión.');
    if (e.before.isEmpty || e.after.isEmpty) return rules('Faltan las imágenes de antes o de después.');
    if (_ctx.energyMode.value == EnergyMode.saver) return rules('Modo ahorro: la IA espera.');
    final priority = e.change.level == ChangeLevel.warning ? AiPriority.brief : AiPriority.background;
    try {
      final raw = await scheduler.run(priority, () async {
        _working(modelId, true);
        try {
          final buf = StringBuffer();
          await _rt
              .generateVision(
                modelId,
                system: ImintPrompt.system,
                prompt: ImintPrompt.user(e),
                images: [_bytes(e.before), _bytes(e.after)],
                maxOutputTokens: ImintPrompt.maxOutputTokens,
              )
              .timeout(timeout)
              .forEach(buf.write);
          return buf.toString();
        } finally {
          _working(modelId, false);
          _chatUsed();
        }
      }, key: 'imint:${e.id}');
      final x = ImintExplain.validate(
        raw,
        site: e.site,
        change: e.change,
        by: ImintPrompt.by(modelId),
        context: [e.beforeLabel, e.afterLabel],
      );
      if (x == null) return rules('La IA no devolvió el JSON pedido.');
      return pub(x);
    } on AiSuperseded {
      return null; // la misma petición, más nueva, ya está en la cola
    } catch (err) {
      return rules(err is TimeoutException ? 'El modelo de visión tardó demasiado.' : 'El modelo de visión falló ($err).');
    }
  }

  static Uint8List _bytes(List<int> b) => b is Uint8List ? b : Uint8List.fromList(b);

  /// El texto del informe periódico del vigía por satélite: el modelo de
  /// inteligencia redacta, por detrás del resto, a partir de los hechos que
  /// manda el vigía (limpios y entre delimitadores) y contesta con un JSON
  /// cerrado ([ImintReportPrompt]). Se publica el texto tal cual, con modelo
  /// y versión del prompt: lo valida el vigía. Sin modelo, en ahorro o si
  /// falla, [ImintReportTextResult.failed] dice por qué (el vigía tiene su
  /// respaldo por reglas).
  Future<ImintReportTextResult> reportText(ImintReportTextRequest e) async {
    final modelId = _active[AiTask.intel];
    ImintReportTextResult pub(ImintReportTextResult r) {
      _ctx.bus.publish(r);
      return r;
    }

    ImintReportTextResult fail(String why, {String? text}) => pub(
      ImintReportTextResult(
        source: id,
        at: _ctx.now(),
        id: e.id,
        text: text,
        by: modelId == null ? null : ImintReportPrompt.by(modelId),
        failed: why,
      ),
    );

    if (!_supported || modelId == null) return fail('Sin modelo de inteligencia.');
    if (_ctx.energyMode.value == EnergyMode.saver) return fail('Modo ahorro: la IA espera.');
    final facts = ImintReportPrompt.facts(e.factsJson);
    if (facts == null) return fail('Los hechos no son un JSON válido o no caben en el modelo del móvil.');
    try {
      final raw = await scheduler.run(AiPriority.background, () async {
        _working(modelId, true);
        try {
          final buf = StringBuffer();
          await _rt
              .generate(
                modelId,
                system: ImintReportPrompt.system,
                prompt: ImintReportPrompt.user(facts.json, trimmed: facts.trimmed),
                maxOutputTokens: ImintReportPrompt.maxOutputTokens,
              )
              .timeout(timeout)
              .forEach(buf.write);
          return buf.toString();
        } finally {
          _working(modelId, false);
          _chatUsed();
        }
      }, key: 'imint-report');
      final text = raw.trim();
      if (text.isEmpty) return fail('El modelo no devolvió texto.');
      if (ImintExplain.parse(text) == null) return fail('La IA no devolvió el JSON pedido.', text: text);
      return pub(
        ImintReportTextResult(source: id, at: _ctx.now(), id: e.id, text: text, by: ImintReportPrompt.by(modelId)),
      );
    } on AiSuperseded {
      return fail('Sustituido por un informe más reciente.');
    } catch (err) {
      return fail(err is TimeoutException ? 'El modelo tardó demasiado.' : 'El modelo falló: $err');
    }
  }

  final _groups = <String, VectorStore>{};
  String? _groupModel;

  /// Parecidos por significado entre textos (temas de Voces, noticias del
  /// barrido): solo lee los que aún no tiene y devuelve los pares cercanos
  /// de los nuevos. Sin modelo de búsqueda, quien lo pide agrupa por palabras.
  Future<AiGroupResult> group(AiGroupRequest e) async {
    final modelId = _active[AiTask.search];
    AiGroupResult pub(AiGroupResult r) {
      _ctx.bus.publish(r);
      return r;
    }

    AiGroupResult fail(String why) =>
        pub(AiGroupResult(source: id, at: _ctx.now(), requestId: e.id, purpose: e.purpose, modelId: modelId, failed: why));
    if (!_supported || modelId == null) return fail('Sin modelo de búsqueda: se agrupa por palabras.');
    if (_ctx.energyMode.value == EnergyMode.saver) return fail('Modo ahorro: se agrupa por palabras.');
    if (_groupModel != modelId) {
      _groups.clear();
      _groupModel = modelId;
    }
    final store = _groups.putIfAbsent(e.purpose, VectorStore.new);
    final want = {for (final it in e.items) it.key};
    store.removeWhere((k) => !want.contains(k));
    final todo = [
      for (final it in e.items)
        if (!store.has(it.key) && it.text.trim().isNotEmpty) it,
    ];
    try {
      for (var i = 0; i < todo.length; i += 16) {
        final chunk = todo.sublist(i, math.min(i + 16, todo.length));
        final vecs = await scheduler.run(
          AiPriority.background,
          () => _embed(modelId, [for (final c in chunk) c.text], query: false),
        );
        for (final (j, c) in chunk.indexed) {
          if (j < vecs.length) store.put(c.key, vecs[j]);
        }
      }
    } catch (err) {
      return fail(err is TimeoutException ? 'El modelo de búsqueda tardó demasiado.' : 'Falló el modelo de búsqueda: $err');
    }
    final keys = [
      for (final it in e.items)
        if (store.has(it.key)) it.key,
    ];
    final links = <AiLink>[];
    for (final t in todo) {
      final va = store.all[t.key];
      if (va == null) continue;
      final near = <AiLink>[];
      for (final b in keys) {
        if (b == t.key) continue;
        final s = VectorStore.dot(va, store.all[b]!);
        if (s >= e.minSimilarity) near.add((a: t.key, b: b, s: s));
      }
      near.sort((x, y) => y.s.compareTo(x.s));
      links.addAll(near.take(e.neighbors));
    }
    return pub(
      AiGroupResult(
        source: id,
        at: _ctx.now(),
        requestId: e.id,
        purpose: e.purpose,
        modelId: modelId,
        links: links,
        embedded: keys.toSet(),
      ),
    );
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
