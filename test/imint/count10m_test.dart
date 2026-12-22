import 'dart:convert';
import 'dart:typed_data';

import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/imagery.dart';
import 'package:centinela/core/imint.dart';
import 'package:centinela/core/imint_detect.dart';
import 'package:centinela/core/imint_report.dart';
import 'package:centinela/core/vhr.dart';
import 'package:centinela/core/watch.dart';
import 'package:centinela/modules/watch/imint/budget.dart';
import 'package:centinela/modules/watch/imint/count10m.dart';
import 'package:centinela/modules/watch/imint/imint_part.dart';
import 'package:centinela/modules/watch/imint/masks.dart';
import 'package:centinela/modules/watch/imint/report.dart';
import 'package:centinela/modules/watch/imint/scenes.dart';
import 'package:centinela/modules/watch/imint/tiles.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:centinela/modules/watch/part.dart';
import 'package:centinela/modules/watch/store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

final now = DateTime.utc(2026, 12, 21, 12);

/// Aeródromo de prueba a 58° N: zoom 14, unos 5 m por píxel.
const airfield = ImintSite(
  id: 'ru-aerodromo',
  name: 'Aeródromo de prueba',
  zone: ImintZone.leningrad,
  side: ImintSide.russia,
  kind: SiteKind.airfield,
  lat: 58,
  lon: 30,
  halfKm: 3,
  why: 'Aeródromo público de prueba.',
  signals: {ImintSignal.vehicles, ImintSignal.aircraft},
  priority: 1,
);

const port = ImintSite(
  id: 'ru-puerto',
  name: 'Puerto de prueba',
  zone: ImintZone.leningrad,
  side: ImintSide.russia,
  kind: SiteKind.navalBase,
  lat: 58,
  lon: 30,
  halfKm: 3,
  signals: {ImintSignal.ships},
);

/// La plataforma: unos 445 × 590 m alrededor del centro.
const apronS = 57.998, apronN = 58.002, apronW = 29.995, apronE = 30.005;

/// Ocho puestos de aparcamiento en la plataforma (lat, lon) y una farola fija.
const spots = [
  (57.999, 29.9964),
  (57.999, 29.9988),
  (57.999, 30.0012),
  (57.999, 30.0036),
  (58.001, 29.9964),
  (58.001, 29.9988),
  (58.001, 30.0012),
  (58.001, 30.0036),
];
const mast = (58.0015, 30.0045);

/// Generador determinista.
class Lcg {
  Lcg(this.state);
  int state;
  double next() {
    state = (state * 1103515245 + 12345) & 0x7fffffff;
    return state / 0x7fffffff;
  }
}

Uint8List grayTile(int tx, int ty, (int, int) Function(int gx, int gy) px) {
  final im = img.Image(width: 256, height: 256, numChannels: 2);
  for (var y = 0; y < 256; y++) {
    for (var x = 0; x < 256; x++) {
      final (v, a) = px(tx * 256 + x, ty * 256 + y);
      im.setPixelRgba(x, y, v, v, v, a);
    }
  }
  return img.encodePng(im);
}

/// (x, y) global en píxeles del zoom [z] de un punto.
(double, double) globalPx(double lat, double lon, int z) {
  final (x, y) = WebMercator.norm(lat, lon);
  final size = 256.0 * (1 << z);
  return (x * size, y * size);
}

/// ¿Está el píxel global (gx, gy) a menos de [m] metros de (lat, lon)?
bool near(int z, int gx, int gy, (double, double) p, double m) {
  final (x, y) = globalPx(p.$1, p.$2, z);
  final r = m / WebMercator.metersPerPixel(p.$1, z.toDouble());
  final dx = gx + 0.5 - x, dy = gy + 0.5 - y;
  return dx * dx + dy * dy <= r * r;
}

bool inApron(int z, int gx, int gy) {
  final (x0, y0) = globalPx(apronN, apronW, z);
  final (x1, y1) = globalPx(apronS, apronE, z);
  return gx + 0.5 >= x0 && gx + 0.5 <= x1 && gy + 0.5 >= y0 && gy + 0.5 <= y1;
}

/// Los puestos ocupados en una pasada: 3 seguidos de 8, que rotan un puesto
/// cada 6 días («S1_88_59»: hace 59 días); ningún puesto está ocupado en más
/// de 3 de cada 8 pasadas.
List<(double, double)> parked(String item) {
  final d = int.tryParse(item.split('_').last);
  final start = d != null ? (d ~/ 6) % spots.length : item.codeUnits.fold(0, (a, b) => a + b) % spots.length;
  return [for (var j = 0; j < 3; j++) spots[(start + j) % spots.length]];
}

/// Una respuesta de Overpass con la plataforma como vía cerrada.
Map<String, Object?> apronJson() => {
  'version': 0.6,
  'elements': [
    {
      'type': 'way',
      'id': 1,
      'tags': {'aeroway': 'apron'},
      'geometry': [
        for (final (la, lo) in [(apronS, apronW), (apronS, apronE), (apronN, apronE), (apronN, apronW), (apronS, apronW)])
          {'lat': la, 'lon': lo},
      ],
    },
  ],
};

