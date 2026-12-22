/// Lector de GeoTIFF en Dart puro para recortar al recuadro las imágenes de
/// alta resolución (pedidos de SkyFi y datos abiertos) y guardarlas en JPEG.
///
/// Lo que lee:
///  - TIFF clásico y BigTIFF, en los dos órdenes de bytes (II y MM);
///  - mosaico (tiles) y tiras (strips), con los planos juntos o separados;
///  - sin compresión, LZW, Deflate, PackBits y JPEG, con o sin predictor
///    horizontal;
///  - muestras de 8 y 16 bits (también 32 bits y coma flotante, como el
///    radar);
///  - las vistas reducidas de un COG: se usa la más pequeña que no pierde
///    detalle para el tamaño de salida;
///  - georreferencia con ModelTiepoint y ModelPixelScale o con
///    ModelTransformation, en EPSG:4326, UTM WGS84 (326xx y 327xx), UTM
///    ETRS89 (258xx) y Web Mercator (3857).
///
/// El recorte se remuestrea (vecino más cercano) a una rejilla en latitud y
/// longitud que cubre justo el recuadro pedido: así las coordenadas 0–1 de
/// los recuadros de detección caen donde deben. Las imágenes de 8 bits se
/// dejan como vienen; las demás se estiran del percentil 2 al 98.
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../../core/vhr.dart';

/// Un GeoTIFF que no se puede leer, ya explicado en español.
class GeoTiffError implements Exception {
  const GeoTiffError(this.message);
  final String message;

  @override
  String toString() => message;
}

// ──────────────────────────────────────────────────────────── Origen ──

/// De dónde salen los bytes: un archivo (sin cargarlo entero) o la memoria.
abstract class GeoTiffSource {
  int get length;

  /// [count] bytes desde [offset] (menos si se acaba).
  Uint8List read(int offset, int count);
}

class MemoryGeoTiffSource implements GeoTiffSource {
  MemoryGeoTiffSource(this.bytes);
  final Uint8List bytes;

  @override
  int get length => bytes.length;

  @override
  Uint8List read(int offset, int count) {
    if (offset < 0 || offset >= bytes.length || count <= 0) return Uint8List(0);
    return Uint8List.sublistView(bytes, offset, math.min(bytes.length, offset + count));
  }
}

class FileGeoTiffSource implements GeoTiffSource {
  FileGeoTiffSource(this.file) : _length = file.lengthSync();
  final RandomAccessFile file;
  final int _length;

  @override
  int get length => _length;

  @override
  Uint8List read(int offset, int count) {
    if (offset < 0 || offset >= _length || count <= 0) return Uint8List(0);
    file.setPositionSync(offset);
    return file.readSync(math.min(count, _length - offset));
  }
}

// ────────────────────────────────────────────────────── Coordenadas ──

enum GeoTiffCrsKind { geographic, utm, webMercator }

/// El sistema de coordenadas de la imagen.
class GeoTiffCrs {
  const GeoTiffCrs._(this.kind, this.epsg, {this.zone = 0, this.south = false});

  factory GeoTiffCrs.utm(int zone, {bool south = false, int? epsg}) =>
      GeoTiffCrs._(GeoTiffCrsKind.utm, epsg ?? (south ? 32700 : 32600) + zone, zone: zone, south: south);

  static const wgs84 = GeoTiffCrs._(GeoTiffCrsKind.geographic, 4326);
  static const webMercator = GeoTiffCrs._(GeoTiffCrsKind.webMercator, 3857);

  /// El sistema de un código EPSG; null si no se sabe leer.
  static GeoTiffCrs? fromEpsg(int code) {
    if (code == 4326 || code == 4258 || code == 4979) return wgs84;
    if (code == 3857 || code == 3785 || code == 900913 || code == 102100) return webMercator;
    if (code > 32600 && code <= 32660) return GeoTiffCrs.utm(code - 32600);
    if (code > 32700 && code <= 32760) return GeoTiffCrs.utm(code - 32700, south: true);
    // ETRS89 / UTM: a efectos de un recorte, lo mismo que WGS84.
    if (code >= 25828 && code <= 25838) return GeoTiffCrs.utm(code - 25800, epsg: code);
    return null;
  }

  final GeoTiffCrsKind kind;
  final int epsg;
  final int zone;
  final bool south;

  /// De (lat, lon) en grados a (x, y) del sistema.
  (double, double) forward(double lat, double lon) => switch (kind) {
    GeoTiffCrsKind.geographic => (lon, lat),
    GeoTiffCrsKind.webMercator => (
      _a * lon * math.pi / 180,
      _a * math.log(math.tan(math.pi / 4 + lat.clamp(-85.0, 85.0) * math.pi / 360)),
    ),
    GeoTiffCrsKind.utm => utmForward(lat, lon, zone, south: south),
  };

  static const _a = 6378137.0;

