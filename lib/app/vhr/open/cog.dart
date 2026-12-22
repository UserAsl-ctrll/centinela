/// Lector de GeoTIFF por rangos HTTP: lee solo la cabecera y las teselas (o
/// tiras) que tocan el recuadro, del overview adecuado, sin bajar el archivo.
///
/// Admite:
///  - TIFF clásico y BigTIFF, en los dos órdenes de bytes;
///  - COG en teselas con overviews y GeoTIFF en tiras (de estas se leen solo
///    las del recuadro; si no van comprimidas, solo las columnas que hacen
///    falta de cada fila);
///  - compresión ninguna, Deflate, LZW y PackBits, con predictor horizontal
///    (2) o de coma flotante (3);
///  - muestras de 8, 16, 32 y 64 bits, enteras con o sin signo y flotantes;
///  - bandas intercaladas o en planos separados;
///  - georreferencia en EPSG:4326 (o cualquier geográfica) y en UTM (WGS84
///    32601–32660 y 32701–32760, ETRS89 25828–25838, NAD83 26901–26923).
///
/// Lo que sale es el recuadro en una rejilla lat/lon con el norte arriba
/// (aunque el archivo venga girado, como los GEC de Umbra), de unos 2048 px
/// de lado como mucho y con píxeles cuadrados en metros. El radar se pasa a
/// dB y se estira por percentiles; el óptico de 8 bits va tal cual y el de
/// más bits se estira por percentiles.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../../../core/vhr.dart';
import '../../../modules/watch/net.dart';

class CogError implements Exception {
  const CogError(this.message);
  final String message;

  @override
  String toString() => message;
}

// ───────────────────────────────────────────────────────────── Rangos ──

/// Lee bytes de un archivo remoto con cabeceras Range. La cabecera del TIFF
/// se guarda por bloques; las teselas se piden tal cual.
class RangeReader {
  RangeReader(this.net, this.uri, {this.block = 64 * 1024});

  final WatchNet net;
  final Uri uri;
  final int block;

  /// Peticiones hechas y bytes recibidos (para el tope de datos y las pruebas).
  int requests = 0;
  int bytesRead = 0;

  final _blocks = <int, Uint8List>{};
  int? _eof;

  /// Los bytes del archivo desde start (length como mucho: puede llegar
  /// menos al final del archivo).
  Future<Uint8List> fetch(int start, int length) async {
    if (length <= 0) return Uint8List(0);
    final end = start + length - 1;
    requests++;
    final b = await net.bytes(uri, accept: '*/*', headers: {'Range': 'bytes=$start-$end'});
    bytesRead += b.length;
    if (b.length > length) {
      // El servidor no hizo caso del rango y mandó el archivo entero.
      _eof = b.length;
      if (start >= b.length) return Uint8List(0);
      return Uint8List.sublistView(b, start, math.min(b.length, start + length));
    }
    if (b.length < length) _eof = start + b.length;
    return b;
  }

  /// length bytes desde offset, por bloques guardados (para la cabecera, los
  /// IFD y las tablas de teselas).
  Future<ByteData> read(int offset, int length) async {
    final first = offset ~/ block, last = (offset + length - 1) ~/ block;
    var i = first;
    while (i <= last) {
      if (_blocks.containsKey(i)) {
        i++;
        continue;
      }
      var j = i;
      while (j + 1 <= last && !_blocks.containsKey(j + 1)) {
        j++;
      }
      final eof = _eof;
      if (eof != null && i * block >= eof) throw const CogError('El GeoTIFF está cortado.');
      final data = await fetch(i * block, (j - i + 1) * block);
      for (var k = i; k <= j; k++) {
        final s = (k - i) * block;
        if (s >= data.length) {
          _blocks[k] = Uint8List(0);
        } else {
          _blocks[k] = Uint8List.sublistView(data, s, math.min(data.length, s + block));
        }
      }
      i = j + 1;
    }
    final out = Uint8List(length);
    var pos = 0;
    for (var k = first; k <= last; k++) {
      final b = _blocks[k]!;
      final from = k == first ? offset - k * block : 0;
      final avail = b.length - from;
      if (avail <= 0) throw const CogError('El GeoTIFF está cortado.');
      final n = math.min(avail, length - pos);
      out.setRange(pos, pos + n, b, from);
      pos += n;
      if (pos >= length) break;
    }
    if (pos < length) throw const CogError('El GeoTIFF está cortado.');
    return ByteData.sublistView(out);
  }
}

// ─────────────────────────────────────────────────────────────── UTM ──

/// UTM sobre WGS84 (fórmulas de Snyder; error de milímetros dentro de la
/// zona y de pocos metros a un par de grados fuera).
abstract final class Utm {
  static const _a = 6378137.0;
  static const _f = 1 / 298.257223563;
  static const _k0 = 0.9996;
  static const _e2 = _f * (2 - _f);
  static const _ep2 = _e2 / (1 - _e2);

  static int zoneOf(double lon) => ((lon + 180) / 6).floor().clamp(0, 59) + 1;

  static double _lon0(int zone) => ((zone - 1) * 6 - 180 + 3) * math.pi / 180;

  /// (este, norte) en metros.
  static (double, double) forward(double lat, double lon, int zone, {bool south = false}) {
    final phi = lat * math.pi / 180, lam = lon * math.pi / 180;
    final sinP = math.sin(phi), cosP = math.cos(phi), tanP = math.tan(phi);
    final n = _a / math.sqrt(1 - _e2 * sinP * sinP);
    final t = tanP * tanP;
    final c = _ep2 * cosP * cosP;
    final a = cosP * (lam - _lon0(zone));
    const e4 = _e2 * _e2, e6 = e4 * _e2;
    final m =
        _a *
        ((1 - _e2 / 4 - 3 * e4 / 64 - 5 * e6 / 256) * phi -
            (3 * _e2 / 8 + 3 * e4 / 32 + 45 * e6 / 1024) * math.sin(2 * phi) +
            (15 * e4 / 256 + 45 * e6 / 1024) * math.sin(4 * phi) -
            (35 * e6 / 3072) * math.sin(6 * phi));
    final a2 = a * a, a3 = a2 * a, a4 = a3 * a, a5 = a4 * a, a6 = a5 * a;
    final x = _k0 * n * (a + (1 - t + c) * a3 / 6 + (5 - 18 * t + t * t + 72 * c - 58 * _ep2) * a5 / 120) + 500000;
    var y =
        _k0 *
        (m +
            n *
                tanP *
                (a2 / 2 +
                    (5 - t + 9 * c + 4 * c * c) * a4 / 24 +
                    (61 - 58 * t + t * t + 600 * c - 330 * _ep2) * a6 / 720));
    if (south) y += 10000000;
    return (x, y);
  }

