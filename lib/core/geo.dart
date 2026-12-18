import 'dart:math';

/// Punto en la Tierra (grados WGS84).
class GeoPoint {
  const GeoPoint(this.lat, this.lon);
  final double lat;
  final double lon;

  @override
  bool operator ==(Object other) => other is GeoPoint && other.lat == lat && other.lon == lon;
  @override
  int get hashCode => Object.hash(lat, lon);
  @override
  String toString() => '${lat.toStringAsFixed(5)}, ${lon.toStringAsFixed(5)}';
}

abstract final class Geo {
  static const earthRadiusM = 6371008.8;

  /// Ritmo a pie en monte para estimar tiempos (km/h) y cuánto se alarga el
  /// camino real frente a la línea recta.
  static const walkKmh = 4.0;
  static const pathFactor = 1.3;

  static double _rad(double d) => d * pi / 180;

  /// Distancia en metros (haversine). Error < 0,5 %: de sobra para andar.
  static double distanceM(GeoPoint a, GeoPoint b) {
    final dLat = _rad(b.lat - a.lat);
    final dLon = _rad(b.lon - a.lon);
    final h = pow(sin(dLat / 2), 2) + cos(_rad(a.lat)) * cos(_rad(b.lat)) * pow(sin(dLon / 2), 2);
    return 2 * earthRadiusM * asin(min(1.0, sqrt(h)));
  }

  /// Rumbo inicial de [a] a [b] en grados (0 = norte, 90 = este).
  static double bearingDeg(GeoPoint a, GeoPoint b) {
    final y = sin(_rad(b.lon - a.lon)) * cos(_rad(b.lat));
    final x = cos(_rad(a.lat)) * sin(_rad(b.lat)) - sin(_rad(a.lat)) * cos(_rad(b.lat)) * cos(_rad(b.lon - a.lon));
    return (atan2(y, x) * 180 / pi + 360) % 360;
  }

  /// Punto a [distanceM] metros de [from] en el rumbo [bearingDeg] (gran círculo).
  static GeoPoint destination(GeoPoint from, double distanceM, double bearingDeg) {
    final d = distanceM / earthRadiusM;
    final b = _rad(bearingDeg);
    final la1 = _rad(from.lat), lo1 = _rad(from.lon);
    final la2 = asin(sin(la1) * cos(d) + cos(la1) * sin(d) * cos(b));
    final lo2 = lo1 + atan2(sin(b) * sin(d) * cos(la1), cos(d) - sin(la1) * sin(la2));
    return GeoPoint(la2 * 180 / pi, ((lo2 * 180 / pi) + 540) % 360 - 180);
  }

  /// "N", "NE", "E"… (8 rumbos).
  static String compass(double deg) => const ['N', 'NE', 'E', 'SE', 'S', 'SO', 'O', 'NO'][((deg + 22.5) % 360) ~/ 45];

  /// Giro con signo de [fromDeg] a [toDeg], en -180..180 (positivo = a la derecha).
  static double turnDeg(double fromDeg, double toDeg) => ((toDeg - fromDeg) % 360 + 540) % 360 - 180;
  /// "850 m" / "2,4 km".
  static String formatDistance(double m) =>
      m < 1000 ? '${(m / 10).round() * 10} m' : '${(m / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';

  /// "a 850 m al NE de ti" / "a tu lado": dónde está [to] visto desde [from].
  static String relative(GeoPoint from, GeoPoint to) {
    final d = distanceM(from, to);
    if (d < 15) return 'a tu lado';
    return 'a ${formatDistance(d)} al ${compass(bearingDeg(from, to))} de ti';
  }

  /// Minutos andando hasta un punto a [distanceM] en línea recta.
  static int walkMinutes(double distanceM) => (distanceM * pathFactor / (walkKmh * 1000 / 60)).round();

  /// Web Mercator normalizado: x e y en 0..1 (y = 0 arriba, en el norte).
  static const maxLat = 85.05112878;
  static (double, double) toMercator(GeoPoint p) {
    final lat = p.lat.clamp(-maxLat, maxLat);
    final s = sin(_rad(lat));
    return ((p.lon + 180) / 360, 0.5 - log((1 + s) / (1 - s)) / (4 * pi));
  }

  static GeoPoint fromMercator(double x, double y) {
    final lat = atan(_sinh(pi * (1 - 2 * y))) * 180 / pi;
    return GeoPoint(lat, x * 360 - 180);
  }

  static double _sinh(double v) => (exp(v) - exp(-v)) / 2;

  /// Metros por unidad de Mercator a una latitud dada.
  static double metersPerUnit(double lat) => 2 * pi * earthRadiusM * cos(_rad(lat));
}
