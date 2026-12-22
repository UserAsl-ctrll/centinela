import 'dart:io' show zlib;
import 'dart:math';
import 'dart:typed_data';

import 'geo.dart';

/// Rejilla de alturas de un paquete de zona (sección `DEM1`, ver
/// tool/trailpack/build_trail_pack.py): celdas de 3″ (~90 m) del modelo
/// Copernicus GLO-30. Sirve para la altitud de cualquier punto, el perfil y la
/// línea de visión, y el sombreado del relieve. Todo sin red.
class ElevationGrid {
  ElevationGrid(this.cols, this.rows, this.west, this.south, this.east, this.north, this.heights)
    : assert(heights.length == cols * rows);
  final int cols, rows;

  /// Bordes de la rejilla (no centros de celda), en grados.
  final double west, south, east, north;

  /// Metros, por filas de norte a sur.
  final Int16List heights;

  double get cellLon => (east - west) / cols;
  double get cellLat => (north - south) / rows;

  /// Lee la sección completa, desde la marca 'DEM1'. Lanza [FormatException].
  static ElevationGrid parse(Uint8List data) {
    if (data.length < 4 + 4 + 32 + 4 || String.fromCharCodes(data.sublist(0, 4)) != 'DEM1') {
      throw const FormatException('Rejilla de alturas dañada');
    }
    final b = ByteData.sublistView(data);
    final cols = b.getUint16(4, Endian.little), rows = b.getUint16(6, Endian.little);
    final w = b.getFloat64(8, Endian.little), s = b.getFloat64(16, Endian.little);
    final e = b.getFloat64(24, Endian.little), n = b.getFloat64(32, Endian.little);
    final len = b.getUint32(40, Endian.little);
    if (cols == 0 || rows == 0 || 44 + len > data.length || !(w < e && s < n)) {
      throw const FormatException('Rejilla de alturas dañada');
    }
    final List<int> raw;
    try {
      raw = zlib.decode(Uint8List.sublistView(data, 44, 44 + len));
    } on Object {
      throw const FormatException('Rejilla de alturas dañada');
    }
    if (raw.length != cols * rows * 2) throw const FormatException('Rejilla de alturas dañada');
    final d = ByteData.sublistView(Uint8List.fromList(raw));
    final h = Int16List(cols * rows);
    // Deshace las diferencias: cada valor respecto al de su izquierda; el
    // primero de cada fila, respecto al primero de la anterior.
    var first = 0;
    for (var r = 0; r < rows; r++) {
      var v = first + d.getInt16((r * cols) * 2, Endian.little);
      first = v;
      h[r * cols] = v;
      for (var c = 1; c < cols; c++) {
        v += d.getInt16((r * cols + c) * 2, Endian.little);
        h[r * cols + c] = v;
      }
    }
    return ElevationGrid(cols, rows, w, s, e, n, h);
  }

  /// Tamaño de la sección en bytes, para saltarla al leer el paquete.
  static int sectionLength(Uint8List data) => 44 + ByteData.sublistView(data).getUint32(40, Endian.little);

  bool covers(GeoPoint p) => p.lon >= west && p.lon <= east && p.lat >= south && p.lat <= north;

  int heightAt(int col, int row) => heights[row.clamp(0, rows - 1) * cols + col.clamp(0, cols - 1)];

  /// Altura interpolada (bilineal entre los centros de celda), o null fuera.
  double? at(GeoPoint p) {
    if (!covers(p)) return null;
    final fx = (p.lon - west) / cellLon - 0.5, fy = (north - p.lat) / cellLat - 0.5;
    final x0 = fx.floor(), y0 = fy.floor();
    final tx = fx - x0, ty = fy - y0;
    final a = heightAt(x0, y0), b = heightAt(x0 + 1, y0);
    final c = heightAt(x0, y0 + 1), d = heightAt(x0 + 1, y0 + 1);
    return (a * (1 - tx) + b * tx) * (1 - ty) + (c * (1 - tx) + d * tx) * ty;
  }
}

/// El relieve de todos los paquetes instalados.
class Terrain {
  const Terrain(this.grids);
  final List<ElevationGrid> grids;

  bool get isEmpty => grids.isEmpty;

  /// Altura del terreno en [p], o null si ningún paquete la tiene.
  double? at(GeoPoint p) {
    for (final g in grids) {
      final h = g.at(p);
      if (h != null) return h;
    }
    return null;
  }

  /// Perfil en línea recta de [from] a [to]. Null si algún tramo queda fuera
  /// de los paquetes (un perfil a medias engañaría).
  Profile? profile(GeoPoint from, GeoPoint to) {
    final total = Geo.distanceM(from, to);
    final n = (total / 45).round().clamp(2, 400);
    final brg = Geo.bearingDeg(from, to);
    final pts = <(double, double)>[];
    for (var i = 0; i <= n; i++) {
      final d = total * i / n;
      final h = at(i == n ? to : Geo.destination(from, d, brg));
      if (h == null) return null;
      pts.add((d, h));
    }
    return Profile(pts);
  }
}

/// Lo que dice el perfil del terreno entre dos puntos.
class Profile {
  Profile(this.points) : assert(points.length >= 2) {
    var up = 0.0, down = 0.0, lo = double.infinity, hi = -double.infinity;
    for (var i = 0; i < points.length; i++) {
      final h = points[i].$2;
      lo = min(lo, h);
      hi = max(hi, h);
      if (i == 0) continue;
      final dh = h - points[i - 1].$2;
      if (dh > 0) {
        up += dh;
      } else {
        down -= dh;
      }
    }
    ascentM = up;
    descentM = down;
    minM = lo;
    maxM = hi;
  }

  /// (distancia desde el inicio, altura) en metros.
  final List<(double, double)> points;
  late final double ascentM, descentM, minM, maxM;

  double get lengthM => points.last.$1;

  /// Minutos andando con la función de Tobler (más lento cuesta arriba y en
  /// bajadas fuertes), ajustada para que en llano salga lo mismo que el resto
  /// de Centinela (4 km/h y un 30 % más de camino que la línea recta).
  int get walkMinutes {
    var hours = 0.0;
    for (var i = 1; i < points.length; i++) {
      final dx = points[i].$1 - points[i - 1].$1;
      if (dx <= 0) continue;
      final slope = (points[i].$2 - points[i - 1].$2) / dx;
      final kmh = Geo.walkKmh / _toblerFlat * 6 * exp(-3.5 * (slope + 0.05).abs());
      hours += dx * Geo.pathFactor / 1000 / kmh;
    }
    return (hours * 60).round();
  }

  static final _toblerFlat = 6 * exp(-3.5 * 0.05);

  /// ¿Se ve [to] desde [from]? Ojos a 1,7 m del suelo en los dos extremos,
  /// con la curvatura de la Tierra y la refracción normal (k = 0,13).
  Sight get sight {
    final total = lengthM;
    final a = points.first.$2 + eyeM, b = points.last.$2 + eyeM;
    for (var i = 1; i < points.length - 1; i++) {
      final (d, h) = points[i];
      final line = a + (b - a) * d / total;
      final drop = d * (total - d) * (1 - 0.13) / (2 * Geo.earthRadiusM);
      if (h + drop > line) return Sight(false, blockedAtM: d, blockedHeightM: h);
    }
    return const Sight(true);
  }

  static const eyeM = 1.7;
}

/// Línea de visión: si se ve y, si no, dónde la tapa el terreno.
class Sight {
  const Sight(this.visible, {this.blockedAtM, this.blockedHeightM});
  final bool visible;
  final double? blockedAtM;
  final double? blockedHeightM;
}
