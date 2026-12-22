import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:centinela/app/vhr/open/cog.dart';
import 'package:centinela/app/vhr/open/open_index.dart';
import 'package:centinela/app/vhr/open/open_vhr.dart';
import 'package:centinela/app/vhr/open/source.dart';
import 'package:centinela/core/imint.dart';
import 'package:centinela/core/vhr.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

// ───────────────────────────────────────────────────── Servidor falso ──

/// Sirve archivos por URL y atiende las cabeceras Range como S3.
class RangeNet extends WatchNet {
  RangeNet([Map<String, Uint8List>? files]) : files = files ?? {};
  final Map<String, Uint8List> files;

  /// (URL, rango) de cada petición.
  final requests = <(String, String?)>[];
  int served = 0;

  @override
  Future<Uint8List> bytes(Uri uri, {String accept = '*/*', Map<String, String> headers = const {}}) async {
    WatchNet.guard(uri);
    final u = uri.toString();
    final range = headers['Range'];
    requests.add((u, range));
    final f = files[u];
    if (f == null) throw WatchNetError('Sin archivo de prueba para $u', status: 404);
    if (range == null) {
      served += f.length;
      return f;
    }
    final m = RegExp(r'^bytes=(\d+)-(\d+)$').firstMatch(range);
    if (m == null) throw const WatchNetError('Rango mal formado', status: 416);
    final a = int.parse(m[1]!), b = math.min(int.parse(m[2]!), f.length - 1);
    if (a >= f.length) throw const WatchNetError('Rango fuera del archivo', status: 416);
    final out = Uint8List.sublistView(f, a, b + 1);
    served += out.length;
    return out;
  }
}

// ──────────────────────────────────────────────── GeoTIFF de prueba ──

/// Un nivel (imagen completa u overview): la muestra s del píxel (x, y).
class TLevel {
  const TLevel(this.width, this.height, this.at);
  final int width, height;
  final num Function(int x, int y, int s) at;
}

/// LZW de TIFF (para las pruebas): bits de más a menos significativo y
/// código de limpieza cuando se llena la tabla.
Uint8List lzwEncode(Uint8List data) {
  final out = <int>[];
  var acc = 0, nbits = 0;
  void put(int code, int width) {
    acc = (acc << width) | code;
    nbits += width;
    while (nbits >= 8) {
      out.add((acc >> (nbits - 8)) & 0xff);
      nbits -= 8;
      acc &= (1 << nbits) - 1;
    }
  }

  int widthFor(int next) {
    var w = 9;
    while (w < 12 && next >= (1 << w)) {
      w++;
    }
    return w;
  }

  final dict = <int, int>{};
  var next = 258;
  put(256, 9);
  if (data.isNotEmpty) {
    var prefix = data[0];
    for (var i = 1; i < data.length; i++) {
      final c = data[i];
      final hit = dict[(prefix << 8) | c];
      if (hit != null) {
        prefix = hit;
        continue;
      }
      put(prefix, widthFor(next));
      dict[(prefix << 8) | c] = next++;
      prefix = c;
      if (next >= 4094) {
        put(256, widthFor(next));
        dict.clear();
        next = 258;
      }
    }
    put(prefix, widthFor(next));
    put(257, widthFor(next + 1));
  } else {
    put(257, 9);
  }
  if (nbits > 0) out.add((acc << (8 - nbits)) & 0xff);
  return Uint8List.fromList(out);
}

