import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:centinela/app/keys/user_keys.dart';
import 'package:centinela/app/vhr/detect.dart';
import 'package:centinela/app/vhr/geotiff.dart';
import 'package:centinela/app/vhr/skyfi.dart';
import 'package:centinela/app/vhr/vhr_service.dart';
import 'package:centinela/app/vhr/wayback/wayback.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/imint.dart';
import 'package:centinela/core/vhr.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

final t0 = DateTime.utc(2026, 12, 22, 9);

const pskov = ImintSite(
  id: 'ru-pskov-kresty',
  name: 'Pskov-Kresty',
  zone: ImintZone.leningrad,
  side: ImintSide.russia,
  kind: SiteKind.airfield,
  lat: 57.7813,
  lon: 28.3938,
);

const baranovichi = ImintSite(
  id: 'by-baranovichi',
  name: 'Baránovichi',
  zone: ImintZone.belarus,
  side: ImintSide.belarus,
  kind: SiteKind.airfield,
  lat: 53.11,
  lon: 26.03,
);

const amari = ImintSite(
  id: 'ee-amari',
  name: 'Ämari',
  zone: ImintZone.natoBaltic,
  side: ImintSide.nato,
  kind: SiteKind.airfield,
  lat: 59.26,
  lon: 24.21,
);

final aoi = VhrAoi.around(pskov.lat, pskov.lon, 1);

VhrCandidate cand(String id, {required int day, double gsd = 0.5, String provider = 'Vantor', bool open = false}) =>
    VhrCandidate(id: id, provider: provider, capturedAt: DateTime.utc(2026, 12, day, 9), gsdM: gsd, openData: open);

VhrImage picture(String id, {String site = '', String candidate = 'c'}) => VhrImage(
  id: id,
  siteId: site,
  candidateId: candidate,
  provider: 'Prueba',
  capturedAt: DateTime.utc(2026, 12, 1, 9),
  gsdM: 0.5,
  path: '/datos/$id.jpg',
  width: 100,
  height: 100,
  aoi: aoi,
  credit: 'Prueba',
);

VhrCue cueOf(ImintSite site, DateTime at) => VhrCue(source: 'vigia', at: at, site: site, reason: 'cambio medido');

VhrBuy buyOf(ImintSite site, VhrCandidate c) => VhrBuy(source: 'pantalla', at: t0, siteId: site.id, candidate: c, aoi: aoi);

/// Fuente gratuita falsa (como los datos abiertos).
class FakeSource extends VhrSource {
  FakeSource(this.id, this.found);

  @override
  final String id;

  @override
  String get name => 'Fuente $id';

  final List<VhrCandidate> found;
  int searches = 0;
  final fetched = <String>[];

  @override
  Future<List<VhrCandidate>> search(ImintSite site) async {
    searches++;
    return found;
  }

  @override
  Future<VhrImage> fetch(VhrCandidate candidate, VhrAoi aoi) async {
    fetched.add(candidate.id);
    return picture('img-${candidate.id}', candidate: candidate.id);
  }
}

/// Tienda falsa (como SkyFi): cuenta cada precio, pedido y descarga.
class FakeShop extends VhrOrderSource {
  FakeShop(this.found, {this.price});

  @override
  String get id => 'tienda';

  @override
  String get name => 'Tienda';

  final List<VhrCandidate> found;
  double? price;
  bool key = true;
  int searches = 0;
  int collects = 0;
  final quotes = <String>[];
  final orders = <String>[];
  VhrOrderTicket status = const VhrOrderTicket(orderId: 'o', status: VhrService.processing);

  @override
  Future<bool> ready() async => key;

  @override
  Future<List<VhrCandidate>> search(ImintSite site) async {
    searches++;
    return found;
  }

  @override
  Future<VhrImage> fetch(VhrCandidate candidate, VhrAoi aoi) => throw StateError('el centro no baja de la tienda sin pedido');

  @override
  Future<double?> quote(VhrCandidate candidate, VhrAoi aoi) async {
    quotes.add(candidate.id);
    return price;
  }

  @override
  Future<VhrOrderTicket> order(VhrCandidate candidate, VhrAoi aoi) async {
    orders.add(candidate.id);
    return VhrOrderTicket(orderId: 'o-${candidate.id}', costUsd: price);
  }

  @override
  Future<VhrOrderTicket> check(String orderId) async =>
      VhrOrderTicket(orderId: orderId, status: status.status, done: status.done, failed: status.failed);

  @override
  Future<VhrImage> collect(VhrOrderTicket ticket, VhrCandidate candidate, VhrAoi aoi) async {
    collects++;
    return picture('img-${candidate.id}', candidate: candidate.id);
  }
}

/// Todo lo que pasa por el bus.
class Seen {
  Seen(EventBus bus) {
    bus.all.listen(events.add);
  }
  final events = <AppEvent>[];

  List<T> of<T extends AppEvent>() => [
    for (final e in events)
      if (e is T) e,
  ];
}

VhrService hub(
  List<VhrSource> sources, {
  Directory? dir,
  Map<String, String> keys = const {},
  DateTime Function()? clock,
}) => VhrService(
  sources: sources,
  keys: UserKeys(MemorySecretStore(Map.of(keys))),
  dir: () async => dir,
  clock: clock ?? (() => t0),
  pollEvery: null,
);

