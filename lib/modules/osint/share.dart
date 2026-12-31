import '../../core/events.dart';
import '../../core/warning.dart';
import 'codec.dart';
import 'warning.dart';

/// Lo último de una fuente: cuándo se leyó, qué dio y su línea base.
typedef FeedKept = ({DateTime at, List<WorldItem> items, List<WorldBaseline> baselines});

/// Lo que la central ya ha leído del mundo, para que cada móvil no lo pida.
///
/// Fuera se queda lo que depende de dónde estás (avisos de tu zona, terremotos
/// y fuegos cercanos) y las publicaciones de redes sociales de particulares.
class WorldShare {
  const WorldShare({
    this.world = const {},
    this.slow = const {},
    this.headlines = const [],
    this.pulse,
    this.press = const {},
    this.warnPress = const {},
    this.views = const {},
    this.viewsRun,
    this.trends = const [],
    this.globalTrends = const {},
    this.cycle = const [],
  });
  final Map<String, FeedKept> world;
  final Map<String, FeedKept> slow;
  final List<WorldHeadline> headlines;
  final WorldPulse? pulse;
  final Map<String, ({DateTime at, double ratio})> press;
  final Map<WarningDim, Map<String, List<WarnArticle>>> warnPress;
  final Map<String, ViewsForecast> views;
  final String? viewsRun;
  final List<SlowTrend> trends;
  final Map<String, SlowTrend> globalTrends;
  final List<CycleCountry> cycle;

  /// Nunca salen de quien los lee.
  static const private = {'cap', 'emsc', 'firms', 'tension'};

  static Map<String, Object?> _kept(FeedKept k) => {
    'at': k.at.millisecondsSinceEpoch,
    'i': [for (final i in k.items) WorldCodec.itemToJson(i)],
    if (k.baselines.isNotEmpty) 'b': [for (final b in k.baselines) _base(b)],
  };

  static Map<String, Object?> _base(WorldBaseline b) => {
    'id': b.indicatorId, 'n': b.name, 'u': b.unit, 'p': b.points, 'q': b.needed, //
    'v': ?b.latest, 'm': ?b.median, 'l': ?b.low, 'h': ?b.high, 's': ?b.score,
  };

  static Map<String, Object?> _trend(SlowTrend t) => {
    'id': t.id, 'l': t.label, 'v': t.value, 'u': t.unit, 'p': t.period, //
    'b': ?t.before, 'bp': ?t.beforePeriod, 's': ?t.source?.toJson(),
  };

  Map<String, Object?> toJson() => {
    'world': {for (final e in world.entries) if (!private.contains(e.key)) e.key: _kept(e.value)},
    'slow': {for (final e in slow.entries) if (!private.contains(e.key)) e.key: _kept(e.value)},
    'heads': [
      for (final h in headlines) {'t': h.title, 'u': h.url, 'at': h.at.millisecondsSinceEpoch, 'd': ?h.domain, 'c': ?h.country},
    ],
    if (pulse case final p?) 'pulse': {'r': p.ratio, 'l': p.level.index, 'b': p.bars},
    'press': {for (final e in press.entries) e.key: [e.value.at.millisecondsSinceEpoch, e.value.ratio]},
    'warn': {
      for (final e in warnPress.entries)
        e.key.name: {
          for (final c in e.value.entries) c.key: [for (final a in c.value.take(12)) [a.title, a.url]],
        },
    },
    'views': {for (final e in views.entries) e.key: [e.value.probability, e.value.fatalities, e.value.year, e.value.month]},
    'run': ?viewsRun,
    'trends': [for (final t in trends) _trend(t)],
    'global': {for (final e in globalTrends.entries) e.key: _trend(e.value)},
    'cycle': [
      for (final c in cycle)
        {
          'c': c.code,
          'n': c.name,
          'k': [
            for (final x in c.checks) {'l': x.label, 'v': x.value, 's': x.stressed, 'r': ?x.source?.toJson()},
          ],
        },
    ],
  };

