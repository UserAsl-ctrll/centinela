import 'package:centinela/app/registry.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/key_value_store.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/modules/desk/desk_module.dart';
import 'package:flutter_test/flutter_test.dart';

final t0 = DateTime.utc(2026, 12, 23, 10);

class _BrokenStore implements KeyValueStore {
  @override
  Future<String?> read(String key) async => throw StateError('disco');
  @override
  Future<void> write(String key, String? value) async => throw StateError('disco');
}

void main() {
  Alert kev(int i, {bool bypass = false}) => Alert(
    source: 'watch',
    at: t0,
    ruleId: 'watch:dims:kev:$i',
    level: AlertLevel.warning,
    title: 'Fallo $i',
    body: 'b',
    official: true,
    bypass: bypass,
  );

  Future<(ModuleHost, DeskModule, List<AlertDelivery>)> boot(KeyValueStore store, DateTime Function() clock) async {
    final m = DeskModule(store: store, local: (t) => t);
    final host = ModuleHost(modules: [m], clock: clock);
    final out = <AlertDelivery>[];
    host.bus.on<AlertDelivery>().listen(out.add);
    await host.startAll();
    return (host, m, out);
  }

  test('es el único que entrega: cinco avisos, cierre de la app, y al día siguiente sale la cola', () async {
    final store = MemoryStore();
    var now = t0;
    final (host, _, out) = await boot(store, () => now);
    for (var i = 0; i < 5; i++) {
      host.bus.publish(kev(i));
    }
    await pumpEventQueue();
    expect(out.map((d) => d.sound), [true, true, true, false, false]);
    for (final d in [...out]) {
      host.bus.publish(DeliveryShown(source: 'background', at: now, id: d.id, deliveredAt: d.at));
    }
    await pumpEventQueue();
    // Sin parar nada: la app muere de golpe. Todo tenía que estar ya guardado.
    now = DateTime.utc(2026, 12, 24, 9);
    final (host2, _, out2) = await boot(store, () => now);
    await pumpEventQueue();
    expect(out2.single.body, 'Fallo 3 · Fallo 4');
    expect((out2.single.sound, out2.single.queued), (true, true));
    host2.bus.publish(kev(0));
    await pumpEventQueue();
    expect(out2, hasLength(1), reason: 'lo ya dicho no se repite');
    final score = host2.blackboard.latest<ActionScore>()!;
    expect(score.sounded, 5);
    await host.dispose();
    await host2.dispose();
  });

  test('sin poder leer ni guardar, avisa igual', () async {
    final (host, _, out) = await boot(_BrokenStore(), () => t0);
    host.bus
      ..publish(kev(1))
      ..publish(kev(2, bypass: true));
    await pumpEventQueue();
    expect(out, hasLength(2));
    expect(out.first.immediate, isTrue, reason: 'lo inmediato no espera al disco');
    await host.dispose();
  });

  test('publica qué se ve y qué no desde el principio', () async {
    var now = t0;
    final (host, m, _) = await boot(MemoryStore(), () => now);
    await pumpEventQueue();
    expect(host.blackboard.latest<CoverageBoard>()!.layers, isNotEmpty);
    now = t0.add(const Duration(hours: 1));
    host.bus.publish(VigilTick(source: 't', at: now));
    await pumpEventQueue();
    await m.idle;
    expect(host.blackboard.latest<CoverageBoard>()!.blind, isNotEmpty);
    await host.dispose();
  });

  test('en la app, el mostrador arranca antes que nadie que diga algo y el segundo plano el último', () {
    final ids = [for (final m in buildModules()) m.id];
    // La copia va delante porque escribe lo recuperado antes de que los demás
    // lean lo suyo; no publica nada que el mostrador tenga que oír.
    expect(ids.take(2), ['backup', 'desk']);
    expect(ids.last, 'background');
  });
}
