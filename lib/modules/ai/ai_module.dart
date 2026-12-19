import 'dart:async';

import '../../core/ai.dart';
import '../../core/events.dart';
import '../../core/module.dart';
import '../../core/personal.dart';
import '../../core/tension.dart';
import 'intel_prompt.dart';
import 'runtime.dart';

/// IA local: gestiona los modelos (descargar, quitar, elegir uno por tarea)
/// y hace el trabajo de cada uno. Hoy, el de inteligencia: cuando el vigía
/// publica una vuelta nueva y ha cambiado algo, o cuando se le pide, lee la
/// evidencia y la explica. Nunca con batería baja.
class AiModule implements SurvivalModule {
  AiModule({required AiRuntime runtime, this.autoEvery = const Duration(hours: 3), this.timeout = const Duration(minutes: 4)})
    : _rt = runtime;

  final AiRuntime _rt;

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
