import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/modules/intel/intel_module.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pruebas de cooperación: eventos de varios módulos → alertas.
void main() {
  late ModuleHost host;
  late DateTime now;
  late List<Alert> alerts;

  setUp(() async {
    now = DateTime(2026, 12, 16, 18);
    host = ModuleHost(modules: [IntelModule()], clock: () => now);
    alerts = [];
    host.bus.on<Alert>().listen(alerts.add);
    await host.startAll();
  });

  tearDown(() => host.dispose());

  PressureTrend trend(double change, {int minutes = 90}) =>
      PressureTrend(source: 't', at: now, currentHPa: 1005, changePer3h: change, windowMinutes: minutes);

  test('caída de presión → alerta de tormenta, con nivel según intensidad', () async {
    host.bus.publish(trend(-1));
    await pumpEventQueue();
    expect(alerts, isEmpty);

    host.bus.publish(trend(-6.5));
    await pumpEventQueue();
    expect(alerts.single.ruleId, 'storm');
    expect(alerts.single.level, AlertLevel.critical);
  });

  test('no repite la misma alerta durante su enfriamiento', () async {
    host.bus.publish(trend(-4));
    host.bus.publish(trend(-4));
    await pumpEventQueue();
    expect(alerts.length, 1);

    now = now.add(const Duration(hours: 2));
    host.bus.publish(trend(-4));
    await pumpEventQueue();
    expect(alerts.length, 2);
  });

  test('batería que se agota en < 2 h → aviso', () async {
    host.bus.publish(BatteryForecast(source: 't', at: now, level: 20, percentPerHour: 15, minutesToEmpty: 60));
    await pumpEventQueue();
    expect(alerts.single.ruleId, 'battery_low');
    expect(alerts.single.body, contains('19:00'));
  });

  test('tres dispositivos acercándose a la vez → aviso de grupo', () async {
    for (final k in ['a', 'b', 'c']) {
      host.bus.publish(ProximityDetected(source: 't', at: now, key: k, rssi: -75, distanceM: 40, approaching: true));
    }
    await pumpEventQueue();
    expect(alerts.map((a) => a.ruleId), contains('approach_group'));
  });

  test('un dispositivo que se aleja no genera alerta', () async {
    host.bus.publish(ProximityDetected(source: 't', at: now, key: 'a', rssi: -60, distanceM: 2, approaching: false));
    await pumpEventQueue();
    expect(alerts, isEmpty);
  });
}