  /// (lat, lon) en grados.
  static (double, double) inverse(double x, double y, int zone, {bool south = false}) {
    final xx = x - 500000;
    final yy = south ? y - 10000000 : y;
    const e4 = _e2 * _e2, e6 = e4 * _e2;
    final mu = yy / _k0 / (_a * (1 - _e2 / 4 - 3 * e4 / 64 - 5 * e6 / 256));
    final s = math.sqrt(1 - _e2);
    final e1 = (1 - s) / (1 + s);
    final p1 =
        mu +
        (3 * e1 / 2 - 27 * math.pow(e1, 3) / 32) * math.sin(2 * mu) +
        (21 * e1 * e1 / 16 - 55 * math.pow(e1, 4) / 32) * math.sin(4 * mu) +
        (151 * math.pow(e1, 3) / 96) * math.sin(6 * mu) +
        (1097 * math.pow(e1, 4) / 512) * math.sin(8 * mu);
    final sinP = math.sin(p1), cosP = math.cos(p1), tanP = math.tan(p1);
    final n1 = _a / math.sqrt(1 - _e2 * sinP * sinP);
    final t1 = tanP * tanP;
    final c1 = _ep2 * cosP * cosP;
    final r1 = _a * (1 - _e2) / math.pow(1 - _e2 * sinP * sinP, 1.5);
    final d = xx / (n1 * _k0);
    final d2 = d * d, d3 = d2 * d, d4 = d3 * d, d5 = d4 * d, d6 = d5 * d;
    final lat =
        p1 -
        (n1 * tanP / r1) *
            (d2 / 2 -
                (5 + 3 * t1 + 10 * c1 - 4 * c1 * c1 - 9 * _ep2) * d4 / 24 +
                (61 + 90 * t1 + 298 * c1 + 45 * t1 * t1 - 252 * _ep2 - 3 * c1 * c1) * d6 / 720);
    final lon =
        _lon0(zone) +
        (d - (1 + 2 * t1 + c1) * d3 / 6 + (5 - 2 * c1 + 28 * t1 - 3 * c1 * c1 + 8 * _ep2 + 24 * t1 * t1) * d5 / 120) /
            cosP;
    return (lat * 180 / math.pi, lon * 180 / math.pi);
  }
}

// ──────────────────────────────────────────────────── Georreferencia ──

/// Sistema de coordenadas del archivo: geográfico (lon, lat) o UTM.
class GeoCrs {
  const GeoCrs.geographic(this.epsg) : zone = 0, south = false;
  const GeoCrs.utm(this.epsg, this.zone, {this.south = false});

  final int epsg;

  /// Zona UTM (0 si es geográfico).
  final int zone;
  final bool south;

  bool get isUtm => zone > 0;

  /// Del EPSG; null si no se admite.
  static GeoCrs? fromEpsg(int epsg) {
    if (epsg == 4326 || epsg == 4258 || epsg == 4269 || epsg == 4979 || epsg == 4283 || epsg == 4167) {
      return GeoCrs.geographic(epsg);
    }
    if (epsg >= 32601 && epsg <= 32660) return GeoCrs.utm(epsg, epsg - 32600);
    if (epsg >= 32701 && epsg <= 32760) return GeoCrs.utm(epsg, epsg - 32700, south: true);
    if (epsg >= 25828 && epsg <= 25838) return GeoCrs.utm(epsg, epsg - 25800);
    if (epsg >= 26901 && epsg <= 26923) return GeoCrs.utm(epsg, epsg - 26900);
    return null;
  }

  /// (x, y) del sistema: (lon, lat) o (este, norte).
  (double, double) project(double lat, double lon) =>
      isUtm ? Utm.forward(lat, lon, zone, south: south) : (lon, lat);

  /// (lat, lon).
  (double, double) unproject(double x, double y) => isUtm ? Utm.inverse(x, y, zone, south: south) : (y, x);
}

/// Transformación afín píxel → sistema: X = c + a·col + b·fila;
/// Y = f + d·col + e·fila (col y fila en píxeles, esquina del píxel).
class GeoTransform {
  const GeoTransform(this.a, this.b, this.c, this.d, this.e, this.f);
  final double a, b, c, d, e, f;

  (double, double) apply(double col, double row) => (c + a * col + b * row, f + d * col + e * row);

  (double, double) invert(double x, double y) {
    final det = a * e - b * d;
    if (det == 0) throw const CogError('Georreferencia degenerada.');
    final dx = x - c, dy = y - f;
    return ((e * dx - b * dy) / det, (-d * dx + a * dy) / det);
  }

  /// Tamaño del píxel en las unidades del sistema.
  double get pixelX => math.sqrt(a * a + d * d);
  double get pixelY => math.sqrt(b * b + e * e);
}

// ──────────────────────────────────────────────────────────────── IFD ──

/// Una tabla de enteros del TIFF (desplazamientos o tamaños de teselas): se
/// lee por trozos, solo lo que hace falta.
class TiffArray {
  TiffArray.inline(List<int> v) : values = v, offset = 0, count = v.length, type = 4;
  TiffArray.remote(this.offset, this.count, this.type) : values = null;

  final List<int>? values;
  final int offset;
  final int count;
  final int type;

  int get _size => switch (type) {
    3 => 2,
    16 => 8,
    _ => 4,
  };

  Future<List<int>> slice(RangeReader r, bool little, int from, int n) async {
    if (from < 0 || from + n > count) throw const CogError('Tabla de teselas incompleta.');
    final v = values;
    if (v != null) return v.sublist(from, from + n);
    final bd = await r.read(offset + from * _size, n * _size);
    final e = little ? Endian.little : Endian.big;
    return [
      for (var i = 0; i < n; i++)
        switch (type) {
          3 => bd.getUint16(i * 2, e),
          16 => bd.getUint64(i * 8, e),
          _ => bd.getUint32(i * 4, e),
        },
    ];
  }
}

/// Un IFD (la imagen completa o un overview).
class TiffIfd {
  TiffIfd._({
    required this.width,
    required this.height,
    required this.bits,
    required this.samples,
    required this.format,
    required this.compression,
    required this.predictor,
    required this.planar,
    required this.photometric,
    required this.subfile,
    required this.tileWidth,
    required this.tileHeight,
    required this.rowsPerStrip,
    required this.offsets,
    required this.counts,
    this.nodata,
    this.jpegTables,
  });

  final int width, height;

  /// Bits por muestra (se exige el mismo en todas las bandas).
  final int bits;
  final int samples;

  /// 1 entero sin signo, 2 con signo, 3 coma flotante.
  final int format;
  final int compression;
  final int predictor;

  /// 1 intercaladas, 2 planos separados.
  final int planar;
  final int photometric;
  final int subfile;

  /// 0 si va en tiras.
  final int tileWidth, tileHeight;
  final int rowsPerStrip;
  final TiffArray offsets, counts;
  final double? nodata;
  final Uint8List? jpegTables;

  bool get tiled => tileWidth > 0 && tileHeight > 0;
  bool get isMask => subfile & 4 != 0 || photometric == 4;

  /// Ancho y alto de cada trozo (tesela o tira).
  int get chunkWidth => tiled ? tileWidth : width;
  int get chunkHeight => tiled ? tileHeight : math.min(rowsPerStrip, height);
  int get across => tiled ? (width + tileWidth - 1) ~/ tileWidth : 1;
  int get down => tiled ? (height + tileHeight - 1) ~/ tileHeight : (height + rowsPerStrip - 1) ~/ rowsPerStrip;
  int get perPlane => across * down;
  int get bytesPerSample => bits ~/ 8;

  /// Muestras por píxel dentro de cada trozo.
  int get chunkSamples => planar == 2 ? 1 : samples;

  String get describe =>
      '${width}x$height, $samples banda(s) de $bits bits (${const {1: 'uint', 2: 'int', 3: 'float'}[format] ?? '?'}), '
      'compresión $compression, ${tiled ? 'teselas ${tileWidth}x$tileHeight' : 'tiras de $rowsPerStrip filas'}';
}

/// Un GeoTIFF abierto: sus IFD (de más a menos resolución) y su
/// georreferencia.
class GeoTiff {
  GeoTiff._(this.reader, this.little, this.levels, this.crs, this.transform);

  final RangeReader reader;
  final bool little;

