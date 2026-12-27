import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:centinela/app/sat/photo_tiles.dart';
import 'package:centinela/app/sat/sat_photo.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/app/vhr/wayback/wayback.dart';
import 'package:centinela/app/vhr/wayback/wayback_screen.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/imagery.dart';
import 'package:centinela/core/imint.dart';
import 'package:centinela/core/vhr.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final now = DateTime.utc(2026, 12, 22, 9);

const tilesBase =
    'https://wayback.maptiles.arcgis.com/arcgis/rest/services/World_Imagery/WMTS/1.0.0/default028mm/MapServer/tile';
const metaBase = 'https://metadata.maptiles.arcgis.com/arcgis/rest/services';

const site = ImintSite(
  id: 'ru-pskov-kresty',
  name: 'Pskov-Kresty',
  zone: ImintZone.leningrad,
  side: ImintSide.russia,
  kind: SiteKind.airfield,
  lat: 57.7813,
  lon: 28.3938,
);

const natoSite = ImintSite(
  id: 'ee-amari',
  name: 'Ämari',
  zone: ImintZone.natoBaltic,
  side: ImintSide.nato,
  kind: SiteKind.airfield,
  lat: 59.26,
  lon: 24.21,
);

Map<String, Object> entry(int n, String date, String layer, String meta) => {
  'itemID': 'item$n',
  'itemTitle': 'World Imagery (Wayback $date)',
  'itemURL': '$tilesBase/$n/{level}/{row}/{col}',
  'metadataLayerUrl': '$metaBase/$meta/MapServer',
  'metadataLayerItemID': 'meta$n',
  'layerIdentifier': layer,
};

/// Como el waybackconfig.json real: los números no van en orden de fecha.
Map<String, Object> config() => {
  '3692': entry(3692, '2026-11-18', 'WB_2026_R11', 'World_Imagery_Metadata_2026_r11'),
  '12718': entry(12718, '2026-12-17', 'WB_2026_R12', 'World_Imagery_Metadata_2026_r12'),
  '22252': entry(22252, '2026-01-29', 'WB_2026_R01', 'World_Imagery_Metadata_2026_r01'),
  '8249': entry(8249, '2024-05-30', 'WB_2024_R05', 'World_Imagery_Metadata_2024_r05'),
  '10': entry(10, '2014-02-20', 'WB_2014_R01', 'World_Imagery_Metadata_2014_r01'),
  'notas': 'no es una versión',
  '11': {
    'itemTitle': 'World Imagery (sin fecha)',
    'itemURL': '$tilesBase/11/{level}/{row}/{col}',
    'metadataLayerUrl': '$metaBase/x/MapServer',
  },
  '12': {
    ...entry(12, '2015-01-01', 'WB_2015_R01', 'World_Imagery_Metadata_2015_r01'),
    'itemURL': 'https://teselas.example.com/tile/12/{level}/{row}/{col}',
  },
};

Map<String, Object> metaJson(DateTime at, String provider, String source, double res, {double acc = 5}) => {
  'features': [
    {
      'attributes': {
        'SRC_DATE2': at.millisecondsSinceEpoch,
        'NICE_DESC': provider,
        'SRC_DESC': source,
        'SAMP_RES': res,
        'SRC_ACC': acc,
      },
    },
  ],
};

/// La tesela del centro del sitio a zoom 17: (columna, fila).
(int, int) get centerTile => WebMercator.tile(site.lat, site.lon, 17);

String tilemap(int n) {
  final (col, row) = centerTile;
  return Wayback.tilemapUri(n, 17, row, col).toString();
}

String metaQuery(String layer, int zoom) => '$metaBase/$layer/MapServer/${Wayback.metadataLayer(zoom)}/query';

/// La versión más nueva salta a 22252 (select); 22252 y 8249 tienen el mismo
/// tamaño de tesela; 10 es la más antigua.
FakeWatchNet fakeNet({bool sameTile = true}) {
  final (col, row) = centerTile;
  return FakeWatchNet({
    Wayback.configUrl: config(),
    tilemap(12718): {
      'data': [1],
      'select': [22252],
      'size': [11960],
      'valid': true,
    },
    tilemap(8249): {
      'data': [1],
      'select': [8249],
      'size': [11960],
      'valid': true,
    },
    tilemap(10): {
      'data': [1],
      'select': [10],
      'size': [9000],
      'valid': true,
    },
    '$tilesBase/22252/17/$row/$col': sameTile ? [1, 2, 3, 4] : [9, 9, 9, 9],
    '$tilesBase/8249/17/$row/$col': [1, 2, 3, 4],
    '$tilesBase/10/17/$row/$col': [5, 6],
    metaQuery('World_Imagery_Metadata_2026_r01', 17): metaJson(DateTime.utc(2025, 9, 1), 'Vantor', 'WV02', 0.5),
    metaQuery('World_Imagery_Metadata_2024_r05', 17): metaJson(DateTime.utc(2023, 11, 3), 'Vantor', 'WV03', 0.3),
    metaQuery('World_Imagery_Metadata_2014_r01', 17): metaJson(DateTime.utc(2012, 6, 15), 'Airbus', 'Pleiades', 0.5),
  });
}

