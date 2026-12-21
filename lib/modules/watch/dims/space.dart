import '../../../core/watch.dart';
import '../part.dart';
import 'feed.dart';
import 'sources.dart';
import 'util.dart';

/// Próximos lanzamientos (Launch Library 2). Sin clave hay 15 consultas por
/// hora: aquí una al día.
class LaunchCollector implements Collector {
  static final uri = Uri.parse('https://ll.thespacedevs.com/2.3.0/launches/upcoming/?limit=20&mode=normal');

  @override
  String get id => 'dims:ll2';
  @override
  List<IntelSource> get sources => const [DimSources.launches];
  @override
  Speed get speed => Speed.daily;
  @override
  bool get heavy => false;

  @override
  Future<List<Observation>> collect(CollectContext c) async => parse(await c.net.json(uri), c.now);

  static List<Observation> parse(Object? json, DateTime now) {
    final results = DimUtil.map(json)['results'];
    if (results is! List) return const [];
    final out = <Observation>[];
    for (final r in results) {
      final m = DimUtil.map(r);
      final id = DimUtil.str(m['id']);
      final net = DateTime.tryParse(DimUtil.str(m['net']))?.toUtc();
      if (id.isEmpty || net == null) continue;
      final status = DimUtil.map(m['status']);
      final provider = DimUtil.str(DimUtil.map(m['launch_service_provider'])['name']);
      final pad = DimUtil.map(m['pad']);
      final location = DimUtil.str(DimUtil.map(pad['location'])['name']);
      final country = DimUtil.str(DimUtil.map(pad['country'])['alpha_2_code']).isNotEmpty
          ? DimUtil.str(DimUtil.map(pad['country'])['alpha_2_code'])
          : DimUtil.str(DimUtil.map(pad['location'])['country_code']);
      final mission = DimUtil.map(m['mission']);
      final type = DimUtil.str(mission['type']);
      out.add(
        Observation(
          id: 'll2:$id:${net.toIso8601String()}',
          sourceId: DimSources.launches.id,
          at: net,
          title: DimUtil.str(m['name']),
          summary: [
            if (provider.isNotEmpty) provider,
            if (location.isNotEmpty) location,
            if (type.isNotEmpty) type,
            if (DimUtil.str(status['abbrev']).isNotEmpty) DimUtil.str(status['abbrev']),
          ].join(' · '),
          url: DimUtil.str(m['url']).isEmpty ? null : DimUtil.str(m['url']),
          dimension: Dimension.space,
          countries: {if (country.length == 2) country.toUpperCase()},
          tags: {
            'launch',
            'launch:$id',
            if (RegExp('government|military|top secret', caseSensitive: false).hasMatch(type)) 'military',
            if (DimUtil.str(m['name']).toLowerCase().contains('crew')) 'crewed',
          },
        ),
      );
    }
    return out;
  }
}

/// Escalas NOAA del clima espacial: ahora, máximo de las últimas 24 h y
/// previsión a tres días (G = tormentas geomagnéticas, S = radiación,
/// R = apagones de radio).
class SwpcScalesCollector implements Collector {
  static final uri = Uri.parse('https://services.swpc.noaa.gov/products/noaa-scales.json');

  @override
  String get id => 'dims:swpc';
  @override
  List<IntelSource> get sources => const [DimSources.swpc];
  @override
  Speed get speed => Speed.medium;
  @override
  bool get heavy => false;

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final o = parse(await c.net.json(uri), c.now);
    return o == null ? const [] : [o];
  }

  static int? scale(Object? v) {
    final m = DimUtil.map(v);
    final s = DimUtil.str(m['Scale']);
    return s.isEmpty ? null : int.tryParse(s);
  }

  static Observation? parse(Object? json, DateTime now) {
    final m = DimUtil.map(json);
    if (m.isEmpty) return null;
    final values = <String, num>{};
    for (final k in ['-1', '0', '1', '2', '3']) {
      final e = DimUtil.map(m[k]);
      for (final x in ['G', 'S', 'R']) {
        if (scale(e[x]) case final s?) values['$x$k'] = s;
      }
    }
    if (values.isEmpty) return null;
    return Observation(
      id: 'swpc:scales:${DimUtil.hour(now)}',
      sourceId: DimSources.swpc.id,
      at: now,
      title: 'Clima espacial (escalas NOAA)',
      url: 'https://www.swpc.noaa.gov/communities/space-weather-enthusiasts',
      dimension: Dimension.space,
      tags: const {'swpc'},
      values: values,
    );
  }
}

/// Avisos de NOAA SWPC (vigilancias, avisos, alertas) con nivel G.
class SwpcAlertsCollector implements Collector {
  static final uri = Uri.parse('https://services.swpc.noaa.gov/products/alerts.json');

  @override
  String get id => 'dims:swpc-alerts';
  @override
  List<IntelSource> get sources => const [DimSources.swpc];
  @override
  Speed get speed => Speed.medium;
  @override
  bool get heavy => false;

  @override
  Future<List<Observation>> collect(CollectContext c) async => parse(await c.net.json(uri), c.now);

  static List<Observation> parse(Object? json, DateTime now) {
    if (json is! List) return const [];
    final out = <Observation>[];
    for (final a in json.take(40)) {
      final m = DimUtil.map(a);
      final msg = DimUtil.str(m['message']);
      final at = DateTime.tryParse(DimUtil.str(m['issue_datetime']).replaceFirst(' ', 'T'));
      final head = RegExp(r'(WATCH|WARNING|ALERT|SUMMARY|CANCEL[A-Z ]*):\s*([^\r\n]+)').firstMatch(msg);
      if (at == null || head == null) continue;
      final g = RegExp(r'\bG([1-5])\b').allMatches(head.group(2)!).map((x) => int.parse(x.group(1)!)).fold(0, (a, b) => a > b ? a : b);
      final kind = head.group(1)!;
      if (kind.startsWith('CANCEL')) continue;
      out.add(
        Observation(
          id: stableId('swpc', '${m['product_id']}|${m['issue_datetime']}'),
          sourceId: DimSources.swpc.id,
          at: DateTime.utc(at.year, at.month, at.day, at.hour, at.minute),
          title: '${_kind(kind)}: ${FeedReader.clean(head.group(2)!, max: 140)}',
          url: 'https://www.swpc.noaa.gov/products/alerts-watches-and-warnings',
          dimension: Dimension.space,
          tags: {'swpc-alert', kind.toLowerCase()},
          values: {'G': g},
        ),
      );
    }
    return out;
  }

  static String _kind(String k) => switch (k) {
    'WATCH' => 'Vigilancia',
    'WARNING' => 'Aviso',
    'ALERT' => 'Alerta',
    _ => 'Resumen',
  };
}
