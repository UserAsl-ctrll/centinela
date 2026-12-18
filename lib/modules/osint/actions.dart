import 'dart:math';

import '../../core/countries.dart';
import '../../core/events.dart';
import 'engine/series.dart';

/// Señales de lo que HACEN barcos, aerolíneas y mercados, que es lo que más
/// se adelanta: las navieras dejan de pasar por un estrecho, las aerolíneas
/// dejan de volar a un país, la electricidad se dispara. Sin claves.

// ---------------------------------------------------------------- barcos --

/// Tránsitos diarios por los estrechos y canales del mundo (IMF PortWatch,
/// a partir de AIS; llega con 5–7 días de retraso).
abstract final class Ships {
  static Uri uri(DateTime now) {
    final from = now.subtract(const Duration(days: 100));
    final d = '${from.year}-${from.month.toString().padLeft(2, '0')}-${from.day.toString().padLeft(2, '0')}';
    return Uri.parse(
      'https://services9.arcgis.com/weJ1QsnbMYJlCHdG/arcgis/rest/services/Daily_Chokepoints_Data/FeatureServer/0/query'
      '?where=${Uri.encodeQueryComponent("date >= DATE '$d'")}'
      '&outFields=portname,date,n_total&orderByFields=date&maxRecordCountFactor=5&resultRecordCount=5000&f=json',
    );
  }

  static const page = 'https://portwatch.imf.org';

  /// Los pasos que se vigilan (nombre en PortWatch → id, nombre, países).
  static const watched = <String, (String, String, Set<String>)>{
    'suez': ('suez', 'canal de Suez', {'EG'}),
    'bab el-mandeb': ('bab', 'estrecho de Bab el-Mandeb (mar Rojo)', {'YE', 'DJ', 'ER'}),
    'hormuz': ('hormuz', 'estrecho de Ormuz', {'IR', 'OM', 'AE'}),
    'bosporus': ('bosporus', 'Bósforo', {'TR'}),
    'malacca': ('malacca', 'estrecho de Malaca', {'MY', 'SG', 'ID'}),
    'taiwan': ('taiwan', 'estrecho de Taiwán', {'TW', 'CN'}),
    'panama': ('panama', 'canal de Panamá', {'PA'}),
    'dover': ('dover', 'paso de Calais', {'GB', 'FR'}),
    'good hope': ('cape', 'cabo de Buena Esperanza', {'ZA'}),
  };

  static (String, String, Set<String>)? _match(String portname) {
    final p = portname.toLowerCase();
    for (final e in watched.entries) {
      if (p.contains(e.key)) return e.value;
    }
    return null;
  }

  /// Tránsitos por día de cada paso vigilado.
  static Map<String, Map<DateTime, double>> parse(Object? json) {
    final out = <String, Map<DateTime, double>>{};
    final features = (json is Map ? json['features'] : null) as List? ?? const [];
    for (final f in features.whereType<Map<dynamic, dynamic>>()) {
      final a = f['attributes'];
      if (a is! Map) continue;
      final w = _match('${a['portname']}');
      final n = a['n_total'];
      final raw = a['date'];
      final date = raw is int
          ? DateTime.fromMillisecondsSinceEpoch(raw, isUtc: true)
          : DateTime.tryParse('$raw')?.toUtc();
      if (w == null || n is! num || date == null) continue;
      final day = DateTime.utc(date.year, date.month, date.day);
      out.putIfAbsent(w.$1, () => {})[day] = n.toDouble();
    }
    return out;
  }

  static void record(SeriesBook book, Map<String, Map<DateTime, double>> data) {
    for (final e in data.entries) {
      final w = watched.values.firstWhere((v) => v.$1 == e.key);
      book.putAll(SeriesMeta(id: 'ships:${e.key}', label: 'Barcos por el ${w.$2}', feed: 'ships'), e.value);
    }
  }

