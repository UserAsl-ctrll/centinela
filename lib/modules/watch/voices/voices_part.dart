import '../../../core/sanctions.dart';
import '../../../core/watch.dart';
import '../../../core/watch_voices.dart';
import '../part.dart';
import 'entities.dart';
import 'feed.dart';
import 'sources.dart';
import 'topics.dart';

/// Lee una fuente (RSS/Atom o canal público de Telegram) y guarda titulares
/// con su bloque. Solo titular, resumen breve, enlace, idioma y fecha.
class VoiceCollector implements Collector {
  VoiceCollector(this.feed);
  final VoiceFeed feed;

  /// Cuánto hacia atrás se aceptan entradas.
  static const maxAge = Duration(days: 3);
  static const maxEntries = 40;

  @override
  String get id => 'voices:${feed.source.id}';
  @override
  List<IntelSource> get sources => [feed.source];
  @override
  Speed get speed => Speed.medium;
  @override
  bool get heavy => false;

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    if (EuSanctions.isBlockedUrl(feed.url)) return const [];
    final body = await c.net.text(
      Uri.parse(feed.url),
      accept: feed.format == FeedFormat.rss
          ? 'application/rss+xml, application/atom+xml, application/rdf+xml, application/xml;q=0.9, text/xml;q=0.9, */*;q=0.5'
          : 'text/html',
    );
    final entries = feed.format == FeedFormat.rss ? FeedReader.parse(body) : TelegramPreview.parse(body);
    final s = feed.source;
    final out = <Observation>[];
    for (final e in entries.take(maxEntries)) {
      if (EuSanctions.isBlockedUrl(e.link)) continue;
      final at = e.at ?? c.now;
      if (c.now.difference(at) > maxAge) continue;
      final text = '${e.title} ${e.summary}';
      out.add(
        Observation(
          id: stableId('voice', e.link ?? '${s.id}:${e.title}'),
          sourceId: s.id,
          at: at.isAfter(c.now) ? c.now : at,
          title: e.title,
          summary: e.summary,
          url: e.link,
          lang: s.lang,
          dimension: Dimension.voices,
          countries: VoiceEntities.countries(text),
          tags: {
            'bloc:${s.bloc.name}',
            'kind:${s.kind.name}',
            for (final o in VoiceEntities.organizations(text)) 'org:$o',
          },
        ),
      );
    }
    return out;
  }
}

/// Voces de todas las partes: recoge a cada bloque, agrupa por temas y
/// publica el tablero con el mismo espacio para todos.
class VoicesPart implements WatchPart {
  VoicesPart({List<VoiceFeed>? feeds}) : feeds = feeds ?? VoiceSources.all;
  final List<VoiceFeed> feeds;

  @override
  String get id => 'voices';

  @override
  late final List<Collector> collectors = [
    for (final f in feeds)
      if (!EuSanctions.isBlockedUrl(f.url)) VoiceCollector(f),
  ];

  late final _byId = {for (final f in feeds) f.source.id: f.source};

  List<IntelSource> get sources => [for (final f in feeds) f.source];

  /// Observaciones del almacén convertidas en titulares con su bloque.
  List<VoiceItem> items(Iterable<Observation> obs) => [
    for (final o in obs)
      if (_byId[o.sourceId] case final s?)
        if (!EuSanctions.isBlockedUrl(o.url))
          VoiceItem(
            sourceId: s.id,
            sourceName: s.name,
            bloc: s.bloc,
            kind: s.kind,
            reliability: s.reliability,
            title: o.title,
            summary: o.summary,
            url: o.url,
            lang: o.lang,
            at: o.at,
          ),
  ];

  @override
  Future<void> analyze(WatchRun run) async {
    final since = run.now.subtract(VoiceTopics.window);
    final its = items(run.store.observations(since: since, dimension: Dimension.voices));
    final volume = <Bloc, int>{for (final b in {for (final s in sources) s.bloc}) b: 0};
    for (final i in its) {
      volume[i.bloc] = (volume[i.bloc] ?? 0) + 1;
    }
    final topics = VoiceTopics.build(its, run.now);
    run.publish(VoicesBoard(source: 'watch', at: run.now, topics: topics, volume: volume, sources: sources));
    run.publish(BriefContribution(source: 'watch', at: run.now, part: id, items: brief(topics, run.now)));
  }

  /// Los 2–3 temas con más bloques, cada bloque con su titular.
  static List<BriefItem> brief(List<VoiceTopic> topics, DateTime now) => [
    for (final t in topics.where((t) => t.blocs.length >= 2).take(3))
      BriefItem(
        section: BriefSection.voices,
        at: t.lastAt,
        weight: (t.blocs.length / 6).clamp(0.2, 1.0).toDouble(),
        text:
            '${t.label}: ${t.blocs.length} bloques hablan de ello. '
            '${[for (final s in t.slots) '${s.bloc.label} («${s.items.first.voice}»): «${s.items.first.title}»'].join('; ')}.',
        basis: [for (final s in t.slots) for (final i in s.items) ?i.url],
        url: t.slots.first.items.first.url,
      ),
  ];
}
