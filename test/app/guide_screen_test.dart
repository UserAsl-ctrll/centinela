import 'dart:convert';
import 'dart:typed_data';

import 'package:centinela/app/screens/guide_screen.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/geo.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/way_back.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final now = DateTime(2026, 12, 22, 12);
  const me = GeoPoint(36.79, -2.09);

  /// El test hace de módulo de navegación: guarda los sitios que se marcan y los
  /// vuelve a publicar.
  Future<(ModuleHost, List<AppEvent>)> pump(
    WidgetTester tester, {
    Size size = const Size(390, 2400),
    double textScale = 1,
    Uint8List? importFile,
    List<(String, String)>? saved,
  }) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final host = ModuleHost(modules: []);
    final sent = <AppEvent>[];
    final points = <Waypoint>[];
    host.bus.on<MarkWaypoint>().listen((m) {
      sent.add(m);
      points.add(
        Waypoint(id: m.id ?? 'p${points.length}', kind: m.kind, name: m.name!.isEmpty ? 'Punto' : m.name!, point: m.point!, at: now),
      );
      host.bus.publish(WaypointsChanged(source: 't', at: now, waypoints: List.of(points)));
    });
    host.bus.on<NavTargetChanged>().listen(sent.add);
    host.bus.on<ClearTrack>().listen(sent.add);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: GuideScreen(
            board: host.blackboard,
            bus: host.bus,
            now: () => now,
            pickPoints: () async => importFile,
            savePoints: (name, bytes, mime) async {
              saved?.add((name, utf8.decode(bytes)));
              return true;
            },
          ),
        ),
      ),
    );
    host.bus.publish(LocationFix(source: 't', at: now, point: me, accuracyM: 5));
    await tester.pumpAndSettle();
    return (host, sent);
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.pumpAndSettle();
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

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
        home: Scaffold(body: GuideScreen(board: host.blackboard, bus: host.bus, now: () => now)),
      ),
    );
    await tester.pump();
    expect(find.text('Fuente'), findsWidgets);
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

  testWidgets('guardar un sitio: donde estás o unas coordenadas, e ir', (tester) async {
    final (host, sent) = await pump(tester);
    expect(find.text('Brújula'), findsOneWidget);
    await tapText(tester, 'Guardar un sitio');
    await tester.enterText(find.byKey(const Key('sitio-coordenadas')), 'no es una posición');
    await tapText(tester, 'Guardar');
    expect(find.textContaining('No entiendo esas coordenadas'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('sitio-coordenadas')), '30S 578189 4074409');
    await tester.enterText(find.byKey(const Key('sitio-nombre')), 'Cortijo');
    await tapText(tester, 'Guardar e ir');
    final mark = sent.whereType<MarkWaypoint>().single;
    expect(mark.point!.lat, closeTo(36.8123, 0.001));
    expect(sent.whereType<NavTargetChanged>().single.waypointId, mark.id);
    expect(navTarget(host.blackboard)!.name, 'Cortijo');

    await tapText(tester, 'Guardar un sitio');
    await tapText(tester, 'Guardar');
    expect(sent.whereType<MarkWaypoint>().last.point, me, reason: 'sin coordenadas, donde estás');
  });

  testWidgets('volver por donde viniste, sin mapa', (tester) async {
    final (host, sent) = await pump(tester);
    expect(find.textContaining('Aún no hay camino grabado'), findsOneWidget);
    // Se anduvo hacia el sur: la vuelta es hacia el norte.
    final track = [for (var i = 0; i <= 20; i++) GeoPoint(me.lat + 0.004 - i * 0.0002, me.lon)];
    host.bus
      ..publish(TrackChanged(source: 't', at: now, points: track, lengthM: 445))
      ..publish(HeadingChanged(source: 't', at: now, deg: 180, declinationDeg: 0, trueNorth: true));
    await tester.pumpAndSettle();
    await tapText(tester, 'Volver por donde vine');
    expect(find.text('Volver por donde viniste'), findsOneWidget);
    expect(find.text('Date la vuelta'), findsOneWidget);
    expect(find.textContaining('Rumbo 0° (N)'), findsOneWidget);
    await tapText(tester, 'Dejar de guiar');
    expect(find.text('Brújula'), findsOneWidget);
    // Borrar el camino pide permiso: no se puede deshacer.
    await tapText(tester, 'Empezar un camino nuevo');
    expect(sent.whereType<ClearTrack>(), isEmpty);
    await tapText(tester, 'Borrar y empezar');
    expect(sent.whereType<ClearTrack>(), hasLength(1));
  });

  test('deshacer el camino: apunta por delante, avisa si te sales y sabe cuándo has llegado', () {
    final track = [for (var i = 0; i <= 50; i++) GeoPoint(me.lat, me.lon + i * 0.0002)]; // unos 890 m al este
    final end = WayBack.next(track, track.last)!;
    expect(end.arrived, isFalse);
    expect(end.off, isFalse);
    expect(end.leftM, closeTo(890, 10));
    expect(Geo.distanceM(track.last, end.next), greaterThanOrEqualTo(WayBack.aheadM));
    expect(Geo.compass(Geo.bearingDeg(track.last, end.next)), 'O');

    final lost = WayBack.next(track, GeoPoint(me.lat + 0.002, track[25].lon))!;
    expect(lost.off, isTrue);
    expect(lost.next, track[25], reason: 'primero, volver al camino');
    expect(WayBack.next(track, track.first)!.arrived, isTrue);
    expect(WayBack.next(const [me], me), isNull);
  });

  testWidgets('importa un GPX de otra app y exporta GPX y KML', (tester) async {
    const gpx = '''<?xml version="1.0"?><gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1">
<wpt lat="36.80" lon="-2.10"><name>Fuente del cerro</name></wpt>
<wpt lat="36.81" lon="-2.11"><name>Cueva</name><sym>Shelter</sym></wpt></gpx>''';
    final saved = <(String, String)>[];
    final (_, sent) = await pump(tester, importFile: Uint8List.fromList(utf8.encode(gpx)), saved: saved);
    await tapText(tester, 'Importar GPX, KML o GeoJSON');
    final marks = sent.whereType<MarkWaypoint>().toList();
    expect(marks.map((m) => m.name), ['Fuente del cerro', 'Cueva']);
    expect(marks.map((m) => m.kind), [WaypointKind.water, WaypointKind.shelter]);
    expect(find.text('Importados 2 puntos.'), findsOneWidget);
    await tapText(tester, 'Exportar GPX');
    await tapText(tester, 'Exportar KML');
    expect(saved.map((f) => f.$1), ['centinela_20261222.gpx', 'centinela_20261222.kml']);
    expect(saved[0].$2, contains('<name>Fuente del cerro</name>'));
    expect(saved[1].$2, contains('<coordinates>-2.1100000,36.8100000,0</coordinates>'));
  });

  testWidgets('a 360×640 con texto ×1,5, sin desbordes', (tester) async {
    final (host, _) = await pump(tester, size: const Size(360, 640), textScale: 1.5);
    host.bus.publish(TrackChanged(source: 't', at: now, points: const [me, GeoPoint(36.80, -2.09)], lengthM: 1100));
    host.bus.publish(
      WaypointsChanged(
        source: 't',
        at: now,
        waypoints: [Waypoint(id: 'a', kind: WaypointKind.water, name: 'Fuente del cerro', point: const GeoPoint(36.8, -2.0), at: now)],
      ),
    );
    await tester.pumpAndSettle();
    for (var i = 0; i < 12; i++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -300));
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
  });
}
