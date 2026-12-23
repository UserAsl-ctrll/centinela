/// Imágenes de satélite que se vean, en cualquier sitio y momento, SIN
/// que el usuario tenga que crear ninguna cuenta.
///
/// Por capas (PLAN_MAESTRO.md, sección 7):
/// - **El sitio:** mosaico sin nubes EOxCloudless 2025 (Sentinel-2, 10 m),
///   teselas sin clave, gratis para uso no comercial con atribución. Con la
///   clave gratuita del usuario, capas de más detalle (Esri, MapTiler,
///   Mapbox: submétricas en muchas zonas) — ver [Basemaps].
/// - **Qué ha cambiado:** Microsoft Planetary Computer, sin clave: escenas
///   de Sentinel-2 en color real, vegetación (NDVI) y quemado (NBR) con
///   expresiones de bandas, y radar Sentinel-1 (GRD, VV), que ve a través
///   de las nubes y de noche. Antes de enseñar una escena se mira píxel a
///   píxel (capa SCL) si justo encima del punto había nubes. Copernicus
///   Data Space (cuenta del usuario) queda como alternativa opcional.
/// - **Vista amplia:** NASA GIBS solo donde su resolución sirve (incendios,
///   humo, luces de noche en cajas de cientos de km).
///
/// No es inteligencia de imágenes de pago: a 10 m se ven incendios,
/// inundaciones, zonas quemadas, campamentos, obras nuevas o barcos
/// grandes; no tanques ni tropas.
library;

import 'dart:math' as math;

/// Capas de GIBS (identificadores de NASA Worldview).
///
/// Todas de NOAA-21 y NOAA-20: Suomi NPP dejó de publicar el 2-11-2026, Terra
/// llega vacía y la ENCC nocturna acabó en 2023. Comprobado el 22-12-2026.
abstract final class Gibs {
  static const trueColor30m = 'HLS_S30_Nadir_BRDF_Adjusted_Reflectance';
  static const trueColorDaily = 'VIIRS_NOAA21_CorrectedReflectance_TrueColor';
  static const trueColorBackup = 'VIIRS_NOAA20_CorrectedReflectance_TrueColor';

  /// Luces de noche Black Marble (VNP46A2): diarias, corregidas de luna y
  /// atmósfera y con los huecos de nubes rellenos. Para medir apagones: las
  /// nubes no dan falsas alarmas.
  static const nightLights = 'VIIRS_NOAA21_GapFilled_BRDF_Corrected_DayNightBand_Radiance';
  static const nightLightsRaw = 'VIIRS_NOAA21_DayNightBand';

  /// Incendios y anomalías térmicas (puntos, 375 m).
  static const fires = 'VIIRS_NOAA21_Thermal_Anomalies_375m_All';
  static const firesBackup = 'VIIRS_NOAA20_Thermal_Anomalies_375m_All';

  /// Resolución de cada capa, en metros por píxel.
  static const resolutionM = <String, double>{
    trueColor30m: 30,
    trueColorDaily: 250,
    trueColorBackup: 250,
    nightLights: 500,
    nightLightsRaw: 750,
    fires: 375,
    firesBackup: 375,
  };

  /// Regla del plan: una capa solo se ofrece si cada píxel pedido no es más
  /// fino que la capa (`lado_caja / px >= resolución`). Si no, se ve
  /// borrosa o vacía ("no se ve nada").
  static bool usable(String layer, double km, {int px = 512}) => km * 1000 / px >= (resolutionM[layer] ?? 0);

  /// Píxeles a pedir para ver la capa a su resolución nativa (como mucho
  /// [max]); null si saldrían menos de [min]: la caja es pequeña para esa
  /// capa.
  static int? pixels(String layer, double km, {int max = 512, int min = 128}) {
    final native = (km * 1000 / (resolutionM[layer] ?? 1)).floor();
    if (native < min) return null;
    return native > max ? max : native;
  }

  /// GIBS responde con un XML de error (ServiceException) en vez de imagen
  /// cuando la capa o la fecha no valen: el texto, para explicarlo.
  static String? serviceError(String body) {
    final m = RegExp(r'<ServiceException(?:\s[^>]*)?>([\s\S]*?)</ServiceException>').firstMatch(body);
    return m
        ?.group(1)
        ?.replaceAll('&#39;', "'")
        .replaceAll('&quot;', '"')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&')
        .trim();
  }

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
  const SatScene({
    required this.day,
    required this.cloud,
    required this.mission,
    this.id,
    this.at,
    this.baseline,
    this.orbit,
    this.relOrbit,
    this.local,
  });
  final DateTime day;

  /// Nubes en toda la escena (una tesela de 100 × 100 km), 0–100. El radar
  /// no tiene nubes: 0.
  final double cloud;
  final String mission;

  /// Id de la escena en su catálogo (para pedir sus teselas).
  final String? id;

  /// Hora exacta de la pasada (UTC).
  final DateTime? at;

  /// Versión del procesado de Sentinel-2 (desde la 04.00, enero de 2022,
  /// los valores llevan un desplazamiento de +1000 que hay que quitar para
  /// calcular índices bien).
  final double? baseline;

  /// Radar: «ascending» o «descending» y la órbita relativa. Solo se
  /// comparan pasadas con la misma geometría.
  final String? orbit;
  final int? relOrbit;

  /// Nubes comprobadas justo encima del punto (0–1), si se miraron.
  final double? local;