  /// La imagen completa primero y luego los overviews (sin máscaras).
  final List<TiffIfd> levels;
  final GeoCrs crs;

  /// De la imagen completa.
  final GeoTransform transform;

  TiffIfd get full => levels.first;

  /// Abre el archivo leyendo solo la cabecera y los IFD.
  static Future<GeoTiff> open(WatchNet net, Uri uri) async {
    final r = RangeReader(net, uri);
    final head = await r.read(0, 16);
    final b0 = head.getUint8(0), b1 = head.getUint8(1);
    final bool little;
    if (b0 == 0x49 && b1 == 0x49) {
      little = true;
    } else if (b0 == 0x4d && b1 == 0x4d) {
      little = false;
    } else {
      throw const CogError('No es un GeoTIFF.');
    }
    final e = little ? Endian.little : Endian.big;
    final magic = head.getUint16(2, e);
    final big = magic == 43;
    if (magic != 42 && !big) throw const CogError('No es un GeoTIFF.');
    var off = big ? head.getUint64(8, e) : head.getUint32(4, e);

    final ifds = <_RawIfd>[];
    final seen = <int>{};
    while (off != 0 && ifds.length < 64 && seen.add(off)) {
      final raw = await _RawIfd.read(r, off, little, big);
      ifds.add(raw);
      off = raw.next;
    }
    if (ifds.isEmpty) throw const CogError('El GeoTIFF no tiene imágenes.');

    final levels = <TiffIfd>[];
    for (final raw in ifds) {
      final ifd = await raw.toIfd(r, little);
      if (ifd == null || ifd.isMask) continue;
      if (levels.isNotEmpty && (ifd.width > levels.first.width || ifd.samples != levels.first.samples)) continue;
      levels.add(ifd);
    }
    if (levels.isEmpty) throw const CogError('El GeoTIFF no tiene una imagen legible.');
    levels.sort((a, b) => b.width.compareTo(a.width));
    final (crs, tr) = await ifds.first.georef(r, little);
    return GeoTiff._(r, little, levels, crs, tr);
  }

  /// Transformación de un nivel (los overviews cubren lo mismo con menos
  /// píxeles).
  GeoTransform transformOf(TiffIfd level) {
    final sx = full.width / level.width, sy = full.height / level.height;
    final t = transform;
    return GeoTransform(t.a * sx, t.b * sy, t.c, t.d * sx, t.e * sy, t.f);
  }

  /// El recuadro en lat/lon que cubre toda la imagen.
  VhrAoi get bounds => _boundsOf(transform, 0, 0, full.width.toDouble(), full.height.toDouble());

  VhrAoi _boundsOf(GeoTransform t, double c0, double r0, double c1, double r1) {
    var s = double.infinity, w = double.infinity, n = -double.infinity, ea = -double.infinity;
    for (var i = 0; i <= 4; i++) {
      final f = i / 4;
      for (final (c, r) in [
        (c0 + (c1 - c0) * f, r0),
        (c0 + (c1 - c0) * f, r1),
        (c0, r0 + (r1 - r0) * f),
        (c1, r0 + (r1 - r0) * f),
      ]) {
        final (x, y) = t.apply(c, r);
        final (lat, lon) = crs.unproject(x, y);
        s = math.min(s, lat);
        n = math.max(n, lat);
        w = math.min(w, lon);
        ea = math.max(ea, lon);
      }
    }
    return VhrAoi(south: s, west: w, north: n, east: ea);
  }

  /// Píxeles (columna y fila mínimas y máximas) de la imagen completa que
  /// cubren un recuadro en lat/lon.
  (double, double, double, double) _pixelBox(VhrAoi box) {
    var c0 = double.infinity, r0 = double.infinity, c1 = -double.infinity, r1 = -double.infinity;
    for (var i = 0; i <= 4; i++) {
      final f = i / 4;
      for (final (lat, lon) in [
        (box.south, box.west + (box.east - box.west) * f),
        (box.north, box.west + (box.east - box.west) * f),
        (box.south + (box.north - box.south) * f, box.west),
        (box.south + (box.north - box.south) * f, box.east),
      ]) {
        final (x, y) = crs.project(lat, lon);
        final (c, r) = transform.invert(x, y);
        c0 = math.min(c0, c);
        c1 = math.max(c1, c);
        r0 = math.min(r0, r);
        r1 = math.max(r1, r);
      }
    }
    final fw = full.width.toDouble(), fh = full.height.toDouble();
    return (c0.clamp(0.0, fw), r0.clamp(0.0, fh), c1.clamp(0.0, fw), r1.clamp(0.0, fh));
  }

  /// Metros por píxel de una transformación.
  double metersOf(GeoTransform t) {
    if (crs.isUtm) return math.max(t.pixelX, t.pixelY);
    final (lat, _) = crs.unproject(t.c, t.f);
    final mx = t.pixelX * 111320 * math.max(0.05, math.cos(lat * math.pi / 180));
    final my = t.pixelY * 110574;
    return math.max(mx, my);
  }

  /// La ventana del recuadro:
  ///  - el nivel más grueso cuyo recorte aún mide unos [target] px de lado
  ///    (o la imagen completa si ni así llega);
  ///  - si no hay overview y el recorte pasa de 2 × [target], solo la parte
  ///    central que cabe;
  ///  - la salida, en una rejilla lat/lon (norte arriba) de [target] px como
  ///    mucho, con píxeles cuadrados en metros.
  CogWindow window(VhrAoi aoi, {int target = 2048}) {
    final b = bounds;
    var box = VhrAoi(
      south: math.max(aoi.south, b.south),
      west: math.max(aoi.west, b.west),
      north: math.min(aoi.north, b.north),
      east: math.min(aoi.east, b.east),
    );
    if (box.north <= box.south || box.east <= box.west) throw const CogError('El recuadro cae fuera de la imagen.');
    final (c0, r0, c1, r1) = _pixelBox(box);
    if (c1 - c0 < 0.5 || r1 - r0 < 0.5) throw const CogError('El recuadro cae fuera de la imagen.');

    var level = 0;
    for (var i = 1; i < levels.length; i++) {
      final l = levels[i];
      final side = math.max((c1 - c0) * l.width / full.width, (r1 - r0) * l.height / full.height);
      if (side >= target * 0.75) level = i;
    }
    final l = levels[level];
    final lt = transformOf(l);
    final sx = l.width / full.width, sy = l.height / full.height;
    var lc0 = (c0 * sx).floor().clamp(0, l.width - 1), lr0 = (r0 * sy).floor().clamp(0, l.height - 1);
    var lc1 = (c1 * sx).ceil().clamp(lc0 + 1, l.width), lr1 = (r1 * sy).ceil().clamp(lr0 + 1, l.height);
    final maxSide = target * 2;
    if (lc1 - lc0 > maxSide || lr1 - lr0 > maxSide) {
      if (lc1 - lc0 > maxSide) {
        lc0 = (lc0 + lc1) ~/ 2 - maxSide ~/ 2;
        lc1 = lc0 + maxSide;
      }
      if (lr1 - lr0 > maxSide) {
        lr0 = (lr0 + lr1) ~/ 2 - maxSide ~/ 2;
        lr1 = lr0 + maxSide;
      }
      final cut = _boundsOf(lt, lc0.toDouble(), lr0.toDouble(), lc1.toDouble(), lr1.toDouble());
      box = VhrAoi(
        south: math.max(box.south, cut.south),
        west: math.max(box.west, cut.west),
        north: math.min(box.north, cut.north),
        east: math.min(box.east, cut.east),
      );
    }
    final w = lc1 - lc0, h = lr1 - lr0;
    final step = math.max(1, (math.max(w, h) / target).round());
    final midLat = (box.south + box.north) / 2;
    final wm = (box.east - box.west) * 111320 * math.max(0.05, math.cos(midLat * math.pi / 180));
    final hm = (box.north - box.south) * 110574;
    final res = metersOf(lt);
    var ow = math.max(1, (wm / res).round()), oh = math.max(1, (hm / res).round());
    final scale = math.min(1.0, target / math.max(ow, oh));
    ow = math.max(1, (ow * scale).round());
    oh = math.max(1, (oh * scale).round());
    return CogWindow(
      level: level,
      col: lc0,
      row: lr0,
      width: w,
      height: h,
      step: step,
      outWidth: ow,
      outHeight: oh,
      aoi: box,
      metersPerPixel: math.max(math.max(wm / ow, hm / oh), res),
      transform: lt,
      crs: crs,
    );
  }

