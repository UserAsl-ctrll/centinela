import 'dart:async';
import 'dart:convert';

import '../../core/central.dart';
import '../../core/channels.dart';
import '../../core/events.dart';
import '../../core/family_plan.dart';
import '../../core/imint.dart';
import '../../core/key_value_store.dart';
import '../../core/module.dart';
import '../../core/news.dart';
import '../../core/now.dart';
import '../../core/personal.dart';
import '../../core/situation.dart';
import '../../core/situations.dart';
import '../../core/translate.dart';
import '../../core/warning.dart';
import '../../core/watch.dart' show BriefContribution, BriefItem, BriefSection;
import '../../core/watch_cases.dart';
import '../../core/watch_dims.dart';
import '../../core/watch_east.dart';
import '../../core/watch_sweep.dart';
import '../../core/watch_voices.dart';
import 'collect.dart';

/// El corazón de Centinela: escucha a todas las capas y publica unas pocas
/// situaciones estratégicas ([SituationBoard]). No avisa: de eso se encarga el
/// mostrador. No usa IA ni red.
class SituationModule implements SurvivalModule, CentralShare {
  SituationModule({
    KeyValueStore? store,
    this.debounce = const Duration(seconds: 3),
    this.maxWait = const Duration(seconds: 15),
    this.every = const Duration(minutes: 10),
    this.home = 'BE',
    this.autoStart = true,
  }) : store = store ?? MemoryStore();

  final KeyValueStore store;

  /// Espera a que dejen de llegar novedades, pero nunca más de [maxWait].
  final Duration debounce;
  final Duration maxWait;

  /// Aunque no llegue nada: lo viejo se cierra solo.
  final Duration every;

  /// País si aún no se sabe el tuyo.
  final String home;

  /// false en pruebas: se calcula a mano con [evaluate].
  final bool autoStart;

  static const _key = 'situaciones.v1';
  static const _saveEvery = Duration(minutes: 1);
  static const _patience = Duration(seconds: 8);

  @override
  String get id => 'situation';
  @override
  String get name => 'Situaciones';
  @override
  String get description => 'Junta todas las capas en unas pocas situaciones estratégicas, con sus pruebas';
  @override
  EnergyCost get energyCost => EnergyCost.low;

  late ModuleContext _ctx;
  var engine = SituationEngine();
  final _subs = <StreamSubscription<AppEvent>>[];
  Timer? _wait;
  Timer? _tick;
  DateTime? _firstPending;
  String _published = '';
  DateTime? _publishedAt;
  DateTime? _savedAt;
  bool _stopped = false;

  /// Partes que fallaron al leer en la última vuelta (para el diagnóstico).
  List<String> failed = const [];

  @override
  Future<Availability> checkAvailability() async => const Availability.ok();

  static bool _matters(AppEvent e) =>
      e is NewsBoard ||
      e is VoicesBoard ||
      e is EastFlankBoard ||
      e is DimensionsBoard ||
      e is GlobalSweep ||
      e is CasesBoard ||
      e is ImintBoard ||
      e is WorldSnapshot ||
      e is WarningBoard ||
      e is ChannelFeed ||
      e is StrategicSignal ||
      e is CoverageBoard ||
      e is PersonalState ||
      e is FamilyPlanChanged ||
      e is TranslationBook;

  @override
  Future<void> start(ModuleContext ctx) async {
    _ctx = ctx;
    _stopped = false;
    // Se escucha antes de leer el disco: así no se pierde nada.
    _subs.add(ctx.bus.all.where(_matters).listen((_) => _schedule()));
    try {
      final raw = await store.read(_key).timeout(_patience);
      if (raw != null) _restore(jsonDecode(raw));
    } catch (_) {
      // Sin memoria: se empieza de cero.
    }
    if (_stopped || !autoStart) return;
    _tick = Timer.periodic(every, (_) => evaluate());
    _schedule();
  }

  void _restore(Object? j) {
    if (j is! Map) return;
    engine.load(j['engine']);
    final at = j['at'] is int ? DateTime.fromMillisecondsSinceEpoch(j['at'] as int, isUtc: true) : null;
    if (at == null || engine.length == 0) return;
    // Lo guardado, al momento y con su fecha: quien lo lea verá que es viejo.
    final b = engine.build(const [], _context(at, read: _int(j['read']), kept: _int(j['kept'])), restoring: true);
    if (b.situations.isNotEmpty || b.weak.isNotEmpty) _ctx.bus.publish(b);
  }

  // ── La central ───────────────────────────────────────────────────────

  @override
  String get centralKey => id;

  @override
  Object? centralExport(DateTime now, {required bool memory}) => memory ? null : engine.toShare();