/// Escribe un GeoTIFF clásico en teselas ([tile] > 0) o en tiras, con sus
/// overviews detrás de la imagen completa.
Uint8List writeTiff({
  required List<TLevel> levels,
  required int bits,
  required List<int> geoKeys,
  int format = 1,
  int spp = 1,
  int tile = 0,
  int rowsPerStrip = 0,
  int compression = 1,
  int predictor = 1,
  bool little = true,
  int photometric = 1,
  List<double>? scale,
  List<double>? tiepoint,
  String? nodata,
}) {
  final e = little ? Endian.little : Endian.big;
  final bps = bits ~/ 8;

  void put(ByteData b, int o, num v) {
    switch (bits) {
      case 8:
        b.setUint8(o, v.toInt() & 0xff);
      case 16:
        b.setUint16(o, v.toInt() & 0xffff, e);
      case 32:
        if (format == 3) {
          b.setFloat32(o, v.toDouble(), e);
        } else {
          b.setUint32(o, v.toInt() & 0xffffffff, e);
        }
    }
  }

  Uint8List predict2(Uint8List raw, int cw, int rows) {
    final out = Uint8List.fromList(raw);
    final b = ByteData.sublistView(out), src = ByteData.sublistView(raw);
    final n = cw * spp;
    for (var y = 0; y < rows; y++) {
      for (var i = n - 1; i >= spp; i--) {
        final p = (y * n + i) * bps, q = (y * n + i - spp) * bps;
        switch (bits) {
          case 8:
            b.setUint8(p, (src.getUint8(p) - src.getUint8(q)) & 0xff);
          case 16:
            b.setUint16(p, (src.getUint16(p, e) - src.getUint16(q, e)) & 0xffff, e);
          case 32:
            b.setUint32(p, (src.getUint32(p, e) - src.getUint32(q, e)) & 0xffffffff, e);
        }
      }
    }
    return out;
  }

  Uint8List predict3(Uint8List raw, int cw, int rows) {
    final src = ByteData.sublistView(raw);
    final wc = cw * spp, rowBytes = wc * bps;
    final out = Uint8List(raw.length);
    final tmp = Uint8List(rowBytes);
    final one = ByteData(bps);
    for (var y = 0; y < rows; y++) {
      for (var k = 0; k < wc; k++) {
        one.setFloat32(0, src.getFloat32((y * wc + k) * 4, e), Endian.big);
        for (var bb = 0; bb < bps; bb++) {
          tmp[bb * wc + k] = one.getUint8(bb);
        }
      }
      for (var i = rowBytes - 1; i >= spp; i--) {
        tmp[i] = (tmp[i] - tmp[i - spp]) & 0xff;
      }
      out.setRange(y * rowBytes, (y + 1) * rowBytes, tmp);
    }
    return out;
  }

  Uint8List encodeChunk(TLevel l, int x0, int y0, int cw, int rows) {
    final b = ByteData(cw * rows * spp * bps);
    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < cw; x++) {
        final gx = x0 + x, gy = y0 + y;
        for (var s = 0; s < spp; s++) {
          put(b, ((y * cw + x) * spp + s) * bps, gx < l.width && gy < l.height ? l.at(gx, gy, s) : 0);
        }
      }
    }
    var raw = b.buffer.asUint8List();
    if (predictor == 2) raw = predict2(raw, cw, rows);
    if (predictor == 3) raw = predict3(raw, cw, rows);
    return switch (compression) {
      8 => Uint8List.fromList(zlib.encode(raw)),
      5 => lzwEncode(raw),
      _ => raw,
    };
  }

  int heightOfChunk(TLevel l) => tile > 0 ? tile : (rowsPerStrip > 0 ? rowsPerStrip : l.height);

  final chunks = <List<Uint8List>>[];
  for (final l in levels) {
    final cw = tile > 0 ? tile : l.width;
    final ch = heightOfChunk(l);
    final across = (l.width + cw - 1) ~/ cw, down = (l.height + ch - 1) ~/ ch;
    chunks.add([
      for (var ty = 0; ty < down; ty++)
        for (var tx = 0; tx < across; tx++)
          encodeChunk(l, tx * cw, ty * ch, cw, tile > 0 ? ch : math.min(ch, l.height - ty * ch)),
    ]);
  }

  List<(int, int, List<num>)> tagsOf(int i, List<int> offsets) {
    final l = levels[i];
    final counts = [for (final c in chunks[i]) c.length];
    return [
      (254, 4, [i == 0 ? 0 : 1]),
      (256, 4, [l.width]),
      (257, 4, [l.height]),
      (258, 3, List.filled(spp, bits)),
      (259, 3, [compression]),
      (262, 3, [photometric]),
      if (tile == 0) (273, 4, offsets),
      (277, 3, [spp]),
      if (tile == 0) (278, 4, [heightOfChunk(l)]),
      if (tile == 0) (279, 4, counts),
      (284, 3, [1]),
      if (predictor != 1) (317, 3, [predictor]),
      if (tile > 0) (322, 3, [tile]),
      if (tile > 0) (323, 3, [tile]),
      if (tile > 0) (324, 4, offsets),
      if (tile > 0) (325, 4, counts),
      (339, 3, List.filled(spp, format)),
      if (i == 0 && scale != null) (33550, 12, scale),
      if (i == 0 && tiepoint != null) (33922, 12, tiepoint),
      if (i == 0) (34735, 3, geoKeys),
      if (nodata != null) (42113, 2, [...nodata.codeUnits, 0]),
    ];
  }

  int sizeOf(int type) => switch (type) {
    2 => 1,
    3 => 2,
    4 => 4,
    _ => 8,
  };

  int extOf(List<(int, int, List<num>)> tags) {
    var n = 0;
    for (final (_, t, v) in tags) {
      final s = sizeOf(t) * v.length;
      if (s > 4) n += s + (s & 1);
    }
    return n;
  }

  var pos = 8;
  final ifdAt = <int>[];
  for (var i = 0; i < levels.length; i++) {
    final tags = tagsOf(i, List.filled(chunks[i].length, 0));
    ifdAt.add(pos);
    pos += 2 + tags.length * 12 + 4 + extOf(tags);
  }
  final offsets = <List<int>>[];
  for (final c in chunks) {
    final o = <int>[];
    for (final x in c) {
      o.add(pos);
      pos += x.length + (x.length & 1);
    }
    offsets.add(o);
  }
  final out = ByteData(pos);
  out.setUint8(0, little ? 0x49 : 0x4d);
  out.setUint8(1, little ? 0x49 : 0x4d);
  out.setUint16(2, 42, e);
  out.setUint32(4, ifdAt.first, e);
  for (var i = 0; i < levels.length; i++) {
    final tags = tagsOf(i, offsets[i]);
    final p = ifdAt[i];
    out.setUint16(p, tags.length, e);
    var ext = p + 2 + tags.length * 12 + 4;
    for (var k = 0; k < tags.length; k++) {
      final (tag, type, vals) = tags[k];
      final q = p + 2 + k * 12;
      out.setUint16(q, tag, e);
      out.setUint16(q + 2, type, e);
      out.setUint32(q + 4, vals.length, e);
      final s = sizeOf(type) * vals.length;
      var at = q + 8;
      if (s > 4) {
        out.setUint32(q + 8, ext, e);
        at = ext;
        ext += s + (s & 1);
      }
      for (var j = 0; j < vals.length; j++) {
        switch (type) {
          case 2:
            out.setUint8(at + j, vals[j].toInt());
          case 3:
            out.setUint16(at + j * 2, vals[j].toInt(), e);
          case 4:
            out.setUint32(at + j * 4, vals[j].toInt(), e);
          case 12:
            out.setFloat64(at + j * 8, vals[j].toDouble(), e);
        }
      }
    }
    out.setUint32(p + 2 + tags.length * 12, i + 1 < levels.length ? ifdAt[i + 1] : 0, e);
  }
  final bytes = out.buffer.asUint8List();
  for (var i = 0; i < chunks.length; i++) {
    for (var k = 0; k < chunks[i].length; k++) {
      bytes.setRange(offsets[i][k], offsets[i][k] + chunks[i][k].length, chunks[i][k]);
    }
  }
  return bytes;
}

