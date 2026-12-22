import 'dart:io';

import 'package:centinela/app/map/map_view.dart';
import 'package:centinela/app/map/packs.dart';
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
  Future<(ModuleHost, List<AppEvent>)> pumpMap(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    WorldMapAsset.preload(WorldMap.parse(File('assets/map/world.cwm').readAsBytesSync()));
    final dir = Directory.systemTemp.createTempSync('guia');
    addTearDown(() => dir.deleteSync(recursive: true));
    final host = ModuleHost(modules: []);
    final sent = <AppEvent>[];
    final points = <Waypoint>[];
    host.bus.on<MarkWaypoint>().listen((m) {
      sent.add(m);
      points.add(
        Waypoint(id: m.id!, kind: m.kind, name: m.name!.isEmpty ? 'Punto' : m.name!, point: m.point!, at: now),
      );
      host.bus.publish(WaypointsChanged(source: 't', at: now, waypoints: List.of(points)));
    });
    host.bus.on<NavTargetChanged>().listen(sent.add);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: host.blackboard,
            builder: (_, _) => MapScreen(
              board: host.blackboard,
              bus: host.bus,
              packs: PackLibrary(directory: () async => dir),
              now: () => now,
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
}