  /// La imagen entera (por ejemplo, un chip de EarthView).
  CogWindow whole({int target = 2048}) => window(bounds, target: target);

  /// Bytes que pediría [fetch] (sin contar las tablas de teselas).
  Future<int> estimate(CogWindow win) async => (await _requests(win)).fold<int>(0, (s, q) => s + q.length);

  Future<List<_ChunkReq>> _requests(CogWindow win) async {
    final l = levels[win.level];
    if (!const {1, 5, 7, 8, 32773, 32946}.contains(l.compression)) {
      throw CogError('Compresión TIFF no admitida (${l.compression}).');
    }
    if (!const {8, 16, 32, 64}.contains(l.bits)) throw CogError('Muestras de ${l.bits} bits no admitidas.');
    if (l.compression == 7 && l.bits != 8) throw const CogError('JPEG de más de 8 bits no admitido.');
    final planes = l.planar == 2 ? _bandsFor(l) : const [0];
    final reqs = <_ChunkReq>[];
    if (!l.tiled && l.compression == 1) {
      // Tiras sin comprimir: cada fila usada por separado, solo sus columnas.
      final bpp = l.bytesPerSample * l.chunkSamples;
      final rows = [for (var y = 0; y < win.height; y += win.step) win.row + y];
      for (final p in planes) {
        final strips = {for (final y in rows) y ~/ l.rowsPerStrip}.toList()..sort();
        final offs = await _slices(l.offsets, p * l.perPlane, strips);
        for (final y in rows) {
          final s = y ~/ l.rowsPerStrip;
          final start = offs[s]! + ((y - s * l.rowsPerStrip) * l.width + win.col) * bpp;
          reqs.add(_ChunkReq(plane: p, index: y, offset: start, length: win.width * bpp, row: true));
        }
      }
      return reqs;
    }
    final cw = l.chunkWidth, ch = l.chunkHeight;
    final tx0 = win.col ~/ cw, tx1 = (win.col + win.width - 1) ~/ cw;
    final ty0 = win.row ~/ ch, ty1 = (win.row + win.height - 1) ~/ ch;
    // Tiras comprimidas con salto de filas: solo las tiras con filas usadas.
    final used = <int>{
      for (var y = 0; y < win.height; y += win.step) (win.row + y) ~/ ch,
    };
    for (final p in planes) {
      for (var ty = ty0; ty <= ty1; ty++) {
        if (!l.tiled && !used.contains(ty)) continue;
        final from = p * l.perPlane + ty * l.across + tx0;
        final n = tx1 - tx0 + 1;
        final offs = await l.offsets.slice(reader, little, from, n);
        final cnts = await l.counts.slice(reader, little, from, n);
        for (var k = 0; k < n; k++) {
          reqs.add(_ChunkReq(plane: p, index: ty * l.across + tx0 + k, offset: offs[k], length: cnts[k]));
        }
      }
    }
    return reqs;
  }

  /// Entradas sueltas de una tabla, leyendo de una vez las que van seguidas.
  Future<Map<int, int>> _slices(TiffArray a, int base, List<int> sorted) async {
    final out = <int, int>{};
    var i = 0;
    while (i < sorted.length) {
      var j = i;
      while (j + 1 < sorted.length && sorted[j + 1] - sorted[i] < 4096) {
        j++;
      }
      final got = await a.slice(reader, little, base + sorted[i], sorted[j] - sorted[i] + 1);
      for (var k = i; k <= j; k++) {
        out[sorted[k]] = got[sorted[k] - sorted[i]];
      }
      i = j + 1;
    }
    return out;
  }

  /// Baja los trozos (teselas o tiras) que cubren la ventana, uniendo los
  /// rangos cercanos. Con [maxBytes] se niega antes de pedir de más.
  Future<CogChunks> fetch(CogWindow win, {int parallel = 6, int? maxBytes}) async {
    final l = levels[win.level];
    final reqs = await _requests(win);
    final total = reqs.fold<int>(0, (s, q) => s + q.length);
    if (maxBytes != null && total > maxBytes) {
      throw CogError('El recorte pide ${(total / 1048576).toStringAsFixed(1)} MB; el tope es ${(maxBytes / 1048576).toStringAsFixed(0)} MB.');
    }
    // Une rangos cercanos (huecos de menos de 16 KB, hasta 8 MB por petición).
    final sorted = [...reqs.where((q) => q.length > 0)]..sort((a, b) => a.offset.compareTo(b.offset));
    final groups = <(int, int, List<_ChunkReq>)>[];
    for (final q in sorted) {
      if (groups.isNotEmpty) {
        final (start, end, list) = groups.last;
        final qEnd = q.offset + q.length;
        if (q.offset - end <= 16 * 1024 && math.max(end, qEnd) - start <= 8 * 1024 * 1024) {
          list.add(q);
          groups[groups.length - 1] = (start, math.max(end, qEnd), list);
          continue;
        }
      }
      groups.add((q.offset, q.offset + q.length, [q]));
    }
    final data = <_ChunkReq, Uint8List>{};
    var next = 0;
    Future<void> worker() async {
      while (next < groups.length) {
        final (start, end, list) = groups[next++];
        final b = await reader.fetch(start, end - start);
        for (final q in list) {
          final s = q.offset - start;
          if (s + q.length > b.length) throw const CogError('El GeoTIFF está cortado.');
          data[q] = Uint8List.sublistView(b, s, s + q.length);
        }
      }
    }

    await Future.wait([for (var k = 0; k < math.max(1, parallel); k++) worker()]);
    return CogChunks(
      level: CogLevel.of(l, little),
      window: win,
      bands: _bandsFor(l),
      chunks: [for (final q in reqs) (q.plane, q.index, q.row, data[q] ?? Uint8List(0))],
    );
  }

  /// Bandas que se pintan: las tres primeras (RGB) si hay tres o más; si
  /// no, la primera.
  static List<int> _bandsFor(TiffIfd l) => l.samples >= 3 ? const [0, 1, 2] : const [0];
}

class _ChunkReq {
  _ChunkReq({required this.plane, required this.index, required this.offset, required this.length, this.row = false});
  final int plane;

  /// Índice de la tesela o tira dentro de su plano (o la fila, si [row]).
  final int index;
  final int offset;
  final int length;
  final bool row;
}

/// La ventana que se lee y la rejilla de salida.
class CogWindow {
  const CogWindow({
    required this.level,
    required this.col,
    required this.row,
    required this.width,
    required this.height,
    required this.step,
    required this.outWidth,
    required this.outHeight,
    required this.aoi,
    required this.metersPerPixel,
    required this.transform,
    required this.crs,
  });

