import 'coords.dart';
import 'events.dart';

/// Una posición escrita dentro de un texto (un mensaje de un canal, un aviso).
class FoundPlace {
  const FoundPlace(this.point, this.raw);
  final GeoPoint point;

  /// Tal como venía escrita, para que se pueda comprobar.
  final String raw;
}

/// Busca coordenadas en texto libre: grados decimales con al menos tres
/// decimales («48.5123, 35.0461»), grados-minutos-segundos con hemisferio
/// («48°30'44"N 35°02'46"E») y MGRS completo («37U DQ 12345 67890»). Lo
/// demás (nombres de pueblos) no: sin diccionario de lugares daría puntos
/// falsos, y un punto falso en el mapa es peor que ninguno.
abstract final class GeoParse {
  /// Como mucho tantas por texto: más suelen ser una tabla, no un aviso.
  static const maxPerText = 5;

  static final _decimal = RegExp(
    r'(?<![\d.])(-?\d{1,2}\.\d{3,8})\s*°?\s*([NS])?\s*[,;/]?\s+(-?\d{1,3}\.\d{3,8})\s*°?\s*([EWO])?(?!\d|\.\d)|'
    r'(?<![\d.])(-?\d{1,2}\.\d{3,8})\s*°?\s*([NS])?\s*[,;/]\s*(-?\d{1,3}\.\d{3,8})\s*°?\s*([EWO])?(?!\d|\.\d)',
  );

  static final _dms = RegExp(
    r'''\d{1,2}\s*°\s*\d{1,2}\s*['′]\s*(?:\d{1,2}(?:[.,]\d+)?\s*["″]\s*)?[NS][\s,;]*'''
    r'''\d{1,3}\s*°\s*\d{1,2}\s*['′]\s*(?:\d{1,2}(?:[.,]\d+)?\s*["″]\s*)?[EWO]''',
  );

  // Mayúsculas, como se escribe en los mensajes militares; con cifras pares.
  static final _mgrs = RegExp(
    r'(?<![A-Z0-9])\d{1,2}[C-HJ-NP-X]\s?[A-HJ-NP-Z][A-HJ-NP-V]\s?(?:\d{3,5}\s\d{3,5}|\d{6,10})(?![A-Z0-9])',
  );

  static List<FoundPlace> find(String text) {
    final out = <FoundPlace>[];
    final taken = <(int, int)>[];
    void add(GeoPoint? p, Match m) {
      if (p == null || out.length >= maxPerText) return;
      if (taken.any((t) => m.start < t.$2 && m.end > t.$1)) return;
      if (p.lat == 0 && p.lon == 0) return; // «0.000, 0.000»: un valor vacío
      // Mismo sitio dicho dos veces (a menos de ~100 m): una vez.
      if (out.any((o) => (o.point.lat - p.lat).abs() < 0.001 && (o.point.lon - p.lon).abs() < 0.001)) return;
      taken.add((m.start, m.end));
      out.add(FoundPlace(p, m[0]!.trim()));
    }

    for (final m in _mgrs.allMatches(text)) {
      add(Coords.parse(m[0]!), m);
    }
    for (final m in _dms.allMatches(text)) {
      add(Coords.parse(m[0]!), m);
    }
    for (final m in _decimal.allMatches(text)) {
      final g = m[1] != null ? 0 : 4;
      var lat = double.parse(m[1 + g]!), lon = double.parse(m[3 + g]!);
      if (m[2 + g] == 'S') lat = -lat.abs();
      if (m[4 + g] == 'W' || m[4 + g] == 'O') lon = -lon.abs();
      add(lat.abs() <= 90 && lon.abs() <= 180 ? GeoPoint(lat, lon) : null, m);
    }
    return out;
  }
}