  bool get radar => mission == 'Sentinel-1';

  SatScene withLocal(double? v) => SatScene(
    day: day,
    cloud: cloud,
    mission: mission,
    id: id,
    at: at,
    baseline: baseline,
    orbit: orbit,
    relOrbit: relOrbit,
    local: v,
  );

  /// «ascendente, órbita 88».
  String get geometry => [
    if (orbit == 'ascending') 'ascendente' else if (orbit == 'descending') 'descendente',
    if (relOrbit case final r?) 'órbita $r',
  ].join(', ');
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

// ───────────────────────────────────────────── Mapas de teselas (XYZ) ──

/// Coordenadas Web Mercator normalizadas (0–1) y teselas XYZ.
abstract final class WebMercator {
  static const maxLat = 85.05112878;

  /// Punto → (x, y) en 0–1 (x hacia el este, y hacia el sur).
  static (double, double) norm(double lat, double lon) {
    final la = (lat < -maxLat ? -maxLat : (lat > maxLat ? maxLat : lat)) * math.pi / 180;
    final x = (lon + 180) / 360;
    final y = (1 - math.log(math.tan(la) + 1 / math.cos(la)) / math.pi) / 2;
    return (x, y);
  }

  /// (x, y) en 0–1 → punto.
  static (double, double) point(double x, double y) {
    final lon = x * 360 - 180;
    final n = math.pi - 2 * math.pi * y;
    final lat = 180 / math.pi * math.atan(0.5 * (math.exp(n) - math.exp(-n)));
    return (lat, lon);
  }

  /// Tesela que contiene el punto a [z].
  static (int, int) tile(double lat, double lon, int z) {
    final (x, y) = norm(lat, lon);
    final n = 1 << z;
    final tx = (x * n).floor();
    final ty = (y * n).floor();
    return (tx < 0 ? 0 : (tx >= n ? n - 1 : tx), ty < 0 ? 0 : (ty >= n ? n - 1 : ty));
  }

  /// Metros por píxel (teselas de 256) a [z] en [lat].
  static double metersPerPixel(double lat, double z) =>
      156543.03392 * math.cos(lat * math.pi / 180) / math.pow(2, z);
}

/// Una fuente de teselas XYZ.
class TileSource {
  const TileSource({
    required this.id,
    required this.label,
    required this.template,
    required this.attribution,
    this.maxZoom = 14,
    this.fallback,
    this.transparent = false,
    this.cacheFor,
    this.keepStale = false,
    this.vector = false,
    this.parallel = 6,
    this.maxDownloadTiles,
    this.maxDownloadBytes,
  });
  final String id;
  final String label;

  /// Con {z}, {x} e {y}.
  final String template;
  final String attribution;
  final int maxZoom;

  /// Si una tesela falla, se prueba esta (otro año del mosaico…).
  final TileSource? fallback;
  final bool transparent;

  /// Cuánto se guarda cada tesela en el disco del móvil (null: nada). Las
  /// de datos abiertos, mucho; las de servicios con clave, solo lo que
  /// permiten sus condiciones.
  final Duration? cacheFor;

  /// Sin red, enseñar lo guardado aunque haya caducado (solo datos abiertos).
  final bool keepStale;

  /// Teselas vectoriales (MVT), no imágenes.
  final bool vector;

  /// Descargas a la vez al guardar una zona, y lo máximo que permite el
  /// servicio por descarga (null: sin límite propio).
  final int parallel;
  final int? maxDownloadTiles;
  final int? maxDownloadBytes;

  TileSource withTemplate(String t) => TileSource(
    id: id,
    label: label,
    template: t,
    attribution: attribution,
    maxZoom: maxZoom,
    fallback: fallback,
    transparent: transparent,
    cacheFor: cacheFor,
    keepStale: keepStale,
    vector: vector,
    parallel: parallel,
    maxDownloadTiles: maxDownloadTiles,
    maxDownloadBytes: maxDownloadBytes,
  );

  String url(int z, int x, int y) =>
      template.replaceAll('{z}', '$z').replaceAll('{x}', '$x').replaceAll('{y}', '$y');

  /// Nombre en la caché: sin la URL, para que la clave del usuario no quede
  /// escrita en ningún sitio y cambiarla no tire lo guardado.
  String cacheKey(int z, int x, int y) => '$id/$z/$x/$y';
}

/// Mapas oficiales de España del Instituto Geográfico Nacional, libres (CC BY 4.0):
/// se pueden descargar y guardar para usarlos sin conexión.
abstract final class Ign {
  static const _wmts =
      'style=default&tilematrixset=GoogleMapsCompatible&Service=WMTS&Request=GetTile&Version=1.0.0'
      '&Format=image/jpeg&TileMatrix={z}&TileCol={x}&TileRow={y}';

  /// Foto aérea del PNOA: hasta ~30 cm por píxel (zoom 19).
  static const satellite = TileSource(
    id: 'ign-pnoa',
    label: 'Satélite',
    template: 'https://www.ign.es/wmts/pnoa-ma?layer=OI.OrthoimageCoverage&$_wmts',
    attribution: 'PNOA © Instituto Geográfico Nacional (CC BY 4.0)',
    maxZoom: 19,
    cacheFor: Duration(days: 365),
    keepStale: true,
  );