  /// Transversa de Mercator de WGS84 (fórmulas de Snyder; menos de un
  /// milímetro de diferencia con las series de Krüger dentro de la zona).
  static (double, double) utmForward(double lat, double lon, int zone, {bool south = false}) {
    const f = 1 / 298.257223563;
    const k0 = 0.9996;
    const e2 = f * (2 - f);
    const ep2 = e2 / (1 - e2);
    const e4 = e2 * e2;
    const e6 = e4 * e2;
    final phi = lat * math.pi / 180;
    final lam0 = ((zone - 1) * 6 - 180 + 3) * math.pi / 180;
    final lam = lon * math.pi / 180;
    final sinPhi = math.sin(phi), cosPhi = math.cos(phi), tanPhi = math.tan(phi);
    final n = _a / math.sqrt(1 - e2 * sinPhi * sinPhi);
    final t = tanPhi * tanPhi;
    final c = ep2 * cosPhi * cosPhi;
    final a = cosPhi * (lam - lam0);
    final a2 = a * a, a3 = a2 * a, a4 = a3 * a, a5 = a4 * a, a6 = a5 * a;
    final m =
        _a *
        ((1 - e2 / 4 - 3 * e4 / 64 - 5 * e6 / 256) * phi -
            (3 * e2 / 8 + 3 * e4 / 32 + 45 * e6 / 1024) * math.sin(2 * phi) +
            (15 * e4 / 256 + 45 * e6 / 1024) * math.sin(4 * phi) -
            (35 * e6 / 3072) * math.sin(6 * phi));
    final x = k0 * n * (a + (1 - t + c) * a3 / 6 + (5 - 18 * t + t * t + 72 * c - 58 * ep2) * a5 / 120) + 500000;
    final y =
        k0 *
        (m +
            n *
                tanPhi *
                (a2 / 2 + (5 - t + 9 * c + 4 * c * c) * a4 / 24 + (61 - 58 * t + t * t + 600 * c - 330 * ep2) * a6 / 720));
    return (x, south ? y + 10000000 : y);
  }

  /// Metros sobre el terreno por unidad del sistema en la latitud [lat].
  double metersPerUnit(double lat) => switch (kind) {
    GeoTiffCrsKind.geographic => 111320.0,
    GeoTiffCrsKind.webMercator => math.cos(lat * math.pi / 180),
    GeoTiffCrsKind.utm => 1.0,
  };
}

/// De píxel (columna, fila; los enteros son las esquinas) a coordenadas y
/// al revés: x = a·col + b·fila + c, y = d·col + e·fila + f.
class GeoTiffAffine {
  const GeoTiffAffine(this.a, this.b, this.c, this.d, this.e, this.f);
  final double a, b, c, d, e, f;

  (double, double) toModel(double col, double row) => (a * col + b * row + c, d * col + e * row + f);

  (double, double) toPixel(double x, double y) {
    final det = a * e - b * d;
    final dx = x - c, dy = y - f;
    return ((e * dx - b * dy) / det, (a * dy - d * dx) / det);
  }

  /// Tamaño del píxel en unidades del sistema (columnas, filas).
  (double, double) get pixelSize => (math.sqrt(a * a + d * d), math.sqrt(b * b + e * e));
}

// ──────────────────────────────────────────────────────────── Recorte ──

/// El recorte ya pintado en RGB de 8 bits, fila a fila.
class GeoTiffCrop {
  const GeoTiffCrop({
    required this.width,
    required this.height,
    required this.rgb,
    required this.aoi,
    required this.metersPerPixel,
    required this.coverage,
    required this.bits,
    required this.epsg,
    required this.level,
  });
  final int width;
  final int height;
  final Uint8List rgb;
  final VhrAoi aoi;
  final double metersPerPixel;

  /// Parte del recuadro que tiene imagen (0–1).
  final double coverage;

  /// Bits por muestra del original y su sistema.
  final int bits;
  final int epsg;

  /// Vista usada: 0 la completa, 1 la primera reducida…
  final int level;

  /// El recorte en JPEG.
  Uint8List jpeg({int quality = 88}) => img.encodeJpg(
    img.Image.fromBytes(width: width, height: height, bytes: rgb.buffer, bytesOffset: rgb.offsetInBytes, numChannels: 3),
    quality: quality,
  );
}

/// Lo que queda del recorte guardado (sin los píxeles).
typedef GeoTiffSaved = ({int width, int height, double metersPerPixel, double coverage, int bits, int epsg});

// ─────────────────────────────────────────────────────────────── TIFF ──

const _typeSize = {1: 1, 2: 1, 3: 2, 4: 4, 5: 8, 6: 1, 7: 1, 8: 2, 9: 4, 10: 8, 11: 4, 12: 8, 13: 4, 16: 8, 17: 8, 18: 8};

class _Entry {
  const _Entry(this.type, this.count, this.data);
  final int type;
  final int count;
  final Uint8List data;
}

/// Una vista (IFD) con lo que hace falta para leer sus píxeles.
class _Level {
  _Level({
    required this.width,
    required this.height,
    required this.spp,
    required this.bits,
    required this.format,
    required this.compression,
    required this.photometric,
    required this.planar,
    required this.predictor,
    required this.tiled,
    required this.blockW,
    required this.blockH,
    required this.offsets,
    required this.counts,
    required this.subfile,
    required this.extra,
    required this.jpegTables,
    required this.entries,
  });
  final int width, height, spp, bits, format, compression, photometric, planar, predictor;
  final bool tiled;
  final int blockW, blockH;
  final List<int> offsets, counts;
  final int subfile;
  final List<int> extra;
  final Uint8List? jpegTables;
  final Map<int, _Entry> entries;

  int get across => (width + blockW - 1) ~/ blockW;
  int get down => (height + blockH - 1) ~/ blockH;
  int get bytesPerSample => bits ~/ 8;
  int get samplesPerBlock => planar == 2 ? 1 : spp;
}

