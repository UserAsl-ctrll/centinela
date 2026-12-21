import '../../../core/sanctions.dart';
import '../../../core/watch.dart';
import '../net.dart';
import '../part.dart';
import '../store.dart';
import 'routes.dart';

/// Una fuente con varias maneras de leerla, en orden de preferencia (su RSS,
/// su mapa del sitio, su página de noticias, su canal de Telegram y, al
/// final, lo que GDELT haya visto). Se queda con la primera que trae algo
/// reciente; si la principal falla o se ha quedado vieja, pasa a la
/// siguiente y lo apunta, para que la pantalla diga por dónde se leyó.
class ChainCollector implements Collector {
  ChainCollector({
    required this.source,
    required this.routes,
    this.speed = Speed.medium,
    this.stale = const Duration(days: 14),
    this.dimension = Dimension.eastFlank,
    this.tags = const {'east'},
    this.keep,
    this.idPrefix = 'east',
    this.take = 40,
  }) : assert(routes.isNotEmpty);

  final IntelSource source;
  final List<SourceRoute> routes;
  @override
  final Speed speed;

  /// Si lo más nuevo de una vía es más viejo que esto, se da por vieja y se
  /// prueba la siguiente (como el RSS de la OTAN, que sirve una copia de 2022).
  final Duration stale;
  final Dimension dimension;
  final Set<String> tags;

  /// Qué comunicados se guardan (null: todos).
  final bool Function(SourceItem i)? keep;
  final String idPrefix;
  final int take;

  /// Lo que no se publica en un mes ya no es noticia.
  static const maxItemAge = Duration(days: 30);

  @override
  String get id => source.id;
  @override
  bool get heavy => speed == Speed.heavy;
  @override
  List<IntelSource> get sources => [source];

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final tried = <({String kind, String note})>[];
    List<SourceItem>? chosen;
    SourceRoute? via;
    var isStale = false;
    (List<SourceItem>, SourceRoute)? staleBest;
    DateTime? newestOf(List<SourceItem> l) {
      DateTime? n;
      for (final i in l) {
        if (i.at != null && (n == null || i.at!.isAfter(n))) n = i.at;
      }
      return n;
    }

    for (final r in routes) {
      try {
        final got = [
          for (final i in await r.fetch(c))
            if (!EuSanctions.isBlockedUrl(i.url) && i.title.trim().isNotEmpty) i,
        ];
        if (got.isEmpty) {
          tried.add((kind: r.kind, note: 'sin comunicados'));
          continue;
        }
        // Si algo no trae fecha no se puede saber si está vieja: vale.
        final newest = got.any((i) => i.at == null) ? null : newestOf(got);
        if (newest != null && c.now.difference(newest) > stale) {
          tried.add((kind: r.kind, note: 'vieja: lo último es del ${_day(newest)}'));
          staleBest ??= (got, r);
          continue;
        }
        chosen = got;
        via = r;
        break;
      } on Exception catch (e) {
        tried.add((kind: r.kind, note: '$e'));
      }
    }
    if (chosen == null && staleBest != null) {
      (chosen, via) = staleBest;
      isStale = true;
    }

    final all = SourceRoutes._all(c.store);
    final prev = all[source.id];
    final seen = <String, DateTime>{
      for (final e in ((prev?['seen'] as Map?) ?? const {}).entries) '${e.key}': ?DateTime.tryParse('${e.value}'),
    };

    if (chosen == null || via == null) {
      all[source.id] = {
        ...?prev,
        'tried': [for (final t in tried) {'k': t.kind, 'n': t.note}],
        'try': c.now.toIso8601String(),
        'ok': false,
      };
      SourceRoutes._save(c.store, all);
      throw WatchNetError('Ninguna vía funciona · ${tried.map((t) => '${_label(t.kind)}: ${t.note}').join(' · ')}');
    }

    final primary = identical(via, routes.first);
    final out = <Observation>[];
    for (final i in chosen.take(take)) {
      if (keep != null && !keep!(i)) continue;
      final oid = stableId(idPrefix, i.url.isNotEmpty ? i.url : '${source.id}|${i.title}');
      final first = seen[oid] ??= c.now;
      var at = i.at ?? first;
      if (at.isAfter(c.now)) at = c.now;
      if (c.now.difference(at) > maxItemAge) continue;
      out.add(
        Observation(
          id: oid,
          sourceId: source.id,
          at: at,
          title: i.title,
          summary: i.summary,
          url: i.url.isEmpty ? null : i.url,
          lang: source.lang,
          dimension: dimension,
          countries: {?source.country},
          tags: {
            ...tags,
            if (source.kind == WatchSourceKind.official) 'official',
            'via:${via.kind}',
            if (!primary) 'respaldo',
          },
        ),
      );
    }

