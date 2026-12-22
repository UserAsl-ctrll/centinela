import 'dart:math';

import 'geo.dart';

/// Coordenadas para leer en voz alta y para escribir a mano: grados decimales,
/// grados-minutos-segundos y UTM (la que usan los mapas topográficos, el 112 y
/// los equipos de rescate en España). Todo sin red, con el elipsoide WGS84.
abstract final class Coords {
  static const _a = 6378137.0;
  static const _f = 1 / 298.257223563;
  static const _k0 = 0.9996;
  static final _e2 = _f * (2 - _f);
  static final _ep2 = _e2 / (1 - _e2);
  static const _bands = 'CDEFGHJKLMNPQRSTUVWXX';

  /// "36.81234, -2.12345"
  static String decimal(GeoPoint p) => '${p.lat.toStringAsFixed(5)}, ${p.lon.toStringAsFixed(5)}';

  /// 36°48′44″ N  2°07′24″ O
  static String dms(GeoPoint p) =>
      '${_dms(p.lat.abs())} ${p.lat >= 0 ? 'N' : 'S'}  '
      '${_dms(p.lon.abs())} ${p.lon >= 0 ? 'E' : 'O'}';

  static String _dms(double v) {
    var d = v.floor();
    var m = ((v - d) * 60).floor();
    var s = ((v - d - m / 60) * 3600).round();
    if (s == 60) {
      s = 0;
      m++;
    }
    if (m == 60) {
      m = 0;
      d++;
    }
    return '$d°${m.toString().padLeft(2, '0')}′${s.toString().padLeft(2, '0')}″';
  }

  /// Zona UTM, con las excepciones de Noruega y Svalbard.
  static int zoneOf(GeoPoint p) {
    final lat = p.lat, lon = p.lon;
    if (lat >= 56 && lat < 64 && lon >= 3 && lon < 12) return 32;
    if (lat >= 72 && lat < 84) {
      if (lon >= 0 && lon < 9) return 31;
      if (lon >= 9 && lon < 21) return 33;
      if (lon >= 21 && lon < 33) return 35;
      if (lon >= 33 && lon < 42) return 37;
    }
    return ((lon + 180) / 6).floor().clamp(0, 59) + 1;
  }

  /// UTM: zona, banda, este y norte en metros. Null fuera de 80° S–84° N.
  static ({int zone, String band, int easting, int northing})? utm(GeoPoint p) {
    final u = _utm(p);
    return u == null ? null : (zone: u.zone, band: u.band, easting: u.x.round(), northing: u.y.round());
  }

  /// Este y norte en metros dentro de [zone], aunque el punto caiga en la de al
  /// lado (para dibujar la cuadrícula de una zona hasta el borde de la vista).
  static (double, double)? utmIn(GeoPoint p, int zone) {
    final u = _utm(p, zone: zone);
    return u == null ? null : (u.x, u.y);
  }

  static ({int zone, String band, double x, double y})? _utm(GeoPoint p, {int? zone}) {
    if (p.lat < -80 || p.lat > 84) return null;
    zone ??= zoneOf(p);
    final lon0 = _rad((zone - 1) * 6 - 180 + 3.0);
    final phi = _rad(p.lat);
    final n = _a / sqrt(1 - _e2 * pow(sin(phi), 2));
    final t = pow(tan(phi), 2).toDouble();
    final c = _ep2 * pow(cos(phi), 2);
    final a = cos(phi) * (_rad(p.lon) - lon0);
    final e4 = _e2 * _e2, e6 = e4 * _e2;
    final m =
        _a *
        ((1 - _e2 / 4 - 3 * e4 / 64 - 5 * e6 / 256) * phi -
            (3 * _e2 / 8 + 3 * e4 / 32 + 45 * e6 / 1024) * sin(2 * phi) +
            (15 * e4 / 256 + 45 * e6 / 1024) * sin(4 * phi) -
            (35 * e6 / 3072) * sin(6 * phi));
    final x =
        _k0 * n * (a + (1 - t + c) * pow(a, 3) / 6 + (5 - 18 * t + t * t + 72 * c - 58 * _ep2) * pow(a, 5) / 120) +
        500000;
    var y =
        _k0 *
        (m +
            n *
                tan(phi) *
                (a * a / 2 +
                    (5 - t + 9 * c + 4 * c * c) * pow(a, 4) / 24 +
                    (61 - 58 * t + t * t + 600 * c - 330 * _ep2) * pow(a, 6) / 720));
    if (p.lat < 0) y += 10000000;
    final band = _bands[((p.lat + 80) / 8).floor().clamp(0, 20)];
    return (zone: zone, band: band, x: x, y: y);
  }