const utm35 = [1, 1, 0, 3, 1024, 0, 1, 1, 1025, 0, 1, 1, 3072, 0, 1, 32635];
const utm36 = [1, 1, 0, 3, 1024, 0, 1, 1, 1025, 0, 1, 1, 3072, 0, 1, 32636];
const wgs84 = [1, 1, 0, 3, 1024, 0, 1, 2, 1025, 0, 1, 1, 2048, 0, 1, 4326];

// ───────────────────────────────────────────────────────────── Datos ──

final now = DateTime.utc(2026, 12, 22, 9);

/// Esquina noroeste del COG de radar (UTM 35N, 1 m por píxel, 1024 × 1024).
final (double, double) sarOrigin = () {
  final (x, y) = Utm.forward(57.80, 28.40, 35);
  return (x.roundToDouble(), y.roundToDouble());
}();

double get sarE0 => sarOrigin.$1;
double get sarN0 => sarOrigin.$2;

/// Bloques de 128 px con valores distintos.
int sarValue(int col, int row) => 100 + 50 * ((col ~/ 128) + (row ~/ 128));

Uint8List sarCog() => writeTiff(
  levels: [
    TLevel(1024, 1024, (x, y, s) => sarValue(x, y)),
    TLevel(512, 512, (x, y, s) => sarValue(x * 2, y * 2)),
    TLevel(256, 256, (x, y, s) => sarValue(x * 4, y * 4)),
  ],
  bits: 16,
  tile: 256,
  compression: 8,
  predictor: 2,
  geoKeys: utm35,
  scale: const [1, 1, 0],
  tiepoint: [0, 0, 0, sarE0, sarN0, 0],
  nodata: '0',
);

/// (lat, lon) del centro de un píxel del COG de radar.
(double, double) sarLatLon(double col, double row) => Utm.inverse(sarE0 + col, sarN0 - row, 35);

/// Rejilla geográfica: esquina noroeste y paso en grados.
const geoLon0 = 28.30, geoLat0 = 57.85, geoStep = 0.0001;

double geoValue(int col, int row) => col < 10 && row < 10 ? -9999 : 0.5 + (col ~/ 40) + 10.0 * (row ~/ 40);

Uint8List geoStrips({int compression = 5, int predictor = 3, bool little = true, int rowsPerStrip = 8}) => writeTiff(
  levels: [TLevel(400, 300, (x, y, s) => geoValue(x, y))],
  bits: 32,
  format: 3,
  rowsPerStrip: rowsPerStrip,
  compression: compression,
  predictor: predictor,
  little: little,
  geoKeys: wgs84,
  scale: const [geoStep, geoStep, 0],
  tiepoint: const [0, 0, 0, geoLon0, geoLat0, 0],
  nodata: '-9999',
);

/// Chip de EarthView: 384 × 384 RGB de 8 bits, LZW con predictor 2,
/// teselas de 256 y un overview (como los reales).
const chipE0 = 377640.0, chipN0 = 5794190.0;

Uint8List earthViewChip() => writeTiff(
  levels: [
    TLevel(384, 384, (x, y, s) => x < 192 ? const [200, 40, 40][s] : const [40, 200, 40][s]),
    TLevel(192, 192, (x, y, s) => x < 96 ? const [200, 40, 40][s] : const [40, 200, 40][s]),
  ],
  bits: 8,
  spp: 3,
  tile: 256,
  compression: 5,
  predictor: 2,
  photometric: 2,
  geoKeys: utm36,
  scale: const [1, 1, 0],
  tiepoint: const [0, 0, 0, chipE0, chipN0, 0],
  nodata: '0',
);

