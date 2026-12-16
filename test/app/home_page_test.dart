import 'package:centinela/app/home_page.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('las cuatro pantallas pintan datos reales del bus', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final host = ModuleHost(modules: []);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: HomePage(host: host),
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

    // Panel.
    expect(find.text('1008 hPa'), findsOneWidget); // valor dentro de la frase
    expect(find.text('64'), findsOneWidget); // cifra grande de batería
    expect(find.text('Atento'), findsOneWidget); // un aviso: 10 − 2,5 = 7,5
    await tester.scrollUntilVisible(find.text('Alertas'), 200);
    expect(find.text('El tiempo va a empeorar'), findsNWidgets(2)); // motivo + lista de alertas
    await tester.scrollUntilVisible(find.text('Ahorro'), -200);

    await tester.tap(find.text('Ahorro'));
    await tester.pump();
    expect(host.energyMode.value, EnergyMode.saver);

    // Radar.
    await tester.tap(find.byTooltip('Radar'));
    await tester.pump();
    expect(find.text('Dispositivo abcd1234'), findsOneWidget);
    expect(find.text('1 se acerca'), findsOneWidget);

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

    // Módulos.
    await tester.tap(find.byTooltip('Módulos'));
    await tester.pump();
    expect(find.text('Módulos'), findsWidgets);
  });
}
