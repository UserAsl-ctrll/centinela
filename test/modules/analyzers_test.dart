import 'package:centinela/modules/energy/battery_forecaster.dart';
import 'package:centinela/modules/environment/pressure_analyzer.dart';
import 'package:centinela/modules/radar_ble/proximity_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t0 = DateTime(2026, 12, 16, 12);

  group('PressureAnalyzer', () {
    test('sin 30 min de datos no da tendencia', () {
      final a = PressureAnalyzer();
      for (var m = 0; m < 20; m++) {
        a.add(t0.add(Duration(minutes: m)), 1013);
      }
      expect(a.trend(), isNull);
    });

    test('caída de 1,5 hPa/h → −4,5 hPa/3h', () {
      final a = PressureAnalyzer();
      for (var m = 0; m <= 90; m++) {
        a.add(t0.add(Duration(minutes: m)), 1013 - 1.5 * m / 60);
      }
      final t = a.trend()!;
      expect(t.changePer3h, closeTo(-4.5, 0.05));
      expect(t.windowMinutes, greaterThanOrEqualTo(89));
    });

    test('ignora lecturas imposibles', () {
      final a = PressureAnalyzer();
      for (var m = 0; m <= 60; m++) {
        a.add(t0.add(Duration(minutes: m)), m == 30 ? 0 : 1013);
      }
      expect(a.trend()!.changePer3h, closeTo(0, 0.01));
    });
  });

  group('BatteryForecaster', () {
    test('10 %/h, ahora al 45 % → ~4 h hasta el 5 %', () {
      final f = BatteryForecaster();
      for (var m = 0; m <= 30; m++) {
        f.add(t0.add(Duration(minutes: m)), (50 - m / 6).round(), charging: false);
      }
      final r = f.forecast()!;
      expect(r.percentPerHour, closeTo(10, 1));
      expect(r.minutesToEmpty, inInclusiveRange(220, 260));
    });

    test('cargar reinicia la estimación', () {
      final f = BatteryForecaster();
      for (var m = 0; m <= 30; m++) {
        f.add(t0.add(Duration(minutes: m)), 50 - m ~/ 6, charging: false);
      }
      f.add(t0.add(const Duration(minutes: 31)), 45, charging: true);
      expect(f.forecast(), isNull);
    });
  });

  group('ProximityTracker', () {
    test('la distancia crece al bajar el RSSI', () {
      final p = ProximityTracker(salt: 's');
      expect(p.distanceFromRssi(-59), closeTo(1, 0.01));
      expect(p.distanceFromRssi(-84), closeTo(10, 0.1));
    });

    test('detecta acercamiento sostenido y no lo confunde con ruido estable', () {
      final p = ProximityTracker(salt: 's');
      ProximityReading? last;
      for (var s = 0; s <= 30; s += 2) {
        last = p.observe('A', -90 + s, t0.add(Duration(seconds: s))) ?? last;
      }
      expect(last!.approaching, isTrue);

      ProximityReading? still;
      for (var s = 0; s <= 30; s += 2) {
        still = p.observe('B', s.isEven ? -70 : -72, t0.add(Duration(seconds: s))) ?? still;
      }
      expect(still!.approaching, isFalse);
    });

    test('nunca expone el id real y es estable dentro de la sesión', () {
      final p = ProximityTracker(salt: 's');
      final r = p.observe('AA:BB:CC:DD:EE:FF', -60, t0)!;
      expect(r.key, isNot(contains('AA')));
      expect(r.key, p.anonymize('AA:BB:CC:DD:EE:FF'));
      expect(ProximityTracker(salt: 'otra').anonymize('AA:BB:CC:DD:EE:FF'), isNot(r.key));
    });

    test('olvida dispositivos que dejan de verse', () {
      final p = ProximityTracker(salt: 's');
      p.observe('A', -60, t0);
      p.observe('B', -60, t0.add(const Duration(minutes: 2)));
      expect(p.trackedCount, 1);
    });
  });
}