  /// Mapa Topográfico Nacional: el 1:25.000 llega nítido hasta el zoom 15; más
  /// cerca solo se amplía.
  static const topo = TileSource(
    id: 'ign-mtn',
    label: 'Topográfico',
    template: 'https://www.ign.es/wmts/mapa-raster?layer=MTN&$_wmts',
    attribution: 'MTN © Instituto Geográfico Nacional (CC BY 4.0)',
    maxZoom: 15,
    cacheFor: Duration(days: 365),
    keepStale: true,
  );

  static const all = [satellite, topo];

  /// España (península, Baleares, Canarias, Ceuta y Melilla), en cajas
  /// oeste, sur, este, norte.
  static const _boxes = [
    (-9.6, 35.8, 4.5, 43.9),
    (-18.4, 27.5, -13.2, 29.5),
  ];

  static bool covers(double lat, double lon) =>
      _boxes.any((b) => lon >= b.$1 && lon <= b.$3 && lat >= b.$2 && lat <= b.$4);

  /// Si la caja (oeste, sur, este, norte) cae entera dentro de la cobertura.
  static bool coversAll(double w, double s, double e, double n) =>
      _boxes.any((b) => w >= b.$1 && e <= b.$3 && s >= b.$2 && n <= b.$4);

  /// Si la caja toca la cobertura.
  static bool touches(double w, double s, double e, double n) =>
      _boxes.any((b) => w <= b.$3 && e >= b.$1 && s <= b.$4 && n >= b.$2);
}

/// Mosaico sin nubes de Sentinel-2 de EOX (10 m, zoom 0–14 en Web Mercator).
/// Gratis para uso no comercial, con atribución (CC BY-NC-SA 4.0).
abstract final class EoxCloudless {
  static const licence = 'CC BY-NC-SA 4.0 · uso no comercial';

  static String attribution(int year) =>
      'EOxCloudless https://cloudless.eox.at by EOX IT Services GmbH '
      '(Contains modified Copernicus Sentinel data $year)';

  static TileSource year(int year, {TileSource? fallback}) => TileSource(
    id: 'eox$year',
    label: 'Sentinel-2 sin nubes $year (EOX)',
    template: 'https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless-${year}_3857/default/g/{z}/{y}/{x}.jpg',
    attribution: attribution(year),
    fallback: fallback,
    cacheFor: const Duration(days: 180),
    keepStale: true,
  );

  /// El último año publicado; si falla, el anterior.
  static final current = year(2025, fallback: year(2024));
}

/// Una capa base elegible en el mapa.
class Basemap {
  const Basemap({
    required this.id,
    required this.label,
    required this.detail,
    required this.terms,
    this.keyId,
    this.signup,
    required this.build,
  });
  final String id;
  final String label;

  /// Qué resolución da, en palabras.
  final String detail;

  /// Cuota gratuita, licencia y atribución obligatoria, dichas claro.
  final String terms;

  /// Clave del usuario que necesita (en «Fuentes y claves»); null: ninguna.
  final String? keyId;
  final String? signup;
  final TileSource Function(String? key) build;

  bool get needsKey => keyId != null;

  /// La fuente lista para pedir teselas; null si falta la clave.
  TileSource? source(String? key) => needsKey && (key == null || key.trim().isEmpty) ? null : build(key?.trim());
}

/// Capas base. Por defecto, EOxCloudless (sin clave, 10 m). Las de más
/// detalle solo con la clave gratuita del usuario: ninguna de ellas permite
/// usar sus teselas sin cuenta (las URL antiguas de Esri sin clave están
/// retiradas y fuera de sus condiciones desde 2022).
abstract final class Basemaps {
  static const eox = 'eox';
  static const esri = 'esri';
  static const maptiler = 'maptiler';
  static const mapbox = 'mapbox';

  /// Las teselas de servicios con clave se guardan como mucho 12 horas
  /// (lo que Mapbox fija para el móvil; lo prudente con las demás).
  static const keyedCache = Duration(hours: 12);

  static final all = <Basemap>[
    Basemap(
      id: eox,
      label: 'Sentinel-2 sin nubes 2025 (EOX)',
      detail: '10 m por píxel, todo el planeta, sin nubes',
      terms: '${EoxCloudless.licence}. Sin cuenta ni clave.',
      build: (_) => EoxCloudless.current,
    ),
    Basemap(
      id: esri,
      label: 'Esri World Imagery',
      detail: 'Hasta 0,3–0,5 m en muchas ciudades; 10–15 m en zonas remotas',
      keyId: 'esri',
      signup: 'https://location.arcgis.com',
      terms:
          'Cuenta gratuita de ArcGIS Location Platform: 2.000.000 teselas al mes gratis. Atribución obligatoria: '
          '«Powered by Esri».',
      build: (k) => TileSource(
        id: esri,
        label: 'Esri World Imagery',
        template: 'https://ibasemaps-api.arcgis.com/arcgis/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}?token=$k',
        attribution: 'Powered by Esri | Esri, Maxar, Earthstar Geographics, and the GIS User Community',
        maxZoom: 19,
        cacheFor: keyedCache,
      ),
    ),
    Basemap(
      id: maptiler,
      label: 'MapTiler Satellite',
      detail: 'Satélite y fotos aéreas; submétrico en buena parte de Europa',
      keyId: 'maptiler',
      signup: 'https://cloud.maptiler.com',
      terms:
          'Plan gratuito: 100.000 peticiones al mes, solo uso personal o no comercial, con el logo y '
          '«© MapTiler © OpenStreetMap contributors» visibles.',
      build: (k) => TileSource(
        id: maptiler,
        label: 'MapTiler Satellite',
        template: 'https://api.maptiler.com/tiles/satellite-v2/{z}/{x}/{y}.jpg?key=$k',
        attribution: '© MapTiler © OpenStreetMap contributors',
        maxZoom: 19,
        cacheFor: keyedCache,
      ),
    ),
    Basemap(
      id: mapbox,
      label: 'Mapbox Satellite',
      detail: 'Satélite y fotos aéreas; submétrico en muchas ciudades',
      keyId: 'mapbox',
      signup: 'https://account.mapbox.com',
      terms:
          'Cuenta gratuita: 750.000 teselas raster al mes gratis. Atribución obligatoria: '
          '«© Mapbox © OpenStreetMap».',
      build: (k) => TileSource(
        id: mapbox,
        label: 'Mapbox Satellite',
        template: 'https://api.mapbox.com/v4/mapbox.satellite/{z}/{x}/{y}@2x.jpg90?access_token=$k',
        attribution: '© Mapbox © OpenStreetMap © Maxar',
        maxZoom: 19,
        cacheFor: keyedCache,
      ),
    ),
  ];