// ───────────────────────────────────────────────────────── GeoTIFF ──

/// LZW de TIFF como libtiff (comprobado contra Pillow): el cambio de tamaño
/// del código va un código por detrás del lector.
Uint8List lzwEncode(Uint8List data) {
  final out = <int>[];
  var acc = 0, nbits = 0;
  void put(int code, int width) {
    acc = (acc << width) | code;
    nbits += width;
    while (nbits >= 8) {
      nbits -= 8;
      out.add((acc >> nbits) & 0xFF);
    }
    acc &= (1 << nbits) - 1;
  }

  final table = <int, int>{};
  var next = 258, width = 9;
  put(256, width);
  var cur = data.first;
  for (var i = 1; i < data.length; i++) {
    final b = data[i];
    final hit = table[(cur << 8) | b];
    if (hit != null) {
      cur = hit;
      continue;
    }
    put(cur, width);
    table[(cur << 8) | b] = next++;
    if (next >= (1 << width) && width < 12) width++;
    if (next >= 4094) {
      put(256, width);
      table.clear();
      next = 258;
      width = 9;
    }
    cur = b;
  }
  put(cur, width);
  next++;
  if (next >= (1 << width) && width < 12) width++;
  put(257, width);
  if (nbits > 0) out.add((acc << (8 - nbits)) & 0xFF);
  return Uint8List.fromList(out);
}

typedef Geo = ({double x, double y, double sx, double sy});

/// Un GeoTIFF sintético: [px] da el valor de cada banda de cada píxel; la
/// esquina noroeste está en (x, y) del sistema [epsg].
Uint8List geoTiff({
  required int width,
  required int height,
  required int spp,
  required int bits,
  required int Function(int x, int y, int band) px,
  required Geo geo,
  required int epsg,
  bool little = true,
  bool tiled = true,
  int block = 16,
  int compression = 1,
  int predictor = 1,
}) {
  final en = little ? Endian.little : Endian.big;
  final bps = bits ~/ 8;
  final bw = tiled ? block : width;
  final across = tiled ? (width + block - 1) ~/ block : 1;
  final down = (height + block - 1) ~/ block;
  final blocks = <Uint8List>[];
  for (var by = 0; by < down; by++) {
    for (var bx = 0; bx < across; bx++) {
      final rows = tiled ? block : math.min(block, height - by * block);
      final raw = ByteData(bw * rows * spp * bps);
      for (var y = 0; y < rows; y++) {
        for (var x = 0; x < bw; x++) {
          final gx = bx * bw + x, gy = by * block + y;
          for (var b = 0; b < spp; b++) {
            final v = gx < width && gy < height ? px(gx, gy, b) : 0;
            final i = (y * bw + x) * spp + b;
            if (bps == 1) {
              raw.setUint8(i, v);
            } else {
              raw.setUint16(i * 2, v, en);
            }
          }
        }
      }
      if (predictor == 2) {
        final row = bw * spp;
        for (var y = 0; y < rows; y++) {
          for (var i = row - 1; i >= spp; i--) {
            final p = y * row + i, q = p - spp;
            if (bps == 1) {
              raw.setUint8(p, (raw.getUint8(p) - raw.getUint8(q)) & 0xFF);
            } else {
              raw.setUint16(p * 2, (raw.getUint16(p * 2, en) - raw.getUint16(q * 2, en)) & 0xFFFF, en);
            }
          }
        }
      }
      final bytes = raw.buffer.asUint8List();
      blocks.add(switch (compression) {
        5 => lzwEncode(bytes),
        8 => Uint8List.fromList(zlib.encode(bytes)),
        _ => bytes,
      });
    }
  }

  final out = BytesBuilder();
  void put(int v, int size) {
    final d = ByteData(size);
    if (size == 2) {
      d.setUint16(0, v, en);
    } else {
      d.setUint32(0, v, en);
    }
    out.add(d.buffer.asUint8List());
  }

  void f64(double v) => out.add((ByteData(8)..setFloat64(0, v, en)).buffer.asUint8List());
  void pad() {
    if (out.length.isOdd) out.addByte(0);
  }

  out.add(little ? [0x49, 0x49] : [0x4D, 0x4D]);
  put(42, 2);
  put(0, 4); // el directorio va al final
  final offsets = <int>[];
  for (final b in blocks) {
    offsets.add(out.length);
    out.add(b);
    pad();
  }
  final bitsAt = out.length;
  for (var b = 0; b < spp; b++) {
    put(bits, 2);
  }
  pad();
  final offAt = out.length;
  for (final o in offsets) {
    put(o, 4);
  }
  final cntAt = out.length;
  for (final b in blocks) {
    put(b.length, 4);
  }
  final scaleAt = out.length;
  for (final v in [geo.sx, geo.sy, 0.0]) {
    f64(v);
  }
  final tieAt = out.length;
  for (final v in [0.0, 0.0, 0.0, geo.x, geo.y, 0.0]) {
    f64(v);
  }
  final keysAt = out.length;
  final projected = epsg != 4326;
  final keys = [1, 1, 0, 3, 1024, 0, 1, projected ? 1 : 2, 1025, 0, 1, 1, projected ? 3072 : 2048, 0, 1, epsg];
  for (final k in keys) {
    put(k, 2);
  }
  pad();

  final n = blocks.length;
  // (etiqueta, tipo, cuántos, valor o posición)
  final entries = <(int, int, int, int)>[
    (256, 4, 1, width),
    (257, 4, 1, height),
    (258, 3, spp, spp == 1 ? bits : bitsAt),
    (259, 3, 1, compression),
    (262, 3, 1, spp >= 3 ? 2 : 1),
    if (!tiled) (273, 4, n, n == 1 ? offsets.first : offAt),
    (277, 3, 1, spp),
    if (!tiled) (278, 4, 1, block),
    if (!tiled) (279, 4, n, n == 1 ? blocks.first.length : cntAt),
    if (predictor != 1) (317, 3, 1, predictor),
    if (tiled) (322, 3, 1, block),
    if (tiled) (323, 3, 1, block),
    if (tiled) (324, 4, n, n == 1 ? offsets.first : offAt),
    if (tiled) (325, 4, n, n == 1 ? blocks.first.length : cntAt),
    (33550, 12, 3, scaleAt),
    (33922, 12, 6, tieAt),
    (34735, 3, keys.length, keysAt),
  ];
  final ifdAt = out.length;
  put(entries.length, 2);
  for (final (tag, type, count, value) in entries) {
    put(tag, 2);
    put(type, 2);
    put(count, 4);
    if (type == 3 && count == 1) {
      put(value, 2);
      put(0, 2);
    } else {
      put(value, 4);
    }
  }
  put(0, 4);
  final bytes = out.toBytes();
  ByteData.sublistView(bytes).setUint32(4, ifdAt, en);
  return bytes;
}

