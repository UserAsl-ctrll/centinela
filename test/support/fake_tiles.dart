// Teselas falsas para pruebas y capturas: paisaje continuo entre teselas y
// zooms (campos, un río, una ciudad), con una zona quemada que solo sale en
// las escenas «después». Sin red ni paquetes: PNG hecho a mano.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:centinela/core/imagery.dart';

class FakeTiles {
  FakeTiles({this.burnLat = 44.70, this.burnLon = 20.30, this.burnKm = 0.7});

  /// Dónde está la quemada (solo en las escenas con «AFTER» en el id).
  final double burnLat;
  final double burnLon;
  final double burnKm;

  final requested = <String>[];

  Future<Uint8List> call(String url) async {
    requested.add(url);
    final t = _tile(url);
    if (t == null) throw StateError('URL de tesela desconocida: $url');
    final (z, x, y) = t;
    final after = url.contains('AFTER');
    final style = url.contains('sentinel-1-grd')
        ? _Style.radar
        : url.contains('rdylgn')
        ? _Style.index
        : _Style.color;
    return png(256, 256, (i, j) => _pixel(style, z, x * 256 + i, y * 256 + j, after));
  }

  static (int, int, int)? _tile(String url) {
    final pc = RegExp(r'WebMercatorQuad/(\d+)/(\d+)/(\d+)').firstMatch(url);
    if (pc != null) return (int.parse(pc[1]!), int.parse(pc[2]!), int.parse(pc[3]!));
    final zyx = RegExp(r'/(\d+)/(\d+)/(\d+)\.(?:jpg|png)').firstMatch(url);
    if (zyx != null) return (int.parse(zyx[1]!), int.parse(zyx[3]!), int.parse(zyx[2]!));
    return null;
  }

  (int, int, int) _pixel(_Style style, int z, int gx, int gy, bool after) {
    final n = 256.0 * (1 << z);
    final u = gx / n, v = gy / n; // 0–1 en Web Mercator
    final veg = _fbm(u * 900, v * 900); // campos
    final relief = _fbm(u * 120 + 7, v * 120 + 3);
    final river = (_fbm(u * 60 + 40, v * 60 + 11) - 0.5).abs() < 0.012;
    final city = _fbm(u * 300 + 90, v * 300 + 50) > 0.70;
    final (bx, by) = WebMercator.norm(burnLat, burnLon);
    final mPerUnit = 40075016.0 * math.cos(burnLat * math.pi / 180);
    final d = math.sqrt(math.pow((u - bx) * mPerUnit, 2) + math.pow((v - by) * mPerUnit, 2)) / 1000;
    final burnt = after && d < burnKm * (0.8 + 0.4 * _fbm(u * 4000, v * 4000));
    final speckle = _hash(gx * 7 + z, gy * 13 + z * 3);
    switch (style) {
      case _Style.radar:
        if (river) return (8, 8, 8);
        var g = 70 + relief * 60 + speckle * 70;
        if (city) g += 90;
        if (burnt) g += 60;
        final c = g.clamp(0, 255).round();
        return (c, c, c);
      case _Style.index:
        var ndvi = river ? -0.4 : (city ? 0.05 : 0.25 + veg * 0.6);
        if (burnt) ndvi = -0.35;
        return _rdylgn((ndvi + 1) / 2);
      case _Style.color:
        if (river) return (38, 72, 98);
        if (burnt) return (52, 40, 32);
        if (city) return (150 + (speckle * 40).round(), 146 + (speckle * 40).round(), 140 + (speckle * 40).round());
        final field = (veg * 6).floor() % 3;
        final base = switch (field) {
          0 => (92, 118, 60),
          1 => (140, 132, 88),
          _ => (70, 98, 52),
        };
        final shade = 0.85 + relief * 0.3;
        return (
          (base.$1 * shade).clamp(0, 255).round(),
          (base.$2 * shade).clamp(0, 255).round(),
          (base.$3 * shade).clamp(0, 255).round(),
        );
    }
  }

  static (int, int, int) _rdylgn(double t) {
    const stops = [(165, 0, 38), (253, 174, 97), (255, 255, 191), (166, 217, 106), (0, 104, 55)];
    final p = t.clamp(0.0, 1.0) * (stops.length - 1);
    final i = p.floor().clamp(0, stops.length - 2);
    final f = p - i;
    final a = stops[i], b = stops[i + 1];
    return ((a.$1 + (b.$1 - a.$1) * f).round(), (a.$2 + (b.$2 - a.$2) * f).round(), (a.$3 + (b.$3 - a.$3) * f).round());
  }

  static double _hash(int x, int y) {
    var h = x * 374761393 + y * 668265263;
    h = (h ^ (h >> 13)) * 1274126177;
    return ((h ^ (h >> 16)) & 0xFFFF) / 0xFFFF;
  }

  static double _noise(double x, double y) {
    final x0 = x.floor(), y0 = y.floor();
    final fx = x - x0, fy = y - y0;
    double s(double t) => t * t * (3 - 2 * t);
    final a = _hash(x0, y0), b = _hash(x0 + 1, y0), c = _hash(x0, y0 + 1), d = _hash(x0 + 1, y0 + 1);
    final top = a + (b - a) * s(fx), bottom = c + (d - c) * s(fx);
    return top + (bottom - top) * s(fy);
  }

  static double _fbm(double x, double y) => _noise(x, y) * 0.6 + _noise(x * 2.1, y * 2.1) * 0.3 + _noise(x * 4.3, y * 4.3) * 0.1;

  /// PNG RGB de 8 bits.
  static Uint8List png(int w, int h, (int, int, int) Function(int x, int y) color) {
    final raw = BytesBuilder();
    for (var y = 0; y < h; y++) {
      final row = Uint8List(1 + w * 3);
      for (var x = 0; x < w; x++) {
        final (r, g, b) = color(x, y);
        row[1 + x * 3] = r;
        row[2 + x * 3] = g;
        row[3 + x * 3] = b;
      }
      raw.add(row);
    }
    final ihdr = ByteData(13)
      ..setUint32(0, w)
      ..setUint32(4, h)
      ..setUint8(8, 8)
      ..setUint8(9, 2);
    final out = BytesBuilder()..add([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    void chunk(String type, List<int> data) {
      final len = ByteData(4)..setUint32(0, data.length);
      final body = [...type.codeUnits, ...data];
      final crc = ByteData(4)..setUint32(0, _crc(body));
      out
        ..add(len.buffer.asUint8List())
        ..add(body)
        ..add(crc.buffer.asUint8List());
    }

    chunk('IHDR', ihdr.buffer.asUint8List());
    chunk('IDAT', ZLibCodec(level: 1).encode(raw.takeBytes()));
    chunk('IEND', const []);
    return out.takeBytes();
  }

  static final List<int> _table = List<int>.generate(256, (n) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    return c;
  });

  static int _crc(List<int> bytes) {
    var c = 0xFFFFFFFF;
    for (final b in bytes) {
      c = _table[(c ^ b) & 0xFF] ^ (c >> 8);
    }
    return c ^ 0xFFFFFFFF;
  }
}

enum _Style { color, index, radar }
