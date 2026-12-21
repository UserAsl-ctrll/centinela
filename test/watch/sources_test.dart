import 'package:centinela/core/sanctions.dart';
import 'package:centinela/core/watch.dart';
import 'package:centinela/modules/watch/common/chain.dart';
import 'package:centinela/modules/watch/common/feed.dart';
import 'package:centinela/modules/watch/common/foreign.dart';
import 'package:centinela/modules/watch/common/gdelt.dart';
import 'package:centinela/modules/watch/common/routes.dart';
import 'package:centinela/modules/watch/east/classify.dart';
import 'package:centinela/modules/watch/east/east_part.dart';
import 'package:centinela/modules/watch/east/ministries.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:centinela/modules/watch/part.dart';
import 'package:centinela/modules/watch/store.dart';
import 'package:centinela/modules/watch/voices/voices_part.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 21, 6);

CollectContext ctx(WatchNet net, WatchStore store, [DateTime? t]) =>
    CollectContext(net: net, now: t ?? now, store: store, home: 'BE');

const src = IntelSource(
  id: 'test-mod',
  name: 'Ministerio de prueba',
  bloc: Bloc.euNato,
  kind: WatchSourceKind.official,
  reliability: Reliability.b,
  url: 'https://mod.example',
  country: 'LV',
);

// ── Fixtures recortados de lo comprobado el 21-12-2026 ─────────────────────

/// Portada del Ministerio de Defensa polaco (gov.pl): menús con enlaces del
/// mismo sitio y comunicados con fecha dd.mm.yyyy delante.
const govPl = '''
<html><body>
<nav><a href="/web/obrona-narodowa/ochrona-danych-osobowych-rodo-mon">Ochrona danych osobowych</a>
<a href="/web/obrona-narodowa/wiadomosci">Wiadomości</a></nav>
<ul class="art-prev">
 <li><a href="/web/obrona-narodowa/blisko-3-mld-zl-na-bezpieczenstwo-infrastrukture-i-ochrone-ludnosci">
   <div class="event"><span class="date">18.12.2026</span></div>
   <div class="title">Blisko 3 mld zł na bezpieczeństwo, infrastrukturę i ochronę ludności</div></a></li>
 <li><a href="/web/obrona-narodowa/huta-stalowa-wola-przyspiesza-produkcje-borsukow">
   <div class="event"><span class="date">17.12.2026</span></div>
   <div class="title">Huta Stalowa Wola przyspiesza produkcję BORSUKÓW</div></a></li>
</ul>
<a href="https://www.gov.pl/web/premier/premier-o-szczycie-g20-imponujacy-pokaz">Premier o szczycie G20</a>
</body></html>''';

/// Ministerio de Defensa letón: fechas mm/dd/yyyy, el primero sin fecha.
const modLv = '''
<div class="view-content">
 <div class="views-row"><h3><a href="/en/news/what-do-upon-receiving-cell-broadcast-notification-about-potential-threat-latvian-airspace">What to do upon receiving a cell broadcast notification about a potential threat in Latvian airspace</a></h3></div>
 <div class="views-row"><div class="date">12/04/2026</div><h3><a href="/en/news/latvia-and-canada-sign-agreement-infrastructure-development-military-needs">Latvia and Canada sign agreement on infrastructure development for military needs</a></h3></div>
 <div class="views-row"><a href="/en/news/eu-drone-and-counter-drone-technology-centre-be-developed-selija-military-training-area"><img src="x.jpg"></a>
   <time datetime="2026-10-30T09:00:00Z">10/30/2026</time>
   <h3><a href="/en/news/eu-drone-and-counter-drone-technology-centre-be-developed-selija-military-training-area">EU drone and counter-drone technology centre to be developed at the Sēlija Military Training Area</a></h3></div>
</div>''';