const umbraAsset =
    'https://umbra-open-data-catalog.s3.us-west-2.amazonaws.com/sar-data/tasks/MIL/abc/2025-06-01-10-00-00_UMBRA-07/2025-06-01-10-00-00_UMBRA-07_GEC.tif';
const capellaAsset =
    'https://capella-open-data.s3.us-west-2.amazonaws.com/data/2024/3/1/CAPELLA_C13_SP_GEO_HH_20240301101010_20240301101020/CAPELLA_C13_SP_GEO_HH_20240301101010_20240301101020.tif';
const chipAsset =
    'https://satellogic-earthview.s3.us-west-2.amazonaws.com/data/tif/zone=36N/region=377640_5794190/date=2022-10-01/20221001_093637_SN24_36N_377640_5794190_VISUAL.tif';

/// El sitio de prueba, en el centro del COG de radar.
final pskov = () {
  final (lat, lon) = sarLatLon(512, 512);
  return ImintSite(
    id: 'ru-pskov-kresty',
    name: 'Pskov-Kresty',
    zone: ImintZone.leningrad,
    side: ImintSide.russia,
    kind: SiteKind.airfield,
    lat: lat,
    lon: lon,
  );
}();

const amari = ImintSite(
  id: 'ee-amari',
  name: 'Ämari',
  zone: ImintZone.natoBaltic,
  side: ImintSide.nato,
  kind: SiteKind.airfield,
  lat: 59.26,
  lon: 24.21,
);

Map<String, Object?> scene(
  String id,
  String source,
  String at,
  String asset, {
  required List<double> bbox,
  List<Map<String, Object?>> sites = const [],
  double gsd = 0.5,
  bool sar = true,
}) => {
  'id': id,
  'source': source,
  'provider': source,
  'sensor': 'PRUEBA',
  'sar': sar,
  'at': at,
  'gsd': gsd,
  'bbox': bbox,
  'fp': [
    [bbox[1], bbox[0]],
    [bbox[1], bbox[2]],
    [bbox[3], bbox[2]],
    [bbox[3], bbox[0]],
  ],
  'asset': asset,
  'item': asset.replaceAll('.tif', '.json'),
  'license': 'CC BY 4.0',
  'credit': OpenVhrProgram.byName(source)!.credit,
  'sites': sites,
};

Map<String, Object?> ref(String id, double km, {bool inBox = true, String side = 'russia'}) => {
  'id': id,
  'km': km,
  'inBox': inBox,
  'side': side,
};

/// Recuadro de un chip de EarthView a [dx] chips del centro del sitio.
List<double> chipBox(int dx) {
  final lon = pskov.lon + dx * 0.0065;
  return [lon - 0.003, pskov.lat - 0.0017, lon + 0.003, pskov.lat + 0.0017];
}

Map<String, Object?> indexJson() {
  final (s, w, n, e) = pskov.box;
  final full = [w, s, e, n];
  return {
    'version': 1,
    'generated': '2026-12-21T03:17:00Z',
    'radiusKm': 25,
    'scenes': [
      scene('umbra:aaa', 'umbra', '2025-06-01T10:00:00Z', umbraAsset, bbox: full, sites: [ref(pskov.id, 0)]),
      scene('capella:bbb', 'capella', '2024-03-01T10:10:10Z', capellaAsset, bbox: full, sites: [ref(pskov.id, 0)]),
      // A 12 km: cerca, pero fuera del recuadro.
      scene(
        'umbra:lejos',
        'umbra',
        '2025-01-01T00:00:00Z',
        umbraAsset.replaceAll('abc', 'lejos'),
        bbox: [w + 0.3, s, e + 0.3, n],
        sites: [ref(pskov.id, 12, inBox: false)],
      ),
      // Pasada A de EarthView: 6 chips; pasada B: 2.
      for (var i = 0; i < 6; i++)
        scene(
          'earthview:20220816_133724_SN21_36N_37${i}000_5794190',
          'earthview',
          '2022-08-16T13:37:24Z',
          chipAsset.replaceAll('377640_5794190', '37${i}000_5794190'),
          bbox: chipBox(i - 2),
          sites: [ref(pskov.id, (i - 2).abs() * 0.38)],
          gsd: 1,
          sar: false,
        ),
      scene(
        'earthview:20221001_093637_SN24_36N_377640_5794190',
        'earthview',
        '2022-10-01T09:36:37Z',
        chipAsset,
        bbox: chipBox(0),
        sites: [ref(pskov.id, 0)],
        gsd: 1,
        sar: false,
      ),
      scene(
        'earthview:20221001_093637_SN24_36N_378024_5794190',
        'earthview',
        '2022-10-01T09:36:37Z',
        chipAsset.replaceAll('377640_5794190', '378024_5794190'),
        bbox: chipBox(1),
        sites: [ref(pskov.id, 0.38)],
        gsd: 1,
        sar: false,
      ),
      // Un sitio de la OTAN.
      scene(
        'umbra:otan',
        'umbra',
        '2025-02-02T00:00:00Z',
        umbraAsset.replaceAll('abc', 'otan'),
        bbox: [24.1, 59.2, 24.3, 59.3],
        sites: [ref(amari.id, 0, side: 'nato')],
      ),
      // URL ajena a los buckets: se descarta.
      scene('umbra:ajena', 'umbra', '2025-03-03T00:00:00Z', 'https://example.com/x.tif', bbox: full, sites: [ref(pskov.id, 0)]),
    ],
  };
}

