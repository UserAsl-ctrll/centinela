import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:centinela/app/keys/keys_screen.dart';
import 'package:centinela/app/keys/user_keys.dart';
import 'package:centinela/app/map/tile_cache.dart';
import 'package:centinela/app/map/tile_map.dart';
import 'package:centinela/app/sat/sat_service.dart';
import 'package:centinela/app/screens/satellite_sheet.dart';
import 'package:centinela/app/screens/world_map_screen.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/imagery.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_tiles.dart';

final now = DateTime.utc(2026, 12, 20, 12);
const png = <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3];

SatService service(Map<String, Object> responses, {Map<String, String> keys = const {}, MemoryPuStore? units}) =>
    SatService(
      net: FakeWatchNet(responses),
      keys: UserKeys(MemorySecretStore(Map.of(keys))),
      units: units ?? MemoryPuStore(),
      clock: () => now,
    );

const cdse = {UserKeySpecs.cdseId: 'cliente', UserKeySpecs.cdseSecret: 's3cr3t&x'};

const lat = 44.70, lon = 20.30;

Map<String, Object> s2(String id, DateTime t, double cloud, {double baseline = 5.13}) => {
  'id': id,
  'collection': 'sentinel-2-l2a',
  'properties': {'datetime': t.toIso8601String(), 'eo:cloud_cover': cloud, 's2:processing_baseline': '$baseline'},
};

Map<String, Object> s1(String id, DateTime t, {String orbit = 'ascending', int rel = 88, List<String> pol = const ['VV', 'VH']}) => {
  'id': id,
  'collection': 'sentinel-1-grd',
  'properties': {
    'datetime': t.toIso8601String(),
    'sar:instrument_mode': 'IW',
    'sar:polarizations': pol,
    'sat:orbit_state': orbit,
    'sat:relative_orbit': rel,
  },
};

/// Respuestas de la capa SCL en los cinco puntos de una escena.
Map<String, Object> scl(String id, List<int> values) => {
  for (final (i, p) in PlanetaryComputer.probes(lat, lon).indexed)
    PlanetaryComputer.point(id, p.$1, p.$2).toString(): {
      'values': [values[i].toDouble()],
    },
};

Uint8List pngBytes() => FakeTiles.png(4, 4, (_, _) => (10, 20, 30));

