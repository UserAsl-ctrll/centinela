import '../../../core/watch.dart';
import '../part.dart';
import 'sources.dart';
import 'util.dart';

/// Precio mayorista de la electricidad en Bélgica (día siguiente), de
/// Energy-Charts. Admite el formato v1 (unix_seconds + price) y el v2
/// (data con timestamp y values). Límite: 2 consultas por minuto; aquí una
/// por hora.
class EnergyChartsCollector implements Collector {
  EnergyChartsCollector({this.zone = 'BE'});
  final String zone;

  Uri get uri => Uri.parse('https://api.energy-charts.info/price?bzn=$zone');

  @override
  String get id => 'dims:energycharts';
  @override
  List<IntelSource> get sources => const [DimSources.energyCharts];
  @override
  Speed get speed => Speed.medium;
  @override
  bool get heavy => false;

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final o = parse(await c.net.json(uri), zone, c.now);
    return o == null ? const [] : [o];
  }

  /// Puntos (hora UTC, €/MWh) del JSON, en cualquiera de los dos formatos.
  static List<(DateTime, double)> points(Object? json) {
    final m = DimUtil.map(json);
    final out = <(DateTime, double)>[];
    final secs = m['unix_seconds'], prices = m['price'];
    if (secs is List && prices is List) {
      for (var i = 0; i < secs.length && i < prices.length; i++) {
        final s = DimUtil.toNum(secs[i]), p = DimUtil.toNum(prices[i]);
        if (s != null && p != null) out.add((DateTime.fromMillisecondsSinceEpoch((s * 1000).round(), isUtc: true), p));
      }
      return out;
    }
    final data = m['data'];
    if (data is List) {
      for (final d in data) {
        final e = DimUtil.map(d);
        final t = DateTime.tryParse(DimUtil.str(e['timestamp']));
        final v = DimUtil.list(e['values']);
        final p = v.isEmpty ? DimUtil.toNum(e['value']) : DimUtil.toNum(v.first);
        if (t != null && p != null) out.add((t.toUtc(), p));
      }
    }
    return out;
  }

  /// Medias de hoy y de mañana (hora de Bruselas, aproximada a UTC+1).
  static Observation? parse(Object? json, String zone, DateTime now) {
    final pts = points(json);
    if (pts.isEmpty) return null;
    DateTime local(DateTime t) => t.add(const Duration(hours: 1));
    final today = DimUtil.day(local(now));
    final tomorrow = DimUtil.day(local(now).add(const Duration(days: 1)));
    final t0 = [for (final (t, p) in pts) if (DimUtil.day(local(t)) == today) p];
    final t1 = [for (final (t, p) in pts) if (DimUtil.day(local(t)) == tomorrow) p];
    double avg(List<double> l) => l.reduce((a, b) => a + b) / l.length;
    final values = <String, num>{
      if (t0.isNotEmpty) 'today': avg(t0),
      if (t1.isNotEmpty) 'tomorrow': avg(t1),
      if (t1.isNotEmpty) 'tomorrowMax': t1.reduce((a, b) => a > b ? a : b),
      if (t1.isNotEmpty) 'tomorrowMin': t1.reduce((a, b) => a < b ? a : b),
      if (t1.isNotEmpty) 'tomorrowNegative': t1.where((p) => p < 0).length,
    };
    if (values.isEmpty) return null;
    return Observation(
      id: 'ec:price:$zone:${DimUtil.hour(now)}',
      sourceId: DimSources.energyCharts.id,
      at: now,
      title: 'Precio de la electricidad ($zone)',
      url: 'https://energy-charts.info/charts/price_spot_market/chart.htm?l=es&c=$zone',
      dimension: Dimension.resources,
      countries: {zone},
      tags: const {'price'},
      values: values,
    );
  }
}

/// Gas almacenado (GIE AGSI). Necesita la clave gratuita del usuario
/// (`keys['agsi']`); sin ella no se consulta.
class AgsiCollector implements Collector {
  static const countries = ['be', 'de', 'nl', 'fr'];

  static Uri uri(String cc) => Uri.parse('https://agsi.gie.eu/api?country=$cc&size=10');

  @override
  String get id => 'dims:agsi';
  @override
  List<IntelSource> get sources => const [DimSources.agsi];
  @override
  Speed get speed => Speed.daily;
  @override
  bool get heavy => false;

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final key = c.keys['agsi'];
    if (key == null || key.isEmpty) return const [];
    final out = <Observation>[];
    for (final cc in countries) {
      out.addAll(parse(await c.net.json(uri(cc), headers: {'x-key': key}), cc.toUpperCase()));
    }
    return out;
  }

  static List<Observation> parse(Object? json, String cc) {
    final data = DimUtil.map(json)['data'];
    if (data is! List) return const [];
    return [
      for (final d in data)
        if (DimUtil.map(d) case final m)
          if (DateTime.tryParse(DimUtil.str(m['gasDayStart'])) case final day?)
            if (DimUtil.toNum(m['full']) case final full?)
              Observation(
                id: 'agsi:$cc:${DimUtil.day(day)}',
                sourceId: DimSources.agsi.id,
                at: DateTime.utc(day.year, day.month, day.day, 6),
                title: 'Gas almacenado ($cc)',
                url: 'https://agsi.gie.eu',
                dimension: Dimension.resources,
                countries: {cc},
                tags: const {'gas'},
                values: {
                  'full': full,
                  'trend': ?DimUtil.toNum(m['trend']),
                  'twh': ?DimUtil.toNum(m['gasInStorage']),
                },
              ),
    ];
  }
}