  static Basemap byId(String? id) => all.where((b) => b.id == id).firstOrNull ?? all.first;
}

// ───────────────────────────────────── Sentinel-2 reciente, sin clave ──

/// Lo que se quiere ver de una pasada.
enum SatView {
  trueColor('Color real'),
  ndvi('Vegetación (NDVI)'),
  nbr('Quemado (NBR)'),
  radar('Radar (a través de nubes)');

  const SatView(this.label);
  final String label;

  CdseView get cdse => switch (this) {
    SatView.trueColor => CdseView.trueColor,
    SatView.ndvi => CdseView.ndvi,
    SatView.nbr => CdseView.nbr,
    SatView.radar => CdseView.radar,
  };

  /// Cómo leer los colores.
  String get legend => switch (this) {
    SatView.trueColor => 'Como lo vería un ojo desde el espacio (10 m por píxel).',
    SatView.ndvi =>
      'Verde intenso: vegetación sana. Amarillo: poca. Rojo: suelo desnudo, ciudad, agua o nubes. '
          'Compara antes y después: lo que pasa de verde a rojo ha perdido vegetación (incendio, tala, obras).',
    SatView.nbr =>
      'Rojo: quemado o suelo desnudo. Verde: vegetación sana. Una zona verde antes y roja después es, casi '
          'siempre, una quemada reciente.',
    SatView.radar =>
      'Radar Sentinel-1 (VV): ve de noche y a través de las nubes. Claro: edificios, metal, barcos, tierra '
          'removida. Negro: agua en calma, pistas. No es una foto: sirve para inundaciones, barcos y grandes '
          'cambios.',
  };
}

/// Microsoft Planetary Computer: catálogo STAC público y una API que pinta
/// teselas de cada escena con expresiones de bandas, sin clave ni cuenta
/// (las firmas de acceso las pone su servidor). Sentinel-2 L2A y Sentinel-1
/// GRD están al día; Sentinel-1 RTC sí pide cuenta, por eso el radar es
/// GRD. Tiene lagunas conocidas en 2026 (escenas de mayo a septiembre que
/// faltan): por eso se dice la fecha de lo último.
///
/// Verificado en diciembre de 2026: `/api/stac/v1/search` con filtro CQL2
/// y orden, `/api/data/v1/item/tiles/WebMercatorQuad/{z}/{x}/{y}@1x` y
/// `/api/data/v1/item/point/{lon},{lat}` (valores de banda en un punto).
abstract final class PlanetaryComputer {
  static const collection = 'sentinel-2-l2a';
  static const radarCollection = 'sentinel-1-grd';
  static const page = 'https://planetarycomputer.microsoft.com';
  static const api = 'https://planetarycomputer.microsoft.com/api';
  static const attribution = 'Contiene datos modificados de Copernicus Sentinel · Microsoft Planetary Computer';

  /// Desde esta fecha (procesado 04.00) Sentinel-2 L2A suma 1000 a cada
  /// valor: los índices se calculan quitándolo.
  static final offsetSince = DateTime.utc(2022, 1, 25);

  /// Escenas de Sentinel-2 que cubren el punto entre [from] y [to], las más
  /// recientes primero y sin las tapadas del todo ([maxCloud], en %).
  static Uri items(
    double lat,
    double lon,
    DateTime from,
    DateTime to, {
    double km = 4,
    int limit = 60,
    double maxCloud = 90,
  }) => _search(collection, lat, lon, from, to, km: km, limit: limit, filter: 'eo:cloud_cover<=${maxCloud.round()}');

  /// Pasadas de radar Sentinel-1 (modo IW, el de tierra) sobre el punto.
  static Uri radarItems(double lat, double lon, DateTime from, DateTime to, {int limit = 40}) =>
      _search(radarCollection, lat, lon, from, to, km: 2, limit: limit, filter: "sar:instrument_mode='IW'");

