import 'dart:async';

import 'package:battery_plus/battery_plus.dart';

import '../../core/events.dart';
import '../../core/module.dart';
import 'battery_forecaster.dart';

/// Lectura de batería inyectable (real o simulada en tests).
abstract class BatteryReader {
  Future<({int level, bool charging})> read();
}

class _PlatformBattery implements BatteryReader {
  final _battery = Battery();
  @override
  Future<({int level, bool charging})> read() async {
    final level = await _battery.batteryLevel;
    final state = await _battery.batteryState;
    return (level: level, charging: state == BatteryState.charging || state == BatteryState.full);
  }
}

/// Batería → previsión de autonomía. El núcleo usa [BatteryStatus] para
/// pasar a modo ahorro automáticamente.
class EnergyModule implements SurvivalModule {
  EnergyModule({BatteryReader? reader}) : _reader = reader ?? _PlatformBattery();

  final BatteryReader _reader;
  final _forecaster = BatteryForecaster();
  Timer? _timer;
  ModuleContext? _ctx;

  @override
  String get id => 'energy';
  @override
  String get name => 'Energía';
  @override
  String get description => 'Previsión de batería y ahorro automático.';
  @override
  EnergyCost get energyCost => EnergyCost.low;

  @override
  Future<Availability> checkAvailability() async {
    try {
      await _reader.read();
      return const Availability.ok();
    } catch (_) {
      return const Availability.unavailable('No se puede leer la batería.');
    }
  }

  @override
  Future<void> start(ModuleContext ctx) async {
    _ctx = ctx;
    await tick();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => tick());
  }

  /// Público para tests.
  Future<void> tick() async {
    final ctx = _ctx;
    if (ctx == null) return;
    final b = await _reader.read();
    final now = ctx.now();
    _forecaster.add(now, b.level, charging: b.charging);
    ctx.bus.publish(BatteryStatus(source: id, at: now, level: b.level, charging: b.charging));
    final f = _forecaster.forecast();
    if (f != null) {
      ctx.bus.publish(
        BatteryForecast(
          source: id,
          at: now,
          level: b.level,
          percentPerHour: f.percentPerHour,
          minutesToEmpty: f.minutesToEmpty,
        ),
      );
    }
  }

  @override
  Future<void> stop() async {
    _timer?.cancel();
    _ctx = null;
  }
}