    // Lo visto, con la fecha en que se vio por primera vez (para las webs
    // que no ponen fecha): 250 como mucho, lo más nuevo.
    final keepSeen = seen.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final newest = newestOf(chosen);
    all[source.id] = {
      'via': via.kind,
      'where': via.where,
      'primary': primary,
      'stale': isStale,
      'ok': true,
      'try': c.now.toIso8601String(),
      'at': c.now.toIso8601String(),
      'newest': ?newest?.toIso8601String(),
      'n': out.length,
      'tried': [for (final t in tried) {'k': t.kind, 'n': t.note}],
      'seen': {for (final e in keepSeen.take(250)) e.key: e.value.toIso8601String()},
    };
    SourceRoutes._save(c.store, all);
    return out;
  }

  static String _day(DateTime d) => '${d.day}/${d.month}/${d.year}';

  static String _label(String kind) => switch (kind) {
    'rss' => 'RSS',
    'sitemap' => 'mapa del sitio',
    'web' => 'página de noticias',
    'telegram' => 'Telegram',
    'gdelt' => 'GDELT',
    _ => kind,
  };
}

/// Por dónde se leyó una fuente la última vez.
class RouteStatus {
  const RouteStatus({
    required this.sourceId,
    required this.ok,
    this.via,
    this.where,
    this.primary = true,
    this.stale = false,
    this.at,
    this.lastTry,
    this.newest,
    this.count = 0,
    this.tried = const [],
  });
  final String sourceId;
  final bool ok;
  final String? via;
  final String? where;
  final bool primary;
  final bool stale;
  final DateTime? at;
  final DateTime? lastTry;
  final DateTime? newest;
  final int count;

  /// Las vías que fallaron antes (o todas, si ninguna funcionó).
  final List<({String kind, String note})> tried;

  String get viaLabel => ChainCollector._label(via ?? '');

  /// Una frase para la pantalla de fuentes.
  String describe() {
    String fails() => tried.map((t) => '${ChainCollector._label(t.kind)}: ${t.note}').join(' · ');
    if (!ok) return 'Ninguna vía funciona ahora. ${fails()}';
    if (stale) {
      final d = newest == null ? '' : ' Lo último es del ${ChainCollector._day(newest!)}.';
      return 'Sin novedades recientes por ninguna vía (leída por $viaLabel).$d';
    }
    if (primary) return 'Al día por su vía principal ($viaLabel).';
    return 'Leída por respaldo: $viaLabel. Antes falló ${fails()}.';
  }

  static RouteStatus fromJson(String id, Map j) => RouteStatus(
    sourceId: id,
    ok: j['ok'] == true,
    via: j['via'] as String?,
    where: j['where'] as String?,
    primary: j['primary'] != false,
    stale: j['stale'] == true,
    at: DateTime.tryParse('${j['at']}'),
    lastTry: DateTime.tryParse('${j['try']}'),
    newest: DateTime.tryParse('${j['newest']}'),
    count: (j['n'] as num?)?.toInt() ?? 0,
    tried: [
      for (final t in (j['tried'] as List? ?? const []))
        if (t is Map) (kind: '${t['k']}', note: '${t['n']}'),
    ],
  );
}

/// El estado de las vías de todas las fuentes con cadena.
abstract final class SourceRoutes {
  static const storeKey = 'routes';

  static Map<String, RouteStatus> read(WatchStore s) => {
    for (final e in _all(s).entries) e.key: RouteStatus.fromJson(e.key, e.value),
  };

  static Map<String, Map<String, Object?>> _all(WatchStore s) {
    final j = s.part(storeKey);
    if (j is! Map) return {};
    return {
      for (final e in j.entries)
        if (e.value is Map) '${e.key}': {for (final f in (e.value as Map).entries) '${f.key}': f.value},
    };
  }

  static void _save(WatchStore s, Map<String, Map<String, Object?>> all) => s.setPart(storeKey, all);
}
