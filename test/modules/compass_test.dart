import 'dart:async';

import 'package:centinela/core/events.dart';
import 'package:centinela/core/geo.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/modules/compass/compass_module.dart';
import 'package:centinela/modules/compass/declination.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeSensor implements HeadingSource {
  StreamController<RawHeading>? ctl;
  int opened = 0;

  bool get listening => ctl?.hasListener ?? false;

  @override
  Future<bool> available() async => true;

  @override
  Stream<RawHeading> headings() {
    opened++;
    ctl = StreamController<RawHeading>();
    return ctl!.stream;
  }

  void read(double deg, [double? acc]) => ctl!.add((magneticDeg: deg, accuracyDeg: acc));
}

void main() {
  group('Declinación (WMM 2025)', () {
    test('coincide con el modelo en sitios conocidos', () {
      // Valores de pygeomag para 2027.5.
      expect(declinationDeg(const GeoPoint(40.4, -3.7)), closeTo(0.76, 0.2)); // Madrid
      expect(declinationDeg(const GeoPoint(-33.9, 151.2)), closeTo(12.85, 0.3)); // Sídney
      expect(declinationDeg(const GeoPoint(45, -100)), closeTo(4.78, 0.3)); // Dakota
      expect(declinationDeg(const GeoPoint(61.2, -149.9)), closeTo(13.78, 0.5)); // Anchorage
    });

    test('continua al cruzar el antimeridiano y sin NaN en los polos', () {
      final a = declinationDeg(const GeoPoint(-17, 179.9));
      final b = declinationDeg(const GeoPoint(-17, -179.9));
      expect((a - b).abs(), lessThan(0.5));
      for (final lat in [-90.0, 90.0, 89.9, -89.9]) {
        for (final lon in [-180.0, 0.0, 179.99]) {
          expect(declinationDeg(GeoPoint(lat, lon)).isFinite, isTrue);
        }
      }
    });
  });

  test('turnDeg: giro más corto con signo', () {
    expect(Geo.turnDeg(350, 10), 20);
    expect(Geo.turnDeg(10, 350), -20);
    expect(Geo.turnDeg(0, 180).abs(), 180);
    expect(Geo.turnDeg(90, 90), 0);
  });

  group('CompassModule', () {
    late _FakeSensor sensor;
    late ModuleHost host;

    setUp(() async {
      sensor = _FakeSensor();
      host = ModuleHost(modules: [CompassModule(source: sensor, smoothing: 1)]);
      await host.startAll();
    });

    tearDown(() => host.dispose());

    void want(bool on) => host.bus.publish(CompassWanted(source: 'ui', at: DateTime.now(), on: on));

    test('el sensor solo se enciende mientras alguien lo pide', () async {
      await pumpEventQueue();
      expect(sensor.opened, 0);
      want(true);
      want(true); // dos pantallas
      await pumpEventQueue();
      expect(sensor.opened, 1);
      expect(sensor.listening, isTrue);
      want(false);
      await pumpEventQueue();
      expect(sensor.listening, isTrue, reason: 'aún la pide otra');
      want(false);
      await pumpEventQueue();
      expect(sensor.listening, isFalse);
      want(false); // soltar de más no deja la cuenta en negativo
      want(true);
      await pumpEventQueue();
      expect(sensor.listening, isTrue);
    });

    test('sin GPS da norte magnético; con GPS corrige la declinación', () async {
      want(true);
      await pumpEventQueue();
      sensor.read(100);
      await pumpEventQueue();
      var h = host.blackboard.latest<HeadingChanged>()!;
      expect(h.trueNorth, isFalse);
      expect(h.deg, closeTo(100, 1e-9));

      const sydney = GeoPoint(-33.9, 151.2);
      host.bus.publish(LocationFix(source: 'gps', at: DateTime.now(), point: sydney, accuracyM: 5));
      sensor.read(100);
      await pumpEventQueue();
      h = host.blackboard.latest<HeadingChanged>()!;
      expect(h.trueNorth, isTrue);
      expect(h.declinationDeg, closeTo(12.8, 0.5));
      expect(h.deg, closeTo(100 + h.declinationDeg, 1e-9));
    });

    test('avisa de calibrar con más de 25° de error', () async {
      want(true);
      await pumpEventQueue();
      sensor.read(10, 90);
      await pumpEventQueue();
      expect(host.blackboard.latest<HeadingChanged>()!.needsCalibration, isTrue);
      sensor.read(10, 8);
      await pumpEventQueue();
      expect(host.blackboard.latest<HeadingChanged>()!.needsCalibration, isFalse);
    });

    test('no publica giros menores de 1°', () async {
      want(true);
      await pumpEventQueue();
      var n = 0;
      final sub = host.bus.on<HeadingChanged>().listen((_) => n++);
      for (final d in [50.0, 50.3, 50.6, 50.9, 52.0]) {
        sensor.read(d);
      }
      await pumpEventQueue();
      await sub.cancel();
      expect(n, 2); // 50 y 52
    });
  });

  test('suaviza sobre el círculo: 359° y 1° dan 0°, no 180°', () async {
    final sensor = _FakeSensor();
    final host = ModuleHost(modules: [CompassModule(source: sensor, smoothing: 0.5, minStepDeg: 0)]);
    await host.startAll();
    host.bus.publish(CompassWanted(source: 'ui', at: DateTime.now(), on: true));
    await pumpEventQueue();
    sensor.read(359);
    sensor.read(1);
    await pumpEventQueue();
    final deg = host.blackboard.latest<HeadingChanged>()!.deg;
    expect(Geo.turnDeg(0, deg).abs(), lessThan(1));
    await host.dispose();
  });

  test('sin magnetómetro el módulo queda no disponible', () async {
    final m = CompassModule(source: _NoSensor());
    expect((await m.checkAvailability()).ok, isFalse);
  });
}

class _NoSensor implements HeadingSource {
  @override
  Future<bool> available() async => false;
  @override
  Stream<RawHeading> headings() => const Stream.empty();
}
