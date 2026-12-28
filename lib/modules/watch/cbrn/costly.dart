import '../../../core/cbrn.dart';
import '../../../core/countries.dart';
import '../../../core/watch.dart';
import '../common/feed.dart';
import '../net.dart';
import '../part.dart';
import '../store.dart';
import 'sources.dart';

/// Boletines de zona de conflicto de la EASA. Aquí solo interesa lo nuevo:
/// abrir un boletín cuesta (las aerolíneas cambian rutas).
class EasaCollector implements Collector {
  static final uri = Uri.parse('https://www.easa.europa.eu/en/domains/air-operations/czibs/feed.xml');
  static const partKey = 'cbrn:easa';
  static const window = Duration(days: 30);

  @override
  String get id => CbrnSources.easa.id;
  @override
  List<IntelSource> get sources => const [CbrnSources.easa];
  @override
  Speed get speed => Speed.heavy;
  @override
  bool get heavy => false;

  /// «czib-2026-08-r4» o «2026-07r4»: revisión de uno que ya había.
  static bool isRevision(String slug) => RegExp(r'r\d+$').hasMatch(slug);

  static List<CostlyMove> parse(String xml, DateTime now) => [
    for (final e in FeedReader.parse(xml))
      if (e.at case final at? when now.difference(at) <= window)
        () {
          final slug = Uri.tryParse(e.link)?.pathSegments.lastOrNull ?? e.link;
          final places = {for (final c in Countries.mentionedIn(e.title)) c.code};
          final names = places.isEmpty ? e.title : [for (final c in places) Countries.byCode(c)?.name ?? c].join(', ');
          final revised = isRevision(slug);
          return CostlyMove(
            id: 'cbrn:easa:$slug',
            kind: CostlyKind.airspace,
            issuer: 'EASA',
            title: revised
                ? 'La EASA revisa su aviso sobre el espacio aéreo: $names'
                : 'La EASA abre un aviso sobre el espacio aéreo: $names',
            detail: revised ? 'Una revisión puede ampliar o reducir el aviso: míralo en la fuente.' : '',
            at: at.isAfter(now) ? now : at,
            places: places,
            url: e.link,
            up: revised ? null : true,
          );
        }(),
  ];

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final text = await c.net.text(uri, accept: 'application/rss+xml, */*');
    if (FeedReader.parse(text).isEmpty) throw const WatchNetError('Sin boletines');
    c.store.setPart(partKey, [for (final m in parse(text, c.now)) CostlyJson.write(m)]);
    return const [];
  }
}

/// Lista de zonas de riesgo de guerra para barcos: un número que sube cuando
/// las aseguradoras la cambian.
class JwcCollector implements Collector {
  static final uri = Uri.parse('https://lmalloyds.com/specialist-areas/underwriting/listed-areas/');
  static const partKey = 'cbrn:jwc';

  @override
  String get id => CbrnSources.jwc.id;
  @override
  List<IntelSource> get sources => const [CbrnSources.jwc];
  @override
  Speed get speed => Speed.daily;
  @override
  bool get heavy => false;

  /// La lista vigente: número y enlace.
  static ({int number, String url})? parse(String html) {
    ({int number, String url})? best;
    for (final m in RegExp(r'href="([^"]*JWLA-?0*(\d+)[^"]*)"', caseSensitive: false).allMatches(html)) {
      final n = int.parse(m.group(2)!);
      if (best == null || n > best.number) best = (number: n, url: m.group(1)!);
    }
    return best;
  }

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final now = parse(await c.net.text(uri, accept: 'text/html'));
    if (now == null) throw const WatchNetError('No se encuentra la lista vigente');
    final j = c.store.part(partKey);
    final prev = j is Map ? (j['n'] as num?)?.toInt() : null;
    final move = prev != null && now.number > prev
        ? CostlyJson.write(
            CostlyMove(
              id: 'cbrn:jwc:${now.number}',
              kind: CostlyKind.shipping,
              issuer: 'Joint War Committee',
              title: 'Las aseguradoras cambian la lista de zonas de riesgo de guerra para barcos (JWLA-0${now.number})',
              detail: 'Puede añadir o quitar zonas: míralo en la lista.',
              at: c.now,
              url: now.url,
            ),
          )
        : (j is Map ? j['m'] : null);
    c.store.setPart(partKey, {'n': now.number, 'm': ?move});
    return const [];
  }
}

abstract final class CostlyJson {
  static Map<String, Object?> write(CostlyMove m) => {
    'id': m.id,
    'k': m.kind.name,
    'i': m.issuer,
    't': m.title,
    'd': m.detail,
    'at': m.at.toIso8601String(),
    'p': m.places.toList(),
    'u': ?m.url,
    'up': ?m.up,
  };

  static CostlyMove? read(Object? j) {
    if (j is! Map) return null;
    final k = CostlyKind.values.where((x) => x.name == j['k']).firstOrNull;
    final at = DateTime.tryParse('${j['at']}');
    if (k == null || at == null) return null;
    return CostlyMove(
      id: '${j['id']}',
      kind: k,
      issuer: '${j['i']}',
      title: '${j['t']}',
      detail: '${j['d'] ?? ''}',
      at: at,
      places: {for (final p in (j['p'] as List? ?? const [])) '$p'},
      url: j['u'] as String?,
      up: j['up'] as bool?,
    );
  }

  /// Lo guardado por la EASA y el comité, aún reciente.
  static List<CostlyMove> stored(WatchStore s, DateTime now) {
    final jwc = s.part(JwcCollector.partKey);
    return [
      for (final m in [
        for (final x in (s.part(EasaCollector.partKey) as List? ?? const [])) ?read(x),
        if (jwc is Map) ?read(jwc['m']),
      ])
        if (now.difference(m.at) <= EasaCollector.window) m,
    ];
  }
}
