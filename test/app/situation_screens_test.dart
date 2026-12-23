import 'package:centinela/app/screens/accuracy_screen.dart';
import 'package:centinela/app/screens/cbrn_screen.dart';
import 'package:centinela/app/screens/prepare_screen.dart';
import 'package:centinela/app/screens/quick_settings_screen.dart';
import 'package:centinela/app/screens/situation_screen.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/ai.dart';
import 'package:centinela/core/alert_prefs.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/forecast.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/news.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/core/watch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/situation_demo.dart';

final now = DateTime.utc(2026, 12, 23, 10);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<ModuleHost> open(
    WidgetTester tester,
    Widget Function(ModuleHost host) screen, {
    List<AppEvent> events = const [],
    Size size = const Size(390, 4200),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final host = ModuleHost(modules: []);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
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

  Widget situation(ModuleHost h, String id) => SituationScreen(id: id, board: h.blackboard, bus: h.bus, now: () => now, dial: (_) {});

  testWidgets('ficha: probabilidad como frecuencia, por qué, rivales, lo que no se ve y pruebas separadas', (tester) async {
    final host = await open(
      tester,
      (h) => situation(h, 'sit:cables'),
      events: [
        SituationDemo.board(now, situations: [SituationDemo.cables(now)], blind: {SituationDomain.hybrid}),
      ],
    );
    expect(find.text('Unas 2 de cada 10 veces'), findsOneWidget);
    expect(find.text('20 %, entre 10 % y 35 %, en los próximos 30 días.'), findsOneWidget);
    expect(find.textContaining('más probable que de costumbre'), findsOneWidget);
    expect(find.text('Se han comprobado 4 pronósticos de esta clase: aún son pocos.'), findsOneWidget);
    expect(find.text('Confianza media'), findsOneWidget);
    expect(find.text('1 origen va en contra.'), findsOneWidget);
    expect(find.text('Un ancla o una red de pesca'), findsOneWidget);
    expect(find.text('Otra cosa'), findsOneWidget);
    expect(find.textContaining('va a ciegas desde las'), findsOneWidget);
    expect(find.textContaining('Subiría si: aparece un tercer corte'), findsOneWidget);
    expect(find.text('Pruebas a favor (2)'), findsOneWidget);
    expect(find.text('Pruebas en contra (1)'), findsOneWidget);
    expect(find.text('Nada. Lo seguimos y, si llega a pedirte algo, te avisamos.'), findsOneWidget);
    expect(find.textContaining('112'), findsNothing);

    final votes = <IntelAlertFeedback>[];
    host.bus.on<IntelAlertFeedback>().listen(votes.add);
    await tester.tap(find.text('Es ruido'));
    await tester.pumpAndSettle();
    expect((votes.single.key, votes.single.feedback), ('situation:sit:cables', AlertFeedback.noise));

    await tester.tap(find.text('Hay un error'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Era una avería');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('Era una avería'), findsOneWidget);
  });

  testWidgets('ficha urgente: primero qué haces tú; sin cifra, se dice por qué', (tester) async {
    await open(tester, (h) => situation(h, 'sit:plume'), events: [
      SituationDemo.board(now, situations: [SituationDemo.plume(now)]),
    ]);
    expect(find.text('Haz esto ahora'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Haz esto ahora')).dy,
      lessThan(tester.getTopLeft(find.text('Qué pasa')).dy),
    );
    expect(find.text('No damos una cifra'), findsOneWidget);
    expect(find.text('Ya está pasando.'), findsOneWidget);
    expect(find.text('Abrir el teléfono con el 112'), findsOneWidget);
  });

  testWidgets('una ficha química enlaza su pantalla; una de otra capa, no', (tester) async {
    await open(
      tester,
      (h) => situation(h, 'sit:plume'),
      events: [SituationDemo.board(now, situations: [SituationDemo.plume(now), SituationDemo.simple(now, 1)])],
    );
    await tester.tap(find.byType(CbrnEntry));
    await tester.pumpAndSettle();
    expect(find.byType(CbrnScreen), findsOneWidget);
    await open(
      tester,
      (h) => situation(h, SituationDemo.simple(now, 1).id),
      events: [SituationDemo.board(now, situations: [SituationDemo.simple(now, 1)])],
    );
    expect(find.byType(CbrnEntry), findsNothing);
  });

  testWidgets('investigar manda a la IA las pruebas de la situación, no números', (tester) async {
    final host = await open(tester, (h) => situation(h, 'sit:cables'), events: [
      SituationDemo.board(now, situations: [SituationDemo.cables(now)]),
      AiState(source: 't', at: now, supported: true, active: const {AiTask.intel: 'demo'}),
    ]);
    final asked = <StoryInvestigate>[];
    host.bus.on<StoryInvestigate>().listen(asked.add);
    await tester.tap(find.text('Investigar esta situación'));
    await tester.pumpAndSettle();
    expect(asked.single.storyId, 'sit:cables');
    expect(asked.single.evidence, hasLength(3));
    expect(asked.single.evidence!.last.text, contains('en contra'));
    expect(asked.single.evidence!.any((e) => e.text.contains('20 %')), isFalse);
  });

  testWidgets('ficha a 360×640 con texto ×1,5, sin desbordes', (tester) async {
    await open(
      tester,
      (h) => situation(h, 'sit:cables'),
      size: const Size(360, 640),
      textScale: 1.5,
      events: [
        SituationDemo.board(now, situations: [SituationDemo.cables(now)], blind: {SituationDomain.hybrid}),
      ],
    );
    for (var i = 0; i < 40; i++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -300));
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('preparar: tres tareas, marcar y deshacer', (tester) async {
    await open(tester, (h) => PrepareScreen(host: h, now: () => now));
    expect(find.text('Tres cosas esta semana'), findsOneWidget);
    expect(find.text('Hecho'), findsNWidgets(3));
    await tester.tap(find.byKey(const ValueKey('hecho:water')));
    await tester.pumpAndSettle();
    expect(find.text('Dos cosas esta semana'), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getString('preparar.hecho.v1'), contains('water'));
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(find.text('Tres cosas esta semana'), findsOneWidget);
  });

  testWidgets('¿acierta?: con menos de 20 no hay porcentaje; con 20, sí y frente al 95 %', (tester) async {
    final host = await open(tester, (h) => AccuracyScreen(board: h.blackboard, now: () => now), events: [
      ActionScore(source: 't', at: now, sounded: 5, confirmed: 3, wrong: 1, open: 1),
    ]);
    expect(find.text('Aún no hay bastantes avisos comprobados'), findsOneWidget);
    expect(find.textContaining('Llevamos 4 de los 20'), findsOneWidget);
    expect(find.textContaining('Predecir una guerra'), findsOneWidget);
    host.bus.publish(ActionScore(source: 't', at: now, sounded: 20, confirmed: 18, wrong: 2, log: [
        SoundedAlert(
          id: 'a',
          title: 'Corte de cable en el Báltico',
          at: now,
          tier: ActionTier.prepare,
          family: 'Noticias',
          outcome: SoundedOutcome.wrong,
          reason: 'Lo desmintió la operadora.',
        ),
      ]));
    await tester.pumpAndSettle();
    expect(find.text('De cada 100 avisos que sonaron, 90 eran ciertos'), findsOneWidget);
    expect(find.textContaining('No llega al objetivo del 95 %'), findsOneWidget);
    expect(find.textContaining('Equivocado: Lo desmintió la operadora.'), findsOneWidget, reason: 'los fallos se enseñan');
  });

  testWidgets('¿pasó esto?: lo que la app no sabe comprobar lo contesta la persona', (tester) async {
    final host = await open(tester, (h) => AccuracyScreen(board: h.blackboard, bus: h.bus, now: () => now), events: [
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

  testWidgets('ajustes rápidos: capas, cupo y hora se publican y se guardan', (tester) async {
    final host = await open(tester, (h) => QuickSettingsScreen(host: h, now: () => now));
    expect(find.text('Bélgica'), findsOneWidget);
    await tester.tap(find.text('Ciber'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hasta 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('9:00'));
    await tester.pumpAndSettle();
    final p = host.blackboard.latest<AlertPrefs>()!;
    expect(p.layers, {SituationDomain.cyber});
    expect((p.perDay, p.briefHour), (1, 9));
    final kept = await AlertPrefsStore.load(now);
    expect((kept.perDay, kept.briefHour), (1, 9));
  });

  testWidgets('preparar, aciertos y ajustes a 360×640 con texto ×1,5, sin desbordes', (tester) async {
    for (final screen in <Widget Function(ModuleHost)>[
      (h) => PrepareScreen(host: h, now: () => now),
      (h) => AccuracyScreen(board: h.blackboard, now: () => now),
      (h) => QuickSettingsScreen(host: h, now: () => now),
    ]) {
      await open(tester, screen, size: const Size(360, 640), textScale: 1.5);
      for (var i = 0; i < 20; i++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -300));
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
    }
  });
}
