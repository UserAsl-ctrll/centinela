import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:typed_data';

import 'world_map.dart';

/// Teselas vectoriales (Mapbox Vector Tile, esquema OpenMapTiles: el de
/// OpenFreeMap) pasadas a una [MapTile] de Centinela, para pintarlas con el
/// mismo pintor que los paquetes de zona. Sin dependencias: el protobuf se lee
/// a mano (son cinco campos).
abstract final class Mvt {
  static const extent = 4096;

  /// Toda la tesela: tierra salvo donde haya agua (el mar viene como agua).
  static final _landSquare = Int32List.fromList([0, 0, extent, 0, extent, extent, 0, extent]);

  /// [bytes] tal cual (con o sin gzip). Una tesela vacía no tiene ni tierra.
  static MapTile toMapTile(Uint8List bytes, int z, int x, int y) {
    final t = MapTile(x, y);
    if (bytes.isEmpty) return t;
    final raw = bytes.length > 2 && bytes[0] == 0x1F && bytes[1] == 0x8B
        ? Uint8List.fromList(gzip.decode(bytes))
        : bytes;
    t.parts[MapKind.land] = [_landSquare];
    final r = _Pb(raw);
    while (r.more) {
      final (field, wire) = r.key();
      if (field == 3 && wire == 2) {
        _layer(_Pb(r.bytes()), t, z);
      } else {
        r.skip(wire);
      }
    }
    return t;
  }