/// Un GeoTIFF abierto: sus vistas, su sistema y su georreferencia.
class GeoTiff {
  GeoTiff._(this._src, this._little, this._levels, this.crs, this.affine, this._nodata);

  final GeoTiffSource _src;
  final bool _little;
  final List<_Level> _levels;
  final GeoTiffCrs crs;

  /// Georreferencia de la vista completa.
  final GeoTiffAffine affine;
  final double? _nodata;

  int get width => _levels.first.width;
  int get height => _levels.first.height;
  int get bits => _levels.first.bits;
  int get samplesPerPixel => _levels.first.spp;
  int get levels => _levels.length;

  Endian get _endian => _little ? Endian.little : Endian.big;

  // ────────────────────────────────────────────────────── Lectura ──

  static int _u(Uint8List b, int o, int size, bool little) {
    var v = 0;
    if (little) {
      for (var i = size - 1; i >= 0; i--) {
        v = (v << 8) | b[o + i];
      }
    } else {
      for (var i = 0; i < size; i++) {
        v = (v << 8) | b[o + i];
      }
    }
    return v;
  }

  /// Abre el archivo y lee sus vistas y su georreferencia. Lanza
  /// GeoTiffError si no es un GeoTIFF que se sepa leer.
  static GeoTiff open(GeoTiffSource src) {
    final head = src.read(0, 16);
    if (head.length < 8) throw const GeoTiffError('El archivo está vacío o cortado.');
    final bool little;
    if (head[0] == 0x49 && head[1] == 0x49) {
      little = true;
    } else if (head[0] == 0x4D && head[1] == 0x4D) {
      little = false;
    } else {
      throw const GeoTiffError('No es un TIFF.');
    }
    final magic = _u(head, 2, 2, little);
    final bool big;
    int first;
    if (magic == 42) {
      big = false;
      first = _u(head, 4, 4, little);
    } else if (magic == 43 && head.length >= 16) {
      big = true;
      first = _u(head, 8, 8, little);
    } else {
      throw const GeoTiffError('No es un TIFF.');
    }

    final raw = <Map<int, _Entry>>[];
    final seen = <int>{};
    while (first != 0 && raw.length < 64 && seen.add(first)) {
      final (entries, next) = _readIfd(src, first, little: little, big: big);
      raw.add(entries);
      first = next;
    }
    if (raw.isEmpty) throw const GeoTiffError('El TIFF no tiene imágenes.');

    List<int> ints(_Entry? e) {
      if (e == null) return const [];
      final s = _typeSize[e.type]!;
      return [for (var i = 0; i < e.count; i++) _u(e.data, i * s, s, little)];
    }

    final levels = <_Level>[];
    for (final m in raw) {
      int one(int tag, int fallback) {
        final v = ints(m[tag]);
        return v.isEmpty ? fallback : v.first;
      }

      final width = one(256, 0), height = one(257, 0);
      final bitsList = ints(m[258]);
      final spp = one(277, 1);
      final bits = bitsList.isEmpty ? 1 : bitsList.first;
      if (bitsList.any((b) => b != bits)) throw const GeoTiffError('Bandas con distinto número de bits.');
      final tiled = m.containsKey(322);
      final blockW = tiled ? one(322, 0) : width;
      final blockH = tiled ? one(323, 0) : math.max(1, math.min(one(278, height), height));
      final offsets = ints(tiled ? m[324] : m[273]);
      final counts = ints(tiled ? m[325] : m[279]);
      levels.add(
        _Level(
          width: width,
          height: height,
          spp: spp,
          bits: bits,
          format: one(339, 1),
          compression: one(259, 1),
          photometric: one(262, 1),
          planar: one(284, 1),
          predictor: one(317, 1),
          tiled: tiled,
          blockW: blockW,
          blockH: blockH,
          offsets: offsets,
          counts: counts,
          subfile: one(254, 0),
          extra: ints(m[338]),
          jpegTables: m[347]?.data,
          entries: m,
        ),
      );
    }

    final full = levels.first;
    _check(full);
    // Vistas reducidas: mismas bandas y bits, ni máscaras ni miniaturas raras.
    final overviews = [
      for (final l in levels.skip(1))
        if (l.subfile & 1 == 1 &&
            l.subfile & 4 == 0 &&
            l.photometric != 4 &&
            l.spp == full.spp &&
            l.bits == full.bits &&
            l.width > 0 &&
            l.width < full.width &&
            l.height > 0 &&
            l.height < full.height &&
            _valid(l))
          l,
    ]..sort((a, b) => b.width.compareTo(a.width));

    final geo = _geo(full.entries, little);
    return GeoTiff._(src, little, [full, ...overviews], geo.crs, geo.affine, geo.nodata);
  }