  /// Nivel (0 = imagen completa).
  final int level;

  /// Píxeles del nivel que se leen.
  final int col, row, width, height;

  /// Se promedia (o se salta, en tiras sin overview) de [step] en [step].
  final int step;

  /// Rejilla de salida en lat/lon, norte arriba.
  final int outWidth, outHeight;

  /// Lo que cubre la salida.
  final VhrAoi aoi;
  final double metersPerPixel;

  /// Del nivel.
  final GeoTransform transform;
  final GeoCrs crs;
}

/// Lo que hace falta para descodificar un nivel en otro hilo (sin el lector).
class CogLevel {
  const CogLevel({
    required this.little,
    required this.width,
    required this.height,
    required this.bits,
    required this.samples,
    required this.format,
    required this.compression,
    required this.predictor,
    required this.planar,
    required this.tiled,
    required this.chunkWidth,
    required this.chunkHeight,
    required this.across,
    this.nodata,
    this.jpegTables,
  });

  factory CogLevel.of(TiffIfd l, bool little) => CogLevel(
    little: little,
    width: l.width,
    height: l.height,
    bits: l.bits,
    samples: l.samples,
    format: l.format,
    compression: l.compression,
    predictor: l.predictor,
    planar: l.planar,
    tiled: l.tiled,
    chunkWidth: l.chunkWidth,
    chunkHeight: l.chunkHeight,
    across: l.across,
    nodata: l.nodata,
    jpegTables: l.jpegTables,
  );

  final bool little;
  final int width, height, bits, samples, format, compression, predictor, planar;
  final bool tiled;
  final int chunkWidth, chunkHeight, across;
  final double? nodata;
  final Uint8List? jpegTables;

  int get chunkSamples => planar == 2 ? 1 : samples;
}

/// Los trozos bajados de una ventana, listos para descodificar (se pueden
/// mandar a otro hilo).
class CogChunks {
  CogChunks({required this.level, required this.window, required this.bands, required this.chunks});
  final CogLevel level;
  final CogWindow window;
  final List<int> bands;

  /// (plano, índice, es fila suelta, bytes).
  final List<(int, int, bool, Uint8List)> chunks;

  /// Descodifica, promedia de [CogWindow.step] en [CogWindow.step] y
  /// remuestrea a la rejilla lat/lon de salida. NaN donde no hay dato.
  CogRaster decode() {
    final l = level;
    final win = window;
    final st = win.step;
    final bw = (win.width + st - 1) ~/ st, bh = (win.height + st - 1) ~/ st;
    final nb = bands.length;
    final sums = [for (var b = 0; b < nb; b++) Float32List(bw * bh)];
    // Como mucho step² muestras por celda (step es 1 o 2 casi siempre).
    final List<int> cnt = st <= 15 ? Uint8List(bw * bh) : Uint16List(bw * bh);
    final nodata = l.nodata;
    final spp = l.chunkSamples;
    final bandOfPlane = {for (var b = 0; b < nb; b++) bands[b]: b};

    bool valid(double v) => !v.isNaN && !v.isInfinite && (nodata == null || v != nodata);

    // Suma una muestra (o un píxel entero) en la celda del búfer.
    void add(int cell, _Samples view, int p, int plane) {
      if (l.planar == 2) {
        final b = bandOfPlane[plane];
        if (b == null) return;
        final v = view.at(p);
        if (!valid(v)) return;
        sums[b][cell] += v;
        if (b == 0) cnt[cell]++;
        return;
      }
      final v0 = view.at(p + bands[0]);
      if (!valid(v0)) return;
      sums[0][cell] += v0;
      for (var b = 1; b < nb; b++) {
        final v = view.at(p + bands[b]);
        sums[b][cell] += v.isNaN ? 0 : v;
      }
      cnt[cell]++;
    }

    for (final (plane, index, isRow, bytes) in chunks) {
      if (bytes.isEmpty) continue;
      if (isRow) {
        final y = index - win.row;
        if (y < 0 || y >= win.height) continue;
        final view = _Samples(bytes, l.bits, l.format, l.little);
        final rowCell = (y ~/ st) * bw;
        for (var x = 0; x < win.width; x++) {
          add(rowCell + x ~/ st, view, x * spp, plane);
        }
        continue;
      }
      final cw = l.chunkWidth;
      final tx = l.tiled ? index % l.across : 0;
      final ty = l.tiled ? index ~/ l.across : index;
      final rows = l.tiled ? l.chunkHeight : math.min(l.chunkHeight, l.height - ty * l.chunkHeight);
      final gx0 = tx * cw, gy0 = ty * l.chunkHeight;
      final y0 = math.max(win.row, gy0), y1 = math.min(win.row + win.height, gy0 + rows);
      final x0 = math.max(win.col, gx0), x1 = math.min(win.col + win.width, gx0 + cw);
      if (y1 <= y0 || x1 <= x0) continue;
      final raw = _decompress(bytes, l, cw * rows * spp * (l.bits ~/ 8));
      _unpredict(raw, l, cw, rows, spp);
      final view = _Samples(raw, l.bits, l.compression == 7 ? 1 : l.format, l.predictor != 3 && l.little);
      for (var gy = y0; gy < y1; gy++) {
        final rowCell = ((gy - win.row) ~/ st) * bw;
        final base = (gy - gy0) * cw;
        for (var gx = x0; gx < x1; gx++) {
          add(rowCell + (gx - win.col) ~/ st, view, (base + gx - gx0) * spp, plane);
        }
      }
    }
    // Medias en el mismo búfer (ahorra memoria con recortes grandes).
    for (var i = 0; i < bw * bh; i++) {
      final c = cnt[i];
      for (var b = 0; b < nb; b++) {
        sums[b][i] = c == 0 ? double.nan : sums[b][i] / c;
      }
    }
    return CogRaster(
      width: win.outWidth,
      height: win.outHeight,
      bands: _resample(sums, bw, bh),
      bits: l.compression == 7 ? 8 : l.bits,
      isFloat: l.format == 3 && l.compression != 7,
    );
  }

  /// De la rejilla del archivo (el búfer) a la rejilla lat/lon de salida.
  /// La correspondencia se calcula en nodos cada 16 px y se interpola entre
  /// ellos; los valores, por bilineal (o el vecino válido más cercano en los
  /// bordes del dato).
  List<Float32List> _resample(List<Float32List> buf, int bw, int bh) {
    final win = window;
    final ow = win.outWidth, oh = win.outHeight;
    const g = 16;
    final ni = ow ~/ g + 2, nj = oh ~/ g + 2;
    final nodeX = Float64List(ni * nj), nodeY = Float64List(ni * nj);
    final a = win.aoi;
    for (var j = 0; j < nj; j++) {
      final py = math.min(j * g, oh).toDouble();
      final lat = a.north - (a.north - a.south) * py / oh;
      for (var i = 0; i < ni; i++) {
        final px = math.min(i * g, ow).toDouble();
        final lon = a.west + (a.east - a.west) * px / ow;
        final (x, y) = win.crs.project(lat, lon);
        final (c, r) = win.transform.invert(x, y);
        nodeX[j * ni + i] = (c - win.col) / win.step;
        nodeY[j * ni + i] = (r - win.row) / win.step;
      }
    }
    final nb = buf.length;
    final out = [for (var b = 0; b < nb; b++) Float32List(ow * oh)..fillRange(0, ow * oh, double.nan)];
    for (var oy = 0; oy < oh; oy++) {
      final py = oy + 0.5;
      final j = math.min(nj - 2, py ~/ g);
      final fy = (py - j * g) / (math.min((j + 1) * g, oh) - j * g);
      for (var ox = 0; ox < ow; ox++) {
        final px = ox + 0.5;
        final i = math.min(ni - 2, px ~/ g);
        final fx = (px - i * g) / (math.min((i + 1) * g, ow) - i * g);
        final k = j * ni + i;
        double lerp(Float64List n) {
          final top = n[k] + (n[k + 1] - n[k]) * fx;
          final bot = n[k + ni] + (n[k + ni + 1] - n[k + ni]) * fx;
          return top + (bot - top) * fy;
        }

        // Centro del píxel del búfer: (x - 0,5, y - 0,5).
        final sx = lerp(nodeX) - 0.5, sy = lerp(nodeY) - 0.5;
        if (sx < -0.5 || sy < -0.5 || sx > bw - 0.5 || sy > bh - 0.5) continue;
        final x0 = sx.floor(), y0 = sy.floor();
        final tx = sx - x0, ty = sy - y0;
        final o = oy * ow + ox;
        for (var b = 0; b < nb; b++) {
          out[b][o] = _bilinear(buf[b], bw, bh, x0, y0, tx, ty);
        }
      }
    }
    return out;
  }