/// Planetary Computer y Overpass de prueba: radar con asfalto oscuro en la
/// plataforma, aviones brillantes en 3 de los 8 puestos (según la escena) y
/// una farola fija; el óptico, según [scl] y [red].
class TileNet extends WatchNet {
  TileNet({
    this.scenes = const [],
    Object? overpass,
    this.scl = 4,
    this.red,
  }) : overpass = overpass ?? apronJson();

  final List<Map<String, Object?>> scenes;
  final Object overpass;

  /// Clase SCL de toda la escena óptica.
  final int scl;

  /// Rojo (gris) del píxel global; por defecto asfalto con aviones claros.
  final int Function(String item, int z, int gx, int gy)? red;

  final requested = <Uri>[];
  final headers = <Uri, Map<String, String>>{};
  final _cache = <String, Uint8List>{};

  int count(bool Function(Uri u) f) => requested.where(f).length;

  @override
  Future<Uint8List> bytes(Uri uri, {String accept = '*/*', Map<String, String> headers = const {}}) async {
    requested.add(uri);
    this.headers[uri] = headers;
    Uint8List json(Object o) => Uint8List.fromList(utf8.encode(jsonEncode(o)));
    if (uri.host == 'overpass-api.de') {
      final o = overpass;
      if (o is Exception) throw o;
      return json(o);
    }
    if (uri.path.endsWith('/stac/v1/search')) {
      final range = uri.queryParameters['datetime']!.split('/');
      final from = DateTime.parse(range[0]), to = DateTime.parse(range[1]);
      return json({
        'type': 'FeatureCollection',
        'features': [
          for (final f in scenes)
            if (f['collection'] == uri.queryParameters['collections'] &&
                !DateTime.parse('${(f['properties']! as Map)['datetime']}').isBefore(from) &&
                !DateTime.parse('${(f['properties']! as Map)['datetime']}').isAfter(to))
              f,
        ],
        'links': <Object>[],
      });
    }
    if (uri.path.contains('/item/point/')) {
      return json({
        'values': [4.0],
      });
    }
    final m = RegExp(r'WebMercatorQuad/(\d+)/(\d+)/(\d+)').firstMatch(uri.path);
    if (m == null) throw WatchNetError('Sin respuesta de prueba para $uri', status: 404);
    return _cache[uri.toString()] ??= _tile(uri, int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  }

  Uint8List _tile(Uri uri, int z, int tx, int ty) {
    final item = uri.queryParameters['item'] ?? '';
    final assets = uri.queryParameters['assets'] ?? '';
    final here = parked(item);
    return grayTile(tx, ty, (gx, gy) {
      if (assets == 'SCL') return (scl, 255);
      if (assets == 'B04') {
        final f = red;
        if (f != null) return (f(item, z, gx, gy), 255);
        if (!inApron(z, gx, gy)) return (66, 255);
        return (here.any((p) => near(z, gx, gy, p, 16)) ? 220 : 60, 255);
      }
      if (assets == 'vv' || assets == 'vh') {
        if (!inApron(z, gx, gy)) return (20, 255);
        if (near(z, gx, gy, mast, 8) || here.any((p) => near(z, gx, gy, p, 12))) return (220, 255);
        return (12, 255);
      }
      return (4, 255);
    });
  }
}

List<List<double>> ring(double s, double w, double n, double e) => [
  [w, s],
  [e, s],
  [e, n],
  [w, n],
  [w, s],
];

Map<String, Object?> radarScene(String id, DateTime t) {
  final (s, w, n, e) = airfield.box;
  return {
    'id': id,
    'collection': PlanetaryComputer.radarCollection,
    'geometry': {
      'type': 'Polygon',
      'coordinates': [ring(s - 0.2, w - 0.2, n + 0.2, e + 0.2)],
    },
    'properties': {
      'datetime': t.toIso8601String(),
      'sar:instrument_mode': 'IW',
      'sar:polarizations': ['VV', 'VH'],
      'sat:orbit_state': 'ascending',
      'sat:relative_orbit': 88,
    },
  };
}

DateTime ago(int days) => now.subtract(Duration(days: days, hours: 8));

ImintPass radarPass(String id, DateTime at) =>
    ImintPass(sensor: ImintSensor.s1, at: at, items: [id], track: 'asc:88', vh: true);

ImintPass opticalPass(String id, DateTime at) => ImintPass(sensor: ImintSensor.s2, at: at, items: [id]);

/// Una banda de [w] × [h] con todo opaco.
BoxBand band(int w, int h, int Function(int x, int y) v) {
  final value = Uint8List(w * h), alpha = Uint8List(w * h)..fillRange(0, w * h, 255);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      value[y * w + x] = v(x, y);
    }
  }
  return BoxBand(w, h, value, alpha);
}

Uint8List rect(int w, int h, int x0, int y0, int x1, int y1) {
  final m = Uint8List(w * h);
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      m[y * w + x] = 1;
    }
  }
  return m;
}

