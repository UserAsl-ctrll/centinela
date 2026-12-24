import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:flutter/services.dart';

import '../../core/events.dart';
import '../../core/geo.dart';
import '../../core/module.dart';
import 'declination.dart';

/// Lectura del sistema: rumbo magnético de la parte de arriba de la pantalla.
typedef RawHeading = ({double magneticDeg, double? accuracyDeg});

/// Sensor detrás de una interfaz pequeña (los tests usan uno falso).
abstract class HeadingSource {
  Future<bool> available();
  Stream<RawHeading> headings();
}

/// Brújula con norte real. Solo enciende el sensor mientras alguien la pide
/// ([CompassWanted]), así no gasta batería con la brújula cerrada.
class CompassModule implements SurvivalModule {
  CompassModule({HeadingSource? source, this.smoothing = 0.3, this.minStepDeg = 1})
    : _source = source ?? PlatformHeadingSource();

  final HeadingSource _source;

  /// Peso de cada lectura nueva (0..1). Más bajo = más estable y más lento.
  final double smoothing;

  /// No se publica un giro menor que esto (ni más de un evento por lectura).
  final double minStepDeg;

  ModuleContext? _ctx;
  final _subs = <StreamSubscription<dynamic>>[];
  StreamSubscription<RawHeading>? _sensor;
  int _wanted = 0;
  GeoPoint? _where;
  double? _sin, _cos;
  HeadingChanged? _last;

  @override
  String get id => 'compass';
  @override
  String get name => 'Brújula';
  @override
  String get description => 'Norte real con el magnetómetro. Solo se enciende mientras se mira.';
  @override
  EnergyCost get energyCost => EnergyCost.low;

  @override
  Future<Availability> checkAvailability() async => await _source.available()
      ? const Availability.ok()
      : const Availability.unavailable('Este móvil no tiene brújula (magnetómetro).');

  @override
  Future<void> start(ModuleContext ctx) async {
    _ctx = ctx;
    _where = ctx.blackboard.latest<LocationFix>()?.point;
    _subs
      ..add(ctx.bus.on<LocationFix>().listen((f) => _where = f.point))
      ..add(
        ctx.bus.on<CompassWanted>().listen((c) {
          _wanted = max(0, _wanted + (c.on ? 1 : -1));
          _apply();
        }),
      );
  }

  void _apply() {
    if (_wanted > 0 && _sensor == null) {
      _sensor = _source.headings().listen(_onRaw, onError: (_) => _off());
    } else if (_wanted == 0) {
      _off();
    }
  }

  void _off() {
    _sensor?.cancel();
    _sensor = null;
    _sin = _cos = null; // al volver, sin arrastrar el rumbo viejo
  }

  void _onRaw(RawHeading r) {
    final ctx = _ctx!;
    // Media sobre el círculo (seno y coseno): 359° y 1° promedian 0°, no 180°.
    final rad = r.magneticDeg * pi / 180;
    final a = _sin == null ? 1.0 : smoothing;
    _sin = (_sin ?? 0) * (1 - a) + sin(rad) * a;
    _cos = (_cos ?? 0) * (1 - a) + cos(rad) * a;
    final magnetic = (atan2(_sin!, _cos!) * 180 / pi + 360) % 360;

    final where = _where;
    final decl = where == null ? 0.0 : declinationDeg(where);
    final deg = (magnetic + decl + 360) % 360;
    final last = _last;
    final now = ctx.now();
    final e = HeadingChanged(
      source: id,
      at: now,
      deg: deg,
      declinationDeg: decl,
      trueNorth: where != null,
      accuracyDeg: r.accuracyDeg,
    );
    // Se publica al girar, al cambiar de estado o, como mínimo, cada segundo
    // (así la interfaz sabe que la lectura sigue viva).
    final same =
        last != null &&
        last.needsCalibration == e.needsCalibration &&
        last.trueNorth == e.trueNorth &&
        Geo.turnDeg(last.deg, deg).abs() < minStepDeg &&
        now.difference(last.at) < const Duration(seconds: 1);
    if (same) return;
    _last = e;
    ctx.bus.publish(e);
  }

  @override
  Future<void> stop() async {
    _off();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    _wanted = 0;
  }
}

/// Android: vector de rotación del sistema (fusiona y calibra sensores).
/// iOS: CLHeading. Código nativo en Compass.kt y CompassPlugin.swift.
class PlatformHeadingSource implements HeadingSource {
  static const _methods = MethodChannel('centinela/compass');
  static const _events = EventChannel('centinela/compass/heading');

  @override
  Future<bool> available() async {
    if (!Platform.isAndroid && !Platform.isIOS) return false;
    try {
      return await _methods.invokeMethod<bool>('available') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Stream<RawHeading> headings() => _events.receiveBroadcastStream().map((raw) {
    final m = raw as Map<Object?, Object?>;
    final acc = (m['a'] as num?)?.toDouble();
    return (magneticDeg: (m['h'] as num).toDouble(), accuracyDeg: acc == null || acc < 0 ? null : acc);
  });
}
