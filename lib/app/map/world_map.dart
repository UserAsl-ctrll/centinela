import 'dart:convert';
import 'dart:typed_data';

import '../../core/geo.dart';
import '../../core/terrain.dart';

/// Tipos de capa (mismos códigos que tool/worldmap y tool/trailpack).
abstract final class MapKind {
  // Mapa del mundo.
  static const land = 1;
  static const lake = 2;
  static const border = 4;
  static const river = 5;
  static const place = 6;
  // Paquetes regionales.
  static const road = 7;
  static const minor = 8;
  static const track = 9;
  static const stream = 10;
  static const path = 11;
  static const peak = 12;
  static const water = 13;
  static const cliff = 14;
  static const shelter = 15;

  // Puntos de emergencia (paquetes desde v0.14).
  static const hospital = 16;
  static const health = 17;
  static const pharmacy = 18;
  static const police = 19;
  static const fire = 20;
  static const emergency = {hospital, health, pharmacy, police, fire};

  // Detalle topográfico (paquetes desde v0.51): relieve, vegetación y edificios.
  static const contour = 21;
  static const contourMajor = 22;
  static const contourLabel = 23; // cota escrita sobre la curva maestra
  static const forest = 24;
  static const scrub = 25;
  static const grass = 26;
  static const bare = 27; // roca, arena, nieve
  static const crop = 28;
  static const wetland = 29;
  static const urban = 30;
  static const building = 31;
  static const cover = {forest, scrub, grass, bare, crop, wetland, urban};

  // Mapa mundial de OpenStreetMap (desde v0.54).
  static const military = 32; // zona militar (landuse=military)
  static const rail = 33;

  static const polygons = {land, lake, ...cover, building, military};

  /// Se guardan como punto con nombre (no como línea).
  static const points = {place, peak, water, shelter, ...emergency, contourLabel};
}

class MapPlace {
  const MapPlace(this.x, this.y, this.minZoom, this.name, [this.kind = MapKind.place]);
  final int kind;

  /// Coordenadas dentro de la tesela (0..extent).
  final int x;
  final int y;
  final double minZoom;
  final String name;
}

/// Un punto con nombre y posición (p. ej. un hospital), fuera de las teselas.
class MapPoint {
  const MapPoint(this.kind, this.name, this.point);
  final int kind;
  final String name;
  final GeoPoint point;
}

/// Una tesela ya decodificada: por tipo, lista de partes (anillos o líneas)
/// como pares x,y consecutivos en coordenadas de tesela.
class MapTile {
  MapTile(this.x, this.y);
  final int x;
  final int y;
  final parts = <int, List<Int32List>>{};
  final places = <MapPlace>[];
}

/// Un nivel de detalle: teselas a un zoom fijo, válidas desde [minZoom].
class MapTileset {
  MapTileset(this.tileZ, this.minZoom, this.extent, this.kinds, this._raw);
  final int tileZ;
  final int minZoom;
  final int extent;
  final Set<int> kinds;
  final Map<int, Uint8List> _raw; // clave x << 16 | y
  final _decoded = <int, MapTile>{};

  int get tilesPerSide => 1 << tileZ;
  int get tileCount => _raw.length;

  /// Relleno por sentido de giro (polígonos MVT, que pueden solaparse) en vez
  /// de par-impar (los paquetes, con agujeros sin orientar).
  bool get nonZero => false;

  /// Decodifica bajo demanda y guarda: solo se paga lo que se mira.
  MapTile? tile(int x, int y) {
    final key = x << 16 | y;
    final cached = _decoded[key];
    if (cached != null) return cached;
    final raw = _raw[key];
    if (raw == null) return null;
    return _decoded[key] = _decodeTile(x, y, raw);
  }