  static void _layer(_Pb r, MapTile t, int z) {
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
    if (name == null || !_layers.contains(name)) return;
    final scale = extent / ext;
    for (final f in features) {
      final fr = _Pb(f);
      var type = 0;
      Uint8List? geom;
      final props = <String, Object?>{};
      while (fr.more) {
        final (field, wire) = fr.key();
        if (field == 2 && wire == 2) {
          final tags = _Pb(fr.bytes());
          while (tags.more) {
            final k = tags.varint(), v = tags.varint();
            if (k < keys.length && v < values.length) props[keys[k]] = values[v];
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
      final kind = kindOf(name, props, type);
      if (kind == null) continue;
      final parts = _geometry(_Pb(geom), scale);
      if (MapKind.points.contains(kind)) {
        if (type != 1) continue;
        final label = labelOf(kind, props);
        if (label == null) continue;
        for (final p in parts) {
          final px = p[0], py = p[1];
          // Lo del margen lo trae también la tesela vecina: una vez basta.
          if (px < 0 || py < 0 || px >= extent || py >= extent) continue;
          t.places.add(MapPlace(px, py, minZoomOf(kind, props, z), label, kind));
        }
      } else if (type != 1) {
        (t.parts[kind] ??= []).addAll(parts);
      }
    }
  }

  static const _layers = {
    'water',
    'waterway',
    'landcover',
    'landuse',
    'transportation',
    'boundary',
    'building',
    'place',
    'mountain_peak',
    'poi',
  };

  /// Qué es cada cosa del esquema OpenMapTiles en el mapa de Centinela (null: no se pinta).
  static int? kindOf(String layer, Map<String, Object?> p, int type) {
    final c = p['class'], sub = p['subclass'];
    switch (layer) {
      case 'water':
        return MapKind.lake; // mar, lagos, ríos anchos: todo del color del agua
      case 'waterway':
        return p['brunnel'] == 'tunnel' ? null : MapKind.stream;
      case 'landcover':
        return switch (c) {
          'wood' => MapKind.forest,
          'grass' => sub == 'scrub' || sub == 'heath' ? MapKind.scrub : MapKind.grass,
          'rock' || 'sand' || 'ice' => MapKind.bare,
          'wetland' => MapKind.wetland,
          'farmland' => MapKind.crop,
          _ => null,
        };
      case 'landuse':
        return switch (c) {
          'military' => MapKind.military,
          'residential' || 'commercial' || 'industrial' || 'retail' || 'garages' || 'railway' => MapKind.urban,
          'quarry' => MapKind.bare,
          _ => null,
        };
      case 'transportation':
        if (p['brunnel'] == 'tunnel' || type == 3) return null;
        return switch (c) {
          'motorway' || 'trunk' || 'primary' || 'secondary' => MapKind.road,
          'tertiary' || 'minor' || 'service' || 'raceway' || 'busway' => MapKind.minor,
          'track' => MapKind.track,
          'path' => sub == 'pedestrian' ? MapKind.minor : MapKind.path,
          'rail' || 'transit' => MapKind.rail,
          _ => null,
        };
      case 'boundary':
        return p['admin_level'] == 2 && p['maritime'] != 1 ? MapKind.border : null;
      case 'building':
        return MapKind.building;
      case 'place':
        return switch (c) {
          'country' ||
          'city' ||
          'town' ||
          'village' ||
          'hamlet' ||
          'isolated_dwelling' ||
          'locality' ||
          'island' => MapKind.place,
          'suburb' || 'quarter' || 'neighbourhood' => MapKind.place,
          _ => null,
        };
      case 'mountain_peak':
        return switch (c) {
          'peak' || 'volcano' => MapKind.peak,
          'cliff' => type == 2 ? MapKind.cliff : null,
          _ => null,
        };
      case 'poi':
        return switch (sub) {
          'hospital' => MapKind.hospital,
          'clinic' || 'doctors' => MapKind.health,
          'pharmacy' => MapKind.pharmacy,
          'police' => MapKind.police,
          'fire_station' => MapKind.fire,
          'drinking_water' || 'water_point' || 'spring' => MapKind.water,
          // «shelter» a secas incluye las marquesinas del autobús: fuera.
          'alpine_hut' || 'wilderness_hut' => MapKind.shelter,
          _ => null,
        };
    }
    return null;
  }

  /// Nombre en español si lo hay; las cumbres, con su altura.
  static String? labelOf(int kind, Map<String, Object?> p) {
    final name = (p['name:es'] ?? p['name'] ?? p['name_int']) as String?;
    switch (kind) {
      case MapKind.peak:
        final ele = p['ele'];
        final parts = [?name, if (ele is num && ele > 0) '${ele.round()} m'];
        return parts.isEmpty ? null : parts.join(' ');
      case MapKind.water:
        return name ?? 'Fuente';
      case MapKind.shelter:
        return name ?? 'Refugio';
      case MapKind.hospital:
        return name ?? 'Hospital';
      case MapKind.pharmacy:
        return name ?? 'Farmacia';
      default:
        return name;
    }
  }

  /// Desde qué zoom se escribe: lo importante antes. El rango de OpenMapTiles
  /// (menor, más importante) ordena dentro de cada clase.
  static double minZoomOf(int kind, Map<String, Object?> p, int z) {
    final rank = (p['rank'] as num?)?.toDouble() ?? 10;
    if (kind == MapKind.place) {
      final base = switch (p['class']) {
        'country' => 2.0,
        'city' => p['capital'] == 2 ? 3.5 : 5.0,
        'town' => 8.5,
        'village' => 11.0,
        'island' => 10.0,
        'suburb' => 12.0,
        'hamlet' || 'isolated_dwelling' || 'locality' => 13.0,
        _ => 14.5,
      };
      return base + (rank.clamp(0, 30) / 100);
    }
    if (kind == MapKind.peak) return (z < 10 ? 10.0 : z.toDouble()) + (rank.clamp(1, 8) - 1) * 0.3;
    return z < 13 ? 13.0 : z.toDouble();
  }

  static Object? _value(_Pb r) {
    Object? v;
    while (r.more) {
      final (field, wire) = r.key();
      switch (field) {
        case 1 when wire == 2:
          v = utf8.decode(r.bytes(), allowMalformed: true);
        case 2 when wire == 5:
          v = r.float32();
        case 3 when wire == 1:
          v = r.float64();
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

  /// Órdenes MoveTo / LineTo / ClosePath en partes de pares x,y.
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
        for (var i = 0; i < count; i++) {
          if (!r.more) return out..add(Int32List.fromList(cur));
          x += r.zigzag();
          y += r.zigzag();
          if (id == 1) flush();
          cur
            ..add((x * scale).round())
            ..add((y * scale).round());
        }
      } else if (id == 7) {
        flush(); // el pintor cierra los polígonos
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

  double float32() {
    final v = ByteData.sublistView(b, pos, pos + 4).getFloat32(0, Endian.little);
    pos += 4;
    return v;
  }

  double float64() {
    final v = ByteData.sublistView(b, pos, pos + 8).getFloat64(0, Endian.little);
    pos += 8;
    return v;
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
