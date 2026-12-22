import '../../../core/watch.dart';
import '../net.dart';
import '../part.dart';
import 'feed.dart';
import 'sources.dart';
import 'util.dart';

/// Productos que usa casi todo el mundo: un fallo explotado en ellos es
/// asunto de cualquiera, no solo de informáticos.
abstract final class Software {
  static const consumer = [
    'apple', 'google chrome', 'chromium', 'android', 'microsoft windows', 'microsoft office', 'microsoft edge',
    'mozilla', 'firefox', 'winrar', '7-zip', 'whatsapp', 'samsung mobile', 'adobe acrobat', 'ios', 'macos', 'safari',
  ];
  static const enterprise = [
    'fortinet', 'cisco', 'ivanti', 'citrix', 'vmware', 'microsoft exchange', 'microsoft sharepoint', 'palo alto',
    'sonicwall', 'f5', 'juniper', 'atlassian', 'progress', 'oracle',
  ];

  static bool isConsumer(String vendorProduct) {
    final t = vendorProduct.toLowerCase();
    return consumer.any(t.contains);
  }

  static bool isEnterprise(String vendorProduct) {
    final t = vendorProduct.toLowerCase();
    return enterprise.any(t.contains);
  }
}

/// CISA KEV: fallos que ya se están explotando. Solo los añadidos en los
/// últimos 30 días.
class KevCollector implements Collector {
  static final uri = Uri.parse('https://www.cisa.gov/sites/default/files/feeds/known_exploited_vulnerabilities.json');

  @override
  String get id => 'dims:kev';
  @override
  List<IntelSource> get sources => const [DimSources.kev];
  @override
  Speed get speed => Speed.daily;
  @override
  bool get heavy => false;

  @override
  Future<List<Observation>> collect(CollectContext c) async => parse(await c.net.json(uri), c.now);

  static List<Observation> parse(Object? json, DateTime now) {
    final vulns = DimUtil.map(json)['vulnerabilities'];
    if (vulns is! List) return const [];
    final since = now.subtract(const Duration(days: 30));
    final out = <Observation>[];
    for (final v in vulns) {
      final m = DimUtil.map(v);
      final cve = DimUtil.str(m['cveID']);
      final added = DateTime.tryParse(DimUtil.str(m['dateAdded']));
      if (cve.isEmpty || added == null || added.isBefore(since)) continue;
      final vp = '${DimUtil.str(m['vendorProject'])} ${DimUtil.str(m['product'])}'.trim();
      out.add(
        Observation(
          id: 'kev:$cve',
          sourceId: DimSources.kev.id,
          at: DateTime.utc(added.year, added.month, added.day, 12),
          title: '$vp: ${DimUtil.str(m['vulnerabilityName'])} ($cve)',
          summary: FeedReader.clean(DimUtil.str(m['shortDescription']), max: 240),
          url: 'https://nvd.nist.gov/vuln/detail/$cve',
          dimension: Dimension.cyber,
          tags: {
            'kev',
            if (Software.isConsumer(vp)) 'consumer',
            if (Software.isEnterprise(vp)) 'enterprise',
            if (DimUtil.str(m['knownRansomwareCampaignUse']) == 'Known') 'ransomware',
          },
        ),
      );
    }
    return out;
  }
}

/// Avisos en RSS de un CERT (CERT-EU, CCB Bélgica).
class CertFeedCollector implements Collector {
  CertFeedCollector({required this.source, required this.feed, required this.tag, this.country});
  final IntelSource source;
  final String feed;
  final String tag;
  final String? country;

  static CertFeedCollector certEu() => CertFeedCollector(
    source: DimSources.certEu,
    feed: 'https://cert.europa.eu/publications/security-advisories-rss',
    tag: 'certeu',
  );

  static CertFeedCollector ccb() =>
      CertFeedCollector(source: DimSources.ccb, feed: 'https://ccb.belgium.be/advisories.xml', tag: 'ccb', country: 'BE');

  /// Prensa de ciberseguridad (titulares del día).
  static List<CertFeedCollector> press() => [
    CertFeedCollector(source: DimSources.theRecord, feed: 'https://therecord.media/feed', tag: 'cyberpress'),
    CertFeedCollector(source: DimSources.bleeping, feed: 'https://www.bleepingcomputer.com/feed/', tag: 'cyberpress'),
    CertFeedCollector(source: DimSources.securityWeek, feed: 'https://www.securityweek.com/feed/', tag: 'cyberpress'),
    CertFeedCollector(source: DimSources.hackerNews, feed: 'https://feeds.feedburner.com/TheHackersNews', tag: 'cyberpress'),
  ];