  static Uri _search(
    String col,
    double lat,
    double lon,
    DateTime from,
    DateTime to, {
    required double km,
    required int limit,
    String? filter,
  }) {
    final (s, w, n, e) = Gibs.bbox(lat, lon, km);
    return Uri.parse('$api/stac/v1/search').replace(
      queryParameters: {
        'collections': col,
        'bbox': [w, s, e, n].map((v) => v.toStringAsFixed(4)).join(','),
        'datetime': '${_iso(from)}/${_iso(to)}',
        'limit': '$limit',
        'sortby': '-datetime',
        if (filter != null) ...{'filter-lang': 'cql2-text', 'filter': filter},
      },
    );
  }

  static String _iso(DateTime d) => '${d.toUtc().toIso8601String().split('.').first.replaceAll('Z', '')}Z';

  /// Lee las escenas (Sentinel-2 o Sentinel-1) de una respuesta STAC.
  static List<SatScene> parse(Object? json) {
    final feats = json is Map ? json['features'] : null;
    if (feats is! List) return const [];
    final out = <SatScene>[];
    for (final f in feats) {
      if (f is! Map) continue;
      final p = f['properties'];
      final t = p is Map ? DateTime.tryParse('${p['datetime'] ?? ''}') : null;
      if (p is! Map || t == null || f['id'] is! String) continue;
      final radar = '${f['collection'] ?? ''}' == radarCollection || p['sar:instrument_mode'] != null;
      if (radar) {
        final pol = p['sar:polarizations'];
        if (pol is List && !pol.map((e) => '$e'.toUpperCase()).contains('VV')) continue;
      }
      out.add(
        SatScene(
          day: DateTime.utc(t.year, t.month, t.day),
          at: t.toUtc(),
          cloud: radar ? 0.0 : ((p['eo:cloud_cover'] as num?)?.toDouble() ?? 100),
          mission: radar ? 'Sentinel-1' : 'Sentinel-2',
          id: f['id'] as String,
          baseline: double.tryParse('${p['s2:processing_baseline'] ?? ''}'),
          orbit: p['sat:orbit_state'] is String ? p['sat:orbit_state'] as String : null,
          relOrbit: p['sat:relative_orbit'] is num ? (p['sat:relative_orbit'] as num).toInt() : null,
        ),
      );
    }
    return out;
  }

  /// ¿Esta escena lleva el desplazamiento de +1000?
  static bool hasOffset(SatScene s) => s.baseline != null ? s.baseline! >= 4 : !s.day.isBefore(offsetSince);

  /// La expresión de bandas del índice (null en color real y radar).
  static String? expression(SatView v, {bool offset = true}) {
    String band(String b) => offset ? '($b-1000)' : b;
    return switch (v) {
      SatView.ndvi => '(${band('B08')}-${band('B04')})/(${band('B08')}+${band('B04')})',
      SatView.nbr => '(${band('B08')}-${band('B12')})/(${band('B08')}+${band('B12')})',
      SatView.trueColor || SatView.radar => null,
    };
  }

  /// Parámetros de pintado de cada vista (los de Planetary Computer, con el
  /// desplazamiento corregido en los índices).
  static Map<String, String> renderParams(SatView v, {bool offset = true}) => switch (v) {
    SatView.trueColor => {'assets': 'visual', 'asset_bidx': 'visual|1,2,3', 'nodata': '0'},
    SatView.ndvi || SatView.nbr => {
      'expression': expression(v, offset: offset)!,
      'rescale': '-1,1',
      'colormap_name': 'rdylgn',
      'asset_as_band': 'true',
      'nodata': '0',
    },
    SatView.radar => {'assets': 'vv', 'rescale': '0,250', 'colormap_name': 'gray', 'nodata': '0'},
  };

  /// Las teselas de una escena en la vista pedida.
  static TileSource scene(String itemId, {SatView view = SatView.trueColor, bool offset = true, String label = ''}) {
    final col = view == SatView.radar ? radarCollection : collection;
    final q = {'collection': col, 'item': itemId, ...renderParams(view, offset: offset), 'format': 'png'};
    final query = q.entries.map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}').join('&');
    return TileSource(
      id: 'pc:${view.name}:$itemId',
      label: label.isEmpty ? view.label : label,
      template: '$api/data/v1/item/tiles/WebMercatorQuad/{z}/{x}/{y}@1x?$query',
      attribution: attribution,
      maxZoom: 15,
      transparent: true,
      cacheFor: const Duration(days: 60),
      keepStale: true,
    );
  }

  /// La escena tal como se ve en la vista (para el mapa de antes y después).
  static TileSource of(SatScene s, SatView view) =>
      scene(s.id ?? '', view: view, offset: hasOffset(s), label: '${view.label} · ${s.mission}');

  /// Valor de una banda en un punto (para mirar nubes con la capa SCL).
  static Uri point(String itemId, double lat, double lon, {String asset = 'SCL', String col = collection}) =>
      Uri.parse(
        '$api/data/v1/item/point/${lon.toStringAsFixed(5)},${lat.toStringAsFixed(5)}'
        '?collection=$col&item=${Uri.encodeQueryComponent(itemId)}&assets=$asset',
      );

  static double? pointValue(Object? json) {
    final v = json is Map ? json['values'] : null;
    return v is List && v.isNotEmpty && v.first is num ? (v.first as num).toDouble() : null;
  }

  /// Clase SCL de Sentinel-2: true despejado, false nube o sombra de nube,
  /// null sin datos (la escena no cubre el punto).
  static bool? sclClear(double? v) {
    final c = v?.round();
    return switch (c) {
      null || 0 => null,
      3 || 8 || 9 || 10 => false,
      _ => true,
    };
  }

