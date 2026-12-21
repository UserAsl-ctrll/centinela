import 'dart:io';

import 'package:centinela/app/map/map_view.dart';
import 'package:centinela/app/map/world_map.dart';
import 'package:centinela/app/screens/intel_hub.dart';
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
    // El briefing y el centro de inteligencia van arriba: hay que bajar un poco.
    await tester.scrollUntilVisible(find.text('CERCA DE TI'), 200);
    expect(find.text('CERCA DE TI'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('LO QUE PASA'), 200);
    expect(find.text('Nuevo'), findsWidgets, reason: 'en Cerca de ti y en Lo que pasa');
    expect(find.text('LO NUEVO'), findsNothing, reason: 'lo nuevo y lo activo van en una sola lista');
    expect(find.text('No responde'), findsNothing, reason: 'las fuentes van en el centro de inteligencia');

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
    await tester.scrollUntilVisible(find.text('TE AFECTA (1)'), 200);
    expect(find.text('TE AFECTA (1)'), findsOneWidget);
    expect(find.text('Te afecta'), findsOneWidget, reason: 'la fila del aviso de tu zona');
    expect(find.textContaining('en tu zona'), findsOneWidget);
    expect(find.textContaining('desde el 19/12'), findsWidgets, reason: 'aviso previsto, aún no ha empezado');
    expect(find.text('Terremoto M2,7'), findsOneWidget);
    expect(find.text('Y 2 avisos más en los alrededores.'), findsOneWidget);
    await tester.ensureVisible(find.textContaining('en tu zona'));
    await tester.pumpAndSettle();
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

  testWidgets('arriba, lo que puede venir: señales cruzadas, conclusión y razonamiento', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final now = DateTime.utc(2026, 12, 17, 8);
    final bus = EventBus();
    final board = Blackboard(bus);
    addTearDown(board.dispose);
    WorldItem it(String id, String feed, String title, {Claim claim = Claim.fact}) => WorldItem(
      id: id,
      feed: feed,
      hazard: WorldHazard.unrest,
      level: WorldLevel.high,
      title: title,
      at: now.subtract(const Duration(hours: 3)),
      country: 'BY',
      claim: claim,
    );
    final evac = it('state:BY:od', 'state', 'EE. UU. evacúa a su personal de Bielorrusia');
    final air = it('easa:1', 'easa', 'Espacio aéreo de riesgo: Bielorrusia');
    final cyber = WorldItem(
      id: 'kev:week',
      feed: 'kev',
      hazard: WorldHazard.signal,
      level: WorldLevel.elevated,
      title: 'Más ciberataques de lo normal',
      at: now,
      claim: Claim.signal,
    );
    bus.publish(
      WorldSnapshot(
        source: 'osint',
        at: now,
        checkedAt: now,
        items: [evac, air, cyber],
        feeds: const [],
        index: 30,
        trend: WorldTrend.worse,
        hypotheses: [
          WorldHypothesisSet(
            country: 'BY',
            countryName: 'Bielorrusia',
            signals: const {SignalKind.evacuation, SignalKind.airspace},
            evidence: [evac, air],
            distanceKm: 2780,
            hypotheses: const [
              WorldHypothesis(
                id: 'escalation',
                title: 'Escalada armada o de seguridad en las próximas semanas',
                mechanism: 'Escalada: quien tiene información se protege antes de que pase.',
                likelihood: Likelihood.likely,
                missing: ['Más gobiernos evacuando a su personal.'],
              ),
              WorldHypothesis(
                id: 'routine',
                title: 'Precaución rutinaria o coincidencia',
                mechanism: 'Precaución.',
                likelihood: Likelihood.unlikely,
              ),
            ],
          ),
        ],
        family: const FamilyAlert(level: 1, reasons: ['Nada cerca.'], actions: ['Ten la mochila lista.']),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: WorldScreen(board: board, bus: bus, now: () => now)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('LO QUE PUEDE VENIR'), findsOneWidget);
    expect(find.text('Bielorrusia · a 2780 km de ti'), findsOneWidget);
    expect(find.text('Escalada armada o de seguridad en las próximas semanas'), findsOneWidget);
    expect(find.text('POR QUÉ: SE CRUZAN 2 SEÑALES'), findsOneWidget);
    expect(find.text('Probable'), findsOneWidget);
    expect(find.text('Más gobiernos evacuando a su personal.'), findsOneWidget);
    expect(find.text('Precaución rutinaria o coincidencia · improbable'), findsOneWidget);

    await tester.ensureVisible(find.text('Ver el razonamiento completo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver el razonamiento completo'));
    await tester.pumpAndSettle();
    expect(find.text('FALTA PARA CONFIRMARLO'), findsOneWidget);
    expect(find.textContaining('hechos y'), findsOneWidget);
    // La hoja es la última lista (va en una capa encima de la pantalla).
    final sheet = find.byType(ListView).last;
    await tester.dragUntilVisible(find.text('Yom Kipur (1973)'), sheet, const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(find.text('Yom Kipur (1973)'), findsOneWidget);
    await tester.dragUntilVisible(find.text('Las señales'.toUpperCase()), sheet, const Offset(0, -200));
    Navigator.of(tester.element(find.text('Las señales'.toUpperCase()))).pop();
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Más ciberataques de lo normal').first, 200);
    expect(find.text('SE VIGILA'), findsOneWidget);
  });

  testWidgets('qué significa para tu país, con el camino causal y sus fuentes; y los patrones de la máquina', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final now = DateTime.utc(2026, 12, 18, 9);
    final bus = EventBus();
    final board = Blackboard(bus);
    addTearDown(board.dispose);
    final chain = ImpactChain(
      origin: 'Crisis en Bielorrusia, a las puertas de la UE',
      steps: const [
        ImpactStep(label: 'Conflicto cerca de la UE'),
        ImpactStep(label: 'Alerta en la OTAN', why: 'La OTAN refuerza su flanco este.', lag: 'días'),
        ImpactStep(label: 'Seguridad', why: 'Más alerta en los países que acogen sus mandos.', lag: 'días'),
      ],
      strength: 0.3,
      sources: [SourceRef(name: 'Departamento de Estado de EE. UU.', url: 'https://travel.state.gov/x', at: now)],
    );
    bus.publish(
      WorldSnapshot(
        source: 'osint',
        at: now,
        checkedAt: now,
        items: const [],
        feeds: const [],
        index: 20,
        trend: WorldTrend.steady,
        home: (code: 'BE', name: 'Bélgica'),
        impacts: [
          HomeImpact(
            domain: ImpactDomain.security,
            score: 0.3,
            likelihood: Likelihood.evenChance,
            chains: [chain],
            exposure: 'Acoge la sede de la OTAN.',
            exposureSources: const [SourceRef(name: 'OTAN', url: 'https://www.nato.int')],
          ),
          const HomeImpact(domain: ImpactDomain.energy, score: 0, likelihood: Likelihood.veryUnlikely, chains: [], exposure: 'Importa todo su gas.'),
        ],
        discoveries: [
          DiscoveredLink(
            a: 'ioda:BY',
            b: 'kev:week',
            aLabel: 'Cortes de internet en Bielorrusia',
            bLabel: 'Ciberataques nuevos (7 días)',
            lagDays: 3,
            r: 0.52,
            n: 120,
            q: 0.004,
            discoveredAt: now.subtract(const Duration(days: 40)),
            status: PatternStatus.confirmed,
            explanation: 'Conflicto cerca de la UE → Oleada de ciberataques',
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        // El análisis de tu país está en el centro de inteligencia, no apilado en Mundo.
        home: IntelHubScreen(board: board, bus: bus, now: () => now),
      ),
    );
    await tester.pump();
    await tester.scrollUntilVisible(find.text('IMPACTO EN BÉLGICA'), 200);
    expect(find.text('IMPACTO EN BÉLGICA'), findsOneWidget);
    expect(find.text('Seguridad'), findsOneWidget);
    expect(find.text('Medio'), findsOneWidget);
    expect(find.textContaining('Por: Crisis en Bielorrusia'), findsOneWidget);
    expect(find.text('Energía y facturas'), findsNothing, reason: 'sin efecto: no se enseña');

    await tester.ensureVisible(find.text('Seguridad'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Seguridad'));
    await tester.pumpAndSettle();
    expect(find.text('Seguridad en Bélgica'), findsOneWidget);
    expect(find.text('POR QUÉ TE PUEDE AFECTAR'), findsOneWidget);
    expect(find.text('Alerta en la OTAN'), findsOneWidget);
    expect(find.text('Retraso típico: días'), findsNWidgets(2));
    expect(find.text('Departamento de Estado de EE. UU.'), findsOneWidget);
    Navigator.of(tester.element(find.text('Seguridad en Bélgica'))).pop();
    await tester.pumpAndSettle();

    final sentence = find.text(
      'Cuando cambia «Cortes de internet en Bielorrusia», «Ciberataques nuevos (7 días)» suele moverse en el mismo sentido 3 días después.',
    );
    await tester.scrollUntilVisible(sentence, 300);
    expect(find.text('PATRONES QUE HA VISTO LA MÁQUINA'), findsOneWidget);
    expect(find.text('Confirmado · fuerza 52 % · 120 días · explicado'), findsOneWidget);
  });
}
