import 'dart:io';
import 'dart:typed_data';

import 'dart:convert';

import 'package:centinela/app/map/catalog.dart';
import 'package:centinela/app/map/map_view.dart';
import 'package:centinela/app/map/offline_areas.dart';
import 'package:centinela/app/map/packs.dart';
import 'package:centinela/app/map/tile_cache.dart';
import 'package:centinela/app/map/world_map.dart';
import 'package:centinela/app/screens/map_screen.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Paquete real generado con tool/trailpack (Cabo de Gata, Almería).
final fixture = File('test/fixtures/cabo_de_gata.cwp').readAsBytesSync();

/// Catálogo como el que publica tool/trailpack/build_catalog.py.
final catalogJson = Uint8List.fromList(
  utf8.encode(
    jsonEncode({
      'version': 1,
      'packs': [
        {
          'id': 'cabo_de_gata',
          'name': 'Cabo de Gata',
          'bbox': [-2.35, 36.7, -1.95, 36.95],
          'date': '2026-12-17',
          'bytes': 427845,
          'url': 'packs/cabo_de_gata.cwp',
        },
        {
          'id': 'sierra',
          'name': 'Sierra de Guadarrama',
          'bbox': [-4.25, 40.65, -3.65, 41.05],
          'date': '2026-12-17',
          'bytes': 1851004,
          'url': 'packs/sierra.cwp',
        },
        {'id': 'roto', 'name': 'Sin bbox'}, // incompleta: se ignora
        {'id': 'http', 'name': 'Inseguro', 'bbox': [0, 0, 1, 1], 'bytes': 1, 'url': 'http://x.org/a.cwp'},
      ],
    }),
  ),
);

