import 'package:centinela/app/screens/cbrn_screen.dart';
import 'package:centinela/app/screens/today_screen.dart';
import 'package:centinela/app/today_visit.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/family_plan.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/core/today.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/situation_demo.dart';

final now = DateTime.utc(2026, 12, 23, 10);

/// Lo que ha salido del móvil durante la prueba.
class _Out {
  final shared = <String>[];
  final dialed = <String>[];
  final mesh = <String>[];
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TodayVisit.reset();
  });

  Future<(ModuleHost, _Out)> open(
    WidgetTester tester, {
    SituationBoard? board,
    Size size = const Size(390, 3200),
    double textScale = 1,
    Palette palette = Palette.light,
    List<AppEvent> events = const [],
  }) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    Ui.use(palette);
    addTearDown(() => Ui.use(Palette.light));
    final host = ModuleHost(modules: []);
    final out = _Out();
    host.bus.on<MeshSendText>().listen((e) => out.mesh.add(e.text));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(palette),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: host.blackboard,
            builder: (_, _) => TodayScreen(
              host: host,
              now: () => now,
              share: (t) async => out.shared.add(t),
              dial: out.dialed.add,
            ),
          ),
        ),
      ),
    );
    if (board != null) host.bus.publish(board);
    events.forEach(host.bus.publish);
    await tester.pumpAndSettle();
    return (host, out);
  }

  testWidgets('sin datos todavía no dice que no haya nada que hacer', (tester) async {
    await open(tester);
    expect(find.text('Aún no sabemos si tienes que hacer algo'), findsOneWidget);
    expect(find.textContaining('no tienes que hacer nada'), findsNothing);
  });

  testWidgets('con 0 situaciones: una frase, las capas y ningún titular', (tester) async {
    await open(tester, board: SituationDemo.board(now));
    expect(find.text('Hoy no tienes que hacer nada'), findsOneWidget);
    expect(find.text('Vemos 11 de 11 capas. Última vuelta, hace 12 min.'), findsOneWidget);
    expect(find.text('Vigilando a ciegas'), findsNothing);
    expect(find.textContaining('No hay ninguna situación abierta.'), findsOneWidget);
    expect(find.text('Viendo'), findsNWidgets(SituationDomain.values.length));
    expect(find.text('1840 titulares leídos, 37 pasaron el filtro.'), findsOneWidget, reason: 'la prensa, en su pantalla aparte');
    expect(find.textContaining('112'), findsNothing);
  });

  testWidgets('al filtrar la capa química y nuclear aparece su pantalla; en las demás, no', (tester) async {
    await open(tester, board: SituationDemo.board(now));
    expect(find.text('Radiación y riesgo químico'), findsNothing);
    // La fila de capas se desliza: esta queda fuera de la vista.
    await tester.ensureVisible(find.byKey(const ValueKey('capa:cbrn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('capa:cbrn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Radiación cerca de ti: sin datos'), findsOneWidget);
    await tester.tap(find.text('Radiación y riesgo químico'));
    await tester.pumpAndSettle();
    expect(find.byType(CbrnScreen), findsOneWidget);
  });

  testWidgets('con capas a ciegas: dice cuáles y nunca «todo tranquilo»', (tester) async {
    await open(tester, board: SituationDemo.board(now, blind: {SituationDomain.energy, SituationDomain.military}));
    expect(find.text('Por lo que vemos, hoy no tienes que hacer nada'), findsOneWidget);
    expect(find.text('Hoy no tienes que hacer nada'), findsNothing);
    expect(find.text('Vigilando a ciegas'), findsOneWidget);
    expect(find.textContaining('Militar, desde las'), findsOneWidget);
    expect(find.textContaining('no significa que esté en calma'), findsOneWidget);
    expect(find.text('A ciegas'), findsNWidgets(2));
    expect(find.textContaining('tranquilo'), findsNothing);
    // La capa ciega, filtrada, tampoco dice que no haya nada.
    await tester.tap(find.byKey(const ValueKey('capa:energy')));
    await tester.pumpAndSettle();
    expect(find.text('Esta capa va a ciegas: no sabemos si hay algo.'), findsOneWidget);
  });

  testWidgets('nivel actuar: qué hacer arriba, teléfono sin llamar solo y nada enviado', (tester) async {
    final (host, out) = await open(tester, board: SituationDemo.board(now, situations: [SituationDemo.plume(now)]));
    host.bus.publish(MeshIdentity(source: 't', at: now, nodeId: 'a', name: 'Yo'));
    await tester.pumpAndSettle();
    expect(find.text('Haz esto ahora'), findsOneWidget);
    expect(find.text('Entra en casa y cierra puertas y ventanas.'), findsOneWidget);
    expect(find.textContaining('Aviso de las autoridades.'), findsOneWidget);
    expect(out.dialed, isEmpty);

    // Abrir el borrador no envía nada; ni cambiar de idioma.
    await tester.tap(find.text('Avisar a mi familia'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No se envía nada hasta que pulses'), findsOneWidget);
    await tester.tap(find.text('Nederlands'));
    await tester.pumpAndSettle();
    expect(out.shared, isEmpty);
    expect(out.mesh, isEmpty);

    // Se puede cambiar antes, y sale lo que hay escrito.
    await tester.enterText(find.byKey(const Key('family-message')), 'Quedaos dentro.');
    await tester.ensureVisible(find.text('Elegir a quién'));
    await tester.tap(find.text('Elegir a quién'));
    await tester.pumpAndSettle();
    expect(out.shared, ['Quedaos dentro.']);
    expect(out.mesh, isEmpty, reason: 'por la malla solo si se pulsa su botón');
    await tester.ensureVisible(find.text('Mandar al grupo sin red'));
    await tester.tap(find.text('Mandar al grupo sin red'));
    await tester.pumpAndSettle();
    expect(out.mesh, ['Quedaos dentro.']);

    Navigator.of(tester.element(find.text('Elegir a quién'))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abrir el teléfono con el 112'));
    expect(out.dialed, ['112']);
  });

  testWidgets('el mensaje a la familia, en los cuatro idiomas', (tester) async {
    await open(
      tester,
      board: SituationDemo.board(now, situations: [SituationDemo.storm(now)]),
      events: [
        FamilyPlanChanged(source: 't', at: now, plan: const FamilyPlan(meeting: 'el parque')),
      ],
    );
    await tester.tap(find.text('Avisar a mi familia'));
    await tester.pumpAndSettle();
    String text() => tester.widget<TextField>(find.byKey(const Key('family-message'))).controller!.text;
    for (final (label, start) in [
      ('Español', 'Qué pasa: Temporal'),
      ('Nederlands', 'Wat er gebeurt: weer of natuurramp (België)'),
      ('Français', 'Ce qui se passe: météo'),
      ('English', 'What is happening: weather'),
    ]) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(text(), startsWith(start));
      expect(text(), contains('el parque'));
    }
    await tester.tap(find.text('Español'));
    await tester.pumpAndSettle();
  });

  testWidgets('«Estoy bien» lleva la posición apagada', (tester) async {
    final (_, out) = await open(
      tester,
      board: SituationDemo.board(now),
      events: [LocationFix(source: 't', at: now, point: const GeoPoint(50.8467, 4.3525), accuracyM: 12)],
    );
    await tester.tap(find.text('Estoy bien'));
    await tester.pumpAndSettle();
    final place = find.widgetWithText(SwitchListTile, 'Decir dónde estoy');
    expect(tester.widget<SwitchListTile>(place).value, isFalse);
    String text() => tester.widget<TextField>(find.byKey(const Key('family-message'))).controller!.text;
    expect(text(), isNot(contains('50.8467')));
    await tester.tap(place);
    await tester.pumpAndSettle();
    expect(text(), contains('50.8467'));
    expect(out.shared, isEmpty);
  });

  testWidgets('como mucho cinco situaciones a la vista; las demás, en «Ver todas»', (tester) async {
    await open(
      tester,
      board: SituationDemo.board(now, situations: [for (var i = 0; i < 7; i++) SituationDemo.simple(now, i)]),
    );
    expect(find.textContaining('Campaña número'), findsNWidgets(6), reason: 'cinco tarjetas y el resumen de la mañana');
    await tester.tap(find.text('Ver todas (7)'));
    await tester.pumpAndSettle();
    expect(find.text('Abiertas (7)'), findsOneWidget);
  });

  testWidgets('qué ha cambiado desde la última visita, y se apunta esta', (tester) async {
    TodayVisit.reset(TodaySeen.of(SituationDemo.board(now), now.subtract(const Duration(hours: 5))));
    await open(tester, board: SituationDemo.board(now, situations: [SituationDemo.cables(now)]));
    expect(find.text('Desde que miraste'), findsOneWidget);
    expect(find.textContaining('Nueva: Dos cables', findRichText: true), findsOneWidget);
    // Al dejar la pantalla queda guardado lo visto.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    final saved = (await SharedPreferences.getInstance()).getString('hoy.visita.v2');
    expect(saved, contains('sit:cables'));
  });

  testWidgets('las señales débiles van plegadas y con su advertencia', (tester) async {
    await open(tester, board: SituationDemo.board(now, weak: [SituationDemo.rumour(now)]));
    expect(find.textContaining('un ruido fuerte cerca'), findsNothing);
    await tester.tap(find.text('Señales débiles (1)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('un ruido fuerte cerca'), findsOneWidget);
    expect(find.textContaining('La mayoría quedan en nada'), findsOneWidget);
  });

  for (final palette in [Palette.light, Palette.dark]) {
    testWidgets('360×640 con el texto ×1,5: nada se desborda (${palette.isDark ? 'oscuro' : 'claro'})', (tester) async {
      await open(
        tester,
        size: const Size(360, 640),
        textScale: 1.5,
        palette: palette,
        board: SituationDemo.board(
          now,
          situations: [SituationDemo.plume(now), SituationDemo.storm(now), SituationDemo.cables(now)],
          weak: [SituationDemo.rumour(now)],
          blind: {SituationDomain.energy, SituationDomain.cbrn},
        ),
      );
      final list = find.byType(ListView).first;
      for (var i = 0; i < 30; i++) {
        await tester.drag(list, const Offset(0, -300));
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      await tester.pumpAndSettle();
      expect(find.text('Salud de Centinela'), findsOneWidget, reason: 'se llega al final');
    });
  }
}
