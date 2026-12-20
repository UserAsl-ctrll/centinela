import 'dart:convert';

import 'package:centinela/app/keys/keys_screen.dart';
import 'package:centinela/app/keys/user_keys.dart';
import 'package:centinela/app/map/tile_map.dart';
import 'package:centinela/app/sat/sat_service.dart';
import 'package:centinela/app/screens/world_map_screen.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/imagery.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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
}