  /// "30S 584123 4074456"
  static String utmText(GeoPoint p) {
    final u = utm(p);
    return u == null ? '—' : '${u.zone}${u.band} ${u.easting} ${u.northing}';
  }

  static const _mgrsRows = 'ABCDEFGHJKLMNPQRSTUV';
  static const _mgrsCols = ['ABCDEFGH', 'JKLMNPQR', 'STUVWXYZ'];

  /// MGRS (el de la OTAN y ATAK), al metro: "30S WF 78188 74408". Las cifras se
  /// truncan, no se redondean, como manda la norma: el punto queda dentro del
  /// cuadrado de 1 m que nombran.
  static String? mgrs(GeoPoint p) {
    final u = _utm(p);
    if (u == null) return null;
    final set = (u.zone - 1) % 3; // columnas: se repiten cada 3 zonas
    final e100 = (u.x / 100000).floor(), n100 = (u.y / 100000).floor();
    if (e100 < 1 || e100 > 8) return null;
    final col = _mgrsCols[set][e100 - 1];
    final row = _mgrsRows[(n100 + (u.zone.isEven ? 5 : 0)) % 20];
    String five(double v) => (v.floor() % 100000).toString().padLeft(5, '0');
    return '${u.zone}${u.band} $col$row ${five(u.x)} ${five(u.y)}';
  }

  /// De MGRS a grados; null si no es válido. Admite de 1 a 5 cifras por eje.
  static GeoPoint? fromMgrs(int zone, String band, String square, String digits) {
    if (zone < 1 || zone > 60 || digits.length.isOdd || digits.length > 10) return null;
    final col = _mgrsCols[(zone - 1) % 3].indexOf(square[0]);
    var row = _mgrsRows.indexOf(square[1]);
    if (col < 0 || row < 0) return null;
    row = (row - (zone.isEven ? 5 : 0)) % 20;
    final k = digits.length ~/ 2;
    final scale = pow(10, 5 - k).toDouble();
    final e = (col + 1) * 100000 + (k == 0 ? 0 : int.parse(digits.substring(0, k)) * scale);
    var n = row * 100000 + (k == 0 ? 0 : int.parse(digits.substring(k)) * scale);
    // La fila se repite cada 2.000 km: se sube hasta caer en la banda de latitud.
    final bandIndex = _bands.indexOf(band);
    if (bandIndex < 0) return null;
    final north = band.compareTo('N') >= 0;
    final bandSouth = -80.0 + bandIndex * 8;
    final lon0 = (zone - 1) * 6 - 180 + 3.0;
    final minN = _utm(GeoPoint(bandSouth, lon0))!.y;
    while (n < minN - 100000) {
      n += 2000000;
    }
    final p = fromUtm(zone, north, e.toDouble(), n.toDouble());
    // Debe caer en su banda (con un margen: los cuadrados cruzan los bordes).
    if (p.lat < bandSouth - 1 || p.lat > bandSouth + (band == 'X' ? 12 : 8) + 1) return null;
    return _valid(p);
  }

  /// De UTM a grados. [north] = hemisferio norte.
  static GeoPoint fromUtm(int zone, bool north, double easting, double northing) {
    final x = easting - 500000;
    final y = north ? northing : northing - 10000000;
    final lon0 = _rad((zone - 1) * 6 - 180 + 3.0);
    final e4 = _e2 * _e2, e6 = e4 * _e2;
    final mu = y / _k0 / (_a * (1 - _e2 / 4 - 3 * e4 / 64 - 5 * e6 / 256));
    final e1 = (1 - sqrt(1 - _e2)) / (1 + sqrt(1 - _e2));
    final phi1 =
        mu +
        (3 * e1 / 2 - 27 * pow(e1, 3) / 32) * sin(2 * mu) +
        (21 * e1 * e1 / 16 - 55 * pow(e1, 4) / 32) * sin(4 * mu) +
        (151 * pow(e1, 3) / 96) * sin(6 * mu) +
        (1097 * pow(e1, 4) / 512) * sin(8 * mu);
    final s = sin(phi1), c1 = _ep2 * pow(cos(phi1), 2), t1 = pow(tan(phi1), 2).toDouble();
    final n1 = _a / sqrt(1 - _e2 * s * s);
    final r1 = _a * (1 - _e2) / pow(1 - _e2 * s * s, 1.5);
    final d = x / (n1 * _k0);
    final lat =
        phi1 -
        (n1 * tan(phi1) / r1) *
            (d * d / 2 -
                (5 + 3 * t1 + 10 * c1 - 4 * c1 * c1 - 9 * _ep2) * pow(d, 4) / 24 +
                (61 + 90 * t1 + 298 * c1 + 45 * t1 * t1 - 252 * _ep2 - 3 * c1 * c1) * pow(d, 6) / 720);
    final lon =
        lon0 +
        (d -
                (1 + 2 * t1 + c1) * pow(d, 3) / 6 +
                (5 - 2 * c1 + 28 * t1 - 3 * c1 * c1 + 8 * _ep2 + 24 * t1 * t1) * pow(d, 5) / 120) /
            cos(phi1);
    return GeoPoint(lat * 180 / pi, lon * 180 / pi);
  }