void main() {
  group('teselas y Web Mercator', () {
    test('EOxCloudless: plantilla con {y}/{x} (WMTS) y año anterior de respaldo', () {
      final t = EoxCloudless.current;
      expect(
        t.url(5, 16, 10),
        'https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless-2025_3857/default/g/5/10/16.jpg',
      );
      expect(t.fallback!.url(5, 16, 10), contains('s2cloudless-2024_3857'));
      expect(
        t.attribution,
        'EOxCloudless https://cloudless.eox.at by EOX IT Services GmbH (Contains modified Copernicus Sentinel data 2025)',
      );
      expect(EoxCloudless.licence, contains('no comercial'));
    });

    test('punto ⇄ coordenadas normalizadas y tesela', () {
      final (x, y) = WebMercator.norm(0, 0);
      expect((x, y), (0.5, 0.5));
      final (lat, lon) = WebMercator.point(0.5, 0.5);
      expect(lat, closeTo(0, 1e-9));
      expect(lon, closeTo(0, 1e-9));
      // Bruselas a zoom 10: tesela conocida (x 524, y 343).
      expect(WebMercator.tile(50.85, 4.35, 10), (524, 343));
      final (la2, lo2) = WebMercator.point(WebMercator.norm(50.85, 4.35).$1, WebMercator.norm(50.85, 4.35).$2);
      expect(la2, closeTo(50.85, 1e-6));
      expect(lo2, closeTo(4.35, 1e-6));
      expect(WebMercator.metersPerPixel(0, 0), closeTo(156543, 1));
    });
  });

  group('regla de resolución de GIBS', () {
    test('no se ofrece una capa más gruesa que lo que se pide', () {
      expect(Gibs.usable(Gibs.trueColorDaily, 20), isFalse, reason: '20 km / 512 px = 39 m < 250 m');
      expect(Gibs.usable(Gibs.trueColorDaily, 200), isTrue, reason: '200 km / 512 px = 390 m');
      expect(Gibs.usable(Gibs.trueColor30m, 20), isTrue);
      expect(Gibs.pixels(Gibs.trueColorDaily, 200), 512);
      expect(Gibs.pixels(Gibs.nightLightsRaw, 60, min: 64), 80);
      expect(Gibs.pixels(Gibs.nightLightsRaw, 20), isNull, reason: 'caja pequeña para 750 m');
    });

    test('explica el error XML del servidor en vez de "sin imagen"', () {
      expect(
        Gibs.serviceError('<ServiceExceptionReport><ServiceException code="x">Invalid TIME</ServiceException></ServiceExceptionReport>'),
        'Invalid TIME',
      );
      expect(Gibs.serviceError('nada'), isNull);
    });
  });

  group('Planetary Computer (sin clave)', () {
    test('busca por caja (oeste, sur, este, norte) y lee escenas con nubes', () {
      final u = PlanetaryComputer.items(50.45, 30.52, DateTime.utc(2026, 10, 1), now);
      final bbox = u.queryParameters['bbox']!.split(',').map(double.parse).toList();
      expect(bbox[0], lessThan(30.52));
      expect(bbox[1], lessThan(50.45));
      expect(u.queryParameters['datetime'], '2026-10-01T00:00:00Z/2026-12-20T12:00:00Z');
      final s = PlanetaryComputer.parse({
        'features': [
          {
            'id': 'S2B_MSIL2A_20261215',
            'properties': {'datetime': '2026-12-15T09:12:00Z', 'eo:cloud_cover': 12.5},
          },
          {'id': 'sin-fecha', 'properties': {}},
        ],
      });
      expect(s.single.id, 'S2B_MSIL2A_20261215');
      expect(s.single.cloud, 12.5);
      expect(s.single.day, DateTime.utc(2026, 12, 15));
      final tile = PlanetaryComputer.scene('S2B_MSIL2A_20261215').url(12, 2400, 1380);
      expect(tile, contains('/item/tiles/WebMercatorQuad/12/2400/1380@1x'));
      expect(tile, contains('item=S2B_MSIL2A_20261215'));
      expect(tile, contains('assets=visual'));
    });
  });

  group('Copernicus Data Space (cuenta del usuario)', () {
    test('token: cuerpo codificado y caducidad con margen', () {
      expect(Cdse.tokenBody('a b', 's&x'), 'grant_type=client_credentials&client_id=a+b&client_secret=s%26x');
      final t = Cdse.parseToken({'access_token': 'T', 'expires_in': 600}, now)!;
      expect(t.token, 'T');
      expect(t.expires, now.add(const Duration(seconds: 540)));
      expect(Cdse.parseToken({'error': 'invalid_client'}, now), isNull);
    });

    test('petición: mosaico con menos nubes; radar ortorrectificado', () {
      final b = Cdse.processBody(CdseView.trueColor, 50.85, 4.35, DateTime.utc(2026, 11, 1), now);
      final data = ((b['input']! as Map)['data']! as List).first as Map;
      expect(data['type'], 'sentinel-2-l2a');
      expect((data['dataFilter']! as Map)['mosaickingOrder'], 'leastCC');
      expect(b['evalscript'], contains('B04'));
      final bbox = ((b['input']! as Map)['bounds']! as Map)['bbox']! as List;
      expect(bbox[0], lessThan(4.35));
      expect(bbox[1], lessThan(50.85));
      final r = Cdse.processBody(CdseView.radar, 50.85, 4.35, DateTime.utc(2026, 11, 1), now);
      final rd = ((r['input']! as Map)['data']! as List).first as Map;
      expect(rd['type'], 'sentinel-1-grd');
      expect((rd['processing']! as Map)['orthorectify'], isTrue);
      expect(jsonEncode(r), isNotEmpty);
    });

    test('contador de unidades: gasto, cuota y cambio de mes', () {
      expect(Cdse.units(CdseView.trueColor, 512, 512), 1);
      expect(Cdse.units(CdseView.radar, 512, 512), 2);
      final m = PuMeter();
      m.spend(now, 9999.5);
      expect(m.canSpend(now, 1), isFalse);
      expect(m.left(DateTime.utc(2027, 1, 2)), Cdse.monthlyUnits);
      final back = PuMeter.fromJson(m.toJson());
      expect(back.usedIn(now), 9999.5);
    });

    test('sin cuenta: lo dice; con cuenta: pide token y devuelve la imagen y gasta', () async {
      final none = service({});
      expect((await none.copernicus(CdseView.trueColor, 50, 4, now, now)).issue, ImageryIssue.noKey);
      final units = MemoryPuStore();
      final s = service(
        {
          Cdse.tokenUrl.toString(): {'access_token': 'T', 'expires_in': 600},
          Cdse.processUrl.toString(): png,
        },
        keys: cdse,
        units: units,
      );
      final img = await s.copernicus(CdseView.trueColor, 50, 4, now, now, caption: 'Después');
      expect(img.ok, isTrue);
      expect(img.units, 1);
      expect(units.meter.usedIn(now), 1);
      expect(await s.checkCopernicus(), isNull);
    });

    test('clave mala y cuota agotada se explican', () async {
      final bad = service({Cdse.tokenUrl.toString(): const WatchNetError('Error 401', status: 401)}, keys: cdse);
      expect(await bad.checkCopernicus(), ImageryIssue.badKey);
      final full = MemoryPuStore()..meter.spend(now, Cdse.monthlyUnits);
      final s = service({}, keys: cdse, units: full);
      expect((await s.copernicus(CdseView.radar, 50, 4, now, now)).issue, ImageryIssue.quota);
    });

    test('GIBS: si llega XML en vez de imagen, cuenta el motivo', () async {
      final u = Gibs.wms(Gibs.trueColorDaily, 50, 4, now, km: 200, size: 512);
      final s = service({
        u.toString(): '<ServiceExceptionReport><ServiceException>Invalid layer</ServiceException></ServiceExceptionReport>',
      });
      final i = await s.gibs(u);
      expect(i.issue, ImageryIssue.server);
      expect(i.detail, 'Invalid layer');
    });
  });

  group('claves del usuario', () {
    test('se guardan, se leen para los recolectores y se borran', () async {
      final k = UserKeys(MemorySecretStore());
      expect(await k.copernicus(), isNull);
      await k.set(UserKeySpecs.cdseId, '  id ');
      await k.set(UserKeySpecs.cdseSecret, 'sec');
      await k.set('agsi', 'g');
      expect(await k.copernicus(), (id: 'id', secret: 'sec'));
      expect(await AppWatchKeys(k).read(), {UserKeySpecs.cdseId: 'id', UserKeySpecs.cdseSecret: 'sec', 'agsi': 'g'});
      await k.set('agsi', '');
      expect((await k.all()).containsKey('agsi'), isFalse);
    });
  });

  group('buscar lugares', () {
    test('primero las capitales conocidas, sin red; luego OpenStreetMap', () async {
      expect(PlaceSearch.local('kiev').single.detail, 'UA');
      expect(PlaceSearch.local('BRUSELAS').single.lat, 50.85);
      expect(PlaceSearch.uri('Barič').queryParameters['format'], 'jsonv2');
      final p = PlaceSearch.parse([
        {'lat': '44.6', 'lon': '20.3', 'name': 'Barič', 'display_name': 'Barič, Obrenovac, Serbia'},
        {'lat': 'x', 'lon': '1'},
      ]);
      expect(p.single.name, 'Barič');
      final s = PlaceSearch(net: FakeWatchNet({'https://nominatim.openstreetmap.org/search': [
        {'lat': '44.6', 'lon': '20.3', 'display_name': 'Barič, Obrenovac, Serbia'},
      ]}));
      expect((await s.search('Baric')).single.name, 'Barič');
    });
  });

  testWidgets('«Ver el mundo» se construye con marcas y encuentra un lugar', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: WorldMapScreen(
          now: now,
          search: PlaceSearch(net: FakeWatchNet()),
          markers: const [MapMarker(lat: 50.85, lon: 4.35, label: 'Bruselas')],
          here: (50.85, 4.35),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(TileMap), findsOneWidget);
    expect(find.byTooltip('Bruselas'), findsOneWidget);
    expect(find.textContaining('EOxCloudless'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('map-search')), 'ma');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump();
    expect(find.text('Madrid'), findsOneWidget);
    expect(find.text('Manila'), findsOneWidget);
    expect(find.text(PlaceSearch.attribution), findsOneWidget);
    await tester.tap(find.text('Madrid'));
    await tester.pump();
    expect(find.text('Manila'), findsNothing);
  });

  testWidgets('«Fuentes y claves» guarda sin enseñar la clave', (tester) async {
    final keys = UserKeys(MemorySecretStore());
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: KeysScreen(keys: keys, service: SatService(net: FakeWatchNet(), keys: keys, units: MemoryPuStore())),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byKey(const Key('key-${UserKeySpecs.cdseSecret}')), 'muy-secreto');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump();
    expect(await keys.get(UserKeySpecs.cdseSecret), 'muy-secreto');
    expect(find.text('muy-secreto'), findsNothing);
    expect(find.text('Client secret: guardada'), findsOneWidget);
  });

  group('Planetary Computer sin clave: vistas, nubes en el punto y radar', () {
    test('búsqueda: colección, orden, filtro de nubes y de modo IW', () {
      final u = PlanetaryComputer.items(lat, lon, DateTime.utc(2026, 11, 1), now);
      expect(u.path, '/api/stac/v1/search');
      expect(u.queryParameters['collections'], 'sentinel-2-l2a');
      expect(u.queryParameters['sortby'], '-datetime');
      expect(u.queryParameters['filter'], 'eo:cloud_cover<=90');
      expect(u.queryParameters['filter-lang'], 'cql2-text');
      final r = PlanetaryComputer.radarItems(lat, lon, DateTime.utc(2026, 11, 1), now);
      expect(r.queryParameters['collections'], 'sentinel-1-grd');
      expect(r.queryParameters['filter'], "sar:instrument_mode='IW'");
    });

    test('lee radar (sin nubes, con su órbita) y descarta lo que no tiene VV', () {
      final s = PlanetaryComputer.parse({
        'features': [
          s1('S1C_A', DateTime.utc(2026, 12, 20, 17, 24), rel: 88),
          s1('S1C_HH', DateTime.utc(2026, 12, 19), pol: ['HH', 'HV']),
          s2('S2B_X', DateTime.utc(2026, 12, 17, 10, 53), 69.4),
        ],
      });
      expect(s.map((e) => e.id), ['S1C_A', 'S2B_X']);
      expect(s.first.radar, isTrue);
      expect(s.first.cloud, 0);
      expect(s.first.geometry, 'ascendente, órbita 88');
      expect(s.first.at, DateTime.utc(2026, 12, 20, 17, 24));
      expect(s.last.baseline, 5.13);
      expect(PlanetaryComputer.hasOffset(s.last), isTrue);
      expect(
        PlanetaryComputer.hasOffset(SatScene(day: DateTime.utc(2021, 6, 1), cloud: 0, mission: 'Sentinel-2')),
        isFalse,
      );
    });

    test('NDVI y NBR quitan el desplazamiento de +1000; el radar es VV en grises', () {
      expect(PlanetaryComputer.expression(SatView.ndvi), '((B08-1000)-(B04-1000))/((B08-1000)+(B04-1000))');
      expect(PlanetaryComputer.expression(SatView.nbr, offset: false), '(B08-B12)/(B08+B12)');
      expect(PlanetaryComputer.expression(SatView.trueColor), isNull);
      final ndvi = Uri.parse(PlanetaryComputer.scene('S2B_X', view: SatView.ndvi).url(13, 4556, 2918));
      expect(ndvi.path, '/api/data/v1/item/tiles/WebMercatorQuad/13/4556/2918@1x');
      expect(ndvi.queryParameters['expression'], PlanetaryComputer.expression(SatView.ndvi));
      expect(ndvi.queryParameters['colormap_name'], 'rdylgn');
      expect(ndvi.queryParameters['asset_as_band'], 'true');
      expect(ndvi.queryParameters['rescale'], '-1,1');
      final radar = Uri.parse(PlanetaryComputer.scene('S1C_A', view: SatView.radar).url(12, 1, 2));
      expect(radar.queryParameters['collection'], 'sentinel-1-grd');
      expect(radar.queryParameters['assets'], 'vv');
      expect(radar.queryParameters['colormap_name'], 'gray');
      final color = Uri.parse(PlanetaryComputer.scene('S2B_X').url(12, 1, 2));
      expect(color.queryParameters['asset_bidx'], 'visual|1,2,3');
      expect(PlanetaryComputer.scene('S2B_X').cacheFor, const Duration(days: 60));
    });

    test('capa SCL: nubes y sombras no valen; sin datos es que no cubre', () {
      expect(PlanetaryComputer.sclClear(4), isTrue);
      expect(PlanetaryComputer.sclClear(6), isTrue);
      expect(PlanetaryComputer.sclClear(8), isFalse);
      expect(PlanetaryComputer.sclClear(3), isFalse);
      expect(PlanetaryComputer.sclClear(10), isFalse);
      expect(PlanetaryComputer.sclClear(0), isNull);
      expect(PlanetaryComputer.sclClear(null), isNull);
      expect(PlanetaryComputer.pointValue({'values': [8.0], 'band_names': ['SCL_b1']}), 8);
      final u = PlanetaryComputer.point('S2A_Y', 50.85, 4.35);
      expect(u.path, '/api/data/v1/item/point/4.35000,50.85000');
      expect(u.queryParameters['assets'], 'SCL');
      expect(PlanetaryComputer.probes(50, 4), hasLength(5));
    });

    test('radar: después la última pasada; antes, la de la misma órbita', () {
      final scenes = PlanetaryComputer.parse({
        'features': [
          s1('S1_after', DateTime.utc(2026, 12, 19, 17), rel: 88),
          s1('S1_desc', DateTime.utc(2026, 12, 8, 5), orbit: 'descending', rel: 37),
          s1('S1_other', DateTime.utc(2026, 12, 7, 17), rel: 15),
          s1('S1_same', DateTime.utc(2026, 12, 1, 17), rel: 88),
        ],
      });
      final p = PlanetaryComputer.radarPair(scenes, DateTime.utc(2026, 12, 10));
      expect(p.after!.id, 'S1_after');
      expect(p.before!.id, 'S1_same');
      final none = PlanetaryComputer.radarPair(scenes, DateTime.utc(2026, 12, 20));
      expect(none.after, isNull);
    });

    test('ventanas: con suceso, desde él; sin suceso, lo último frente a meses antes', () {
      final ev = SatWindows.of(DateTime.utc(2026, 12, 12), now);
      expect(ev.recent, isFalse);
      expect(ev.afterFrom, DateTime.utc(2026, 12, 12));
      expect(ev.beforeFrom, DateTime.utc(2026, 10, 13));
      final rec = SatWindows.of(now, now);
      expect(rec.recent, isTrue);
      expect(rec.afterFrom, now.subtract(const Duration(days: 45)));
      expect(rec.beforeTo, rec.afterFrom);
      expect(SatWindows.of(now, now, radar: true).afterFrom, now.subtract(const Duration(days: 24)));
    });

    test('elige la última pasada despejada JUSTO en el punto, no por la escena entera', () async {
      final event = DateTime.utc(2026, 12, 12);
      final w = SatWindows.of(event, now);
      final net = FakeWatchNet({
        PlanetaryComputer.items(lat, lon, w.afterFrom, w.afterTo).toString(): {
          'features': [
            s2('A1', DateTime.utc(2026, 12, 18, 10), 12), // escena casi limpia, pero nube encima
            s2('A2', DateTime.utc(2026, 12, 15, 10), 64), // escena nublada, pero despejado aquí
          ],
        },
        PlanetaryComputer.items(lat, lon, w.beforeFrom, w.beforeTo).toString(): {
          'features': [
            s2('B1', DateTime.utc(2026, 12, 9, 10), 5), // no cubre el punto (borde de la pasada)
            s2('B2', DateTime.utc(2026, 12, 2, 10), 20),
          ],
        },
        ...scl('A1', [9, 9, 9, 9, 9]),
        ...scl('A2', [4, 5, 4, 8, 4]),
        ...scl('B1', [0, 0, 0, 0, 0]),
        ...scl('B2', [4, 4, 4, 4, 4]),
      });
      final svc = SatService(net: net, keys: UserKeys(MemorySecretStore()), units: MemoryPuStore(), clock: () => now);
      final p = await svc.opticalPair(lat, lon, event, now);
      expect(p.ok, isTrue);
      expect(p.after!.id, 'A2');
      expect(p.after!.local, 0.2);
      expect(p.before!.id, 'B2');
      expect(p.localChecked, isTrue);
      expect(p.checked, 4);
      expect(p.latest!.id, 'A1');
      // A1 se descartó con una sola petición (nube en el centro).
      expect(net.requested.where((u) => u.queryParameters['item'] == 'A1'), hasLength(1));
    });

    test('todo nublado en el punto: lo dice y cuántas miró; sin servidor de puntos, por la escena', () async {
      final event = DateTime.utc(2026, 12, 12);
      final w = SatWindows.of(event, now);
      final cloudy = FakeWatchNet({
        PlanetaryComputer.items(lat, lon, w.afterFrom, w.afterTo).toString(): {
          'features': [for (var d = 13; d <= 20; d++) s2('C$d', DateTime.utc(2026, 12, d, 10), 40)],
        },
        PlanetaryComputer.items(lat, lon, w.beforeFrom, w.beforeTo).toString(): {'features': <Object>[]},
        for (var d = 13; d <= 20; d++) ...scl('C$d', [8, 8, 8, 8, 8]),
      });
      final svc = SatService(net: cloudy, keys: UserKeys(MemorySecretStore()), units: MemoryPuStore(), clock: () => now);
      final p = await svc.opticalPair(lat, lon, event, now);
      expect(p.issue, ImageryIssue.clouds);
      expect(p.checked, 6);
      expect(p.after, isNull);

      final noPoints = FakeWatchNet({
        PlanetaryComputer.items(lat, lon, w.afterFrom, w.afterTo).toString(): {
          'features': [s2('D1', DateTime.utc(2026, 12, 18), 55), s2('D2', DateTime.utc(2026, 12, 14), 9)],
        },
        PlanetaryComputer.items(lat, lon, w.beforeFrom, w.beforeTo).toString(): {'features': <Object>[]},
      });
      final svc2 = SatService(net: noPoints, keys: UserKeys(MemorySecretStore()), units: MemoryPuStore(), clock: () => now);
      final q = await svc2.opticalPair(lat, lon, event, now);
      expect(q.after!.id, 'D2');
      expect(q.localChecked, isFalse);

      final off = SatService(
        net: FakeWatchNet({'https://planetarycomputer.microsoft.com/api/stac': const WatchNetError('sin red')}),
        keys: UserKeys(MemorySecretStore()),
        units: MemoryPuStore(),
        clock: () => now,
      );
      expect((await off.opticalPair(lat, lon, event, now)).issue, ImageryIssue.offline);
    });

    test('radar sin clave: pide pasadas IW y empareja la misma geometría', () async {
      final event = DateTime.utc(2026, 12, 12);
      final w = SatWindows.of(event, now, radar: true);
      final svc = SatService(
        net: FakeWatchNet({
          PlanetaryComputer.radarItems(lat, lon, w.beforeFrom, w.afterTo).toString(): {
            'features': [
              s1('R_after', DateTime.utc(2026, 12, 18, 16), rel: 102),
              s1('R_before', DateTime.utc(2026, 12, 6, 16), rel: 102),
            ],
          },
        }),
        keys: UserKeys(MemorySecretStore()),
        units: MemoryPuStore(),
        clock: () => now,
      );
      final p = await svc.radarPair(lat, lon, event, now);
      expect(p.after!.id, 'R_after');
      expect(p.before!.id, 'R_before');
      expect(PlanetaryComputer.of(p.after!, SatView.radar).url(1, 0, 0), contains('item=R_after'));
    });
  });

  group('capas base con clave del usuario', () {
    test('EOX sin clave; las demás, solo con clave y sin escribirla en la caché', () {
      final eox = Basemaps.byId(Basemaps.eox);
      expect(eox.needsKey, isFalse);
      expect(eox.source(null)!.id, startsWith('eox'));
      final esri = Basemaps.byId(Basemaps.esri);
      expect(esri.source(null), isNull);
      expect(esri.source('  '), isNull);
      final src = esri.source('MI-CLAVE')!;
      expect(
        src.url(12, 2280, 1460),
        'https://ibasemaps-api.arcgis.com/arcgis/rest/services/World_Imagery/MapServer/tile/12/1460/2280?token=MI-CLAVE',
      );
      expect(src.attribution, startsWith('Powered by Esri'));
      expect(src.cacheKey(12, 2280, 1460), 'esri/12/2280/1460');
      expect(src.cacheFor, Basemaps.keyedCache);
      expect(src.keepStale, isFalse);
      expect(Basemaps.byId(Basemaps.maptiler).source('k')!.url(3, 4, 5), 'https://api.maptiler.com/tiles/satellite-v2/3/4/5.jpg?key=k');
      expect(Basemaps.byId(Basemaps.mapbox).source('pk.x')!.url(3, 4, 5), contains('mapbox.satellite/3/4/5@2x.jpg90?access_token=pk.x'));
      expect(Basemaps.byId('nada').id, Basemaps.eox);
      for (final b in Basemaps.all.where((b) => b.needsKey)) {
        expect(UserKeySpecs.all.map((k) => k.id), contains(b.keyId));
        expect(b.terms, isNotEmpty);
      }
    });
  });

  group('caché de teselas en disco', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('teselas'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('guarda, sirve sin red, caduca y respeta el límite', () async {
      var clock = now;
      var fetches = 0;
      Object? fail;
      final cache = TileCache(
        dir: () async => dir,
        clock: () => clock,
        fetch: (url) async {
          fetches++;
          if (fail != null) throw fail;
          return pngBytes();
        },
      );
      final eox = EoxCloudless.current;
      expect(await cache.tile(eox, 3, 4, 2), isNotNull);
      await cache.flush();
      expect(fetches, 1);
      expect(await cache.tile(eox, 3, 4, 2), isNotNull);
      expect(fetches, 1, reason: 'segunda vez, del disco');
      expect(dir.listSync().single.path, endsWith(TileCache.fileName('eox2025/3/4/2')));

      // Sin red y caducada: el mosaico abierto se sigue viendo.
      clock = now.add(const Duration(days: 200));
      fail = const TileError('sin red');
      expect(await cache.tile(eox, 3, 4, 2), isNotNull);
      expect(fetches, 2);

      // Una capa con clave no se enseña caducada.
      final esri = Basemaps.byId(Basemaps.esri).source('k')!;
      fail = null;
      clock = now;
      await cache.tile(esri, 3, 4, 2);
      await cache.flush();
      clock = now.add(const Duration(hours: 13));
      fail = const TileError('sin red');
      await expectLater(cache.tile(esri, 3, 4, 2), throwsA(isA<TileError>()));
      expect(await cache.tile(esri, 3, 4, 2, offlineOnly: true), isNull);

      // Límite: se borran las más antiguas.
      cache.maxBytes = pngBytes().length * 3;
      fail = null;
      for (var i = 0; i < 6; i++) {
        clock = now.add(Duration(minutes: i));
        await cache.write('x/$i', pngBytes());
      }
      expect(await cache.size(), lessThanOrEqualTo(cache.maxBytes));
      expect(await cache.read('x/5'), isNotNull);
      expect(await cache.read('x/0'), isNull);
      await cache.clear();
      expect(await cache.size(), 0);
    });

    test('no guarda errores disfrazados de imagen y diagnostica la clave mala', () async {
      final cache = TileCache(
        dir: () async => dir,
        fetch: (url) async => url.contains('json') ? Uint8List.fromList(utf8.encode('{"error":"x"}')) : throw const TileError('HTTP 401', status: 401),
      );
      final bad = Basemaps.byId(Basemaps.esri).source('mala')!;
      for (var i = 0; i < 4; i++) {
        await expectLater(cache.tile(bad, 3, i, 0), throwsA(isA<TileError>()));
      }
      expect(cache.issue(bad), ImageryIssue.badKey);
      cache.resetHealth(bad.id);
      expect(cache.issue(bad), isNull);
      const jsonSrc = TileSource(
        id: 'j',
        label: 'j',
        template: 'https://x/{z}/{x}/{y}.json',
        attribution: '',
        cacheFor: Duration(days: 1),
      );
      await expectLater(cache.tile(jsonSrc, 1, 0, 0), throwsA(isA<TileError>()));
      expect(dir.listSync(), isEmpty);
      expect(TileCache.looksLikeImage(pngBytes()), isTrue);
      expect(TileCache.looksLikeImage(Uint8List.fromList([0xFF, 0xD8, 0, 0, 0, 0, 0, 0])), isTrue);
    });
  });

  testWidgets('hoja del satélite sin cuenta: nubes → lo explica y lleva al radar', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final shared = TileCache.shared;
    TileCache.shared = TileCache(dir: () async => null, fetch: (_) async => throw const TileError('x', status: 404));
    addTearDown(() => TileCache.shared = shared);
    final event = DateTime.utc(2026, 12, 12);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SatelliteSheet(
            name: 'Barič',
            lat: lat,
            lon: lon,
            event: event,
            now: now,
            service: SatService(net: FakeWatchNet(), keys: UserKeys(MemorySecretStore()), units: MemoryPuStore()),
            pairs: (v) async => v == SatView.radar
                ? SatPair(
                    before: SatScene(day: DateTime.utc(2026, 12, 6), cloud: 0, mission: 'Sentinel-1', id: 'R1', orbit: 'ascending', relOrbit: 102),
                    after: SatScene(day: DateTime.utc(2026, 12, 18), cloud: 0, mission: 'Sentinel-1', id: 'R2', orbit: 'ascending', relOrbit: 102),
                    window: SatWindows.of(event, now, radar: true),
                  )
                : SatPair(
                    before: SatScene(day: DateTime.utc(2026, 12, 2), cloud: 20, mission: 'Sentinel-2', id: 'B', local: 0),
                    issue: ImageryIssue.clouds,
                    checked: 6,
                    window: SatWindows.of(event, now),
                  ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Revisé 6 pasadas'), findsOneWidget);
    expect(find.text('Antes · 2/12/2026 · nubes aquí 0 %'), findsOneWidget);
    await tester.tap(find.text('Ver el radar (atraviesa nubes)'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Después · 18/12/2026 · ascendente, órbita 102'), findsOneWidget);
    expect(find.text('Antes · 6/12/2026 · ascendente, órbita 102'), findsOneWidget);
    expect(find.textContaining('misma geometría'), findsOneWidget);
    expect(find.textContaining('a través de las nubes'), findsWidgets);
  });

  testWidgets('«Capas del mapa»: sin clave pide añadirla; con clave cambia a Esri', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final cache = TileCache(dir: () async => null, fetch: (_) async => pngBytes());
    final keys = UserKeys(MemorySecretStore({'esri': 'MI-CLAVE'}));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: WorldMapScreen(now: now, search: PlaceSearch(net: FakeWatchNet()), keys: keys, cache: cache),
      ),
    );
    await tester.pump();
    expect(find.textContaining('EOxCloudless'), findsOneWidget);
    await tester.tap(find.byTooltip('Capas del mapa'));
    await tester.pumpAndSettle();
    expect(find.text('Esri World Imagery'), findsOneWidget);
    expect(find.textContaining('2.000.000 teselas'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('base-maptiler')), matching: find.text('Añadir clave')), findsOneWidget);
    await tester.tap(find.byKey(const Key('base-esri')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Powered by Esri'), findsOneWidget);
    expect(find.textContaining('EOxCloudless'), findsNothing);
  });
}
