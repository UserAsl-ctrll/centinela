import 'package:centinela/core/alert_prefs.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/watch.dart';
import 'package:centinela/core/watch_brief.dart';
import 'package:centinela/modules/watch/brief/brief_part.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:centinela/modules/watch/part.dart';
import 'package:centinela/modules/watch/watch_module.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/situation_demo.dart';

final t0 = DateTime.utc(2026, 12, 21, 8);

BriefItem item(BriefSection s, String text, {double w = 0.5, Bloc? bloc}) =>
    BriefItem(section: s, text: text, at: t0, weight: w, bloc: bloc);

class _Feeder implements WatchPart {
  _Feeder(this.items);
  List<BriefItem> items;
  @override
  String get id => 'feeder';
  @override
  List<Collector> get collectors => const [];
  @override
  Future<void> analyze(WatchRun run) async =>
      run.publish(BriefContribution(source: 't', at: run.now, part: id, items: items));
}

void main() {
  test('ensambla: orden por peso, sin repetidos, límites, voces con el mismo espacio y lo esencial', () {
    final s = Briefing.assemble([
      BriefContribution(
        source: 't',
        at: t0,
        part: 'a',
        items: [
          item(BriefSection.eastFlank, 'Dron ruso en Polonia', w: 0.9),
          item(BriefSection.eastFlank, 'dron ruso en polonia!', w: 0.8),
          for (var i = 0; i < 10; i++) item(BriefSection.eastFlank, 'GPS $i', w: 0.3),
          item(BriefSection.belgium, 'Huelga en Francia', w: 0.7),
          item(BriefSection.voices, 'Kremlin: A', w: 0.6, bloc: Bloc.russia),
          item(BriefSection.voices, 'TASS: B', bloc: Bloc.russia),
          item(BriefSection.voices, 'Xinhua: C', bloc: Bloc.china),
          item(BriefSection.offRadar, 'Robot nuevo', w: 0.4),
        ],
      ),
    ]);
    expect(s[BriefSection.eastFlank]!.first.text, 'Dron ruso en Polonia');
    expect(s[BriefSection.eastFlank], hasLength(6));
    expect(s[BriefSection.voices]!.map((i) => i.text), ['Kremlin: A', 'Xinhua: C']);
    expect(s[BriefSection.essentials]!.map((i) => i.text), ['Dron ruso en Polonia', 'Huelga en Francia']);
    expect(Briefing.edition(DateTime(2026, 12, 21, 6)), '2026-12-20', reason: 'antes de las 7, el de ayer');
  });

  test('el briefing se publica, marca lo nuevo frente a ayer y avisa una vez al día', () async {
    final feeder = _Feeder([item(BriefSection.belgium, 'Huelga en Francia', w: 0.8)]);
    var t = t0;
    final m = WatchModule(parts: [feeder, BriefPart(local: (x) => x)], net: FakeWatchNet(), autoStart: false);
    final host = ModuleHost(modules: [m], clock: () => t);
    await host.startAll();
    await pumpEventQueue();
    await m.cycle();
    await pumpEventQueue();
    final b1 = host.blackboard.latest<DailyBriefing>()!;
    expect(b1.edition, '2026-12-21');
    expect(b1.of(BriefSection.essentials).single.text, 'Huelga en Francia');
    expect(b1.newSinceYesterday, isEmpty, reason: 'sin ayer no hay comparación');
    final alerts = host.blackboard.recent<Alert>().where((a) => a.ruleId.startsWith('watch:brief'));
    expect(alerts, hasLength(1));

    // Día siguiente: algo nuevo.
    t = t0.add(const Duration(days: 1));
    feeder.items = [item(BriefSection.belgium, 'Huelga en Francia', w: 0.8), item(BriefSection.belgium, 'Apagón en Lille', w: 0.9)];
    await m.cycle(force: true);
    await pumpEventQueue();
    final b2 = host.blackboard.latest<DailyBriefing>()!;
    expect(b2.edition, '2026-12-22');
    final fresh = b2.of(BriefSection.belgium).where(b2.isNew).map((i) => i.text);
    expect(fresh, ['Apagón en Lille']);
    await m.cycle(force: true);
    await pumpEventQueue();
    expect(host.blackboard.recent<Alert>().where((a) => a.ruleId.startsWith('watch:brief')), hasLength(2));
    await host.dispose();
  });

  test('el resumen espera a la hora que pides y sale de las situaciones, no de los titulares', () async {
    final feeder = _Feeder([item(BriefSection.belgium, 'Huelga en Francia', w: 0.8)]);
    var t = t0;
    final m = WatchModule(parts: [feeder, BriefPart(local: (x) => x)], net: FakeWatchNet(), autoStart: false);
    final host = ModuleHost(modules: [m], clock: () => t);
    host.bus
      ..publish(AlertPrefs(source: 'ui', at: t, briefHour: 10))
      ..publish(SituationDemo.board(t, situations: [SituationDemo.storm(t)]));
    await pumpEventQueue();
    await host.startAll();
    await m.cycle();
    await pumpEventQueue();
    Iterable<Alert> alerts() => host.blackboard.recent<Alert>().where((a) => a.ruleId.startsWith('watch:brief'));
    expect(alerts(), isEmpty, reason: 'son las 8 y se pidió a las 10');
    t = t0.add(const Duration(hours: 2));
    await m.cycle(force: true);
    await pumpEventQueue();
    expect(alerts().single.title, 'Resumen de la mañana');
    expect(alerts().single.body, contains('Temporal de viento'));
    expect(alerts().single.body, isNot(contains('Huelga')));
    await host.dispose();
  });
}
