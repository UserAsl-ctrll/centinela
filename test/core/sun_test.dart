import 'package:centinela/core/geo.dart';
import 'package:centinela/core/sun.dart';
import 'package:flutter_test/flutter_test.dart';

/// Diferencia en minutos con la hora de referencia (UTC, tablas de la NOAA).
double _off(DateTime? got, DateTime want) => got!.difference(want).inSeconds.abs() / 60;

void main() {
  const madrid = GeoPoint(40.4168, -3.7038);

  test('Madrid, solsticio de verano', () {
    final s = SunTimes.on(madrid, DateTime(2026, 6, 21));
    expect(_off(s.sunrise, DateTime.utc(2026, 6, 21, 4, 44)), lessThan(3));
    expect(_off(s.sunset, DateTime.utc(2026, 6, 21, 19, 48)), lessThan(3));
    expect(_off(s.dusk, DateTime.utc(2026, 6, 21, 20, 20)), lessThan(3));
  });

  test('Madrid, solsticio de invierno', () {
    final s = SunTimes.on(madrid, DateTime(2026, 12, 21));
    expect(_off(s.sunrise, DateTime.utc(2026, 12, 21, 7, 33)), lessThan(3));
    expect(_off(s.sunset, DateTime.utc(2026, 12, 21, 16, 51)), lessThan(3));
    // El crepúsculo civil dura ~30 min a esta latitud.
    expect(s.dusk!.difference(s.sunset!).inMinutes, inInclusiveRange(27, 33));
    expect(s.isLight(DateTime.utc(2026, 12, 21, 12)), isTrue);
    expect(s.isLight(DateTime.utc(2026, 12, 21, 18)), isFalse);
  });

  test('Sierra Nevada (Andalucía), otoño', () {
    final s = SunTimes.on(const GeoPoint(37.05, -3.31), DateTime(2026, 10, 15));
    expect(_off(s.sunset, DateTime.utc(2026, 10, 15, 17, 34)), lessThan(3));
  });

  test('ártico: sol de medianoche y noche polar', () {
    const tromso = GeoPoint(69.65, 18.96);
    final summer = SunTimes.on(tromso, DateTime(2026, 6, 21));
    expect(summer.alwaysLight, isTrue);
    expect(summer.sunset, isNull);
    expect(summer.isLight(DateTime.utc(2026, 6, 21, 23)), isTrue);

    // En invierno no sale el sol, pero hay unas horas de crepúsculo.
    final winter = SunTimes.on(tromso, DateTime(2026, 12, 21));
    expect(winter.sunrise, isNull);
    expect(winter.alwaysDark, isFalse);
    expect(winter.dawn, isNotNull);
    expect(winter.isLight(DateTime.utc(2026, 12, 21, 11)), isTrue);
    expect(winter.isLight(DateTime.utc(2026, 12, 21, 20)), isFalse);

    // Más al norte, ni crepúsculo: noche polar.
    final svalbard = SunTimes.on(const GeoPoint(78.22, 15.65), DateTime(2026, 12, 21));
    expect(svalbard.alwaysDark, isTrue);
    expect(svalbard.isLight(DateTime.utc(2026, 12, 21, 12)), isFalse);
  });
}