  static (Map<int, _Entry>, int) _readIfd(GeoTiffSource src, int offset, {required bool little, required bool big}) {
    final countSize = big ? 8 : 2;
    final entrySize = big ? 20 : 12;
    final inline = big ? 8 : 4;
    final hb = src.read(offset, countSize);
    if (hb.length < countSize) throw const GeoTiffError('El TIFF está cortado.');
    final n = _u(hb, 0, countSize, little);
    if (n == 0 || n > 4096) throw GeoTiffError('Directorio del TIFF con $n entradas.');
    final body = src.read(offset + countSize, n * entrySize + inline);
    if (body.length < n * entrySize) throw const GeoTiffError('El TIFF está cortado.');
    final out = <int, _Entry>{};
    for (var i = 0; i < n; i++) {
      final p = i * entrySize;
      final tag = _u(body, p, 2, little);
      final type = _u(body, p + 2, 2, little);
      final count = _u(body, p + 4, big ? 8 : 4, little);
      final valueAt = p + (big ? 12 : 8);
      final size = _typeSize[type];
      if (size == null || count <= 0) continue;
      if (count > 50000000) throw const GeoTiffError('Etiqueta del TIFF demasiado grande.');
      final total = size * count;
      final data = total <= inline
          ? Uint8List.sublistView(body, valueAt, valueAt + total)
          : src.read(_u(body, valueAt, inline, little), total);
      if (data.length < total) throw const GeoTiffError('El TIFF está cortado.');
      out[tag] = _Entry(type, count, data);
    }
    final next = body.length >= n * entrySize + inline ? _u(body, n * entrySize, inline, little) : 0;
    return (out, next);
  }

  static bool _valid(_Level l) {
    try {
      _check(l);
      return true;
    } on GeoTiffError {
      return false;
    }
  }

  static void _check(_Level l) {
    if (l.width <= 0 || l.height <= 0 || l.width > 1 << 20 || l.height > 1 << 20) {
      throw const GeoTiffError('Tamaño de imagen imposible.');
    }
    final okBits = switch ((l.bits, l.format)) {
      (8, 1) || (8, 2) || (16, 1) || (16, 2) || (32, 1) || (32, 2) || (32, 3) || (64, 3) => true,
      _ => false,
    };
    if (!okBits) throw GeoTiffError('Muestras de ${l.bits} bits (formato ${l.format}): no se saben leer.');
    if (l.spp < 1 || l.spp > 16) throw const GeoTiffError('Número de bandas imposible.');
    if (l.blockW <= 0 || l.blockH <= 0) throw const GeoTiffError('Teselas del TIFF sin tamaño.');
    const known = {1, 5, 7, 8, 32773, 32946};
    if (!known.contains(l.compression)) throw GeoTiffError('Compresión ${l.compression} del TIFF no soportada.');
    if (l.compression == 7 && (l.bits != 8 || l.planar == 2)) throw const GeoTiffError('JPEG del TIFF no soportado.');
    if (l.predictor == 3) throw const GeoTiffError('Predictor de coma flotante no soportado.');
    if (l.photometric == 3) throw const GeoTiffError('Imagen con paleta: no soportada.');
    if (l.photometric == 6 && l.compression != 7) throw const GeoTiffError('YCbCr sin JPEG: no soportado.');
    final blocks = l.across * l.down * (l.planar == 2 ? l.spp : 1);
    if (l.offsets.length < blocks) throw const GeoTiffError('Faltan teselas en el TIFF.');
    if (l.counts.length < blocks && l.compression != 1) throw const GeoTiffError('Faltan los tamaños de las teselas.');
  }

  /// Sistema, georreferencia y valor sin datos de la vista completa.
  static ({GeoTiffCrs crs, GeoTiffAffine affine, double? nodata}) _geo(Map<int, _Entry> m, bool little) {
    List<double> doubles(_Entry? e) {
      if (e == null) return const [];
      final bd = ByteData.sublistView(e.data);
      final en = little ? Endian.little : Endian.big;
      final s = _typeSize[e.type]!;
      return switch (e.type) {
        12 => [for (var i = 0; i < e.count; i++) bd.getFloat64(i * 8, en)],
        11 => [for (var i = 0; i < e.count; i++) bd.getFloat32(i * 4, en)],
        5 => [for (var i = 0; i < e.count; i++) bd.getUint32(i * 8, en) / math.max(1, bd.getUint32(i * 8 + 4, en))],
        _ => [for (var i = 0; i < e.count; i++) _u(e.data, i * s, s, little).toDouble()],
      };
    }

    final keys = <int, int>{};
    final dir = [for (final v in doubles(m[34735])) v.round()];
    if (dir.length >= 4) {
      for (var i = 0; i < dir[3] && 7 + i * 4 < dir.length; i++) {
        final id = dir[4 + i * 4], loc = dir[5 + i * 4], value = dir[7 + i * 4];
        if (loc == 0) keys[id] = value;
      }
    }
    final model = keys[1024];
    final projected = keys[3072];
    final geographic = keys[2048];
    GeoTiffCrs? crs;
    if (projected != null && projected != 32767) {
      crs = GeoTiffCrs.fromEpsg(projected);
      if (crs == null) throw GeoTiffError('Proyección EPSG:$projected no soportada.');
    } else if (model == 2 || (model == null && geographic != null)) {
      if (geographic != null && geographic != 32767 && GeoTiffCrs.fromEpsg(geographic) == null) {
        throw GeoTiffError('Sistema geográfico EPSG:$geographic no soportado.');
      }
      crs = GeoTiffCrs.wgs84;
    } else if (model == 1) {
      throw const GeoTiffError('Proyección propia (sin código EPSG): no soportada.');
    } else {
      throw const GeoTiffError('El TIFF no tiene georreferencia.');
    }

    final transform = doubles(m[34264]);
    final tie = doubles(m[33922]);
    final scale = doubles(m[33550]);
    GeoTiffAffine affine;
    if (transform.length >= 16) {
      affine = GeoTiffAffine(transform[0], transform[1], transform[3], transform[4], transform[5], transform[7]);
    } else if (tie.length >= 6 && scale.length >= 2) {
      final (i, j, x, y, sx, sy) = (tie[0], tie[1], tie[3], tie[4], scale[0], scale[1]);
      affine = GeoTiffAffine(sx, 0, x - i * sx, 0, -sy, y + j * sy);
    } else {
      throw const GeoTiffError('El TIFF no tiene georreferencia (ni punto de enlace ni transformación).');
    }
    if ((affine.a * affine.e - affine.b * affine.d).abs() < 1e-30) throw const GeoTiffError('Georreferencia degenerada.');
    // PixelIsPoint: el punto de enlace es el centro del píxel.
    if (keys[1025] == 2) {
      affine = GeoTiffAffine(
        affine.a,
        affine.b,
        affine.c - 0.5 * (affine.a + affine.b),
        affine.d,
        affine.e,
        affine.f - 0.5 * (affine.d + affine.e),
      );
    }

    double? nodata;
    final nd = m[42113];
    if (nd != null) {
      nodata = double.tryParse(String.fromCharCodes(nd.data.where((c) => c != 0)).trim());
    }
    return (crs: crs, affine: affine, nodata: nodata);
  }

