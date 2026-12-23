import 'dart:async';
import 'dart:math';

import 'package:sensors_plus/sensors_plus.dart';

import '../../core/events.dart';
import '../../core/module.dart';
import 'dead_reckoning.dart';

/// Fuente de aceleración (módulo del vector en m/s²). Interfaz para los tests.
abstract class AccelSource {
  Stream<double> magnitudes();
}

class PlatformAccelSource implements AccelSource {
  @override
  Stream<double> magnitudes() =>
      accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).map((e) => sqrt(e.x * e.x + e.y * e.y + e.z * e.z));
}

/// Camino sin GPS: cuando el GPS calla (túnel, edificio, bosque cerrado,
/// interferencias), sigue la posición contando pasos con el acelerómetro y
/// el rumbo de la brújula, desde la última posición buena.
///
/// Solo funciona con la brújula encendida (su pantalla abierta): así no gasta
/// batería el resto del tiempo. Publica [LocationFix] con source `pdr` y una
/// precisión que crece con lo andado, para que la flecha y el camino de vuelta
/// la usen sabiendo que es una estima.
class PdrModule implements SurvivalModule {
  PdrModule({AccelSource? accel}) : _accel = accel ?? PlatformAccelSource();

  final AccelSource _accel;

  @override
  String get id => 'pdr';
  @override
  String get name => 'Camino sin GPS';
  @override
  String get description => 'Sigue tu posición a pasos y brújula cuando el GPS no llega';
  @override
  EnergyCost get energyCost => EnergyCost.medium;

  /// Sin noticias del GPS durante esto, se empieza a estimar.
  static const gpsSilence = Duration(seconds: 30);

  /// Sin rumbo reciente (brújula apagada), no se cuentan pasos.
  static const headingFresh = Duration(seconds: 5);

  final dr = DeadReckoning();
  final _subs = <StreamSubscription<dynamic>>[];
  StreamSubscription<double>? _steps;
  final _detector = StepDetector();
  DateTime? _lastGps;
  ({double deg, DateTime at})? _heading;

  @override
  Future<Availability> checkAvailability() async => const Availability.ok();

  @override
  Future<void> start(ModuleContext ctx) async {
    _subs
      ..add(
        ctx.bus.on<LocationFix>().where((f) => f.source != id).listen((f) {
          _lastGps = f.at;
          dr.anchor(f.point, f.accuracyM);
        }),
      )
      ..add(
        ctx.bus.on<HeadingChanged>().listen((h) {
          _heading = (deg: h.deg, at: ctx.now());
          _ensureSteps(ctx);
        }),
      );
  }

  /// Escucha el acelerómetro solo mientras haya brújula.
  void _ensureSteps(ModuleContext ctx) {
    if (_steps != null) return;
    _steps = _accel.magnitudes().listen((m) {
      final now = ctx.now();
      final h = _heading;
      if (h == null || now.difference(h.at) > headingFresh) {
        // Brújula apagada: se deja de escuchar hasta que vuelva.
        unawaited(_steps?.cancel());
        _steps = null;
        return;
      }
      if (!_detector.add(now, m)) return;
      final gpsQuiet = _lastGps == null || now.difference(_lastGps!) > gpsSilence;
      final p = dr.step(h.deg);
      if (p == null || !gpsQuiet) return;
      ctx.bus.publish(LocationFix(source: id, at: now, point: p, accuracyM: dr.accuracyM));
    });
  }

  @override
  Future<void> stop() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    await _steps?.cancel();
    _steps = null;
  }
}
