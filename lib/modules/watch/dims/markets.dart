import '../../../core/watch.dart';
import '../net.dart';
import '../part.dart';
import 'sources.dart';
import 'util.dart';

/// Polymarket (solo lectura): mercados de geopolítica con más volumen.
/// Segunda opinión: nunca dispara alertas.
class PolymarketCollector implements Collector {
  static final uri = Uri.parse(
    'https://gamma-api.polymarket.com/events?tag_slug=geopolitics&active=true&closed=false&limit=25&order=volume&ascending=false',
  );

  @override
  String get id => 'dims:polymarket';
  @override
  List<IntelSource> get sources => const [DimSources.polymarket];
  @override
  Speed get speed => Speed.medium;
  @override
  bool get heavy => false;

  @override
  Future<List<Observation>> collect(CollectContext c) async => parse(await c.net.json(uri), c.now);

  /// Probabilidad del "Sí" de un mercado (precio de la primera salida).
  static double? yes(Map<String, Object?> market) {
    final outcomes = DimUtil.list(market['outcomes']).map((o) => '$o'.toLowerCase()).toList();
    final prices = DimUtil.list(market['outcomePrices']).map(DimUtil.toNum).toList();
    if (prices.isEmpty) return null;
    final i = outcomes.indexOf('yes');
    return prices[i >= 0 && i < prices.length ? i : 0];
  }

  static List<Observation> parse(Object? json, DateTime now) {
    if (json is! List) return const [];
    final out = <Observation>[];
    for (final e in json) {
      final m = DimUtil.map(e);
      final markets = [for (final x in DimUtil.list(m['markets'])) DimUtil.map(x)]
          .where((x) => yes(x) != null && x['closed'] != true)
          .toList()
        ..sort((a, b) => (DimUtil.toNum(b['volume']) ?? 0).compareTo(DimUtil.toNum(a['volume']) ?? 0));
      if (markets.isEmpty || m['id'] == null) continue;
      final top = markets.first;
      out.add(
        Observation(
          id: 'pm:${m['id']}:${DimUtil.hour(now)}',
          sourceId: DimSources.polymarket.id,
          at: now,
          title: markets.length == 1 ? DimUtil.str(top['question']) : '${DimUtil.str(m['title'])} — ${DimUtil.str(top['question'])}',
          url: DimUtil.str(m['slug']).isEmpty ? 'https://polymarket.com' : 'https://polymarket.com/event/${DimUtil.str(m['slug'])}',
          dimension: Dimension.markets,
          tags: {'market', 'polymarket', 'event:${m['id']}'},
          values: {'p': yes(top)!, 'volume': DimUtil.toNum(m['volume']) ?? 0},
        ),
      );
    }
    return out;
  }
}

/// Manifold (dinero ficticio, solo lectura) sobre los temas que más
/// importan desde Bélgica.
class ManifoldCollector implements Collector {
  static const terms = ['Russia NATO', 'Ukraine ceasefire', 'China Taiwan', 'Iran war'];

  static Uri uri(String term) => Uri.parse(
    'https://api.manifold.markets/v0/search-markets?term=${Uri.encodeQueryComponent(term)}'
    '&sort=liquidity&filter=open&contractType=BINARY&limit=5',
  );

  @override
  String get id => 'dims:manifold';
  @override
  List<IntelSource> get sources => const [DimSources.manifold];
  @override
  Speed get speed => Speed.heavy;
  @override
  bool get heavy => true;

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final out = <Observation>[];
    var ok = 0;
    for (final t in terms) {
      try {
        out.addAll(parse(await c.net.json(uri(t)), c.now));
        ok++;
      } on WatchNetError {
        // Sigue con el resto.
      }
    }
    if (ok == 0) throw const WatchNetError('Manifold no respondió');
    return out;
  }

  static List<Observation> parse(Object? json, DateTime now) {
    if (json is! List) return const [];
    return [
      for (final x in json)
        if (DimUtil.map(x) case final m when m['id'] != null && DimUtil.toNum(m['probability']) != null)
          Observation(
            id: 'mf:${m['id']}:${DimUtil.hour(now)}',
            sourceId: DimSources.manifold.id,
            at: now,
            title: DimUtil.str(m['question']),
            url: DimUtil.str(m['url']).isEmpty ? 'https://manifold.markets' : DimUtil.str(m['url']),
            dimension: Dimension.markets,
            tags: {'market', 'manifold', 'event:mf:${m['id']}'},
            values: {'p': DimUtil.toNum(m['probability'])!, 'volume': DimUtil.toNum(m['volume']) ?? 0},
          ),
    ];
  }
}
