import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/sanctions.dart';
import 'package:centinela/core/watch.dart';
import 'package:centinela/core/watch_voices.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:centinela/modules/watch/part.dart';
import 'package:centinela/modules/watch/store.dart';
import 'package:centinela/modules/watch/voices/entities.dart';
import 'package:centinela/modules/watch/voices/feed.dart';
import 'package:centinela/modules/watch/voices/sources.dart';
import 'package:centinela/modules/watch/voices/topics.dart';
import 'package:centinela/modules/watch/voices/voices_part.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 20, 12);

const rss2 = '''<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:dc="http://purl.org/dc/elements/1.1/">
<channel><title>TASS</title>
<item>
  <title>Kremlin says talks with Washington on Ukraine are &quot;constructive&quot;</title>
  <link>https://tass.com/politics/111</link>
  <description><![CDATA[<p>Peskov said the <b>talks</b> would continue.</p>]]></description>
  <pubDate>Sat, 20 Dec 2026 13:42:00 +0300</pubDate>
</item>
<item>
  <title>Old story</title>
  <link>https://tass.com/old</link>
  <pubDate>Mon, 01 Dec 2026 10:00:00 GMT</pubDate>
</item>
<item>
  <title>Mirror story</title>
  <link>https://www.rt.com/news/1</link>
  <pubDate>Sat, 20 Dec 2026 09:00:00 GMT</pubDate>
</item>
</channel></rss>''';

const rdf = '''<?xml version="1.0" encoding="utf-8"?>
<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#" xmlns="http://purl.org/rss/1.0/" xmlns:dc="http://purl.org/dc/elements/1.1/">
<channel rdf:about="https://www.dw.com"><title>DW</title></channel>
<item rdf:about="https://www.dw.com/en/a-1">
  <title>NATO allies discuss Ukraine security guarantees</title>
  <link>https://www.dw.com/en/a-1</link>
  <description>Ministers met in Brussels.</description>
  <dc:date>2026-12-20T08:15:00Z</dc:date>
</item>
</rdf:RDF>''';

const atom = '''<?xml version="1.0" encoding="utf-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
<title>Feed</title>
<entry>
  <title>Chinese envoy urges dialogue on Ukraine</title>
  <link rel="alternate" href="https://www.cgtn.com/news/1"/>
  <summary>Beijing calls for ceasefire talks.</summary>
  <updated>2026-12-20T07:00:00+08:00</updated>
</entry>
</feed>''';

const telegram = '''
<div class="tgme_widget_message_wrap js-widget_message_wrap"><div class="tgme_widget_message" data-post="news_kremlin_eng/5655">
<div class="tgme_widget_message_text js-message_text" dir="auto">Vladimir Putin held talks with the President of Serbia.<br/>The sides discussed energy cooperation.</div>
<a class="tgme_widget_message_date" href="https://t.me/news_kremlin_eng/5655"><time datetime="2026-12-20T09:30:00+00:00" class="time">09:30</time></a>
</div></div>
<div class="tgme_widget_message_wrap js-widget_message_wrap"><div class="tgme_widget_message" data-post="news_kremlin_eng/5656">
<div class="tgme_widget_message_photo_wrap"></div>
</div></div>''';

VoiceItem item(Bloc b, String id, String title, {DateTime? at, String? url}) => VoiceItem(
  sourceId: id,
  sourceName: id,
  bloc: b,
  kind: WatchSourceKind.media,
  reliability: Reliability.c,
  title: title,
  at: at ?? now.subtract(const Duration(hours: 2)),
  url: url ?? 'https://example.org/$id/${title.hashCode}',
);

