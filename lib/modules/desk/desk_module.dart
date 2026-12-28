import 'dart:async';
import 'dart:convert';

import '../../core/alert_prefs.dart';
import '../../core/events.dart';
import '../../core/key_value_store.dart';
import '../../core/module.dart';
import '../../core/news.dart';
import '../../core/situation.dart';
import '../../core/watch.dart' show IntelAlertFeedback, SourceHealthReport;
import 'coverage.dart';
import 'desk_logic.dart';

/// El mostrador único: escucha todos los avisos ([Alert]) y las situaciones
/// ([SituationBoard]) y es el único que publica [AlertDelivery], lo que de
/// verdad llega a la persona. Las decisiones están en [DeskLogic]; aquí solo
/// se escucha, se guarda y se publica, por ese orden: primero se guarda lo
/// decidido y luego se dice, para que un cierre de la app no pierda ni repita.
class DeskModule implements SurvivalModule {
  DeskModule({
    KeyValueStore? store,
    this.local,
    this.tick = const Duration(minutes: 5),
    this.patience = const Duration(seconds: 5),
  }) : _store = store ?? MemoryStore();

  final KeyValueStore _store;

  /// Hora local (inyectable en pruebas).
  final DateTime Function(DateTime t)? local;

  /// Cada cuánto se mira la cola, la nota y la cobertura.
  final Duration tick;

  /// Lo que se espera al almacén antes de seguir sin él.
  final Duration patience;

  static const storeKey = 'desk.v1';

  late ModuleContext _ctx;
  late DeskLogic logic;
  late CoverageLogic coverage;
  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _timer;

  /// Lo que llega antes de haber leído lo guardado, en orden.
  List<AppEvent>? _early;
  Future<void> _tail = Future.value();
  String _scored = '';
  String _covered = '';
  DateTime? _coveredAt;

  @override
  String get id => 'desk';
  @override
  String get name => 'Mostrador de avisos';
  @override
  String get description => 'Decide qué llega a tu móvil y qué suena: junta lo repetido y no pierde nada.';
  @override
  EnergyCost get energyCost => EnergyCost.low;

  @override
  Future<Availability> checkAvailability() async => const Availability.ok();

  @override
  Future<void> start(ModuleContext ctx) async {
    _ctx = ctx;
    logic = DeskLogic(now: ctx.now, local: local);
    coverage = CoverageLogic(now: ctx.now);
    _early = [];
    _scored = '';
    _covered = '';
    _coveredAt = null;
    _subs.add(ctx.bus.all.where(_mine).listen((e) => _early == null ? _handle(e) : _early!.add(e)));
    try {
      final raw = await _store.read(storeKey).timeout(patience);
      if (raw != null) {
        final j = jsonDecode(raw);
        logic.load(j);
        if (j is Map) coverage.load(j['cov']);
      }
    } catch (_) {
      // Ilegible o sin almacén: se empieza de cero, pero se sigue avisando.
    }
    _commit(logic.recover());
    final waiting = _early!;
    _early = null;
    waiting.forEach(_handle);
    _beat();
    _timer = Timer.periodic(tick, (_) => _beat());
  }

  static bool _mine(AppEvent e) =>
      e is Alert ||
      e is SituationBoard ||
      e is IntelAlertFeedback ||
      e is NewsBoard ||
      e is SourceHealthReport ||
      e is WorldSnapshot ||
      e is DeliveryShown ||
      e is AlertPrefs ||
      e is VigilTick;

  void _handle(AppEvent e) {
    switch (e) {
      case Alert():
        _commit(logic.onAlert(e));
      case SituationBoard():
        _commit(logic.onSituations(e));
      case IntelAlertFeedback():
        logic.onFeedback(e.key, e.feedback);
        _commit(const []);
      case NewsBoard():
        logic.onNews(e);
      case SourceHealthReport():
        coverage.onHealth(e);
        _cover();
      case WorldSnapshot():
        coverage.onWorld(e);
        _cover();
      case DeliveryShown():
        logic.shown(e.id, e.deliveredAt);
        _commit(const []);
      case AlertPrefs():
        logic
          ..perDay = e.perDay
          ..layers = {for (final l in e.layers) l.name};
        _commit(const []);
      case VigilTick():
        _beat();
      default:
    }
  }

  /// Latido: la cola, la nota y qué se está viendo.
  void _beat() {
    _commit(logic.tick());
    _cover();
  }

  void _cover() {
    final b = coverage.evaluate();
    final mark = [
      b.online,
      for (final l in b.layers) '${l.domain.name}${l.blindSince?.toIso8601String()}${b.causes[l.domain]?.name}',
    ].join('|');
    final stale = _coveredAt == null || b.at.difference(_coveredAt!) >= tick;
    if (mark != _covered || stale) {
      _covered = mark;
      _coveredAt = b.at;
      _ctx.bus.publish(b);
    }
    final said = logic.onCoverage(b);
    if (said.isNotEmpty) _commit(said);
  }

  /// Guarda y luego publica. Lo inmediato no espera ni a guardar.
  void _commit(List<AlertDelivery> out) {
    final now = [for (final d in out) if (d.immediate) d];
    final rest = [for (final d in out) if (!d.immediate) d];
    now.forEach(_ctx.bus.publish);
    final json = jsonEncode({...logic.toJson(), 'cov': coverage.toJson()});
    final score = logic.score();
    _tail = _tail.then((_) async {
      if (json != _last) {
        try {
          await _store.write(storeKey, json).timeout(patience);
          _last = json;
        } catch (_) {
          // Sin poder guardar se avisa igual: peor sería callar.
        }
      }
      rest.forEach(_ctx.bus.publish);
      final mark = '${score.sounded}|${score.confirmed}|${score.wrong}|${score.open}|${score.unverified}|${score.note}';
      if (mark == _scored) return;
      _scored = mark;
      _ctx.bus.publish(score);
    });
  }

  String _last = '';

  /// Espera a que lo pendiente esté guardado y publicado (pruebas y cierre).
  Future<void> get idle => _tail;

  @override
  Future<void> stop() async {
    _timer?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    await _tail;
  }
}
