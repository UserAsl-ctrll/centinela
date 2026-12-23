import 'dart:async';

import 'package:flutter/foundation.dart';

import 'blackboard.dart';
import 'event_bus.dart';
import 'events.dart';
import 'module.dart';

enum ModuleState { idle, running, unavailable, error }

class ModuleStatus {
  const ModuleStatus(this.state, [this.message]);
  final ModuleState state;
  final String? message;
}

/// Arranca, para y supervisa los módulos. Un módulo que falla o no tiene
/// hardware se marca y el resto sigue funcionando.
class ModuleHost {
  ModuleHost({
    required this.modules,
    EventBus? bus,
    DateTime Function()? clock,
    this.startPatience = const Duration(seconds: 12),
  }) : bus = bus ?? EventBus(),
      _clock = clock ?? DateTime.now {
    blackboard = Blackboard(this.bus);
    _autoSaverSub = this.bus.on<BatteryStatus>().listen((b) {
      _applyEnergyPolicy(b);
      unawaited(retryFailed());
    });
  }

  final List<SurvivalModule> modules;
  final EventBus bus;

  /// Lo que se espera a un módulo antes de pasar al siguiente. El que tarda
  /// más (un permiso sin contestar, un almacén que no responde) sigue
  /// arrancando por detrás, pero ya no frena a los demás: antes, uno colgado
  /// dejaba sin arrancar el Mundo, la IA y el segundo plano.
  final Duration startPatience;
  final DateTime Function() _clock;
  late final Blackboard blackboard;

  final energyMode = ValueNotifier<EnergyMode>(EnergyMode.patrol);
  final status = ValueNotifier<Map<String, ModuleStatus>>({});

  /// Si el usuario elige el modo a mano, la política automática se calla.
  bool _manualMode = false;
  late final StreamSubscription<BatteryStatus> _autoSaverSub;

  static const autoSaverThreshold = 20;

  Future<void>? _starting;

  /// Arranca todo, una sola vez aunque se pida dos: lo pide la pantalla al
  /// abrirse y también `main`, por si Android arrancó la app sin pantalla.
  Future<void> startAll() => _starting ??= _startAll();

  Future<void> _startAll() async {
    for (final m in modules) {
      await _start(m).timeout(
        startPatience,
        onTimeout: () => _set(m.id, const ModuleStatus(ModuleState.idle, 'Arrancando despacio…')),
      );
    }
  }

  Future<void> _start(SurvivalModule m) async {
    _set(m.id, const ModuleStatus(ModuleState.idle, 'Comprobando…'));
    try {
      final a = await m.checkAvailability();
      if (!a.ok) {
        _set(m.id, ModuleStatus(ModuleState.unavailable, a.reason));
        return;
      }
      await m.start(ModuleContext(bus: bus, blackboard: blackboard, energyMode: energyMode, clock: _clock));
      _set(m.id, const ModuleStatus(ModuleState.running));
    } catch (e) {
      _set(m.id, ModuleStatus(ModuleState.error, '$e'));
    }
  }

  Future<void> stopAll() async {
    _starting = null;
    for (final m in modules.reversed) {
      try {
        await m.stop();
      } catch (_) {
        /* un fallo al parar no debe bloquear al resto */
      }
      _set(m.id, const ModuleStatus(ModuleState.idle));
    }
  }

  /// Cada cuánto, como mucho, se vuelve a intentar arrancar un módulo que
  /// falló, y cuántas veces. Va con el latido de la batería (sin temporizador
  /// propio): la app se recupera sola de un fallo pasajero sin reiniciarla.
  static const retryEvery = Duration(minutes: 10);
  static const maxRetries = 6;
  DateTime? _lastRetry;
  final _retries = <String, int>{};
  bool _retrying = false;

  Future<void> retryFailed() async {
    final now = _clock();
    if (_retrying || (_lastRetry != null && now.difference(_lastRetry!) < retryEvery)) return;
    final failed = [
      for (final m in modules)
        if (status.value[m.id]?.state == ModuleState.error && (_retries[m.id] ?? 0) < maxRetries) m,
    ];
    if (failed.isEmpty) return;
    _retrying = true;
    _lastRetry = now;
    try {
      for (final m in failed) {
        _retries[m.id] = (_retries[m.id] ?? 0) + 1;
        try {
          await m.stop();
        } catch (_) {
          /* lo que quedara a medias */
        }
        await _start(m).timeout(startPatience, onTimeout: () {});
      }
    } finally {
      _retrying = false;
    }
  }

  void setEnergyMode(EnergyMode mode, {bool manual = true}) {
    _manualMode = manual;
    if (energyMode.value == mode) return;
    energyMode.value = mode;
    bus.publish(EnergyModeChanged(source: 'core', at: _clock(), mode: mode));
  }

  void _applyEnergyPolicy(BatteryStatus b) {
    if (_manualMode) return;
    final wanted = (!b.charging && b.level <= autoSaverThreshold) ? EnergyMode.saver : EnergyMode.patrol;
    setEnergyMode(wanted, manual: false);
  }

  void _set(String id, ModuleStatus s) => status.value = {...status.value, id: s};

  Future<void> dispose() async {
    await stopAll();
    await _autoSaverSub.cancel();
    blackboard.dispose();
    await bus.dispose();
  }
}