  /// Media de los últimos 7 días con datos frente a la mediana de los 60
  /// anteriores. Una caída del 30 % es señal; en el cabo de Buena Esperanza,
  /// una SUBIDA del 30 % (los barcos dan la vuelta a África).
  static List<WorldItem> assess(Map<String, Map<DateTime, double>> data, DateTime now) {
    final out = <WorldItem>[];
    for (final e in data.entries) {
      final days = e.value.keys.toList()..sort();
      if (days.length < 40) continue;
      final recent = [for (final d in days.sublist(days.length - 7)) e.value[d]!];
      final base = [for (final d in days.sublist(max(0, days.length - 67), days.length - 7)) e.value[d]!]..sort();
      final med = base[base.length ~/ 2];
      if (med < 5) continue;
      final avg = recent.reduce((a, b) => a + b) / recent.length;
      final change = avg / med - 1;
      final cape = e.key == 'cape';
      final w = watched.values.firstWhere((v) => v.$1 == e.key);
      if (cape ? change < 0.3 : change > -0.3) continue;
      final pct = (change.abs() * 100).round();
      final big = cape ? change >= 0.6 : change <= -0.5;
      out.add(
        WorldItem(
          id: 'ships:${e.key}',
          feed: 'ships',
          hazard: WorldHazard.signal,
          level: big ? WorldLevel.high : WorldLevel.elevated,
          title: cape
              ? 'Más barcos rodean África por el ${w.$2}: +$pct %'
              : 'Pasan menos barcos por el ${w.$2}: −$pct %',
          detail:
              '${avg.toStringAsFixed(0)} tránsitos al día en la última semana con datos, frente a '
              '${med.toStringAsFixed(0)} de lo normal (IMF PortWatch, a partir de AIS; llega con 5–7 días de retraso). '
              '${cape ? 'Cuando las navieras evitan el mar Rojo, dan la vuelta por aquí: más días y más coste.' : 'Las navieras evitan un paso cuando el riesgo o el seguro se disparan.'}',
          at: days.last.add(const Duration(hours: 12)),
          url: page,
          layer: IntelLayer.logistics,
          verification: Verification.provisional,
          claim: Claim.signal,
          // Más barcos por el cabo es efecto del mar Rojo, no algo de Sudáfrica.
          country: cape ? null : w.$3.first,
          place: w.$2,
        ),
      );
    }
    return out;
  }
}

// ----------------------------------------------------------------- cielo --

/// Zona donde se cuentan TODOS los aviones (civiles incluidos): si el cielo
/// se vacía de golpe, las aerolíneas se están yendo. Antes de la invasión de
/// Ucrania dejaron de volar 12 días antes que el aviso oficial.
class SkyArea {
  const SkyArea(this.id, this.name, this.country, this.lat, this.lon);
  final String id;
  final String name;
  final String country;
  final double lat, lon;
}

abstract final class Skies {
  /// Radio de cada zona en millas náuticas (el máximo de la API es 250).
  static const radiusNm = 150;

  static const areas = [
    SkyArea('bru', 'Bruselas', 'BE', 50.85, 4.35),
    SkyArea('tlv', 'Tel Aviv', 'IL', 32.0, 34.9),
    SkyArea('bey', 'Beirut', 'LB', 33.8, 35.5),
    SkyArea('amm', 'Amán', 'JO', 31.9, 35.9),
    SkyArea('thr', 'Teherán', 'IR', 35.7, 51.4),
    SkyArea('bgw', 'Bagdad', 'IQ', 33.3, 44.4),
    SkyArea('dxb', 'Dubái', 'AE', 25.2, 55.3),
    SkyArea('doh', 'Doha', 'QA', 25.3, 51.5),
    SkyArea('ist', 'Estambul', 'TR', 41.0, 28.9),
    SkyArea('cai', 'El Cairo', 'EG', 30.0, 31.2),
    SkyArea('mow', 'Moscú', 'RU', 55.75, 37.6),
    SkyArea('msq', 'Minsk', 'BY', 53.9, 27.6),
    SkyArea('waw', 'Varsovia', 'PL', 52.2, 21.0),
    SkyArea('rix', 'Riga', 'LV', 56.9, 24.1),
    SkyArea('tpe', 'Taipéi', 'TW', 25.0, 121.5),
    SkyArea('sel', 'Seúl', 'KR', 37.5, 127.0),
  ];

  static Uri uri(SkyArea a) => Uri.parse('https://api.adsb.lol/v2/point/${a.lat}/${a.lon}/$radiusNm');

  /// Aviones en el aire (los de tierra no cuentan).
  static int count(Object? json) {
    final list = (json is Map ? json['ac'] : null) as List? ?? const [];
    return list.whereType<Map<dynamic, dynamic>>().where((a) => a['alt_baro'] != 'ground' && a['lat'] is num).length;
  }

  /// Historia por zona: hora (desde 1970) → aviones. Se guardan 8 días.
  static const keepHours = 8 * 24;

  static void remember(Map<String, Map<int, int>> log, String area, DateTime now, int n) {
    final h = now.toUtc().millisecondsSinceEpoch ~/ Duration.millisecondsPerHour;
    final m = log.putIfAbsent(area, () => {});
    m[h] = n;
    m.removeWhere((k, _) => k < h - keepHours);
  }

  /// Lo normal a esta hora: mediana de la misma hora (±1) de los días
  /// anteriores. Null si hay menos de 4 días.
  static double? normal(Map<int, int> m, DateTime now) {
    final h = now.toUtc().millisecondsSinceEpoch ~/ Duration.millisecondsPerHour;
    final past = <int>[
      for (var d = 1; d <= 7; d++)
        for (final dh in const [-1, 0, 1])
          ?m[h - d * 24 + dh],
    ];
    final days = {for (var d = 1; d <= 7; d++) if ([-1, 0, 1].any((dh) => m.containsKey(h - d * 24 + dh))) d};
    if (days.length < 4) return null;
    past.sort();
    return past[past.length ~/ 2].toDouble();
  }

