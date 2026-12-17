import 'dart:io';

import 'package:centinela/app/map/map_view.dart';
import 'package:centinela/app/map/world_map.dart';
import 'package:centinela/app/screens/world_screen.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() => WorldMapAsset.preload(WorldMap.parse(File('assets/map/world.cwm').readAsBytesSync())));

  testWidgets('sin datos explica qué hace; con datos, estado, novedades, cercanía y fuentes', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final now = DateTime.utc(2026, 12, 17, 8);
    final bus = EventBus();
    final board = Blackboard(bus);
    addTearDown(board.dispose);
    Widget app() => MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: ListenableBuilder(
          listenable: board,
          builder: (_, _) => WorldScreen(board: board, bus: bus, now: () => now),
        ),
      ),
    );
    await tester.pumpWidget(app());
    expect(find.text('Revisando las fuentes del mundo…'), findsOneWidget);

    bus.publish(
      WorldSnapshot(
        source: 'osint',
        at: now,
        checkedAt: now.subtract(const Duration(hours: 2)),
        fromCache: true,
        index: 45,
        trend: WorldTrend.worse,
        items: [
          WorldItem(
            id: 'gdacs:EQ:1',
            feed: 'gdacs',
            hazard: WorldHazard.earthquake,
            level: WorldLevel.critical,
            title: 'Terremoto · Italia',
            place: 'Italia',
            point: const GeoPoint(42.3, 13.4),
            distanceKm: 180,
            at: now.subtract(const Duration(minutes: 30)),
            change: WorldChange.fresh,
            detail: 'Alerta roja de la ONU.',
            url: 'https://www.gdacs.org/report.aspx?eventid=1',
          ),
          WorldItem(
            id: 'usgs:x',
            feed: 'usgs',
            hazard: WorldHazard.earthquake,
            level: WorldLevel.high,
            title: 'Terremoto M7,2',
            place: 'Chile',
            at: now.subtract(const Duration(hours: 5)),
          ),
        ],
        feeds: const [
          WorldFeedStatus(id: 'usgs', name: 'USGS · terremotos', ok: true, count: 9),
          WorldFeedStatus(id: 'gdelt', name: 'GDELT · prensa mundial', ok: false, error: 'No responde'),
        ],
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Tensión'), findsOneWidget); // 45 → banda
    expect(find.text('SIN CONEXIÓN'), findsOneWidget);
    expect(find.textContaining('2 sucesos graves activos (1 en rojo)'), findsOneWidget);
    expect(find.textContaining('Empeora'), findsOneWidget);
    expect(find.text('Cerca de ti: Terremoto · Italia a 180 km'), findsOneWidget);
    expect(find.text('CERCA DE TI'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('LO NUEVO'), 200);
    expect(find.text('Nuevo'), findsWidgets, reason: 'en Cerca de ti y en Lo nuevo');

    await tester.scrollUntilVisible(find.text('No responde'), 200);
    expect(find.text('9'), findsOneWidget);

    // La ficha de un suceso enseña el detalle y el enlace para comprobarlo.
    await tester.scrollUntilVisible(find.text('Terremoto · Italia').last, -200);
    await tester.tap(find.text('Terremoto · Italia').last);
    await tester.pumpAndSettle();
    expect(find.text('Alerta roja de la ONU.'), findsOneWidget);
    expect(find.text('NIVEL CRÍTICO'), findsOneWidget);
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      'https://www.gdacs.org/report.aspx?eventid=1',
    );

    // Actualizar publica la orden.
    Navigator.of(tester.element(find.text('Alerta roja de la ONU.'))).pop();
    await tester.pumpAndSettle();
    final asked = <WorldRefresh>[];
    bus.on<WorldRefresh>().listen(asked.add);
    await tester.scrollUntilVisible(find.byTooltip('Actualizar'), -400);
    // Hasta arriba del todo: a medio desplazar, el botón puede quedar tapado.
    await tester.fling(find.byType(Scrollable).first, const Offset(0, 2000), 3000);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Actualizar'));
    await tester.pump();
    expect(asked, hasLength(1));
  });
  testWidgets('Cerca de ti: lo que te afecta arriba, las zonas vecinas resumidas, y sin GPS lo pide', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final now = DateTime.utc(2026, 12, 17, 8);
    final bus = EventBus();
    final board = Blackboard(bus);
    addTearDown(board.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: board,
            builder: (_, _) => WorldScreen(board: board, bus: bus, now: () => now),
          ),
        ),
      ),
    );

    WorldItem cap(String id, String zone, double km, {WorldLevel level = WorldLevel.elevated}) => WorldItem(
      id: id,
      feed: 'cap',
      hazard: WorldHazard.wind,
      level: level,
      title: 'Aviso de vientos de nivel amarillo',
      place: zone,
      point: const GeoPoint(40.4, -3.7),
      distanceKm: km,
      at: now.add(const Duration(days: 2)),
      detail: 'Rachas máximas: 70 km/h.',
    );
    bus.publish(
      WorldSnapshot(
        source: 'osint',
        at: now,
        checkedAt: now,
        index: 20,
        trend: WorldTrend.steady,
        here: const GeoPoint(40.42, -3.70),
        items: [
          cap('cap:1', 'Metropolitana y Henares', 0),
          for (var n = 2; n <= 6; n++) cap('cap:$n', 'Zona vecina $n', 10.0 + n),
          WorldItem(
            id: 'emsc:q',
            feed: 'emsc',
            hazard: WorldHazard.earthquake,
            level: WorldLevel.low,
            title: 'Terremoto M2,7',
            place: 'Southern Spain',
            point: const GeoPoint(37.2, -3.6),
            distanceKm: 210,
            at: now.subtract(const Duration(hours: 3)),
          ),
        ],
        feeds: const [WorldFeedStatus(id: 'cap', name: 'Avisos oficiales de tu zona', ok: true, count: 6)],
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Te afecta: Aviso de vientos de nivel amarillo'), findsOneWidget);
    expect(find.text('TE AFECTA (1)'), findsOneWidget);
    expect(find.text('Te afecta'), findsOneWidget, reason: 'la fila del aviso de tu zona');
    expect(find.textContaining('en tu zona'), findsOneWidget);
    expect(find.textContaining('desde el 19/12'), findsWidgets, reason: 'aviso previsto, aún no ha empezado');
    expect(find.text('Terremoto M2,7'), findsOneWidget);
    expect(find.text('Y 2 avisos más en los alrededores.'), findsOneWidget);
    await tester.tap(find.textContaining('en tu zona'));
    await tester.pumpAndSettle();
    expect(find.text('TE AFECTA'), findsOneWidget);
    expect(find.textContaining('estás dentro de la zona del aviso'), findsOneWidget);
    expect(find.textContaining('KDE'), findsOneWidget);
    Navigator.of(tester.element(find.text('Rachas máximas: 70 km/h.'))).pop();
    await tester.pumpAndSettle();

    // Sin posición: lo pide en vez de decir que todo está bien.
    bus.publish(
      WorldSnapshot(
        source: 'osint',
        at: now,
        checkedAt: now,
        index: 0,
        trend: WorldTrend.steady,
        items: const [],
        feeds: const [],
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Activa la ubicación'), findsOneWidget);
  });
}