/// El centro de Pskov-Kresty y su UTM 35N con las series de Krüger (otra
/// fórmula, calculada aparte): referencia independiente del lector.
const lat = 57.7813, lon = 28.3938;
const east = 582884.5921, north = 6405215.0066;

/// 80 × 60 píxeles con la esquina (40, 30) justo en el centro del sitio.
const Geo utmGeo = (x: east - 40 * 0.5, y: north + 30 * 0.5, sx: 0.5, sy: 0.5);
const Geo wgsGeo = (x: lon - 40 * 1e-5, y: lat + 30 * 1e-5, sx: 1e-5, sy: 1e-5);

/// Cuadrante del píxel: 0 arriba a la izquierda, 1 arriba a la derecha, 2
/// abajo a la izquierda y 3 abajo a la derecha del centro.
int quadrant(int x, int y) => (x < 40 ? 0 : 1) + (y < 30 ? 0 : 2);
const values8 = [10, 60, 160, 210];
const values16 = [1000, 1500, 3000, 3500];

Uint8List sample({
  required int bits,
  required int spp,
  required int epsg,
  bool little = true,
  bool tiled = true,
  int compression = 1,
  int predictor = 1,
}) => geoTiff(
  width: 80,
  height: 60,
  spp: spp,
  bits: bits,
  px: (x, y, b) => bits == 8 ? values8[quadrant(x, y)] + b : values16[quadrant(x, y)],
  geo: epsg == 4326 ? wgsGeo : utmGeo,
  epsg: epsg,
  little: little,
  tiled: tiled,
  block: tiled ? 16 : 7,
  compression: compression,
  predictor: predictor,
);

List<int> rgbAt(GeoTiffCrop c, int i, int j) => c.rgb.sublist((j * c.width + i) * 3, (j * c.width + i) * 3 + 3);

// ──────────────────────────────────────────────────────────── SkyFi ──

/// La API de SkyFi falsa: catálogo, precio, pedido, estado y descarga con
/// redirección a un enlace firmado.
class FakeSkyfi implements SkyfiHttp {
  FakeSkyfi(this.tiff);
  final Uint8List tiff;
  final calls = <({String method, Uri url, Map<String, String> headers, String? body})>[];

  static final archives = [
    {
      'archiveId': 'v-30',
      'identifier': 'WV3-1',
      'provider': 'VANTOR',
      'constellation': 'WorldView',
      'productType': 'DAY',
      'platformResolution': 30,
      'resolution': 'VERY HIGH',
      'captureTimestamp': '2026-12-10T09:30:00+00:00',
      'cloudCoveragePercent': 5,
      'offNadirAngle': 12,
      'footprint': 'POLYGON ((28.3 57.7, 28.5 57.7, 28.5 57.9, 28.3 57.9, 28.3 57.7))',
      'minSqKm': 1,
      'maxSqKm': 100,
      'priceForOneSquareKm': 19,
      'priceFullScene': 1900,
      'totalAreaSquareKm': 100,
      'gsd': 0.3,
      'openData': false,
      'thumbnailUrls': {'300x300': 'https://x.example.com/t300.png', '1000x1000': 'https://x.example.com/t1000.png'},
    },
    {
      'archiveId': 'u-sar',
      'provider': 'UMBRA',
      'constellation': 'Umbra',
      'productType': 'SAR',
      'platformResolution': 50,
      'captureTimestamp': '2026-12-12T03:00:00+00:00',
      'gsd': 0.5,
      'openData': true,
      'priceForOneSquareKm': 0,
      'footprint': '',
    },
    {
      'archiveId': 's-nubes',
      'provider': 'SATELLOGIC',
      'productType': 'DAY',
      'platformResolution': 70,
      'gsd': 0.7,
      'cloudCoveragePercent': 80,
      'captureTimestamp': '2026-12-11T10:00:00+00:00',
      'priceForOneSquareKm': 4,
    },
    {
      'archiveId': 's2',
      'provider': 'SENTINEL2',
      'productType': 'MULTISPECTRAL',
      'platformResolution': 1000,
      'gsd': 10,
      'captureTimestamp': '2026-12-11T10:00:00+00:00',
      'openData': true,
    },
  ];