Uint8List gz(Object json) => Uint8List.fromList(gzip.encode(utf8.encode(jsonEncode(json))));

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('open_vhr_');
  });

  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  OpenVhrIndex makeIndex(RangeNet net, {DateTime Function()? clock}) =>
      OpenVhrIndex(net: net, dir: () async => tmp, clock: clock ?? () => now, isolate: false);

  group('índice', () {
    test('se baja comprimido, se guarda y no se vuelve a pedir en una semana', () async {
      final net = RangeNet({OpenVhrIndex.gzUrl: gz(indexJson())});
      var clock = now;
      final index = makeIndex(net, clock: () => clock);
      final c = await index.load();
      expect(c.scenes.length, 12, reason: 'la escena con URL ajena se descarta');
      expect(c.scenes.first.capturedAt.isAfter(c.scenes.last.capturedAt), isTrue);
      expect(File('${tmp.path}/open_vhr.json').existsSync(), isTrue);
      expect(net.requests.length, 1);

      // Otro arranque de la app: del disco, sin red.
      final again = makeIndex(net, clock: () => now.add(const Duration(days: 3)));
      expect((await again.load()).scenes.length, 12);
      expect(net.requests.length, 1);

      // A los 8 días se vuelve a bajar.
      clock = now.add(const Duration(days: 8));
      await index.load();
      expect(net.requests.length, 2);
    });

    test('sin el comprimido usa el JSON; sin red, el guardado', () async {
      final net = RangeNet({OpenVhrIndex.url: Uint8List.fromList(utf8.encode(jsonEncode(indexJson())))});
      final index = makeIndex(net);
      expect((await index.load()).scenes, isNotEmpty);
      expect(net.requests.map((r) => r.$1), [OpenVhrIndex.gzUrl, OpenVhrIndex.url]);

      final offline = makeIndex(RangeNet(), clock: () => now.add(const Duration(days: 30)));
      expect((await offline.load()).scenes.length, 12);
      expect((await makeIndex(RangeNet()).cached())?.scenes.length, 12);
    });

    test('un índice con otro formato falla', () async {
      final index = makeIndex(RangeNet({OpenVhrIndex.gzUrl: gz({'version': 9, 'scenes': []})}));
      await expectLater(index.load(), throwsA(isA<OpenVhrError>()));
    });

    test('filtro por sitio: cerca (25 km) y dentro del recuadro', () async {
      final c = OpenVhrCatalog.parse(indexJson());
      expect(c.near(pskov.id).map((s) => s.id), contains('umbra:lejos'));
      final ids = c.forSite(pskov).map((s) => s.id).toList();
      expect(ids, isNot(contains('umbra:lejos')));
      expect(ids, containsAll(['umbra:aaa', 'capella:bbb']));
      expect(ids, isNot(contains('umbra:otan')));
      expect(c.forSite(amari).map((s) => s.id), ['umbra:otan']);
    });
  });

  group('crédito y licencia', () {
    test('cada programa lleva CC BY 4.0 y su línea de crédito', () {
      expect(OpenVhrProgram.umbra.credit, 'Contains Umbra open data, licensed under CC BY 4.0');
      expect(OpenVhrProgram.capella.credit, 'Contains Capella Space open data, licensed under CC BY 4.0');
      expect(OpenVhrProgram.earthview.credit, 'Contains Satellogic EarthView open data, licensed under CC BY 4.0');
      expect(OpenVhrProgram.license, 'CC BY 4.0');
      expect(OpenVhrProgram.umbra.sar, isTrue);
      expect(OpenVhrProgram.earthview.sar, isFalse);
    });

    test('la candidata guarda crédito, licencia y GeoTIFF en su JSON', () {
      final c = OpenVhrCatalog.parse(indexJson()).byId('capella:bbb')!.toCandidate(siteId: pskov.id);
      expect(c.openData, isTrue);
      expect(c.license, 'CC BY 4.0');
      expect(c.credit, OpenVhrProgram.capella.credit);
      final back = OpenVhrCandidate.fromJson(jsonDecode(jsonEncode(c.toJson())))!;
      expect(back.credit, c.credit);
      expect(back.asset, capellaAsset);
      expect(back.openData, isTrue);
      expect(back.siteId, pskov.id);
      expect(VhrCandidate.fromJson(c.toJson())!.openData, isTrue);
    });

    test('solo URL de los tres buckets', () {
      expect(OpenVhrIndex.trusted(umbraAsset), isTrue);
      expect(OpenVhrIndex.trusted(chipAsset), isTrue);
      expect(OpenVhrIndex.trusted('https://capella-open-data.s3.amazonaws.com/data/x.tif'), isTrue);
      expect(OpenVhrIndex.trusted('https://evil.s3.amazonaws.com/x.tif'), isFalse);
      expect(OpenVhrIndex.trusted('http://capella-open-data.s3.amazonaws.com/x.tif'), isFalse);
    });
  });

  group('search', () {
    test('candidatas abiertas del sitio, de la más nueva a la más antigua', () async {
      final net = RangeNet({OpenVhrIndex.gzUrl: gz(indexJson())});
      final open = OpenVhr(net: net, index: makeIndex(net), dir: () async => tmp, isolate: false);
      final VhrSource src = open;
      expect(src.id, 'open');
      expect(open.paid, isFalse);
      final cands = await src.search(pskov);
      expect(cands, isNotEmpty);
      expect(cands.every((c) => c.openData && c.license == 'CC BY 4.0'), isTrue);
      expect(cands.every((c) => c is OpenVhrCandidate && c.credit.contains('CC BY 4.0')), isTrue);
      for (var i = 1; i < cands.length; i++) {
        expect(cands[i - 1].capturedAt.isBefore(cands[i].capturedAt), isFalse);
      }
      expect(cands.first.id, 'umbra:aaa');
      expect(cands.first.sar, isTrue);
      // EarthView: 4 chips de la pasada A (los más cercanos) y los 2 de la B.
      final passA = cands.where((c) => c.id.startsWith('earthview:20220816')).map((c) => c.id).toList();
      expect(passA.length, 4);
      expect(passA, isNot(contains('earthview:20220816_133724_SN21_36N_375000_5794190')));
      expect(cands.where((c) => c.id.startsWith('earthview:20221001')).length, 2);
      expect(cands.map((c) => c.id), isNot(contains('umbra:lejos')));
    });

    test('nada para sitios de la OTAN', () async {
      final net = RangeNet({OpenVhrIndex.gzUrl: gz(indexJson())});
      final src = OpenVhr(net: net, index: makeIndex(net), dir: () async => tmp, isolate: false);
      expect(await src.search(amari), isEmpty);
    });
  });

  group('GeoTIFF por rangos', () {
    test('COG de 16 bits en teselas: solo las teselas del recuadro, recorte y georreferencia', () async {
      final file = sarCog();
      final net = RangeNet({umbraAsset: file});
      final tiff = await GeoTiff.open(net, Uri.parse(umbraAsset));
      expect(tiff.levels.length, 3);
      expect(tiff.crs.isUtm, isTrue);
      expect(tiff.crs.zone, 35);
      expect(tiff.full.tiled, isTrue);
      expect(tiff.full.bits, 16);

      final (clat, clon) = sarLatLon(600.5, 400.5);
      final aoi = VhrAoi.around(clat, clon, 0.3);
      final win = tiff.window(aoi);
      expect(win.level, 0);
      expect(win.aoi.south, closeTo(aoi.south, 1e-9));
      expect(win.aoi.north, closeTo(aoi.north, 1e-9));
      expect(win.aoi.west, closeTo(aoi.west, 1e-9));
      expect(win.aoi.east, closeTo(aoi.east, 1e-9));
      expect(win.outWidth, inInclusiveRange(290, 310));
      expect(win.outHeight, inInclusiveRange(290, 310));
      expect(win.metersPerPixel, closeTo(1, 0.05));

      final before = net.served;
      final chunks = await tiff.fetch(win);
      // 6 de las 16 teselas de la imagen completa como mucho.
      expect(chunks.chunks.length, lessThanOrEqualTo(6));
      expect(net.served - before, lessThan(file.length ~/ 2));
      expect(net.requests.every((r) => r.$2 != null), isTrue, reason: 'todo por rangos');

      final r = chunks.decode();
      expect(r.width, win.outWidth);
      expect(r.coverage, 1);
      var checked = 0;
      for (var oy = 2; oy < r.height; oy += 9) {
        for (var ox = 2; ox < r.width; ox += 9) {
          final lat = win.aoi.north - (oy + 0.5) / r.height * (win.aoi.north - win.aoi.south);
          final lon = win.aoi.west + (ox + 0.5) / r.width * (win.aoi.east - win.aoi.west);
          final (x, y) = Utm.forward(lat, lon, 35);
          final col = x - sarE0, row = sarN0 - y;
          if (col % 128 < 3 || col % 128 > 125 || row % 128 < 3 || row % 128 > 125) continue;
          expect(r.bands.first[oy * r.width + ox], sarValue(col.floor(), row.floor()), reason: 'píxel ($ox, $oy)');
          checked++;
        }
      }
      expect(checked, greaterThan(500));
    });

    test('elige el overview que da unos target px de lado', () async {
      final net = RangeNet({umbraAsset: sarCog()});
      final tiff = await GeoTiff.open(net, Uri.parse(umbraAsset));
      final (clat, clon) = sarLatLon(600.5, 400.5);
      final win = tiff.window(VhrAoi.around(clat, clon, 0.3), target: 64);
      expect(win.level, 2);
      expect(math.max(win.outWidth, win.outHeight), lessThanOrEqualTo(64));
      final r = (await tiff.fetch(win)).decode();
      expect(r.bands.first[(r.height ~/ 2) * r.width + r.width ~/ 2], sarValue(600, 400));
    });

    test('GeoTIFF en tiras de 32 bits flotante (LZW, predictor 3, EPSG:4326): recorte, borde y nodata', () async {
      const url = 'https://capella-open-data.s3.us-west-2.amazonaws.com/data/tiras.tif';
      final file = geoStrips();
      final net = RangeNet({url: file});
      final tiff = await GeoTiff.open(net, Uri.parse(url));
      final before = net.served;
      expect(tiff.crs.isUtm, isFalse);
      expect(tiff.full.tiled, isFalse);
      expect(tiff.full.format, 3);
      expect(tiff.full.nodata, -9999);

      // Se sale por el este: el recorte acaba en el borde de la imagen.
      const aoi = VhrAoi(south: 57.825, west: 28.33, north: 57.835, east: 28.35);
      final win = tiff.window(aoi);
      expect(win.aoi.east, closeTo(geoLon0 + 400 * geoStep, 1e-9));
      expect(win.aoi.west, closeTo(28.33, 1e-9));
      expect(win.aoi.north, closeTo(57.835, 1e-9));
      final chunks = await tiff.fetch(win);
      // Solo las tiras de las filas 150–250 (de 38).
      expect(chunks.chunks.length, lessThanOrEqualTo(15));
      expect(net.served - before, lessThan(file.length ~/ 2));
      final r = chunks.decode();
      var checked = 0;
      for (var oy = 1; oy < r.height; oy += 5) {
        for (var ox = 1; ox < r.width; ox += 5) {
          final lat = win.aoi.north - (oy + 0.5) / r.height * (win.aoi.north - win.aoi.south);
          final lon = win.aoi.west + (ox + 0.5) / r.width * (win.aoi.east - win.aoi.west);
          final col = (lon - geoLon0) / geoStep, row = (geoLat0 - lat) / geoStep;
          if (col % 40 < 2 || col % 40 > 38 || row % 40 < 2 || row % 40 > 38 || col > 398) continue;
          expect(r.bands.first[oy * r.width + ox], closeTo(geoValue(col.floor(), row.floor()), 1e-6));
          checked++;
        }
      }
      expect(checked, greaterThan(100));

      // Esquina noroeste: los 10 × 10 primeros píxeles son nodata.
      final corner = tiff.window(
        const VhrAoi(south: geoLat0 - 30 * geoStep, west: geoLon0, north: geoLat0, east: geoLon0 + 30 * geoStep),
      );
      final rc = (await tiff.fetch(corner)).decode();
      expect(rc.bands.first[rc.width + 1].isNaN, isTrue);
      expect(rc.bands.first[(rc.height - 2) * rc.width + rc.width - 2], closeTo(0.5, 1e-6));
      expect(rc.coverage, lessThan(1));
    });

    test('tiras sin comprimir y en big-endian: se leen solo las columnas de cada fila', () async {
      const url = 'https://capella-open-data.s3.us-west-2.amazonaws.com/data/crudo.tif';
      final file = geoStrips(compression: 1, predictor: 1, little: false, rowsPerStrip: 300);
      final net = RangeNet({url: file});
      final tiff = await GeoTiff.open(net, Uri.parse(url));
      expect(tiff.little, isFalse);
      const aoi = VhrAoi(south: 57.835, west: 28.31, north: 57.840, east: 28.32);
      final win = tiff.window(aoi);
      final before = net.served;
      final chunks = await tiff.fetch(win);
      expect(chunks.chunks.every((c) => c.$3), isTrue, reason: 'fila a fila, solo sus columnas');
      expect(chunks.chunks.length, inInclusiveRange(45, 55));
      expect(net.served - before, lessThan(file.length ~/ 4));
      final r = chunks.decode();
      final lat = (aoi.south + aoi.north) / 2, lon = (aoi.west + aoi.east) / 2;
      final col = ((lon - geoLon0) / geoStep).floor(), row = ((geoLat0 - lat) / geoStep).floor();
      expect(r.bands.first[(r.height ~/ 2) * r.width + r.width ~/ 2], closeTo(geoValue(col, row), 1e-6));
    });

    test('fuera de la imagen', () async {
      final net = RangeNet({umbraAsset: sarCog()});
      final tiff = await GeoTiff.open(net, Uri.parse(umbraAsset));
      expect(() => tiff.window(VhrAoi.around(50, 20, 1)), throwsA(isA<CogError>()));
    });

    test('LZW: ida y vuelta, también con la tabla llena', () {
      final rnd = math.Random(7);
      final data = Uint8List.fromList([for (var i = 0; i < 40000; i++) i % 7 == 0 ? rnd.nextInt(256) : (i ~/ 13) & 0xff]);
      expect(lzwDecode(lzwEncode(data), data.length), data);
      expect(packBitsDecode(Uint8List.fromList([2, 1, 2, 3, 0xfe, 9]), 6), [1, 2, 3, 9, 9, 9]);
    });

    test('UTM: ida y vuelta y EPSG', () {
      final (x, y) = Utm.forward(57.78, 28.39, 35);
      final (lat, lon) = Utm.inverse(x, y, 35);
      expect(lat, closeTo(57.78, 1e-7));
      expect(lon, closeTo(28.39, 1e-7));
      expect(GeoCrs.fromEpsg(32635)!.zone, 35);
      expect(GeoCrs.fromEpsg(32735)!.south, isTrue);
      expect(GeoCrs.fromEpsg(4326)!.isUtm, isFalse);
      expect(GeoCrs.fromEpsg(3857), isNull);
    });
  });

  group('fetch', () {
    test('radar de Umbra: JPEG en la carpeta privada con crédito y licencia', () async {
      final net = RangeNet({OpenVhrIndex.gzUrl: gz(indexJson()), umbraAsset: sarCog()});
      final src = OpenVhr(net: net, index: makeIndex(net), dir: () async => tmp, isolate: false);
      final cands = await src.search(pskov);
      final umbra = cands.firstWhere((c) => c.id == 'umbra:aaa');
      final (clat, clon) = sarLatLon(512, 512);
      final aoi = VhrAoi.around(clat, clon, 0.5);
      final image = await src.fetch(umbra, aoi);
      expect(image.credit, 'Contains Umbra open data, licensed under CC BY 4.0');
      expect(image.license, 'CC BY 4.0');
      expect(image.openData, isTrue);
      expect(image.sar, isTrue);
      expect(image.costUsd, 0);
      expect(image.provider, 'Umbra');
      expect(image.siteId, pskov.id);
      expect(image.candidateId, 'umbra:aaa');
      expect(image.capturedAt, DateTime.utc(2025, 6, 1, 10));
      expect(image.path, startsWith(tmp.path));
      expect(image.aoi.south, closeTo(aoi.south, 1e-9));
      final jpg = img.decodeJpg(File(image.path).readAsBytesSync())!;
      expect(jpg.width, image.width);
      expect(jpg.height, image.height);
      expect(image.width, inInclusiveRange(480, 520));
      expect(File(image.path.replaceAll('.jpg', '.json')).existsSync(), isTrue);

      // El mismo recorte no se vuelve a bajar.
      final asked = net.requests.length;
      final again = await src.fetch(umbra, aoi);
      expect(again.id, image.id);
      expect(net.requests.length, asked);
      expect((await src.cachedImages(pskov.id)).map((i) => i.id), [image.id]);
    });

    test('EarthView: el chip entero, en color', () async {
      final net = RangeNet({OpenVhrIndex.gzUrl: gz(indexJson()), chipAsset: earthViewChip()});
      final src = OpenVhr(net: net, index: makeIndex(net), dir: () async => tmp, isolate: false);
      final cands = await src.search(pskov);
      final chip = cands.firstWhere((c) => c.id == 'earthview:20221001_093637_SN24_36N_377640_5794190');
      expect(chip.sar, isFalse);
      // El recuadro no importa: va el chip entero.
      final image = await src.fetch(chip, VhrAoi.around(pskov.lat, pskov.lon, 2));
      expect(image.credit, 'Contains Satellogic EarthView open data, licensed under CC BY 4.0');
      expect(image.provider, 'Satellogic');
      final (n, w) = Utm.inverse(chipE0, chipN0, 36);
      final (s, e) = Utm.inverse(chipE0 + 384, chipN0 - 384, 36);
      expect(image.aoi.north, closeTo(n, 0.0002));
      expect(image.aoi.west, closeTo(w, 0.0002));
      expect(image.aoi.south, closeTo(s, 0.0002));
      expect(image.aoi.east, closeTo(e, 0.0002));
      expect(image.width, inInclusiveRange(380, 400));
      final jpg = img.decodeJpg(File(image.path).readAsBytesSync())!;
      final left = jpg.getPixel(jpg.width ~/ 4, jpg.height ~/ 2);
      final right = jpg.getPixel(jpg.width * 3 ~/ 4, jpg.height ~/ 2);
      expect(left.r, greaterThan(160));
      expect(left.g, lessThan(90));
      expect(right.g, greaterThan(160));
      expect(right.r, lessThan(90));
    });

    test('una candidata de un sitio de la OTAN no se baja', () async {
      final net = RangeNet({OpenVhrIndex.gzUrl: gz(indexJson()), umbraAsset.replaceAll('abc', 'otan'): sarCog()});
      final index = makeIndex(net);
      final src = OpenVhr(net: net, index: index, dir: () async => tmp, isolate: false);
      final otan = (await index.load()).byId('umbra:otan')!.toCandidate();
      await expectLater(src.fetch(otan, VhrAoi.around(59.26, 24.21, 1)), throwsA(isA<OpenVhrError>()));
    });

    test('con un tope de datos pequeño se niega antes de bajar', () async {
      final net = RangeNet({OpenVhrIndex.gzUrl: gz(indexJson()), umbraAsset: sarCog()});
      final src = OpenVhr(net: net, index: makeIndex(net), dir: () async => tmp, isolate: false, maxBytes: 50);
      final umbra = (await src.search(pskov)).firstWhere((c) => c.id == 'umbra:aaa');
      final (clat, clon) = sarLatLon(512, 512);
      await expectLater(src.fetch(umbra, VhrAoi.around(clat, clon, 0.5)), throwsA(isA<OpenVhrError>()));
    });
  });
}
