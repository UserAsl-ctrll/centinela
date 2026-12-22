import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:centinela/app/map/map_view.dart';
import 'package:centinela/app/map/offline_areas.dart';
import 'package:centinela/app/map/packs.dart';
import 'package:centinela/app/map/relief.dart';
import 'package:centinela/app/map/tile_cache.dart';
import 'package:centinela/app/map/world_map.dart';
import 'package:centinela/app/screens/map_guide.dart';
import 'package:centinela/app/screens/map_screen.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final now = DateTime(2026, 12, 22, 12);
  const me = GeoPoint(36.79, -2.09);

  /// Mapa con un host sin módulos: el test hace de módulo de navegación
  /// (guarda los puntos que se marcan y los vuelve a publicar).
  Future<(ModuleHost, List<AppEvent>)> pumpMap(
    WidgetTester tester, {
    bool pack = false,
    Uint8List? importFile,
    List<(String, String)>? saved,
    OfflineAreas? areas,
  }) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    WorldMapAsset.preload(WorldMap.parse(File('assets/map/world.cwm').readAsBytesSync()));
    final dir = Directory.systemTemp.createTempSync('guia');
    addTearDown(() => dir.deleteSync(recursive: true));
    if (pack) File('test/fixtures/cabo_de_gata.cwp').copySync('${dir.path}/cabo_de_gata.cwp');
    final packs = PackLibrary(directory: () async => dir);
    final host = ModuleHost(modules: []);
    final sent = <AppEvent>[];
    final points = <Waypoint>[];
    host.bus.on<MarkWaypoint>().listen((m) {
      sent.add(m);
      points.add(
        Waypoint(
          id: m.id ?? 'p${points.length}',
          kind: m.kind,
          name: m.name!.isEmpty ? 'Punto' : m.name!,
          point: m.point!,
          at: now,
        ),
      );
      host.bus.publish(WaypointsChanged(source: 't', at: now, waypoints: List.of(points)));
    });
    host.bus.on<NavTargetChanged>().listen(sent.add);
    await tester.runAsync(() async {
      await packs.load();
      // Paquetes y relieve, antes de pintar y fuera del reloj falso del test.
      for (final m in packs.maps) {
        if (m.terrain case final g?) await ReliefImage.obtain(g, dark: false);
      }
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: host.blackboard,
            builder: (_, _) => MapScreen(
              board: host.blackboard,
              bus: host.bus,
              packs: packs,
              now: () => now,
              // Sin red ni disco salvo que el test ponga los suyos.
              areas: areas ?? OfflineAreas(dir: () async => null),
              tiles: TileCache(dir: () async => null, fetch: (url) async => throw const TileError('sin red')),
              pickPoints: () async => importFile,
              savePoints: (name, bytes, mime) async {
                saved?.add((name, utf8.decode(bytes)));
                return true;
              },
            ),
          ),
        ),
      ),
    );
    host.bus.publish(LocationFix(source: 't', at: now, point: me, accuracyM: 5));
    await tester.pump();
    await tester.pump();
    return (host, sent);
  }

  testWidgets('pulsación larga: marca el sitio exacto, con coordenadas, y guía hacia él', (tester) async {
    final (host, sent) = await pumpMap(tester);
    // Sin tocar el mapa sigue tu posición: el centro de la pantalla eres tú.
    await tester.longPressAt(const Offset(195 + 60, 422));
    await tester.pumpAndSettle();
    expect(find.text('Marcar este sitio'), findsOneWidget);
    expect(find.text('UTM'), findsOneWidget);
    expect(find.textContaining('al E ('), findsOneWidget); // a la derecha de ti = al este

    await tester.tap(find.text('Marcar e ir'));
    await tester.pumpAndSettle();
    final mark = sent.whereType<MarkWaypoint>().single;
    expect(mark.point!.lat, closeTo(me.lat, 0.001));
    expect(mark.point!.lon, greaterThan(me.lon));
    expect(sent.whereType<NavTargetChanged>().single.waypointId, mark.id);
    expect(find.text('Hacia Punto'), findsOneWidget);
    expect(navTarget(host.blackboard)!.id, mark.id);
  });

  testWidgets('avisos del vigía en el mapa: ficha con fuente, aviso si el sitio sale del texto, marcar', (
    tester,
  ) async {
    final (host, sent) = await pumpMap(tester);
    host.bus.publish(
      WorldSnapshot(
        source: 'osint',
        at: now,
        index: 10,
        trend: WorldTrend.steady,
        checkedAt: now,
        feeds: const [WorldFeedStatus(id: 'firms', name: 'NASA FIRMS · fuegos cerca', ok: true)],
        items: [
          WorldItem(
            id: 'firms:1',
            feed: 'firms',
            hazard: WorldHazard.wildfire,
            level: WorldLevel.high,
            title: 'Fuego activo visto por satélite',
            at: now.subtract(const Duration(hours: 2)),
            point: const GeoPoint(36.792, -2.086),
          ),
          WorldItem(
            id: 'cap:1',
            feed: 'firms',
            hazard: WorldHazard.other,
            level: WorldLevel.elevated,
            title: 'Corte de carretera',
            detail: 'Cortada la pista en 36.7885, -2.0935.',
            at: now.subtract(const Duration(hours: 1)),
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byTooltip('Fuego activo visto por satélite'), findsOneWidget);
    expect(find.byTooltip('Corte de carretera'), findsOneWidget);

    await tester.tap(find.byTooltip('Corte de carretera'));
    await tester.pumpAndSettle();
    expect(find.textContaining('NASA FIRMS · fuegos cerca · hace 1 h'), findsOneWidget);
    expect(find.textContaining('Sitio sacado del texto («36.7885, -2.0935»)'), findsOneWidget);
    expect(find.text('¿Ha cambiado aquí?'), findsOneWidget);
    await tester.tap(find.text('Marcar'));
    await tester.pumpAndSettle();
    final mark = sent.whereType<MarkWaypoint>().single;
    expect(mark.kind, WaypointKind.danger);
    expect(mark.point!.lat, closeTo(36.7885, 1e-9));

    // Se pueden quitar desde Capas.
    await tester.tap(find.byTooltip('Capas'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 con sitio'), findsOneWidget);
    await tester.tap(find.text('Avisos del vigía'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(195, 40));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Fuego activo visto por satélite'), findsNothing);
  });

  testWidgets('Mis puntos: escribir coordenadas UTM lleva a ese sitio', (tester) async {
    await pumpMap(tester);
    await tester.tap(find.byTooltip('Mis puntos'));
    await tester.pumpAndSettle();
    expect(find.text('Aún no has marcado ningún punto.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'no es una posición');
    await tester.tap(find.text('Buscar'));
    await tester.pump();
    expect(find.textContaining('No entiendo esas coordenadas'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '30S 578189 4074409');
    await tester.tap(find.text('Buscar'));
    await tester.pumpAndSettle();
    expect(find.text('Marcar este sitio'), findsOneWidget);
    expect(find.text('36.81230, -2.12340'), findsOneWidget);
  });

  testWidgets('la brújula guía: gira, de frente y has llegado', (tester) async {
    final host = ModuleHost(modules: []);
    const east = GeoPoint(36.79, -2.07); // ~1,8 km al este
    host.bus
      ..publish(LocationFix(source: 't', at: now, point: me, accuracyM: 5))
      ..publish(
        WaypointsChanged(
          source: 't',
          at: now,
          waypoints: [Waypoint(id: 'a', kind: WaypointKind.water, name: 'Fuente', point: east, at: now)],
        ),
      )
      ..publish(NavTargetChanged(source: 't', at: now, waypointId: 'a'))
      ..publish(HeadingChanged(source: 't', at: now, deg: 0, declinationDeg: 0, trueNorth: true));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: host.blackboard,
            builder: (_, _) => GuideScreen(board: host.blackboard, bus: host.bus, now: () => now),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Fuente'), findsOneWidget);
    expect(find.text('Gira 90° a la derecha'), findsOneWidget);
    expect(find.textContaining('Rumbo 90° (E)'), findsOneWidget);

    host.bus.publish(HeadingChanged(source: 't', at: now, deg: 88, declinationDeg: 0, trueNorth: true));
    await tester.pump();
    await tester.pump();
    expect(find.text('De frente: sigue recto'), findsOneWidget);

    host.bus.publish(LocationFix(source: 't', at: now, point: east, accuracyM: 5));
    await tester.pump();
    await tester.pump();
    expect(find.text('Estás en el punto'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Dejar de guiar'), 200);
    await tester.tap(find.text('Dejar de guiar'));
    await tester.pump();
    await tester.pump();
    expect(host.blackboard.latest<NavTargetChanged>()!.waypointId, isNull);
  });

  testWidgets('con el paquete de zona: altitud, desnivel, si se ve y MGRS', (tester) async {
    await pumpMap(tester, pack: true);
    await tester.longPressAt(const Offset(195 + 120, 300));
    await tester.pumpAndSettle();
    expect(find.text('MGRS'), findsOneWidget);
    expect(find.textContaining('30S WF '), findsOneWidget);
    expect(find.textContaining(RegExp(r'^De \d+ m a \d+ m · sube \d+ m, baja \d+ m$')), findsOneWidget);
    expect(find.textContaining(RegExp(r'^(Se ve desde aquí|No se ve: lo tapa el terreno)')), findsOneWidget);
  });

  testWidgets('Mis puntos: importa un GPX de otra app y exporta GPX y KML', (tester) async {
    const gpx = '''<?xml version="1.0"?><gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1">
<wpt lat="36.80" lon="-2.10"><name>Fuente del cerro</name></wpt>
<wpt lat="36.81" lon="-2.11"><name>Cueva</name><sym>Shelter</sym></wpt></gpx>''';
    final saved = <(String, String)>[];
    final (_, sent) = await pumpMap(tester, importFile: Uint8List.fromList(utf8.encode(gpx)), saved: saved);
    await tester.tap(find.byTooltip('Mis puntos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Importar GPX, KML o GeoJSON'));
    await tester.pumpAndSettle();
    final marks = sent.whereType<MarkWaypoint>().toList();
    expect(marks.map((m) => m.name), ['Fuente del cerro', 'Cueva']);
    expect(marks.map((m) => m.kind), [WaypointKind.water, WaypointKind.shelter]);
    expect(find.text('Importados 2 puntos.'), findsOneWidget);

    for (final format in ['GPX', 'KML']) {
      await tester.tap(find.byTooltip('Mis puntos'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Exportar $format'));
      await tester.pumpAndSettle();
    }
    expect(saved.map((f) => f.$1), ['centinela_20261222.gpx', 'centinela_20261222.kml']);
    expect(saved[0].$2, contains('<name>Fuente del cerro</name>'));
    expect(saved[1].$2, contains('<coordinates>-2.1100000,36.8100000,0</coordinates>'));
  });

  testWidgets('capas: satélite, cuadrícula militar y descargar la zona para usarla sin conexión', (tester) async {
    final dir = Directory.systemTemp.createTempSync('zonas');
    addTearDown(() => dir.deleteSync(recursive: true));
    final asked = <String>[];
    final areas = OfflineAreas(
      dir: () async => dir,
      fetch: (url) async {
        asked.add(url);
        // El mapa mundial es vectorial (protobuf); el topográfico, JPEG.
        if (url.contains('openfreemap')) return Uint8List.fromList([0x1A, 0x00]);
        return Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
      },
    );
    await pumpMap(tester, areas: areas);
    expect(find.text('Mapa: MTN © IGN · © OpenStreetMap · Natural Earth'), findsOneWidget);
    // En España y sin nada guardado aquí, lo ofrece.
    expect(find.text('Descargar esta zona'), findsOneWidget);

    await tester.tap(find.byTooltip('Capas'));
    await tester.pumpAndSettle();
    expect(find.text('Tipo de mapa'), findsOneWidget);
    await tester.tap(find.text('Satélite'));
    await tester.tap(find.text('Cuadrícula militar (MGRS)'));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile).first).value, isTrue);
    await tester.tapAt(const Offset(195, 40)); // cerrar la hoja
    await tester.pumpAndSettle();
    expect(find.text('Mapa: PNOA © IGN · © OpenStreetMap · Natural Earth'), findsOneWidget);

    // Descargar: el mapa mundial y el topográfico, sin satélite.
    await tester.tap(find.text('Descargar esta zona'));
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^Lo que ves en pantalla: [\d,]+ km × [\d,]+ km\.$')), findsOneWidget);
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^Ocupará unos \d+ (KB|MB) \(\d+ teselas\)\.$')), findsOneWidget);
    await tester.tap(find.text('Descargar'));
    for (var i = 0; i < 200 && find.text('Listo').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('«Zona 1» guardada'), findsOneWidget);
    expect(asked, isNotEmpty);
    expect(asked.every((u) => u.contains('mapa-raster?layer=MTN') || u.contains('tiles.openfreemap.org')), isTrue);
    expect(areas.areas.single.layers.keys, ['osm', 'ign-mtn']);
    await tester.tap(find.text('Listo'));
    await tester.pumpAndSettle();
    // Ya está guardada: deja de ofrecerla.
    expect(find.text('Descargar esta zona'), findsNothing);
  });
}
