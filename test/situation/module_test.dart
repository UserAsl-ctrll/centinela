import 'dart:convert';
import 'dart:io';

import 'package:centinela/core/channels.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/key_value_store.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/news.dart';
import 'package:centinela/core/now.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/core/situations.dart';
import 'package:centinela/core/warning.dart';
import 'package:centinela/core/watch.dart' show Bloc, BriefContribution, EventType, WatchSourceKind;
import 'package:centinela/core/watch_east.dart';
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

  test('«Ahora mismo»: una fila por suceso, con su clase, sus fuentes y su situación', () async {
    await boot();
    bus().publish(
      board([
        story([('BBC', 'Undersea cable cut between Finland and Germany'), ('NPR', 'Finland probes damaged undersea cable in Baltic Sea')]),
        story([('El País', 'Un ciberataque paraliza varios hospitales en Alemania')]),
        story([('BBC', 'Russia launches missile strikes on Kyiv'), ('CNN', 'Missile strikes hit Kyiv, killing three')]),
        story([('BBC', 'Late goal wins the football cup')]),
      ]),
    );
    await pumpEventQueue();
    final b = m.evaluate()!;
    await pumpEventQueue();
    final news = host.blackboard.latest<NowBoard>()!;
    expect({for (final i in news.items) i.kind}, {NowKind.sabotage, NowKind.cyber, NowKind.attack});
    final cable = news.of(NowKind.sabotage).single;
    expect((cable.outlets, cable.trust), (2, NowTrust.same), reason: 'dos medios del mismo entorno no son dos orígenes');
    expect(b.of(cable.situationId!)?.title, 'Presión sobre el flanco este de Europa');
    expect(cable.sources, hasLength(2));
    expect(news.of(NowKind.cyber).single.trust, NowTrust.single);
    expect(news.of(null), hasLength(3));
  });

  test('noticias distintas agrupadas solo por el país se separan', () async {
    await boot();
    bus().publish(
      board([
        story([
          ('El País', 'Bélgica entrega a Italia la defensa aérea del Báltico'),
          ('Ansa', 'Italia informa de un aumento de los ciberataques contra bancos'),
          ('RTBF', 'Italia releva a Bélgica en la defensa aérea del Báltico'),
          ('Il Post', '82 mujeres asesinadas en Italia en 2026'),
        ]),
      ]),
    );
    await pumpEventQueue();
    m.evaluate();
    await pumpEventQueue();
    final news = host.blackboard.latest<NowBoard>()!;
    final air = news.items.firstWhere((i) => i.title.contains('defensa aérea'));
    expect(air.outlets, 2);
    expect(air.sources.where((s) => s.title.contains('bancos') || s.title.contains('mujeres')), isEmpty);
  });

  test('«Ahora mismo»: lo viejo no sale y la misma noticia por dos caminos es una', () async {
    await boot();
    bus().publish(
      board([
        story([('BBC', 'Undersea cable cut between Finland and Germany')], minutes: 60 * 100),
        story([('Infobae', 'Al Jazeera rinde homenaje a un periodista muerto en un ataque con drones en Sudán')]),
        story([('BBC', 'Russia launches missile strikes on Kyiv overnight')]),
        story([('CNN', 'Russia launches missile strikes on Kyiv overnight again')]),
      ]),
    );
    await pumpEventQueue();
    m.evaluate();
    await pumpEventQueue();
    final news = host.blackboard.latest<NowBoard>()!;
    expect(news.items, hasLength(1));
    expect((news.items.single.outlets, news.items.single.sources.length), (2, 2));
  });

  test('un titular de otros países colado en una noticia va por su cuenta y no la encabeza', () async {
    await boot();
    bus().publish(
      board([
        story([
          ('BBC', 'US strikes on Cuba: Trump formally notifies Congress'),
          ('NPR', 'Cuba vows to respond to US air strikes'),
          ('Euronews', 'Ukraine and Russia trade missile strikes despite truce'),
          ('El País', 'Cuba denuncia ante la ONU los ataques de Estados Unidos'),
        ]),
      ]),
    );
    await pumpEventQueue();
    final all = m.evaluate()!;
    final cuba = all.situations.firstWhere((s) => s.places.contains('CU'));
    expect(cuba.places, isNot(contains('UA')));
    expect(cuba.evidence.where((e) => e.title.contains('Ukraine')), isEmpty);
    expect([...all.situations, ...all.weak].expand((s) => s.evidence).where((e) => e.title.contains('Ukraine')), hasLength(1));
  });

  test('un día entero de titulares se queda en unas pocas situaciones estratégicas', () async {
    await boot();
    final gold = jsonDecode(File('test/fixtures/strategic_gold.json').readAsStringSync()) as Map<String, dynamic>;
    final items = (gold['items'] as List).cast<Map<String, dynamic>>();
    bus().publish(
      board([
        for (final (i, j) in items.indexed)
          NewsStory(
            id: 'g$i',
            title: j['title'] as String,
            topic: NewsTopic.other,
            reach: NewsReach.world,
            score: 1,
            refs: [
              NewsRef(
                id: j['id'] as String,
                outlet: 'Medio ${i % 7}',
                title: j['title'] as String,
                at: now.subtract(Duration(minutes: 10 + i * 5)),
                lang: j['lang'] as String,
                bloc: Bloc.values[i % 3],
              ),
            ],
          ),
      ]),
    );
    await pumpEventQueue();
    final b = m.evaluate()!;
    // ignore: avoid_print
    print([
      'UN DÍA: ${b.read} leídos, ${b.kept} entran, ${b.situations.length} situaciones, ${b.weak.length} débiles',
      for (final s in b.situations)
        '  ABIERTA ${s.tier.label} | ${s.title} | alcance ${s.reach} | ${s.domain.label}+${s.also.length} | ${s.evidence.length} pruebas, ${s.origins.length} orígenes',
      for (final s in b.weak) '  débil ${s.title} | ${s.places.join(',')} | ${s.domain.label}',
    ].join('\n'));
    expect(b.situations.length, inInclusiveRange(5, SituationEngine.maxOpen));
    final titles = {for (final s in b.situations) s.title};
    expect(titles, containsAll(['Guerra de Rusia contra Ucrania', 'Presión sobre el flanco este de Europa', 'Irán y el golfo Pérsico']));
    // Nada de deporte, sucesos ni famosos, ni siquiera entre lo débil.
    final shown = {for (final s in [...b.situations, ...b.weak]) for (final e in s.evidence) e.id};
    final trash = [for (final j in items) if (j['in'] == false && shown.contains(j['id'])) j['title']];
    expect(trash.length, lessThanOrEqualTo(3), reason: '$trash');
  });

  test('lo guardado sale al arrancar, con su fecha y su id', () async {
    await boot(s: store);
    bus().publish(
      board([
        story([('BBC', 'Undersea cable cut between Finland and Germany'), ('Le Monde', 'Un câble sous-marin coupé entre la Finlande et l’Allemagne')]),
      ]),
    );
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

  test('el flanco este: lo oficial pesa, la voz rusa se marca y Telegram solo es ruido hasta que se confirma', () async {
    await boot();
    EastIncident i(String id, String source, {bool official = false, Bloc bloc = Bloc.euNato}) => EastIncident(
      id: id,
      at: now.subtract(const Duration(hours: 2)),
      country: 'EE',
      dim: EastDim.incursion,
      type: EventType.incursion,
      title: 'Drone enters Estonian airspace',
      sourceId: id,
      source: source,
      official: official,
      claimantBloc: bloc,
    );
    bus()
      ..publish(
        EastFlankBoard(
          source: 'watch',
          at: now,
          indicators: const [EastIndicator(dim: EastDim.gnss, value: 22, state: EastState.elevated, unit: '%')],
          incidents: [i('a', 'Ministerio de Defensa de Estonia', official: true), i('b', 'TASS', bloc: Bloc.russia)],
        ),
      )
      ..publish(
        ChannelFeed(
          source: 'channels',
          at: now,
          posts: const [],
          channels: const [],
          hotspots: const [Hotspot(place: 'Narva', point: GeoPoint(59.37, 28.19), recent: 9, usual: 1, channels: 4)],
        ),
      );
    await pumpEventQueue();
    final b = m.evaluate()!;
    final s = b.situations.single;
    expect(s.kinds, containsAll([EvidenceKind.official, EvidenceKind.measurement]));
    expect(s.origins, isNot(contains('TASS')));
    expect(s.evidence.where((e) => e.interested).single.outlet, 'TASS');
    expect(s.tier, ActionTier.watch, reason: 'pasa en Europa, pero no te pide nada');
    expect(b.situations.expand((x) => x.evidence).where((e) => e.kind == EvidenceKind.social).length, lessThanOrEqualTo(1));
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

  test('un comunicado de empresa o de gobierno son palabras; un organismo, un origen propio; el especialista pone la capa', () async {
    await boot();
    NewsRef r(String id, String outlet, String title, {WatchSourceKind kind = WatchSourceKind.media, String? stake, Set<SituationDomain> layers = const {}}) =>
        NewsRef(id: id, outlet: outlet, title: title, at: now, kind: kind, stake: stake, layers: layers);
    final refs = [
      r('a', 'Elia', 'Russia sabotage against Belgium and Germany power grid ruled out', kind: WatchSourceKind.company, stake: 'company', layers: const {SituationDomain.energy}),
      r('b', 'Kremlin', 'Russia denies sabotage against Belgium and Germany power grid', kind: WatchSourceKind.official, stake: 'RU', layers: const {SituationDomain.political}),
      r('c', 'OIEA', 'Belgium and Germany report sabotage of power grid', kind: WatchSourceKind.official, layers: const {SituationDomain.cbrn}),
    ];
    bus().publish(board([NewsStory(id: 's', title: refs.first.title, topic: NewsTopic.other, reach: NewsReach.world, score: 1, refs: refs)]));
    await pumpEventQueue();
    final e = {for (final x in [...m.evaluate()!.situations, ...m.evaluate()!.weak].expand((s) => s.evidence)) x.id: x};
    expect((e['a']!.kind, e['a']!.interested), (EvidenceKind.words, true));
    expect((e['b']!.kind, e['b']!.interested), (EvidenceKind.words, true));
    expect((e['c']!.kind, e['c']!.interested), (EvidenceKind.press, false));
    expect(e['c']!.origin, startsWith('Organismo'));
  });
}
