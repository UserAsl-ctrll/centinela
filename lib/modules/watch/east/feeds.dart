import '../../../core/watch.dart';
import '../common/feed.dart';
import '../part.dart';
import 'classify.dart';

export '../common/feed.dart' show FeedEntry, FeedReader;

/// Una fuente RSS/Atom del flanco. Las oficiales (ministerios de defensa)
/// se guardan enteras; las demás (agencias), solo lo que trata del flanco.
class EastFeedCollector implements Collector {
  EastFeedCollector({required this.source, required this.feed, this.speed = Speed.medium, this.keepAll = false});

  final IntelSource source;
  final Uri feed;
  @override
  final Speed speed;

  /// Guardar todo (fuentes del flanco) o solo lo clasificado.
  final bool keepAll;

  @override
  String get id => source.id;
  @override
  bool get heavy => false;
  @override
  List<IntelSource> get sources => [source];

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final entries = FeedReader.parse(await c.net.text(feed, accept: 'application/rss+xml, application/atom+xml, */*'));
    final official = source.kind == WatchSourceKind.official;
    return [
      for (final e in entries.take(60))
        if (keepAll || EastClassifier.read(e.title, summary: e.summary, official: official) != null)
          Observation(
            id: stableId('east', e.link.isNotEmpty ? e.link : '${source.id}|${e.title}'),
            sourceId: source.id,
            at: (e.at ?? c.now).isAfter(c.now) ? c.now : (e.at ?? c.now),
            title: e.title,
            summary: e.summary,
            url: e.link.isEmpty ? null : e.link,
            lang: source.lang,
            dimension: Dimension.eastFlank,
            countries: {?source.country},
            tags: {'east', if (official) 'official'},
          ),
    ];
  }
}

/// Comunicados del Ministerio de Defensa de Rumanía: no tiene RSS; se leen
/// los enlaces de su lista (`/cpresa/<id>_<título>`).
class MapnCollector implements Collector {
  MapnCollector(this.source);
  final IntelSource source;

  static final page = Uri.parse('https://english.mapn.ro/cpresa/index.php');
  static final _link = RegExp(r'''href=["'](?:https?://english\.mapn\.ro)?/?cpresa/(\d+)_([^"'#?]+)["']''');

  @override
  String get id => source.id;
  @override
  Speed get speed => Speed.medium;
  @override
  bool get heavy => false;
  @override
  List<IntelSource> get sources => [source];

  static List<({int n, String title, String url})> links(String html) {
    final seen = <int>{};
    return [
      for (final m in _link.allMatches(html))
        if (seen.add(int.parse(m.group(1)!)))
          (
            n: int.parse(m.group(1)!),
            title: _decode(m.group(2)!.replaceAll('.aspx', '')).replaceAll(RegExp(r'[-_]+'), ' ').trim(),
            url: 'https://english.mapn.ro/cpresa/${m.group(1)}_${m.group(2)}',
          ),
    ]..sort((a, b) => b.n.compareTo(a.n));
  }

  static String _decode(String s) {
    try {
      return Uri.decodeComponent(s);
    } on ArgumentError {
      return s;
    }
  }

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final html = await c.net.text(page, accept: 'text/html');
    return [
      for (final l in links(html).take(25))
        Observation(
          id: stableId('east', l.url),
          sourceId: source.id,
          at: c.now,
          title: l.title,
          url: l.url,
          lang: 'en',
          dimension: Dimension.eastFlank,
          countries: const {'RO'},
          tags: const {'east', 'official'},
        ),
    ];
  }
}