  /// Puntos donde mirar las nubes: el centro y cuatro a ~300 m.
  static List<(double, double)> probes(double lat, double lon, {double m = 300}) {
    final dLat = m / 111000;
    final cos = math.cos(lat * math.pi / 180);
    final dLon = m / (111000 * (cos < 0.1 ? 0.1 : cos));
    return [(lat, lon), (lat + dLat, lon), (lat - dLat, lon), (lat, lon + dLon), (lat, lon - dLon)];
  }

  /// Antes y después del radar con la misma geometría: la pasada más
  /// reciente después de [event] y la última de antes en la misma órbita
  /// relativa (si no hay, en el mismo sentido).
  static ({SatScene? before, SatScene? after}) radarPair(List<SatScene> scenes, DateTime event) {
    final sorted = scenes.where((s) => s.radar).toList()..sort((a, b) => (b.at ?? b.day).compareTo(a.at ?? a.day));
    final ev = DateTime.utc(event.year, event.month, event.day);
    final after = sorted.where((s) => !s.day.isBefore(ev)).firstOrNull;
    if (after == null) return (before: sorted.where((s) => s.day.isBefore(ev)).firstOrNull, after: null);
    final prior = sorted.where((s) => s.day.isBefore(ev)).toList();
    final same = prior.where((s) => s.relOrbit != null && s.relOrbit == after.relOrbit && s.orbit == after.orbit);
    final dir = prior.where((s) => s.orbit != null && s.orbit == after.orbit);
    return (before: same.firstOrNull ?? dir.firstOrNull ?? prior.firstOrNull, after: after);
  }

  // ── Medir (vigía por satélite): números exactos a partir de teselas PNG ──

  /// Campos que se piden al catálogo para medir (extensión «fields» de STAC):
  /// sin la lista de archivos de cada escena, cada una ocupa ~1 KB en vez de
  /// 10–20 KB. Si el servidor no la entendiera, vendrían las escenas enteras
  /// y [parse] las leería igual.
  static const measureFields =
      'id,collection,geometry,properties.datetime,properties.eo:cloud_cover,properties.s2:processing_baseline,'
      'properties.sat:orbit_state,properties.sat:relative_orbit,properties.sar:instrument_mode,'
      'properties.sar:polarizations';

  /// Escenas de [col] que tocan el recuadro (sur, oeste, norte, este) entre
  /// [from] y [to], las más recientes primero, solo con [measureFields].
  static Uri boxItems(
    String col,
    (double, double, double, double) box,
    DateTime from,
    DateTime to, {
    int limit = 200,
    String? filter,
  }) {
    final (s, w, n, e) = box;
    return Uri.parse('$api/stac/v1/search').replace(
      queryParameters: {
        'collections': col,
        'bbox': [w, s, e, n].map((v) => v.toStringAsFixed(4)).join(','),
        'datetime': '${_iso(from)}/${_iso(to)}',
        'limit': '$limit',
        'sortby': '-datetime',
        'fields': measureFields,
        if (filter != null) ...{'filter-lang': 'cql2-text', 'filter': filter},
      },
    );
  }

  /// Filtro del radar para medir: modo IW (el de tierra). Las que no traen VV
  /// las quita [parse].
  static const radarFilter = "sar:instrument_mode='IW'";

  /// Radar para medir: [pol] («vv» o «vh») reescalado de 0–1000 a gris de 8
  /// bits, sin paleta; el alfa marca lo que no tiene datos.
  static Map<String, String> radarMeasure(String pol) => {'assets': pol, 'rescale': '0,1000', 'nodata': '0'};

  /// Amplitud (DN del GRD) de un gris de [radarMeasure]: DN = gris · 1000 / 255.
  static double radarDn(num gray) => gray * 1000 / 255;

  /// dB relativos de un gris de [radarMeasure]: 20 · log10(DN). Amplitud sin
  /// calibrar: solo se compara dentro de la misma órbita. El gris 0 se toma
  /// como medio escalón para no dar menos infinito.
  static double radarDb(num gray) => 20 * math.log(radarDn(gray < 0.5 ? 0.5 : gray)) / math.ln10;

  /// La capa SCL tal cual (sin reescalar: el gris es la clase exacta).
  static const sclMeasure = {'assets': 'SCL', 'nodata': '0'};

  /// Clases SCL útiles para medir: zonas oscuras (2), vegetación (4), suelo
  /// (5), agua (6) y sin clasificar (7).
  static const sclUsable = {2, 4, 5, 6, 7};

  /// Nube o sombra de nube (3, 8, 9, 10).
  static const sclCloud = {3, 8, 9, 10};
  static const sclSnow = 11;
  static const sclWater = 6;

  /// NDVI para medir: la expresión con el desplazamiento de +1000 corregido
  /// ([expression]) y de -1…1 a gris de 8 bits, sin paleta.
  static Map<String, String> ndviMeasure({bool offset = true}) => {
    'expression': expression(SatView.ndvi, offset: offset)!,
    'asset_as_band': 'true',
    'rescale': '-1,1',
    'nodata': '0',
  };

  /// NDVI de un gris de [ndviMeasure].
  static double ndviOf(num gray) => gray / 255 * 2 - 1;

