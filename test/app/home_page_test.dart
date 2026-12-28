import 'dart:io';

import 'package:centinela/app/first_run.dart';
import 'package:centinela/app/home_page.dart';
import 'package:centinela/app/home_slots.dart';
import 'package:centinela/app/screens/chat_screen.dart';
import 'package:centinela/app/screens/first_run_screen.dart';
import 'package:centinela/app/screens/quick_settings_screen.dart';
import 'package:centinela/app/screens/saber_screen.dart';
import 'package:centinela/app/ui/appearance.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/brain.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/family_plan.dart';
import 'package:centinela/core/module.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/plants.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/situation_demo.dart';

/// Un módulo que solo apunta si ha arrancado y qué órdenes le llegan.
class _Ear implements SurvivalModule {
  bool started = false;
  final heard = <BrainActivate>[];
  @override
  String get id => 'ear';
  @override
  String get name => 'Oído';
  @override
  String get description => '';
  @override
  EnergyCost get energyCost => EnergyCost.low;
  @override
  Future<Availability> checkAvailability() async => const Availability.ok();
  @override
  Future<void> start(ModuleContext ctx) async {
    started = true;
    ctx.bus.on<BrainActivate>().listen(heard.add);
  }

  @override
  Future<void> stop() async {}
}

void main() {
  setUpAll(() => SaberScreen.preload(PlantBook.parse(File('assets/saber/plantas.json').readAsStringSync())));
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FirstRun.waiting = false;
  });
  _themeTests();

  void phone(WidgetTester tester, [Size size = const Size(390, 844)]) {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  Future<ModuleHost> home(
    WidgetTester tester, {
    HomeSlots slots = const HomeSlots(),
    bool paused = false,
    double textScale = 1,
    Palette palette = Palette.light,
  }) async {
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
        home: HomePage(
          host: host,
          slots: slots,
          radar: paused,
          group: paused,
          tapped: () async => null,
          firstRun: () async => FirstRunState.done,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return host;
  }

  Future<void> tab(WidgetTester tester, HomeTab t) async {
    await tester.tap(find.byKey(ValueKey('pestana:${t.label}')));
    await tester.pumpAndSettle();
  }

  Future<void> tapRow(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(find.text(text), 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text(text));
    await tester.pumpAndSettle();
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  testWidgets('cuatro pestañas con su nombre a la vista, y emergencia siempre a mano', (tester) async {
    phone(tester);
    final host = await home(tester);
    expect(HomeTab.values, hasLength(4));
    expect(find.text('Aún no sabemos si tienes que hacer algo'), findsOneWidget, reason: 'abre en Hoy, y sin datos no finge calma');
    for (final t in HomeTab.values) {
      expect(find.text(t.label), findsWidgets, reason: 'el nombre, siempre visible');
    }
    for (final t in HomeTab.values) {
      await tab(tester, t);
      expect(find.byKey(const Key('sos')), findsOneWidget);
    }
    expect(find.textContaining('Mapa'), findsNothing);
    expect(find.text('Grupo'), findsNothing, reason: 'el grupo por Bluetooth está en pausa');

    // El mundo, a un toque desde Más; Actualizar pide una vuelta.
    final refresh = <WorldRefresh>[];
    host.bus.on<WorldRefresh>().listen(refresh.add);
    await tapRow(tester, 'Mundo');
    await tester.tap(find.byTooltip('Actualizar'));
    await tester.pump();
    expect(refresh, hasLength(1));
    await back(tester);
    await tapRow(tester, 'Canales en directo');
    expect(find.text('Leyendo los canales…'), findsOneWidget);
  });

  testWidgets('emergencia: abre la pantalla de quien la ponga; si falta, a quién llamar, sin llamar', (tester) async {
    phone(tester);
    var opened = 0;
    await home(tester, slots: HomeSlots(sos: (_) async => opened++));
    await tester.tap(find.byKey(const Key('sos')));
    await tester.pumpAndSettle();
    expect(opened, 1);

    await tester.pumpWidget(const SizedBox());
    await home(tester);
    await tester.tap(find.byKey(const Key('sos')));
    await tester.pumpAndSettle();
    expect(find.text('Llamar al 112'), findsOneWidget);
  });

  testWidgets('Supervivencia: preguntar, prepararse, brújula y plantas, cada cosa en su pantalla', (tester) async {
    phone(tester);
    final host = await home(tester);
    final compass = <bool>[];
    host.bus.on<CompassWanted>().listen((c) => compass.add(c.on));
    await tab(tester, HomeTab.survival);
    await tapRow(tester, 'Qué preparar esta semana');
    expect(find.text('Tres cosas esta semana'), findsOneWidget);
    await back(tester);
    await tapRow(tester, 'Brújula y camino de vuelta');
    expect(compass, [true], reason: 'la brújula solo gasta mientras se mira');
    await back(tester);
    expect(compass, [true, false]);
    await tapRow(tester, 'Plantas silvestres');
    expect(find.text('Si alguien se intoxica'), findsOneWidget);
    await back(tester);
    await tester.scrollUntilVisible(find.byKey(const Key('supervivencia-pregunta')), -200, scrollable: find.byType(Scrollable).first);
    await tester.enterText(find.byKey(const Key('supervivencia-pregunta')), 'agua');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ChatScreen), findsOneWidget);
  });

  testWidgets('tocar una notificación abre su ficha', (tester) async {
    final now = DateTime.utc(2026, 12, 23, 9);
    final host = ModuleHost(modules: []);
    host.bus.publish(SituationDemo.board(now, situations: [SituationDemo.storm(now)]));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: HomePage(
          host: host,
          now: () => now,
          tapped: () async => SituationDemo.storm(now).id,
          firstRun: () async => FirstRunState.done,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Situación'), findsOneWidget);
    expect(find.textContaining(SituationDemo.storm(now).title), findsWidgets);
  });

  testWidgets('recién instalada: tres pasos, los permisos con su motivo, y luego arranca todo', (tester) async {
    phone(tester);
    final ear = _Ear();
    final host = ModuleHost(modules: [ear]);
    final saved = <SosContact>[];
    final asked = <String>[];
    Future<bool> grant(String what, bool ok) async {
      asked.add(what);
      return ok;
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: HomePage(
          host: host,
          tapped: () async => null,
          slots: HomeSlots(saveContact: (c) async => saved.add(c)),
          permissions: Permissions(
            notices: () => grant('avisos', true),
            location: () => grant('ubicacion', false),
            battery: () => grant('bateria', true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Paso 1 de 3'), findsOneWidget);
    expect(ear.started, isFalse, reason: 'nada pide permisos por detrás mientras tanto');
    expect(FirstRun.waiting, isTrue);
    await tester.tap(find.text('Activar'));
    await tester.pump();
    await tester.tap(find.text('Siguiente'));
    await tester.pump();

    expect(find.text('Paso 2 de 3'), findsOneWidget);
    expect(find.textContaining('Para vigilar con la pantalla apagada'), findsOneWidget);
    expect(asked, isEmpty, reason: 'solo se pide lo que se pulsa');
    await tester.tap(find.byKey(const ValueKey('permiso:avisos')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('permiso:ubicacion')));
    await tester.pump();
    expect(asked, ['avisos', 'ubicacion']);
    expect(find.text('Permitido'), findsOneWidget);
    expect(find.textContaining('No concedido'), findsOneWidget);
    await tester.tap(find.text('Siguiente'));
    await tester.pump();

    expect(find.text('Paso 3 de 3'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('contacto-nombre')), 'Ana');
    await tester.enterText(find.byKey(const Key('contacto-telefono')), '0400 00 00 00');
    await tester.tap(find.text('Terminar'));
    await tester.pump();
    expect(find.textContaining('con su prefijo'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('contacto-telefono')), '+32 400 00 00 00');
    await tester.tap(find.text('Terminar'));
    await tester.pumpAndSettle();
    expect(find.byType(FirstRunScreen), findsNothing);
    expect(ear.started, isTrue);
    expect(ear.heard.single.on, isTrue, reason: 'la orden llega cuando ya hay quien la oiga');
    expect((saved.single.name, saved.single.phone), ('Ana', '+32400000000'));
    expect(await FirstRun.check(), FirstRunState.done, reason: 'no vuelve a salir');
  });

  testWidgets('si el botón de emergencia no puede guardar el contacto, no se pierde', (tester) async {
    phone(tester);
    final host = ModuleHost(modules: []);
    final plans = <FamilyPlanChanged>[];
    host.bus.on<FamilyPlanChanged>().listen(plans.add);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: HomePage(
          host: host,
          tapped: () async => null,
          slots: HomeSlots(saveContact: (_) async => throw const FormatException('sin sitio')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final t in ['Ahora no', 'Saltar']) {
      await tester.tap(find.text(t));
      await tester.pump();
    }
    await tester.enterText(find.byKey(const Key('contacto-nombre')), 'Ana');
    await tester.enterText(find.byKey(const Key('contacto-telefono')), '+32 400 00 00 00');
    await tester.tap(find.text('Terminar'));
    await tester.pumpAndSettle();
    // Sin almacén cifrado (como aquí), el plan espera diez segundos por él.
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(plans.last.plan.outsideContact, contains('Ana +32400000000'));
  });

  testWidgets('los primeros pasos se pueden saltar enteros', (tester) async {
    phone(tester);
    final ear = _Ear();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: HomePage(host: ModuleHost(modules: [ear]), tapped: () async => null),
      ),
    );
    await tester.pumpAndSettle();
    for (final t in ['Ahora no', 'Saltar', 'Saltar']) {
      await tester.tap(find.text(t));
      await tester.pumpAndSettle();
    }
    expect(find.byType(FirstRunScreen), findsNothing);
    expect(ear.started, isTrue);
    expect(ear.heard, isEmpty);
  });

  test('quien ya usaba la app ve los pasos, pero la vigilancia no espera', () async {
    SharedPreferences.setMockInitialValues({'ui.appearance': 'dark'});
    expect(await FirstRun.check(), FirstRunState.upgraded);
    SharedPreferences.setMockInitialValues({});
    expect(await FirstRun.check(), FirstRunState.fresh);
    expect(FirstRunScreen.phone('0032 400 00 00 00'), '+32400000000');
    expect(FirstRunScreen.phone('0400000000'), isNull);
  });

  testWidgets('Aquí y ahora, Radar y Grupo pintan lo que llega por el bus', (tester) async {
    phone(tester);
    final host = await home(tester, paused: true);
    final now = DateTime.now();
    host.bus
      ..publish(PressureSample(source: 't', at: now, hPa: 1008.4))
      ..publish(BatteryStatus(source: 't', at: now, level: 64, charging: false))
      ..publish(ProximityDetected(source: 't', at: now, key: 'abcd1234', rssi: -70, distanceM: 2.8, approaching: true))
      ..publish(MeshIdentity(source: 't', at: now, nodeId: 'aa', name: 'Nodo Lobo'))
      ..publish(
        Alert(
          source: 't',
          at: now,
          ruleId: 'storm',
          level: AlertLevel.warning,
          title: 'El tiempo va a empeorar',
          body: 'x',
        ),
      );
    await tester.pump();
    await tab(tester, HomeTab.survival);
    await tapRow(tester, 'Aquí y ahora');

    // El estado sale una vez, con su motivo; cada cifra, en su tarjeta.
    expect(find.text('1008 hPa'), findsOneWidget);
    expect(find.text('64'), findsOneWidget); // cifra grande de batería
    expect(find.textContaining('Atento. El tiempo va a empeorar', findRichText: true), findsOneWidget);
    expect(find.text('Calma 7,5/10'), findsOneWidget); // un aviso: 10 − 2,5 = 7,5
    expect(find.text('El tiempo va a empeorar'), findsNothing, reason: 'el aviso no se repite en otra lista');

    await tester.tap(find.text('Ahorro'));
    await tester.pump();
    expect(host.energyMode.value, EnergyMode.saver);

    // Radar: desde la tarjeta «Cerca».
    await tester.tap(find.text('Cerca'));
    await tester.pumpAndSettle();
    expect(find.text('Dispositivo abcd1234'), findsOneWidget);
    expect(find.text('1 se acerca'), findsOneWidget);
    await tester.tap(find.byTooltip('Volver'));
    await tester.pumpAndSettle();
    await back(tester);

    // Grupo: sugerencia rápida → campo → envío al bus.
    final sent = <MeshSendText>[];
    host.bus.on<MeshSendText>().listen(sent.add);
    await tab(tester, HomeTab.more);
    await tapRow(tester, 'Grupo');
    expect(find.text('NL'), findsOneWidget); // iniciales
    await tester.tap(find.text('Estoy bien'));
    await tester.pump();
    await tester.tap(find.byTooltip('Enviar'));
    await tester.pump();
    expect(sent.single.text, 'Estoy bien');

    // Ajustes del grupo: generar clave y guardarla publica la orden.
    expect(find.text('Sin cifrar'), findsOneWidget);
    final keys = <MeshSetKey>[];
    host.bus.on<MeshSetKey>().listen(keys.add);
    await tester.tap(find.byTooltip('Ajustes del grupo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(keys, isEmpty); // sin clave escrita no se toca nada
    await tester.tap(find.byTooltip('Ajustes del grupo'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Escribe o genera una clave'), 'corta');
    await tester.tap(find.text('Guardar'));
    await tester.pump();
    expect(find.textContaining('Mínimo 8'), findsOneWidget);
    await tester.tap(find.text('Generar'));
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(keys.single.passphrase, matches(RegExp(r'^[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}$')));
    host.bus.publish(MeshIdentity(source: 't', at: now, nodeId: 'aa', name: 'Nodo Lobo', keyFingerprint: 'A1B2-C3D4'));
    await tester.pump(); // entrega el evento
    await tester.pump(); // repinta
    expect(find.text('Cifrado · A1B2-C3D4'), findsOneWidget);
  });

  for (final palette in [Palette.light, Palette.dark]) {
    testWidgets('las cuatro pestañas a 360×640 con texto ×1,5, sin desbordes (${palette.isDark ? 'oscuro' : 'claro'})', (tester) async {
      phone(tester, const Size(360, 640));
      await home(tester, textScale: 1.5, palette: palette);
      for (final t in HomeTab.values) {
        await tab(tester, t);
        for (var i = 0; i < 12; i++) {
          await tester.drag(find.byType(Scrollable).first, const Offset(0, -250));
          await tester.pump();
          expect(tester.takeException(), isNull, reason: t.label);
        }
      }
    });
  }

  testWidgets('los primeros pasos a 360×640 con texto ×1,5, sin desbordes', (tester) async {
    phone(tester, const Size(360, 640));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: HomePage(host: ModuleHost(modules: []), tapped: () async => null),
      ),
    );
    await tester.pumpAndSettle();
    for (final t in ['Ahora no', 'Saltar', 'Saltar']) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -400));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text(t));
      await tester.pumpAndSettle();
    }
  });
}

Future<void> back(WidgetTester tester) async {
  await tester.tap(find.byType(BackButton));
  await tester.pumpAndSettle();
}

void _themeTests() {
  testWidgets('el tema cambia en caliente sin perder la pantalla y se recuerda', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 3000 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    addTearDown(() => Ui.use(Palette.light));

    final appearance = Appearance();
    final host = ModuleHost(modules: []);
    await tester.pumpWidget(
      AppearanceScope(
        appearance: appearance,
        builder: (_) => MaterialApp(
          theme: buildTheme(),
          home: QuickSettingsScreen(host: host),
        ),
      ),
    );
    await tester.pump();
    Color scaffoldBg() => Theme.of(tester.element(find.text('Dónde vives'))).scaffoldBackgroundColor;
    Color titleColor() => tester.widget<Text>(find.text('Dónde vives')).style!.color!;

    expect(Ui.isDark, isFalse);
    expect(scaffoldBg(), Palette.light.bg);

    await tester.tap(find.text('Oscuro'));
    await tester.pumpAndSettle();
    expect(Ui.isDark, isTrue);
    expect(scaffoldBg(), Palette.dark.bg);
    expect(titleColor(), Palette.dark.ink, reason: 'los textos se reconstruyen con la paleta nueva');
    expect(find.text('Ajustes'), findsOneWidget, reason: 'sigue en la misma pantalla');
    expect((await SharedPreferences.getInstance()).getString('ui.appearance'), 'dark');

    // Auto sigue al sistema.
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.tap(find.text('Auto'));
    await tester.pumpAndSettle();
    expect(Ui.isDark, isFalse);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(Ui.isDark, isTrue);
    expect(titleColor(), Palette.dark.ink);

    // Una app nueva arranca con lo guardado.
    final again = Appearance();
    await again.load();
    expect(again.mode, AppearanceMode.system);
    await again.set(AppearanceMode.light);
    final third = Appearance();
    await third.load();
    expect(third.mode, AppearanceMode.light);
  });
}
