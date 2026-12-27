import 'dart:async';
import 'dart:convert';

import '../../core/base_rates.dart';
import '../../core/brain.dart';
import '../../core/events.dart';
import '../../core/forecast.dart';
import '../../core/key_value_store.dart';
import '../../core/module.dart';
import '../../core/personal.dart';
import '../../core/situation.dart';
import '../../core/warning.dart';
import '../../core/watch.dart' show SourceHealthReport;
import '../../core/watch_east.dart';
import 'book.dart';
import 'emitters.dart';

/// El libro de pronósticos: recoge los de toda la app, abre preguntas fijas
/// aunque no pase nada, los resuelve al vencer y publica la nota
/// ([ForecastBook]). No avisa de nada ni cambia ningún nivel.
class ForecastModule implements SurvivalModule {
  ForecastModule({KeyValueStore? store, this.readAsset, this.tick = const Duration(hours: 1), this.patience = const Duration(seconds: 5)})
    : _store = store ?? MemoryStore();

  final KeyValueStore _store;
  final Future<String> Function(String path)? readAsset;
  final Duration tick;

  /// Lo que se espera al almacén antes de seguir.
  final Duration patience;

  static const storeKey = 'forecast.book.v1';

  late ModuleContext _ctx;
  var logic = BookLogic();
  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _timer;
  Future<void> _tail = Future.value();

  /// Sin haber leído lo guardado no se escribe: se perdería el historial.
  bool _loaded = false;
  String _last = '';
  bool _eastAlive = false;

  @override
  String get id => 'forecast';
  @override
  String get name => 'Libro de pronósticos';
  @override
  String get description => 'Apunta cada pronóstico con su plazo y comprueba solo si acertó.';
  @override
  EnergyCost get energyCost => EnergyCost.low;

  @override
  Future<Availability> checkAvailability() async => const Availability.ok();

  @override
  Future<void> start(ModuleContext ctx) async {
    _ctx = ctx;
    logic = BookLogic();
    _loaded = false;
    _last = '';
    final early = <AppEvent>[];
    var ready = false;
    _subs.add(ctx.bus.all.where(_mine).listen((e) => ready ? _safely(() => _handle(e)) : early.add(e)));
    try {
      await BaseRates.load(readAsset);
    } catch (_) {
      // Sin tabla no hay preguntas fijas ni porcentajes; el resto sigue.
    }
    await _load();
    ready = true;
    for (final e in early) {
      _safely(() => _handle(e));
    }
    _beat();
    _publish();
    _timer = Timer.periodic(tick, (_) => _beat());
  }

  static bool _mine(AppEvent e) =>
      e is RegisterForecast ||
      e is ResolveForecast ||
      e is WorldSnapshot ||
      e is SituationBoard ||
      e is ThreatBoard ||
      e is EastFlankBoard ||
      e is SourceHealthReport ||
      e is WarningBoard ||
      e is PersonalState;

  void _safely(void Function() f) {
    try {
      f();
    } catch (_) {
      // Un dato raro de una parte no para el libro.
    }
  }

  Future<void> _load() async {
    try {
      final raw = await _store.read(storeKey).timeout(patience);
      if (raw != null) {
        try {
          logic.load(jsonDecode(raw));
        } catch (_) {
          // Ilegible: se aparta por si se puede recuperar y se empieza otro.
          await _store.write('$storeKey.roto', raw).timeout(patience);
        }
      }
      _loaded = true;
    } catch (_) {
      // El almacén no responde: se reintenta en el siguiente latido.
    }
  }

  void _handle(AppEvent e) {
    final now = _ctx.now();
    final world = _ctx.blackboard.latest<WorldSnapshot>();
    var changed = false;
    switch (e) {
      case RegisterForecast():
        changed = logic.register(e);
      case ResolveForecast():
        changed = logic.resolve(e.id, e.happened, now, evidence: e.happened == null ? null : 'Lo dijiste tú.');
      case WorldSnapshot():
        changed = logic.onWorld(e);
        if (!e.fromCache) _emit(Emitters.fixed(now, e, logic.hasOpen, east: _eastAlive));
      case SituationBoard():
        _emit(Emitters.situations(e, now, world, logic.hasOpen));
      case ThreatBoard():
        _emit(Emitters.threats(e, now, world, logic.hasOpen));
      case EastFlankBoard():
        changed = logic.onEast(e);
      case SourceHealthReport():
        _onHealth(e, now);
      case WarningBoard():
        _emit(Emitters.views(e, now, logic.of));
      case PersonalState():
        _emit(Emitters.foresight(e, now, logic.of));
      default:
    }
    if (logic.settle(now) || changed) _publish();
  }

  /// El flanco este «se ve» si al menos la mitad de sus fuentes ha respondido
  /// en dos días.
  void _onHealth(SourceHealthReport r, DateTime now) {
    final east = [
      for (final e in r.health.entries)
        if (e.key.startsWith('east')) e.value,
    ];
    final ok = east.where((h) => h.lastOk != null && now.difference(h.lastOk!) <= const Duration(hours: 48)).length;
    _eastAlive = east.isNotEmpty && ok * 2 >= east.length;
    if (_eastAlive) logic.saw('east', now);
  }

  /// Por el bus, para que cualquiera pueda verlos; el libro los recoge igual.
  void _emit(List<RegisterForecast> list) => list.forEach(_ctx.bus.publish);

  void _beat() {
    if (!_loaded) {
      _tail = _tail.then((_) async {
        await _load();
        if (_loaded) _publish();
      });
      return;
    }
    if (logic.settle(_ctx.now())) {
      _publish();
    } else {
      _save();
    }
  }

  void _publish() {
    final book = ForecastBook(source: id, at: _ctx.now(), all: logic.all);
    final scored = <String, int>{};
    for (final f in book.scored) {
      scored[f.refClass] = (scored[f.refClass] ?? 0) + 1;
    }
    BaseRates.scored = scored;
    _ctx.bus.publish(book);
    _save();
  }

  void _save() {
    if (!_loaded) return;
    _tail = _tail.then((_) async {
      final json = jsonEncode(logic.toJson());
      if (json == _last) return;
      try {
        await _store.write(storeKey, json).timeout(patience);
        _last = json;
      } catch (_) {
        // Se reintenta en el siguiente latido.
      }
    });
  }

  /// Espera a que lo pendiente esté guardado (pruebas y cierre).
  Future<void> get idle => _tail;

  @override
  Future<void> stop() async {
    _timer?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    if (_loaded) _save();
    await _tail;
  }
}