void main() {
  group('lectura de feeds', () {
    test('RSS 2.0: título, enlace, resumen sin HTML y fecha con zona', () {
      final e = FeedReader.parse(rss2);
      expect(e, hasLength(3));
      expect(e.first.title, 'Kremlin says talks with Washington on Ukraine are "constructive"');
      expect(e.first.link, 'https://tass.com/politics/111');
      expect(e.first.summary, 'Peskov said the talks would continue.');
      expect(e.first.at, DateTime.utc(2026, 12, 20, 10, 42));
    });

    test('RSS 1.0 (RDF) con dc:date y Atom con enlace en href', () {
      final d = FeedReader.parse(rdf).single;
      expect(d.link, 'https://www.dw.com/en/a-1');
      expect(d.at, DateTime.utc(2026, 12, 20, 8, 15));
      final a = FeedReader.parse(atom).single;
      expect(a.link, 'https://www.cgtn.com/news/1');
      expect(a.at, DateTime.utc(2026, 12, 19, 23));
      expect(a.summary, 'Beijing calls for ceasefire talks.');
    });

    test('XML roto no rompe nada; fechas en varios formatos', () {
      expect(FeedReader.parse('<rss><item><title>x'), isEmpty);
      expect(FeedReader.date('Sat, 20 Dec 2026 10:00:00 EST'), DateTime.utc(2026, 12, 20, 15));
      expect(FeedReader.date('20 Dec 2026 10:00 GMT'), DateTime.utc(2026, 12, 20, 10));
      expect(FeedReader.date('basura'), isNull);
    });

    test('canal público de Telegram: primera frase como titular, enlace y hora', () {
      final e = TelegramPreview.parse(telegram);
      expect(e, hasLength(1), reason: 'el mensaje sin texto se salta');
      expect(e.single.title, 'Vladimir Putin held talks with the President of Serbia.');
      expect(e.single.link, 'https://t.me/news_kremlin_eng/5655');
      expect(e.single.summary, contains('energy cooperation'));
      expect(e.single.at, DateTime.utc(2026, 12, 20, 9, 30));
    });
  });

  group('entidades', () {
    test('países por nombre y gentilicio; organizaciones en español', () {
      expect(VoiceEntities.countries('Russian troops near Ukraine border'), {'RU', 'UA'});
      expect(VoiceEntities.countries('North Korean missile test'), {'KP'});
      expect(VoiceEntities.organizations('NATO and the EU meet at the UN Security Council'), {'OTAN', 'UE', 'ONU'});
      expect(VoiceEntities.tokens('The ceasefire talks continue in Geneva'), containsAll(['ceasefire', 'talks', 'continue', 'geneva']));
    });
  });

  group('fuentes', () {
    test('ninguna fuente está sancionada; ids únicos; todos los bloques principales', () {
      final ids = <String>{};
      for (final f in VoiceSources.all) {
        expect(EuSanctions.isBlockedUrl(f.url), isFalse, reason: f.url);
        expect(ids.add(f.source.id), isTrue, reason: 'id repetido ${f.source.id}');
      }
      final blocs = {for (final f in VoiceSources.all) f.source.bloc};
      expect(blocs, containsAll([Bloc.euNato, Bloc.us, Bloc.russia, Bloc.china, Bloc.iran, Bloc.turkey, Bloc.india, Bloc.arab]));
    });

    test('la lista de sanciones cubre los espejos y Sputnik por país', () {
      expect(EuSanctions.isBlockedUrl('https://rtde.xyz/a'), isTrue);
      expect(EuSanctions.isBlockedUrl('https://sputnikportal.rs/x'), isTrue);
      expect(EuSanctions.isBlockedUrl('https://tass.com/x'), isFalse);
    });
  });

  group('recolector', () {
    test('guarda titulares recientes con su bloque, sin lo viejo ni lo sancionado', () async {
      final feed = VoiceSources.byId['tass']!;
      final net = FakeWatchNet({feed.url: rss2});
      final obs = await VoiceCollector(feed).collect(CollectContext(net: net, now: now, store: WatchStore(), home: 'BE'));
      expect(obs, hasLength(1));
      final o = obs.single;
      expect(o.dimension, Dimension.voices);
      expect(o.tags, containsAll(['bloc:russia', 'kind:agency']));
      expect(o.countries, containsAll(['UA']));
      expect(o.summary.length, lessThanOrEqualTo(FeedReader.maxSummary));
    });

    test('un feed sancionado no se pide nunca', () async {
      final bad = VoiceFeed(
        const IntelSource(id: 'x', name: 'x', bloc: Bloc.russia, kind: WatchSourceKind.media, reliability: Reliability.f, url: 'https://rt.com'),
        'https://www.rt.com/rss/',
      );
      final net = FakeWatchNet({'https://www.rt.com/rss/': rss2});
      expect(await VoiceCollector(bad).collect(CollectContext(net: net, now: now, store: WatchStore(), home: 'BE')), isEmpty);
      expect(net.requested, isEmpty);
      expect(VoicesPart(feeds: [bad]).collectors, isEmpty);
    });
  });

  group('temas', () {
    final items = [
      item(Bloc.russia, 'tass', 'Kremlin says Ukraine ceasefire talks with Washington constructive'),
      item(Bloc.russia, 'tass', 'Russia warns NATO against troops in Ukraine'),
      item(Bloc.euNato, 'bbc', 'Ukraine ceasefire talks: NATO allies seek security guarantees'),
      item(Bloc.euNato, 'dw', 'NATO and Ukraine discuss ceasefire guarantees'),
      item(Bloc.china, 'cgtn', 'China urges Ukraine ceasefire talks, backs dialogue'),
      item(Bloc.us, 'us-state', 'Secretary meets Ukraine counterpart on ceasefire talks and NATO'),
      item(Bloc.india, 'thehindu', 'Monsoon rains flood Kerala villages'),
      item(Bloc.arab, 'aljazeera', 'Old Ukraine story', at: now.subtract(const Duration(days: 3))),
    ];

    test('agrupa entre bloques, mismo espacio por bloque y lo que cada uno calla', () {
      final topics = VoiceTopics.build(items, now);
      expect(topics, isNotEmpty);
      final t = topics.first;
      expect(t.blocs, containsAll([Bloc.russia, Bloc.euNato, Bloc.china, Bloc.us]));
      expect(t.blocs, isNot(contains(Bloc.india)));
      expect(t.blocs, isNot(contains(Bloc.arab)), reason: 'fuera de la ventana de 48 h');
      expect(t.label, contains('Ucrania'));
      for (final s in t.slots) {
        expect(s.items.length, lessThanOrEqualTo(VoiceTopic.perBloc));
      }
      final china = t.slots.firstWhere((s) => s.bloc == Bloc.china);
      expect(china.omits, contains('OTAN'), reason: 'tres bloques nombran a la OTAN y China no');
      expect(t.slots.map((s) => s.bloc).toList(), [for (final b in Bloc.values) if (t.blocs.contains(b)) b]);
      expect(t.silent({Bloc.russia, Bloc.china, Bloc.india}), [Bloc.india]);
    });

    test('un tema de un solo bloque no es un tema común', () {
      final only = VoiceTopics.build([
        item(Bloc.india, 'thehindu', 'Monsoon rains flood Kerala villages'),
        item(Bloc.india, 'thehindu', 'Kerala monsoon flood relief villages'),
      ], now);
      expect(only, isEmpty);
    });
  });

  test('la parte publica el tablero, el volumen por bloque y su aporte al briefing', () async {
    final store = WatchStore();
    final part = VoicesPart();
    for (final (b, id, t) in [
      (Bloc.russia, 'tass', 'Kremlin says Ukraine ceasefire talks constructive'),
      (Bloc.euNato, 'bbc', 'NATO allies back Ukraine ceasefire talks'),
      (Bloc.china, 'cgtn', 'China urges Ukraine ceasefire talks'),
    ]) {
      store.add([
        Observation(
          id: stableId('voice', '$id$t'),
          sourceId: id,
          at: now.subtract(const Duration(hours: 1)),
          title: t,
          url: 'https://example.org/$id',
          dimension: Dimension.voices,
          tags: {'bloc:${b.name}'},
        ),
      ]);
    }
    final out = <AppEvent>[];
    final bus = EventBus();
    await part.analyze(
      WatchRun(now: now, store: store, home: 'BE', board: Blackboard(bus), publish: out.add, alert: (_) {}),
    );
    final board = out.whereType<VoicesBoard>().single;
    expect(board.topics, hasLength(1));
    expect(board.volume[Bloc.russia], 1);
    expect(board.volume[Bloc.iran], 0, reason: 'bloque escuchado pero callado');
    expect(board.covered, contains(Bloc.africa));
    final brief = out.whereType<BriefContribution>().single;
    expect(brief.part, 'voices');
    expect(brief.items.single.section, BriefSection.voices);
    expect(brief.items.single.text, contains('3 bloques'));
    expect(brief.items.single.text, contains('Rusia («Agencia estatal»)'));
  });
}
