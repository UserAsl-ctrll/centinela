import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/sanctions.dart';
import 'package:centinela/core/watch.dart';
import 'package:centinela/modules/watch/alerts.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:centinela/modules/watch/part.dart';
import 'package:centinela/modules/watch/store.dart';
import 'package:centinela/modules/watch/watch_module.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 20, 12);

class _Fake implements Collector {
  _Fake(this.id, this.speed, {this.fail = false});
  @override
  final String id;
  @override
  final Speed speed;
  final bool fail;
  var calls = 0;
  @override
  bool get heavy => speed == Speed.heavy;
  @override
  List<IntelSource> get sources => [
    IntelSource(id: id, name: id, bloc: Bloc.intl, kind: WatchSourceKind.osint, reliability: Reliability.c, url: 'https://x'),
  ];
  @override
  Future<List<Observation>> collect(CollectContext c) async {
    calls++;
    if (fail) throw const WatchNetError('caída');
    return [Observation(id: '$id:${c.now.millisecondsSinceEpoch}', sourceId: id, at: c.now, title: 'hola', dimension: Dimension.world)];
  }
}

class _Part implements WatchPart {
  _Part(this.collectors);
  @override
  String get id => 'p';
  @override
  final List<Collector> collectors;
  final runs = <WatchRun>[];
  @override
  Future<void> analyze(WatchRun run) async {
    runs.add(run);
    if (run.fresh.isNotEmpty) {
      run.alert(
        IntelAlert(source: 'p', at: run.now, key: 'k', priority: IntelPriority.p1, title: 'T', what: 'W', why: const ['x'], level: 1),
      );
    }
  }
}

void main() {
  test('las sanciones de la UE bloquean dominios y subdominios antes de la red', () async {
    expect(EuSanctions.isBlockedUrl('https://www.rt.com/news/1'), isTrue);
    expect(EuSanctions.isBlockedUrl('https://de.rt.com/x'), isTrue);
    expect(EuSanctions.isBlockedUrl('https://ria.ru/a'), isTrue);
    expect(EuSanctions.isBlockedUrl('https://tass.com/politics'), isFalse);
    expect(EuSanctions.isBlockedUrl('https://art.com'), isFalse, reason: 'no por sufijo de texto');
    final net = FakeWatchNet({'https://sputnikglobe.com': 'x'});
    await expectLater(net.text(Uri.parse('https://sputnikglobe.com/a')), throwsA(isA<WatchNetError>()));
    expect(net.requested, isEmpty);
  });

  test('el almacén deduplica, cuenta por días, recorta y vuelve igual tras guardarse', () {
    final s = WatchStore();
    final o = Observation(id: 'a', sourceId: 's', at: now, title: 't', dimension: Dimension.eastFlank, countries: const {'PL'}, tags: const {'14'}, values: const {'n': 3});
    expect(s.add([o, o]), hasLength(1));
    s.bump('gdelt:FR:14', now);
    s.bump('gdelt:FR:14', now, 2);
    s.put('gps', now, 5, keepMax: true);
    s.put('gps', now, 3, keepMax: true);
    s.setPart('east', {'x': 1});
    s.alerted['k'] = (level: 2, at: now);
    final back = WatchStore.decode(s.encode());
    expect(back.observation('a')!.countries, {'PL'});
    expect(back.observation('a')!.values['n'], 3);
    expect(back.daily('gdelt:FR:14', now, now), [3]);
    expect(back.daily('gps', now.subtract(const Duration(days: 1)), now), [null, 5]);
    expect(back.part('east'), {'x': 1});
    expect(back.alerted['k']!.level, 2);
    back.prune(now.add(const Duration(days: 8)));
    expect(back.length, 0);
  });

  // El cupo de P1 ya no vive aquí sino en el mostrador (test/desk): la mesa
  // daba por avisado lo que pasaba del cupo sin que hubiera sonado nunca.
  test('la mesa: histéresis, todo lo importante pasa al mostrador y P2 se queda en la lista', () {
    final s = WatchStore();
    final out = <AppEvent>[];
    var marks = 0;
    final d = AlertDesk(store: s, publish: out.add, onMark: () => marks++);
    IntelAlert a(String k, IntelPriority p, {int level = 1}) =>
        IntelAlert(source: 't', at: now, key: k, priority: p, title: k, what: 'w', why: const [], level: level);
    expect(d.propose(a('a', IntelPriority.p1)), isTrue);
    expect(d.propose(a('a', IntelPriority.p1)), isFalse, reason: 'mismo nivel');
    expect(d.propose(a('a', IntelPriority.p1, level: 2)), isTrue, reason: 'sube');
    expect(d.propose(a('b', IntelPriority.p1)), isTrue, reason: 'el cupo lo lleva el mostrador');
    expect(d.propose(a('c', IntelPriority.p0)), isTrue);
    expect(d.propose(a('d', IntelPriority.p2)), isFalse);
    expect(out.whereType<Alert>().map((x) => x.ruleId), ['watch:a', 'watch:a', 'watch:b', 'watch:c']);
    expect(marks, 5, reason: 'cada marca se guarda al momento');
    expect(out.whereType<IntelAlert>(), hasLength(5));
  });

  test('el módulo recoge por ritmos, apunta la salud, analiza y guarda', () async {
    final fast = _Fake('rapida', Speed.fast);
    final heavy = _Fake('pesada', Speed.heavy);
    final bad = _Fake('rota', Speed.medium, fail: true);
    final part = _Part([fast, heavy, bad]);
    final disk = MemoryWatchDisk();
    var t = now;
    final m = WatchModule(parts: [part], net: FakeWatchNet(), disk: disk, autoStart: false);
    final host = ModuleHost(modules: [m], clock: () => t);
    await host.startAll();
    expect(part.runs, hasLength(1), reason: 'analiza lo guardado al arrancar');
    await m.cycle();
    expect((fast.calls, heavy.calls, bad.calls), (1, 1, 1));
    expect(m.store.health['rota']!.failures, 1);
    expect(host.blackboard.latest<IntelAlert>()!.key, 'k');
    expect(host.blackboard.latest<SourceHealthReport>()!.sources, hasLength(3));
    expect(disk.data, isNotNull);
    t = now.add(const Duration(minutes: 20));
    await m.cycle();
    expect((fast.calls, heavy.calls, bad.calls), (2, 1, 1), reason: 'la rota espera el doble');
    t = now.add(const Duration(hours: 2, minutes: 1));
    await m.cycle();
    expect(bad.calls, 2);
    await m.cycle(force: true);
    expect(heavy.calls, 1, reason: 'lo pesado solo en vuelta completa');
    await m.cycle(force: true, full: true);
    expect(heavy.calls, 2);
    // Modo vigilancia: lo rápido cada 5 min.
    host.bus.publish(WatchVigilance(source: 't', at: t, on: true));
    await pumpEventQueue();
    final before = fast.calls;
    t = t.add(const Duration(minutes: 6));
    await m.cycle();
    expect(fast.calls, greaterThan(before));
    expect(m.store.part('vigil'), isTrue);
    await host.dispose();
  });
}
