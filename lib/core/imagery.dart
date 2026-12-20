/// Imágenes de satélite abiertas y sin clave (IMINT ligero).
///
/// - Color real a 30 m: HLS (Landsat + Sentinel-2 armonizados, NASA), una
///   pasada cada ~2 días. El catálogo CMR de la NASA dice qué días hubo
///   pasada y cuántas nubes; GIBS sirve el recorte ya pintado.
/// - Cada día a 250 m: MODIS Terra (para humo, inundaciones grandes, nieve).
/// - De noche a 500 m: VIIRS Día/Noche (luces de ciudades; apagones).
///
/// Todo es dominio público de la NASA. No es inteligencia de imágenes de
/// pago: a 30 m se ven incendios, inundaciones, cicatrices de quemado,
/// campamentos grandes o ciudades a oscuras; no tanques ni tropas.
library;

import 'dart:math' as math;

/// Capas de GIBS (identificadores de NASA Worldview).
abstract final class Gibs {
  static const trueColor30m = 'HLS_S30_Nadir_BRDF_Adjusted_Reflectance';
  static const trueColorDaily = 'MODIS_Terra_CorrectedReflectance_TrueColor';
  static const nightLights = 'VIIRS_SNPP_DayNightBand_ENCC';

  /// Caja de [km] de lado centrada en el punto: (sur, oeste, norte, este).
  static (double, double, double, double) bbox(double lat, double lon, double km) {
    final dLat = km / 2 / 111.0;
    final cos = math.cos(lat * math.pi / 180);
    final dLon = km / 2 / (111.0 * (cos < 0.1 ? 0.1 : cos));
    return (lat - dLat, lon - dLon, lat + dLat, lon + dLon);
  }

  /// El recorte pintado, para enseñar o para medir.
  static Uri wms(String layer, double lat, double lon, DateTime day, {double km = 20, int size = 512, bool png = false}) {
    final (s, w, n, e) = bbox(lat, lon, km);
    return Uri.parse(
      'https://gibs.earthdata.nasa.gov/wms/epsg4326/best/wms.cgi?SERVICE=WMS&REQUEST=GetMap&VERSION=1.3.0'
      '&LAYERS=$layer&STYLES=&CRS=EPSG:4326&BBOX=${_f(s)},${_f(w)},${_f(n)},${_f(e)}'
      '&WIDTH=$size&HEIGHT=$size&FORMAT=image/${png ? 'png' : 'jpeg'}&TRANSPARENT=${png ? 'TRUE' : 'FALSE'}'
      '&TIME=${day2(day)}',
    );
  }

  /// Para mirarlo uno mismo, con más capas y días.
  static Uri worldview(double lat, double lon, DateTime day, {String layer = trueColorDaily, double km = 60}) {
    final (s, w, n, e) = bbox(lat, lon, km);
    return Uri.parse(
      'https://worldview.earthdata.nasa.gov/?v=${_f(w)},${_f(s)},${_f(e)},${_f(n)}&l=$layer,Coastlines_15m&t=${day2(day)}',
    );
  }

  static Uri copernicus(double lat, double lon, DateTime day) => Uri.parse(
    'https://browser.dataspace.copernicus.eu/?zoom=12&lat=${_f(lat)}&lng=${_f(lon)}&toTime=${day2(day)}',
  );

  static String day2(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String _f(double v) => v.toStringAsFixed(4);
}

/// Una pasada del satélite sobre un punto.
class SatScene {
  const SatScene({required this.day, required this.cloud, required this.mission});
  final DateTime day;

  /// Nubes en toda la escena, 0–100.
  final double cloud;
  final String mission;
}

/// El catálogo de la NASA (CMR): qué días pasó el satélite y con cuántas
/// nubes. Público y sin clave.
abstract final class Cmr {
  static const missions = {'HLSS30': 'Sentinel-2', 'HLSL30': 'Landsat'};

  static Uri uri(String shortName, double lat, double lon, DateTime from, DateTime to) => Uri.parse(
    'https://cmr.earthdata.nasa.gov/search/granules.json?short_name=$shortName&version=2.0'
    '&point=${lon.toStringAsFixed(4)},${lat.toStringAsFixed(4)}'
    '&temporal=${from.toUtc().toIso8601String()},${to.toUtc().toIso8601String()}'
    '&sort_key=-start_date&page_size=60',
  );

  static List<SatScene> parse(Object? json, {String mission = ''}) {
    final entries = json is Map && json['feed'] is Map ? (json['feed'] as Map)['entry'] : null;
    if (entries is! List) return const [];
    final out = <SatScene>[];
    for (final e in entries) {
      final t = e is Map ? DateTime.tryParse('${e['time_start'] ?? ''}') : null;
      if (e is! Map || t == null) continue;
      out.add(
        SatScene(
          day: DateTime.utc(t.year, t.month, t.day),
          cloud: double.tryParse('${e['cloud_cover'] ?? ''}') ?? 100,
          mission: mission,
        ),
      );
    }
    return out;
  }