/// Försvarsmakten: índice de sitemaps y urlset con lastmod.
const fmIndex = '''<?xml version="1.0" encoding="UTF-8"?>
<sitemapindex xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
<sitemap><loc>https://www.forsvarsmakten.se/sv/sitemap.xml</loc><lastmod>2026-12-20T22:30:02+00:00</lastmod></sitemap>
<sitemap><loc>https://www.forsvarsmakten.se/en/sitemap.xml</loc><lastmod>2026-12-20T22:30:02+00:00</lastmod></sitemap>
</sitemapindex>''';
const fmSv = '''<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
<url><loc>https://www.forsvarsmakten.se/sv/organisation/flygvapnet/nyheter/stridsflyg-lyfter-med-fornybart-drivmedel/</loc><lastmod>2026-12-11T08:00:00+00:00</lastmod></url>
<url><loc>https://www.forsvarsmakten.se/sv/organisation/flygvapnet/nyheter/ny-nordisk-utbildning-starker-flygvapnens-samarbete/</loc><lastmod>2026-12-09T08:00:00+00:00</lastmod></url>
<url><loc>https://www.forsvarsmakten.se/sv/om-oss/</loc><lastmod>2026-12-20T08:00:00+00:00</lastmod></url>
</urlset>''';
const newsSitemap = '''<?xml version="1.0"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:news="http://www.google.com/schemas/sitemap-news/0.9">
<url><loc>https://mod.example/news/drone-over-ludza</loc>
<news:news><news:publication><news:name>MoD</news:name><news:language>en</news:language></news:publication>
<news:publication_date>2026-12-20T18:00:00Z</news:publication_date><news:title>Drone crossed into Latvian airspace over Ludza</news:title></news:news></url>
</urlset>''';

/// Vista pública de Telegram (t.me/s/kpszsu): lo más nuevo abajo.
const tgKpszsu = '''
<section class="tgme_channel_history js-message_history">
<div class="tgme_widget_message_wrap js-widget_message_wrap"><div class="tgme_widget_message text_not_supported_wrap js-widget_message" data-post="kpszsu/90699">
 <div class="tgme_widget_message_text js-message_text" dir="auto">Реактивний БпЛА східніше Кривого Рогу курс північний.</div>
 <div class="tgme_widget_message_footer"><a class="tgme_widget_message_date" href="https://t.me/kpszsu/90699"><time datetime="2026-12-20T15:44:01+00:00" class="time">17:44</time></a></div>
</div></div>
<div class="tgme_widget_message_wrap js-widget_message_wrap"><div class="tgme_widget_message js-widget_message" data-post="kpszsu/90701">
 <div class="tgme_widget_message_reply"><div class="tgme_widget_message_text js-message_reply_text">цитата</div></div>
 <div class="tgme_widget_message_text js-message_text" dir="auto">Ударний БпЛА з Одещини в бік Молдови!<br/>Повітряні сили стежать.</div>
 <div class="tgme_widget_message_footer"><a class="tgme_widget_message_date" href="https://t.me/kpszsu/90701"><time datetime="2026-12-20T15:45:12+00:00" class="time">17:45</time></a></div>
</div></div>
</section>''';

/// Respuesta de la API DOC de GDELT (artlist, JSON).
const gdeltJson = {
  'articles': [
    {
      'url': 'https://shape.nato.int/news-releases/nato-jets-scrambled-over-baltic',
      'title': 'NATO jets scrambled over the Baltic Sea',
      'seendate': '20261220T101500Z',
      'domain': 'shape.nato.int',
      'language': 'English',
      'sourcecountry': 'Belgium',
    },
    {
      'url': 'https://www.nato.int/en/news-and-events/articles/news/2026/12/19/secretary-general-visits-latvia',
      'title': 'Secretary General visits Latvia',
      'seendate': '20261219T090000Z',
      'domain': 'nato.int',
    },
    {
      'url': 'https://www.army.md/ro/comunicate-de-presa/survol-neautorizat-spatiului-aerian',
      'title': 'Survol neautorizat al spațiului aerian al Republicii Moldova',
      'seendate': '20261218T140600Z',
      'domain': 'army.md',
    },
    {'url': 'https://example.org/other', 'title': 'Unrelated article title', 'seendate': '20261219T090000Z'},
  ],
};