  static SkyfiReply reply(int status, Object body) => (status: status, body: jsonEncode(body), location: null);

  @override
  Future<SkyfiReply> send(String method, Uri url, Map<String, String> headers, [String? body]) async {
    calls.add((method: method, url: url, headers: headers, body: body));
    final p = url.path;
    if (method == 'POST' && p.endsWith('/archives')) {
      return reply(200, {'request': <String, Object>{}, 'archives': archives, 'nextPage': null});
    }
    if (method == 'POST' && p.endsWith('/order-archive/validate')) {
      return reply(200, {'estimatedCostCents': 2500, 'provider': 'VANTOR', 'aoiSqkm': 1.0});
    }
    if (method == 'POST' && p.endsWith('/order-archive')) {
      return reply(201, {
        'id': 'item-1',
        'orderId': 'ord-1',
        'itemId': 'item-1',
        'archiveId': 'v-30',
        'status': 'CREATED',
        'orderCost': 2500,
        'aoiSqkm': 1.0,
        'createdAt': '2026-12-22T09:00:00+00:00',
      });
    }
    if (method == 'GET' && p.endsWith('/orders/ord-1')) {
      return reply(200, {
        'id': 'item-1',
        'orderId': 'ord-1',
        'status': 'PROCESSING_COMPLETE',
        'orderCost': 2500,
        'events': [
          {'status': 'CREATED', 'timestamp': '2026-12-22T09:00:00+00:00', 'message': null},
          {'status': 'PROCESSING_COMPLETE', 'timestamp': '2026-12-22T11:00:00+00:00', 'message': 'Listo'},
        ],
      });
    }
    return reply(404, {'detail': 'No existe'});
  }

  @override
  Future<SkyfiReply> fetch(
    Uri url,
    Map<String, String> headers,
    File to, {
    bool follow = false,
    int maxBytes = SkyfiClient.maxDownloadBytes,
  }) async {
    calls.add((method: 'GET', url: url, headers: headers, body: null));
    if (url.host == 'app.skyfi.com' && url.path.endsWith('/orders/ord-1/view-ready')) {
      return (status: 307, body: '', location: 'https://descargas.example.com/firmado?sig=1');
    }
    if (url.host == 'descargas.example.com') {
      await to.writeAsBytes(tiff, flush: true);
      return (status: 200, body: '', location: null);
    }
    return (status: 404, body: '', location: null);
  }
}

