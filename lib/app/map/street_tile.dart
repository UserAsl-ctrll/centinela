import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:math';
import 'dart:typed_data';

import '../../core/events.dart';
import '../../core/imagery.dart';

/// Un sitio de OpenStreetMap que puede hacer falta: agua, comida, salud…
class NearPlace {
  const NearPlace(this.point, this.kind, this.name, this.what);
  final GeoPoint point;
  final WaypointKind kind;

  /// Su nombre, o lo que es si no tiene.
  final String name;

  /// Qué es: «Farmacia», «Agua potable».
  final String what;
}

/// El nombre de una calle, en mitad de su tramo.
class StreetName {
  const StreetName(this.text, this.x, this.y, this.angle, this.length, this.big);
  final String text;

  /// Dónde va, en partes de tesela (0–1).
  final double x, y;
  final double angle;

  /// Lo que mide el tramo, en partes de tesela: si el nombre no cabe, no se pone.
  final double length;
  final bool big;
}

/// Un pueblo, un barrio.
class TownName {
  const TownName(this.text, this.x, this.y, this.minZoom);
  final String text;
  final double x, y;
  final double minZoom;
}

enum RoadClass { main, street, path }

/// Una tesela vectorial (Mapbox Vector Tile, esquema OpenMapTiles) con solo lo
/// que se pinta encima de la foto. El protobuf se lee a mano: son cinco campos.
class StreetTile {
  StreetTile(this.z, this.x, this.y);
  final int z, x, y;

  /// Líneas en unidades de tesela (0–4096), pares x, y.
  final roads = <RoadClass, List<Int32List>>{};
  final names = <StreetName>[];
  final towns = <TownName>[];
  final places = <NearPlace>[];

  static const extent = 4096;

  /// [bytes] con o sin gzip. Vacía o dañada: una tesela sin nada.
  static StreetTile read(Uint8List bytes, int z, int x, int y) {
    final t = StreetTile(z, x, y);
    if (bytes.isEmpty) return t;
    final raw = bytes.length > 2 && bytes[0] == 0x1F && bytes[1] == 0x8B ? Uint8List.fromList(gzip.decode(bytes)) : bytes;
    final r = _Pb(raw);
    while (r.more) {
      final (field, wire) = r.key();
      if (field == 3 && wire == 2) {
        t._layer(_Pb(r.bytes()));
      } else {
        r.skip(wire);
      }
    }
    return t;
  }

  static const _layers = {'transportation', 'transportation_name', 'place', 'poi'};

  void _layer(_Pb r) {
    String? name;
    var ext = extent;
    final keys = <String>[];
    final values = <Object?>[];
    final features = <Uint8List>[];
    while (r.more) {
      final (field, wire) = r.key();
      switch (field) {
        case 1 when wire == 2:
          name = utf8.decode(r.bytes(), allowMalformed: true);
        case 2 when wire == 2:
          features.add(r.bytes());
        case 3 when wire == 2:
          keys.add(utf8.decode(r.bytes(), allowMalformed: true));
        case 4 when wire == 2:
          values.add(_value(_Pb(r.bytes())));
        case 5 when wire == 0:
          ext = r.varint();
        default:
          r.skip(wire);
      }
    }
    if (!_layers.contains(name)) return;
    final scale = extent / ext;
    for (final f in features) {
      final fr = _Pb(f);
      var type = 0;
      Uint8List? geom;
      final p = <String, Object?>{};
      while (fr.more) {
        final (field, wire) = fr.key();
        if (field == 2 && wire == 2) {
          final tags = _Pb(fr.bytes());
          while (tags.more) {
            final k = tags.varint(), v = tags.varint();
            if (k < keys.length && v < values.length) p[keys[k]] = values[v];
          }
        } else if (field == 3 && wire == 0) {
          type = fr.varint();
        } else if (field == 4 && wire == 2) {
          geom = fr.bytes();
        } else {
          fr.skip(wire);
        }
      }
      if (geom == null) continue;
      switch (name) {
        case 'transportation' when type == 2:
          final c = _road(p);
          if (c != null) (roads[c] ??= []).addAll(_geometry(_Pb(geom), scale));
        case 'transportation_name' when type == 2:
          _name(p, _geometry(_Pb(geom), scale));
        case 'place' when type == 1:
          _town(p, _geometry(_Pb(geom), scale));
        case 'poi' when type == 1:
          _place(p, _geometry(_Pb(geom), scale));
      }
    }
  }