  /// Rojo (B04) para la textura: reflectancia de 0 a 0,3 a gris de 8 bits
  /// (0–3000; con el desplazamiento de +1000, 1000–4000).
  static Map<String, String> redMeasure({bool offset = true}) => {
    'assets': 'B04',
    'rescale': offset ? '1000,4000' : '0,3000',
    'nodata': '0',
  };

  /// Reflectancia (0–0,3) de un gris de [redMeasure].
  static double redOf(num gray) => gray / 255 * 0.3;

  /// Teselas de una escena con los parámetros dados: PNG para medir (el alfa
  /// marca lo que no tiene datos); [format] «jpeg» para enseñar con menos
  /// bytes.
  static TileSource tiles(String col, String itemId, Map<String, String> params, {String format = 'png'}) {
    final q = {'collection': col, 'item': itemId, ...params, 'format': format};
    final query = q.entries.map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}').join('&');
    return TileSource(
      id: 'pc:medida:$itemId:${params.values.join('|')}',
      label: 'Medida',
      template: '$api/data/v1/item/tiles/WebMercatorQuad/{z}/{x}/{y}@1x?$query',
      attribution: attribution,
      maxZoom: 15,
      transparent: true,
    );
  }
}

// ─────────────────────────── Copernicus Data Space (cuenta del usuario) ──

/// Qué se pide a la Process API de Copernicus.
enum CdseView {
  trueColor('Color real', 'sentinel-2-l2a', 1),
  ndvi('Vegetación (NDVI)', 'sentinel-2-l2a', 1),
  nbr('Zonas quemadas (NBR)', 'sentinel-2-l2a', 1),
  radar('Radar (a través de nubes)', 'sentinel-1-grd', 2);

  const CdseView(this.label, this.dataType, this.puFactor);
  final String label;
  final String dataType;

  /// El radar ortorrectificado cuesta el doble de unidades.
  final double puFactor;

  String get evalscript => switch (this) {
    CdseView.trueColor => Cdse.trueColorScript,
    CdseView.ndvi => Cdse.ndviScript,
    CdseView.nbr => Cdse.nbrScript,
    CdseView.radar => Cdse.radarScript,
  };
}

/// Copernicus Data Space Ecosystem (Sentinel Hub). Cuenta gratuita: 10.000
/// unidades de proceso al mes; 1 unidad = una imagen de 512 × 512 con 3
/// bandas.
abstract final class Cdse {
  static final tokenUrl = Uri.parse(
    'https://identity.dataspace.copernicus.eu/auth/realms/CDSE/protocol/openid-connect/token',
  );
  static final processUrl = Uri.parse('https://sh.dataspace.copernicus.eu/api/v1/process');
  static const monthlyUnits = 10000.0;
  static const signup = 'https://dataspace.copernicus.eu';

  static String tokenBody(String clientId, String secret) =>
      'grant_type=client_credentials&client_id=${Uri.encodeQueryComponent(clientId)}'
      '&client_secret=${Uri.encodeQueryComponent(secret)}';

  /// El token y cuándo caduca (con un minuto de margen).
  static ({String token, DateTime expires})? parseToken(Object? json, DateTime now) {
    if (json is! Map || json['access_token'] is! String) return null;
    final secs = (json['expires_in'] as num?)?.toInt() ?? 300;
    return (token: json['access_token'] as String, expires: now.add(Duration(seconds: secs > 90 ? secs - 60 : secs)));
  }

  static const trueColorScript = '''
//VERSION=3
function setup() {
  return { input: ["B02", "B03", "B04", "dataMask"], output: { bands: 4 } };
}
function evaluatePixel(s) {
  return [2.5 * s.B04, 2.5 * s.B03, 2.5 * s.B02, s.dataMask];
}''';

  static const ndviScript = '''
//VERSION=3
function setup() {
  return { input: ["B04", "B08", "dataMask"], output: { bands: 4 } };
}
function evaluatePixel(s) {
  var v = (s.B08 - s.B04) / (s.B08 + s.B04);
  var c = colorBlend(v, [-0.2, 0, 0.2, 0.4, 0.6, 0.8],
    [[0.05, 0.05, 0.05], [0.75, 0.75, 0.75], [0.86, 0.86, 0.55], [0.57, 0.75, 0.32], [0.24, 0.6, 0.2], [0.0, 0.4, 0.0]]);
  return [c[0], c[1], c[2], s.dataMask];
}''';

  static const nbrScript = '''
//VERSION=3
function setup() {
  return { input: ["B08", "B12", "dataMask"], output: { bands: 4 } };
}
function evaluatePixel(s) {
  var v = (s.B08 - s.B12) / (s.B08 + s.B12);
  var c = colorBlend(v, [-0.5, -0.1, 0.1, 0.3, 0.6],
    [[0.5, 0.0, 0.0], [0.9, 0.3, 0.1], [0.95, 0.85, 0.5], [0.6, 0.8, 0.4], [0.1, 0.5, 0.1]]);
  return [c[0], c[1], c[2], s.dataMask];
}''';

  static const radarScript = '''
//VERSION=3
function setup() {
  return { input: ["VV", "dataMask"], output: { bands: 4 } };
}
function evaluatePixel(s) {
  var v = Math.max(0, Math.log(s.VV) * 0.21714724095 + 1);
  return [v, v, v, s.dataMask];
}''';