void main() {
  group('centro de alta resolución', () {
    test('gratis primero, luego la más reciente y la de más detalle; el mismo sitio, una vez cada 12 h', () async {
      var now = t0;
      final shop = FakeShop([
        cand('pago-vieja', day: 2, gsd: 0.3),
        cand('pago-nueva', day: 20, gsd: 0.3),
        // La misma imagen abierta de Umbra que la otra fuente: se queda una.
        cand('umbra-tienda', day: 5, provider: 'Umbra', open: true),
      ], price: 20);
      final open = FakeSource('abiertos', [
        cand('umbra-1', day: 5, provider: 'Umbra', open: true),
        cand('satellogic', day: 10, gsd: 0.7, provider: 'Satellogic', open: true),
        cand('capella-1', day: 10, provider: 'Capella', open: true),
      ]);
      final bus = EventBus();
      final seen = Seen(bus);
      hub([shop, open], clock: () => now).attach(bus);
      bus.publish(cueOf(pskov, now));
      await pumpEventQueue(times: 40);

      final cat = seen.of<VhrCatalog>().single;
      expect(cat.siteId, pskov.id);
      expect(cat.failed, isNull);
      final order = ['capella-1', 'satellogic', 'umbra-1', 'pago-nueva', 'pago-vieja'];
      expect([for (final c in cat.candidates) c.id], order);
      final board = seen.of<VhrBoard>().last;
      expect([for (final c in board.catalog[pskov.id]!) c.id], order);
      expect(board.hasKey, isTrue);
      expect(board.capMonthUsd, 0);
      expect(board.autoBuy, isFalse);
      expect(board.note, contains('0 USD no se compra nada'));
      expect(shop.quotes, isEmpty);

      // A las 6 h: el catálogo guardado, sin buscar.
      now = t0.add(const Duration(hours: 6));
      bus.publish(cueOf(pskov, now));
      await pumpEventQueue(times: 40);
      expect(seen.of<VhrCatalog>(), hasLength(2));
      expect(seen.of<VhrCatalog>().last.candidates, hasLength(5));
      expect((shop.searches, open.searches), (1, 1));

      // A las 13 h: otra vez.
      now = t0.add(const Duration(hours: 13));
      bus.publish(cueOf(pskov, now));
      await pumpEventQueue(times: 40);
      expect((shop.searches, open.searches), (2, 2));

      // Sin clave, la tienda no se usa (ni cuenta como fallo).
      shop.key = false;
      now = t0.add(const Duration(hours: 30));
      bus.publish(cueOf(pskov, now));
      await pumpEventQueue(times: 40);
      expect(shop.searches, 2);
      expect([for (final c in seen.of<VhrCatalog>().last.candidates) c.id], ['capella-1', 'satellogic', 'umbra-1']);
      expect(seen.of<VhrBoard>().last.hasKey, isFalse);
      expect(seen.of<VhrBoard>().last.note, contains('no hay clave'));
    });

    test('política de lado: la OTAN no tiene alta resolución; Bielorrusia, sí', () async {
      final shop = FakeShop([cand('p', day: 20)], price: 10);
      final open = FakeSource('abiertos', [cand('a', day: 3, provider: 'Umbra', open: true)]);
      final bus = EventBus();
      final seen = Seen(bus);
      final h = hub([shop, open])..attach(bus);

      final c = await h.cue(cueOf(amari, t0));
      expect(c.candidates, isEmpty);
      expect(c.failed, VhrService.notAllowed);
      expect(shop.searches + open.searches, 0);

      // Algo de un sitio de la OTAN no está en el catálogo: ni se baja ni se compra.
      await h.settings(capMonthUsd: 100);
      await h.buy(buyOf(amari, cand('p', day: 20)));
      await h.buy(buyOf(amari, cand('a', day: 3, provider: 'Umbra', open: true)));
      await pumpEventQueue();
      expect(shop.quotes, isEmpty);
      expect(shop.orders, isEmpty);
      expect(open.fetched, isEmpty);
      expect(seen.of<VhrOrderUpdate>().map((u) => u.status), [VhrService.failed, VhrService.failed]);
      expect(seen.of<VhrOrderUpdate>().first.note, VhrService.notInCatalog);

      final by = await h.cue(cueOf(baranovichi, t0));
      expect([for (final x in by.candidates) x.id], ['a', 'p']);
    });

    test('nada de pago sin VhrBuy (ni con tope ni con la compra automática); lo gratis se baja y se anuncia', () async {
      final shop = FakeShop([cand('p', day: 20)], price: 5);
      final open = FakeSource('abiertos', [cand('a', day: 3, provider: 'Umbra', open: true)]);
      final bus = EventBus();
      final seen = Seen(bus);
      final h = hub([shop, open])..attach(bus);
      bus.publish(VhrSettings(source: 'ajustes', at: t0, capMonthUsd: 100, autoBuy: true));
      await pumpEventQueue();
      expect(h.capMonthUsd, 100);
      expect(h.autoBuy, isTrue);

      await h.cue(cueOf(pskov, t0));
      await h.pollOrders();
      await pumpEventQueue(times: 40);
      expect(shop.quotes, isEmpty);
      expect(shop.orders, isEmpty);
      expect(seen.of<VhrOrderUpdate>(), isEmpty);
      expect(seen.of<VhrBoard>().last.note, contains('nada se paga sin una orden de compra'));

      // Lo gratuito, con su VhrBuy: se baja directamente y sale un VhrReady.
      bus.publish(buyOf(pskov, cand('a', day: 3, provider: 'Umbra', open: true)));
      await pumpEventQueue(times: 40);
      expect(open.fetched, ['a']);
      expect(shop.orders, isEmpty);
      final ready = seen.of<VhrReady>().single;
      expect(ready.source, VhrService.source);
      expect(ready.image.siteId, pskov.id);
      expect(ready.image.costUsd, 0);
      expect(seen.of<VhrOrderUpdate>().map((u) => u.status), [VhrService.downloading, VhrService.ready]);
      final b = seen.of<VhrBoard>().last;
      expect(b.images.single.id, 'img-a');
      expect(b.orders['a']!.status, VhrService.ready);
      expect(b.spentMonthUsd, 0);
    });

    test('el tope corta: a 0 USD nada; con tope, solo lo que cabe (ni con dos a la vez); el pedido se sigue', () async {
      final shop = FakeShop([cand('p1', day: 20), cand('p2', day: 19)], price: 30);
      final bus = EventBus();
      final seen = Seen(bus);
      final h = hub([shop])..attach(bus);
      await h.cue(cueOf(pskov, t0));

      await h.buy(buyOf(pskov, cand('p1', day: 20)));
      await pumpEventQueue();
      expect(shop.orders, isEmpty);
      expect(seen.of<VhrOrderUpdate>().last.status, VhrService.failed);
      expect(seen.of<VhrOrderUpdate>().last.note, contains('tope mensual es 0 USD'));

      await h.settings(capMonthUsd: 50);
      expect(h.autoBuy, isFalse, reason: 'con tope, la compra automática sigue apagada');
      await Future.wait([h.buy(buyOf(pskov, cand('p1', day: 20))), h.buy(buyOf(pskov, cand('p2', day: 19)))]);
      await pumpEventQueue();
      expect(shop.orders, ['p1']);
      expect(h.spentMonthUsd, 30);
      final refused = seen.of<VhrOrderUpdate>().last;
      expect(refused.candidateId, 'p2');
      expect(refused.status, VhrService.failed);
      expect(refused.note, contains('pasa del tope mensual'));

      // El mismo VhrBuy otra vez: ya está pedida, no se paga dos veces.
      await h.buy(buyOf(pskov, cand('p1', day: 20)));
      expect(shop.orders, ['p1']);

      // Se sigue: procesando; luego terminado, se baja y queda lista.
      await h.pollOrders();
      expect(shop.collects, 0);
      expect((await h.board()).orders['p1']!.status, VhrService.processing);
      shop.status = const VhrOrderTicket(orderId: 'o', status: VhrService.processing, done: true);
      await h.pollOrders();
      await pumpEventQueue(times: 40);
      expect(shop.collects, 1);
      final b = seen.of<VhrBoard>().last;
      expect(b.orders['p1']!.status, VhrService.ready);
      expect(b.orders['p1']!.orderId, 'o-p1');
      expect(b.images.single.costUsd, 30);
      expect(b.images.single.siteId, pskov.id);
      expect(b.spentMonthUsd, 30);
      expect(b.capMonthUsd, 50);
      expect(seen.of<VhrReady>().single.image.id, 'img-p1');
    });

    test('un VhrReady de Wayback queda registrado y pide recuadros; lo revisado no se pisa', () async {
      final bus = EventBus();
      final seen = Seen(bus);
      final h = hub(const [], keys: {UserKeySpecs.gemini: 'clave-g'})..attach(bus);
      final wb = picture('wayback-ru-pskov-kresty-12718', site: pskov.id, candidate: 'wayback:12718');
      bus.publish(VhrReady(source: Wayback.source, at: t0, image: wb));
      await pumpEventQueue(times: 40);

      expect(seen.of<VhrBoard>().last.images.single.id, wb.id);
      final req = seen.of<VhrDetectRequest>().single;
      expect(req.image.id, wb.id);
      expect(req.source, VhrService.source);

      const box = VhrBox(id: 'b1', cls: VhrClass.fighter, x: 0.1, y: 0.1, w: 0.05, h: 0.05, conf: 0.8, by: 'Gemini');
      final proposed = VhrAnalysis(imageId: wb.id, boxes: const [box], at: t0, by: 'Gemini');
      bus.publish(VhrDetectResult(source: VhrDetectService.source, at: t0, imageId: wb.id, analysis: proposed));
      await pumpEventQueue();
      expect((await h.analysisFor(wb.id))!.boxes.single.id, 'b1');

      final review = VhrAnalysis(
        imageId: wb.id,
        boxes: [box.copyWith(status: VhrBoxStatus.confirmed)],
        at: t0,
        by: 'analista',
        reviewed: true,
      );
      bus.publish(VhrReviewed(source: 'pantalla', at: t0, analysis: review));
      await pumpEventQueue();
      bus.publish(VhrDetectResult(source: VhrDetectService.source, at: t0, imageId: wb.id, analysis: proposed));
      await pumpEventQueue();
      expect((await h.analysisFor(wb.id))!.reviewed, isTrue);
      expect(seen.of<VhrBoard>().last.analyses[wb.id]!.boxes.single.status, VhrBoxStatus.confirmed);

      // Con análisis ya no se piden más recuadros.
      bus.publish(VhrReady(source: Wayback.source, at: t0, image: wb));
      await pumpEventQueue(times: 40);
      expect(seen.of<VhrDetectRequest>(), hasLength(1));

      // Sin clave de nube: se dice con un resultado fallido (la pantalla deja de esperar).
      final bus2 = EventBus();
      final seen2 = Seen(bus2);
      hub(const []).attach(bus2);
      bus2.publish(VhrReady(source: Wayback.source, at: t0, image: wb));
      await pumpEventQueue(times: 40);
      expect(seen2.of<VhrDetectRequest>(), isEmpty);
      expect(seen2.of<VhrDetectResult>().single.failed, VhrDetectService.noKey);
      expect(seen2.of<VhrBoard>().last.images.single.id, wb.id);
    });

    test('persistencia: catálogo, pedidos, imágenes, análisis, gasto, tope y compra automática', () async {
      final dir = await Directory.systemTemp.createTemp('vhr_hub');
      addTearDown(() => dir.delete(recursive: true));
      final shop = FakeShop([cand('p1', day: 20)], price: 12.5);
      final open = FakeSource('abiertos', [cand('a', day: 3, provider: 'Umbra', open: true)]);
      final h1 = hub([shop, open], dir: dir)..attach(EventBus());
      await h1.settings(capMonthUsd: 40, autoBuy: true);
      await h1.cue(cueOf(pskov, t0));
      await h1.buy(buyOf(pskov, cand('p1', day: 20)));
      await h1.register(picture('wb-1', site: pskov.id));
      await h1.reviewed(VhrAnalysis(imageId: 'wb-1', boxes: const [], at: t0, by: 'analista', reviewed: true));
      await h1.detach();
      expect(File('${dir.path}/${VhrService.fileName}').existsSync(), isTrue);

      final shop2 = FakeShop(const [], price: 12.5);
      final h2 = hub([shop2, FakeSource('abiertos', const [])], dir: dir, clock: () => t0.add(const Duration(hours: 2)));
      final b = await h2.board();
      expect(b.capMonthUsd, 40);
      expect(b.autoBuy, isTrue);
      expect(b.spentMonthUsd, 12.5);
      expect([for (final c in b.catalog[pskov.id]!) c.id], ['a', 'p1']);
      expect(b.orders['p1']!.status, VhrService.ordered);
      expect(b.orders['p1']!.orderId, 'o-p1');
      expect(b.orders['p1']!.costUsd, 12.5);
      expect(b.images.single.id, 'wb-1');
      expect(b.analyses['wb-1']!.reviewed, isTrue);

      // Las 12 h cuentan aunque se reinicie la app.
      await h2.cue(cueOf(pskov, t0.add(const Duration(hours: 2))));
      expect(shop2.searches, 0);

      // Y el pedido abierto se sigue hasta bajarlo.
      shop2.status = const VhrOrderTicket(orderId: 'o', status: VhrService.processing, done: true);
      await h2.pollOrders();
      expect(shop2.collects, 1);
      final after = await h2.board();
      expect(after.images.map((i) => i.id).toSet(), {'wb-1', 'img-p1'});
      expect(after.orders['p1']!.status, VhrService.ready);

      // Un archivo roto no para el centro.
      await File('${dir.path}/${VhrService.fileName}').writeAsString('{roto');
      final h3 = hub(const [], dir: dir);
      expect((await h3.board()).images, isEmpty);
    });

    test('la clave de SkyFi es opcional y de pago, y no va a los recolectores', () async {
      final spec = UserKeySpecs.all.singleWhere((s) => s.id == UserKeySpecs.skyfi);
      expect(spec.service, 'SkyFi (opcional, de pago)');
      expect(spec.help, contains('Opcional y de pago'));
      expect(spec.help, contains('0 USD por defecto'));
      final keys = UserKeys(MemorySecretStore({UserKeySpecs.skyfi: 's', 'agsi': 'a'}));
      expect(await keys.all(), {'agsi': 'a'});
    });
  });

  group('GeoTIFF', () {
    test('UTM de WGS84 igual que la referencia de Krüger (al centímetro)', () {
      final (x, y) = GeoTiffCrs.utmForward(lat, lon, 35);
      expect(x, closeTo(east, 0.01));
      expect(y, closeTo(north, 0.01));
      final (sx, sy) = GeoTiffCrs.utmForward(-33.9, 18.4, 34, south: true);
      expect(sx, closeTo(259583.2217, 0.01));
      expect(sy, closeTo(6245888.0455, 0.01));
      expect(GeoTiffCrs.fromEpsg(32635)!.zone, 35);
      expect(GeoTiffCrs.fromEpsg(32734)!.south, isTrue);
      expect(GeoTiffCrs.fromEpsg(4326)!.kind, GeoTiffCrsKind.geographic);
      expect(GeoTiffCrs.fromEpsg(2180), isNull);
    });

    test('LZW de TIFF: lee lo que escribe libtiff, con la tabla llena y borrada', () {
      final rnd = math.Random(7);
      final data = Uint8List.fromList([for (var i = 0; i < 30000; i++) i < 15000 ? rnd.nextInt(256) : (i ~/ 50) % 7]);
      expect(GeoTiff.lzw(lzwEncode(data), data.length), data);
    });

    final cases = [
      (name: '8 bits RGB, mosaico, Deflate con predictor, EPSG:4326, II', bits: 8, spp: 3, tiled: true, c: 8, p: 2, epsg: 4326, little: true),
      (name: '16 bits, tiras, LZW con predictor, UTM 35N, MM', bits: 16, spp: 1, tiled: false, c: 5, p: 2, epsg: 32635, little: false),
      (name: '8 bits RGB, tiras sin compresión, UTM 35N, II', bits: 8, spp: 3, tiled: false, c: 1, p: 1, epsg: 32635, little: true),
      (name: '16 bits, mosaico sin compresión, EPSG:4326, MM', bits: 16, spp: 1, tiled: true, c: 1, p: 1, epsg: 4326, little: false),
      (name: '8 bits gris, mosaico LZW, UTM 35N, MM', bits: 8, spp: 1, tiled: true, c: 5, p: 1, epsg: 32635, little: false),
      (name: '16 bits, tiras Deflate con predictor, EPSG:4326, II', bits: 16, spp: 1, tiled: false, c: 8, p: 2, epsg: 4326, little: true),
    ];
    for (final k in cases) {
      test('recorta al recuadro: ${k.name}', () {
        final tif = GeoTiff.open(
          MemoryGeoTiffSource(
            sample(bits: k.bits, spp: k.spp, epsg: k.epsg, little: k.little, tiled: k.tiled, compression: k.c, predictor: k.p),
          ),
        );
        expect((tif.width, tif.height, tif.bits, tif.samplesPerPixel), (80, 60, k.bits, k.spp));
        expect(tif.crs.epsg, k.epsg);
        final box = VhrAoi.around(lat, lon, 0.02);
        final crop = tif.render(box);
        // 20 m: 40 × 40 px a 0,5 m en UTM; 34 × 18 px con 1e-5 grados.
        expect((crop.width, crop.height), k.epsg == 4326 ? (34, 18) : (40, 40));
        expect(crop.coverage, 1.0);
        expect(crop.aoi, same(box));
        expect(crop.metersPerPixel, closeTo(k.epsg == 4326 ? 20 / 18 : 0.5, 0.01));
        // Los cuatro píxeles del centro caen cada uno en su cuadrante.
        final l = crop.width ~/ 2 - 1, r = crop.width ~/ 2, t = crop.height ~/ 2 - 1, b = crop.height ~/ 2;
        final got = [rgbAt(crop, l, t), rgbAt(crop, r, t), rgbAt(crop, l, b), rgbAt(crop, r, b)];
        final want = [
          for (var q = 0; q < 4; q++)
            if (k.bits == 16)
              List.filled(3, const [0, 51, 204, 255][q])
            else if (k.spp == 3)
              [values8[q], values8[q] + 1, values8[q] + 2]
            else
              List.filled(3, values8[q]),
        ];
        expect(got, want);
      });
    }

    test('si la imagen no cubre el recuadro o no es un TIFF, lo dice', () {
      final tif = GeoTiff.open(MemoryGeoTiffSource(sample(bits: 8, spp: 1, epsg: 32635)));
      expect(() => tif.render(VhrAoi.around(lat + 0.1, lon, 0.02)), throwsA(isA<GeoTiffError>()));
      expect(() => GeoTiff.open(MemoryGeoTiffSource(Uint8List.fromList(utf8.encode('{"no": "tiff"}')))), throwsA(isA<GeoTiffError>()));
    });

    test('guarda el recorte en JPEG', () async {
      final dir = await Directory.systemTemp.createTemp('geotiff');
      addTearDown(() => dir.delete(recursive: true));
      final src = File('${dir.path}/in.tif')..writeAsBytesSync(sample(bits: 8, spp: 3, epsg: 32635, compression: 8, predictor: 2));
      final out = '${dir.path}/out.jpg';
      final r = GeoTiff.cropFileSync(src.path, VhrAoi.around(lat, lon, 0.02), out);
      expect((r.width, r.height, r.epsg, r.bits), (40, 40, 32635, 8));
      final jpg = img.decodeJpg(File(out).readAsBytesSync())!;
      expect((jpg.width, jpg.height), (40, 40));
    });
  });

  group('SkyFi', () {
    test('sin clave no se usa; con ella busca, da el precio, pide, sigue y baja sin mandar la clave fuera', () async {
      final dir = await Directory.systemTemp.createTemp('skyfi');
      addTearDown(() => dir.delete(recursive: true));
      final http = FakeSkyfi(sample(bits: 8, spp: 3, epsg: 32635, compression: 8, predictor: 2));
      final keys = UserKeys(MemorySecretStore());
      final src = SkyfiSource(keys: keys, http: http, dir: () async => dir, clock: () => t0, isolate: false, sleep: (_) async {});
      expect(await src.ready(), isFalse);
      expect(await src.search(pskov), isEmpty);
      expect(http.calls, isEmpty);

      await keys.set(UserKeySpecs.skyfi, 'clave-s');
      expect(await src.ready(), isTrue);
      final found = await src.search(pskov);
      // Ni la de nubes ni la de 10 m.
      expect([for (final c in found) c.id], ['v-30', 'u-sar']);
      final v = found.first;
      expect((v.provider, v.gsdM, v.pricePerKm2, v.minKm2, v.cloud), ('Vantor', 0.3, 19.0, 1.0, 0.05));
      expect(v.thumbnail, 'https://x.example.com/t1000.png');
      expect(v.footprint.first, (57.7, 28.3));
      final u = found.last;
      expect((u.provider, u.openData, u.sar, u.pricePerKm2, u.cloud), ('Umbra', true, true, 0.0, null));
      expect(u.license, 'CC BY 4.0');
      final first = http.calls.first;
      expect(first.url.toString(), 'https://app.skyfi.com/platform-api/archives');
      expect(first.headers['X-Skyfi-Api-Key'], 'clave-s');
      final q = jsonDecode(first.body!) as Map<String, Object?>;
      expect(q['aoi'], startsWith('POLYGON (('));
      expect(q['fromDate'], '2025-12-22T09:00:00+00:00');
      expect(q['toDate'], '2026-12-22T09:00:00+00:00');

      final box = VhrAoi.around(lat, lon, 0.02);
      expect(await src.quote(v, box), 25.0);
      final t = await src.order(v, box);
      expect((t.orderId, t.status, t.costUsd, t.done), ('ord-1', VhrService.ordered, 25.0, false));
      final sent = jsonDecode(http.calls.last.body!) as Map<String, Object?>;
      expect((sent['archiveId'], sent['deliveryDriver']), ('v-30', 'NONE'));

      final done = await src.check('ord-1');
      expect((done.done, done.status, done.note), (true, VhrService.processing, 'Listo'));
      final image = await src.collect(done, v, box);
      expect(File(image.path).existsSync(), isTrue);
      expect((image.width, image.height), (40, 40));
      expect(image.candidateId, 'skyfi:v-30');
      expect(image.credit, 'Imagen © Vantor 2026');
      expect(image.gsdM, closeTo(0.5, 0.01));
      expect(image.costUsd, 25.0);
      // El enlace firmado se pide sin la clave, y el original no se queda.
      final signed = http.calls.singleWhere((c) => c.url.host == 'descargas.example.com');
      expect(signed.headers.containsKey('X-Skyfi-Api-Key'), isFalse);
      expect(Directory('${dir.path}/tmp').listSync(), isEmpty);

      // Las de pago no se bajan por fetch: solo por el centro.
      await expectLater(src.fetch(v, box), throwsA(isA<SkyfiException>()));
      expect(SkyfiSource.statusOf('PAYMENT_FAILED'), VhrService.failed);
      expect(SkyfiSource.statusOf('PROVIDER_PENDING'), VhrService.processing);
    });
  });
}
