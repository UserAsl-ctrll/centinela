import 'dart:async';
import 'dart:math';

import 'package:centinela/core/events.dart';
import 'package:centinela/core/geo.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/sun.dart';
import 'package:centinela/modules/pdr/dead_reckoning.dart';
import 'package:centinela/modules/pdr/pdr_module.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeAccel implements AccelSource {
  final ctrl = StreamController<double>.broadcast(sync: true);
  @override
  Stream<double> magnitudes() => ctrl.stream;
}

/// Andar: la aceleración sube y baja dos veces por segundo.
List<double> walking(Duration d, {int hz = 50}) => [
  for (var i = 0; i < d.inMilliseconds * hz ~/ 1000; i++) 9.81 + 3 * sin(2 * pi * 2 * i / hz),
];

void main() {
  group('pasos', () {
    test('cuenta unos dos pasos por segundo andando y ninguno quieto', () {
      final d = StepDetector();
      var t = DateTime.utc(2026);
      var steps = 0;
      for (final m in walking(const Duration(seconds: 10))) {
        t = t.add(const Duration(milliseconds: 20));
        if (d.add(t, m)) steps++;
      }
      expect(steps, inInclusiveRange(17, 21));
      final still = StepDetector();
      var n = 0;
      for (var i = 0; i < 500; i++) {
        t = t.add(const Duration(milliseconds: 20));
        if (still.add(t, 9.81 + (i.isEven ? 0.05 : -0.05))) n++;
      }
      expect(n, 0);
    });

    test('avanza en el rumbo, el error crece con lo andado y el paso se calibra con el GPS', () {
      const a = GeoPoint(50.85, 4.35);
      final dr = DeadReckoning()..anchor(a, 10);
      for (var i = 0; i < 10; i++) {
        dr.step(90);
      }
      expect(Geo.distanceM(a, dr.position!), closeTo(7.2, 0.05));
      expect(Geo.bearingDeg(a, dr.position!), closeTo(90, 0.5));
      expect(dr.accuracyM, closeTo(10 + 0.08 * 7.2, 1e-6));

      for (var i = 0; i < 90; i++) {
        dr.step(90);
      }
      dr.anchor(Geo.destination(a, 80, 90), 8);
      expect(dr.stepLength, closeTo(0.8, 0.01));
      expect(dr.walkedM, 0);
      dr.anchor(Geo.destination(a, 500, 90), 60);
      expect(Geo.distanceM(dr.position!, Geo.destination(a, 80, 90)), lessThan(0.01), reason: 'un GPS malo no ancla');
    });
  });

  test('geo: un punto a una distancia y rumbo', () {
    final p = Geo.destination(const GeoPoint(0, 0), 1000, 0);
    expect(p.lat, closeTo(0.008993, 1e-5));
    expect(Geo.distanceM(const GeoPoint(0, 0), p), closeTo(1000, 0.1));
  });

  test('el sol: al sur y alto a mediodía de verano en Bruselas; al este al amanecer de equinoccio', () {
    const bxl = GeoPoint(50.85, 4.35);
    final noon = SunPosition.at(bxl, DateTime.utc(2026, 6, 21, 11, 44));
    expect(noon.azimuthDeg, closeTo(180, 3));
    expect(noon.elevationDeg, closeTo(62.6, 1));
    final dawn = SunPosition.at(bxl, DateTime.utc(2026, 3, 20, 6, 0));
    expect(dawn.azimuthDeg, inInclusiveRange(84, 96));
    expect(dawn.elevationDeg, inInclusiveRange(-4, 3));
  });

  test('sin GPS y con brújula, publica posiciones a pasos con su incertidumbre', () async {
    var clock = DateTime.utc(2026, 12, 18, 12);
    final accel = FakeAccel();
    final m = PdrModule(accel: accel);
    final host = ModuleHost(modules: [m], clock: () => clock);
    final fixes = <LocationFix>[];
    host.bus.on<LocationFix>().where((f) => f.source == 'pdr').listen(fixes.add);
    await host.startAll();

    const start = GeoPoint(50.85, 4.35);
    host.bus.publish(LocationFix(source: 'gps', at: clock, point: start, accuracyM: 8));
    void heading() => host.bus.publish(
      HeadingChanged(source: 'compass', at: clock, deg: 0, declinationDeg: 0, trueNorth: true, accuracyDeg: 5),
    );
    heading();
    await pumpEventQueue();

    // GPS reciente: anda, pero no publica estimas.
    var i = 0;
    for (final s in walking(const Duration(seconds: 5))) {
      clock = clock.add(const Duration(milliseconds: 20));
      if (i++ % 50 == 0) heading();
      accel.ctrl.add(s);
    }
    await pumpEventQueue();
    expect(fixes, isEmpty);

    // 40 s sin GPS: ahora sí.
    clock = clock.add(const Duration(seconds: 40));
    heading();
    await pumpEventQueue();
    for (final s in walking(const Duration(seconds: 5))) {
      clock = clock.add(const Duration(milliseconds: 20));
      if (i++ % 50 == 0) heading();
      accel.ctrl.add(s);
    }
    await pumpEventQueue();
    expect(fixes, isNotEmpty);
    final last = fixes.last;
    expect(last.point.lat, greaterThan(start.lat), reason: 'rumbo norte');
    expect(last.accuracyM, greaterThan(8));
    await host.dispose();
  });
}