  static double _bilinear(Float32List v, int w, int h, int x0, int y0, double tx, double ty) {
    double at(int x, int y) => x < 0 || y < 0 || x >= w || y >= h ? double.nan : v[y * w + x];
    final a = at(x0, y0), b = at(x0 + 1, y0), c = at(x0, y0 + 1), d = at(x0 + 1, y0 + 1);
    if (!a.isNaN && !b.isNaN && !c.isNaN && !d.isNaN) {
      final top = a + (b - a) * tx, bot = c + (d - c) * tx;
      return top + (bot - top) * ty;
    }
    // En el borde del dato: el vecino válido más cercano.
    final near = [(a, (1 - tx) * (1 - ty)), (b, tx * (1 - ty)), (c, (1 - tx) * ty), (d, tx * ty)].where((e) => !e.$1.isNaN).toList();
    if (near.isEmpty) return double.nan;
    near.sort((p, q) => q.$2.compareTo(p.$2));
    return near.first.$1;
  }
}

/// Muestras de un búfer como double.
class _Samples {
  _Samples(Uint8List b, this.bits, this.format, bool little)
    : bd = ByteData.sublistView(b),
      e = little ? Endian.little : Endian.big;
  final ByteData bd;
  final int bits, format;
  final Endian e;

  double at(int i) {
    switch (bits) {
      case 8:
        if (i >= bd.lengthInBytes) return double.nan;
        return format == 2 ? bd.getInt8(i).toDouble() : bd.getUint8(i).toDouble();
      case 16:
        if (i * 2 + 2 > bd.lengthInBytes) return double.nan;
        return format == 2 ? bd.getInt16(i * 2, e).toDouble() : bd.getUint16(i * 2, e).toDouble();
      case 32:
        if (i * 4 + 4 > bd.lengthInBytes) return double.nan;
        if (format == 3) return bd.getFloat32(i * 4, e);
        return format == 2 ? bd.getInt32(i * 4, e).toDouble() : bd.getUint32(i * 4, e).toDouble();
      case 64:
        if (i * 8 + 8 > bd.lengthInBytes) return double.nan;
        if (format == 3) return bd.getFloat64(i * 8, e);
        return format == 2 ? bd.getInt64(i * 8, e).toDouble() : bd.getUint64(i * 8, e).toDouble();
    }
    return double.nan;
  }
}

// ──────────────────────────────────────────────────── Descompresión ──

Uint8List _decompress(Uint8List src, CogLevel l, int expected) {
  switch (l.compression) {
    case 1:
      return src;
    case 8:
    case 32946:
      try {
        return Uint8List.fromList(zlib.decode(src));
      } on FormatException {
        return Uint8List.fromList(ZLibDecoder(raw: true).convert(src));
      }
    case 5:
      return lzwDecode(src, expected);
    case 32773:
      return packBitsDecode(src, expected);
    case 7:
      return _jpeg(src, l);
  }
  throw CogError('Compresión TIFF no admitida (${l.compression}).');
}

/// JPEG dentro del TIFF: tablas compartidas (JPEGTables) + datos de la
/// tesela; se descodifica a muestras de 8 bits intercaladas.
Uint8List _jpeg(Uint8List src, CogLevel l) {
  var data = src;
  final t = l.jpegTables;
  if (t != null && t.length > 4) {
    final b = BytesBuilder(copy: false)
      ..add(Uint8List.sublistView(t, 0, t.length - 2))
      ..add(Uint8List.sublistView(src, 2));
    data = b.takeBytes();
  }
  final im = img.decodeJpg(data);
  if (im == null) throw const CogError('Tesela JPEG ilegible.');
  final spp = l.chunkSamples;
  final out = Uint8List(l.chunkWidth * l.chunkHeight * spp);
  for (var y = 0; y < math.min(im.height, l.chunkHeight); y++) {
    for (var x = 0; x < math.min(im.width, l.chunkWidth); x++) {
      final p = im.getPixel(x, y);
      final o = (y * l.chunkWidth + x) * spp;
      if (spp >= 3) {
        out[o] = p.r.toInt();
        out[o + 1] = p.g.toInt();
        out[o + 2] = p.b.toInt();
      } else {
        out[o] = p.luminance.toInt();
      }
    }
  }
  return out;
}

/// LZW de TIFF (bits de más a menos significativo, cambio de anchura
/// adelantado).
Uint8List lzwDecode(Uint8List src, int expected) {
  final out = BytesBuilder(copy: false);
  final tab = List<Uint8List?>.filled(4096, null);
  for (var i = 0; i < 256; i++) {
    tab[i] = Uint8List.fromList([i]);
  }
  var width = 9, next = 258;
  Uint8List? prev;
  var bitPos = 0;
  final totalBits = src.length * 8;
  var written = 0;
  while (bitPos + width <= totalBits) {
    var code = 0;
    for (var k = 0; k < width; k++) {
      final byte = src[(bitPos + k) >> 3];
      code = (code << 1) | ((byte >> (7 - ((bitPos + k) & 7))) & 1);
    }
    bitPos += width;
    if (code == 257) break;
    if (code == 256) {
      width = 9;
      next = 258;
      prev = null;
      continue;
    }
    Uint8List entry;
    if (prev == null) {
      final t = tab[code];
      if (t == null) throw const CogError('LZW: código inválido.');
      entry = t;
    } else {
      final t = code < next ? tab[code] : null;
      if (t != null) {
        entry = t;
      } else if (code == next) {
        entry = Uint8List(prev.length + 1)
          ..setRange(0, prev.length, prev)
          ..[prev.length] = prev[0];
      } else {
        throw const CogError('LZW: código inválido.');
      }
      if (next < 4096) {
        tab[next++] = Uint8List(prev.length + 1)
          ..setRange(0, prev.length, prev)
          ..[prev.length] = entry[0];
      }
      if (next + 1 >= (1 << width) && width < 12) width++;
    }
    out.add(entry);
    written += entry.length;
    prev = entry;
    if (expected > 0 && written >= expected) break;
  }
  return out.takeBytes();
}

