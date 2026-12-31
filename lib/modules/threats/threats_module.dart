import 'dart:async';
import 'dart:convert';

import '../../core/advice.dart';
import '../../core/base_rates.dart';
import '../../core/brain.dart';
import '../../core/central.dart';
import '../../core/events.dart';
import '../../core/key_value_store.dart';
import '../../core/module.dart';
import '../../core/personal.dart';
import '../../core/situation.dart';
import '../../core/threats.dart';
import '../../core/warning.dart';
import '../../core/watch_dims.dart';
import '../../core/watch_east.dart';

/// Busca problemas antes de que pasen y publica el tablero ([ThreatBoard]),
/// cada uno con lo que conviene hacer. No avisa: de eso se encarga el
/// mostrador. No usa red ni IA; solo escucha lo que esta propone.
class ThreatsModule implements SurvivalModule, CentralShare {
  ThreatsModule({
    KeyValueStore? store,
    this.readAsset,
    this.debounce = const Duration(seconds: 4),
    this.maxWait = const Duration(seconds: 20),
    this.every = const Duration(minutes: 30),
    this.autoStart = true,
  }) : _store = store ?? MemoryStore();

  final KeyValueStore _store;
  final Future<String> Function(String path)? readAsset;

  /// Espera a que dejen de llegar novedades, pero nunca más de [maxWait].
  final Duration debounce;
  final Duration maxWait;
  final Duration every;

  /// false en pruebas: se calcula a mano con [evaluate].
  final bool autoStart;

  static const storeKey = 'amenazas.v1';
  static const _patience = Duration(seconds: 5);

  late ModuleContext _ctx;
  var engine = ThreatEngine();
  final _subs = <StreamSubscription<AppEvent>>[];
  Timer? _wait;
  Timer? _tick;
  DateTime? _firstPending;
  String _published = '';
  DateTime? _publishedAt;
  String _saved = '';
  bool _loaded = false;
  bool _stopped = false;
  Future<void> _tail = Future.value();

  @override
  String get id => 'threats';
  @override
  String get name => 'Amenazas';
  @override
  String get description => 'Busca problemas antes de que pasen y dice qué conviene hacer';
  @override
  EnergyCost get energyCost => EnergyCost.low;

  @override
  Future<Availability> checkAvailability() async => const Availability.ok();

  static bool _matters(AppEvent e) =>
      e is SituationBoard ||
      e is EastFlankBoard ||
      e is WorldSnapshot ||
      e is DimensionsBoard ||
      e is WarningBoard ||
      e is PersonalState ||
      e is CoverageBoard;

  @override
  Future<void> start(ModuleContext ctx) async {
    _ctx = ctx;
    _stopped = false;
    engine = ThreatEngine();
    _loaded = false;
    final early = <ThreatProposal>[];
    _subs.add(
      ctx.bus.all.listen((e) {
        if (e is ThreatProposal) {
          _loaded ? _onProposal(e) : early.add(e);
        } else if (e is AdviceMark) {
          _tail = _tail.then((_) => _mark(e));
        } else if (_matters(e)) {
          _schedule();
        }
      }),
    );
    // Cada pieza por su lado: sin consejos sigue habiendo amenazas, y al revés.
    for (final load in [AdviceBook.load, Weaknesses.load, BaseRates.load]) {
      try {
        await load(readAsset);
      } catch (_) {
        // Un fichero roto no apaga lo demás.
      }
    }
    try {
      final raw = await _store.read(storeKey).timeout(_patience);
      if (raw != null) engine.load(jsonDecode(raw));
    } catch (_) {
      // Sin memoria: se empieza de cero.
    }
    _loaded = true;
    early.forEach(_onProposal);
    if (_stopped || !autoStart) return;
    _tick = Timer.periodic(every, (_) => unawaited(evaluate()));
    _schedule();
  }

  // ── La central ───────────────────────────────────────────────────────

  @override
  String get centralKey => id;