  static RoadClass? _road(Map<String, Object?> p) {
    if (p['brunnel'] == 'tunnel') return null;
    return switch (p['class']) {
      'motorway' || 'trunk' || 'primary' || 'secondary' => RoadClass.main,
      'tertiary' || 'minor' || 'service' || 'busway' => RoadClass.street,
      'track' => RoadClass.path,
      'path' => p['subclass'] == 'platform' || p['subclass'] == 'corridor' ? null : RoadClass.path,
      _ => null,
    };
  }

  static String? _text(Map<String, Object?> p) => (p['name:es'] ?? p['name']) as String?;

  void _name(Map<String, Object?> p, List<Int32List> lines) {
    var text = _text(p);
    if (text == null || text.isEmpty) return;
    // En Bruselas van en dos idiomas y no caben: el primero.
    final two = text.indexOf(' - ');
    if (two > 3 && text.length > 26) text = text.substring(0, two);
    // El tramo más largo; el nombre, en su mitad y con su inclinación.
    Int32List? best;
    var most = 0.0;
    for (final l in lines) {
      var len = 0.0;
      for (var i = 2; i < l.length; i += 2) {
        len += sqrt(pow(l[i] - l[i - 2], 2) + pow(l[i + 1] - l[i - 1], 2));
      }
      if (len > most) {
        most = len;
        best = l;
      }
    }
    if (best == null || most < 60) return;
    var left = most / 2;
    for (var i = 2; i < best.length; i += 2) {
      final dx = (best[i] - best[i - 2]).toDouble(), dy = (best[i + 1] - best[i - 1]).toDouble();
      final d = sqrt(dx * dx + dy * dy);
      if (d >= left && d > 0) {
        final px = best[i - 2] + dx * left / d, py = best[i - 1] + dy * left / d;
        // Lo del margen lo trae también la tesela de al lado.
        if (px < 0 || py < 0 || px >= extent || py >= extent) return;
        var a = atan2(dy, dx);
        if (a > pi / 2) a -= pi;
        if (a < -pi / 2) a += pi;
        final c = p['class'];
        names.add(StreetName(text, px / extent, py / extent, a, most / extent, c == 'primary' || c == 'secondary' || c == 'trunk'));
        return;
      }
      left -= d;
    }
  }

  void _town(Map<String, Object?> p, List<Int32List> parts) {
    final text = _text(p);
    if (text == null) return;
    final double? from = switch (p['class']) {
      'city' => 6,
      'town' => 9,
      'village' => 11.5,
      'suburb' => 12.5,
      'hamlet' || 'quarter' || 'neighbourhood' || 'isolated_dwelling' => 14,
      _ => null,
    };
    if (from == null) return;
    for (final q in parts) {
      if (_inside(q)) towns.add(TownName(text, q[0] / extent, q[1] / extent, from));
    }
  }

  static bool _inside(Int32List q) => q[0] >= 0 && q[1] >= 0 && q[0] < extent && q[1] < extent;