bool disc(int x, int y, int cx, int cy, double r) => (x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r;

/// Un recuento de radar con objetos en los centros [at] (0–1 del recuadro).
ObjectCount radarCount(String scene, DateTime t, List<(double, double)> at, {String track = 'asc:88'}) {
  final boxes = [
    for (var k = 0; k < at.length; k++)
      VhrBox(id: 'r${k + 1}', cls: VhrClass.largeAircraft, x: at[k].$1 - 0.003, y: at[k].$2 - 0.003, w: 0.006, h: 0.006, conf: 0.8, by: Count10m.byRadar),
  ];
  return ObjectCount(
    siteId: airfield.id,
    sceneId: scene,
    at: t,
    sensor: ImintSensor.s1,
    cls: VhrClass.largeAircraft,
    count: boxes.length,
    boxes: boxes,
    track: track,
  );
}

/// [n] objetos en puestos distintos (0–1 del recuadro).
List<(double, double)> planes(int n, {int shift = 0}) => [
  for (var k = 0; k < n; k++) (0.2 + 0.05 * ((k + shift) % 12), 0.3 + 0.05 * ((k + shift) ~/ 12)),
];

String catalog(List<ImintSite> sites) => jsonEncode({
  'sites': [for (final s in sites) s.toJson()],
});

void main() {
  final mpp = Count10m.mppOf(airfield);

  group('radar', () {
    test('aviones brillantes sobre asfalto: cuenta los grandes y deja fuera lo pequeño, lo enorme y lo de fuera', () {
      const w = 220, h = 200;
      final rnd = Lcg(7);
      final noise = [for (var i = 0; i < w * h; i++) (rnd.next() * 5).floor()];
      final planesAt = [(50, 50), (110, 60), (160, 140), (70, 150)];
      final vv = band(w, h, (x, y) {
        if (planesAt.any((p) => disc(x, y, p.$1, p.$2, 2.4))) return 220;
        if (x == 130 && y == 120) return 230; // un punto de 1 píxel (5 m): ni un caza
        if (x >= 150 && x < 180 && y >= 20 && y < 50) return 200; // una nave: demasiado grande
        if (disc(x, y, 210, 100, 2.4)) return 230; // fuera de la máscara
        return 10 + noise[y * w + x];
      });
      final mask = rect(w, h, 10, 10, 200, 190);
      final r = Count10m.radar(vv, mask, 5.0, VhrClass.largeAircraft);
      expect(r.valid, 1.0);
      expect(r.blobs, hasLength(4));
      for (final b in r.blobs) {
        expect(b.area10, inInclusiveRange(1, 25));
        expect(b.strength, greaterThan(10));
        expect(planesAt.any((p) => (b.cx - p.$1).abs() < 1 && (b.cy - p.$2).abs() < 1), isTrue);
      }
    });

    test('ecos de un mismo avión a menos de 15 m son un solo objeto', () {
      const w = 100, h = 100;
      final vv = band(w, h, (x, y) => (x == 40 || x == 41 || x == 44 || x == 45) && (y == 50 || y == 51) ? 220 : 12);
      final r = Count10m.radar(vv, rect(w, h, 0, 0, w, h), 5.0, VhrClass.largeAircraft);
      expect(r.blobs, hasLength(1));
      expect(r.blobs.single.pixels, 8);
    });

    test('barcos en el agua (2–300 píxeles de 10 m); una boya no cuenta', () {
      const w = 300, h = 240;
      final rnd = Lcg(3);
      final noise = [for (var i = 0; i < w * h; i++) (rnd.next() * 3).floor()];
      final ships = [(40, 40), (120, 100), (60, 180)];
      final vv = band(w, h, (x, y) {
        if (x >= 200) return disc(x, y, 250, 50, 3) ? 255 : 60; // tierra (fuera de la máscara)
        if (ships.any((s) => (x - s.$1).abs() <= 1 && (y - s.$2).abs() <= 7)) return 255;
        if (x == 150 && y == 30) return 255; // boya
        return 2 + noise[y * w + x];
      });
      final mask = rect(w, h, 0, 0, 200, h);
      final r = Count10m.radar(vv, mask, 5.0, VhrClass.ship);
      expect(r.blobs, hasLength(3));
      expect(r.blobs.every((b) => b.elongation > 2), isTrue, reason: 'los barcos son alargados y en radar se aceptan');
      // Con el umbral de aviones (1–25 píxeles) el más grande seguiría dentro;
      // como barco, la boya de 0,25 píxeles de 10 m no llega a 2.
      expect(r.blobs.every((b) => b.area10 >= 2), isTrue);
    });

    test('una pasada que no cubre la máscara no da recuento', () {
      const w = 50, h = 50;
      final vv = BoxBand(w, h, Uint8List(w * h), Uint8List(w * h)..fillRange(0, 10 * w, 255));
      final r = Count10m.radar(vv, rect(w, h, 0, 0, w, h), 5.0, VhrClass.largeAircraft);
      expect(r.valid, closeTo(0.2, 1e-9));
    });
  });

  group('óptico', () {
    test('manchas claras u oscuras que contrastan; las líneas pintadas no son aviones', () {
      const w = 200, h = 160;
      final rnd = Lcg(11);
      final noise = [for (var i = 0; i < w * h; i++) (rnd.next() * 5).floor()];
      final red = band(w, h, (x, y) {
        if (x >= 30 && x < 36 && y >= 30 && y < 36) return 220; // avión claro
        if (x >= 100 && x < 106 && y >= 90 && y < 96) return 5; // avión oscuro
        if (x == 150 && y >= 20 && y < 60) return 220; // línea pintada (40 × 1)
        if (x == 80 && y == 120) return 230; // un punto suelto
        return 58 + noise[y * w + x];
      });
      final scl = band(w, h, (_, _) => 5);
      final blobs = Count10m.optical(red, scl, rect(w, h, 0, 0, w, h), 5.0);
      expect(blobs, hasLength(2));
      expect(blobs.every((b) => b.elongation <= 3), isTrue);
    });

    test('con nubes en la máscara no se cuenta ni se baja el rojo', () async {
      final net = TileNet(scl: 9);
      final mask = OsmMasks.parse(apronJson(), airfield, MaskKind.airfield, Count10m.gridOf(airfield), now);
      final r = await ImintCounter(net).count(airfield, opticalPass('S2_NUBES', ago(3)), mask, VhrClass.largeAircraft);
      expect(r.count, isNull);
      expect(r.skip, contains('nubes'));
      expect(net.count((u) => u.queryParameters['assets'] == 'SCL'), greaterThan(0));
      expect(net.count((u) => u.queryParameters['assets'] == 'B04'), 0);
    });

    test('con cielo despejado cuenta los aviones de la plataforma', () async {
      final net = TileNet(scl: 5);
      final mask = OsmMasks.parse(apronJson(), airfield, MaskKind.airfield, Count10m.gridOf(airfield), now);
      final r = await ImintCounter(net).count(airfield, opticalPass('S2_CLARO', ago(3)), mask, VhrClass.largeAircraft);
      expect(r.skip, isNull);
      expect(r.count!.count, 3);
      expect(r.count!.sensor, ImintSensor.s2);
      expect(r.count!.boxes.every((b) => b.by == Count10m.byOptical), isTrue);
    });

    test('los barcos no se cuentan en óptico', () async {
      final net = TileNet();
      final grid = Count10m.gridOf(port);
      final mask = SiteMask(
        siteId: port.id,
        kind: MaskKind.water,
        source: MaskSource.osm,
        at: now,
        grid: grid,
        bits: Uint8List(grid.width * grid.height)..fillRange(0, 100, 1),
      );
      final r = await ImintCounter(net).count(port, opticalPass('S2', ago(1)), mask, VhrClass.ship);
      expect(r.count, isNull);
      expect(net.requested, isEmpty);
    });
  });

  group('teselas y recuadros', () {
    test('solo se piden las teselas de la máscara, al zoom del recuento, y los recuadros caen en los aviones', () async {
      final net = TileNet();
      final grid = Count10m.gridOf(airfield);
      expect(grid.z, 14);
      expect(Count10m.zoomFor(69), 13, reason: 'en Kola basta zoom 13 (unos 7 m por píxel)');
      final mask = OsmMasks.parse(apronJson(), airfield, MaskKind.airfield, grid, now);
      final pass = radarPass('S1_A', ago(2));
      final r = await ImintCounter(net).count(airfield, pass, mask, VhrClass.largeAircraft);
      final c = r.count!;
      expect(c.count, 4, reason: '3 aviones y la farola (sin historia todavía no se sabe que es fija)');
      final tiles = {for (final u in net.requested) u.path};
      expect(tiles.length, lessThanOrEqualTo(mask.tiles().length));
      expect(tiles.length, lessThan(grid.tiles.length));
      expect(net.requested.every((u) => u.path.contains('/WebMercatorQuad/14/')), isTrue);
      // Cada avión aparcado tiene su recuadro (centro a menos de 20 m).
      final side = Count10m.sideM(airfield);
      final (s, w, n, e) = airfield.box;
      for (final (la, lo) in parked('S1_A')) {
        final fx = (lo - w) / (e - w), fy = (n - la) / (n - s);
        expect(
          c.boxes.any((b) => ((b.x + b.w / 2 - fx) * side).abs() < 20 && ((b.y + b.h / 2 - fy) * side).abs() < 20),
          isTrue,
          reason: 'avión en ($la, $lo)',
        );
      }
      for (final b in c.boxes) {
        expect(b.w * side, greaterThanOrEqualTo(Count10m.minBoxM - 0.5));
        expect(b.conf, inInclusiveRange(0.5, 0.9));
      }
      expect(mpp, closeTo(5.06, 0.05));
    });
  });

  group('reflectores fijos', () {
    test('lo que sale en más del 80 % de las pasadas de 60 días no cuenta; los aviones que cambian de puesto sí', () {
      final side = Count10m.sideM(airfield);
      final fixed = (0.8, 0.8);
      final list = [
        for (var k = 0; k < 8; k++)
          radarCount('S1_$k', ago(56 - 7 * k), [fixed, ...planes(2 + k % 2, shift: k * 3)]),
      ];
      final marked = Count10m.markFixed(list, sideM: side);
      for (var k = 0; k < 8; k++) {
        expect(marked[k].count, 2 + k % 2, reason: 'pasada $k');
        expect(marked[k].fixed, 1);
        final f = marked[k].boxes.where((b) => b.status == VhrBoxStatus.rejected).single;
        expect(f.note, Count10m.fixedNote);
        expect(((f.x + f.w / 2) - fixed.$1).abs(), lessThan(1e-9));
      }
    });

    test('con menos de 5 pasadas no se marca nada; otra órbita es otra serie', () {
      final side = Count10m.sideM(airfield);
      final same = [for (var k = 0; k < 4; k++) radarCount('S1_$k', ago(20 - k), [(0.5, 0.5)])];
      expect(Count10m.markFixed(same, sideM: side).every((c) => c.count == 1), isTrue);
      final mixed = [
        for (var k = 0; k < 6; k++) radarCount('S1_$k', ago(30 - k), [(0.5, 0.5)], track: k.isEven ? 'asc:88' : 'desc:131'),
      ];
      expect(Count10m.markFixed(mixed, sideM: side).every((c) => c.count == 1), isTrue);
    });
  });

  group('radar y óptico del mismo día', () {
    test('lo que ven los dos cuenta una vez, con más confianza', () {
      final side = Count10m.sideM(airfield);
      final r = radarCount('S1', DateTime.utc(2026, 12, 20, 4), [(0.3, 0.3), (0.6, 0.6)]);
      final o = ObjectCount(
        siteId: airfield.id,
        sceneId: 'S2',
        at: DateTime.utc(2026, 12, 20, 10),
        sensor: ImintSensor.s2,
        cls: VhrClass.largeAircraft,
        count: 2,
        boxes: const [
          VhrBox(id: 'o1', cls: VhrClass.largeAircraft, x: 0.2972, y: 0.2975, w: 0.006, h: 0.006, conf: 0.7, by: Count10m.byOptical),
          VhrBox(id: 'o2', cls: VhrClass.largeAircraft, x: 0.8, y: 0.1, w: 0.006, h: 0.006, conf: 0.7, by: Count10m.byOptical),
        ],
      );
      final f = Count10m.latest([r, o], VhrClass.largeAircraft, sideM: side)!;
      expect(f.count, 3);
      expect(f.joinedScene, 'S2');
      expect(f.boxes.where((b) => b.by == Count10m.byBoth), hasLength(1));
      expect(f.boxes.firstWhere((b) => b.by == Count10m.byBoth).conf, greaterThanOrEqualTo(0.9));
      // Otro día: el más reciente, sin juntar.
      final later = ObjectCount(
        siteId: airfield.id,
        sceneId: 'S2b',
        at: DateTime.utc(2026, 12, 21, 10),
        sensor: ImintSensor.s2,
        cls: VhrClass.largeAircraft,
        count: 0,
      );
      expect(Count10m.latest([r, later], VhrClass.largeAircraft, sideM: side)!.sceneId, 'S2b');
    });
  });

  group('cambio duradero', () {
    List<ObjectCount> series(List<int> counts) => [
      for (var k = 0; k < counts.length; k++)
        radarCount('S1_$k', ago(6 * (counts.length - 1 - k)), planes(counts[k], shift: k)),
    ];

    test('de 4 a 9 aviones en 2 pasadas seguidas: SiteChange «aviones grandes» importante', () {
      final list = series([4, 5, 4, 4, 3, 4, 5, 4, 4, 9, 9]);
      final out = Count10m.changes(airfield, list, now: now);
      final c = out.single;
      expect(c.kind, ChangeKind.aircraft);
      expect(c.kind.label, 'Cambio de aviones grandes');
      expect(c.measures['base'], 4);
      expect(c.measures['ahora'], 9);
      expect(c.measures['delta'], 5);
      expect(c.measures['passes'], 2);
      expect(c.measures['baseline'], greaterThanOrEqualTo(4));
      expect(c.level, ChangeLevel.warning, reason: 'lado ruso, aeródromo y confianza ${c.confidence}');
      expect(c.id, startsWith('${airfield.id}:aircraft:cuenta:sube:'));
      expect(c.since, list[9].at);
      expect(c.afterScene, 'S1_10');
      expect(c.summary, contains('9 en la última pasada'));
      expect(c.summary, contains('mediana de 4'));
      expect(ImintDetector.isCount(c), isTrue);
      expect(ImintDetector.summarize(c), c.summary);
    });

    test('una sola pasada distinta, o una diferencia pequeña, no es un cambio', () {
      expect(Count10m.changes(airfield, series([4, 4, 5, 4, 4, 4, 4, 9]), now: now), isEmpty);
      expect(Count10m.changes(airfield, series([4, 4, 5, 4, 4, 4, 6, 6]), now: now), isEmpty, reason: '+2 < 3');
      expect(Count10m.changes(airfield, series([20, 21, 20, 19, 20, 20, 26, 27]), now: now), isEmpty, reason: '+7 < 50 %');
      expect(Count10m.changes(airfield, series([4, 9, 9]), now: now), isEmpty, reason: 'sin línea base');
    });

    test('se vacía: de 6 a 0 aviones; los barcos usan el tipo «barcos»', () {
      final out = Count10m.changes(airfield, series([6, 6, 7, 6, 5, 6, 0, 0, 0]), now: now);
      expect(out.single.measures['delta'], -6);
      expect(out.single.id, contains(':baja:'));
      expect(out.single.summary, contains('menos aviones grandes'));
      expect(out.single.cells, isNotEmpty);

      final ships = [
        for (final c in series([2, 2, 3, 2, 2, 2, 8, 8]))
          ObjectCount(
            siteId: port.id,
            sceneId: c.sceneId,
            at: c.at,
            sensor: c.sensor,
            cls: VhrClass.ship,
            count: c.count,
            boxes: [for (final b in c.boxes) b.copyWith(cls: VhrClass.ship)],
            track: c.track,
          ),
      ];
      final s = Count10m.changes(port, ships, now: now).single;
      expect(s.kind, ChangeKind.ships);
      expect(s.summary, contains('barcos'));
    });

    test('el cambio pasa por la mesa de alertas como los demás y llega al informe', () async {
      final part = ImintPart(load: (_) async => catalog([airfield]), workFor: const Duration(hours: 1));
      final store = WatchStore();
      await part.load(store);
      for (final x in series([4, 5, 4, 4, 3, 4, 5, 4, 4, 9, 9])) {
        part.putCount(store, airfield, x);
      }
      final bus = EventBus();
      final events = <AppEvent>[];
      bus.all.listen(events.add);
      final alerts = <IntelAlert>[];
      await part.analyze(
        WatchRun(now: now, store: store, home: 'BE', board: Blackboard(bus), publish: bus.publish, alert: alerts.add),
      );
      await pumpEventQueue();
      final board = events.whereType<ImintBoard>().last;
      final c = board.changes.singleWhere((c) => c.kind == ChangeKind.aircraft);
      final a = alerts.singleWhere((a) => a.key == ImintPart.alertKey(c.id));
      expect(a.priority, IntelPriority.p1);
      expect(a.meaning, contains(ImintReports.countLimitation));
      expect(a.why.first, contains('Recuento automático a 10 m'));
      final counts = board.counts[airfield.id]!;
      expect(counts.latest[VhrClass.largeAircraft]!.count, 9);
      expect(counts.series[VhrClass.largeAircraft], hasLength(11));
      expect(counts.series[VhrClass.largeAircraft]!.every((x) => x.boxes.isEmpty), isTrue);
      expect(counts.baseline[VhrClass.largeAircraft], 4);
      expect(events.whereType<BriefContribution>().last.items.single.text, contains('recuento automático a 10 m'));

      // Informe: hechos de recuento y la limitación fija.
      final draft = ImintReportDraft.compose(
        id: 'r1',
        at: now,
        sites: [ImintReportSite(site: airfield, scenes: 11, lastPass: now)],
        changes: board.changes,
        counts: board.counts,
      );
      expect(draft.facts['sitio.aerodromo.aviones_grandes'], 9);
      expect(draft.facts['sitio.aerodromo.aviones_grandes_delta'], 5);
      final r = draft.build();
      expect(r.limitations, contains(ImintReports.countLimitation));
      expect(r.sections.first.bullets.any((b) => b.contains('9 aviones grandes contados a 10 m')), isTrue);
      expect(draft.factsJson, contains('recuentos_10m'));
      // La IA puede citar el recuento (está en los hechos), no otro.
      final t = draft.validate(
        jsonEncode({
          'bluf': 'Hay 9 aviones grandes en el Aeródromo de prueba. Hay 12 aviones grandes en otra base.',
          'secciones': <Object>[],
          'confianza': 'media',
        }),
      )!;
      expect(t.bluf, contains('9 aviones grandes'));
      expect(t.bluf, isNot(contains('12 aviones')));
    });
  });

  group('máscaras', () {
    test('desde una respuesta falsa de Overpass: plataforma, pista con anchura, calle de rodaje y multipolígono', () {
      final grid = Count10m.gridOf(airfield);
      final json = {
        'elements': [
          ...apronJson()['elements']! as List,
          {
            'type': 'way',
            'id': 2,
            'tags': {'aeroway': 'runway', 'width': '45'},
            'geometry': [
              {'lat': 57.99, 'lon': 29.97},
              {'lat': 57.99, 'lon': 30.03},
            ],
          },
          {
            'type': 'way',
            'id': 3,
            'tags': {'aeroway': 'taxiway'},
            'geometry': [
              {'lat': 57.992, 'lon': 30.02},
              {'lat': 57.996, 'lon': 30.02},
            ],
          },
          {
            'type': 'relation',
            'id': 4,
            'tags': {'aeroway': 'apron', 'type': 'multipolygon'},
            'members': [
              {
                'type': 'way',
                'role': 'outer',
                'geometry': [
                  {'lat': 58.010, 'lon': 29.980},
                  {'lat': 58.010, 'lon': 29.990},
                  {'lat': 58.014, 'lon': 29.990},
                ],
              },
              {
                'type': 'way',
                'role': 'outer',
                'geometry': [
                  {'lat': 58.010, 'lon': 29.980},
                  {'lat': 58.014, 'lon': 29.980},
                  {'lat': 58.014, 'lon': 29.990},
                ],
              },
            ],
          },
          {
            'type': 'way',
            'id': 5,
            'tags': {'building': 'hangar'},
            'geometry': [
              {'lat': 58.02, 'lon': 30.02},
              {'lat': 58.02, 'lon': 30.03},
            ],
          },
        ],
      };
      final m = OsmMasks.parse(json, airfield, MaskKind.airfield, grid, now);
      expect(m.ways, 4, reason: 'el hangar no cuenta');
      final r = MaskRaster(grid, airfield.lat);
      bool at(double la, double lo, {double dyM = 0, double dxM = 0}) {
        final (x, y) = r.px(la, lo);
        final px = (x + dxM / r.mpp).floor(), py = (y - dyM / r.mpp).floor();
        return m.bits[py * grid.width + px] == 1;
      }

      expect(at(58, 30), isTrue, reason: 'centro de la plataforma');
      expect(at(57.99, 30.0), isTrue, reason: 'eje de la pista');
      expect(at(57.99, 30.0, dyM: 15), isTrue, reason: 'a 15 m del eje (anchura 45 m)');
      expect(at(57.99, 30.0, dyM: 40), isFalse);
      expect(at(57.994, 30.02, dxM: 8), isTrue, reason: 'calle de rodaje de 23 m');
      expect(at(57.994, 30.02, dxM: 20), isFalse);
      expect(at(58.012, 29.985), isTrue, reason: 'multipolígono hecho de dos tramos');
      expect(at(58.02, 30.025), isFalse);
      expect(at(58.005, 30.0), isFalse);
    });

    test('agua: el mar a la derecha de la costa, un estanque y la zona del puerto', () {
      final grid = Count10m.gridOf(port);
      final json = {
        'elements': [
          {
            'type': 'way',
            'id': 1,
            'tags': {'natural': 'coastline'},
            'geometry': [
              {'lat': 58.0, 'lon': 29.9},
              {'lat': 58.001, 'lon': 30.0},
              {'lat': 58.0, 'lon': 30.1},
            ],
          },
          {
            'type': 'way',
            'id': 2,
            'tags': {'natural': 'water'},
            'geometry': [
              for (final (la, lo) in [(58.015, 30.01), (58.015, 30.02), (58.02, 30.02), (58.02, 30.01), (58.015, 30.01)])
                {'lat': la, 'lon': lo},
            ],
          },
          {
            'type': 'way',
            'id': 3,
            'tags': {'landuse': 'harbour'},
            'geometry': [
              for (final (la, lo) in [(57.995, 29.99), (57.995, 30.01), (58.005, 30.01), (58.005, 29.99), (57.995, 29.99)])
                {'lat': la, 'lon': lo},
            ],
          },
        ],
      };
      final m = OsmMasks.parse(json, port, MaskKind.water, grid, now);
      final r = MaskRaster(grid, port.lat);
      bool at(double la, double lo) {
        final (x, y) = r.px(la, lo);
        return m.bits[y.floor() * grid.width + x.floor()] == 1;
      }

      expect(at(57.99, 30.0), isTrue, reason: 'al sur de una costa que va hacia el este: mar');
      expect(at(57.98, 29.96), isTrue);
      expect(at(58.01, 30.0), isFalse, reason: 'tierra');
      expect(at(58.0175, 30.015), isTrue, reason: 'estanque');
      final focus = m.focus!;
      final tiles = m.tiles(max: 3);
      expect(tiles, hasLength(3));
      // La zona del puerto va primero.
      var harbour = false;
      for (var i = 0; i < focus.length && !harbour; i++) {
        harbour = focus[i] == 1 && m.bits[i] == 1 && grid.tileOf(i % grid.width, i ~/ grid.width) == tiles.first;
      }
      expect(harbour, isTrue);
    });

    test('Overpass: una consulta GET con User-Agent propio; si falla, lo dice', () async {
      final net = TileNet();
      final grid = Count10m.gridOf(airfield);
      final m = await OsmMasks.fetch(net, airfield, MaskKind.airfield, grid, now);
      expect(m.isEmpty, isFalse);
      final u = net.requested.single;
      expect(u.toString(), startsWith(OsmMasks.endpoint));
      expect(u.queryParameters['data'], contains('aeroway'));
      expect(u.queryParameters['data'], contains('out geom'));
      expect(net.headers[u]!['User-Agent'], OsmMasks.userAgent);
      final down = TileNet(overpass: const WatchNetError('Error 504', status: 504));
      await expectLater(OsmMasks.fetch(down, airfield, MaskKind.airfield, grid, now), throwsA(isA<WatchNetError>()));
    });

    test('agua de reserva: el radar muy oscuro (Otsu), con los barcos dentro', () {
      final grid = Count10m.gridOf(port);
      final w = grid.width, h = grid.height;
      final vv = band(w, h, (x, y) {
        if (x < w ~/ 2) return disc(x, y, w ~/ 4, h ~/ 2, 3) ? 255 : 3; // agua con un barco
        return 45;
      });
      final m = PassMasks.fromRadar(port, grid, vv, now)!;
      expect(m.source, MaskSource.radar);
      expect(m.bits[(h ~/ 2) * w + w ~/ 4], 1, reason: 'el barco queda dentro del agua');
      expect(m.bits[(h ~/ 2) * w + 3 * w ~/ 4], 0);
      expect(PassMasks.fromRadar(port, grid, band(w, h, (_, _) => 40), now), isNull, reason: 'sin dos clases');
      final scl = band(w, h, (x, _) => x < w ~/ 3 ? PlanetaryComputer.sclWater : 5);
      expect(PassMasks.fromScl(port, grid, scl, now)!.pixels, greaterThan(w * h ~/ 4));
    });
  });

  group('persistencia', () {
    test('máscaras y recuentos sobreviven al almacén', () {
      final grid = Count10m.gridOf(airfield);
      final m = OsmMasks.parse(apronJson(), airfield, MaskKind.airfield, grid, now);
      final back = SiteMask.fromJson(airfield.id, jsonDecode(jsonEncode(m.toJson())))!;
      expect(back.bits, m.bits);
      expect(back.fits(grid), isTrue);
      expect(back.kind, MaskKind.airfield);
      expect(back.at, now);
      expect(MaskCodec.decode('AAAA', 10), isNull);

      final c = Count10m.markFixed([
        for (var k = 0; k < 6; k++) radarCount('S1_$k', ago(12 - k), [(0.8, 0.8), ...planes(k % 3 + 1, shift: k)]),
      ], sideM: Count10m.sideM(airfield)).last;
      final d = CountCodec.decode(airfield.id, jsonDecode(jsonEncode(CountCodec.encode(c))))!;
      expect(d.count, c.count);
      expect(d.fixed, 1);
      expect(d.track, 'asc:88');
      for (var k = 0; k < c.boxes.length; k++) {
        expect(d.boxes[k].x, closeTo(c.boxes[k].x, 1e-4));
        expect(d.boxes[k].h, closeTo(c.boxes[k].h, 1e-4));
        expect(d.boxes[k].status, c.boxes[k].status);
        expect(d.boxes[k].by, c.boxes[k].by);
      }
      final j = ObjectCount.fromJson(jsonDecode(jsonEncode(c.toJson())))!;
      expect(j.count, c.count);
      expect(j.boxes.length, c.boxes.length);
      expect(j.cls, VhrClass.largeAircraft);
    });

    test('vuelta completa: Overpass una vez, recuentos en cada pasada nueva, guardados al reiniciar', () async {
      final scenes = [for (var d = 125; d >= 1; d -= 6) radarScene('S1_88_$d', ago(d))];
      final net = TileNet(scenes: scenes);
      final store = WatchStore();
      ImintPart newPart() => ImintPart(
        load: (_) async => catalog([airfield]),
        maxPassesPerRound: 100,
        workFor: const Duration(hours: 1),
        unmetered: () async => true,
      );
      final part = newPart();
      await part.load(store);
      await part.collectors.first.collect(CollectContext(net: net, now: now, store: store, home: 'BE'));
      expect(net.count((u) => u.host == 'overpass-api.de'), 1);
      final counts = part.countsOf(store, airfield.id);
      expect(counts.length, greaterThanOrEqualTo(5), reason: 'las pasadas de los últimos 60 días');
      expect(counts.every((c) => !c.at.isBefore(now.subtract(const Duration(days: ImintPart.countDays)))), isTrue);
      expect(counts.every((c) => c.count == 3 && c.fixed == 1), isTrue, reason: 'la farola es un reflector fijo');
      final z14 = net.requested.where((u) => u.path.contains('/WebMercatorQuad/14/')).length;
      expect(z14, lessThanOrEqualTo(counts.length * Count10m.gridOf(airfield).tiles.length ~/ 4));

      // Al reiniciar: todo sigue (y no se vuelve a pedir la máscara).
      final again = WatchStore.decode(store.encode());
      final p2 = newPart();
      await p2.load(again);
      expect(p2.countsOf(again, airfield.id).map((c) => c.sceneId), counts.map((c) => c.sceneId));
      await p2.collectors.first.collect(
        CollectContext(net: net, now: now.add(const Duration(hours: 12)), store: again, home: 'BE'),
      );
      expect(net.count((u) => u.host == 'overpass-api.de'), 1);
      final bus = EventBus();
      final events = <AppEvent>[];
      bus.all.listen(events.add);
      await p2.analyze(
        WatchRun(now: now, store: again, home: 'BE', board: Blackboard(bus), publish: bus.publish, alert: (_) {}),
      );
      await pumpEventQueue();
      final board = events.whereType<ImintBoard>().last;
      final latest = board.counts[airfield.id]!.latest[VhrClass.largeAircraft]!;
      expect(latest.count, 3);
      expect(latest.boxes.where((b) => b.status == VhrBoxStatus.rejected).single.note, Count10m.fixedNote);
      expect(board.changes.where((c) => c.kind == ChangeKind.aircraft), isEmpty, reason: 'siempre 3: sin cambio');
    });

    test('sin wifi y con poco margen, el recuento espera y lo dice', () async {
      final scenes = [for (var d = 30; d >= 1; d -= 6) radarScene('S1_88_$d', ago(d))];
      final net = TileNet(scenes: scenes);
      final store = WatchStore();
      // Ya se ha gastado el 60 % del tope de hoy con datos móviles.
      ImintBudget(store, clock: () => now).spend(ImintBudget.defaultCap * 6 ~/ 10);
      final part = ImintPart(
        load: (_) async => catalog([airfield]),
        maxPassesPerRound: 100,
        workFor: const Duration(hours: 1),
      );
      await part.load(store);
      await part.collectors.first.collect(CollectContext(net: net, now: now, store: store, home: 'BE'));
      expect(net.count((u) => u.host == 'overpass-api.de'), 0);
      final bus = EventBus();
      final events = <AppEvent>[];
      bus.all.listen(events.add);
      await part.analyze(
        WatchRun(now: now, store: store, home: 'BE', board: Blackboard(bus), publish: bus.publish, alert: (_) {}),
      );
      await pumpEventQueue();
      expect(events.whereType<ImintBoard>().last.counts[airfield.id]!.note, contains('en espera'));
    });
  });
}
