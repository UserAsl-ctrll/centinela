import 'dart:async';

import 'package:centinela/core/events.dart';
import 'package:centinela/core/key_value_store.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/watch.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:centinela/modules/watch/part.dart';
import 'package:centinela/modules/watch/watch_module.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 23, 12);

class _Source implements Collector {
  _Source(this.id, this.run);
  @override
  final String id;
  final Future<List<Observation>> Function() run;
  @override
  Speed get speed => Speed.fast;
  @override
  bool get heavy => false;
  @override
  List<IntelSource> get sources => const [];
  @override
  Future<List<Observation>> collect(CollectContext c) => run();
}

class _Part implements WatchPart {
  _Part(this.collectors, this.body);
  @override
  String get id => 'pieza';
  @override
  final List<Collector> collectors;
  final Future<void> Function(WatchRun run) body;
  @override
  Future<void> analyze(WatchRun run) => body(run);
}

IntelAlert alert(String key, WatchRun run) =>
    IntelAlert(source: 't', at: run.now, key: key, priority: IntelPriority.p1, title: key, what: 'w', why: const [], level: 1);

void main() {
  test('una vuelta cortada por tardar ya no publica ni avisa cuando por fin acaba', () async {
    final gate = Completer<void>();
    var calls = 0;
    final m = WatchModule(
      autoStart: false,
      cycleCap: const Duration(milliseconds: 50),
      net: FakeWatchNet(),
      parts: [
        _Part([_Source('a', () async => const [])], (run) async {
          if (calls++ != 1) return; // la primera es la de arranque
          await gate.future;
          run
            ..alert(alert('tarde', run))
            ..publish(WatchRefresh(source: 'vieja', at: run.now));
        }),
      ],
    );
    final host = ModuleHost(modules: [m], clock: () => now);
    final alerts = <Alert>[];
    final work = <bool>[];
    host.bus.on<Alert>().listen(alerts.add);
    host.bus.on<VigilWork>().listen((w) => work.add(w.busy));
    await host.startAll();
    await m.cycle(force: true);
    await pumpEventQueue();
    expect(m.stuckCycles, 1);
    expect(work, [true, false], reason: 'se suelta el móvil aunque la vuelta siga colgada');
    gate.complete();
    await pumpEventQueue();
    expect(alerts, isEmpty);
    expect(m.store.alerted, isEmpty);
    expect(host.blackboard.latest<WatchRefresh>(), isNull);
    await host.dispose();
  });

  test('una pieza del análisis que falla deja rastro en la salud', () async {
    var fail = true;
    final m = WatchModule(
      autoStart: false,
      net: FakeWatchNet(),
      parts: [
        _Part([_Source('a', () async => const [])], (run) async {
          if (fail) throw StateError('dato raro');
        }),
      ],
    );
    final host = ModuleHost(modules: [m], clock: () => now);
    await host.startAll();
    await m.cycle(force: true);
    await pumpEventQueue();
    final h = host.blackboard.latest<SourceHealthReport>()!;
    expect(h.parts['pieza']!.lastError, contains('dato raro'));
    fail = false;
    await m.cycle(force: true);
    await pumpEventQueue();
    expect(host.blackboard.latest<SourceHealthReport>()!.parts, isEmpty);
    await host.dispose();
  });

  test('las marcas de «ya avisado» se guardan al momento: tras un cierre no repite', () async {
    final marks = MemoryStore();
    WatchModule build() => WatchModule(
      autoStart: false,
      net: FakeWatchNet(),
      marks: marks,
      parts: [_Part(const [], (run) async => run.alert(alert('k', run)))],
    );
    final host = ModuleHost(modules: [build()], clock: () => now);
    final first = <Alert>[];
    host.bus.on<Alert>().listen(first.add);
    await host.startAll();
    await pumpEventQueue();
    expect(first, hasLength(1));
    // La app muere sin guardar el estado grande (que va cada diez minutos).
    final host2 = ModuleHost(modules: [build()], clock: () => now);
    final second = <Alert>[];
    host2.bus.on<Alert>().listen(second.add);
    await host2.startAll();
    await pumpEventQueue();
    expect(second, isEmpty);
    await host.dispose();
    await host2.dispose();
  });

  test('sin internet no se castiga a las fuentes: al volver se prueban enseguida', () async {
    var t = now;
    var online = false;
    var calls = 0;
    Future<List<Observation>> get() async {
      calls++;
      if (!online) throw const WatchNetError('Sin conexión');
      return const [];
    }

    final m = WatchModule(
      autoStart: false,
      net: FakeWatchNet(),
      parts: [
        _Part([for (final i in ['a', 'b', 'c']) _Source(i, get)], (_) async {}),
      ],
    );
    final host = ModuleHost(modules: [m], clock: () => t);
    await host.startAll();
    for (var i = 0; i < 6; i++) {
      await m.cycle();
      t = t.add(const Duration(minutes: 31));
    }
    expect(calls, 18, reason: 'en cada vuelta se vuelve a intentar, sin alargar la espera');
    online = true;
    await m.cycle();
    expect(m.store.health['a']!.lastOk, t);
    await host.dispose();
  });
}