/// PackBits (Macintosh RLE).
Uint8List packBitsDecode(Uint8List src, int expected) {
  final out = BytesBuilder(copy: false);
  var i = 0;
  while (i < src.length) {
    final n = src[i].toSigned(8);
    i++;
    if (n >= 0) {
      final end = math.min(src.length, i + n + 1);
      out.add(Uint8List.sublistView(src, i, end));
      i = end;
    } else if (n != -128) {
      if (i >= src.length) break;
      out.add(Uint8List(1 - n)..fillRange(0, 1 - n, src[i]));
      i++;
    }
    if (expected > 0 && out.length >= expected) break;
  }
  return out.takeBytes();
}

/// Deshace el predictor. Con el 3 (coma flotante) las muestras quedan en
/// orden big-endian.
void _unpredict(Uint8List raw, CogLevel l, int width, int rows, int spp) {
  if (l.predictor == 2) {
    final bps = l.bits ~/ 8;
    final bd = ByteData.sublistView(raw);
    final e = l.little ? Endian.little : Endian.big;
    final rowSamples = width * spp;
    for (var y = 0; y < rows; y++) {
      final base = y * rowSamples;
      if ((base + rowSamples) * bps > raw.length) break;
      for (var i = spp; i < rowSamples; i++) {
        final p = base + i;
        switch (bps) {
          case 1:
            raw[p] = (raw[p] + raw[p - spp]) & 0xff;
          case 2:
            bd.setUint16(p * 2, (bd.getUint16(p * 2, e) + bd.getUint16((p - spp) * 2, e)) & 0xffff, e);
          case 4:
            bd.setUint32(p * 4, (bd.getUint32(p * 4, e) + bd.getUint32((p - spp) * 4, e)) & 0xffffffff, e);
          case 8:
            bd.setUint64(p * 8, bd.getUint64(p * 8, e) + bd.getUint64((p - spp) * 8, e), e);
        }
      }
    }
  } else if (l.predictor == 3) {
    final bps = l.bits ~/ 8;
    final wc = width * spp;
    final rowBytes = wc * bps;
    final tmp = Uint8List(rowBytes);
    for (var y = 0; y < rows; y++) {
      final base = y * rowBytes;
      if (base + rowBytes > raw.length) break;
      for (var i = spp; i < rowBytes; i++) {
        raw[base + i] = (raw[base + i] + raw[base + i - spp]) & 0xff;
      }
      tmp.setRange(0, rowBytes, raw, base);
      for (var k = 0; k < wc; k++) {
        for (var b = 0; b < bps; b++) {
          raw[base + k * bps + b] = tmp[b * wc + k];
        }
      }
    }
  }
}

// ──────────────────────────────────────────────────────────── Raster ──

/// La ventana descodificada: una o tres bandas en double (NaN = sin dato).
class CogRaster {
  const CogRaster({required this.width, required this.height, required this.bands, required this.bits, required this.isFloat});
  final int width, height;
  final List<Float32List> bands;
  final int bits;
  final bool isFloat;

  /// Fracción de píxeles con dato.
  double get coverage {
    final b = bands.first;
    var n = 0;
    for (final v in b) {
      if (!v.isNaN) n++;
    }
    return b.isEmpty ? 0 : n / b.length;
  }

  /// A una imagen de 8 bits. El radar ([sar]) se pasa a dB (20·log10 de la
  /// amplitud) y se estira entre los percentiles [low] y [high]; el óptico de
  /// 8 bits va tal cual y el de más bits se estira con los mismos
  /// percentiles para las tres bandas (no cambia el color).
  img.Image toImage({required bool sar, double low = 2, double high = 98}) {
    final n = width * height;
    final im = img.Image(width: width, height: height);
    if (sar) {
      final db = Float32List(n);
      for (var i = 0; i < n; i++) {
        final v = bands.first[i].abs();
        db[i] = v.isNaN || v <= 0 ? double.nan : 20 * math.log(v) / math.ln10;
      }
      final (lo, hi) = percentiles([db], low, high);
      for (var i = 0; i < n; i++) {
        final g = _stretch(db[i], lo, hi);
        im.setPixelRgb(i % width, i ~/ width, g, g, g);
      }
      return im;
    }
    final rgb = bands.length >= 3;
    final eight = bits == 8 && !isFloat;
    final (lo, hi) = eight ? (0.0, 255.0) : percentiles(bands, low, high);
    for (var i = 0; i < n; i++) {
      final r = _stretch(bands[0][i], lo, hi);
      final g = rgb ? _stretch(bands[1][i], lo, hi) : r;
      final b = rgb ? _stretch(bands[2][i], lo, hi) : r;
      im.setPixelRgb(i % width, i ~/ width, r, g, b);
    }
    return im;
  }

  static int _stretch(double v, double lo, double hi) {
    if (v.isNaN) return 0;
    if (hi <= lo) return v > lo ? 255 : 0;
    return ((v - lo) / (hi - lo) * 255).round().clamp(0, 255);
  }

  /// Percentiles [low] y [high] (en %) de los valores válidos, con una
  /// muestra de hasta 200 000 valores.
  static (double, double) percentiles(List<Float32List> bands, double low, double high) {
    final total = bands.fold<int>(0, (s, b) => s + b.length);
    final step = math.max(1, total ~/ 200000);
    final vals = <double>[];
    var k = 0;
    for (final b in bands) {
      for (var i = 0; i < b.length; i++, k++) {
        if (k % step != 0) continue;
        final v = b[i];
        if (!v.isNaN && !v.isInfinite) vals.add(v);
      }
    }
    if (vals.isEmpty) return (0, 1);
    vals.sort();
    double at(double p) => vals[((vals.length - 1) * p / 100).round().clamp(0, vals.length - 1)];
    return (at(low), at(high));
  }
}

// ──────────────────────────────────────────────────── IFD en crudo ──

class _Entry {
  const _Entry(this.tag, this.type, this.count, this.valueAt, this.inline);
  final int tag, type, count;

  /// Posición del valor en el archivo (o dentro de la entrada, si [inline]).
  final int valueAt;
  final bool inline;
}

class _RawIfd {
  _RawIfd(this.entries, this.next, this.big, this.inlineData);

  final Map<int, _Entry> entries;
  final int next;
  final bool big;

  /// Los bytes de las entradas (los valores en línea se leen de aquí).
  final ByteData inlineData;

  static const _sizes = {1: 1, 2: 1, 3: 2, 4: 4, 5: 8, 6: 1, 7: 1, 8: 2, 9: 4, 10: 8, 11: 4, 12: 8, 16: 8, 17: 8, 18: 8};

  static Future<_RawIfd> read(RangeReader r, int off, bool little, bool big) async {
    final e = little ? Endian.little : Endian.big;
    final head = await r.read(off, big ? 8 : 2);
    final n = big ? head.getUint64(0, e) : head.getUint16(0, e);
    if (n <= 0 || n > 4096) throw const CogError('IFD del GeoTIFF ilegible.');
    final esz = big ? 20 : 12;
    final psz = big ? 8 : 4;
    final start = off + (big ? 8 : 2);
    final body = await r.read(start, n * esz + psz);
    final entries = <int, _Entry>{};
    for (var i = 0; i < n; i++) {
      final p = i * esz;
      final tag = body.getUint16(p, e);
      final type = body.getUint16(p + 2, e);
      final count = big ? body.getUint64(p + 4, e) : body.getUint32(p + 4, e);
      final vpos = p + (big ? 12 : 8);
      final size = (_sizes[type] ?? 1) * count;
      if (size <= psz) {
        entries[tag] = _Entry(tag, type, count, vpos, true);
      } else {
        entries[tag] = _Entry(tag, type, count, big ? body.getUint64(vpos, e) : body.getUint32(vpos, e), false);
      }
    }
    final next = big ? body.getUint64(n * esz, e) : body.getUint32(n * esz, e);
    return _RawIfd(entries, next, big, body);
  }