  /// Qué sitios interesan en una emergencia, y cómo se llaman en español.
  static (WaypointKind, String)? useful(Object? sub) => switch (sub) {
    'drinking_water' || 'water_point' => (WaypointKind.water, 'Agua potable'),
    'supermarket' => (WaypointKind.food, 'Supermercado'),
    'convenience' => (WaypointKind.food, 'Tienda de comida'),
    'greengrocer' => (WaypointKind.food, 'Frutería'),
    'bakery' => (WaypointKind.food, 'Panadería'),
    'butcher' => (WaypointKind.food, 'Carnicería'),
    'marketplace' => (WaypointKind.food, 'Mercado'),
    'farm' => (WaypointKind.food, 'Venta en granja'),
    'hospital' => (WaypointKind.health, 'Hospital'),
    'clinic' => (WaypointKind.health, 'Centro médico'),
    'doctors' => (WaypointKind.health, 'Médico'),
    'pharmacy' => (WaypointKind.health, 'Farmacia'),
    'police' => (WaypointKind.emergency, 'Policía'),
    'fire_station' => (WaypointKind.emergency, 'Bomberos'),
    'fuel' => (WaypointKind.vehicle, 'Gasolinera'),
    'alpine_hut' || 'wilderness_hut' => (WaypointKind.shelter, 'Refugio de montaña'),
    'camp_site' => (WaypointKind.shelter, 'Camping'),
    'hardware' || 'doityourself' => (WaypointKind.supplies, 'Ferretería'),
    _ => null,
  };

  void _place(Map<String, Object?> p, List<Int32List> parts) {
    final what = useful(p['subclass']);
    if (what == null) return;
    for (final q in parts) {
      if (!_inside(q)) continue;
      final n = 1 << z;
      final (lat, lon) = WebMercator.point((x + q[0] / extent) / n, (y + q[1] / extent) / n);
      final name = _text(p);
      places.add(NearPlace(GeoPoint(lat, lon), what.$1, name == null || name.isEmpty ? what.$2 : name, what.$2));
    }
  }

  static Object? _value(_Pb r) {
    Object? v;
    while (r.more) {
      final (field, wire) = r.key();
      switch (field) {
        case 1 when wire == 2:
          v = utf8.decode(r.bytes(), allowMalformed: true);
        case 4 || 5 when wire == 0:
          v = r.varint();
        case 6 when wire == 0:
          v = r.zigzag();
        case 7 when wire == 0:
          v = r.varint() != 0;
        default:
          r.skip(wire);
      }
    }
    return v;
  }

  /// Órdenes MoveTo, LineTo y ClosePath en partes de pares x, y.
  static List<Int32List> _geometry(_Pb r, double scale) {
    final out = <Int32List>[];
    var cur = <int>[];
    var x = 0, y = 0;
    void flush() {
      if (cur.isNotEmpty) out.add(Int32List.fromList(cur));
      cur = [];
    }

    while (r.more) {
      final cmd = r.varint();
      final id = cmd & 7, count = cmd >> 3;
      if (id == 1 || id == 2) {
        for (var i = 0; i < count && r.more; i++) {
          x += r.zigzag();
          y += r.zigzag();
          if (id == 1) flush();
          cur
            ..add((x * scale).round())
            ..add((y * scale).round());
        }
      } else if (id == 7) {
        flush();
      } else {
        break; // orden desconocida: tesela dañada
      }
    }
    flush();
    return out;
  }
}

/// Lector mínimo de protobuf.
class _Pb {
  _Pb(this.b);
  final Uint8List b;
  int pos = 0;

  bool get more => pos < b.length;

  int varint() {
    var result = 0, shift = 0;
    while (true) {
      if (pos >= b.length) throw const FormatException('Tesela cortada');
      final c = b[pos++];
      result |= (c & 0x7F) << shift;
      if (c < 0x80) return result;
      shift += 7;
      if (shift > 63) throw const FormatException('Número mal codificado');
    }
  }

  int zigzag() {
    final v = varint();
    return (v >>> 1) ^ -(v & 1);
  }

  (int, int) key() {
    final k = varint();
    return (k >>> 3, k & 7);
  }

  Uint8List bytes() {
    final n = varint();
    if (pos + n > b.length) throw const FormatException('Tesela cortada');
    final out = Uint8List.sublistView(b, pos, pos + n);
    pos += n;
    return out;
  }

  void skip(int wire) {
    switch (wire) {
      case 0:
        varint();
      case 1:
        pos += 8;
      case 2:
        pos += varint();
      case 5:
        pos += 4;
      default:
        throw const FormatException('Tesela dañada');
    }
  }
}
