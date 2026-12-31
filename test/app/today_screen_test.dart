import 'dart:io';

import 'package:centinela/app/advice_done.dart';
import 'package:centinela/app/first_run.dart';
import 'package:centinela/app/home_page.dart';
import 'package:centinela/app/screens/day_screen.dart';
import 'package:centinela/app/screens/now_screen.dart';
import 'package:centinela/app/screens/situation_screen.dart';
import 'package:centinela/app/screens/threat_widgets.dart';
import 'package:centinela/app/screens/threats_screen.dart';
import 'package:centinela/app/screens/today_screen.dart';
import 'package:centinela/app/today_visit.dart';
import 'package:centinela/app/ui/components.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/backup.dart';
import 'package:centinela/core/brain.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/now.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/core/today.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/brain_demo.dart';
import '../support/now_demo.dart';
import '../support/situation_demo.dart';

final now = DateTime.utc(2026, 12, 23, 10);

/// Lo que ha salido del móvil durante la prueba.
class _Out {
  final shared = <String>[];
  final dialed = <String>[];
  final mesh = <String>[];
}

void main() {
  // La letra de verdad: con la de pruebas todo ocupa el doble y no se puede
  // medir si cabe en una pantalla.
  setUpAll(() async {
    final inter = FontLoader('Inter');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      inter.addFont(File('assets/fonts/Inter-$w.ttf').readAsBytes().then((b) => ByteData.sublistView(b)));
    }
    await inter.load();
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TodayVisit.reset();
    AdviceDone.reset();
  });

  final ready = BrainDemo.state(now, BrainPhase.working, line: 'Leyendo 214 titulares');

  Future<(ModuleHost, _Out)> open(
    WidgetTester tester, {
    SituationBoard? board,
    Size size = const Size(390, 2400),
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
              restore: (_) async => 'Recuperado: 12 pronósticos y 2 contactos.',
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

  testWidgets('recién reinstalada, ofrece recuperar la copia y dice qué ha pasado', (tester) async {
    await open(tester, board: SituationDemo.board(now, situations: const []));
    expect(find.text('¿Ya usabas Centinela?'), findsNothing);
    await open(
      tester,
      board: SituationDemo.board(now, situations: const []),
      events: [BackupState(source: 'backup', at: now, phase: BackupPhase.idle, offer: true)],
    );
    await tester.tap(find.text('Recuperar copia'));
    await tester.pumpAndSettle();
    expect(find.text('Recuperado: 12 pronósticos y 2 contactos.'), findsOneWidget);
  });

  testWidgets('la portada abre con las noticias de ahora, se filtran y cada una lleva su estudio', (tester) async {
    final cables = SituationDemo.cables(now);
    await open(tester, board: SituationDemo.board(now, situations: [cables]), events: [NowDemo.board(now, situation: cables.id)]);
    expect(find.text('Ahora mismo'), findsOneWidget);
    expect(find.text('Qué ha pasado'), findsNothing);
    expect(find.byType(NowRow), findsNWidgets(TodayScreen.news));
    expect(find.textContaining('una sola fuente'), findsWidgets);

    await tester.tap(find.byKey(ValueKey('ahora:${NowKind.sabotage.name}')));
    await tester.pumpAndSettle();
    expect(find.byType(NowRow), findsNWidgets(3));

    await tester.tap(find.byType(NowRow).first);
    await tester.pumpAndSettle();
    expect(find.text('Lo cuentan varias fuentes independientes'), findsOneWidget);
    expect(find.text('Análisis: ${cables.title}'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Quién lo cuenta (4)'), 300, scrollable: find.byType(Scrollable).last);
  });

  testWidgets('las noticias, con la letra al doble en un móvil estrecho, no se cortan', (tester) async {
    await open(tester, board: SituationDemo.board(now, situations: const []), events: [NowDemo.board(now)], size: const Size(320, 700), textScale: 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('en un móvil de 360×800 cabe todo lo esencial sin desplazar', (tester) async {
    tester.view.physicalSize = const Size(360 * 2, 800 * 2);
    tester.view.devicePixelRatio = 2;
    // Barra de estado y barra de gestos de un móvil corriente.
    tester.view.padding = const FakeViewPadding(top: 28 * 2, bottom: 20 * 2);
    tester.view.viewPadding = const FakeViewPadding(top: 28 * 2, bottom: 20 * 2);
    addTearDown(tester.view.reset);
    final host = ModuleHost(modules: []);
    host.bus
      ..publish(SituationDemo.board(now, situations: [SituationDemo.storm(now), SituationDemo.cables(now)]))
      ..publish(BrainDemo.digest(now))
      ..publish(BrainDemo.threats(now))
      ..publish(ready);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: HomePage(host: host, now: () => now, tapped: () async => null, firstRun: () async => FirstRunState.done),
      ),
    );
    await tester.pumpAndSettle();
    final bar = tester.getTopLeft(find.byType(HomeNavBar)).dy;
    expect(find.text('Día normal, con viento fuerte esta noche'), findsOneWidget);
    for (final t in ['Qué ha pasado', 'Amenazas', 'Qué te recomiendo']) {
      expect(find.text(t), findsWidgets);
    }
    expect(find.byType(ThreatRow), findsNWidgets(3));
    expect(find.byType(AdviceRow), findsNWidgets(3));
    for (var i = 0; i < 3; i++) {
      expect(tester.getBottomLeft(find.byType(AdviceRow).at(i)).dy, lessThanOrEqualTo(bar), reason: 'consejo ${i + 1} a la vista');
    }
    // Zonas de toque de 48 como poco.
    for (final f in [find.byType(ThreatRow), find.byType(AdviceRow)]) {
      for (final e in f.evaluate()) {
        expect(e.size!.height, greaterThanOrEqualTo(48));
      }
    }
    expect(tester.getSize(find.byKey(const Key('sos'))).height, greaterThanOrEqualTo(48));
  });

  testWidgets('las cuatro partes, en su orden y con sus datos', (tester) async {
    await open(
      tester,
      board: SituationDemo.board(now, situations: [SituationDemo.storm(now)]),
      events: [BrainDemo.digest(now), BrainDemo.threats(now), ready],
    );
    double y(String t) => tester.getTopLeft(find.text(t).first).dy;
    expect(y('Día normal, con viento fuerte esta noche'), lessThan(y('Qué ha pasado')));
    expect(y('Qué ha pasado'), lessThan(y('Amenazas')));
    expect(y('Amenazas'), lessThan(y('Qué te recomiendo')));
    expect(find.text('Trenes con retraso y algún corte de luz'), findsOneWidget, reason: 'cada cosa, con su efecto');
    expect(find.text('Tomando forma, 12 % en 30 días'), findsOneWidget);
    expect(find.text('En el horizonte'), findsOneWidget, reason: 'sin cifra no se inventa una');
    expect(find.bySemanticsLabel(RegExp('Gravedad: grave, 3 de 3')), findsOneWidget, reason: 'la barra, en palabras');
    expect(find.textContaining('hospitales europeos'), findsNothing, reason: 'como mucho tres');
    expect(y('Carga el móvil y la batería externa antes de esta noche'), lessThan(y('Deja a mano una linterna y pilas')), reason: 'lo urgente, primero');
    expect(find.text('Carga el móvil y la batería externa hoy.'), findsNothing, reason: 'el resumen ya contó con eso: no se repite');
    expect(find.text('Visto hace 12 min. Leyendo 214 titulares.'), findsOneWidget);
    expect(find.byKey(const Key('inteligencia-activar')), findsNothing);
  });

  testWidgets('«Hecho» marca el consejo, se puede deshacer y se recuerda', (tester) async {
    final (host, _) = await open(tester, board: SituationDemo.board(now), events: [BrainDemo.digest(now), ready]);
    await tester.tap(find.byKey(const ValueKey('consejo:a:charge')));
    await tester.pumpAndSettle();
    expect(find.text('Deshacer'), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getString('consejos.hechos.v1'), contains('a:charge'));
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('consejo:a:charge')));
    await tester.pumpAndSettle();
    // En la visita siguiente ya no sale, y entra el que esperaba.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TodayScreen(key: const ValueKey('otra'), host: host, now: () => now)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Carga el móvil'), findsNothing);
    expect(find.text('Revisa el plan con los tuyos'), findsOneWidget);
    // Lo urgente vuelve a las 12 horas; lo demás, más tarde.
    final urgent = BrainDemo.advice(now)[1];
    expect(AdviceDone.isDone(urgent, now.add(const Duration(hours: 11))), isTrue);
    expect(AdviceDone.isDone(urgent, now.add(const Duration(hours: 13))), isFalse);
  });

  testWidgets('sin resumen de la inteligencia se saca de las situaciones, sin inventar', (tester) async {
    await open(tester, board: SituationDemo.board(now, situations: [SituationDemo.storm(now), SituationDemo.cables(now)]));
    expect(find.text('Conviene preparar una cosa'), findsOneWidget);
    expect(find.text('Aviso naranja por viento'), findsOneWidget, reason: 'lo último, dicho por quien lo sabe');
    expect(find.text('Puede irse la luz unas horas y no pasar algunos trenes.'), findsOneWidget);
    expect(find.byType(ThreatRow), findsNWidgets(2));
    expect(find.text('Tomando forma, 20 % en 30 días'), findsOneWidget);
    expect(find.text('Carga el móvil y la batería externa hoy.'), findsOneWidget);
    expect(find.text('Activa la inteligencia'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('amenaza:de:sit:cables')));
    await tester.pumpAndSettle();
    expect(find.byType(ThreatScreen), findsOneWidget);
    await tester.tap(find.text('Ver la situación entera'));
    await tester.pumpAndSettle();
    expect(find.byType(SituationScreen), findsOneWidget);
  });

  testWidgets('sin datos todavía no dice que no haya nada que hacer', (tester) async {
    await open(tester);
    expect(find.text('Aún no sabemos si tienes que hacer algo'), findsOneWidget);
    expect(find.textContaining('no tienes que hacer nada'), findsNothing);
    expect(find.text('Aún no lo sabemos.'), findsNWidgets(2));
    expect(find.text('Nada por hoy. Sigue con tu día.'), findsNothing);
  });

  testWidgets('en calma y viendo todo: nada por hoy', (tester) async {
    await open(tester, board: SituationDemo.board(now));
    expect(find.text('Hoy no tienes que hacer nada'), findsOneWidget);
    expect(find.text('Nada por hoy. Sigue con tu día.'), findsOneWidget);
    expect(find.textContaining('ciegas'), findsNothing);
    await tester.tap(find.byKey(const Key('hoy-ver-mas')));
    await tester.pumpAndSettle();
    expect(find.byType(DayScreen), findsOneWidget);
  });

  testWidgets('a ciegas se dice, y un resumen de calma no lo tapa', (tester) async {
    await open(tester, board: SituationDemo.board(now, blind: {SituationDomain.energy, SituationDomain.military}));
    expect(find.text('Por lo que vemos, hoy no tienes que hacer nada'), findsOneWidget);
    expect(find.textContaining('Vigilando a ciegas en '), findsOneWidget);
    expect(find.text('Ninguna en lo que vemos.'), findsOneWidget);

    await open(
      tester,
      board: SituationDemo.board(now, blind: SituationDomain.values.toSet()),
      events: [BrainDemo.digest(now)],
    );
    expect(find.text('Vamos a ciegas: no podemos decirte si pasa algo'), findsOneWidget);
    expect(find.text('Día normal, con viento fuerte esta noche'), findsNothing);
    expect(find.text('Vigilando a ciegas en todo'), findsOneWidget);
  });

  testWidgets('activar la inteligencia: un botón, progreso claro y luego una línea', (tester) async {
    final (host, _) = await open(tester, board: SituationDemo.board(now));
    final asked = <BrainActivate>[];
    host.bus.on<BrainActivate>().listen(asked.add);
    expect(find.textContaining('Lee cientos de medios, compara versiones'), findsOneWidget);
    expect(find.textContaining('Funciona dentro de tu móvil: tus datos no salen. Si busca en Internet, solo envía lo que busca.'), findsOneWidget);
    expect(find.textContaining(' GB'), findsOneWidget);
    await tester.tap(find.text('Activar'));
    await tester.pump();
    expect(asked.single.on, isTrue);
    expect(find.text('Empezando…'), findsOneWidget);

    Future<void> phase(BrainPhase p, {String line = '', int progress = 0}) async {
      host.bus.publish(BrainDemo.state(now, p, line: line, progress: progress));
      await tester.pump();
      await tester.pump();
    }

    await phase(BrainPhase.downloading, line: 'Faltan 300 MB', progress: 84);
    expect(find.text('Descargando la inteligencia'), findsOneWidget);
    expect(find.text('84 %'), findsOneWidget);
    expect(find.text('Faltan 300 MB'), findsOneWidget);
    await phase(BrainPhase.paused);
    await tester.tap(find.text('Usar datos móviles'));
    await tester.pump();
    expect(asked.last.onMobileData, isTrue);
    await phase(BrainPhase.unsupported, line: 'Le falta memoria');
    expect(find.text('Este móvil no puede con la inteligencia'), findsOneWidget);
    expect(find.textContaining('Le falta memoria. Te quedas sin la comparación'), findsOneWidget);
    await phase(BrainPhase.failed, line: 'No hay espacio');
    expect(find.text('Reintentar'), findsOneWidget);
    await phase(BrainPhase.working, line: 'Leyendo 214 titulares');
    expect(find.byKey(const Key('inteligencia-activar')), findsNothing);
    expect(find.textContaining('Leyendo 214 titulares'), findsOneWidget);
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

  testWidgets('al salir queda apuntado lo visto', (tester) async {
    await open(tester, board: SituationDemo.board(now, situations: [SituationDemo.cables(now)]));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect((await SharedPreferences.getInstance()).getString('hoy.visita.v2'), contains('sit:cables'));
  });

  for (final palette in [Palette.light, Palette.dark]) {
    for (final urgent in [true, false]) {
      testWidgets(
        '360×640 con el texto ×1,5: nada se desborda (${palette.isDark ? 'oscuro' : 'claro'}${urgent ? ', actuar' : ''})',
        (tester) async {
          await open(
            tester,
            size: const Size(360, 640),
            textScale: 1.5,
            palette: palette,
            board: SituationDemo.board(
              now,
              situations: [if (urgent) SituationDemo.plume(now), SituationDemo.storm(now), SituationDemo.cables(now)],
              blind: {SituationDomain.energy, SituationDomain.cbrn},
            ),
            events: [BrainDemo.digest(now), BrainDemo.threats(now)],
          );
          for (var i = 0; i < 20; i++) {
            await tester.drag(find.byType(ListView).first, const Offset(0, -300));
            await tester.pump();
            expect(tester.takeException(), isNull);
          }
          await tester.pumpAndSettle();
          expect(find.text('Ver más'), findsOneWidget, reason: 'se llega al final');
        },
      );
    }
  }

  test('de una situación a una amenaza: gravedad por tipo y cercanía, no por probabilidad', () {
    expect(Glance.threatOf(SituationDemo.plume(now)).severity, 3);
    expect(Glance.threatOf(SituationDemo.plume(now)).stage, ThreatStage.active);
    expect(Glance.threatOf(SituationDemo.cables(now)).severity, 2);
    expect(Glance.threatOf(SituationDemo.simple(now, 1)).severity, 1, reason: 'lejos, baja uno');
    expect(Glance.threatOf(SituationDemo.simple(now, 1)).stage, ThreatStage.horizon);
    expect(ThreatText.likely(null), isEmpty);
  });
}