  /// Lee lo que alguien escribe o dicta: "36.8123, -2.1234", "36,8123 -2,1234",
  /// "36°48'44\"N 2°07'24\"W", "N 36 48.74 O 2 07.40" o UTM "30S 584123 4074456".
  /// Null si no se entiende o queda fuera del mundo.
  static GeoPoint? parse(String raw) {
    final s = raw.trim().toUpperCase().replaceAll('’', "'").replaceAll('′', "'").replaceAll('″', '"');
    if (s.isEmpty) return null;

    // MGRS: zona + banda, cuadrado de 100 km y de 2 a 10 cifras ("30SWF7818874408").
    final m = RegExp(r'^(\d{1,2})\s*([C-HJ-NP-X])\s*([A-HJ-NP-Z][A-HJ-NP-V])\s*(\d{1,5})?\s*(\d{1,5})?$').firstMatch(s);
    if (m != null) {
      final e = m[4] ?? '', n = m[5] ?? '';
      // Juntas ("7818874408") o separadas ("78188 74408"): mismas cifras por eje.
      final digits = n.isEmpty ? e : (e.length == n.length ? '$e$n' : null);
      if (digits == null) return null;
      return fromMgrs(int.parse(m[1]!), m[2]!, m[3]!, digits);
    }

    // UTM: zona (1-60) + banda, este y norte.
    final u = RegExp(r'^(\d{1,2})\s*([C-HJ-NP-X])\s+(\d{5,7}(?:[.,]\d+)?)\s*[,;\s]\s*(\d{6,8}(?:[.,]\d+)?)$')
        .firstMatch(s);
    if (u != null) {
      final zone = int.parse(u[1]!);
      if (zone < 1 || zone > 60) return null;
      final e = double.parse(u[3]!.replaceAll(',', '.'));
      final n = double.parse(u[4]!.replaceAll(',', '.'));
      return _valid(fromUtm(zone, u[2]!.compareTo('N') >= 0, e, n));
    }

    // Dos números decimales sueltos (la coma decimal española, si los separa un espacio).
    final dec = RegExp(r'^(-?\d{1,3}(?:[.,]\d+)?)\s*(?:[,;]\s*|\s+)(-?\d{1,3}(?:[.,]\d+)?)$').firstMatch(s);
    if (dec != null && !s.contains(RegExp('[NSEWO°\'"]'))) {
      return _valid(GeoPoint(double.parse(dec[1]!.replaceAll(',', '.')), double.parse(dec[2]!.replaceAll(',', '.'))));
    }

    // Con letras de hemisferio, en grados, grados-minutos o grados-minutos-segundos.
    // La letra va delante ("N 40 25") o detrás ("40 25 N"), igual en las dos partes.
    if (s.contains(RegExp('[A-DF-MPQRTUVX-Z]'))) return null;
    const number = r"""(-?\d+(?:[.,]\d+)?)\s*[°º ]?\s*(?:(\d+(?:[.,]\d+)?)\s*'?\s*)?(?:(\d+(?:[.,]\d+)?)\s*"?\s*)?""";
    final prefix = s.startsWith(RegExp('[NSEWO]'));
    final parts = RegExp(prefix ? '([NSEWO])\\s*$number()' : '()$number([NSEWO])?').allMatches(s).toList();
    if (parts.length != 2) return null;
    double? lat, lon;
    for (final m in parts) {
      final hemi = (m[1]?.isNotEmpty ?? false) ? m[1] : m[5];
      var v = double.parse(m[2]!.replaceAll(',', '.')).abs();
      if (m[3] != null) v += double.parse(m[3]!.replaceAll(',', '.')) / 60;
      if (m[4] != null) v += double.parse(m[4]!.replaceAll(',', '.')) / 3600;
      if (m[2]!.startsWith('-')) v = -v;
      switch (hemi) {
        case 'N':
          lat = v;
        case 'S':
          lat = -v;
        case 'E':
          lon = v;
        case 'W' || 'O':
          lon = -v;
        default:
          if (lat == null) {
            lat = v;
          } else {
            lon = v;
          }
      }
    }
    if (lat == null || lon == null) return null;
    return _valid(GeoPoint(lat, lon));
  }

  static GeoPoint? _valid(GeoPoint p) => p.lat.abs() <= 90 && p.lon.abs() <= 180 ? p : null;

  static double _rad(double d) => d * pi / 180;
}