  static MapTile _decodeTile(int x, int y, Uint8List raw) {
    final r = _Reader(raw);
    final t = MapTile(x, y);
    final layers = r.u8();
    for (var l = 0; l < layers; l++) {
      final kind = r.u8();
      final features = r.varint();
      var cx = 0, cy = 0;
      if (MapKind.points.contains(kind)) {
        for (var f = 0; f < features; f++) {
          cx += r.zigzag();
          cy += r.zigzag();
          final mz = r.u8() / 10;
          final name = utf8.decode(r.bytes(r.varint()), allowMalformed: true);
          t.places.add(MapPlace(cx, cy, mz, name, kind));
        }
        continue;
      }
      final list = t.parts.putIfAbsent(kind, () => []);
      for (var f = 0; f < features; f++) {
        final nParts = r.varint();
        for (var p = 0; p < nParts; p++) {
          final n = r.varint();
          if (n * 2 > r.remaining) throw const FormatException('Tesela dañada');
          final pts = Int32List(n * 2);
          for (var i = 0; i < n; i++) {
            cx += r.zigzag();
            cy += r.zigzag();
            pts[i * 2] = cx;
            pts[i * 2 + 1] = cy;
          }
          list.add(pts);
        }
      }
    }
    return t;
  }
}

/// Datos de un paquete regional (cabecera del formato CWP1).
class PackInfo {
  const PackInfo({
    required this.name,
    required this.west,
    required this.south,
    required this.east,
    required this.north,
    required this.date,
    required this.source,
  });
  final String name;
  final double west, south, east, north;
  final String date;

  /// Atribución obligatoria de los datos (licencia).
  final String source;

  bool covers(GeoPoint p) => p.lat >= south && p.lat <= north && p.lon >= west && p.lon <= east;

  GeoPoint get center => GeoPoint((south + north) / 2, (west + east) / 2);

  static PackInfo fromJson(Map<String, Object?> j) {
    final b = (j['bbox'] as List).cast<num>();
    return PackInfo(
      name: j['name'] as String? ?? 'Sin nombre',
      west: b[0].toDouble(),
      south: b[1].toDouble(),
      east: b[2].toDouble(),
      north: b[3].toDouble(),
      date: j['date'] as String? ?? '',
      source: j['source'] as String? ?? '',
    );
  }
}

/// Mapa vectorial cuantizado: el del mundo (CWM1) o un paquete regional (CWP1,
/// misma estructura con una cabecera [info]). Ver tool/worldmap y tool/trailpack.
class WorldMap {
  WorldMap(this.tilesets, [this.info, this.terrain]);
  final List<MapTileset> tilesets;
  final PackInfo? info;

  /// Alturas del paquete (desde v0.52), o null en los anteriores.
  final ElevationGrid? terrain;

  static WorldMap parse(Uint8List data) {
    if (data.length < 5) throw const FormatException('Archivo vacío o incompleto');
    final r = _Reader(data);
    final magic = String.fromCharCodes(r.bytes(4));
    PackInfo? info;
    if (magic == 'CWP1') {
      try {
        info = PackInfo.fromJson(jsonDecode(utf8.decode(r.bytes(r.varint()))) as Map<String, Object?>);
      } on Object {
        throw const FormatException('Cabecera del paquete dañada');
      }
    } else if (magic != 'CWM1') {
      throw const FormatException('No es un mapa de Centinela (.cwp)');
    }
    final sets = <MapTileset>[];
    final n = r.u8();
    for (var s = 0; s < n; s++) {
      final tileZ = r.u8();
      final minZoom = r.u8();
      final extent = r.u16le();
      final kinds = {for (var k = r.u8(); k > 0; k--) r.u8()};
      final raw = <int, Uint8List>{};
      for (var t = r.varint(); t > 0; t--) {
        final x = r.varint();
        final y = r.varint();
        raw[x << 16 | y] = r.bytes(r.varint());
      }
      sets.add(MapTileset(tileZ, minZoom, extent, kinds, raw));
    }
    // Detrás de las teselas puede venir la rejilla de alturas.
    ElevationGrid? terrain;
    if (r.remaining >= 44 && String.fromCharCodes(Uint8List.sublistView(data, r.pos, r.pos + 4)) == 'DEM1') {
      terrain = ElevationGrid.parse(Uint8List.sublistView(data, r.pos));
    }
    return WorldMap(sets, info, terrain);
  }