  /// Señal si hay la mitad o menos de aviones de lo normal a esta hora (y lo
  /// normal es al menos 10: con pocos aviones cualquier hueco parece un vacío).
  static WorldItem? assess(SkyArea a, int n, double? normal, DateTime now) {
    if (normal == null || normal < 10 || n > normal * 0.5) return null;
    final country = Countries.byCode(a.country);
    return WorldItem(
      id: 'sky:${a.id}',
      feed: 'sky',
      hazard: WorldHazard.signal,
      level: n <= normal * 0.25 ? WorldLevel.high : WorldLevel.elevated,
      title: 'Se vacía el cielo sobre ${a.name}: $n aviones (lo normal a esta hora, ${normal.round()})',
      detail:
          'Aviones en vuelo en ${radiusNm * 1.852 ~/ 1} km a la redonda, de todo tipo. Cuando las aerolíneas dejan '
          'de volar a un sitio, suelen saber algo: seguros, avisos de sus gobiernos, amenazas. También puede ser una '
          'huelga, el tiempo o un fallo de cobertura de los receptores. Recuento de Centinela con datos de adsb.lol (ODbL).',
      place: a.name,
      point: GeoPoint(a.lat, a.lon),
      at: now,
      url: 'https://adsb.lol/?lat=${a.lat}&lon=${a.lon}&zoom=7',
      layer: IntelLayer.logistics,
      verification: Verification.provisional,
      claim: Claim.signal,
      country: country?.code ?? a.country,
    );
  }
}

// ----------------------------------------------------------------- energía --

/// Precio mayorista de la electricidad del día siguiente en tu país
/// (Energy-Charts, Fraunhofer ISE; CC BY 4.0). En Bélgica la luz sigue de
/// cerca al gas: es el termómetro de la energía en casa.
abstract final class Power {
  static const zones = {'BE': 'BE', 'NL': 'NL', 'FR': 'FR', 'DE': 'DE-LU', 'AT': 'AT', 'PL': 'PL'};

  static Uri? uri(String home, DateTime now) {
    final z = zones[home];
    if (z == null) return null;
    String d(DateTime t) => '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
    return Uri.parse('https://api.energy-charts.info/price?bzn=$z&start=${d(now.subtract(const Duration(days: 75)))}&end=${d(now)}');
  }

  static const page = 'https://www.energy-charts.info';

  /// Precio medio por día (€/MWh).
  static Map<DateTime, double> parse(Object? json) {
    if (json is! Map) return const {};
    final ts = json['unix_seconds'] as List? ?? const [];
    final ps = json['price'] as List? ?? const [];
    final sums = <DateTime, (double, int)>{};
    for (var i = 0; i < min(ts.length, ps.length); i++) {
      final t = ts[i], p = ps[i];
      if (t is! num || p is! num) continue;
      final at = DateTime.fromMillisecondsSinceEpoch(t.toInt() * 1000, isUtc: true);
      final day = DateTime.utc(at.year, at.month, at.day);
      final had = sums[day] ?? (0.0, 0);
      sums[day] = (had.$1 + p.toDouble(), had.$2 + 1);
    }
    return {for (final e in sums.entries) e.key: e.value.$1 / e.value.$2};
  }

  /// Señal si la media de los últimos 7 días es un 50 % mayor que la mediana
  /// de los 60 anteriores (y pasa de 100 €/MWh: abaratarse no es alarma).
  static WorldItem? assess(String home, String homeName, Map<DateTime, double> daily, DateTime now) {
    final days = daily.keys.toList()..sort();
    if (days.length < 30) return null;
    final recent = [for (final d in days.sublist(days.length - 7)) daily[d]!];
    final base = [for (final d in days.sublist(0, days.length - 7)) daily[d]!]..sort();
    final med = base[base.length ~/ 2];
    final avg = recent.reduce((a, b) => a + b) / recent.length;
    if (med <= 0 || avg < 100 || avg < med * 1.5) return null;
    final pct = ((avg / med - 1) * 100).round();
    return WorldItem(
      id: 'power:$home',
      feed: 'power',
      hazard: WorldHazard.signal,
      level: avg >= med * 2.5 || avg >= 250 ? WorldLevel.high : WorldLevel.elevated,
      title: 'Se dispara la electricidad en $homeName: ${avg.round()} €/MWh (+$pct %)',
      detail:
          'Precio mayorista del día siguiente, media de la última semana frente a lo normal de los dos meses '
          'anteriores (${med.round()} €/MWh). Llega a la factura en semanas o meses, según el contrato. '
          'Datos: Energy-Charts (Fraunhofer ISE), CC BY 4.0.',
      at: now,
      url: page,
      layer: IntelLayer.energy,
      verification: Verification.confirmed,
      claim: Claim.signal,
      country: home,
    );
  }
}
