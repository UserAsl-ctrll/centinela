import 'package:centinela/app/advice_done.dart';
import 'package:centinela/app/home_slots.dart';
import 'package:centinela/app/screens/analysis_cards.dart';
import 'package:centinela/app/screens/forecasts_screen.dart';
import 'package:centinela/app/screens/situation_screen.dart';
import 'package:centinela/app/screens/threats_screen.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/brain.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/forecast.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/situation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/brain_demo.dart';
import '../support/situation_demo.dart';

final now = DateTime.utc(2026, 12, 23, 10);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AdviceDone.reset();
  });

  Future<ModuleHost> open(
    WidgetTester tester,
    Widget Function(ModuleHost host) screen, {
    List<AppEvent> events = const [],
    Size size = const Size(390, 6000),
    double textScale = 1,
    Palette palette = Palette.light,
  }) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    Ui.use(palette);
    addTearDown(() => Ui.use(Palette.light));
    final host = ModuleHost(modules: []);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(palette),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: ListenableBuilder(listenable: host.blackboard, builder: (_, _) => screen(host)),
        ),
      ),
    );
    events.forEach(host.bus.publish);
    await tester.pumpAndSettle();
    return host;
  }

  SituationBoard cables() => SituationDemo.board(now, situations: [SituationDemo.cables(now)]);
  Widget situation(ModuleHost h) => SituationScreen(id: 'sit:cables', board: h.blackboard, bus: h.bus, now: () => now, dial: (_) {});

  testWidgets('amenazas: por etapas, lo que ya pasa primero, y la ficha entera', (tester) async {
    await open(
      tester,
      (h) => ThreatsScreen(board: h.blackboard, bus: h.bus, now: () => now),
      events: [SituationDemo.board(now), BrainDemo.threats(now)],
    );
    double y(String t) => tester.getTopLeft(find.text(t)).dy;
    expect(y('Ya está pasando (1)'), lessThan(y('Tomando forma (1)')));
    expect(y('Tomando forma (1)'), lessThan(y('En el horizonte (2)')));
    expect(find.textContaining('no lo probable que es'), findsOneWidget);

    await tester.tap(find.text('Cortes de luz por falta de reserva'));
    await tester.pumpAndSettle();
    expect(find.byType(ThreatScreen), findsOneWidget);
    expect(find.text('Grave si pasa'), findsOneWidget);
    expect(find.text('El punto débil'), findsOneWidget);
    expect(find.textContaining('va justa en invierno'), findsOneWidget);
    expect(find.text('Dos centrales paradas a la vez.'), findsOneWidget);
    expect(find.text('Alrededor de 1 de cada 10 veces'), findsOneWidget);
    expect(find.text('Deja a mano una linterna y pilas'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('consejo:a:lights')));
    await tester.pumpAndSettle();
    expect(find.text('Deshacer'), findsOneWidget);
  });

  testWidgets('amenazas sin datos y a ciegas: no se finge calma', (tester) async {
    await open(tester, (h) => ThreatsScreen(board: h.blackboard, bus: h.bus, now: () => now));
    expect(find.text('Aún no lo sabemos.'), findsOneWidget);
    await open(
      tester,
      (h) => ThreatsScreen(board: h.blackboard, bus: h.bus, now: () => now),
      events: [SituationDemo.board(now, blind: SituationDomain.values.toSet())],
    );
    expect(find.text('Vigilando a ciegas: puede haberlas y no verlas.'), findsOneWidget);
  });

  testWidgets('¿pasó esto?: lo que la app no sabe comprobar lo contesta la persona', (tester) async {
    final host = await open(tester, (h) => ForecastsScreen(board: h.blackboard, bus: h.bus, now: () => now), events: [
      ForecastBook(
        source: 't',
        at: now,
        all: [
          Forecast(
            id: 'f1',
            question: '¿Cerrará un aeropuerto belga por drones?',
            criterion: 'Sí, si lo confirma Skeyes.',
            refClass: 'drones',
            createdAt: now.subtract(const Duration(days: 31)),
            resolveBy: now.subtract(const Duration(days: 1)),
            history: [(at: now.subtract(const Duration(days: 31)), p: 0.2)],
          ),
        ],
      ),
    ]);
    final said = <ResolveForecast>[];
    host.bus.on<ResolveForecast>().listen(said.add);
    expect(find.text('Sí, si lo confirma Skeyes.'), findsOneWidget);
    await tester.tap(find.text('No pasó'));
    await tester.pump();
    expect((said.single.id, said.single.happened), ('f1', false));
  });

  testWidgets('pronósticos: abiertos, acertados y fallados, y la copia con lo que pongan otros', (tester) async {
    Forecast f(String id, double p, {bool? outcome}) => Forecast(
      id: id,
      question: 'Pregunta $id',
      criterion: 'Regla',
      refClass: 'x',
      createdAt: now.subtract(const Duration(days: 9)),
      resolveBy: now.add(const Duration(days: 5)),
      history: [(at: now.subtract(const Duration(days: 9)), p: p)],
      outcome: outcome,
      resolvedAt: outcome == null ? null : now.subtract(const Duration(days: 1)),
    );
    final book = ForecastBook(
      source: 't',
      at: now,
      all: [f('abierta', 0.3), f('bien', 0.8, outcome: true), f('bien2', 0.1, outcome: false), f('mal', 0.1, outcome: true)],
    );
    await open(tester, (h) => ForecastsScreen(board: h.blackboard, bus: h.bus, now: () => now), events: [book]);
    expect(find.text('Pregunta abierta'), findsOneWidget);
    expect(find.textContaining('Decimos 30 %. Se sabrá el'), findsOneWidget);
    await tester.tap(find.text('Acertados (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Pregunta bien'), findsOneWidget);
    expect(find.text('Pregunta bien2'), findsOneWidget);
    await tester.tap(find.text('Fallados (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Dijimos 10 % y pasó, hace 24 h.'), findsOneWidget, reason: 'los fallos, a la vista');
    expect(find.text('Copia de seguridad'), findsNothing, reason: 'sin quien la haga, no hay botones que no hacen nada');

    final done = <String>[];
    await open(
      tester,
      (h) => ForecastsScreen(
        board: h.blackboard,
        bus: h.bus,
        now: () => now,
        slots: HomeSlots(
          saveBackup: (_) async {
            done.add('guardar');
            return 'Copia guardada';
          },
          restoreBackup: (_) async => throw StateError('archivo roto'),
        ),
      ),
      events: [book],
    );
    await tester.tap(find.text('Guardar copia'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(done, ['guardar']);
    expect(find.text('Copia guardada'), findsOneWidget);
    await tester.tap(find.text('Recuperar copia'));
    await tester.pumpAndSettle(const Duration(seconds: 5));
    expect(tester.takeException(), isNull, reason: 'un archivo roto no tira la pantalla');
  });

  testWidgets('ficha con análisis: coinciden, se discute, cada versión con su sello, y huecos', (tester) async {
    await open(tester, situation, size: const Size(390, 12000), events: [cables(), BrainDemo.analysis(now)]);
    double y(String t) => tester.getTopLeft(find.text(t).first).dy;
    final order = ['Qué pasa', 'En qué coinciden', 'Qué se discute', 'Cada versión', 'Qué puede venir', 'Qué te recomiendo', 'Qué no sabemos'];
    for (var i = 1; i < order.length; i++) {
      expect(y(order[i - 1]), lessThan(y(order[i])), reason: order[i]);
    }
    expect(find.byType(SideCard), findsNWidgets(2));
    expect(find.text('Qué gana'), findsNWidgets(2));
    expect(find.text('Qué se calla'), findsOneWidget, reason: 'solo si hay algo que decir');
    expect(find.text('Probado'), findsNWidgets(2));
    expect(find.text('Probado en parte'), findsOneWidget);
    expect(find.text('Sin probar'), findsOneWidget);
    expect(find.text('Las pruebas lo contradicen'), findsOneWidget);
    expect(find.text('Dicho sin fuente: no te fíes'), findsOneWidget);
    expect(find.textContaining('Puede equivocarse.'), findsOneWidget);
    // Lo que ya había sigue ahí.
    expect(find.text('Unas 2 de cada 10 veces'), findsOneWidget);
    expect(find.text('Pruebas a favor (2)'), findsOneWidget);
    expect(find.text('Es ruido'), findsOneWidget);
    expect(find.text('Avisar a mi familia'), findsOneWidget);
  });

  testWidgets('investigar más: pide la búsqueda y enseña qué buscó y de dónde sale', (tester) async {
    final host = await open(tester, situation, events: [cables()]);
    expect(find.byKey(const Key('investigar')), findsNothing, reason: 'sin la inteligencia, se dice cómo activarla');
    expect(find.textContaining('Actívala desde Hoy'), findsOneWidget);

    final asked = <ResearchRequest>[];
    host.bus.on<ResearchRequest>().listen(asked.add);
    host.bus.publish(BrainDemo.state(now, BrainPhase.ready));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('investigar-pregunta')), '¿Qué barco era?');
    await tester.tap(find.byKey(const Key('investigar')));
    await tester.pump();
    expect((asked.single.question, asked.single.situationId), ('¿Qué barco era?', 'sit:cables'));
    expect(find.text('Buscando…'), findsOneWidget);

    host.bus.publish(
      ResearchResult(
        source: 't',
        at: now,
        id: asked.single.id,
        question: asked.single.question,
        answer: 'Un carguero redujo la marcha encima del cable.',
        queries: const ['carguero cable Báltico'],
        findings: const [Finding(text: 'El barco paró dos horas.', standing: ClaimStanding.partly, evidence: ['r1'])],
        evidence: [
          SituationEvidence(id: 'r1', kind: EvidenceKind.press, origin: 'Diario del puerto', title: 'El carguero paró', at: now, url: 'https://example.org/r1'),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ha buscado: «carguero cable Báltico».'), findsOneWidget);
    expect(find.text('Un carguero redujo la marcha encima del cable.'), findsOneWidget);
    expect(find.text('Diario del puerto'), findsWidgets);
    expect(find.text('Investigar más'), findsNWidgets(2), reason: 'título y botón: se puede volver a pedir');
  });

  for (final palette in [Palette.light, Palette.dark]) {
    testWidgets('pantallas nuevas a 360×640 con texto ×1,5, sin desbordes (${palette.isDark ? 'oscuro' : 'claro'})', (tester) async {
      for (final screen in <Widget Function(ModuleHost)>[
        (h) => ThreatsScreen(board: h.blackboard, bus: h.bus, now: () => now),
        (h) => ThreatScreen(id: 't:grid', board: h.blackboard, bus: h.bus, now: () => now),
        (h) => ForecastsScreen(board: h.blackboard, bus: h.bus, now: () => now),
        situation,
      ]) {
        await open(
          tester,
          screen,
          size: const Size(360, 640),
          textScale: 1.5,
          palette: palette,
          events: [cables(), BrainDemo.threats(now), BrainDemo.analysis(now), BrainDemo.state(now, BrainPhase.ready)],
        );
        for (var i = 0; i < 40; i++) {
          await tester.drag(find.byType(ListView).first, const Offset(0, -300));
          await tester.pump();
          expect(tester.takeException(), isNull);
        }
      }
    });
  }
}