  /// Cuerpo de la petición: el mosaico con menos nubes (o el radar más
  /// reciente) de la ventana, en una caja de [km] alrededor del punto.
  static Map<String, Object?> processBody(
    CdseView view,
    double lat,
    double lon,
    DateTime from,
    DateTime to, {
    double km = 10,
    int size = 512,
    int maxCloud = 40,
  }) {
    final (s, w, n, e) = Gibs.bbox(lat, lon, km);
    final range = {'from': from.toUtc().toIso8601String(), 'to': to.toUtc().toIso8601String()};
    final radar = view == CdseView.radar;
    return {
      'input': {
        'bounds': {
          'bbox': [w, s, e, n],
          'properties': {'crs': 'http://www.opengis.net/def/crs/EPSG/0/4326'},
        },
        'data': [
          {
            'type': view.dataType,
            'dataFilter': radar
                ? {'timeRange': range, 'mosaickingOrder': 'mostRecent', 'acquisitionMode': 'IW', 'polarization': 'DV'}
                : {'timeRange': range, 'mosaickingOrder': 'leastCC', 'maxCloudCoverage': maxCloud},
            if (radar) 'processing': {'orthorectify': true, 'backCoeff': 'GAMMA0_TERRAIN', 'demInstance': 'COPERNICUS_30'},
          },
        ],
      },
      'output': {
        'width': size,
        'height': size,
        'responses': [
          {
            'identifier': 'default',
            'format': {'type': 'image/png'},
          },
        ],
      },
      'evalscript': view.evalscript,
    };
  }

  /// Unidades de proceso que gasta una imagen.
  static double units(CdseView view, int width, int height) {
    final px = width * height / (512 * 512);
    return (px < 0.01 ? 0.01 : px) * view.puFactor;
  }
}

/// Lo gastado de Copernicus cada mes (para no pasarse de la cuota).
class PuMeter {
  PuMeter([Map<String, double>? used]) : used = used ?? {};

  /// Mes (AAAA-MM) → unidades.
  final Map<String, double> used;

  static String month(DateTime t) => '${t.year}-${t.month.toString().padLeft(2, '0')}';

  double usedIn(DateTime now) => used[month(now)] ?? 0;
  double left(DateTime now) => Cdse.monthlyUnits - usedIn(now);
  bool canSpend(DateTime now, double units) => left(now) >= units;

  void spend(DateTime now, double units) {
    final m = month(now);
    used[m] = (used[m] ?? 0) + units;
    final oldest = month(DateTime.utc(now.year, now.month - 3));
    used.removeWhere((k, _) => k.compareTo(oldest) < 0);
  }

  Map<String, Object?> toJson() => {for (final e in used.entries) e.key: e.value};

  static PuMeter fromJson(Object? j) => PuMeter({
    if (j is Map)
      for (final e in j.entries)
        if (e.value is num) '${e.key}': (e.value as num).toDouble(),
  });
}

/// Por qué no hay imagen (dicho claro, en vez de "Sin imagen").
enum ImageryIssue {
  noKey('Esta vista usa tu cuenta gratuita de Copernicus: añádela en «Fuentes y claves». Sin ella se usa Planetary Computer.'),
  badKey('Copernicus no acepta la clave: revisa el client id y el secret en «Fuentes y claves».'),
  quota('Se ha gastado la cuota gratuita de Copernicus de este mes.'),
  noPass('El satélite no pasó por aquí en esas fechas.'),
  clouds(
    'Todas las pasadas de esas fechas estaban tapadas por nubes justo aquí (normal en invierno en el norte de '
    'Europa). El radar ve a través.',
  ),
  tooCoarse('Esta capa no tiene detalle para una zona tan pequeña.'),
  server('El servidor de imágenes devolvió un error.'),
  offline('Sin conexión con el servidor de imágenes.'),
  needsKey('Esta capa necesita tu clave gratuita del servicio: añádela en «Fuentes y claves».');

  const ImageryIssue(this.message);
  final String message;
}

/// Mapa mundial de OpenStreetMap en teselas vectoriales de OpenFreeMap: gratis,
/// sin clave y con permiso para guardar zonas sin conexión (cada descarga,
/// como mucho 3.000 teselas y 50 MB, 4 a la vez). Datos © OpenStreetMap (ODbL).
abstract final class Osm {
  static const tileJson = 'https://tiles.openfreemap.org/planet';

  /// La versión del planeta cambia cada semana; esta es la de respaldo hasta
  /// leer la vigente en [tileJson]. En la caché la clave no lleva versión.
  static const _fallback = 'https://tiles.openfreemap.org/planet/20261220_080001_pt/{z}/{x}/{y}.pbf';

  static const base = TileSource(
    id: 'osm',
    label: 'Mapa',
    template: _fallback,
    attribution: '© OpenStreetMap · OpenFreeMap',
    maxZoom: 14,
    cacheFor: Duration(days: 60),
    keepStale: true,
    vector: true,
    parallel: 4,
    maxDownloadTiles: 3000,
    maxDownloadBytes: 50 << 20,
  );

  /// La fuente con la plantilla vigente (ver [resolve]).
  static TileSource source = base;

  /// La plantilla de teselas que anuncia el TileJSON, o null si no vale.
  static String? templateFrom(String tileJsonText) {
    final m = RegExp(r'"tiles"\s*:\s*\[\s*"([^"]+)"').firstMatch(tileJsonText);
    final t = m?.group(1);
    if (t == null || !t.startsWith('https://tiles.openfreemap.org/') || !t.contains('{z}')) return null;
    return t;
  }
}