WaybackRelease release(int n) => Wayback.parseConfig(config()).firstWhere((r) => r.number == n);

img.ColorRgb8 colorOf(int x, int y) => img.ColorRgb8(40 + (x * 37) % 180, 40 + (y * 53) % 180, 90);

Uint8List tilePng(int x, int y) => img.encodePng(img.Image(width: 256, height: 256)..clear(colorOf(x, y)));

Wayback memory(FakeWatchNet net) => Wayback(net: net, dir: () async => null, clock: () => now, isolate: false);

Widget app(Widget home) => MaterialApp(theme: buildTheme(), home: home);

/// Sin red: las teselas del mapa fallan enseguida.
void noTiles() {
  final shared = TileCache.shared;
  TileCache.shared = TileCache(dir: () async => null, fetch: (_) async => throw const TileError('x', status: 404));
  addTearDown(() => TileCache.shared = shared);
}

void tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 7200);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('wayback'));
  tearDown(() => dir.deleteSync(recursive: true));

  group('config', () {
    test('lee las versiones válidas, de la más nueva a la más antigua, con su plantilla de teselas', () {
      final r = Wayback.parseConfig(config());
      expect([for (final x in r) x.number], [12718, 3692, 22252, 8249, 10]);
      final first = r.first;
      expect(first.date, DateTime.utc(2026, 12, 17));
      expect(first.layer, 'WB_2026_R12');
      expect(first.tileUrl(17, 75873, 39627), '$tilesBase/12718/17/39627/75873');
      expect(first.xyzTemplate, '$tilesBase/12718/{z}/{y}/{x}');
      expect(first.metadataUrl, '$metaBase/World_Imagery_Metadata_2026_r12/MapServer');
      expect(WaybackRelease.fromJson(first.toJson())?.tileTemplate, first.tileTemplate);
      expect(Wayback.parseConfig('no'), isEmpty);
      expect(Wayback.trusted('https://wayback-a.maptiles.arcgis.com/x'), isTrue);
      expect(Wayback.trusted('https://arcgis.com.example.org/x'), isFalse);
    });

    test('el config se baja como mucho una vez por semana y, sin red, vale el guardado', () async {
      var t = now;
      final net = FakeWatchNet({Wayback.configUrl: config()});
      final wb = Wayback(net: net, dir: () async => dir, clock: () => t);
      await wb.releases();
      await wb.releases();
      expect(net.requested, hasLength(1));
      // Otro arranque de la app: sale del disco.
      final again = Wayback(net: net, dir: () async => dir, clock: () => t);
      expect(await again.releases(), hasLength(5));
      expect(net.requested, hasLength(1));
      // A los 8 días se vuelve a pedir; si no hay red, vale lo guardado.
      t = now.add(const Duration(days: 8));
      net.responses[Wayback.configUrl] = const WatchNetError('Sin conexión');
      final offline = Wayback(net: net, dir: () async => dir, clock: () => t);
      expect(await offline.releases(), hasLength(5));
      expect(net.requested, hasLength(2));
    });
  });

  group('versiones con cambio local', () {
    test('recorre el tilemap hacia atrás y quita la repetida (mismo tamaño y mismos bytes)', () async {
      final net = fakeNet();
      final r = await memory(net).withLocalChanges(site.lat, site.lon);
      expect([for (final x in r) x.number], [8249, 10]);
      final asked = [for (final u in net.requested) u.toString()];
      expect(asked.where((u) => u.contains('/tilemap/')), hasLength(3));
      expect(asked.any((u) => u.contains('/tilemap/3692/')), isFalse, reason: 'select salta a 22252');
      expect(asked.any((u) => u.contains('/tile/10/')), isFalse, reason: 'tamaño único: no hace falta bajarla');
    });

    test('si los bytes difieren se quedan las dos; con solo el tamaño no se baja ninguna tesela', () async {
      final all = await memory(fakeNet(sameTile: false)).withLocalChanges(site.lat, site.lon);
      expect([for (final x in all) x.number], [22252, 8249, 10]);
      final net = fakeNet(sameTile: false);
      final quick = Wayback(net: net, dir: () async => null, clock: () => now, sizeOnly: true);
      expect([for (final x in await quick.withLocalChanges(site.lat, site.lon)) x.number], [8249, 10]);
      expect(net.requested.where((u) => u.path.contains('/tile/')), isEmpty);
    });

    test('sin cambio local en la versión más nueva no hay ninguna', () async {
      final net = fakeNet();
      net.responses[tilemap(12718)] = {
        'data': [0],
        'select': <int>[],
        'size': [0],
      };
      expect(await memory(net).withLocalChanges(site.lat, site.lon), isEmpty);
    });
  });

  group('metadatos', () {
    test('capa por zoom, consulta y lectura de fecha, proveedor, sensor, resolución y precisión', () async {
      expect(Wayback.metadataLayer(23), 0);
      expect(Wayback.metadataLayer(18), 5);
      expect(Wayback.metadataLayer(17), 6);
      expect(Wayback.metadataLayer(10), 13);
      expect(Wayback.metadataLayer(4), 13);
      final rel = release(8249);
      final uri = Wayback.metadataUri(rel, site.lat, site.lon, 17);
      expect(uri.path, '/arcgis/rest/services/World_Imagery_Metadata_2024_r05/MapServer/6/query');
      expect(uri.queryParameters['geometry'], '28.393800,57.781300');
      expect(uri.queryParameters['inSR'], '4326');
      expect(uri.queryParameters['outFields'], contains('SRC_DATE2'));
      final m = await memory(fakeNet()).metadata(rel, site.lat, site.lon);
      expect(m?.capturedAt, DateTime.utc(2023, 11, 3));
      expect(m?.provider, 'Vantor');
      expect(m?.source, 'WV03');
      expect(m?.resolutionM, 0.3);
      expect(m?.accuracyM, 5);
      expect(m?.sourceLabel, 'Vantor (WV03)');
    });

    test('sin imagen en el punto da null, un error del servicio se dice y vale SRC_DATE si falta SRC_DATE2', () {
      expect(WaybackMeta.fromQuery({'features': <Object>[]}), isNull);
      expect(
        () => WaybackMeta.fromQuery({
          'error': {'code': 400, 'message': 'Invalid'},
        }),
        throwsA(isA<WaybackError>()),
      );
      final m = WaybackMeta.fromQuery({
        'features': [
          {
            'attributes': {'SRC_DATE': 20200615, 'NICE_DESC': 'Airbus'},
          },
        ],
      });
      expect(m?.capturedAt, DateTime.utc(2020, 6, 15));
      expect(m?.sourceLabel, 'Airbus');
      expect(WaybackMeta.fromJson(m?.toJson())?.capturedAt, DateTime.utc(2020, 6, 15));
    });
  });

  group('historial de un sitio', () {
    test('fecha real de captura, fuente y resolución de cada versión; una consulta por semana', () async {
      var t = now;
      final net = fakeNet();
      final wb = Wayback(net: net, dir: () async => dir, clock: () => t);
      final h = await wb.historyFor(site);
      expect(h.siteId, site.id);
      expect([for (final v in h.versions) v.release.number], [8249, 10]);
      expect(h.versions.first.date, DateTime.utc(2023, 11, 3));
      expect(h.versions.first.meta?.sourceLabel, 'Vantor (WV03)');
      expect(h.versions.last.date, DateTime.utc(2012, 6, 15));
      expect(h.versions.last.meta?.resolutionM, 0.5);
      final n = net.requested.length;
      await wb.historyFor(site);
      expect(net.requested, hasLength(n), reason: 'en la misma semana no se pregunta');
      final again = Wayback(net: net, dir: () async => dir, clock: () => t);
      expect((await again.cachedHistory(site.id))?.versions, hasLength(2));
      expect((await again.historyFor(site)).versions, hasLength(2));
      expect(net.requested, hasLength(n), reason: 'vale lo guardado en la carpeta privada');
      t = now.add(const Duration(days: 8));
      await Wayback(net: net, dir: () async => dir, clock: () => t).historyFor(site);
      final fresh = [for (final u in net.requested.skip(n)) u.toString()];
      expect(fresh.where((u) => u.contains('/tilemap/')), isNotEmpty);
      expect(fresh.where((u) => u.contains('/query')), isEmpty, reason: 'los metadatos de una versión no cambian');
    });

    test('solo sitios del lado ruso o bielorruso', () async {
      expect(Wayback.allowed(site), isTrue);
      expect(Wayback.allowed(natoSite), isFalse);
      await expectLater(memory(fakeNet()).historyFor(natoSite), throwsA(isA<WaybackError>()));
    });
  });

  group('recorte', () {
    test('ventana: zoom 18 si cabe; si no, 17; si aún no, se encoge al centro (64 teselas como mucho)', () {
      final small = WaybackWindow.fit(VhrAoi.around(site.lat, site.lon, 0.4), 18);
      expect(small.z, 18);
      expect(small.tileCount, lessThanOrEqualTo(64));
      final km1 = WaybackWindow.fit(VhrAoi.around(site.lat, site.lon, 1), 18);
      expect(km1.z, 17);
      expect(km1.tileCount, lessThanOrEqualTo(64));
      expect(km1.width, inInclusiveRange(1560, 1580));
      final big = WaybackWindow.fit(VhrAoi.around(site.lat, site.lon, 3), 18);
      expect(big.z, 17);
      expect(big.tileCount, lessThanOrEqualTo(64));
      expect(big.width, 1792);
      final c = big.aoi;
      expect((c.north + c.south) / 2, closeTo(site.lat, 0.001));
      expect((c.west + c.east) / 2, closeTo(site.lon, 0.001));
    });

    test('monta las teselas, recorta y guarda un JPEG con proveedor, fecha, resolución, licencia y crédito', () async {
      final rel = release(8249);
      final aoi = VhrAoi.around(site.lat, site.lon, 0.4);
      final w = WaybackWindow.fit(aoi, 18);
      final net = FakeWatchNet({
        metaQuery('World_Imagery_Metadata_2024_r05', 18): metaJson(DateTime.utc(2023, 11, 3), 'Vantor', 'WV03', 0.3),
        for (final (x, y) in w.tiles) rel.tileUrl(18, x, y): tilePng(x, y),
      });
      final wb = Wayback(net: net, dir: () async => dir, clock: () => now, isolate: false);
      final im = await wb.crop(site, rel, aoi);
      expect(im.siteId, site.id);
      expect(im.candidateId, 'wayback:8249');
      expect(im.provider, 'Esri Wayback (fuente: Vantor)');
      expect(im.sensor, 'WV03');
      expect(im.capturedAt, DateTime.utc(2023, 11, 3));
      expect(im.gsdM, closeTo(math.max(0.3, w.metersPerPixel), 1e-9));
      expect(im.license, 'Esri — uso personal');
      expect(im.credit, Wayback.credit);
      expect(im.openData, isFalse);
      expect(Wayback.isWayback(im), isTrue);
      expect(im.width, w.width);
      expect(im.height, w.height);
      expect(im.path, startsWith(dir.path));
      expect(im.path, endsWith('.jpg'));
      expect(net.requested.where((u) => u.path.contains('/tile/')), hasLength(w.tileCount));

      final jpg = img.decodeJpg(File(im.path).readAsBytesSync())!;
      expect(jpg.width, w.width);
      expect(jpg.height, w.height);
      // Un píxel en medio de una tesela tiene el color de esa tesela.
      final px = (128 - w.left % 256 + 256) % 256, py = (128 - w.top % 256 + 256) % 256;
      final p = jpg.getPixel(px, py);
      final c = colorOf((w.left + px) ~/ 256, (w.top + py) ~/ 256);
      expect(p.r.toInt(), closeTo(c.r.toInt(), 12));
      expect(p.g.toInt(), closeTo(c.g.toInt(), 12));
      expect(p.b.toInt(), closeTo(c.b.toInt(), 12));

      // Otra vez el mismo recorte: sale del disco, sin red.
      final n = net.requested.length;
      expect((await wb.crop(site, rel, aoi)).id, im.id);
      expect(net.requested, hasLength(n));
      expect((await wb.cachedCrop(site, rel, aoi))?.path, im.path);
    });

    test('si falta más de la mitad de las teselas no hay recorte; en la OTAN, tampoco', () async {
      final rel = release(8249);
      final aoi = VhrAoi.around(site.lat, site.lon, 0.4);
      final wb = Wayback(
        net: FakeWatchNet({
          metaQuery('World_Imagery_Metadata_2024_r05', 18): metaJson(DateTime.utc(2023, 11, 3), 'Vantor', 'WV03', 0.3),
        }),
        dir: () async => dir,
        clock: () => now,
        isolate: false,
      );
      await expectLater(wb.crop(site, rel, aoi), throwsA(isA<WaybackError>()));
      await expectLater(wb.crop(natoSite, rel, aoi), throwsA(isA<WaybackError>()));
    });

    test('guarda el análisis de un recorte', () async {
      final a = VhrAnalysis(
        imageId: 'wayback-x',
        boxes: const [VhrBox(id: 'b1', cls: VhrClass.fighter, x: 0.1, y: 0.2, w: 0.05, h: 0.05, conf: 0.8)],
        at: now,
        by: 'gemini',
      );
      await Wayback(net: FakeWatchNet(), dir: () async => dir, clock: () => now).saveAnalysis(a);
      final again = Wayback(net: FakeWatchNet(), dir: () async => dir, clock: () => now);
      expect((await again.analysisFor('wayback-x'))?.counts, {VhrClass.fighter: 1});
    });
  });

  group('aviso de uso personal', () {
    test('se guarda como aceptado', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await WaybackConsent.accepted(), isFalse);
      await WaybackConsent.accept();
      expect(await WaybackConsent.accepted(), isTrue);
    });

    testWidgets('la primera vez sale el aviso; aceptado, se guarda y se ve la línea de tiempo', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tall(tester);
      noTiles();
      await tester.pumpWidget(
        app(WaybackScreen(site: site, bus: EventBus(), wayback: memory(fakeNet()), clock: () => now)),
      );
      await settle(tester);
      expect(find.text(Wayback.notice), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('wayback-accept')));
      await settle(tester);
      expect(find.text(Wayback.notice), findsNothing);
      expect(await WaybackConsent.accepted(), isTrue);

      expect(find.textContaining(Wayback.honest), findsOneWidget);
      expect(find.text('2 versiones con cambios en el centro del sitio'), findsOneWidget);
      expect(find.byKey(const ValueKey('wayback-v8249')), findsOneWidget);
      expect(find.byKey(const ValueKey('wayback-v10')), findsOneWidget);
      expect(find.byType(BeforeAfter), findsOneWidget);
      expect(
        find.text('Antes: captura del 15\u00A0jun\u00A02012 · Airbus (Pleiades) · 0,5\u00A0m · precisión ±5\u00A0m · '
            'mosaico del 20\u00A0feb\u00A02014'),
        findsOneWidget,
      );
      expect(
        find.text('Después: captura del 3\u00A0nov\u00A02023 · Vantor (WV03) · 0,3\u00A0m · precisión ±5\u00A0m · '
            'mosaico del 30\u00A0may\u00A02024'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('wayback-propose')), findsOneWidget);
      expect(find.textContaining(Wayback.credit), findsOneWidget);

      // Otra vez: ya no sale el aviso.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        app(WaybackScreen(site: site, bus: EventBus(), wayback: memory(fakeNet()), clock: () => now)),
      );
      await settle(tester);
      expect(find.text(Wayback.notice), findsNothing);
      expect(find.text('2 versiones con cambios en el centro del sitio'), findsOneWidget);
    });

    testWidgets('quien no acepta el aviso vuelve atrás sin preguntar nada a Esri', (tester) async {
      SharedPreferences.setMockInitialValues({});
      noTiles();
      final net = fakeNet();
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => WaybackScreen.open(context, site: site, bus: EventBus(), wayback: memory(net)),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await settle(tester);
      expect(find.text(Wayback.notice), findsOneWidget);
      await tester.tap(find.text('Volver'));
      await settle(tester);
      expect(find.byType(WaybackScreen), findsNothing);
      expect(find.text('abrir'), findsOneWidget);
      expect(net.requested, isEmpty);
      expect(await WaybackConsent.accepted(), isFalse);
    });

    testWidgets('en un sitio de la OTAN no hay alta resolución ni aviso', (tester) async {
      SharedPreferences.setMockInitialValues({});
      noTiles();
      final net = fakeNet();
      await tester.pumpWidget(app(WaybackScreen(site: natoSite, bus: EventBus(), wayback: memory(net), clock: () => now)));
      await settle(tester);
      expect(find.text(Wayback.notAllowed), findsOneWidget);
      expect(find.text(Wayback.notice), findsNothing);
      expect(find.text('Reintentar'), findsNothing);
      expect(net.requested, isEmpty);
    });
  });
}
