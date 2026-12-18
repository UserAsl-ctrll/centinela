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


/// Dónde está el sol ahora: para orientarse sin brújula (o para comprobarla).
class SunPosition {
  const SunPosition({required this.azimuthDeg, required this.elevationDeg});

  /// 0 = norte, 90 = este (norte geográfico).
  final double azimuthDeg;

  /// Altura sobre el horizonte; negativa = de noche.
  final double elevationDeg;

  /// Posición del sol en [p] a la hora [t] (algoritmo de la NOAA, ~0,5°).
  static SunPosition at(GeoPoint p, DateTime t) {
    final u = t.toUtc();
    double rad(double d) => d * pi / 180;
    double deg(double r) => r * 180 / pi;
    final jd = u.millisecondsSinceEpoch / 86400000.0 + 2440587.5;
    final jc = (jd - 2451545) / 36525;
    final l0 = (280.46646 + jc * (36000.76983 + jc * 0.0003032)) % 360;
    final m = 357.52911 + jc * (35999.05029 - 0.0001537 * jc);
    final e = 0.016708634 - jc * (0.000042037 + 0.0000001267 * jc);
    final c = sin(rad(m)) * (1.914602 - jc * (0.004817 + 0.000014 * jc)) +
        sin(rad(2 * m)) * (0.019993 - 0.000101 * jc) +
        sin(rad(3 * m)) * 0.000289;
    final trueLong = l0 + c;
    final omega = 125.04 - 1934.136 * jc;
    final lambda = trueLong - 0.00569 - 0.00478 * sin(rad(omega));
    final eps0 = 23 + (26 + (21.448 - jc * (46.815 + jc * (0.00059 - jc * 0.001813))) / 60) / 60;
    final eps = eps0 + 0.00256 * cos(rad(omega));
    final decl = deg(asin(sin(rad(eps)) * sin(rad(lambda))));
    final y = pow(tan(rad(eps / 2)), 2).toDouble();
    final eqTime = 4 *
        deg(y * sin(2 * rad(l0)) -
            2 * e * sin(rad(m)) +
            4 * e * y * sin(rad(m)) * cos(2 * rad(l0)) -
            0.5 * y * y * sin(4 * rad(l0)) -
            1.25 * e * e * sin(2 * rad(m)));
    final minutes = u.hour * 60 + u.minute + u.second / 60;
    var tst = (minutes + eqTime + 4 * p.lon) % 1440;
    if (tst < 0) tst += 1440;
    var ha = tst / 4 - 180;
    if (ha < -180) ha += 360;
    final cosZen = sin(rad(p.lat)) * sin(rad(decl)) + cos(rad(p.lat)) * cos(rad(decl)) * cos(rad(ha));
    final zen = deg(acos(cosZen.clamp(-1.0, 1.0)));
    final az = (deg(atan2(sin(rad(ha)), cos(rad(ha)) * sin(rad(p.lat)) - tan(rad(decl)) * cos(rad(p.lat)))) + 180) % 360;
    return SunPosition(azimuthDeg: az, elevationDeg: 90 - zen);
  }
}