  // ───────────────────────────────────────────────────── Bloques ──

  final _cache = <int, ByteData>{};
  int _cacheMax = 16;
  int _lastKey = -1;
  ByteData? _last;

  void _forget() {
    _cache.clear();
    _lastKey = -1;
    _last = null;
  }

  ByteData _block(int level, int index) {
    final key = level * 100000000 + index;
    final last = _last;
    if (key == _lastKey && last != null) return last;
    var b = _cache.remove(key);
    b ??= ByteData.sublistView(_decode(_levels[level], index));
    _cache[key] = b; // al final: el más reciente
    while (_cache.length > _cacheMax) {
      _cache.remove(_cache.keys.first);
    }
    _lastKey = key;
    _last = b;
    return b;
  }

  Uint8List _decode(_Level l, int index) {
    final perPlane = l.across * l.down;
    final inPlane = index % perPlane;
    final by = inPlane ~/ l.across;
    final rows = l.tiled ? l.blockH : math.min(l.blockH, l.height - by * l.blockH);
    final cols = l.blockW;
    final samples = l.samplesPerBlock;
    final expected = cols * rows * samples * l.bytesPerSample;
    final offset = l.offsets[index];
    final count = index < l.counts.length ? l.counts[index] : expected;
    // Tesela vacía (COG disperso): sin datos.
    if (offset == 0 || count == 0) return Uint8List(expected);
    final raw = _src.read(offset, count);
    if (l.compression == 7) return _jpeg(l, raw, cols, rows);
    var data = switch (l.compression) {
      1 => raw,
      5 => lzw(raw, expected),
      8 || 32946 => _inflate(raw),
      32773 => packBits(raw, expected),
      _ => throw GeoTiffError('Compresión ${l.compression} del TIFF no soportada.'),
    };
    if (data.length < expected) {
      data = Uint8List(expected)..setRange(0, data.length, data);
    } else if (identical(data, raw)) {
      data = Uint8List.fromList(raw); // el predictor escribe encima
    }
    if (l.predictor == 2) undoPredictor(data, cols, rows, samples, l.bytesPerSample, little: _little);
    return data;
  }

  static Uint8List _inflate(Uint8List raw) {
    try {
      final d = zlib.decode(raw);
      return d is Uint8List ? d : Uint8List.fromList(d);
    } catch (_) {
      throw const GeoTiffError('Tesela Deflate rota.');
    }
  }

