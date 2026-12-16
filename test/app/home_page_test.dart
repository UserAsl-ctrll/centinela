import 'package:centinela/app/home_page.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('las tres pantallas pintan datos reales del bus', (tester) async {
    final host = ModuleHost(modules: []);
    await tester.pumpWidget(MaterialApp(home: HomePage(host: host)));

    final now = DateTime.now();
    host.bus
      ..publish(PressureSample(source: 't', at: now, hPa: 1008.4))
      ..publish(BatteryStatus(source: 't', at: now, level: 64, charging: false))
      ..publish(ProximityDetected(source: 't', at: now, key: 'abcd1234', rssi: -70, distanceM: 2.8, approaching: true))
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

    expect(find.text('1008.4 hPa'), findsOneWidget);
    expect(find.text('64 %'), findsOneWidget);
    expect(find.text('El tiempo va a empeorar'), findsOneWidget);

    await tester.tap(find.text('Radar'));
    await tester.pump();
    expect(find.text('Dispositivo abcd1234'), findsOneWidget);

    await tester.tap(find.text('Módulos'));
    await tester.pump();

    await tester.tap(find.text('Ahorro'));
    await tester.pump();
    expect(host.energyMode.value, EnergyMode.saver);
  });
}
