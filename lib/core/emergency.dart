import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'geo.dart';

/// A quién llamar en una emergencia, según el país donde estás.
class EmergencyContact {
  const EmergencyContact({
    required this.countryCode,
    required this.country,
    required this.number,
    required this.reaches,
    this.police,
    this.ambulance,
    this.fire,
  });

  /// Código ISO en minúsculas ('es'); vacío si no se sabe el país.
  final String countryCode;
  final String country;

  /// El número que hay que marcar.
  final String number;

  /// A quién llega [number]: 'todo', 'ambulancia', 'policia', 'bomberos' o 'gsm'
  /// (sin datos del país: el 112 que los móviles GSM aceptan casi en todo el mundo).
  final String reaches;
  final String? police;
  final String? ambulance;
  final String? fire;

  bool get known => countryCode.isNotEmpty;

  /// Los demás números del país (los que no son [number]), en orden.
  List<(String, String)> get others => [
    if (ambulance != null && ambulance != number) ('Ambulancia', ambulance!),
    if (police != null && police != number) ('Policía', police!),
    if (fire != null && fire != number) ('Bomberos', fire!),
  ];

  /// Sin país conocido: 112 desde un móvil.
  static const unknown = EmergencyContact(countryCode: '', country: '', number: '112', reaches: 'gsm');
}

/// Fronteras de todos los países (simplificadas a ~1 km) y su número de
/// emergencia. Todo va dentro de la app: funciona sin conexión.
/// Datos: tool/emergency/build_emergency.py (formato CPA1).
class EmergencyDirectory {
  EmergencyDirectory._(this._countries, this._contacts);

  final List<_Country> _countries;
  final Map<String, EmergencyContact> _contacts;

  /// En el mar, cerca de la costa, vale el país más cercano hasta esta distancia.
  static const coastKm = 30.0;

  static EmergencyDirectory parse(Uint8List borders, String numbersJson) {
    final r = _Reader(borders);
    if (String.fromCharCodes(r.bytes(4)) != 'CPA1') throw const FormatException('No es un archivo de fronteras');
    final countries = <_Country>[];
    for (var n = r.varint(); n > 0; n--) {
      final cc = String.fromCharCodes(r.bytes(2));
      final rings = <Float64List>[];
      var x = 0, y = 0;
      for (var parts = r.varint(); parts > 0; parts--) {
        final pts = Float64List(r.varint() * 2);
        for (var i = 0; i < pts.length; i += 2) {
          x += r.zigzag();
          y += r.zigzag();
          pts[i] = x / 100; // lon
          pts[i + 1] = y / 100; // lat
        }
        rings.add(pts);
      }
      countries.add(_Country(cc, rings));
    }
    final json = jsonDecode(numbersJson) as Map<String, Object?>;
    final contacts = <String, EmergencyContact>{};
    for (final MapEntry(:key, :value) in (json['paises']! as Map<String, Object?>).entries) {
      final v = value! as Map<String, Object?>;
      contacts[key] = EmergencyContact(
        countryCode: key,
        country: (v['pais'] as String?) ?? key.toUpperCase(),
        number: v['n']! as String,
        reaches: v['para']! as String,
        police: v['policia'] as String?,
        ambulance: v['ambulancia'] as String?,
        fire: v['bomberos'] as String?,
      );
    }
    return EmergencyDirectory._(countries, contacts);
  }

  /// Número del país [cc], o el genérico si no hay datos.
  EmergencyContact forCountry(String cc) => _contacts[cc] ?? EmergencyContact.unknown;

  /// País donde está [p] (o el más cercano si estás en la costa); null si no se sabe.
  String? countryAt(GeoPoint p) {
    // Al simplificar, un país grande puede tapar a uno pequeño (España a
    // Gibraltar): de los que contienen el punto, gana el más pequeño.
    _Country? hit;
    for (final c in _countries) {
      if (c.contains(p.lon, p.lat) && (hit == null || c.area < hit.area)) hit = c;
    }
    if (hit != null) return hit.code;
    String? best;
    var bestKm = coastKm;
    for (final c in _countries) {
      if (!c.near(p, coastKm)) continue;
      final km = c.distanceKm(p);
      if (km < bestKm) (best, bestKm) = (c.code, km);
    }
    return best;
  }

  /// A quién llamar estando en [p].
  EmergencyContact at(GeoPoint p) {
    final cc = countryAt(p);
    return cc == null ? EmergencyContact.unknown : forCountry(cc);
  }
}

class _Country {
  _Country(this.code, this.rings) {
    for (final r in rings) {
      for (var i = 0; i < r.length; i += 2) {
        west = min(west, r[i]);
        east = max(east, r[i]);
        south = min(south, r[i + 1]);
        north = max(north, r[i + 1]);
      }
    }
  }
  final String code;
  final List<Float64List> rings;
  double west = 180, east = -180, south = 90, north = -90;
  double get area => (east - west) * (north - south);

  /// Regla par-impar sobre todos los anillos (los agujeros salen solos).
  bool contains(double x, double y) {
    if (x < west || x > east || y < south || y > north) return false;
    var inside = false;
    for (final r in rings) {
      final n = r.length ~/ 2;
      for (var i = 0, j = n - 1; i < n; j = i++) {
        final xi = r[i * 2], yi = r[i * 2 + 1], xj = r[j * 2], yj = r[j * 2 + 1];
        if ((yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi) inside = !inside;
      }
    }
    return inside;
  }

  bool near(GeoPoint p, double km) {
    final dLat = km / 111.0;
    final dLon = km / (111.0 * max(0.1, cos(p.lat * pi / 180)));
    return p.lon >= west - dLon && p.lon <= east + dLon && p.lat >= south - dLat && p.lat <= north + dLat;
  }

  /// Distancia aproximada al borde más cercano (proyección local, vale para decenas de km).
  double distanceKm(GeoPoint p) {
    final k = cos(p.lat * pi / 180);
    var best = double.infinity;
    for (final r in rings) {
      final n = r.length ~/ 2;
      for (var i = 0, j = n - 1; i < n; j = i++) {
        final ax = (r[j * 2] - p.lon) * k, ay = r[j * 2 + 1] - p.lat;
        final bx = (r[i * 2] - p.lon) * k, by = r[i * 2 + 1] - p.lat;
        final dx = bx - ax, dy = by - ay;
        final len2 = dx * dx + dy * dy;
        final t = len2 == 0 ? 0.0 : ((-ax * dx - ay * dy) / len2).clamp(0.0, 1.0);
        final cx = ax + t * dx, cy = ay + t * dy;
        best = min(best, cx * cx + cy * cy);
      }
    }
    return sqrt(best) * 111.2;
  }
}

class _Reader {
  _Reader(this.data);
  final Uint8List data;
  int pos = 0;

  Uint8List bytes(int n) {
    if (pos + n > data.length) throw const FormatException('Archivo de fronteras cortado');
    final out = Uint8List.sublistView(data, pos, pos + n);
    pos += n;
    return out;
  }

  int varint() {
    var result = 0, shift = 0;
    while (true) {
      if (pos >= data.length) throw const FormatException('Archivo de fronteras cortado');
      final b = data[pos++];
      result |= (b & 0x7F) << shift;
      if (b < 0x80) return result;
      shift += 7;
    }
  }

  int zigzag() {
    final v = varint();
    return (v >> 1) ^ -(v & 1);
  }
}
