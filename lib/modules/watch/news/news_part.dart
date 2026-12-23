import '../../../core/countries.dart';
import '../../../core/news.dart';
import '../../../core/origins.dart';
import '../../../core/watch.dart';
import '../dims/feed.dart';
import '../net.dart';
import '../part.dart';

/// Un medio con RSS público: titular, entradilla y enlace (nunca el texto).
class NewsFeed {
  const NewsFeed(this.id, this.name, this.url, this.site, this.lang, this.bloc, this.reliability, {this.country});
  final String id;
  final String name;
  final String url;
  final String site;
  final String lang;
  final Bloc bloc;
  final Reliability reliability;
  final String? country;

  IntelSource get source => IntelSource(
    id: 'news:$id',
    name: name,
    bloc: bloc,
    kind: WatchSourceKind.media,
    reliability: reliability,
    url: site,
    lang: lang,
    country: country,
  );

  static const all = [
    // En español: se leen tal cual, sin esperar a la traducción.
    NewsFeed('bbc-mundo', 'BBC Mundo', 'https://feeds.bbci.co.uk/mundo/rss.xml', 'https://www.bbc.com/mundo', 'es', Bloc.euNato, Reliability.b),
    NewsFeed('dw-es', 'DW Español', 'https://rss.dw.com/xml/rss-sp-all', 'https://www.dw.com/es', 'es', Bloc.euNato, Reliability.b),
    NewsFeed('f24-es', 'France 24 Español', 'https://www.france24.com/es/rss', 'https://www.france24.com/es', 'es', Bloc.euNato, Reliability.b),
    NewsFeed('euronews-es', 'Euronews Español', 'https://es.euronews.com/rss', 'https://es.euronews.com', 'es', Bloc.euNato, Reliability.b),
    NewsFeed('elpais', 'El País', 'https://feeds.elpais.com/mrss-s/pages/ep/site/elpais.com/section/internacional/portada', 'https://elpais.com', 'es', Bloc.euNato, Reliability.b),
    NewsFeed('abc', 'ABC', 'https://www.abc.es/rss/2.0/internacional/', 'https://www.abc.es', 'es', Bloc.euNato, Reliability.b),
    NewsFeed('onu', 'Noticias ONU', 'https://news.un.org/feed/subscribe/es/news/all/rss.xml', 'https://news.un.org/es', 'es', Bloc.intl, Reliability.b),
    // Bélgica.
    NewsFeed('brussels-times', 'The Brussels Times', 'https://www.brusselstimes.com/google-news-sitemap.xml', 'https://www.brusselstimes.com', 'en', Bloc.euNato, Reliability.b, country: 'BE'),
    NewsFeed('vrt', 'VRT NWS', 'https://www.vrt.be/vrtnws/nl.rss.headlines.xml', 'https://www.vrt.be/vrtnws/nl', 'nl', Bloc.euNato, Reliability.b, country: 'BE'),
    NewsFeed('rtbf', 'RTBF', 'https://rss.rtbf.be/article/rss/highlight_rtbf_info.xml', 'https://www.rtbf.be', 'fr', Bloc.euNato, Reliability.b, country: 'BE'),
    // Mundo.
    NewsFeed('bbc', 'BBC News', 'https://feeds.bbci.co.uk/news/world/rss.xml', 'https://www.bbc.com/news', 'en', Bloc.euNato, Reliability.b),
    NewsFeed('guardian', 'The Guardian', 'https://www.theguardian.com/world/rss', 'https://www.theguardian.com', 'en', Bloc.euNato, Reliability.b),
    NewsFeed('sky', 'Sky News', 'https://feeds.skynews.com/feeds/rss/world.xml', 'https://news.sky.com', 'en', Bloc.euNato, Reliability.b),
    NewsFeed('politico-eu', 'Politico Europe', 'https://www.politico.eu/feed/', 'https://www.politico.eu', 'en', Bloc.euNato, Reliability.b),
    NewsFeed('nyt', 'The New York Times', 'https://rss.nytimes.com/services/xml/rss/nyt/World.xml', 'https://www.nytimes.com', 'en', Bloc.us, Reliability.b),
    NewsFeed('npr', 'NPR', 'https://feeds.npr.org/1004/rss.xml', 'https://www.npr.org', 'en', Bloc.us, Reliability.b),
    NewsFeed('aljazeera', 'Al Jazeera', 'https://www.aljazeera.com/xml/rss/all.xml', 'https://www.aljazeera.com', 'en', Bloc.arab, Reliability.c),
    NewsFeed('hindu', 'The Hindu', 'https://www.thehindu.com/news/international/feeder/default.rss', 'https://www.thehindu.com', 'en', Bloc.india, Reliability.b),
    NewsFeed('scmp', 'South China Morning Post', 'https://www.scmp.com/rss/91/feed/', 'https://www.scmp.com', 'en', Bloc.china, Reliability.c),
  ];
}

