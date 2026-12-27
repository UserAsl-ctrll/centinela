import 'dart:io';

import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/news.dart';
import 'package:centinela/core/translate.dart';
import 'package:centinela/core/watch.dart';
import 'package:centinela/core/watch_brief.dart';
import 'package:centinela/modules/watch/brief/brief_part.dart';
import 'package:centinela/modules/watch/feeds/catalog.dart';
import 'package:centinela/modules/watch/feeds/poller.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:centinela/modules/watch/news/news_part.dart';
import 'package:centinela/modules/watch/watch_module.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 22, 18);
final catalog = FeedCatalog.parse(File('assets/intel/feeds.json').readAsStringSync());
var _n = 0;
NewsRef ref(String outlet, String title, {int min = 30, String lang = 'en', Bloc bloc = Bloc.euNato}) =>
    NewsRef(id: 'r${_n++}', outlet: outlet, title: title, at: now.subtract(Duration(minutes: min)), lang: lang, bloc: bloc);

String rss(List<(String, String, DateTime)> items) =>
    '<rss><channel>${[for (final (t, l, _) in items) '<item><title>$t</title><link>$l</link><pubDate>Tue, 22 Dec 2026 17:00:00 GMT</pubDate></item>'].join()}</channel></rss>';

void main() {
  test('el mismo suceso en español, inglés y francés es uno solo', () {
    final s = NewsDesk.stories([
      ref('BBC', 'Massive cyberattack hits Belgian hospitals and airports', min: 90),
      ref('DW', 'Ciberataque masivo contra hospitales y aeropuertos de Bélgica', lang: 'es'),
      ref('RTBF', 'Cyberattaque massive: hôpitaux et aéroport belges touchés', lang: 'fr', min: 60),
      ref('NYT', 'Senate passes budget after long debate', bloc: Bloc.us),
    ], now);
    expect(s.first.outlets, {'BBC', 'DW', 'RTBF'});
    expect(s.first.title, startsWith('Ciberataque masivo'), reason: 'se enseña el titular en español');
    expect(s.first.topic, NewsTopic.cyber);
    expect(s.first.reach, NewsReach.home);
    expect(s.first.severe, isTrue);
    expect(s, hasLength(2));
  });

  test('compartir solo países no une dos noticias distintas', () {
    final s = NewsDesk.stories([
      ref('A', 'Russia attacks Ukraine power grid in Odesa'),
      ref('B', 'Russia and Ukraine swap prisoners in Belarus'),
      ref('C', 'Ukraine grain exports rise despite Russia blockade'),
    ], now);
    expect(s, hasLength(3));
  });

  test('lo de hoy gana a lo de ayer aunque ayer lo contaran más medios', () {
    final s = NewsDesk.stories([
      for (final o in ['A', 'B', 'C', 'D']) ref(o, 'Explosion at Serbian explosives factory Prva Iskra', min: 60 * 30),
      for (final o in ['A', 'B', 'C']) ref(o, 'Magnitude 7.1 earthquake strikes Chile coast', min: 40),
    ], now);
    expect(s.first.title, contains('Chile'));
  });

  test('de los RSS a la pantalla; una noticia suelta ni avisa ni entra en el resumen', () async {
    final feeds = catalog.sources.where((f) => {'bbc', 'guardian', 'sky', 'dw-es'}.contains(f.id)).toList();
    final net = FakeWatchNet({
      for (final f in feeds)
        f.url: rss([(f.lang == 'es' ? 'Terremoto de magnitud 7,1 en la costa de Chile' : 'Earthquake of magnitude 7.1 hits Chile coast', 'https://x.org/${f.id}', now)]),
    });
    final m = WatchModule(parts: [NewsPart(catalog: FeedCatalog(feeds)), BriefPart(local: (x) => x)], net: net, autoStart: false);
    final host = ModuleHost(modules: [m], clock: () => now);
    final alerts = <Alert>[];
    host.bus.on<Alert>().where((a) => a.ruleId.startsWith('watch:news')).listen(alerts.add);
    await host.startAll();
    await m.cycle(force: true);
    await pumpEventQueue();
    final b = host.blackboard.latest<NewsBoard>()!;
    expect(b.outletsOk, 4);
    expect(b.stories.single.outlets, hasLength(4));
    // Antes el resumen salía de los titulares. Ahora sale de las situaciones
    // (módulo `situation`): la noticia solo es una prueba.
    expect(host.blackboard.latest<DailyBriefing>()!.of(BriefSection.essentials), isEmpty);
    expect(alerts, isEmpty);
    await host.dispose();
  });

  test('un nombre propio une dos titulares que lo cuentan distinto', () {
    final s = NewsDesk.stories([
      ref('BBC', 'Doctors of Maradona convicted over his death'),
      ref('NYT', 'Medical team of Maradona guilty of contributing to death'),
      ref('C', 'Death of a famous actor in London'),
    ], now);
    expect(s, hasLength(2));
    expect(s.first.outlets, {'BBC', 'NYT'});
    expect(NewsDesk.topicOf('Condenados por el asesinato de Maradona'), isNot(NewsTopic.war));
  });

  test('un juicio famoso no gana a un ataque aunque lo cuenten más medios', () {
    final s = NewsDesk.stories([
      for (final o in ['A', 'B', 'C', 'D', 'E', 'F']) ref(o, 'Court convicts doctors of Maradona over his death'),
      for (final o in ['A', 'B', 'C']) ref(o, 'Drone attack kills militia commander in Baghdad'),
    ], now);
    expect(s.first.topic, NewsTopic.war);
    expect(s.last.severe, isFalse);
  });

  test('mapa de noticias de Google', () {
    final o = FeedPoller.parse(
      catalog.byId['news:brussels-times']!,
      '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:news="http://www.google.com/schemas/sitemap-news/0.9"><url><loc>https://x.be/1</loc><news:news>'
      '<news:publication_date>2026-12-22T17:00:00+00:00</news:publication_date><news:title>Strike hits Brussels airport</news:title></news:news></url></urlset>',
      now,
    );
    expect(o.single.title, 'Strike hits Brussels airport');
    expect(o.single.at, DateTime.utc(2026, 12, 22, 17));
  });

  test('el inglés de titular se aclara antes de traducir', () {
    expect(TextPrep.plainEnglish('Iran blames U.S. for a rare drone strike in Iraq'), 'Iran blames United States for a rare drone attack in Iraq');
    expect(TextPrep.plainEnglish('Teachers strike in France'), 'Teachers strike in France');
    expect(TextPrep.plainEnglish('He told us the truth'), 'He told us the truth');
    expect(TextPrep.plainEnglish('Israeli Strike Kills Senior Hezbollah Commander'), 'Israeli attack kills senior Hezbollah commander');
    expect(TextPrep.plainEnglish('Houthi Missile Debris Kills 2 in Riyadh'), 'Houthi missile debris kills 2 in Riyadh');
    expect(TextPrep.plainEnglish('Israeli strike kills two'), 'Israeli attack kills two');
    expect(TextPrep.plainEnglish('Belgian rail workers strike over pay'), 'Belgian rail workers strike over pay');
    expect(TextPrep.plainEnglish('EU and India strike a deal'), 'European Union and India strike a deal');
  });
}
