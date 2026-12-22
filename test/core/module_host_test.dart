import 'dart:async';

import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/module.dart';
import 'package:centinela/core/module_host.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeModule implements SurvivalModule {
  _FakeModule(this.id, {this.available = true, this.throwOnStart = false});
  @override
  final String id;
  final bool available;
  final bool throwOnStart;
  bool started = false;

  @override
  String get name => id;
  @override
  String get description => '';
  @override
  EnergyCost get energyCost => EnergyCost.low;
  @override
  Future<Availability> checkAvailability() async =>
      available ? const Availability.ok() : const Availability.unavailable('sin hardware');
  @override
  Future<void> start(ModuleContext ctx) async {
    if (throwOnStart) throw StateError('boom');
    started = true;
  }

  @override
  Future<void> stop() async => started = false;
}

class _FlakyModule extends _FakeModule {
  _FlakyModule(super.id);
  bool fail = true;
  @override
  Future<void> start(ModuleContext ctx) async {
    if (fail) throw StateError('pasajero');
    started = true;
  }
}

class _SlowModule extends _FakeModule {
  _SlowModule(super.id);
  final gate = Completer<void>();
  @override
  Future<Availability> checkAvailability() async {
    await gate.future; // un permiso sin contestar, un almacén que no responde…
    return const Availability.ok();
  }
}

void main() {
  test('un módulo sin hardware o que falla no impide arrancar al resto', () async {
    final ok = _FakeModule('ok');
    final host = ModuleHost(
      modules: [_FakeModule('nohw', available: false), _FakeModule('broken', throwOnStart: true), ok],
    );
    await host.startAll();

    expect(ok.started, isTrue);
    expect(host.status.value['ok']!.state, ModuleState.running);
    expect(host.status.value['nohw']!.state, ModuleState.unavailable);
    expect(host.status.value['nohw']!.message, 'sin hardware');
    expect(host.status.value['broken']!.state, ModuleState.error);
    await host.dispose();
  });

  test('un módulo colgado no impide arrancar a los de detrás', () async {
    final slow = _SlowModule('lento');
    final after = _FakeModule('mundo');
    final host = ModuleHost(modules: [slow, after], startPatience: const Duration(milliseconds: 50));
    await host.startAll();

    expect(after.started, isTrue);
    expect(host.status.value['mundo']!.state, ModuleState.running);
    expect(host.status.value['lento']!.state, ModuleState.idle);

    slow.gate.complete(); // cuando por fin responde, arranca
    await pumpEventQueue();
    expect(slow.started, isTrue);
    expect(host.status.value['lento']!.state, ModuleState.running);
    await host.dispose();
  });

  test('un módulo que falló se vuelve a intentar solo', () async {
    var t = DateTime(2026);
    final flaky = _FlakyModule('flaky');
    final host = ModuleHost(modules: [flaky], clock: () => t);
    await host.startAll();
    expect(host.status.value['flaky']!.state, ModuleState.error);

    flaky.fail = false;
    t = t.add(const Duration(minutes: 11));
    await host.retryFailed();
    expect(host.status.value['flaky']!.state, ModuleState.running);
    await host.dispose();
  });

  test('pasa a ahorro con batería baja y vuelve a patrulla al cargar', () async {
    final host = ModuleHost(modules: []);
    final at = DateTime(2026);
    host.bus.publish(BatteryStatus(source: 't', at: at, level: 15, charging: false));
    await pumpEventQueue();
    expect(host.energyMode.value, EnergyMode.saver);

    host.bus.publish(BatteryStatus(source: 't', at: at, level: 15, charging: true));
    await pumpEventQueue();
    expect(host.energyMode.value, EnergyMode.patrol);
    await host.dispose();
  });

  test('si el usuario elige el modo, la política automática no lo pisa', () async {
    final host = ModuleHost(modules: []);
    host.setEnergyMode(EnergyMode.patrol);
    host.bus.publish(BatteryStatus(source: 't', at: DateTime(2026), level: 5, charging: false));
    await pumpEventQueue();
    expect(host.energyMode.value, EnergyMode.patrol);
    await host.dispose();
  });

  test('la pizarra guarda el último evento por tipo y el historial', () async {
    final host = ModuleHost(modules: []);
    final t = DateTime(2026);
    host.bus.publish(PressureSample(source: 't', at: t, hPa: 1000));
    host.bus.publish(PressureSample(source: 't', at: t.add(const Duration(minutes: 1)), hPa: 1001));
    await pumpEventQueue();
    expect(host.blackboard.latest<PressureSample>()!.hPa, 1001);
    expect(host.blackboard.recent<PressureSample>().length, 2);
    expect(
      host.blackboard
          .recent<PressureSample>(since: const Duration(seconds: 30), now: t.add(const Duration(minutes: 1)))
          .length,
      1,
    );
    await host.dispose();
  });

  test('la pizarra limita el historial por tipo: el radar no expulsa alertas', () async {
    final bus = EventBus();
    final board = Blackboard(bus, historyPerType: 50);
    final t = DateTime(2026);
    bus.publish(Alert(source: 't', at: t, ruleId: 'r', level: AlertLevel.warning, title: 'a', body: 'b'));
    for (var i = 0; i < 1000; i++) {
      bus.publish(ProximityDetected(source: 't', at: t, key: 'k$i', rssi: -60, distanceM: 5, approaching: false));
    }
    await Future<void>.delayed(Duration.zero);
    expect(board.recent<Alert>().length, 1);
    expect(board.recent<ProximityDetected>().length, 50);
    expect(board.recent<ProximityDetected>().first.key, 'k999'); // el más nuevo primero
    board.dispose();
  });
}
