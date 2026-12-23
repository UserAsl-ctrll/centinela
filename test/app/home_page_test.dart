import 'dart:io';

import 'package:centinela/app/home_page.dart';
import 'package:centinela/app/map/map_view.dart';
import 'package:centinela/app/map/world_map.dart';
import 'package:centinela/app/screens/modules_screen.dart';
import 'package:centinela/app/screens/saber_screen.dart';
import 'package:centinela/app/ui/appearance.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/plants.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/situation_demo.dart';

void main() {
  setUpAll(() => SaberScreen.preload(PlantBook.parse(File('assets/saber/plantas.json').readAsStringSync())));
  setUpAll(() => WorldMapAsset.preload(WorldMap.parse(File('assets/map/world.cwm').readAsBytesSync())));
  _themeTests();

  testWidgets('cuatro pestañas a la vista, Hoy primero y el buscador al lado; Canales y Panel, a un toque', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final host = ModuleHost(modules: []);
    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: HomePage(host: host)));
    expect(find.text('Aún no sabemos si tienes que hacer algo'), findsOneWidget, reason: 'la app abre en Hoy, y sin datos no finge calma');
    for (final t in [HomeTab.today, HomeTab.world, HomeTab.prepare, HomeTab.saber]) {
      expect(find.byTooltip(t.label), findsOneWidget, reason: '${t.label} siempre en la barra');
    }
    expect(find.byTooltip('Canales'), findsNothing, reason: 'los canales se abren desde Mundo');
    expect(find.byTooltip('Panel'), findsNothing, reason: 'el Panel se abre desde Preparar');
    expect(find.byTooltip('Mapa'), findsNothing, reason: 'la pestaña Mapa está quitada');
    expect(find.byTooltip('Grupo'), findsNothing, reason: 'el grupo por Bluetooth está en pausa');
    expect(find.byTooltip('Buscar en Centinela'), findsOneWidget, reason: 'el buscador va junto a la barra');
    expect(find.byTooltip('Radar'), findsNothing, reason: 'el radar se abre desde el Panel');
    expect(find.byTooltip('Módulos'), findsNothing, reason: 'los módulos están en Ajustes');

    await openPanelFromPrepare(tester);
    expect(find.text('Centinela'), findsOneWidget);
    expect(find.text('Cerca'), findsNothing, reason: 'el radar Bluetooth está en pausa');
    expect(find.textContaining('del grupo al alcance'), findsNothing);
    await back(tester);

    await tester.tap(find.byTooltip('Saber'));
    await tester.pumpAndSettle();
    expect(find.text('Si alguien se intoxica'), findsOneWidget);
    expect(find.byTooltip('Buscar en Centinela'), findsOneWidget);

    // El botón Actualizar pide una vuelta al módulo OSINT.
    final refresh = <WorldRefresh>[];
    host.bus.on<WorldRefresh>().listen(refresh.add);
    await tester.tap(find.byTooltip('Mundo'));
    await tester.pump();
    await tester.tap(find.byTooltip('Actualizar'));
    await tester.pump();
    expect(refresh, hasLength(1));

    // Los canales siguen ahí, desde Mundo.
    await tester.scrollUntilVisible(find.text('Canales en directo'), 200);
    await tester.ensureVisible(find.text('Canales en directo'));
    await tester.pump();
    await tester.tap(find.text('Canales en directo'));
    await tester.pumpAndSettle();
    expect(find.text('Leyendo los canales…'), findsOneWidget);
  });

  testWidgets('tocar una notificación abre su ficha', (tester) async {
    final now = DateTime.utc(2026, 12, 23, 9);
    final host = ModuleHost(modules: []);
    host.bus.publish(SituationDemo.board(now, situations: [SituationDemo.storm(now)]));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: HomePage(host: host, now: () => now, tapped: () async => SituationDemo.storm(now).id),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Situación'), findsOneWidget);
    expect(find.textContaining(SituationDemo.storm(now).title), findsWidgets);
  });

  testWidgets('las pantallas pintan datos reales del bus (con Radar, Grupo y Mapa encendidos)', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final host = ModuleHost(modules: []);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: HomePage(host: host, radar: true, group: true, map: true),
      ),
    );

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
    await openPanelFromPrepare(tester);

    // Panel: el estado sale una vez, con su motivo; cada cifra, en su tarjeta.
    expect(find.text('1008 hPa'), findsOneWidget);
    expect(find.text('64'), findsOneWidget); // cifra grande de batería
    expect(find.textContaining('Atento. El tiempo va a empeorar', findRichText: true), findsOneWidget);
    expect(find.text('Calma 7,5/10'), findsOneWidget); // un aviso: 10 − 2,5 = 7,5
    expect(find.text('El tiempo va a empeorar'), findsNothing, reason: 'el aviso no se repite en otra lista');
    expect(find.text('ALERTAS'), findsNothing);

    await back(tester);

    // Mapa: sin GPS no deja marcar; con posición y campamento, guía la vuelta.
    final marks = <MarkWaypoint>[];
    host.bus.on<MarkWaypoint>().listen(marks.add);
    final compass = <bool>[];
    host.bus.on<CompassWanted>().listen((c) => compass.add(c.on));
    await tester.tap(find.byTooltip('Mapa'));
    await tester.pump();
    expect(compass, [true], reason: 'el mapa enciende la brújula');
    expect(find.text('Buscando GPS…'), findsOneWidget);
    host.bus.publish(LocationFix(source: 't', at: now, point: const GeoPoint(40.80, -4.00), accuracyM: 6));
    await tester.pump();
    await tester.pump();
    expect(find.text('Tu posición'), findsOneWidget);
    await tester.tap(find.byTooltip('Marcar punto'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agua'));
    await tester.pump();
    await tester.tap(find.text('Marcar aquí'));
    await tester.pumpAndSettle();
    expect(marks.single.kind, WaypointKind.water);
    host.bus.publish(
      WaypointsChanged(
        source: 't',
        at: now,
        waypoints: [
          Waypoint(id: 'c', kind: WaypointKind.camp, name: 'Campamento', point: const GeoPoint(40.78, -4.00), at: now),
        ],
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Vuelta a Campamento'), findsOneWidget);
    expect(find.textContaining('2,2 km · S'), findsOneWidget);

    // Brújula: el campamento está al sur (180°).
    Future<void> facing(double deg, [double? acc]) async {
      host.bus.publish(
        HeadingChanged(source: 't', at: DateTime.now(), deg: deg, declinationDeg: 0, trueNorth: true, accuracyDeg: acc),
      );
      await tester.pump();
      await tester.pump();
    }

    await facing(120);
    expect(find.text('Gira 60° a la derecha'), findsOneWidget);
    await facing(250);
    expect(find.text('Gira 70° a la izquierda'), findsOneWidget);
    await facing(175);
    expect(find.text('De frente: sigue recto'), findsOneWidget);
    await facing(0);
    expect(find.text('Date la vuelta'), findsOneWidget);
    await facing(175, 90);
    expect(find.text('Brújula imprecisa: mueve el móvil en un 8'), findsOneWidget);

    // Radar: desde la tarjeta «Cerca» del Panel.
    await openPanelFromPrepare(tester);
    expect(compass.last, isFalse, reason: 'fuera del mapa la brújula se apaga');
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
    await tester.tap(find.byTooltip('Grupo'));
    await tester.pump();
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

    // Ajustes (tema y módulos), desde la cabecera del Panel.
    await openPanelFromPrepare(tester);
    await tester.tap(find.byTooltip('Ajustes'));
    await tester.pumpAndSettle();
    expect(find.text('Ajustes'), findsOneWidget);

    // Modo de energía.
    await tester.tap(find.byTooltip('Volver'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ahorro'));
    await tester.pump();
    expect(host.energyMode.value, EnergyMode.saver);
  });
}

/// El Panel ya no está en la barra: Preparar → Panel.
Future<void> openPanelFromPrepare(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Preparar'));
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(find.text('Panel'), 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(find.text('Panel'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Panel'));
  await tester.pumpAndSettle();
}

Future<void> back(WidgetTester tester) async {
  await tester.tap(find.byType(BackButton));
  await tester.pumpAndSettle();
}

void _themeTests() {
  testWidgets('el tema cambia en caliente sin perder la pestaña y se recuerda', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    addTearDown(() => Ui.use(Palette.light));
    SharedPreferences.setMockInitialValues({});

    final appearance = Appearance();
    final host = ModuleHost(modules: []);
    await tester.pumpWidget(
      AppearanceScope(
        appearance: appearance,
        builder: (_) => MaterialApp(
          theme: buildTheme(),
          home: ModulesScreen(host: host),
        ),
      ),
    );
    await tester.pump();
    Color scaffoldBg() => Theme.of(tester.element(find.text('Ajustes'))).scaffoldBackgroundColor;
    Color titleColor() => tester.widget<Text>(find.text('Ajustes')).style!.color!;

    expect(Ui.isDark, isFalse);
    expect(scaffoldBg(), Palette.light.bg);

    await tester.tap(find.text('Oscuro'));
    await tester.pumpAndSettle();
    expect(Ui.isDark, isTrue);
    expect(scaffoldBg(), Palette.dark.bg);
    expect(titleColor(), Palette.dark.ink, reason: 'los textos se reconstruyen con la paleta nueva');
    expect(find.text('Ajustes'), findsOneWidget, reason: 'sigue en la misma pestaña');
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
