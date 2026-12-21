import 'package:centinela/app/screens/watch_dims.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/watch.dart';
import 'package:centinela/core/watch_dims.dart';
import 'package:centinela/modules/watch/dims/cyber.dart';
import 'package:centinela/modules/watch/dims/dims_part.dart';
import 'package:centinela/modules/watch/dims/feed.dart';
import 'package:centinela/modules/watch/dims/markets.dart';
import 'package:centinela/modules/watch/dims/resources.dart';
import 'package:centinela/modules/watch/dims/space.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:centinela/modules/watch/watch_module.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime.utc(2026, 12, 20, 10);

int secs(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

const ccbRss = '''<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0"><channel><title>CCB</title>
<item><title>Warning: Critical Vulnerabilities in VMware vCenter and ESX, Patch Immediately!</title>
<link>https://ccb.belgium.be/advisories/warning-critical-vulnerabilities-vmware-vcenter-and-esx-patch-immediately</link>
<pubDate>Thu, 17 Dec 2026 19:40:59 +0100
</pubDate></item>
<item><title>Warning: Cloudflare 1.1.1.1 withdrawal in Belgium, check your DNS resolver before 9 January!</title>
<link>https://ccb.belgium.be/advisories/warning-cloudflare</link>
<pubDate>Fri, 18 Dec 2026 10:11:24 +0100</pubDate></item>
</channel></rss>''';

const certRss = '''<rss version="2.0"><channel>
<item><title>2026-027: Critical Vulnerabilities in Citrix NetScaler Products</title>
<link>https://cert.europa.eu/publications/security-advisories/2026-027/</link>
<pubDate>Thu, 10 Dec 2026 23:19:17 CET</pubDate></item></channel></rss>''';

final kev = {
  'vulnerabilities': [
    {
      'cveID': 'CVE-2026-1111',
      'vendorProject': 'Google',
      'product': 'Chromium V8',
      'vulnerabilityName': 'Type Confusion',
      'dateAdded': '2026-12-18',
      'shortDescription': 'Allows <b>remote</b> code execution.',
      'knownRansomwareCampaignUse': 'Unknown',
    },
    {
      'cveID': 'CVE-2026-2222',
      'vendorProject': 'Fortinet',
      'product': 'FortiOS',
      'vulnerabilityName': 'Auth bypass',
      'dateAdded': '2026-12-19',
      'knownRansomwareCampaignUse': 'Known',
    },
    {'cveID': 'CVE-2020-0001', 'vendorProject': 'Old', 'product': 'Thing', 'dateAdded': '2020-01-01'},
  ],
};

final energy = {
  'unix_seconds': [
    secs(DateTime.utc(2026, 12, 20, 10)),
    secs(DateTime.utc(2026, 12, 20, 11)),
    secs(DateTime.utc(2026, 12, 21, 5)),
    secs(DateTime.utc(2026, 12, 21, 6)),
  ],
  'price': [100, 120, 300, 400],
};

final scales = {
  '-1': {'G': {'Scale': '1'}, 'S': {'Scale': '0'}, 'R': {'Scale': '0'}},
  '0': {'G': {'Scale': '4'}, 'S': {'Scale': '0'}, 'R': {'Scale': '1'}},
  '1': {'G': {'Scale': '3'}},
  '2': {'G': {'Scale': '2'}},
  '3': {'G': {'Scale': '1'}},
};

final swpcAlerts = [
  {
    'product_id': 'K07W',
    'issue_datetime': '2026-12-20 08:15:00.000',
    'message': 'Space Weather Message Code: WARK07\r\nWARNING: Geomagnetic K-index of 7 expected (G3 Strong)\r\nValid From: ...',
  },
  {'product_id': 'X', 'issue_datetime': '2026-12-20 07:00:00.000', 'message': 'CANCEL WATCH: Geomagnetic Storm Category G2'},
];

final polymarket = [
  {
    'id': '42',
    'title': 'Rusia y la OTAN',
    'slug': 'russia-nato',
    'volume': 1000000,
    'markets': [
      {'question': 'Will Russia attack a NATO country in 2027?', 'outcomes': '["Yes","No"]', 'outcomePrices': '["0.07","0.93"]', 'volume': '900000'},
      {'question': 'Closed one', 'outcomes': '["Yes","No"]', 'outcomePrices': '["0.5","0.5"]', 'volume': '5', 'closed': true},
    ],
  },
];

void main() {
  group('lectores', () {
    test('RSS con fecha +0100 y CET; el crítico se marca y el CCB es de Bélgica', () {
      final ccb = CertFeedCollector.ccb().parse(ccbRss, now);
      expect(ccb, hasLength(2));
      expect(ccb.first.at, DateTime.utc(2026, 12, 17, 18, 40, 59));
      expect(ccb.first.tags, containsAll(['ccb', 'critical']));
      expect(ccb.last.tags.contains('critical'), isFalse);
      expect(ccb.first.countries, {'BE'});
      final cert = CertFeedCollector.certEu().parse(certRss, now);
      expect(cert.single.at, DateTime.utc(2026, 12, 10, 22, 19, 17));
      expect(cert.single.countries, isEmpty);
      expect(FeedReader.clean('<p>a&nbsp;b</p>'), 'a b');
    });

    test('KEV: solo lo reciente, con software de uso común o de empresa', () {
      final k = KevCollector.parse(kev, now);
      expect(k.map((o) => o.id), ['kev:CVE-2026-1111', 'kev:CVE-2026-2222']);
      expect(k.first.tags, contains('consumer'));
      expect(k.last.tags, containsAll(['enterprise', 'ransomware']));
      expect(k.first.summary, 'Allows remote code execution.');
    });

    test('ransomware: grupo y país, nunca el nombre de la víctima', () {
      final r = RansomwareCollector.parse([
        {'victim': 'Empresa Secreta SA', 'group': 'Shiba', 'country': 'BE', 'discovered': '2026-12-19T22:27:06.273886+00:00'},
        {'victim': '', 'group': 'x'},
      ], now);
      expect(r, hasLength(1));
      expect(r.single.title, isNot(contains('Secreta')));
      expect(r.single.countries, {'BE'});
      expect(r.single.tags, contains('group:shiba'));
    });

    test('electricidad: medias de hoy y de mañana en hora de Bruselas', () {
      final o = EnergyChartsCollector.parse(energy, 'BE', now)!;
      expect(o.values['today'], 110);
      expect(o.values['tomorrow'], 350);
      expect(o.values['tomorrowMax'], 400);
      expect(EnergyChartsCollector.points({'data': [{'timestamp': '2026-12-21T05:00:00Z', 'values': [12.5]}]}).single.$2, 12.5);
    });

    test('gas almacenado (AGSI) y suelos de invierno', () {
      final g = AgsiCollector.parse({
        'data': [
          {'gasDayStart': '2026-12-19', 'full': '48.2', 'trend': '-0.4', 'gasInStorage': '4.1'},
        ],
      }, 'BE');
      expect(g.single.values['full'], 48.2);
      expect(DimsPart.gasState(48.2, 12), IndicatorState.alert);
      expect(DimsPart.gasState(60, 12), IndicatorState.watch);
      expect(DimsPart.gasState(80, 12), IndicatorState.normal);
    });

    test('clima espacial: escalas, avisos y cancelaciones', () {
      final s = SwpcScalesCollector.parse(scales, now)!;
      expect(s.values['G0'], 4);
      expect(s.values['G1'], 3);
      final a = SwpcAlertsCollector.parse(swpcAlerts, now);
      expect(a, hasLength(1), reason: 'las cancelaciones no cuentan');
      expect(a.single.values['G'], 3);
      expect(a.single.title, startsWith('Aviso:'));
    });

    test('lanzamientos: los militares se marcan', () {
      final l = LaunchCollector.parse({
        'results': [
          {
            'id': 'abc',
            'name': 'Falcon 9 | NROL-99',
            'net': '2026-12-21T09:00:00Z',
            'mission': {'type': 'Government/Top Secret'},
            'pad': {'country': {'alpha_2_code': 'US'}},
          },
        ],
      }, now);
      expect(l.single.tags, containsAll(['launch', 'launch:abc', 'military']));
      expect(l.single.countries, {'US'});
    });

    test('mercados: el «Sí» del mercado abierto con más volumen', () {
      final p = PolymarketCollector.parse(polymarket, now);
      expect(p.single.values['p'], 0.07);
      expect(p.single.url, 'https://polymarket.com/event/russia-nato');
      final m = ManifoldCollector.parse([
        {'id': 'q1', 'question': 'Ceasefire in Ukraine by 2027?', 'probability': 0.3, 'url': 'https://manifold.markets/x'},
      ], now);
      expect(m.single.values['p'], 0.3);
    });

    test('detectores: despidos por IA y controles de exportación', () {
      expect(DimDetect.labor('Company announces 1,200 layoffs as AI automates support'), isTrue);
      expect(DimDetect.labor('Company announces layoffs'), isFalse);
      expect(DimDetect.exportControl('China tightens export controls on gallium and germanium'), isTrue);
      expect(DimDetect.exportControl('New export controls on cars'), isFalse);
    });
  });

  test('la parte junta las cinco dimensiones, avisa con reglas y aporta al briefing', () async {
    final net = FakeWatchNet({
      'https://ccb.belgium.be/advisories.xml': ccbRss,
      'https://cert.europa.eu/publications/security-advisories-rss': certRss,
      KevCollector.uri.toString(): kev,
      'https://api.energy-charts.info/price': energy,
      SwpcScalesCollector.uri.toString(): scales,
      SwpcAlertsCollector.uri.toString(): swpcAlerts,
      'https://gamma-api.polymarket.com/events': polymarket,
    });
    final m = WatchModule(parts: [DimsPart()], net: net, autoStart: false);
    final host = ModuleHost(modules: [m], clock: () => now);
    await host.startAll();
    await m.cycle();
    await pumpEventQueue();

    final b = host.blackboard.latest<DimensionsBoard>()!;
    expect(b.boards.keys, containsAll(DimensionsBoard.covered));
    final cyber = b.of(Dimension.cyber)!;
    expect(cyber.indicators.firstWhere((i) => i.id == 'ccb').state, IndicatorState.alert);
    expect(cyber.indicators.firstWhere((i) => i.id == 'kev').state, IndicatorState.watch);
    final res = b.of(Dimension.resources)!;
    expect(res.indicators.firstWhere((i) => i.id == 'price').value, 350);
    expect(res.indicators.firstWhere((i) => i.id == 'gas:BE').state, IndicatorState.unknown, reason: 'sin clave de AGSI');
    expect(b.of(Dimension.space)!.indicators.firstWhere((i) => i.id == 'geomag').value, 4);
    expect(b.of(Dimension.markets)!.items.single.label, contains('7 %'));

    final alerts = host.blackboard.recent<IntelAlert>();
    final ccb = alerts.firstWhere((a) => a.title == 'Aviso crítico del CCB Bélgica');
    expect(ccb.priority, IntelPriority.p1);
    expect(ccb.actions, isNotEmpty);
    expect(alerts.firstWhere((a) => a.key.startsWith('dims:geomag')).priority, IntelPriority.p1);
    expect(alerts.firstWhere((a) => a.key.startsWith('dims:price')).priority, IntelPriority.p2);
    expect(alerts.where((a) => a.dimension == Dimension.markets), isEmpty, reason: 'los mercados nunca alertan');
    expect(alerts.where((a) => a.key.startsWith('dims:kev:CVE-2026-1111')).single.priority, IntelPriority.p1);

    final brief = host.blackboard.recent<BriefContribution>().firstWhere((c) => c.part == 'dims');
    expect(brief.items.any((i) => i.section == BriefSection.belgium && i.text.contains('350 €/MWh')), isTrue);
    expect(brief.items.any((i) => i.section == BriefSection.watch72h && i.text.contains('G')), isTrue);
    expect(m.store.health['dims:arxiv']!.failures, 1, reason: 'sin respuesta de prueba: se apunta el fallo');
    await host.dispose();
  });

  testWidgets('las tarjetas y la pantalla de dimensiones se pintan', (tester) async {
    final bus = EventBus();
    final board = Blackboard(bus);
    addTearDown(board.dispose);
    bus.publish(
      DimensionsBoard(
        source: 't',
        at: now,
        boards: {
          Dimension.cyber: DimensionBoard(
            dimension: Dimension.cyber,
            summary: '2 fallos explotados nuevos esta semana.',
            indicators: const [DimIndicator(id: 'ccb', label: 'Avisos críticos del CCB', state: IndicatorState.alert, value: 1)],
            items: [DimItem(id: 'x', title: 'Critical VMware', at: now, source: 'dims:ccb', label: 'CCB · crítico')],
          ),
          Dimension.space: const DimensionBoard(dimension: Dimension.space, summary: 'Clima espacial tranquilo.'),
        },
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: ListView(children: [DimensionsSection(board: board, now: now)])),
      ),
    );
    await tester.pump();
    expect(find.text('2 fallos explotados nuevos esta semana.'), findsOneWidget);
    expect(find.text('ALERTA'), findsOneWidget);
    await tester.tap(find.text('2 fallos explotados nuevos esta semana.'));
    await tester.pumpAndSettle();
    expect(find.text('Dimensiones'), findsOneWidget);
    expect(find.text('Critical VMware'), findsOneWidget);
  });
}
