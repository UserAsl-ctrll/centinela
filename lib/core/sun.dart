import 'dart:math';

import 'geo.dart';

/// Salida y puesta del sol y crepúsculo civil, calculados en el móvil sin
/// internet (algoritmo de la NOAA, error de 1–2 minutos).
///
/// - **Puesta del sol:** el disco desaparece (−0,833° con la refracción).
/// - **Fin del crepúsculo civil:** el sol a −6°. A partir de ahí no se ve
///   el suelo sin linterna: es la hora límite para andar por el monte.
///
/// Todas las horas van en UTC; para mostrarlas, `.toLocal()`.
class SunTimes {
  const SunTimes({
    required this.dawn,
    required this.sunrise,
    required this.sunset,
    required this.dusk,
    required this.alwaysLight,
    required this.alwaysDark,
  });

  /// Inicio del crepúsculo civil (ya se ve sin linterna).
  final DateTime? dawn;
  final DateTime? sunrise;
  final DateTime? sunset;

  /// Fin del crepúsculo civil (ya no se ve sin linterna).
  final DateTime? dusk;

  /// Sol de medianoche: no se pone en todo el día.
  final bool alwaysLight;

  /// Noche polar: no hay ni crepúsculo civil.
  final bool alwaysDark;

  static const _riseSetZenith = 90.833;
  static const _civilZenith = 96.0;

  /// Horas del día (calendario de [day]) en el punto [p].
  static SunTimes on(GeoPoint p, DateTime day) {
    final date = DateTime.utc(day.year, day.month, day.day);
    final s = _Solar(date, p.lon);
    double? hourAngle(double zenith) {
      final lat = _rad(p.lat), decl = s.declination;
      final c = (cos(_rad(zenith)) - sin(lat) * sin(decl)) / (cos(lat) * cos(decl));
      if (c > 1 || c < -1) return null; // ese día el sol no cruza esa altura
      return _deg(acos(c));
    }

    DateTime at(double minutes) => date.add(Duration(seconds: (minutes * 60).round()));
    final rise = hourAngle(_riseSetZenith), civil = hourAngle(_civilZenith);
    // Si no cruza el horizonte: ¿está siempre por encima o siempre por debajo?
    final noonElevation = 90 - (p.lat - _deg(s.declination)).abs();
    return SunTimes(
      dawn: civil == null ? null : at(s.noonMinutes - 4 * civil),
      sunrise: rise == null ? null : at(s.noonMinutes - 4 * rise),
      sunset: rise == null ? null : at(s.noonMinutes + 4 * rise),
      dusk: civil == null ? null : at(s.noonMinutes + 4 * civil),
      alwaysLight: rise == null && noonElevation > 0,
      alwaysDark: civil == null && noonElevation < 0,
    );
  }

  /// ¿Hay luz para andar (entre el alba y el fin del crepúsculo civil)?
  bool isLight(DateTime t) {
    if (alwaysLight || (dawn == null && dusk == null && !alwaysDark)) return true;
    if (alwaysDark) return false;
    return !t.isBefore(dawn!) && t.isBefore(dusk!);
  }

  static double _rad(double d) => d * pi / 180;
  static double _deg(double r) => r * 180 / pi;
}

/// Posición del sol al mediodía solar de una fecha (NOAA, simplificado).
class _Solar {
  _Solar(DateTime dateUtc, double lon) {
    // Día juliano del mediodía solar aproximado en esa longitud.
    final jd = dateUtc.millisecondsSinceEpoch / 86400000 + 2440587.5 + 0.5 - lon / 360;
    final t = (jd - 2451545) / 36525;
    final l0 = (280.46646 + t * (36000.76983 + t * 0.0003032)) % 360;
    final m = 357.52911 + t * (35999.05029 - 0.0001537 * t);
    final e = 0.016708634 - t * (0.000042037 + 0.0000001267 * t);
    final mr = SunTimes._rad(m);
    final c =
        sin(mr) * (1.914602 - t * (0.004817 + 0.000014 * t)) +
        sin(2 * mr) * (0.019993 - 0.000101 * t) +
        sin(3 * mr) * 0.000289;
    final omega = SunTimes._rad(125.04 - 1934.136 * t);
    final lambda = SunTimes._rad(l0 + c - 0.00569 - 0.00478 * sin(omega));
    final eps0 = 23 + (26 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60) / 60;
    final eps = SunTimes._rad(eps0 + 0.00256 * cos(omega));
    declination = asin(sin(eps) * sin(lambda));
    final y = pow(tan(eps / 2), 2).toDouble();
    final l0r = SunTimes._rad(l0);
    final eqTime =
        4 *
        SunTimes._deg(
          y * sin(2 * l0r) -
              2 * e * sin(mr) +
              4 * e * y * sin(mr) * cos(2 * l0r) -
              0.5 * y * y * sin(4 * l0r) -
              1.25 * e * e * sin(2 * mr),
        );
    noonMinutes = 720 - 4 * lon - eqTime;
  }

  /// Radianes.
  late final double declination;

  /// Mediodía solar en minutos desde las 0:00 UTC.
  late final double noonMinutes;
}