  /// Decodifica todas las teselas: si el archivo está dañado, falla aquí
  /// (al importarlo) y no a mitad de pintar el mapa.
  void checkAll() {
    for (final s in tilesets) {
      for (final key in s._raw.keys) {
        s.tile(key >> 16, key & 0xFFFF);
      }
      s._decoded.clear(); // no se queda en memoria: se decodifica al mirar
    }
  }

  /// Todos los puntos de los tipos [kinds] (p. ej. los de emergencia), con su
  /// posición. Recorre el paquete entero sin guardar teselas: se llama una vez.
  List<MapPoint> pointsOf(Set<int> kinds) {
    final out = <MapPoint>[];
    for (final s in tilesets) {
      if (!s.kinds.any(kinds.contains)) continue;
      final n = s.tilesPerSide;
      for (final MapEntry(:key, :value) in s._raw.entries) {
        final t = MapTileset._decodeTile(key >> 16, key & 0xFFFF, value);
        for (final p in t.places) {
          if (!kinds.contains(p.kind)) continue;
          out.add(MapPoint(p.kind, p.name, Geo.fromMercator((t.x + p.x / s.extent) / n, (t.y + p.y / s.extent) / n)));
        }
      }
    }
    return out;
  }

  /// Puntos de emergencia del paquete (se calculan la primera vez que se piden).
  late final List<MapPoint> emergencyPoints = pointsOf(MapKind.emergency);

  /// Mientras llega una tesela (mapas que se cargan al mirar), otra de menos
  /// zoom que cubra su sitio. Los mapas de archivo lo tienen todo: null.
  (MapTileset, MapTile)? standIn(MapTileset set, int x, int y) => null;

  /// El nivel más detallado que tiene [kind] y vale para [zoom].
  MapTileset? tilesetFor(int kind, double zoom) {
    MapTileset? best;
    for (final s in tilesets) {
      if (!s.kinds.contains(kind) || s.minZoom > zoom) continue;
      if (best == null || s.minZoom > best.minZoom) best = s;
    }
    return best;
  }

  /// ¿Hay tierra en este punto (Mercator 0..1)? Útil para tests y para avisos.
  bool isLand(double mx, double my, {double zoom = 20}) {
    bool inside(int kind) {
      final set = tilesetFor(kind, zoom);
      if (set == null) return false;
      final n = set.tilesPerSide;
      final tx = (mx * n).floor().clamp(0, n - 1);
      final ty = (my * n).floor().clamp(0, n - 1);
      final tile = set.tile(tx, ty);
      if (tile == null) return false;
      final px = (mx * n - tx) * set.extent;
      final py = (my * n - ty) * set.extent;
      var odd = false;
      for (final ring in tile.parts[kind] ?? const <Int32List>[]) {
        for (var i = 0, j = ring.length - 2; i < ring.length; j = i, i += 2) {
          final xi = ring[i], yi = ring[i + 1], xj = ring[j], yj = ring[j + 1];
          if ((yi > py) != (yj > py) && px < (xj - xi) * (py - yi) / (yj - yi) + xi) odd = !odd;
        }
      }
      return odd;
    }

    return inside(MapKind.land) && !inside(MapKind.lake);
  }
}

class _Reader {
  _Reader(this.data);
  final Uint8List data;
  int pos = 0;

  int u8() {
    if (pos >= data.length) throw const FormatException('Archivo cortado');
    return data[pos++];
  }

  int u16le() => u8() | u8() << 8;
  int get remaining => data.length - pos;
  Uint8List bytes(int n) {
    if (pos + n > data.length) throw const FormatException('Archivo cortado');
    final out = Uint8List.sublistView(data, pos, pos + n);
    pos += n;
    return out;
  }

  int varint() {
    var result = 0, shift = 0;
    while (true) {
      if (shift > 35) throw const FormatException('Número mal codificado');
      final b = u8();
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
