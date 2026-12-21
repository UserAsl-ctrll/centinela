import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/watch.dart';
import 'package:centinela/core/watch_east.dart';
import 'package:centinela/modules/watch/east/cables.dart';
import 'package:centinela/modules/watch/east/classify.dart';
import 'package:centinela/modules/watch/east/east_part.dart';
import 'package:centinela/modules/watch/east/feeds.dart';
import 'package:centinela/modules/watch/east/gnss.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:centinela/modules/watch/part.dart';
import 'package:centinela/modules/watch/store.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 20, 12);

CollectContext ctx(WatchNet net, WatchStore store, [DateTime? t]) =>
    CollectContext(net: net, now: t ?? now, store: store, home: 'BE');

Observation obs(String id, String source, String title, {Set<String> tags = const {'east', 'official'}}) =>
    Observation(id: id, sourceId: source, at: now, title: title, dimension: Dimension.eastFlank, tags: tags);

void main() {
  group('feeds', () {
    test('RSS (como el del Ministerio de Defensa lituano) y Atom, con fechas con zona', () {
      const rss = '''<?xml version="1.0"?><rss version="2.0"><channel><title>LR KAM</title>
<item><title>Belgian airmen conclude NATO Air Defence Mission in the Baltic states</title>
<link>https://kam.lt/en/belgian-airmen/</link><pubDate>Sat, 19 Dec 2026 21:34:12 +0000</pubDate>
<description><![CDATA[<p>The <b>Belgian</b> contingent&nbsp;handed over.</p>]]></description></item>
<item><title>Exercise</title><link>https://kam.lt/en/x/</link><pubDate>Mon, 09 Mar 2026 12:08:42 +0300</pubDate></item>
</channel></rss>''';
      final e = FeedReader.parse(rss);
      expect(e, hasLength(2));
      expect(e.first.at, DateTime.utc(2026, 12, 19, 21, 34, 12));
      expect(e.first.summary, 'The Belgian contingent handed over.');
      expect(e[1].at, DateTime.utc(2026, 3, 9, 9, 8, 42));
      const atom = '''<feed xmlns="http://www.w3.org/2005/Atom"><entry><title>Drone over Gotland</title>
<link href="https://example.org/a"/><updated>2026-12-19T10:00:00Z</updated><summary>x</summary></entry></feed>''';
      final a = FeedReader.parse(atom).single;
      expect(a.link, 'https://example.org/a');
      expect(a.at, DateTime.utc(2026, 12, 19, 10));
      expect(FeedReader.parse('no es xml'), isEmpty);
    });

    test('las oficiales se guardan enteras y las agencias solo si tratan del flanco', () async {
      const rss = '''<rss><channel>
<item><title>Russian drone crashed near Rzeszów, damaging a farm building</title><link>https://t/1</link></item>
<item><title>Moscow theatre premiere</title><link>https://t/2</link></item></channel></rss>''';
      final net = FakeWatchNet({'https://tass.com/rss/v2.xml': rss, 'https://mil.ee/feed/': rss});
      final agency = await EastFeedCollector(source: EastPart.tass, feed: Uri.parse('https://tass.com/rss/v2.xml'))
          .collect(ctx(net, WatchStore()));
      expect(agency.map((o) => o.url), ['https://t/1']);
      final official = await EastFeedCollector(source: EastPart.mil, feed: Uri.parse('https://mil.ee/feed/'), keepAll: true)
          .collect(ctx(net, WatchStore()));
      expect(official, hasLength(2));
      expect(official.first.tags, contains('official'));
      expect(official.first.countries, {'EE'});
    });

    test('comunicados del Ministerio de Defensa rumano desde su lista', () {
      final l = MapnCollector.links(
        '<a href="/cpresa/12340_Romanian-airspace-violation.aspx">x</a>'
        '<a href="https://english.mapn.ro/cpresa/12345_Drone-fragments-found-in-Tulcea">y</a>'
        '<a href="/cpresa/12345_Drone-fragments-found-in-Tulcea">dup</a>',
      );
      expect(l.map((x) => x.n), [12345, 12340]);
      expect(l.last.title, 'Romanian airspace violation');
    });
  });

  group('clasificador', () {
    test('incursión con daños en Polonia; la guerra dentro de Ucrania no es el flanco', () {
      final r = EastClassifier.read('Russian drone crashed near Rzeszów, damaging a farm building')!;
      expect((r.dim, r.country, r.damage), (EastDim.incursion, 'PL', true));
      expect(r.attribution, EastAttribution.unknown);
      expect(EastClassifier.read("Russian drones hit Ukraine's Odesa overnight"), isNull);
    });

    test('sabotaje atribuido oficialmente a Rusia', () {
      final r = EastClassifier.read(
        'Explosion at ammunition depot in Latvia, two buildings damaged; police say it was sabotage on behalf of Russia',
        official: true,
      )!;
      expect((r.dim, r.country, r.attribution, r.blamed, r.damage), (EastDim.sabotage, 'LV', EastAttribution.official, 'Rusia', true));
      final p = EastClassifier.read('Explosion at ammunition depot in Latvia blamed on Russia')!;
      expect(p.attribution, EastAttribution.pattern, reason: 'sin fuente oficial, solo encaja en el patrón');
    });

    test('GPS, amenazas y falsos positivos', () {
      final g = EastClassifier.read('Estonia reports GPS jamming over the Gulf of Finland')!;
      expect((g.dim, g.type, g.country), (EastDim.gnss, EventType.jamming, 'EE'));
      final w = EastClassifier.read('Kremlin warns Finland of retaliation')!;
      expect((w.dim, w.damage), (EastDim.rhetoric, false));
      expect(EastClassifier.read('A new US brigade arrives for the exercise'), isNull, reason: '«riga» no está en «brigade»');
      expect(EastClassifier.country('Ataque en Wilno', known: const {'LT'}), 'LT');
    });
  });

  group('sensores', () {
    test('GPS degradado: proporción de aviones con NACp bajo, solo con muestra suficiente', () async {
      final ac = [
        for (var i = 0; i < 4; i++) {'nac_p': 5, 'alt_baro': 30000},
        for (var i = 0; i < 6; i++) {'nac_p': 10, 'alt_baro': 30000},
        {'nac_p': 2, 'alt_baro': 'ground'},
        {'alt_baro': 30000},
      ];
      expect(GnssCollector.measure({'ac': ac}), (total: 10, bad: 4));
      final gof = GnssCollector.defaultAreas.first;
      final net = FakeWatchNet({GnssCollector.uri(gof).toString(): {'ac': ac}});
      final o = (await GnssCollector().collect(ctx(net, WatchStore()))).single;
      expect(o.values['pct'], 40);
      expect(o.tags, contains('area:gof'));
      await expectLater(
        GnssCollector().collect(ctx(FakeWatchNet(), WatchStore())),
        throwsA(isA<WatchNetError>()),
        reason: 'si fallan todas las zonas, la fuente falla',
      );
    });

    test('barco casi parado sobre un cable: cuenta a partir de 3 h y nunca guarda quién es', () async {
      expect(CablesCollector.over(59.9, 24.075)!.id, 'balticconnector');
      expect(CablesCollector.over(60.5, 27.5), isNull);
      Map<String, Object> fc(double sog, {int nav = 1}) => {
        'features': [
          {
            'mmsi': 230000001,
            'geometry': {'coordinates': [24.075, 59.9]},
            'properties': {'mmsi': 230000001, 'sog': sog, 'navStat': nav},
          },
        ],
      };
      expect(CablesCollector.slowOver(fc(0.3)), hasLength(1));
      expect(CablesCollector.slowOver(fc(9)), isEmpty);
      expect(CablesCollector.slowOver(fc(0, nav: 5)), isEmpty, reason: 'amarrado: puerto');
      final store = WatchStore();
      final net = FakeWatchNet({CablesCollector.uri.toString(): fc(0.3)});
      expect(await CablesCollector().collect(ctx(net, store)), isEmpty);
      final o = (await CablesCollector().collect(ctx(net, store, now.add(const Duration(hours: 4))))).single;
      expect(o.title, contains('Balticconnector'));
      expect(o.values['hours'], 4);
      expect(o.tags, contains('cable'));
      expect('${store.part('east-ais')}', isNot(contains('230000001')));
    });
  });

  group('tablero', () {
    test('línea base en construcción, por encima de lo normal y cambio de régimen', () {
      final s = WatchStore();
      expect(EastPart.indicator(s, EastDim.sabotage, now).state, EastState.calm);
      for (var d = 1; d <= 5; d++) {
        s.put(EastPart.aliveKey, now.subtract(Duration(days: d)), 1);
      }
      s.bump(EastPart.countKey(EastDim.incursion), now, 3);
      final young = EastPart.indicator(s, EastDim.incursion, now);
      expect(young.state, EastState.elevated);
      expect(young.detail, contains('5 de 14'));

      final r = WatchStore();
      for (var d = 2; d <= 21; d++) {
        r.put(EastPart.aliveKey, now.subtract(Duration(days: d)), 1);
        r.put(EastPart.countKey(EastDim.sabotage), now.subtract(Duration(days: d)), 1);
      }
      r.put(EastPart.aliveKey, now.subtract(const Duration(days: 1)), 1);
      r.put(EastPart.countKey(EastDim.sabotage), now.subtract(const Duration(days: 1)), 5);
      r.put(EastPart.countKey(EastDim.sabotage), now, 5);
      final x = EastPart.indicator(r, EastDim.sabotage, now);
      expect(x.state, EastState.regime);
      expect(x.baseline, 1);
      expect(x.percentile, greaterThan(95));
      // Un solo día alto no basta.
      r.put(EastPart.countKey(EastDim.cyber), now, 5);
      for (var d = 1; d <= 21; d++) {
        r.put(EastPart.countKey(EastDim.cyber), now.subtract(Duration(days: d)), 1);
      }
      expect(EastPart.indicator(r, EastDim.cyber, now).state, EastState.elevated);
    });

    test('dos fuentes oficiales con daños en Polonia: un incidente confirmado, alerta P0, briefing y memoria', () async {
      final store = WatchStore();
      final out = <AppEvent>[];
      final alerts = <IntelAlert>[];
      final bus = EventBus();
      final board = Blackboard(bus);
      addTearDown(board.dispose);
      WatchRun run(List<Observation> fresh) => WatchRun(
        now: now,
        store: store,
        home: 'BE',
        board: board,
        publish: out.add,
        alert: alerts.add,
        fresh: fresh,
      );
      final part = EastPart(collectors: const []);
      await part.analyze(
        run([
          obs('a', 'pl-mon', 'Russian drone crashed near Rzeszów, damaging a farm building'),
          obs('b', 'pl-army', 'Polish army: Russian drone crashed near Rzeszów damaged farm building'),
          obs('c', 'news', 'Theatre premiere in Vilnius', tags: const {'east'}),
        ]),
      );
      final b = out.whereType<EastFlankBoard>().single;
      final i = b.incidents.single;
      expect((i.country, i.dim, i.sources, i.officialSources, i.confirmed), ('PL', EastDim.incursion, 2, 2, true));
      expect(b.of(EastDim.incursion)!.value, 1);
      final p0 = alerts.single;
      expect(p0.priority, IntelPriority.p0);
      expect(p0.title, contains('Polonia'));
      expect(p0.why.first, contains('2 fuentes distintas'));
      final brief = out.whereType<BriefContribution>().single;
      expect(brief.part, 'east');
      expect(brief.items.where((x) => x.section == BriefSection.eastFlank).length, greaterThanOrEqualTo(2));

      final again = EastPart(collectors: const []);
      final out2 = <AppEvent>[];
      await again.analyze(
        WatchRun(now: now, store: store, home: 'BE', board: board, publish: out2.add, alert: (_) {}),
      );
      expect(out2.whereType<EastFlankBoard>().single.incidents.single.sources, 2, reason: 'lo guardado vuelve');
    });
  });
}
