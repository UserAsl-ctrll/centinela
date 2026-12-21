import 'dart:math' as math;
import 'dart:typed_data';

import 'package:centinela/core/imagery.dart';
import 'package:centinela/core/imint.dart';
import 'package:centinela/modules/watch/imint/budget.dart';
import 'package:centinela/modules/watch/imint/images.dart';
import 'package:centinela/modules/watch/imint/measure.dart';
import 'package:centinela/modules/watch/imint/scenes.dart';
import 'package:centinela/modules/watch/imint/tiles.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:centinela/modules/watch/store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Centro del sitio justo en una esquina de teselas de zoom 12 (59,5° N):
/// el recuadro de 5 × 5 km cae en cuatro teselas.
final corner = WebMercator.point(2400 / 4096, 1200 / 4096);

final site = ImintSite(
  id: 'prueba',
  name: 'Sitio de prueba',
  zone: ImintZone.leningrad,
  side: ImintSide.russia,
  kind: SiteKind.base,
  lat: corner.$1,
  lon: corner.$2,
);

final when = DateTime.utc(2026, 12, 10, 4, 30);

const radarCol = PlanetaryComputer.radarCollection;
const opticalCol = PlanetaryComputer.collection;

double log10(num v) => math.log(v) / math.ln10;

/// PNG gris con alfa (como los de titiler) de la tesela (tx, ty): [px] da
/// (gris, alfa) de cada píxel global.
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

/// PNG RGB opaco de un solo color.
Uint8List colorTile(int r, int g, int b) {
  final im = img.Image(width: 256, height: 256);
  img.fill(im, color: img.ColorRgb8(r, g, b));
  return img.encodePng(im);
}

/// Respuestas de las teselas del recuadro de [item] con [params], a [z].
Map<String, Object> tilesFor(
  String col,
  String item,
  Map<String, String> params,
  (int, int) Function(int gx, int gy) px, {
  int z = 12,
  Set<(int, int)> missing = const {},
}) {
  final w = TileWindow.of(site.box, z);
  final src = PlanetaryComputer.tiles(col, item, params);
  return {
    for (final (tx, ty) in w.tiles)
      if (!missing.contains((tx, ty))) Uri.parse(src.url(z, tx, ty)).toString(): grayTile(tx, ty, px),
  };
}

/// Celda de cada píxel del recorte (la misma partición que la medida).
List<int> cellMap(TileWindow w) {
  final out = List.filled(w.width * w.height, 0);
  for (var k = 0; k < ImintGrid.cells; k++) {
    final (x0, y0, x1, y1) = imintCellRect(w.width, w.height, k);
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x < x1; x++) {
        out[y * w.width + x] = k;
      }
    }
  }
  return out;
}

List<List<double>> ring(double s, double w, double n, double e) => [
  [w, s],
  [e, s],
  [e, n],
  [w, n],
  [w, s],
];

Map<String, Object?> s1(
  String id,
  DateTime t,
  String orbit,
  int rel,
  List<List<double>> footprint, {
  String mode = 'IW',
  List<String> pol = const ['VV', 'VH'],
}) => {
  'id': id,
  'collection': radarCol,
  'geometry': {
    'type': 'Polygon',
    'coordinates': [footprint],
  },
  'properties': {
    'datetime': t.toIso8601String(),
    'sar:instrument_mode': mode,
    'sar:polarizations': pol,
    'sat:orbit_state': orbit,
    'sat:relative_orbit': rel,
  },
};

Map<String, Object?> s2(String id, DateTime t, List<List<double>> footprint) => {
  'id': id,
  'collection': opticalCol,
  'geometry': {
    'type': 'MultiPolygon',
    'coordinates': [
      [footprint],
    ],
  },
  'properties': {'datetime': t.toIso8601String(), 'eo:cloud_cover': 20.0, 's2:processing_baseline': '05.11'},
};