  /// Los puntos débiles que ha sacado de los informes. Lo demás se calcula en
  /// cada móvil, con su país y su perfil.
  @override
  Object? centralExport(DateTime now, {required bool memory}) => memory ? null : {'ia': engine.toJson()['ia']};

  @override
  Future<void> centralImport(Object? json, DateTime made, {required bool memory}) async {
    if (memory || json is! Map) return;
    for (var i = 0; !_loaded && i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    if (!_loaded || _stopped) return;
    engine.load({'ia': json['ia']});
    _schedule();
  }

  void _onProposal(ThreatProposal p) {
    if (engine.propose(p)) _schedule();
  }

  Future<void> _mark(AdviceMark m) async {
    final done = {...await _readDone()};
    m.done ? done[m.adviceId] = m.at.toUtc() : done.remove(m.adviceId);
    AdviceBook.done = done;
    try {
      await _store.write(AdviceBook.doneKey, AdviceBook.encodeDone(done)).timeout(_patience);
    } catch (_) {
      // Sin almacenamiento: vale para esta sesión.
    }
    _published = '';
    _schedule();
  }

  Future<Map<String, DateTime>> _readDone() async {
    try {
      final raw = await _store.read(AdviceBook.doneKey).timeout(_patience);
      return raw == null ? AdviceBook.done : AdviceBook.decodeDone(raw);
    } catch (_) {
      return AdviceBook.done;
    }
  }

  void _schedule() {
    if (_stopped || !autoStart || !_loaded) return;
    final now = _ctx.now();
    _firstPending ??= now;
    if (_wait != null && now.difference(_firstPending!) >= maxWait) return;
    _wait?.cancel();
    _wait = Timer(debounce, () => unawaited(evaluate()));
  }

  /// Hace el tablero con lo último de cada parte y lo publica si ha cambiado.
  Future<ThreatBoard?> evaluate() async {
    _wait?.cancel();
    _wait = null;
    _firstPending = null;
    // La pantalla también apunta lo hecho: se relee cada vez.
    AdviceBook.done = await _readDone();
    if (_stopped) return null;
    final b = _ctx.blackboard;
    final now = _ctx.now();
    final board = b.latest<SituationBoard>();
    final inputs = ThreatInputs(
      now: now,
      profile: b.latest<PersonalState>()?.profile ?? const PersonalProfile(),
      board: board,
      world: b.latest<WorldSnapshot>(),
      east: b.latest<EastFlankBoard>(),
      dims: b.latest<DimensionsBoard>(),
      warning: b.latest<WarningBoard>(),
      coverage: b.latest<CoverageBoard>(),
      home: b.latest<WorldSnapshot>()?.home?.code ?? board?.home ?? 'BE',
    );
    final List<Threat> threats;
    try {
      threats = engine.build(inputs);
      engine.measure(threats, inputs, source: id).forEach(_ctx.bus.publish);
    } catch (_) {
      // Un dato raro no puede vaciar el tablero: se queda el anterior.
      return b.latest<ThreatBoard>();
    }
    final out = ThreatBoard(source: id, at: now, threats: threats);
    final digest = jsonEncode([
      for (final t in threats) [t.id, t.stage.index, t.severity, t.confidence.index, t.title, t.why, t.evidence.length, for (final a in t.advice) a.id],
    ]);
    final quiet = _publishedAt != null && now.difference(_publishedAt!) < every;
    if (digest != _published || !quiet) {
      _published = digest;
      _publishedAt = now;
      _ctx.bus.publish(out);
    }
    _save();
    return out;
  }

  void _save() {
    if (!_loaded) return;
    _tail = _tail.then((_) async {
      final json = jsonEncode(engine.toJson());
      if (json == _saved) return;
      try {
        await _store.write(storeKey, json).timeout(_patience);
        _saved = json;
      } catch (_) {
        // Se reintenta en la próxima vuelta.
      }
    });
  }

  /// Espera a que lo pendiente esté guardado (pruebas y cierre).
  Future<void> get idle => _tail;

  @override
  Future<void> stop() async {
    _stopped = true;
    _wait?.cancel();
    _tick?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    _save();
    await _tail;
  }
}