  /// Tesela JPEG: con las tablas comunes (JPEGTables) si las hay. Sale en
  /// RGB (o gris) de 8 bits; el YCbCr lo convierte el decodificador.
  static Uint8List _jpeg(_Level l, Uint8List raw, int cols, int rows) {
    var data = raw;
    final t = l.jpegTables;
    if (t != null && t.length > 4 && raw.length > 2) {
      data = Uint8List(t.length - 2 + raw.length - 2)
        ..setRange(0, t.length - 2, t)
        ..setRange(t.length - 2, t.length - 2 + raw.length - 2, raw, 2);
    }
    img.Image? im;
    try {
      im = img.decodeJpg(data);
    } catch (_) {
      im = null; // los decodificadores pueden lanzar con datos rotos
    }
    if (im == null) throw const GeoTiffError('Tesela JPEG ilegible.');
    final spp = l.spp;
    final out = Uint8List(cols * rows * spp);
    final h = math.min(rows, im.height), w = math.min(cols, im.width);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final p = im.getPixel(x, y);
        final o = (y * cols + x) * spp;
        if (spp >= 3) {
          out[o] = p.r.toInt();
          out[o + 1] = p.g.toInt();
          out[o + 2] = p.b.toInt();
        } else {
          out[o] = p.r.toInt();
        }
      }
    }
    return out;
  }

  /// LZW de TIFF (códigos de 9 a 12 bits, el primero de cada orden de
  /// bits, y el cambio de tamaño un código antes, como libtiff).
  static Uint8List lzw(Uint8List src, int expected) {
    final out = Uint8List(expected);
    var o = 0;
    final prefix = Int32List(4096);
    final suffix = Uint8List(4096);
    final first = Uint8List(4096);
    final length = Int32List(4096);
    for (var i = 0; i < 256; i++) {
      prefix[i] = -1;
      suffix[i] = i;
      first[i] = i;
      length[i] = 1;
    }
    var next = 258, width = 9, prev = -1, bit = 0;
    final total = src.length * 8;

    void write(int code) {
      final len = length[code];
      var p = o + len - 1;
      var c = code;
      while (c >= 0 && p >= o) {
        if (p < expected) out[p] = suffix[c];
        p--;
        c = prefix[c];
      }
      o += len;
    }

    void add(int base, int byte) {
      if (next >= 4096) return;
      prefix[next] = base;
      suffix[next] = byte;
      first[next] = first[base];
      length[next] = length[base] + 1;
      next++;
    }

    while (o < expected && bit + width <= total) {
      final at = bit >> 3, shift = bit & 7;
      final v =
          (src[at] << 16) | ((at + 1 < src.length ? src[at + 1] : 0) << 8) | (at + 2 < src.length ? src[at + 2] : 0);
      final code = (v >> (24 - shift - width)) & ((1 << width) - 1);
      bit += width;
      if (code == 257) break;
      if (code == 256) {
        next = 258;
        width = 9;
        prev = -1;
        continue;
      }
      if (prev < 0) {
        if (code > 255) throw const GeoTiffError('Tesela LZW rota.');
        out[o++] = code;
        prev = code;
        continue;
      }
      if (code < next) {
        write(code);
        add(prev, first[code]);
      } else if (code == next && next < 4096) {
        add(prev, first[prev]);
        write(code);
      } else {
        throw const GeoTiffError('Tesela LZW rota.');
      }
      prev = code;
      if (next >= (1 << width) - 1 && width < 12) width++;
    }
    return out;
  }

  static Uint8List packBits(Uint8List src, int expected) {
    final out = Uint8List(expected);
    var o = 0, i = 0;
    while (i < src.length && o < expected) {
      final n = src[i++];
      if (n < 128) {
        for (var k = 0; k <= n && i < src.length; k++) {
          final b = src[i++];
          if (o < expected) out[o++] = b;
        }
      } else if (n > 128) {
        final b = i < src.length ? src[i] : 0;
        i++;
        for (var k = 0; k < 257 - n && o < expected; k++) {
          out[o++] = b;
        }
      }
    }
    return out;
  }

  /// Deshace el predictor horizontal (diferencias con la muestra anterior
  /// de la misma banda en cada fila).
  static void undoPredictor(Uint8List d, int cols, int rows, int spp, int bytes, {required bool little}) {
    final rowLen = cols * spp;
    if (bytes == 1) {
      for (var r = 0; r < rows; r++) {
        final base = r * rowLen;
        for (var i = spp; i < rowLen; i++) {
          d[base + i] = (d[base + i] + d[base + i - spp]) & 0xFF;
        }
      }
      return;
    }
    final bd = ByteData.sublistView(d);
    final en = little ? Endian.little : Endian.big;
    for (var r = 0; r < rows; r++) {
      final base = r * rowLen;
      for (var i = spp; i < rowLen; i++) {
        final p = (base + i) * bytes, q = (base + i - spp) * bytes;
        if (bytes == 2) {
          bd.setUint16(p, (bd.getUint16(p, en) + bd.getUint16(q, en)) & 0xFFFF, en);
        } else if (bytes == 4) {
          bd.setUint32(p, (bd.getUint32(p, en) + bd.getUint32(q, en)) & 0xFFFFFFFF, en);
        }
      }
    }
  }

  // ───────────────────────────────────────────────────── Muestras ──

  /// Las bandas que se pintan (rojo, verde, azul; o una en gris) y la de
  /// transparencia (-1 si no hay).
  (List<int>, int) get _bands {
    final l = _levels.first;
    final extra = l.extra.length;
    final color = math.max(1, l.spp - extra);
    final alpha = extra > 0 && (l.extra.first == 1 || l.extra.first == 2) ? l.spp - extra : -1;
    if (l.photometric == 2 || l.photometric == 6) return (color >= 3 ? const [0, 1, 2] : const [0], alpha);
    if (color == 3) return (const [0, 1, 2], alpha);
    // Cuatro o más bandas sin decir cuáles: lo normal (Vantor, Planet) es
    // azul, verde, rojo e infrarrojo.
    if (color >= 4) return (const [2, 1, 0], alpha);
    return (const [0], alpha);
  }

  /// Cómo se lee una muestra de la vista [l] (índice en muestras).
  double Function(ByteData, int) _reader(_Level l) {
    final en = _endian;
    return switch ((l.bits, l.format)) {
      (8, 2) => (b, i) => b.getInt8(i).toDouble(),
      (8, _) => (b, i) => b.getUint8(i).toDouble(),
      (16, 2) => (b, i) => b.getInt16(i * 2, en).toDouble(),
      (16, _) => (b, i) => b.getUint16(i * 2, en).toDouble(),
      (32, 3) => (b, i) => b.getFloat32(i * 4, en),
      (32, 2) => (b, i) => b.getInt32(i * 4, en).toDouble(),
      (32, _) => (b, i) => b.getUint32(i * 4, en).toDouble(),
      _ => (b, i) => b.getFloat64(i * 8, en),
    };
  }

  /// Las bandas [bands] del píxel (col, fila) de la vista [level] en [out].
  /// false si cae fuera, es transparente o no tiene datos.
  bool _pixel(
    int level,
    double Function(ByteData, int) read,
    int col,
    int row,
    List<int> bands,
    int alpha,
    Float64List out,
  ) {
    final l = _levels[level];
    if (col < 0 || row < 0 || col >= l.width || row >= l.height) return false;
    final bx = col ~/ l.blockW, by = row ~/ l.blockH;
    final x = col - bx * l.blockW, y = row - by * l.blockH;
    final inPlane = by * l.across + bx;
    final nodata = _nodata;
    var empty = true;
    if (l.planar == 2) {
      final plane = l.across * l.down;
      final at = y * l.blockW + x;
      if (alpha >= 0 && read(_block(level, alpha * plane + inPlane), at) == 0) return false;
      for (var k = 0; k < bands.length; k++) {
        final v = read(_block(level, bands[k] * plane + inPlane), at);
        if (v.isNaN) return false;
        out[k] = v;
        if (nodata == null || v != nodata) empty = false;
      }
    } else {
      final b = _block(level, inPlane);
      final at = (y * l.blockW + x) * l.spp;
      if (alpha >= 0 && read(b, at + alpha) == 0) return false;
      for (var k = 0; k < bands.length; k++) {
        final v = read(b, at + bands[k]);
        if (v.isNaN) return false;
        out[k] = v;
        if (nodata == null || v != nodata) empty = false;
      }
    }
    return !empty;
  }

  // ────────────────────────────────────────────────────── Recorte ──

  /// Pinta [aoi] en RGB de 8 bits, con como mucho [maxSide] píxeles de lado.
  GeoTiffCrop render(VhrAoi aoi, {int maxSide = 3072}) {
    if (!(aoi.north > aoi.south) || !(aoi.east > aoi.west)) throw const GeoTiffError('Recuadro vacío.');
    final midLat = (aoi.north + aoi.south) / 2, midLon = (aoi.west + aoi.east) / 2;
    (double, double) px(double lat, double lon) {
      final (x, y) = crs.forward(lat, lon);
      return affine.toPixel(x, y);
    }

    // Cuántos píxeles de la vista completa mide el recuadro de ancho y alto.
    double dist((double, double) p, (double, double) q) => math.sqrt(math.pow(p.$1 - q.$1, 2) + math.pow(p.$2 - q.$2, 2));
    final wide = dist(px(midLat, aoi.west), px(midLat, aoi.east));
    final tall = dist(px(aoi.north, midLon), px(aoi.south, midLon));
    if (!wide.isFinite || !tall.isFinite || wide <= 0 || tall <= 0) throw const GeoTiffError('Georreferencia ilegible.');

    // ¿Toca la imagen? (esquinas y centros de los lados)
    var c0 = double.infinity, c1 = -double.infinity, r0 = double.infinity, r1 = -double.infinity;
    for (final lat in [aoi.south, midLat, aoi.north]) {
      for (final lon in [aoi.west, midLon, aoi.east]) {
        final (c, r) = px(lat, lon);
        c0 = math.min(c0, c);
        c1 = math.max(c1, c);
        r0 = math.min(r0, r);
        r1 = math.max(r1, r);
      }
    }
    if (c1 <= 0 || r1 <= 0 || c0 >= width || r0 >= height) throw const GeoTiffError('La imagen no cubre el recuadro pedido.');

    // Tamaño de salida y vista: la más reducida que aún tiene el detalle.
    final s = math.max(wide, tall) / math.max(1, maxSide);
    var level = 0;
    for (var i = 1; i < _levels.length; i++) {
      if (width / _levels[i].width <= math.max(1.0, s) + 1e-9) level = i;
    }
    final scale = math.max(1.0, s);
    final outW = math.max(1, (wide / scale).round()), outH = math.max(1, (tall / scale).round());
    if (outW * outH > 50000000) throw const GeoTiffError('Recorte demasiado grande.');
    final lv = _levels[level];
    final fx = lv.width / width, fy = lv.height / height;

    // Rejilla: la posición exacta cada [step] píxeles de salida y, entre
    // medias, interpolada (el error es de milímetros en unos kilómetros).
    const step = 32;
    final gx = [for (var i = 0; i < outW - 1; i += step) i, outW - 1];
    final gy = [for (var j = 0; j < outH - 1; j += step) j, outH - 1];
    final nodeC = Float64List(gx.length * gy.length), nodeR = Float64List(gx.length * gy.length);
    for (var b = 0; b < gy.length; b++) {
      final lat = aoi.north - (gy[b] + 0.5) / outH * (aoi.north - aoi.south);
      for (var a = 0; a < gx.length; a++) {
        final lon = aoi.west + (gx[a] + 0.5) / outW * (aoi.east - aoi.west);
        final (c, r) = px(lat, lon);
        nodeC[b * gx.length + a] = c * fx;
        nodeR[b * gx.length + a] = r * fy;
      }
    }
    // Caché para dos filas de bloques del ancho del recorte.
    final spanCols = (c1 - c0) * fx / lv.blockW + 2;
    _cacheMax = (spanCols.ceil() * 2 * (lv.planar == 2 ? lv.spp : 1)).clamp(4, 512);
    _forget();
    final read = _reader(lv);

    final (bands, alpha) = _bands;
    final nb = bands.length;
    final v = Float64List(nb);
    final segX = Int32List(outW), segY = Int32List(outH);
    for (var i = 0; i < outW; i++) {
      segX[i] = math.min(i ~/ step, math.max(0, gx.length - 2));
    }
    for (var j = 0; j < outH; j++) {
      segY[j] = math.min(j ~/ step, math.max(0, gy.length - 2));
    }

    // El píxel de origen del píxel de salida (i, j).
    bool at(int i, int j) {
      final a = segX[i], b = segY[j];
      final a1 = math.min(a + 1, gx.length - 1), b1 = math.min(b + 1, gy.length - 1);
      final tx = gx[a1] == gx[a] ? 0.0 : (i - gx[a]) / (gx[a1] - gx[a]);
      final ty = gy[b1] == gy[b] ? 0.0 : (j - gy[b]) / (gy[b1] - gy[b]);
      final w00 = (1 - tx) * (1 - ty), w10 = tx * (1 - ty), w01 = (1 - tx) * ty, w11 = tx * ty;
      final p00 = b * gx.length + a, p10 = b * gx.length + a1, p01 = b1 * gx.length + a, p11 = b1 * gx.length + a1;
      final c = nodeC[p00] * w00 + nodeC[p10] * w10 + nodeC[p01] * w01 + nodeC[p11] * w11;
      final r = nodeR[p00] * w00 + nodeR[p10] * w10 + nodeR[p01] * w01 + nodeR[p11] * w11;
      return _pixel(level, read, c.floor(), r.floor(), bands, alpha, v);
    }

    // Estiramiento: de 8 bits sin signo, tal cual; si no, del percentil 2
    // al 98 de cada banda (con una muestra de unos 250.000 píxeles).
    final lo = Float64List(nb), hi = Float64List(nb);
    final plain = lv.bits == 8 && lv.format == 1;
    if (plain) {
      for (var k = 0; k < nb; k++) {
        hi[k] = 255;
      }
    } else {
      final every = math.max(1, math.sqrt(outW * outH / 250000).floor());
      final seen = [for (var k = 0; k < nb; k++) <double>[]];
      for (var j = 0; j < outH; j += every) {
        for (var i = 0; i < outW; i += every) {
          if (!at(i, j)) continue;
          for (var k = 0; k < nb; k++) {
            seen[k].add(v[k]);
          }
        }
      }
      for (var k = 0; k < nb; k++) {
        final list = seen[k]..sort();
        if (list.isEmpty) {
          hi[k] = 1;
          continue;
        }
        lo[k] = list[(list.length * 0.02).floor().clamp(0, list.length - 1)];
        hi[k] = list[(list.length * 0.98).floor().clamp(0, list.length - 1)];
        if (hi[k] <= lo[k]) hi[k] = lo[k] + 1;
      }
    }
    final invert = _levels.first.photometric == 0;

    final rgb = Uint8List(outW * outH * 3);
    var valid = 0;
    for (var j = 0; j < outH; j++) {
      for (var i = 0; i < outW; i++) {
        if (!at(i, j)) continue;
        valid++;
        final o = (j * outW + i) * 3;
        for (var k = 0; k < 3; k++) {
          final band = nb == 1 ? 0 : k;
          var q = ((v[band] - lo[band]) * 255 / (hi[band] - lo[band])).round().clamp(0, 255);
          if (invert) q = 255 - q;
          rgb[o + k] = q;
        }
      }
    }
    _forget();
    if (valid == 0) throw const GeoTiffError('La imagen no cubre el recuadro pedido.');
    final groundH = (aoi.north - aoi.south) * 111320.0;
    return GeoTiffCrop(
      width: outW,
      height: outH,
      rgb: rgb,
      aoi: aoi,
      metersPerPixel: groundH / outH,
      coverage: valid / (outW * outH),
      bits: lv.bits,
      epsg: crs.epsg,
      level: level,
    );
  }

  // ─────────────────────────────────────────────────────── Archivo ──

  /// Recorta el GeoTIFF de [path] a [aoi] y guarda el JPEG en [out].
  static GeoTiffSaved cropFileSync(String path, VhrAoi aoi, String out, {int maxSide = 3072, int quality = 88}) {
    final raf = File(path).openSync();
    try {
      final crop = GeoTiff.open(FileGeoTiffSource(raf)).render(aoi, maxSide: maxSide);
      File(out).writeAsBytesSync(crop.jpeg(quality: quality), flush: true);
      return (
        width: crop.width,
        height: crop.height,
        metersPerPixel: crop.metersPerPixel,
        coverage: crop.coverage,
        bits: crop.bits,
        epsg: crop.epsg,
      );
    } on FileSystemException catch (e) {
      throw GeoTiffError('No se pudo leer o guardar la imagen: ${e.message}');
    } finally {
      raf.closeSync();
    }
  }

  /// Lo mismo en otro hilo: leer y recortar una imagen grande no debe parar
  /// la interfaz.
  static Future<GeoTiffSaved> cropFile(String path, VhrAoi aoi, String out, {int maxSide = 3072, int quality = 88}) =>
      Isolate.run(() => cropFileSync(path, aoi, out, maxSide: maxSide, quality: quality));
}