  /// Palabras que marcan un aviso grave en el título.
  static final critical = RegExp(
    r'critical|kritiek|critique|patch immediately|actively exploited|exploited in the wild|zero-day|0-day',
    caseSensitive: false,
  );

  @override
  String get id => source.id;
  @override
  List<IntelSource> get sources => [source];
  @override
  Speed get speed => Speed.medium;
  @override
  bool get heavy => false;

  @override
  Future<List<Observation>> collect(CollectContext c) async =>
      parse(await c.net.text(Uri.parse(feed), accept: 'application/rss+xml'), c.now);

  List<Observation> parse(String xml, DateTime now) => [
    for (final e in FeedReader.parse(xml).take(30))
      Observation(
        id: stableId(source.id, e.guid ?? e.link),
        sourceId: source.id,
        at: e.at ?? now,
        title: e.title,
        summary: e.summary,
        url: e.link,
        dimension: Dimension.cyber,
        countries: {?country},
        tags: {tag, if (critical.hasMatch(e.title)) 'critical'},
      ),
  ];
}

/// Ransomware.live: ataques reivindicados por grupos de ransomware. Solo se
/// guarda el grupo y el país (nunca el nombre de la víctima).
class RansomwareCollector implements Collector {
  static final uri = Uri.parse('https://api.ransomware.live/v2/recentvictims');

  @override
  String get id => 'dims:ransomware';
  @override
  List<IntelSource> get sources => const [DimSources.ransomware];
  @override
  Speed get speed => Speed.heavy;

  @override
  bool get heavy => true;

  @override
  Future<List<Observation>> collect(CollectContext c) async => parse(await c.net.json(uri), c.now);

  static List<Observation> parse(Object? json, DateTime now) {
    final list = json is List ? json : DimUtil.map(json)['victims'];
    if (list is! List) return const [];
    final out = <Observation>[];
    for (final v in list) {
      final m = DimUtil.map(v);
      final victim = DimUtil.str(m['victim'] ?? m['post_title']);
      final group = DimUtil.str(m['group'] ?? m['group_name']);
      final cc = DimUtil.str(m['country']).toUpperCase();
      final at = DateTime.tryParse(DimUtil.str(m['discovered'] ?? m['attackdate'] ?? m['published']));
      if (victim.isEmpty || group.isEmpty) continue;
      out.add(
        Observation(
          id: stableId('rw', '$group|$victim'),
          sourceId: DimSources.ransomware.id,
          at: at?.toUtc() ?? now,
          title: 'Ransomware: el grupo $group reivindica un ataque${cc.length == 2 ? ' ($cc)' : ''}',
          url: 'https://www.ransomware.live',
          dimension: Dimension.cyber,
          countries: {if (cc.length == 2) cc},
          tags: {'ransomware', 'group:${group.toLowerCase()}'},
        ),
      );
    }
    return out;
  }
}

/// Cloudflare Radar: cortes de internet en Bélgica. Opcional, con la clave
/// gratuita del usuario (`keys['cloudflare']`).
class CloudflareOutagesCollector implements Collector {
  CloudflareOutagesCollector({this.location = 'BE'});
  final String location;

  Uri get uri => Uri.parse(
    'https://api.cloudflare.com/client/v4/radar/annotations/outages?location=$location&dateRange=7d&format=json',
  );