class NewsFeedCollector implements Collector {
  NewsFeedCollector(this.feed);
  final NewsFeed feed;

  @override
  String get id => 'news:${feed.id}';
  @override
  List<IntelSource> get sources => [feed.source];
  @override
  Speed get speed => Speed.fast;
  @override
  bool get heavy => false;

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final xml = await c.net.text(Uri.parse(feed.url), accept: 'application/rss+xml, application/xml;q=0.9, */*;q=0.5');
    final out = parse(xml, c.now);
    if (out.isEmpty) throw const WatchNetError('Sin titulares recientes');
    return out;
  }

  List<Observation> parse(String xml, DateTime now) => [
    for (final e in (xml.contains('<urlset') ? FeedReader.newsSitemap(xml) : FeedReader.parse(xml)).take(40))
      if (e.at case final at? when now.difference(at) <= NewsDesk.window && e.title.length >= 12)
        Observation(
          id: stableId('n:${feed.id}', e.link.isEmpty ? e.title : e.link),
          sourceId: id,
          at: at.isAfter(now) ? now : at,
          title: FeedReader.clean(e.title, max: 220),
          summary: e.summary,
          url: e.link.isEmpty ? null : e.link,
          lang: feed.lang,
          dimension: Dimension.world,
          countries: {?feed.country},
          tags: const {'news'},
        ),
  ];
}

/// Noticias en vivo: agrupa lo que cuentan los medios (y la prensa de
/// ciberseguridad) en sucesos, los ordena, avisa de lo gordo y lo pone en el
/// briefing.
class NewsPart implements WatchPart {
  NewsPart({this.feeds = NewsFeed.all}) : _byId = {for (final f in feeds) 'news:${f.id}': f};
  final List<NewsFeed> feeds;
  final Map<String, NewsFeed> _byId;

  @override
  String get id => 'news';

  @override
  late final List<Collector> collectors = [for (final f in feeds) NewsFeedCollector(f)];

  static const _cyberNames = {
    'dims:cyber-record': 'The Record',
    'dims:cyber-bleeping': 'BleepingComputer',
    'dims:cyber-securityweek': 'SecurityWeek',
    'dims:cyber-thn': 'The Hacker News',
  };

