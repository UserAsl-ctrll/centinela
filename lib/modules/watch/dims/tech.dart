import 'dart:async';

import '../../../core/watch.dart';
import '../net.dart';
import '../part.dart';
import 'feed.dart';
import 'sources.dart';
import 'util.dart';

/// arXiv: lo nuevo de robótica humanoide y de agentes de IA autónomos.
/// Una vez al día y con 3 s entre consultas (lo que pide arXiv).
class ArxivCollector implements Collector {
  ArxivCollector({this.pause = const Duration(seconds: 3)});
  final Duration pause;

  /// Etiqueta → consulta (sintaxis de search_query de arXiv).
  static const queries = {
    'robot': 'cat:cs.RO+AND+%28abs:humanoid+OR+abs:%22general-purpose+robot%22%29',
    'agent': 'cat:cs.AI+AND+%28abs:agentic+OR+abs:%22autonomous+agent%22+OR+abs:%22autonomous+agents%22%29',
  };

  static Uri uri(String q) => Uri.parse(
    'https://export.arxiv.org/api/query?search_query=$q&sortBy=submittedDate&sortOrder=descending&max_results=30',
  );

  @override
  String get id => 'dims:arxiv';
  @override
  List<IntelSource> get sources => const [DimSources.arxiv];
  @override
  Speed get speed => Speed.daily;
  @override
  bool get heavy => false;

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final out = <Observation>[];
    var first = true;
    for (final MapEntry(key: tag, value: q) in queries.entries) {
      if (!first && pause > Duration.zero) await Future<void>.delayed(pause);
      first = false;
      out.addAll(parse(await c.net.text(uri(q), accept: 'application/atom+xml'), tag));
    }
    return out;
  }

  static List<Observation> parse(String atom, String tag) => [
    for (final e in FeedReader.parse(atom))
      if (e.at != null)
        Observation(
          id: 'arxiv:${(e.guid ?? e.link).split('/abs/').last}',
          sourceId: DimSources.arxiv.id,
          at: e.at!,
          title: e.title,
          summary: FeedReader.clean(e.summary, max: 240),
          url: e.link.isEmpty ? e.guid : e.link,
          dimension: Dimension.tech,
          tags: {'arxiv', tag},
        ),
  ];
}

/// Hacker News: historias con tirón sobre robots, agentes, IA y empleo.
class HnCollector implements Collector {
  HnCollector({this.minPoints = 40});
  final int minPoints;

  static const topics = {
    'robot': 'humanoid robot',
    'agent': 'AI agents',
    'labor': 'AI layoffs',
    'automation': 'automation jobs',
  };

  Uri uri(String query, DateTime now) {
    final since = now.subtract(const Duration(days: 3)).millisecondsSinceEpoch ~/ 1000;
    return Uri.parse(
      'https://hn.algolia.com/api/v1/search?query=${Uri.encodeQueryComponent(query)}&tags=story'
      '&numericFilters=${Uri.encodeQueryComponent('created_at_i>$since,points>$minPoints')}&hitsPerPage=20',
    );
  }

  @override
  String get id => 'dims:hn';
  @override
  List<IntelSource> get sources => const [DimSources.hn];
  @override
  Speed get speed => Speed.medium;
  @override
  bool get heavy => false;

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final out = <Observation>[];
    for (final MapEntry(key: tag, value: q) in topics.entries) {
      out.addAll(parse(await c.net.json(uri(q, c.now)), tag));
    }
    return out;
  }

  static List<Observation> parse(Object? json, String tag) {
    final hits = DimUtil.map(json)['hits'];
    if (hits is! List) return const [];
    return [
      for (final h in hits)
        if (DimUtil.map(h) case final m when DimUtil.str(m['title']).isNotEmpty && m['objectID'] != null)
          Observation(
            id: 'hn:${m['objectID']}',
            sourceId: DimSources.hn.id,
            at: DateTime.tryParse(DimUtil.str(m['created_at']))?.toUtc() ??
                DateTime.fromMillisecondsSinceEpoch(((DimUtil.toNum(m['created_at_i']) ?? 0) * 1000).round(), isUtc: true),
            title: DimUtil.str(m['title']),
            url: DimUtil.str(m['url']).isNotEmpty
                ? DimUtil.str(m['url'])
                : 'https://news.ycombinator.com/item?id=${m['objectID']}',
            dimension: Dimension.tech,
            tags: {'hn', tag},
            values: {'points': DimUtil.toNum(m['points']) ?? 0, 'comments': DimUtil.toNum(m['num_comments']) ?? 0},
          ),
    ];
  }
}

/// Anuncios de laboratorios de IA: afirmaciones corporativas.
class LabFeedsCollector implements Collector {
  static const feeds = {
    'dims:openai': 'https://openai.com/news/rss.xml',
    'dims:deepmind': 'https://deepmind.google/blog/rss.xml',
    'dims:hf': 'https://huggingface.co/blog/feed.xml',
  };

  @override
  String get id => 'dims:labs';
  @override
  List<IntelSource> get sources => const [DimSources.openai, DimSources.deepmind, DimSources.huggingface];
  @override
  Speed get speed => Speed.medium;
  @override
  bool get heavy => false;

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final out = <Observation>[];
    var ok = 0;
    for (final MapEntry(key: src, value: url) in feeds.entries) {
      try {
        out.addAll(parse(await c.net.text(Uri.parse(url), accept: 'application/rss+xml, application/atom+xml'), src, c.now));
        ok++;
      } on WatchNetError {
        // Un blog caído no deja sin los demás.
      }
    }
    if (ok == 0) throw const WatchNetError('Ningún blog de laboratorio respondió');
    return out;
  }

  static List<Observation> parse(String xml, String sourceId, DateTime now) => [
    for (final e in FeedReader.parse(xml).take(15))
      Observation(
        id: stableId(sourceId, e.guid ?? e.link),
        sourceId: sourceId,
        at: e.at ?? now,
        title: e.title,
        summary: e.summary,
        url: e.link,
        dimension: Dimension.tech,
        tags: const {'lab', 'corporate'},
      ),
  ];
}