void main() {
  group('fechas', () {
    test('formatos de las webs de los ministerios', () {
      expect(LooseDate.parse('18.12.2026'), DateTime.utc(2026, 12, 18));
      expect(LooseDate.parse('04/12/2026'), DateTime.utc(2026, 12, 4));
      expect(LooseDate.parse('12/04/2026', order: DateOrder.mdy), DateTime.utc(2026, 12, 4));
      expect(LooseDate.parse('10/30/2026'), DateTime.utc(2026, 10, 30), reason: 'no puede ser día.mes');
      expect(LooseDate.parse('Vin, 12/18/2026 - 14:06', order: DateOrder.mdy), DateTime.utc(2026, 12, 18, 14, 6));
      expect(LooseDate.parse('14 December 2026, 14:32'), DateTime.utc(2026, 12, 14, 14, 32));
      expect(LooseDate.parse('19 grudnia 2026'), DateTime.utc(2026, 12, 19));
      expect(LooseDate.parse('20 декабря 2026'), DateTime.utc(2026, 12, 20));
      expect(LooseDate.parse('December 3, 2026'), DateTime.utc(2026, 12, 3));
      expect(LooseDate.parse('2026-12-20T22:30:02+00:00'), DateTime.utc(2026, 12, 20, 22, 30, 2));
      expect(LooseDate.parse('sin fecha'), isNull);
    });

    test('el RSS de Drupal de Moldavia (pubDate con barras y día en rumano)', () {
      const rss = '''<rss version="2.0"><channel>
<item><title>În perioada 12-18 decembrie a fost înregistrat un survol neautorizat al spațiului aerian</title>
<link>https://www.army.md/ro/comunicate-de-presa/perioada-12-18-decembrie</link><pubDate>Vin, 12/18/2026 - 14:06</pubDate>
<description>x</description></item></channel></rss>''';
      expect(FeedReader.parse(rss).single.at, DateTime.utc(2026, 12, 18, 14, 6));
    });
  });

  group('vías', () {
    test('página de noticias: comunicados con su fecha, sin menús ni otros ministerios', () {
      final r = HtmlListRoute(
        Uri.parse('https://www.gov.pl/web/obrona-narodowa'),
        link: RegExp(r'^https://www\.gov\.pl/web/obrona-narodowa/[a-z0-9]+(?:-[a-z0-9]+){3,}$'),
        needDate: true,
      );
      final items = r.read(govPl, r.page);
      expect(items.map((i) => i.title), [
        'Blisko 3 mld zł na bezpieczeństwo, infrastrukturę i ochronę ludności',
        'Huta Stalowa Wola przyspiesza produkcję BORSUKÓW',
      ]);
      expect(items.first.at, DateTime.utc(2026, 12, 18));
      expect(items.first.url, startsWith('https://www.gov.pl/web/obrona-narodowa/blisko-3-mld'));
    });

    test('página con fechas al estilo de EE. UU. y enlaces repetidos (imagen + titular)', () {
      final r = HtmlListRoute(
        Uri.parse('https://www.mod.gov.lv/en'),
        link: RegExp(r'^https://www\.mod\.gov\.lv/en/news/[a-z0-9-]{12,}$'),
        order: DateOrder.mdy,
      );
      final items = r.read(modLv, r.page);
      expect(items, hasLength(3));
      expect(items[0].at, isNull);
      expect(items[1].at, DateTime.utc(2026, 12, 4));
      expect(items[2].title, startsWith('EU drone and counter-drone'));
      expect(items[2].at, DateTime.utc(2026, 10, 30, 9));
    });

    test('si la página cambia y el selector se queda vacío, la vía falla con aviso', () async {
      final net = FakeWatchNet({'https://www.mod.gov.lv/en': '<html><body><p>Nuevo diseño</p></body></html>'});
      final r = HtmlListRoute(Uri.parse('https://www.mod.gov.lv/en'), link: RegExp(r'/en/news/'));
      expect(() => r.fetch(ctx(net, WatchStore())), throwsA(isA<RouteEmpty>()));
    });

    test('mapa del sitio: índice → hijo más nuevo, filtro y titulares de la página (con caché)', () async {
      final net = FakeWatchNet({
        'https://www.forsvarsmakten.se/sitemap.xml': fmIndex,
        'https://www.forsvarsmakten.se/sv/sitemap.xml': fmSv,
        'https://www.forsvarsmakten.se/en/sitemap.xml': '<urlset/>',
        'https://www.forsvarsmakten.se/sv/organisation/flygvapnet/nyheter/stridsflyg':
            '<html><head><meta property="og:title" content="Stridsflyg lyfter med förnybart drivmedel"></head></html>',
        'https://www.forsvarsmakten.se/sv/organisation/flygvapnet/nyheter/ny-nordisk': '<html><title>x</title></html>',
      });
      final store = WatchStore();
      final r = SitemapRoute(
        Uri.parse('https://www.forsvarsmakten.se/sitemap.xml'),
        childInclude: RegExp('/sv/'),
        include: RegExp(r'/nyheter/[a-z0-9-]{8,}/?$'),
        titles: 2,
      );
      final items = await r.fetch(ctx(net, store));
      expect(items.map((i) => i.title), [
        'Stridsflyg lyfter med förnybart drivmedel',
        'Ny nordisk utbildning starker flygvapnens samarbete', // sin og:title válido: del enlace
      ]);
      expect(items.first.at, DateTime.utc(2026, 12, 11, 8));
      final opened = net.requested.length;
      await r.fetch(ctx(net, store));
      expect(net.requested.length - opened, 3, reason: 'índice + hijo + solo la página sin título guardado');
    });

    test('news-sitemap: titular y fecha de publicación de Google News', () {
      final r = SitemapRoute.read(newsSitemap);
      expect(r.urls.single.title, 'Drone crossed into Latvian airspace over Ludza');
      expect(r.urls.single.at, DateTime.utc(2026, 12, 20, 18));
    });

    test('Telegram: el texto propio (no la cita), lo más nuevo primero y el filtro de fronteras', () async {
      final items = TelegramRoute.parse(tgKpszsu);
      expect(items.first.url, 'https://t.me/kpszsu/90701');
      expect(items.first.title, 'Ударний БпЛА з Одещини в бік Молдови!');
      expect(items.first.summary, isNot(contains('цитата')));
      expect(items.first.at, DateTime.utc(2026, 12, 20, 15, 45, 12));
      final net = FakeWatchNet({'https://t.me/s/kpszsu': tgKpszsu});
      final kept = await const TelegramRoute('kpszsu', keep: Ministries.uaBorder).fetch(ctx(net, WatchStore()));
      expect(kept.map((i) => i.url), ['https://t.me/kpszsu/90701']);
    });

    test('los canales de medios sancionados no se leen', () async {
      expect(EuSanctions.isBlockedTelegram('rt_russian'), isTrue);
      expect(EuSanctions.isBlocked(Uri.parse('https://t.me/s/rt_russian')), isTrue);
      expect(EuSanctions.isBlockedTelegram('mod_russia'), isFalse);
      expect(EuSanctions.isBlockedTelegram('MID_Russia'), isFalse);
      final net = FakeWatchNet({'https://t.me/s/': tgKpszsu});
      expect(() => const TelegramRoute('rt_russian').fetch(ctx(net, WatchStore())), throwsA(isA<WatchNetError>()));
    });
  });

  group('GDELT', () {
    test('una consulta combinada por hora, repartida por dominio y subdominio', () async {
      final pool = GdeltDomainPool();
      final shape = GdeltRoute(pool, 'nato.int', only: RegExp(r'//shape\.nato\.int/'));
      final md = GdeltRoute(pool, 'army.md');
      final net = FakeWatchNet({'https://api.gdeltproject.org/api/v2/doc/doc': gdeltJson});
      final store = WatchStore();
      final s = await shape.fetch(ctx(net, store));
      expect(s.single.title, 'NATO jets scrambled over the Baltic Sea');
      expect(s.single.at, DateTime.utc(2026, 12, 20, 10, 15));
      final m = await md.fetch(ctx(net, store, now.add(const Duration(minutes: 5))));
      expect(m.single.url, contains('army.md'));
      expect(net.requested, hasLength(1), reason: 'una sola consulta para las dos vías');
      expect(net.requested.single.toString(), contains('domain%3Anato.int%20OR%20domain%3Aarmy.md'));
      await md.fetch(ctx(net, store, now.add(const Duration(minutes: 61))));
      expect(net.requested, hasLength(2), reason: 'pasada la hora, otra');
    });

    test('ante un 429 espera cada vez más y dice por qué no hay nada', () async {
      final pool = GdeltDomainPool();
      final r = GdeltRoute(pool, 'mod.bg');
      final net = FakeWatchNet({'https://api.gdeltproject.org/': const WatchNetError('Error 429', status: 429)});
      final store = WatchStore();
      await expectLater(r.fetch(ctx(net, store)), throwsA(isA<RouteEmpty>()));
      // A las 1,5 h no se vuelve a pedir: el 429 pide 2 h.
      await expectLater(r.fetch(ctx(net, store, now.add(const Duration(minutes: 90)))), throwsA(isA<RouteEmpty>()));
      expect(net.requested, hasLength(1));
      await expectLater(r.fetch(ctx(net, store, now.add(const Duration(hours: 2, minutes: 1)))), throwsA(isA<RouteEmpty>()));
      expect(net.requested, hasLength(2));
    });
  });

  group('cadena de respaldo', () {
    ChainCollector chain(GdeltDomainPool pool) => ChainCollector(
      source: src,
      routes: [
        RssRoute(Uri.parse('https://mod.example/feed')),
        const TelegramRoute('mod_example'),
        GdeltRoute(pool, 'army.md'),
      ],
    );

    test('si la principal falla pasa a la siguiente y apunta por dónde se leyó', () async {
      final net = FakeWatchNet({
        'https://mod.example/feed': const WatchNetError('Error 404', status: 404),
        'https://t.me/s/mod_example': tgKpszsu,
      });
      final store = WatchStore();
      final got = await chain(GdeltDomainPool()).collect(ctx(net, store));
      expect(got, hasLength(2));
      expect(got.first.tags, containsAll(['east', 'official', 'via:telegram', 'respaldo']));
      expect(got.first.countries, {'LV'});
      final st = SourceRoutes.read(store)['test-mod']!;
      expect(st.ok, isTrue);
      expect(st.primary, isFalse);
      expect(st.via, 'telegram');
      expect(st.describe(), 'Leída por respaldo: Telegram. Antes falló RSS: Error 404.');
    });

    test('una vía vieja (como el RSS de 2022 de la OTAN) cede a la siguiente', () async {
      const old = '''<rss><channel><item><title>NATO summit in Madrid</title><link>https://n/1</link>
<pubDate>Wed, 29 Jun 2022 10:00:00 GMT</pubDate></item></channel></rss>''';
      final net = FakeWatchNet({
        'https://mod.example/feed': old,
        'https://t.me/s/mod_example': const WatchNetError('Error 500', status: 500),
        'https://api.gdeltproject.org/': gdeltJson,
      });
      final store = WatchStore();
      final got = await chain(GdeltDomainPool()).collect(ctx(net, store));
      expect(got.single.url, contains('army.md'));
      expect(got.single.tags, contains('via:gdelt'));
      final st = SourceRoutes.read(store)['test-mod']!;
      expect(st.tried.first.note, startsWith('vieja: lo último es del 29/6/2022'));
    });

    test('si ninguna funciona, la salud lo dice con el motivo de cada vía', () async {
      final net = FakeWatchNet({
        'https://mod.example/feed': const WatchNetError('Error 404', status: 404),
        'https://t.me/s/mod_example': '<html>vacío</html>',
        'https://api.gdeltproject.org/': {'articles': <Object>[]},
      });
      final store = WatchStore();
      await expectLater(
        chain(GdeltDomainPool()).collect(ctx(net, store)),
        throwsA(
          isA<WatchNetError>().having(
            (e) => e.message,
            'message',
            allOf(contains('Ninguna vía funciona'), contains('RSS: Error 404'), contains('Telegram'), contains('GDELT')),
          ),
        ),
      );
      expect(SourceRoutes.read(store)['test-mod']!.describe(), startsWith('Ninguna vía funciona ahora.'));
    });

    test('lo que no trae fecha toma la de la primera vez que se vio', () async {
      final net = FakeWatchNet({'https://www.mod.gov.lv/en': modLv});
      final c = ChainCollector(
        source: src,
        routes: [
          HtmlListRoute(
            Uri.parse('https://www.mod.gov.lv/en'),
            link: RegExp(r'^https://www\.mod\.gov\.lv/en/news/[a-z0-9-]{12,}$'),
            order: DateOrder.mdy,
          ),
        ],
      );
      final store = WatchStore();
      final first = await c.collect(ctx(net, store));
      expect(first.first.at, now);
      expect(first, hasLength(2), reason: 'el de octubre pasa del mes');
      final later = await c.collect(ctx(net, store, now.add(const Duration(days: 2))));
      expect(later.first.at, now, reason: 'la misma fecha, no la de hoy');
      expect(SourceRoutes.read(store)['test-mod']!.describe(), 'Al día por su vía principal (página de noticias).');
    });
  });

  group('flanco', () {
    test('las fuentes nuevas: ids únicos, idioma, nada sancionado, GDELT compartido', () {
      final pool = GdeltDomainPool();
      final cs = EastPart.defaultCollectors(pool);
      final ids = cs.map((c) => c.id).toList();
      expect(ids.toSet().length, ids.length);
      expect(
        ids,
        containsAll(['east-nato', 'east-shape', 'east-isw', 'east-mon-pl', 'east-mod-lv', 'east-defmin-fi', 'east-raja-fi',
          'east-fm-se', 'east-fd-no', 'east-army-md', 'east-mod-bg', 'east-kpszsu', 'east-mod-ru', 'east-mod-by']),
      );
      for (final c in cs.whereType<ChainCollector>()) {
        expect(EuSanctions.isBlockedUrl(c.source.url), isFalse, reason: c.id);
        for (final r in c.routes) {
          expect(EuSanctions.isBlockedUrl(r.where.split(' ').first), isFalse, reason: '${c.id} ${r.where}');
        }
      }
      expect(pool.chunks.expand((c) => c), containsAll(['nato.int', 'army.md', 'mod.gov.lv']));
      expect(pool.chunks.every((c) => c.length <= 5), isTrue);
      expect(ForeignMinistries.collectors().map((c) => c.source.id), ['voice-mid-ru', 'voice-mfa-by', 'voice-msz-pl']);
      expect(ForeignMinistries.collectors().first.dimension, Dimension.voices);
      final voices = VoicesPart();
      expect(voices.collectors.map((c) => c.id), containsAll(['voice-mid-ru', 'voice-mfa-by', 'voice-msz-pl']));
      expect(voices.sources.map((s) => s.id), contains('voice-mid-ru'));
    });

    test('el clasificador entiende los idiomas nuevos', () {
      final md = EastClassifier.read(
        'În perioada 12-18 decembrie a fost înregistrat un survol neautorizat al spațiului aerian',
        countries: const {'MD'},
        official: true,
      );
      expect(md?.dim.name, 'incursion');
      final se = EastClassifier.read('Drönare observerade över Gotland', official: true);
      expect(se?.country, 'SE');
      expect(se?.dim.name, 'incursion');
      final ua = EastClassifier.read('Ударний БпЛА з Одещини в бік Молдови!');
      expect(ua?.country, 'MD');
      final by = EastClassifier.read('Начались учения войск в Гродненской области', countries: const {'BY'}, official: true);
      expect(by?.dim.name, 'military');
      expect(Ministries.ruFlank('Учения Балтийского флота в Калининградской области'), isTrue);
      expect(Ministries.ruFlank('Группировка войск «Север» освободила населённый пункт'), isFalse);
    });

    test('la Fuerza Aérea ucraniana entra al flanco solo por lo que cruza hacia sus vecinos', () async {
      final net = FakeWatchNet({'https://t.me/s/kpszsu': tgKpszsu});
      final c = EastPart.defaultCollectors().whereType<ChainCollector>().firstWhere((c) => c.id == 'east-kpszsu');
      final got = await c.collect(ctx(net, WatchStore()));
      expect(got.single.title, contains('Молдови'));
      expect(got.single.lang, 'uk');
      expect(got.single.tags, contains('via:telegram'));
    });
  });
}
