import 'dart:async';

import 'package:sensors_plus/sensors_plus.dart';

import '../../core/events.dart';
import '../../core/module.dart';
import 'pressure_analyzer.dart';

/// Fuente de presión inyectable (real o simulada en tests).
typedef PressureStream = Stream<double> Function(Duration samplingPeriod);

Stream<double> _sensorPressure(Duration p) => barometerEventStream(samplingPeriod: p).map((e) => e.pressure);

/// Barómetro → tendencia de presión → base de la alerta de tormenta.
class EnvironmentModule implements SurvivalModule {
  EnvironmentModule({PressureStream? pressure}) : _pressure = pressure ?? _sensorPressure;

  final PressureStream _pressure;
  final _analyzer = PressureAnalyzer();
  StreamSubscription<double>? _sub;
  Timer? _timer;
  ModuleContext? _ctx;

  @override
  String get id => 'environment';
  @override
  String get name => 'Entorno';
  @override
  String get description => 'Barómetro: anticipa tormentas por la caída de presión.';
  @override
  EnergyCost get energyCost => EnergyCost.low;

  @override
  Future<Availability> checkAvailability() async {
    try {
      await _pressure(const Duration(seconds: 1)).first.timeout(const Duration(seconds: 4));
      return const Availability.ok();
    } catch (_) {
      return const Availability.unavailable('Este móvil no tiene barómetro.');
    }
  }

  @override
  Future<void> start(ModuleContext ctx) async {
    _ctx = ctx;
    _sub = _pressure(const Duration(seconds: 5)).listen((hPa) {
      final now = ctx.now();
      _analyzer.add(now, hPa);
      ctx.bus.publish(PressureSample(source: id, at: now, hPa: hPa));
    });
    ctx.energyMode.addListener(_reschedule);
    _reschedule();
  }

  /// Patrulla: tendencia cada minuto. Ahorro: cada 5 minutos.
  void _reschedule() {
    final ctx = _ctx;
    if (ctx == null) return;
    _timer?.cancel();
    final every = ctx.energyMode.value == EnergyMode.patrol ? const Duration(minutes: 1) : const Duration(minutes: 5);
    _timer = Timer.periodic(every, (_) => _emitTrend());
  }

  void _emitTrend() {
    final ctx = _ctx;
    final t = _analyzer.trend();
    if (ctx == null || t == null) return;
    ctx.bus.publish(
      PressureTrend(
        source: id,
        at: ctx.now(),
        currentHPa: t.current,
        changePer3h: t.changePer3h,
        windowMinutes: t.windowMinutes,
      ),
    );
  }

  @override
  Future<void> stop() async {
    _ctx?.energyMode.removeListener(_reschedule);
    _timer?.cancel();
    await _sub?.cancel();
    _ctx = null;
  }
}