  @override
  Future<void> analyze(WatchRun run) async {
    final since = run.now.subtract(NewsDesk.window);
    final refs = [
      for (final o in run.store.observations(since: since))
        if (o.tags.contains('news') || o.tags.contains('cyberpress'))
          NewsRef(
            id: o.id,
            outlet: _byId[o.sourceId]?.name ?? _cyberNames[o.sourceId] ?? o.sourceId,
            title: o.title,
            summary: o.shownSummary,
            url: o.url,
            at: o.at,
            lang: o.lang,
            bloc: _byId[o.sourceId]?.bloc ?? Bloc.intl,
            titleEs: o.titleEs,
          ),
    ];
    final home = Countries.byCode(run.home)?.name ?? run.home;
    final stories = NewsDesk.stories(refs, run.now, home: run.home);
    run.publish(
      NewsBoard(
        source: 'watch',
        at: run.now,
        stories: stories,
        home: home,
        headlines: refs.length,
        outletsOk: [
          for (final c in collectors)
            if (run.store.health[c.id]?.fresh(run.now, const Duration(hours: 3)) ?? false) c,
        ].length,
        outletsTotal: collectors.length,
      ),
    );
    if (stories.isEmpty) return;

    _alert(run, stories, home);
    final top = stories.where((s) => s.outlets.length >= 2 || s.reach == NewsReach.home).take(6).toList();
    run.publish(
      BriefContribution(
        source: 'watch',
        at: run.now,
        part: id,
        items: [
          for (final (i, s) in top.indexed)
            BriefItem(
              section: i < 3
                  ? BriefSection.essentials
                  : s.reach == NewsReach.home
                  ? BriefSection.belgium
                  : BriefSection.changes,
              text: '${s.title}${s.outlets.length > 1 ? ' (${s.outlets.length} medios)' : ''}',
              at: s.lastAt,
              weight: 0.97 - i * 0.04,
              basis: [for (final r in s.refs.take(5)) r.id],
              url: s.refs.first.url,
            ),
        ],
      ),
    );
  }

  /// El país del que más hablan sus titulares (el tuyo, si te toca).
  static String? _country(WatchRun run, NewsStory s) {
    if (s.reach == NewsReach.home) return run.home;
    final votes = <String, int>{};
    for (final r in s.refs) {
      for (final c in Countries.mentionedIn(r.title)) {
        votes[c.code] = (votes[c.code] ?? 0) + 1;
      }
    }
    if (votes.isEmpty) return null;
    return (votes.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
  }

  /// Avisa una sola vez por suceso, y solo de lo gordo y reciente. En la
  /// primera vuelta no avisa: todo parecería nuevo.
  void _alert(WatchRun run, List<NewsStory> stories, String home) {
    final st = run.store.part(id);
    final seen = {...?((st is Map ? st['alerted'] : null) as List?)?.map((e) => '$e')};
    final first = st == null;
    final big = [
      for (final s in stories)
        if (s.severe &&
            run.now.difference(s.firstAt).inHours < 8 &&
            (s.outlets.length >= 6 || (s.outlets.length >= 4 && s.reach != NewsReach.world) || (s.outlets.length >= 3 && s.reach == NewsReach.home)))
          s,
    ];
    for (final s in big) {
      final known = s.refs.any((r) => seen.contains(r.id));
      seen.addAll(s.refs.map((r) => r.id));
      if (known || first) continue;
      final origins = Origins.ofNews(s.refs);
      run.alert(
        IntelAlert(
          source: 'watch',
          at: run.now,
          key: 'news:${s.id}',
          priority: IntelPriority.p1,
          origins: origins.length,
          originKeys: origins,
          country: _country(run, s),
          topic: switch (s.topic) {
            NewsTopic.war => 'military',
            NewsTopic.cyber => 'cyber',
            NewsTopic.disaster => 'natural',
            NewsTopic.health => 'health',
            NewsTopic.economy => 'economic',
            NewsTopic.politics => 'political',
            NewsTopic.tech || NewsTopic.other => null,
          },
          reach: s.reach.index,
          title: s.title,
          what: 'Lo cuentan ${s.outlets.length} medios: ${s.outlets.take(4).join(', ')}.',
          why: [
            '${s.outlets.length} medios de ${s.blocs.length} bloques, que cuentan como '
                '${origins.length} ${origins.length == 1 ? 'origen' : 'orígenes independientes'}',
            s.topic.label,
          ],
          meaning: NewsDesk.why(s, home),
          actions: [NewsDesk.action(s)],
          basis: [for (final r in s.refs.take(8)) r.id],
          url: s.refs.first.url,
        ),
      );
    }
    final list = seen.toList();
    run.store.setPart(id, {'alerted': list.length > 400 ? list.sublist(list.length - 400) : list});
  }
}
