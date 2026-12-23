import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/key_value_store.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/news.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/core/warning.dart';
import 'package:centinela/core/watch.dart' show Bloc, BriefContribution;
import 'package:centinela/modules/situation/situation_module.dart';
import 'package:flutter_test/flutter_test.dart';

var now = DateTime.utc(2026, 12, 23, 12);
var _n = 0;

NewsStory story(List<(String, String)> refs, {int minutes = 30, Bloc bloc = Bloc.euNato}) => NewsStory(
  id: 's${_n++}',
  title: refs.first.$2,
  topic: NewsTopic.other,
  reach: NewsReach.world,
  score: 1,
  refs: [
    for (final (o, t) in refs)
      NewsRef(id: 'r${_n++}', outlet: o, title: t, at: now.subtract(Duration(minutes: minutes)), bloc: bloc),
  ],
);

NewsBoard board(List<NewsStory> s) => NewsBoard(source: 'watch', at: now, stories: s, home: 'Bélgica', headlines: 40);

void main() {
  late ModuleHost host;
  late SituationModule m;
  final store = MemoryStore();
  Future<void> boot({KeyValueStore? s}) async {
    m = SituationModule(store: s ?? MemoryStore(), autoStart: false);
    host = ModuleHost(modules: [m], clock: () => now);
    await host.startAll();
  }

  EventBus bus() => host.bus;
  setUp(() => now = DateTime.utc(2026, 12, 23, 12));
  tearDown(() => host.dispose());

  test('de las noticias salen situaciones, no noticias; lo leído y lo que entra son números reales', () async {
    await boot();
    bus().publish(
      board([
        story([('BBC', 'Undersea cable cut between Finland and Germany'), ('NPR', 'Finland probes damaged undersea cable in Baltic Sea')]),
        story([('BBC', 'Estonia says GPS jamming hits flights over Baltic Sea')]),
        story([('BBC', 'Actor dies aged 90'), ('NPR', 'Hollywood actor dies')]),
        story([('BBC', 'Late goal wins the football cup')]),
      ]),
    );
    await pumpEventQueue();
    final b = m.evaluate()!;
    expect(b.situations.single.title, 'Presión sobre el flanco este de Europa');
    expect(b.read, 40);
    expect(b.kept, 3);
    expect(m.failed, isEmpty);
    await pumpEventQueue();
    final brief = host.blackboard.latest<BriefContribution>()!;
    expect(brief.items.single.text, startsWith('Presión sobre el flanco este'));
    expect(host.blackboard.recent<Alert>(), isEmpty, reason: 'avisar es cosa del mostrador');
  });

  test('lo guardado sale al arrancar, con su fecha y su id', () async {
    await boot(s: store);
    bus().publish(board([story([('BBC', 'Undersea cable cut between Finland and Germany')])]));
    await pumpEventQueue();
    final before = m.evaluate()!;
    await pumpEventQueue();
    await host.dispose();
    now = now.add(const Duration(hours: 5));
    await boot(s: store);
    await pumpEventQueue();
    final b = host.blackboard.latest<SituationBoard>()!;
    expect(b.at, before.at, reason: 'no se hace pasar lo viejo por nuevo');
    expect(b.situations.single.id, before.situations.single.id);
  });

  test('las señales de otras capas y la cobertura entran por la pizarra', () async {
    await boot();
    bus()
      ..publish(
        StrategicSignal(
          source: 'watch',
          at: now,
          id: 'rad:1',
          domain: SituationDomain.cbrn,
          places: const {'BE'},
          evidence: SituationEvidence(id: 'rad:1:3', kind: EvidenceKind.measurement, origin: 'Telerad', title: 'Más radiación de lo normal', at: now),
        ),
      )
      ..publish(
        CoverageBoard(
          source: 'desk',
          at: now,
          layers: [LayerCoverage(domain: SituationDomain.cbrn, expected: 3, alive: 0, blindSince: now)],
        ),
      );
    await pumpEventQueue();
    final b = m.evaluate()!;
    expect(b.situations.single.domain, SituationDomain.cbrn);
    expect(b.situations.single.tier.index, lessThan(ActionTier.act.index));
    expect(b.blind.single.domain, SituationDomain.cbrn);
    expect(b.situations.single.unseen.last, contains('a ciegas'));
  });

  test('un aviso rojo de tu zona es emergencia oficial y se acaba cuando la fuente lo retira', () async {
    await boot();
    WorldSnapshot world(List<WorldItem> items) => WorldSnapshot(
      source: 'osint',
      at: now,
      items: items,
      feeds: const [WorldFeedStatus(id: 'cap', name: 'Avisos', ok: true)],
      index: 0,
      trend: WorldTrend.steady,
      checkedAt: now,
      home: (code: 'BE', name: 'Bélgica'),
    );
    bus().publish(
      world([
        WorldItem(id: 'cap:1', feed: 'cap', hazard: WorldHazard.wind, level: WorldLevel.critical, title: 'Viento extremo', at: now, country: 'BE'),
      ]),
    );
    await pumpEventQueue();
    expect(m.evaluate()!.situations.single.tier, ActionTier.official);
    bus().publish(world(const []));
    await pumpEventQueue();
    final b = m.evaluate()!;
    expect(b.situations, isEmpty);
    expect(b.closed, hasLength(1));
  });

  test('las señales de guerra entran solo si convergen, y en Vigilar', () async {
    await boot();
    WarningCountry c(String code, List<WarningDim> dims) => WarningCountry(
      code: code,
      name: code,
      indicators: [for (final d in dims) WarningIndicator(dim: d, label: 'x')],
    );
    bus().publish(
      WarningBoard(
        source: 'osint',
        at: now,
        countries: [
          c('TR', [WarningDim.military, WarningDim.legal, WarningDim.diplomatic]),
          c('ZA', [WarningDim.social, WarningDim.information]),
        ],
      ),
    );
    await pumpEventQueue();
    final s = m.evaluate()!.situations.single;
    expect(s.places, {'TR'});
    expect(s.tier, ActionTier.watch);
  });
}