  static Iterable<MapEntry<String, Object?>> _map(Object? j) => [
    if (j is Map) for (final e in j.entries) MapEntry('${e.key}', e.value),
  ];
  static Iterable<Object?> _list(Object? j) => j is List ? j : const [];
  static double? _num(Object? v) => v is num ? v.toDouble() : null;
  static DateTime? _time(Object? v) => v is int ? DateTime.fromMillisecondsSinceEpoch(v, isUtc: true) : null;

  /// Lo que no se entiende se salta: un dato raro no pierde el resto.
  static T? _try<T>(T Function() f) {
    try {
      return f();
    } catch (_) {
      return null;
    }
  }

  static FeedKept? _asKept(Object? j) {
    final at = j is Map ? _time(j['at']) : null;
    if (j is! Map || at == null) return null;
    return (
      at: at,
      items: [
        for (final i in _list(j['i']))
          if (i is Map) ?_try(() => WorldCodec.itemFromJson(i.cast<String, dynamic>())),
      ],
      baselines: [
        for (final b in _list(j['b']))
          if (b is Map)
            WorldBaseline(
              indicatorId: '${b['id']}',
              name: '${b['n']}',
              unit: '${b['u']}',
              points: (b['p'] as num?)?.toInt() ?? 0,
              needed: (b['q'] as num?)?.toInt() ?? 0,
              latest: _num(b['v']),
              median: _num(b['m']),
              low: _num(b['l']),
              high: _num(b['h']),
              score: _num(b['s']),
            ),
      ],
    );
  }

  static SlowTrend? _asTrend(Object? j) {
    final v = j is Map ? _num(j['v']) : null;
    if (j is! Map || v == null) return null;
    return SlowTrend(
      id: '${j['id']}',
      label: '${j['l']}',
      value: v,
      unit: '${j['u']}',
      period: '${j['p']}',
      before: _num(j['b']),
      beforePeriod: j['bp'] as String?,
      source: SourceRef.fromJson(j['s']),
    );
  }

  static WorldShare fromJson(Object? json) {
    if (json is! Map) return const WorldShare();
    final p = json['pulse'];
    return WorldShare(
      world: {for (final e in _map(json['world'])) if (!private.contains(e.key)) e.key: ?_asKept(e.value)},
      slow: {for (final e in _map(json['slow'])) if (!private.contains(e.key)) e.key: ?_asKept(e.value)},
      headlines: [
        for (final h in _list(json['heads']))
          if (h is Map && _time(h['at']) != null)
            WorldHeadline(title: '${h['t']}', url: '${h['u']}', at: _time(h['at'])!, domain: h['d'] as String?, country: h['c'] as String?),
      ],
      pulse: p is! Map || p['l'] is! int || (p['l'] as int) < 0 || (p['l'] as int) >= WorldLevel.values.length
          ? null
          : WorldPulse(ratio: _num(p['r']) ?? 1, level: WorldLevel.values[p['l'] as int], bars: [for (final b in _list(p['b'])) _num(b)]),
      press: {
        for (final e in _map(json['press']))
          if (e.value case [final int at, final num r])
            e.key: (at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true), ratio: r.toDouble()),
      },
      warnPress: {
        for (final e in _map(json['warn']))
          if (WarningDim.values.asNameMap()[e.key] case final d?)
            d: {
              for (final c in _map(e.value))
                c.key: [
                  for (final a in _list(c.value))
                    if (a case [final String t, final String u]) (title: t, url: u),
                ],
            },
      },
      views: {
        for (final e in _map(json['views']))
          if (e.value case [final num p, final num f, final int y, final int m])
            e.key: ViewsForecast(probability: p.toDouble(), fatalities: f.toDouble(), year: y, month: m),
      },
      viewsRun: json['run'] as String?,
      trends: [for (final t in _list(json['trends'])) ?_asTrend(t)],
      globalTrends: {for (final e in _map(json['global'])) e.key: ?_asTrend(e.value)},
      cycle: [
        for (final c in _list(json['cycle']))
          if (c is Map)
            CycleCountry(
              code: '${c['c']}',
              name: '${c['n']}',
              checks: [
                for (final k in _list(c['k']))
                  if (k is Map) CycleCheck(label: '${k['l']}', value: '${k['v']}', stressed: k['s'] == true, source: SourceRef.fromJson(k['r'])),
              ],
            ),
      ],
    );
  }
}