void main() {
  group('teselas del recuadro', () {
    test('teselas que lo cubren a zoom 12 y tamaño del recorte (~5 km)', () {
      final w = TileWindow.of(site.box, ImintTiles.measureZoom);
      expect(w.tiles, [(2399, 1199), (2400, 1199), (2399, 1200), (2400, 1200)]);
      final mpp = WebMercator.metersPerPixel(site.lat, 12);
      expect(w.width, closeTo(5000 / mpp, 2));
      expect(w.height, closeTo(5000 / mpp, 3));
      expect(w.left, lessThan(2400 * 256));
      expect(w.right, greaterThan(2400 * 256));
      expect(w.tileOf(0, 0), (2399, 1199));
      expect(w.tileOf(w.width - 1, w.height - 1), (2400, 1200));
    });

    test('mosaico de cuatro teselas recortado exactamente al recuadro', () async {
      final w = TileWindow.of(site.box, 12);
      int v(int gx, int gy) => (gx * 7 + gy * 13) % 251;
      final params = PlanetaryComputer.radarMeasure('vv');
      final net = FakeWatchNet(tilesFor(radarCol, 'A', params, (gx, gy) => (v(gx, gy), 255)));
      final b = await ImintTiles(net).band(w, [PlanetaryComputer.tiles(radarCol, 'A', params)]);
      expect((b.width, b.height), (w.width, w.height));
      for (final (x, y) in [
        (0, 0),
        (w.width - 1, 0),
        (0, w.height - 1),
        (w.width - 1, w.height - 1),
        (w.width ~/ 2, w.height ~/ 2),
        (17, 101),
      ]) {
        expect(b.value[y * b.width + x], v(w.left + x, w.top + y), reason: 'píxel ($x, $y)');
      }
      expect(b.coverage, 1);
      expect(net.requested, hasLength(4));
      expect(net.requested.first.path, '/api/data/v1/item/tiles/WebMercatorQuad/12/2399/1199@1x');
      expect(net.requested.first.queryParameters, containsPair('rescale', '0,1000'));
      expect(net.requested.first.queryParameters.containsKey('colormap_name'), isFalse);
    });

    test('la transparencia es «sin datos» y los huecos se rellenan con el otro corte de la pasada', () async {
      final w = TileWindow.of(site.box, 12);
      final params = PlanetaryComputer.radarMeasure('vv');
      const split = 2400 * 256;
      final net = FakeWatchNet({
        // Corte A: sin datos al oeste; su tesela del noreste no existe (404).
        ...tilesFor(radarCol, 'A', params, (gx, gy) => gx < split ? (0, 0) : (50, 255), missing: {(2400, 1199)}),
        ...tilesFor(radarCol, 'B', params, (gx, gy) => (200, 255)),
      });
      final src = [PlanetaryComputer.tiles(radarCol, 'A', params), PlanetaryComputer.tiles(radarCol, 'B', params)];
      final b = await ImintTiles(net).band(w, src);
      int at(int x, int y) => b.value[y * b.width + x];
      expect(at(0, 0), 200); // noroeste: de B
      expect(at(0, w.height - 1), 200); // suroeste: de B
      expect(at(w.width - 1, 0), 200); // noreste: A no tiene tesela
      expect(at(w.width - 1, w.height - 1), 50); // sureste: de A
      expect(b.coverage, 1);
      // A: 4 peticiones (una 404); B solo donde quedaban huecos.
      expect(net.requested, hasLength(7));

      final only = await ImintTiles(FakeWatchNet(tilesFor(radarCol, 'A', params, (gx, gy) => gx < split ? (0, 0) : (50, 255))))
          .band(w, [src.first]);
      expect(only.has(0), isFalse);
      expect(only.coverage, closeTo((w.right - split) / w.width, 0.01));
    });
  });

  group('medida', () {
    test('radar: dB, brillo (metal) y VH por celda; sin datos, null', () async {
      final w = TileWindow.of(site.box, 12);
      final (cx0, cy0, cx1, cy1) = imintCellRect(w.width, w.height, 0);
      final (_, south, _, _) = imintCellRect(w.width, w.height, 56);
      (int, int) vv(int gx, int gy) {
        final x = gx - w.left, y = gy - w.top;
        if (y >= south) return (0, 0); // la fila sur, fuera de la pasada
        final inCell0 = x >= cx0 && x < cx1 && y >= cy0 && y < cy1;
        if (inCell0 && (x + y).isEven) return (255, 255); // la mitad, metal
        return (64, 255);
      }

      final net = FakeWatchNet({
        ...tilesFor(radarCol, 'S1C_X', PlanetaryComputer.radarMeasure('vv'), vv),
        ...tilesFor(radarCol, 'S1C_X', PlanetaryComputer.radarMeasure('vh'), (gx, gy) => (32, 255)),
      });
      final pass = ImintPass(sensor: ImintSensor.s1, at: when, items: const ['S1C_X'], track: 'asc:88', vh: true);
      final m = (await ImintMeasurer(net).measure(site, pass))!;

      expect(PlanetaryComputer.radarDn(255), 1000);
      expect(PlanetaryComputer.radarDb(255), closeTo(60, 1e-9));
      final low = 20 * log10(64 * 1000 / 255);
      expect(PlanetaryComputer.radarDb(64), closeTo(low, 1e-9));
      expect(PlanetaryComputer.radarDb(0).isFinite, isTrue);

      expect(m.sensor, ImintSensor.s1);
      expect(m.seriesKey, 's1:asc:88');
      expect(m.sceneId, 'S1C_X');
      expect(m.main, hasLength(64));
      expect(m.main[1], closeTo(low, 1e-9));
      expect(m.bright[1], 0);
      expect(m.main[0], closeTo((low + 60) / 2, 0.05));
      expect(m.bright[0], closeTo(0.5, 0.01));
      expect(m.aux[5], closeTo(20 * log10(32 * 1000 / 255), 1e-9));
      for (var k = 56; k < 64; k++) {
        expect(m.main[k], isNull);
        expect(m.bright[k], isNull);
      }
      expect(m.valid, closeTo(south / w.height, 1e-9));
    });

    test('óptico: NDVI, suelo y textura; SCL quita nubes, sombras y nieve', () async {
      final w = TileWindow.of(site.box, 12);
      final cells = cellMap(w);
      int cell(int gx, int gy) => cells[(gy - w.top) * w.width + (gx - w.left)];
      int scl(int gx, int gy) {
        final x = gx - w.left, y = gy - w.top;
        return switch (cell(gx, gy)) {
          9 => 9, // nube
          18 => 11, // nieve
          27 => 5, // suelo desnudo
          36 => 6, // agua
          45 => (x + y).isEven ? 8 : 4, // media celda con nube
          54 => x % 5 != 0 ? 3 : 4, // 80 % sombra de nube
          _ => 4,
        };
      }

      int ndvi(double v) => ((v + 1) / 2 * 255).round();
      int ndviOf(int gx, int gy) => switch (cell(gx, gy)) {
        27 => ndvi(0.1),
        36 => ndvi(-0.3),
        _ => ndvi(0.6),
      };
      int red(int gx, int gy) => cell(gx, gy) == 27 ? ((gx + gy).isEven ? 50 : 150) : 100;
      bool inBox(int gx, int gy) => gx >= w.left && gx < w.right && gy >= w.top && gy < w.bottom;

      final net = FakeWatchNet({
        ...tilesFor(opticalCol, 'S2C_X', PlanetaryComputer.sclMeasure, (gx, gy) => (inBox(gx, gy) ? scl(gx, gy) : 4, 255)),
        ...tilesFor(
          opticalCol,
          'S2C_X',
          PlanetaryComputer.ndviMeasure(),
          (gx, gy) => (inBox(gx, gy) ? ndviOf(gx, gy) : 0, 255),
        ),
        ...tilesFor(
          opticalCol,
          'S2C_X',
          PlanetaryComputer.redMeasure(),
          (gx, gy) => (inBox(gx, gy) ? red(gx, gy) : 0, 255),
        ),
      });
      final pass = ImintPass(sensor: ImintSensor.s2, at: when, items: const ['S2C_X']);
      final m = (await ImintMeasurer(net).measure(site, pass))!;

      expect(
        PlanetaryComputer.ndviMeasure()['expression'],
        '((B08-1000)-(B04-1000))/((B08-1000)+(B04-1000))',
      );
      expect(PlanetaryComputer.ndviMeasure()['rescale'], '-1,1');
      expect(PlanetaryComputer.redMeasure()['rescale'], '1000,4000');
      expect(PlanetaryComputer.redMeasure(offset: false)['rescale'], '0,3000');

      expect(m.seriesKey, 's2');
      expect(m.track, isNull);
      expect(m.main[0], closeTo(0.6, 1e-9));
      expect(m.bright[0], 0);
      expect(m.aux[0], 0);
      expect(m.main[9], isNull, reason: 'nube');
      expect(m.main[18], isNull, reason: 'nieve');
      expect(m.main[27], closeTo(0.1, 0.01));
      expect(m.bright[27], 1);
      expect(m.aux[27], closeTo(100 * 0.3 / 255, 1e-9));
      expect(m.main[36], closeTo(-0.3, 0.01));
      expect(m.bright[36], 0, reason: 'el agua no es suelo desnudo');
      expect(m.main[45], closeTo(0.6, 1e-9), reason: 'la mitad despejada basta');
      expect(m.main[54], isNull, reason: 'solo un 20 % despejado');

      var clouds = 0, snow = 0, clear = 0;
      for (var y = 0; y < w.height; y++) {
        for (var x = 0; x < w.width; x++) {
          final c = scl(w.left + x, w.top + y);
          if (const {3, 8, 9, 10}.contains(c)) {
            clouds++;
          } else if (c == 11) {
            snow++;
          } else {
            clear++;
          }
        }
      }
      final total = w.width * w.height;
      expect(m.cloud, closeTo(clouds / total, 1e-9));
      expect(m.snow, closeTo(snow / total, 1e-9));
      expect(m.valid, closeTo(clear / total, 1e-9));
      final back = SceneMeasure.fromJson(m.toJson())!;
      expect(back.main[0], closeTo(0.6, 1e-3));
      expect(back.cloud, closeTo(m.cloud, 1e-3));
    });

    test('óptico todo nublado: no baja NDVI ni rojo y las celdas valen null', () async {
      final net = FakeWatchNet(tilesFor(opticalCol, 'S2A_N', PlanetaryComputer.sclMeasure, (gx, gy) => (9, 255)));
      final pass = ImintPass(sensor: ImintSensor.s2, at: when, items: const ['S2A_N']);
      final m = (await ImintMeasurer(net).measure(site, pass))!;
      expect(m.main.every((v) => v == null), isTrue);
      expect(m.cloud, 1);
      expect(m.valid, 0);
      expect(net.requested, hasLength(4));
      expect(net.requested.every((u) => u.queryParameters['assets'] == 'SCL'), isTrue);
    });

    test('pasada sin ningún dato en el recuadro: null', () async {
      final net = FakeWatchNet(tilesFor(radarCol, 'S1D_V', PlanetaryComputer.radarMeasure('vv'), (gx, gy) => (0, 0)));
      final pass = ImintPass(sensor: ImintSensor.s1, at: when, items: const ['S1D_V'], track: 'desc:131');
      expect(await ImintMeasurer(net).measure(site, pass), isNull);
    });
  });

  group('pasadas', () {
    late List<Map<String, Object?>> radar;
    late List<Map<String, Object?>> optical;
    setUp(() {
      final (s, w, n, e) = site.box;
      final full = ring(s - 0.1, w - 0.1, n + 0.1, e + 0.1);
      final north = ring(site.lat, w - 0.1, n + 0.1, e + 0.1);
      final south = ring(s - 0.1, w - 0.1, site.lat, e + 0.1);
      final west = ring(s - 0.1, w - 0.1, n + 0.1, site.lon);
      final quarter = ring(s - 0.1, w - 0.1, site.lat, site.lon);
      final far = ring(s + 2, w + 2, n + 2, e + 2);
      DateTime t(int day, int h, [int sec = 0]) => DateTime.utc(2026, 12, day, h, 0, sec);
      radar = [
        s1('S1A_88_a', t(1, 16), 'ascending', 88, full),
        s1('S1A_88_b', t(1, 16, 25), 'ascending', 88, south), // corte siguiente de la misma pasada
        s1('S1C_131', t(3, 4), 'descending', 131, full),
        s1('S1C_EW', t(4, 4), 'descending', 131, full, mode: 'EW'), // otro modo: fuera
        s1('S1C_VH', t(4, 16), 'ascending', 88, full, pol: ['VH']), // sin VV: fuera
        s1('S1D_15', t(5, 16), 'ascending', 15, west),
        s1('S1D_44', t(6, 16), 'ascending', 44, far), // no toca el recuadro
        s1('S1C_88', t(7, 16), 'ascending', 88, full),
        s1('S1C_160', t(8, 16), 'ascending', 160, quarter), // cubre un 25 %: fuera
        s1('S1D_131', t(9, 4), 'descending', 131, north),
        s1('S1C_88_vv', t(13, 16), 'ascending', 88, full, pol: ['VV']),
      ];
      optical = [
        s2('S2A_clear', t(2, 10), full),
        s2('S2B_cloud', t(6, 10), full),
        s2('S2C_seen', t(8, 10), full),
      ];
    });

    test('agrupa el radar por pista y por paso, y elige las dos pistas que más cubren', () {
      final p = ImintScenes.passesFrom(radar, site, ImintSensor.s1);
      expect([for (final x in p) x.seriesKey], ['s1:asc:88', 's1:desc:131', 's1:asc:15', 's1:asc:88', 's1:desc:131', 's1:asc:88']);
      expect(p.first.items, ['S1A_88_a', 'S1A_88_b']);
      expect(p.first.cover, 1);
      expect(p.first.vh, isTrue);
      expect(p.last.vh, isFalse);
      expect(p[2].cover, closeTo(0.5, 1e-9));
      expect(p.first.label, 'Radar · 1/12/2026');
      expect(ImintPass.trackOf('descending', 131), 'desc:131');

      expect(ImintScenes.pickTracks(p), ['asc:88', 'desc:131']);
      expect(ImintScenes.pickTracks(p, keep: ['asc:15']), ['asc:15', 'asc:88']);
      expect(ImintScenes.pickTracks(p, keep: ['desc:131', 'asc:15', 'asc:88']), ['desc:131', 'asc:15']);

      final back = ImintPass.fromJson(p.first.toJson())!;
      expect(back.items, p.first.items);
      expect(back.track, 'asc:88');
      expect(back.vh, isTrue);
    });

    test('find: catálogo pequeño, solo lo nuevo y óptico solo con el centro despejado', () async {
      final net = FakeWatchNet({
        '${PlanetaryComputer.api}/stac/v1/search?collections=$radarCol': {
          'type': 'FeatureCollection',
          'features': radar,
          'links': <Object>[],
        },
        '${PlanetaryComputer.api}/stac/v1/search?collections=$opticalCol': {'type': 'FeatureCollection', 'features': optical},
        PlanetaryComputer.point('S2A_clear', site.lat, site.lon).toString(): {
          'values': [4.0],
        },
        PlanetaryComputer.point('S2B_cloud', site.lat, site.lon).toString(): {
          'values': [9.0],
        },
      });
      final f = await ImintScenes(net).find(
        site,
        from: DateTime.utc(2026, 11, 28),
        to: DateTime.utc(2026, 12, 14),
        seen: {'S1C_88', 'S2C_seen'},
      );
      expect(f.tracks, ['asc:88', 'desc:131']);
      expect([for (final p in f.radar) p.id], ['S1A_88_a', 'S1C_131', 'S1D_131', 'S1C_88_vv']);
      expect([for (final p in f.optical) p.id], ['S2A_clear']);
      expect(f.optical.single.offset, isTrue);
      expect(f.skipped.single.id, 'S2B_cloud');
      expect(f.skipped.single.why, 'nubes en el centro');
      expect(f.skipped.single.retry, isFalse);
      expect(f.all.first.id, 'S1A_88_a');

      final search = net.requested.firstWhere((u) => u.path.endsWith('/search'));
      expect(search.queryParameters['fields'], contains('geometry'));
      expect(search.queryParameters['filter'], "sar:instrument_mode='IW'");
      final (s, w, n, e) = site.box;
      expect(search.queryParameters['bbox'], [w, s, e, n].map((v) => v.toStringAsFixed(4)).join(','));
      // Nada de mirar nubes en la escena ya medida.
      expect(net.requested.where((u) => u.path.contains('/item/point/')), hasLength(2));
    });
  });

  group('presupuesto', () {
    test('cuenta los bytes del día, corta al llegar al tope y vuelve al día siguiente', () async {
      var today = DateTime.utc(2026, 12, 21, 9);
      final store = WatchStore();
      final budget = ImintBudget(store, cap: 1000, clock: () => today);
      final uri = Uri.parse('https://example.org/tesela.png');
      final net = budget.wrap(FakeWatchNet({uri.toString(): List.filled(600, 7)}));

      expect(ImintBudget.defaultCap, 25 * 1024 * 1024);
      expect(ImintBudget(store).message, contains('25 MB'));

      await net.bytes(uri);
      expect(budget.used(), 600);
      expect(budget.left, 400);
      expect(budget.note, isNull);
      await net.bytes(uri);
      expect(budget.exhausted, isTrue);
      expect(budget.note, contains('Tope diario'));
      await expectLater(net.bytes(uri), throwsA(isA<ImintBudgetExceeded>()));
      expect(budget.used(), 1200, reason: 'al llegar al tope no se pide nada más');
      // Queda en el almacén del vigía.
      expect(ImintBudget(store, cap: 1000, clock: () => today).used(), 1200);
      expect(WatchStore.fromJson(store.toJson()).part(ImintBudget.key), isNotNull);

      today = DateTime.utc(2026, 12, 22, 9);
      expect(budget.used(), 0);
      await net.bytes(uri);
      expect(budget.days, {'2026-12-21': 1200, '2026-12-22': 600});
    });

    test('la medida se para con el tope', () async {
      final store = WatchStore();
      final budget = ImintBudget(store, cap: 1);
      final net = FakeWatchNet(tilesFor(radarCol, 'S1C_X', PlanetaryComputer.radarMeasure('vv'), (gx, gy) => (64, 255)));
      final pass = ImintPass(sensor: ImintSensor.s1, at: when, items: const ['S1C_X'], track: 'asc:88');
      await expectLater(
        ImintMeasurer(budget.wrap(net)).measure(site, pass),
        throwsA(isA<ImintBudgetExceeded>()),
      );
      expect(net.requested, hasLength(1));
      expect(budget.exhausted, isTrue);
    });
  });

  group('imágenes', () {
    test('color real del recuadro a ~512 px y la diferencia en rojo', () async {
      final z = ImintImages.zoomFor(site.box);
      expect(z, 13);
      final w = TileWindow.of(site.box, z);
      final src = PlanetaryComputer.tiles(
        opticalCol,
        'S2A_clear',
        PlanetaryComputer.renderParams(SatView.trueColor),
        format: 'jpeg',
      );
      final net = FakeWatchNet({
        for (final (tx, ty) in w.tiles) Uri.parse(src.url(z, tx, ty)).toString(): colorTile(40, 120, 60),
      });
      final pass = ImintPass(sensor: ImintSensor.s2, at: when, items: const ['S2A_clear']);
      final png = await ImintImages(net).render(site, pass, SatView.trueColor);
      expect(net.requested.first.queryParameters, containsPair('format', 'jpeg'));
      expect(net.requested.first.queryParameters, containsPair('assets', 'visual'));
      final im = img.decodePng(png)!;
      expect(math.max(im.width, im.height), ImintImages.defaultSize);
      final c = im.getPixel(im.width ~/ 2, im.height ~/ 2);
      expect((c.r, c.g, c.b, c.a), (40, 120, 60, 255));

      final diff = img.decodePng(ImintImages.diff(png, [0, 63]))!;
      final (x0, y0, x1, y1) = imintCellRect(diff.width, diff.height, 0);
      final inside = diff.getPixel((x0 + x1) ~/ 2, (y0 + y1) ~/ 2);
      expect(inside.r, greaterThan(inside.g));
      final edge = diff.getPixel((x0 + x1) ~/ 2, y0);
      expect((edge.r, edge.g), (255, 30));
      final untouched = diff.getPixel(diff.width ~/ 2, diff.height ~/ 2);
      expect((untouched.r, untouched.g, untouched.b), (40, 120, 60));
      expect((diff.width, diff.height), (im.width, im.height));

      await expectLater(ImintImages(net).render(site, pass, SatView.radar), throwsArgumentError);
    });

    test('radar en dB, estirado alrededor de la mediana', () async {
      final z = ImintImages.zoomFor(site.box);
      final net = FakeWatchNet(
        tilesFor(radarCol, 'S1C_X', PlanetaryComputer.radarMeasure('vv'), (gx, gy) => (64, 255), z: z),
      );
      final pass = ImintPass(sensor: ImintSensor.s1, at: when, items: const ['S1C_X'], track: 'asc:88');
      final im = img.decodePng(await ImintImages(net).render(site, pass, SatView.radar))!;
      final c = im.getPixel(im.width ~/ 2, im.height ~/ 2);
      const g = 255 * ImintImages.radarBelow / (ImintImages.radarBelow + ImintImages.radarAbove);
      expect(c.r, closeTo(g, 1));
      expect(c.a, 255);
    });
  });
}
