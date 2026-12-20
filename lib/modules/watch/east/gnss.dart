import '../../../core/watch.dart';
import '../part.dart';

/// Una zona donde se mide la interferencia GPS.
class GnssArea {
  const GnssArea(this.id, this.name, this.country, this.lat, this.lon);
  final String id;
  final String name;

  /// País de referencia (el del lado UE/OTAN).
  final String country;
  final double lat, lon;
}

/// Interferencia GPS medida por Centinela con el mismo método que gpsjam:
/// qué parte de los aviones en vuelo informa de una precisión de
/// navegación degradada (NACp por debajo de 8, campo `nac_p` de readsb) en
/// cada zona. Datos de adsb.lol (ODbL), solo recuentos: ni posiciones ni
/// identidades.
///
/// Mide solo donde hay aviones, y no distingue bloqueo (jamming) de
/// suplantación (spoofing).
class GnssCollector implements Collector {
  GnssCollector({this.areas = defaultAreas});
  final List<GnssArea> areas;

  static const radiusNm = 120;

  /// NACp por debajo de esto = posición poco fiable (gpsjam usa el mismo corte).
  static const badNacp = 8;

  /// Con menos aviones que esto la proporción no dice nada.
  static const minAircraft = 8;

  static const defaultAreas = [
    GnssArea('gof', 'Golfo de Finlandia', 'EE', 59.6, 25.5),
    GnssArea('kgd', 'Kaliningrado y Lituania', 'LT', 55.2, 21.8),
    GnssArea('gtl', 'Gotland y Báltico central', 'SE', 57.3, 19.2),
    GnssArea('pol', 'Polonia oriental', 'PL', 52.5, 23.2),
    GnssArea('bsr', 'Mar Negro y Rumanía', 'RO', 44.6, 29.6),
  ];

  static const source = IntelSource(
    id: 'east-gnss',
    name: 'Interferencia GPS (Centinela con adsb.lol)',
    bloc: Bloc.intl,
    kind: WatchSourceKind.sensor,
    reliability: Reliability.b,
    url: 'https://adsb.lol',
    license: 'ODbL (recuentos)',
  );

  @override
  String get id => source.id;
  @override
  Speed get speed => Speed.medium;
  @override
  bool get heavy => false;
  @override
  List<IntelSource> get sources => const [source];

  static Uri uri(GnssArea a) => Uri.parse('https://api.adsb.lol/v2/point/${a.lat}/${a.lon}/$radiusNm');

  /// (aviones con dato de precisión, de ellos degradados).
  static ({int total, int bad}) measure(Object? json) {
    final list = (json is Map ? json['ac'] : null) as List? ?? const [];
    var total = 0, bad = 0;
    for (final a in list.whereType<Map<dynamic, dynamic>>()) {
      if (a['alt_baro'] == 'ground' || a['nac_p'] is! num) continue;
      total++;
      if ((a['nac_p'] as num) < badNacp) bad++;
    }
    return (total: total, bad: bad);
  }

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final out = <Observation>[];
    Object? lastError;
    for (final a in areas) {
      try {
        final m = measure(await c.net.json(uri(a)));
        if (m.total < minAircraft) continue;
        final pct = 100 * m.bad / m.total;
        final hour = c.now.toUtc().millisecondsSinceEpoch ~/ Duration.millisecondsPerHour;
        out.add(
          Observation(
            id: 'east-gnss:${a.id}:$hour',
            sourceId: id,
            at: c.now,
            title: 'GPS degradado sobre ${a.name}: ${pct.toStringAsFixed(0)} % de ${m.total} aviones',
            dimension: Dimension.eastFlank,
            countries: {a.country},
            tags: {'gnss', 'area:${a.id}'},
            values: {'pct': double.parse(pct.toStringAsFixed(1)), 'bad': m.bad, 'total': m.total},
            lat: a.lat,
            lon: a.lon,
            url: 'https://adsb.lol/?lat=${a.lat}&lon=${a.lon}&zoom=7',
          ),
        );
      } catch (e) {
        lastError = e;
      }
    }
    if (out.isEmpty && lastError != null) throw lastError;
    return out;
  }
}