  Future<ByteData> _bytes(RangeReader r, _Entry en) async {
    final size = (_sizes[en.type] ?? 1) * en.count;
    if (en.inline) return ByteData.sublistView(inlineData, en.valueAt, en.valueAt + size);
    if (size > 16 * 1024 * 1024) throw const CogError('Etiqueta TIFF demasiado grande.');
    return r.read(en.valueAt, size);
  }

  Future<List<num>?> numbers(RangeReader r, bool little, int tag) async {
    final en = entries[tag];
    if (en == null) return null;
    final bd = await _bytes(r, en);
    final e = little ? Endian.little : Endian.big;
    return [
      for (var i = 0; i < en.count; i++)
        switch (en.type) {
          1 || 7 => bd.getUint8(i),
          6 => bd.getInt8(i),
          3 => bd.getUint16(i * 2, e),
          8 => bd.getInt16(i * 2, e),
          4 => bd.getUint32(i * 4, e),
          9 => bd.getInt32(i * 4, e),
          16 => bd.getUint64(i * 8, e),
          17 => bd.getInt64(i * 8, e),
          11 => bd.getFloat32(i * 4, e),
          12 => bd.getFloat64(i * 8, e),
          5 => bd.getUint32(i * 8, e) / math.max(1, bd.getUint32(i * 8 + 4, e)),
          10 => bd.getInt32(i * 8, e) / math.max(1, bd.getInt32(i * 8 + 4, e)),
          _ => bd.getUint8(i),
        },
    ];
  }

  Future<int?> integer(RangeReader r, bool little, int tag) async {
    final v = await numbers(r, little, tag);
    return v == null || v.isEmpty ? null : v.first.toInt();
  }

  Future<String?> ascii(RangeReader r, int tag) async {
    final en = entries[tag];
    if (en == null) return null;
    final bd = await _bytes(r, en);
    return latin1.decode(Uint8List.sublistView(bd)).replaceAll('\u0000', '').trim();
  }

  TiffArray? array(int tag, bool little) {
    final en = entries[tag];
    if (en == null) return null;
    if (en.inline) {
      final e = little ? Endian.little : Endian.big;
      return TiffArray.inline([
        for (var i = 0; i < en.count; i++)
          switch (en.type) {
            3 => inlineData.getUint16(en.valueAt + i * 2, e),
            16 => inlineData.getUint64(en.valueAt + i * 8, e),
            _ => inlineData.getUint32(en.valueAt + i * 4, e),
          },
      ]);
    }
    return TiffArray.remote(en.valueAt, en.count, en.type);
  }

  Future<TiffIfd?> toIfd(RangeReader r, bool little) async {
    final w = await integer(r, little, 256);
    final h = await integer(r, little, 257);
    if (w == null || h == null || w <= 0 || h <= 0) return null;
    final bitsList = await numbers(r, little, 258) ?? const [1];
    final bits = bitsList.first.toInt();
    final samples = await integer(r, little, 277) ?? 1;
    final fmt = await integer(r, little, 339) ?? 1;
    final tw = await integer(r, little, 322) ?? 0;
    final th = await integer(r, little, 323) ?? 0;
    final tiled = tw > 0 && th > 0;
    final offsets = array(tiled ? 324 : 273, little);
    final counts = array(tiled ? 325 : 279, little);
    if (offsets == null || counts == null) return null;
    final nodataText = await ascii(r, 42113);
    final jt = entries[347];
    return TiffIfd._(
      width: w,
      height: h,
      bits: bits,
      samples: samples,
      format: fmt,
      compression: await integer(r, little, 259) ?? 1,
      predictor: await integer(r, little, 317) ?? 1,
      planar: await integer(r, little, 284) ?? 1,
      photometric: await integer(r, little, 262) ?? (samples >= 3 ? 2 : 1),
      subfile: await integer(r, little, 254) ?? 0,
      tileWidth: tw,
      tileHeight: th,
      rowsPerStrip: math.min(await integer(r, little, 278) ?? h, h),
      offsets: offsets,
      counts: counts,
      nodata: nodataText == null ? null : double.tryParse(nodataText),
      jpegTables: jt == null ? null : Uint8List.sublistView(await _bytes(r, jt)),
    );
  }

  /// Sistema y transformación (GeoKeyDirectory, ModelPixelScale,
  /// ModelTiepoint o ModelTransformation).
  Future<(GeoCrs, GeoTransform)> georef(RangeReader r, bool little) async {
    final keys = await numbers(r, little, 34735);
    final doubles = await numbers(r, little, 34736);
    final k = <int, num>{};
    if (keys != null && keys.length >= 4) {
      final n = keys[3].toInt();
      for (var i = 0; i < n && 4 + i * 4 + 3 < keys.length; i++) {
        final id = keys[4 + i * 4].toInt();
        final loc = keys[5 + i * 4].toInt();
        final off = keys[7 + i * 4].toInt();
        if (loc == 0) {
          k[id] = off;
        } else if (loc == 34736 && doubles != null && off < doubles.length) {
          k[id] = doubles[off];
        }
      }
    }
    final model = k[1024]?.toInt();
    GeoCrs? crs;
    final projected = k[3072]?.toInt();
    final geographic = k[2048]?.toInt();
    if (model == 2 || (model == null && projected == null)) {
      crs = GeoCrs.fromEpsg(geographic ?? 4326) ?? const GeoCrs.geographic(4326);
    } else if (projected != null && projected != 32767) {
      crs = GeoCrs.fromEpsg(projected);
    } else {
      // Proyección a medida: UTM por ProjectionGeoKey (16001–16060 norte,
      // 16101–16160 sur).
      final p = k[3074]?.toInt();
      if (p != null && p >= 16001 && p <= 16060) crs = GeoCrs.utm(32600 + p - 16000, p - 16000);
      if (p != null && p >= 16101 && p <= 16160) crs = GeoCrs.utm(32700 + p - 16100, p - 16100, south: true);
    }
    if (crs == null) throw CogError('Proyección del GeoTIFF no admitida (EPSG ${projected ?? geographic ?? '?'}).');

    GeoTransform? t;
    final m = await numbers(r, little, 34264);
    if (m != null && m.length >= 16) {
      t = GeoTransform(m[0].toDouble(), m[1].toDouble(), m[3].toDouble(), m[4].toDouble(), m[5].toDouble(), m[7].toDouble());
    } else {
      final tp = await numbers(r, little, 33922);
      final sc = await numbers(r, little, 33550);
      if (tp != null && tp.length >= 6 && sc != null && sc.length >= 2) {
        final sx = sc[0].toDouble(), sy = sc[1].toDouble();
        final i = tp[0].toDouble(), j = tp[1].toDouble(), x = tp[3].toDouble(), y = tp[4].toDouble();
        t = GeoTransform(sx, 0, x - i * sx, 0, -sy, y + j * sy);
      }
    }
    if (t == null) throw const CogError('El GeoTIFF no tiene georreferencia.');
    // PixelIsPoint: la referencia es el centro del píxel.
    if (k[1025]?.toInt() == 2) {
      t = GeoTransform(t.a, t.b, t.c - (t.a + t.b) / 2, t.d, t.e, t.f - (t.d + t.e) / 2);
    }
    return (crs, t);
  }
}