  @override
  String get id => 'dims:cloudflare';
  @override
  List<IntelSource> get sources => const [DimSources.cloudflare];
  @override
  Speed get speed => Speed.medium;
  @override
  bool get heavy => false;

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final key = c.keys['cloudflare'];
    if (key == null || key.isEmpty) return const [];
    try {
      return parse(await c.net.json(uri, headers: {'Authorization': 'Bearer $key'}), location, c.now);
    } on WatchNetError catch (e) {
      if (e.status == 401 || e.status == 403) throw const WatchNetError('Clave de Cloudflare no válida');
      rethrow;
    }
  }

  static List<Observation> parse(Object? json, String location, DateTime now) {
    final list = DimUtil.map(DimUtil.map(json)['result'])['annotations'];
    if (list is! List) return const [];
    return [
      for (final a in list)
        if (DimUtil.map(a) case final m when m['id'] != null)
          Observation(
            id: 'cf:${m['id']}',
            sourceId: DimSources.cloudflare.id,
            at: DateTime.tryParse(DimUtil.str(m['startDate']))?.toUtc() ?? now,
            title: 'Corte de internet ($location): ${DimUtil.str(DimUtil.map(m['outage'])['outageCause']).isEmpty ? 'causa sin indicar' : DimUtil.str(DimUtil.map(m['outage'])['outageCause'])}',
            summary: FeedReader.clean(DimUtil.str(m['description'])),
            url: 'https://radar.cloudflare.com/outage-center',
            dimension: Dimension.cyber,
            countries: {location},
            tags: const {'outage'},
          ),
    ];
  }
}

/// Historias de ciber del día: titulares de la prensa especializada agrupados
/// por palabras en común. Cuantos más medios lo cuentan y más grave suena, más
/// peso; si toca a Bélgica o Europa, más aún.
abstract final class CyberStories {
  static final incident = RegExp(
    r'hack|breach|leak|ransomware|ddos|cyber ?attack|cyberattack|outage|wiper|zero-day|0-day|exploited|stolen|extortion|'
    r'compromised|disrupt|takedown|botnet|espionage',
    caseSensitive: false,
  );
  static final severe = RegExp(
    r'\b(?:mass(?:ive)?|millions?|billions?|nationwide|country-wide|global|worldwide|government|ministry|parliament|'
    r'hospitals?|airports?|airlines?|banks?|railways?|power|grid|telecoms?|critical infrastructure|outage|ddos|wiper)\b',
    caseSensitive: false,
  );
  static final near = RegExp(
    r'belgi|europe|\beu\b|nato|netherlands|dutch|france|french|german|luxembourg|britain|british|\buk\b|poland|polish|ukrain',
    caseSensitive: false,
  );
  static const _stop = {
    'with', 'from', 'that', 'this', 'have', 'after', 'over', 'into', 'their', 'says', 'said', 'what', 'about', 'more',
    'than', 'were', 'will', 'your', 'they', 'been', 'hackers', 'attack', 'attacks', 'cyber', 'cyberattack', 'security',
    'data', 'new', 'used', 'using', 'week', 'news', 'report', 'warns', 'flaw', 'flaws',
  };

  static Set<String> _words(String t) => {
    for (final w in t.toLowerCase().split(RegExp('[^a-z0-9]+')))
      if (w.length > 3 && !_stop.contains(w)) w,
  };

  static List<({String title, String? url, DateTime at, int outlets, double weight, bool near})> of(
    Iterable<Observation> obs,
    DateTime now,
  ) {
    final recent =
        obs.where((o) => now.difference(o.at) <= const Duration(hours: 24) && incident.hasMatch(o.title)).toList()
          ..sort((a, b) => b.at.compareTo(a.at));
    final groups = <List<Observation>>[];
    for (final o in recent) {
      final w = _words(o.title);
      List<Observation>? home;
      for (final g in groups) {
        final gw = _words(g.first.title);
        final common = w.intersection(gw).length;
        final smaller = w.length < gw.length ? w.length : gw.length;
        if (common >= 3 || (common >= 2 && smaller > 0 && common / smaller >= 0.4)) {
          home = g;
          break;
        }
      }
      if (home == null) {
        groups.add([o]);
      } else {
        home.add(o);
      }
    }
    final out = [
      for (final g in groups)
        () {
          final outlets = {for (final o in g) o.sourceId}.length;
          final text = g.map((o) => o.title).join(' ');
          final isNear = near.hasMatch(text);
          final weight = (0.45 + 0.15 * (outlets - 1) + (severe.hasMatch(text) ? 0.1 : 0) + (isNear ? 0.1 : 0))
              .clamp(0.0, 0.95)
              .toDouble();
          final first = g.last; // el primero que lo contó
          return (title: g.first.title, url: first.url, at: g.first.at, outlets: outlets, weight: weight, near: isNear);
        }(),
    ]..sort((a, b) => b.weight != a.weight ? b.weight.compareTo(a.weight) : b.at.compareTo(a.at));
    return out;
  }
}