void main() {
  group('Formato CWP1', () {
    test('lee la cabecera y las capas de monte', () {
      final map = WorldMap.parse(fixture)..checkAll();
      final info = map.info!;
      expect(info.name, 'Cabo de Gata');
      expect(info.covers(const GeoPoint(36.77, -2.10)), isTrue);
      expect(info.covers(const GeoPoint(40.4, -3.7)), isFalse);
      expect(info.source, contains('OpenStreetMap'));

      // Senderos y pistas solo en el nivel de detalle; carreteras desde zoom 10.
      expect(map.tilesetFor(MapKind.path, 12), isNull);
      expect(map.tilesetFor(MapKind.path, 14)!.tileZ, 13);
      expect(map.tilesetFor(MapKind.road, 10)!.tileZ, 10);
      expect(map.tilesetFor(MapKind.road, 15)!.tileZ, 13);

      var paths = 0, tracks = 0;
      final detail = map.tilesetFor(MapKind.path, 14)!;
      final n = detail.tilesPerSide;
      for (var x = 0; x < n; x++) {
        // Solo las columnas de la zona (evita recorrer 8192²).
        if ((x + 0.5) / n * 360 - 180 < -2.4 || (x + 0.5) / n * 360 - 180 > -1.9) continue;
        for (var y = 0; y < n; y++) {
          final t = detail.tile(x, y);
          if (t == null) continue;
          paths += t.parts[MapKind.path]?.length ?? 0;
          tracks += t.parts[MapKind.track]?.length ?? 0;
        }
      }
      expect(paths, greaterThan(300));
      expect(tracks, greaterThan(800));

      final points = map.tilesetFor(MapKind.peak, 12)!;
      final peaks = [
        for (final key in [for (var x = 0; x < 1024; x++) x])
          for (var y = 0; y < 1024; y++) ...?points.tile(key, y)?.places.where((p) => p.kind == MapKind.peak),
      ];
      expect(peaks.length, greaterThan(300));
      expect(peaks.any((p) => p.name.contains(' m')), isTrue, reason: 'cumbres con altitud');
    });

    test('rechaza archivos cortados o que no son paquetes', () {
      expect(() => WorldMap.parse(Uint8List.fromList([1, 2, 3])), throwsFormatException);
      expect(() => WorldMap.parse(Uint8List.fromList('HOLA mundo'.codeUnits)), throwsFormatException);
      final cut = Uint8List.sublistView(fixture, 0, fixture.length ~/ 2);
      expect(() => WorldMap.parse(cut)..checkAll(), throwsFormatException);
      // Bytes cambiados en mitad de las teselas: falla al comprobar, no al pintar.
      final broken = Uint8List.fromList(fixture);
      for (var i = 2000; i < broken.length; i += 97) {
        broken[i] = 0xFF;
      }
      expect(() => WorldMap.parse(broken)..checkAll(), throwsA(anything));
    });
  });

  group('Catálogo', () {
    test('lee el catálogo, resuelve enlaces y descarta lo incompleto o inseguro', () {
      final c = PackCatalog.parse(catalogJson, PackCatalog.defaultUrl);
      expect(c.entries.map((e) => e.id), ['cabo_de_gata', 'sierra']);
      expect(c.entries.first.url.toString(), 'https://centinela-mapas.omkdevelopers.workers.dev/packs/cabo_de_gata.cwp');
      // Desde Madrid: primero la sierra (más cerca); estando en Cabo de Gata, esa primero.
      expect(c.sortedFor(const GeoPoint(40.42, -3.70)).first.id, 'sierra');
      expect(c.sortedFor(const GeoPoint(36.79, -2.09)).first.id, 'cabo_de_gata');
      expect(() => PackCatalog.parse(Uint8List.fromList(utf8.encode('<html>')), PackCatalog.defaultUrl),
          throwsFormatException);
    });
  });

  group('PackLibrary', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('packs'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('instala, sobrevive a reiniciar y borra', () async {
      final lib = PackLibrary(directory: () async => dir);
      await lib.load();
      expect(lib.packs, isEmpty);
      final p = await lib.install(fixture);
      expect(p.info.name, 'Cabo de Gata');
      expect(File('${dir.path}/cabo_de_gata.cwp').existsSync(), isTrue);
      await lib.install(fixture); // mismo nombre: sustituye
      expect(lib.packs.length, 1);
      expect(lib.covering(const GeoPoint(36.77, -2.10)).single.info.name, 'Cabo de Gata');

      final again = PackLibrary(directory: () async => dir);
      await again.load();
      expect(again.packs.single.bytes, fixture.length);
      await again.remove(again.packs.single);
      expect(again.packs, isEmpty);
      expect(dir.listSync(), isEmpty);
    });

    test('no instala el mapa del mundo ni archivos dañados', () async {
      final lib = PackLibrary(directory: () async => dir);
      final world = File('assets/map/world.cwm').readAsBytesSync();
      await expectLater(lib.install(world), throwsA(isA<FormatException>()));
      await expectLater(lib.install(Uint8List.sublistView(fixture, 0, 900)), throwsA(isA<FormatException>()));
      expect(dir.listSync(), isEmpty);
    });

    test('ignora un archivo dañado al arrancar', () async {
      File('${dir.path}/roto.cwp').writeAsBytesSync([1, 2, 3, 4, 5, 6]);
      File('${dir.path}/bueno.cwp').writeAsBytesSync(fixture);
      final lib = PackLibrary(directory: () async => dir);
      await lib.load();
      expect(lib.packs.single.info.name, 'Cabo de Gata');
    });

    test('solo descarga por https', () async {
      await expectLater(PackLibrary.download(Uri.parse('http://ejemplo.org/a.cwp')), throwsFormatException);
    });
  });

  testWidgets('el mapa importa, usa, borra y descarga paquetes', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    WorldMapAsset.preload(WorldMap.parse(File('assets/map/world.cwm').readAsBytesSync()));
    final dir = Directory.systemTemp.createTempSync('packs');
    addTearDown(() => dir.deleteSync(recursive: true));
    final lib = PackLibrary(directory: () async => dir);
    final host = ModuleHost(modules: []);
    final downloads = <Uri>[];

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: host.blackboard,
            builder: (_, _) => MapScreen(
              board: host.blackboard,
              bus: host.bus,
              packs: lib,
              // Sin red ni disco: el topográfico no llega y se ve el mapa propio.
              areas: OfflineAreas(dir: () async => null),
              tiles: TileCache(dir: () async => null, fetch: (url) async => throw const TileError('sin red')),
              pick: () async => fixture,
              download: (url, progress) async {
                downloads.add(url);
                if (url.path.endsWith('catalogo.json')) return catalogJson;
                progress(fixture.length ~/ 2, fixture.length);
                return fixture;
              },
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(lib.load);
    host.bus.publish(LocationFix(source: 't', at: DateTime.now(), point: const GeoPoint(36.79, -2.09), accuracyM: 5));
    await tester.pump();
    await tester.pump();
    expect(find.text('Mapa: MTN © IGN · © OpenStreetMap · Natural Earth'), findsOneWidget);

    // La instalación usa un isolate y el disco (tiempo real); cada paso que
    // sigue a eso corre en la zona del test, que avanza con pump().
    Future<void> settleIo(bool Function() done) async {
      for (var i = 0; i < 300 && !done(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pump();
      await tester.pumpAndSettle();
    }

    Future<void> openPacks() async {
      await tester.tap(find.byTooltip('Capas'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Paquetes de zona'), 200, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text('Paquetes de zona'));
      await tester.pumpAndSettle();
    }

    // Sin paquetes, lo explica; importa desde archivo.
    await openPacks();
    expect(find.textContaining('Aún no tienes ninguno'), findsOneWidget);
    await tester.tap(find.text('Importar archivo'));
    await settleIo(() => lib.packs.isNotEmpty);
    expect(find.textContaining('Instalado: Cabo de Gata'), findsOneWidget);
    expect(find.text('Estás aquí'), findsOneWidget);

    // Tocar la zona cierra la hoja y la muestra; aparece la atribución de OSM.
    await tester.tap(find.text('Cabo de Gata'));
    await tester.pumpAndSettle();
    expect(find.text('Mapa: MTN © IGN · © OpenStreetMap · Natural Earth · Copernicus'), findsOneWidget);

    // Borrar.
    await openPacks();
    await tester.tap(find.byTooltip('Borrar Cabo de Gata'));
    await settleIo(() => dir.listSync().isEmpty);
    expect(lib.packs, isEmpty);
    expect(find.textContaining('Aún no tienes ninguno'), findsOneWidget);

    // Descargar con un enlace: primero uno mal escrito, luego bien.
    await tester.tap(find.text('Con un enlace'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'esto no es un enlace');
    await tester.tap(find.text('Descargar'));
    await tester.pumpAndSettle();
    expect(find.text('Ese enlace no parece válido.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'https://ejemplo.org/cabo_de_gata.cwp');
    await tester.tap(find.text('Descargar'));
    await settleIo(() => lib.packs.isNotEmpty);
    expect(downloads.single.host, 'ejemplo.org');
    expect(find.textContaining('Instalado: Cabo de Gata'), findsOneWidget);

    // Catálogo de Cloudflare: lo instalado se marca; lo demás, un toque.
    await tester.ensureVisible(find.text('Mapas disponibles para descargar'));
    await tester.tap(find.text('Mapas disponibles para descargar'));
    await tester.pumpAndSettle();
    expect(downloads.last, PackCatalog.defaultUrl);
    expect(find.text('Sierra de Guadarrama'), findsOneWidget);
    expect(find.text('Instalado'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Descargar Sierra de Guadarrama'));
    await tester.tap(find.byTooltip('Descargar Sierra de Guadarrama'));
    await settleIo(() => find.textContaining('Instalado: ').evaluate().isNotEmpty);
    expect(downloads.last.toString(), 'https://centinela-mapas.omkdevelopers.workers.dev/packs/sierra.cwp');
  });
}