  /// Antes y después de [event]: la pasada más limpia de antes (hasta 60
  /// días) y la más reciente con pocas nubes de después. [maxCloud] en %.
  static ({SatScene? before, SatScene? after}) pair(List<SatScene> scenes, DateTime event, {double maxCloud = 25}) {
    final ev = DateTime.utc(event.year, event.month, event.day);
    final clear = scenes.where((s) => s.cloud <= maxCloud).toList()..sort((a, b) => b.day.compareTo(a.day));
    final after = clear.where((s) => !s.day.isBefore(ev)).firstOrNull;
    final before = clear.where((s) => s.day.isBefore(ev)).firstOrNull;
    return (before: before, after: after);
  }
}

/// Luces de noche: si una ciudad se apaga dos noches seguidas muy por
/// debajo de lo normal, puede ser un apagón (ataques a la red, cortes) o
/// nubes. Se dice tal cual y se enseña la imagen para comprobarlo.
abstract final class NightLights {
  /// Lo normal: mediana de las noches anteriores (sin las dos últimas).
  static double? baseline(List<double?> nights) {
    final prev = nights.length <= 2 ? <double>[] : nights.sublist(0, nights.length - 2).whereType<double>().toList();
    if (prev.length < 6) return null;
    prev.sort();
    return prev[prev.length ~/ 2];
  }

  /// Fracción de lo normal de las dos últimas noches, si las dos caen por
  /// debajo de [drop] (y la ciudad se ve de normal).
  static double? darkening(List<double?> nights, {double drop = 0.5, double visible = 0.04}) {
    final base = baseline(nights);
    if (base == null || base < visible || nights.length < 2) return null;
    final a = nights[nights.length - 2];
    final b = nights.last;
    if (a == null || b == null) return null;
    if (a < drop * base && b < drop * base) return (a + b) / 2 / base;
    return null;
  }
}

/// Capitales (la mayor ciudad casi siempre): dónde mirar las luces de cada
/// país. Solo los que suelen salir en avisos de conflicto y los vecinos de
/// Bélgica.
abstract final class Capitals {
  static const all = <String, (String, double, double)>{
    'AF': ('Kabul', 34.53, 69.17), 'AM': ('Ereván', 40.18, 44.51), 'AZ': ('Bakú', 40.41, 49.87),
    'BE': ('Bruselas', 50.85, 4.35), 'BY': ('Minsk', 53.90, 27.56), 'CD': ('Kinsasa', -4.32, 15.31),
    'CN': ('Pekín', 39.90, 116.40), 'CO': ('Bogotá', 4.71, -74.07), 'DE': ('Berlín', 52.52, 13.40),
    'EG': ('El Cairo', 30.04, 31.24), 'ES': ('Madrid', 40.42, -3.70), 'ET': ('Adís Abeba', 9.03, 38.74),
    'FR': ('París', 48.86, 2.35), 'GB': ('Londres', 51.51, -0.13), 'GE': ('Tiflis', 41.72, 44.79),
    'IL': ('Tel Aviv', 32.09, 34.78), 'IN': ('Nueva Delhi', 28.61, 77.21), 'IQ': ('Bagdad', 33.31, 44.36),
    'IR': ('Teherán', 35.69, 51.39), 'JP': ('Tokio', 35.68, 139.69), 'KP': ('Pionyang', 39.04, 125.76),
    'KR': ('Seúl', 37.57, 126.98), 'LB': ('Beirut', 33.89, 35.50), 'LT': ('Vilna', 54.69, 25.28),
    'LU': ('Luxemburgo', 49.61, 6.13), 'LY': ('Trípoli', 32.89, 13.19), 'MD': ('Chisináu', 47.01, 28.86),
    'ML': ('Bamako', 12.64, -8.00), 'MM': ('Rangún', 16.87, 96.20), 'MX': ('Ciudad de México', 19.43, -99.13),
    'NG': ('Lagos', 6.52, 3.38), 'NL': ('Ámsterdam', 52.37, 4.90), 'PK': ('Karachi', 24.86, 67.01),
    'PL': ('Varsovia', 52.23, 21.01), 'PS': ('Gaza', 31.50, 34.47), 'RS': ('Belgrado', 44.79, 20.45),
    'RU': ('Moscú', 55.76, 37.62), 'SA': ('Riad', 24.71, 46.68), 'SD': ('Jartum', 15.50, 32.56),
    'SO': ('Mogadiscio', 2.05, 45.32), 'SS': ('Yuba', 4.85, 31.58), 'SY': ('Damasco', 33.51, 36.29),
    'TR': ('Ankara', 39.93, 32.86), 'TW': ('Taipéi', 25.03, 121.57), 'UA': ('Kiev', 50.45, 30.52),
    'US': ('Washington', 38.91, -77.04), 'VE': ('Caracas', 10.48, -66.90), 'YE': ('Saná', 15.37, 44.19),
    'HT': ('Puerto Príncipe', 18.59, -72.31), 'BF': ('Uagadugú', 12.37, -1.52), 'NE': ('Niamey', 13.51, 2.11),
    'LV': ('Riga', 56.95, 24.11), 'EE': ('Tallin', 59.44, 24.75), 'FI': ('Helsinki', 60.17, 24.94),
    'XK': ('Pristina', 42.66, 21.17), 'PH': ('Manila', 14.60, 120.98), 'VN': ('Hanói', 21.03, 105.85),
  };
}