  /// Sus situaciones mandan (allí se siguen sin cortes y tienen la IA hecha);
  /// las que solo ve este móvil se conservan.
  @override
  Future<void> centralImport(Object? json, DateTime made, {required bool memory}) async {
    if (memory || json is! Map || json['g'] is! List || _stopped) return;
    final next = SituationEngine()..load(json);
    if (next.length == 0) return;
    next.load(SituationEngine.without(engine.toJson(), json));
    engine = next;
    _published = '';
    _schedule();
  }

  static int _int(Object? v) => v is int ? v : 0;

  String get _home => _ctx.blackboard.latest<WorldSnapshot>()?.home?.code ?? home;

  SituationContext _context(DateTime now, {int read = 0, int kept = 0}) => SituationContext(
    now: now,
    home: _home,
    profile: _ctx.blackboard.latest<PersonalState>()?.profile ?? const PersonalProfile(),
    plan: _ctx.blackboard.latest<FamilyPlanChanged>()?.plan ?? const FamilyPlan(),
    coverage: _ctx.blackboard.latest<CoverageBoard>()?.layers ?? const [],
    read: read,
    kept: kept,
    source: id,
  );

  void _schedule() {
    if (_stopped || !autoStart) return;
    final now = _ctx.now();
    _firstPending ??= now;
    if (_wait != null && now.difference(_firstPending!) >= maxWait) return; // ya no se aplaza más
    _wait?.cancel();
    _wait = Timer(debounce, evaluate);
  }

  /// Lee lo último de cada capa y publica si ha cambiado algo que importe.
  SituationBoard? evaluate() {
    _wait?.cancel();
    _wait = null;
    _firstPending = null;
    if (_stopped) return null;
    final now = _ctx.now();
    final got = Collector.run(_ctx.blackboard, now, _home);
    failed = got.failed;
    final gone = Collector.goneFrom(_ctx.blackboard.latest<WorldSnapshot>());
    if (gone != null) engine.retire(gone, now);
    final b = engine.build(got.pieces, _context(now, read: got.read, kept: got.kept));
    final shown = {for (final s in [...b.situations, ...b.weak]) s.id};
    final news = NowNews.build(
      {for (final p in [...engine.pieces, ...got.pieces]) p.id: p}.values,
      now,
      homes: {for (final e in engine.homes.entries) if (shown.contains(e.value)) e.key: e.value},
      summaries: got.summaries,
      home: _home,
    );
    final digest = '${_digest(b)}|${news.map((i) => '${i.id}${i.title.hashCode}${i.origins}${i.situationId}').join(',')}';
    final quiet = _publishedAt != null && now.difference(_publishedAt!) < every;
    if (digest == _published && quiet) return b;
    _published = digest;
    _publishedAt = now;
    _ctx.bus
      ..publish(_brief(b))
      ..publish(b);
    // Sin nada leído todavía no se publica: vacío parecería calma.
    if (got.read > 0) _ctx.bus.publish(NowBoard(source: id, at: now, items: news, read: got.read));
    if (_savedAt == null || now.difference(_savedAt!) >= _saveEvery) unawaited(_save(now, b));
    return b;
  }

  static String _digest(SituationBoard b) => jsonEncode([
    b.home, b.read, b.kept, //
    for (final s in [...b.situations, ...b.weak, ...b.closed])
      [s.id, s.version, s.tier.index, s.trend, s.title, s.evidence.length, s.evidence.firstOrNull?.id, s.closed, s.actions.length],
    for (final c in b.coverage) [c.domain.index, c.blind],
  ]);

  /// Las tres primeras, para el resumen del día.
  BriefContribution _brief(SituationBoard b) => BriefContribution(
    source: id,
    at: b.at,
    part: id,
    items: [
      for (final (i, s) in b.situations.take(3).indexed)
        BriefItem(
          section: BriefSection.essentials,
          text: '${s.title}. ${s.tier.label}: ${s.actions.firstOrNull ?? s.impact.firstOrNull ?? 'no tienes que hacer nada.'}',
          at: b.at,
          weight: 1 - i * 0.01,
          basis: [for (final e in s.evidence.take(5)) e.id],
          url: s.evidence.map((e) => e.url).nonNulls.firstOrNull,
        ),
    ],
  );

  Future<void> _save(DateTime now, SituationBoard b) async {
    _savedAt = now;
    try {
      await store
          .write(_key, jsonEncode({'at': now.millisecondsSinceEpoch, 'read': b.read, 'kept': b.kept, 'engine': engine.toJson()}))
          .timeout(_patience);
    } catch (_) {
      _savedAt = null; // se reintenta en la próxima
    }
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    _wait?.cancel();
    _tick?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    final b = _ctx.blackboard.latest<SituationBoard>();
    if (b != null) await _save(_ctx.now(), b);
  }
}
