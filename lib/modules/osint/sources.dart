import '../../core/events.dart';
import 'feeds.dart';
import 'fetcher.dart';

/// Ficha de una fuente: qué es, de qué capa, con qué licencia y a qué ritmo.
class SourceInfo {
  const SourceInfo({
    required this.id,
    required this.name,
    required this.layer,
    required this.kind,
    required this.license,
    required this.attribution,
    required this.home,
    this.every = const Duration(minutes: 15),
    this.needsKey = false,
    this.limits = '',
  });

  /// Estable: aparece en ids de sucesos e indicadores.
  final String id;
  final String name;
  final IntelLayer layer;
  final SourceKind kind;

  /// Condiciones de uso, en una frase.
  final String license;

  /// Lo que hay que citar al mostrar sus datos.
  final String attribution;
  final String home;

  /// Cada cuánto merece la pena preguntar (en modo Ahorro, ×4).
  final Duration every;

  /// true = pide una clave gratuita que pone el usuario.
  final bool needsKey;

  /// Qué no cubre o en qué se equivoca: se enseña en la interfaz.
  final String limits;
}

/// Lo que devuelve una consulta a una fuente.
class SourceResult {
  const SourceResult({
    this.items = const [],
    this.points = const [],
    this.headlines,
    this.pulse,
    this.hasPulse = false,
    this.count,
    this.warning,
    this.keepPreviousItems = false,
  });

  final List<WorldItem> items;
  final List<IndicatorPoint> points;

  /// Titulares (solo prensa). null = no se han obtenido esta vez.
  final List<WorldHeadline>? headlines;
  final WorldPulse? pulse;

  /// true = el pulso se ha medido (aunque salga null por falta de datos).
  final bool hasPulse;

  /// Lo que se enseña junto a la fuente; por defecto, el número de sucesos.
  final int? count;

  /// Respuesta a medias: la fuente contestó, pero no del todo.
  final String? warning;

  /// true = los sucesos de la vuelta anterior siguen valiendo.
  final bool keepPreviousItems;
}

/// Lo que una fuente necesita saber de la situación para preguntar.
class SourceContext {
  const SourceContext({required this.now, this.countryCode, this.here});
  final DateTime now;

  /// País donde está el móvil (ISO en minúsculas), del módulo de emergencias.
  final String? countryCode;

  /// Última posición conocida.
  final GeoPoint? here;
}

/// Una fuente del vigía. Añadir una fuente = una clase nueva y una línea en
/// [defaultSources]; el módulo no la conoce por su nombre.
abstract class IntelSource {
  SourceInfo get info;

  /// Indicadores que mide (para la historia y la detección de anomalías).
  List<Indicator> get indicators => const [];

  /// Ficha de un indicador por su id (las fuentes regionales los crean por país).
  Indicator? describe(String indicatorId) => indicators.where((i) => i.id == indicatorId).firstOrNull;

  /// false = no tiene sentido preguntar ahora (p. ej. sin país o sin posición).
  bool appliesTo(SourceContext c) => true;

  Future<SourceResult> fetch(JsonFetcher net, SourceContext c);

  /// Ayuda: un punto de un indicador de esta fuente, recogido ahora.
  IndicatorPoint point(String indicatorId, double value, DateTime now, {DateTime? at}) =>
      IndicatorPoint(indicatorId: indicatorId, at: at ?? now, value: value, sourceId: info.id, collectedAt: now);

  List<WorldItem> stamp(List<WorldItem> items, DateTime now) => [for (final i in items) i.copyWith(collectedAt: now)];
}

/// Fuentes en el orden en que se enseñan: primero la capa regional (tu
/// país y alrededores), después la mundial.
List<IntelSource> defaultSources({Duration gdeltGap = const Duration(seconds: 6)}) => [
  MeteoAlarmSource(),
  EmscSource(),
  GdacsSource(),
  UsgsSource(),
  EonetSource(),
  SwpcSource(),
  GdeltSource(gap: gdeltGap),
];

class GdacsSource extends IntelSource {
  static const alerts = Indicator(
    id: 'gdacs.alerts_active',
    name: 'Desastres en naranja o rojo activos',
    layer: IntelLayer.environment,
    unit: 'sucesos',
  );

  @override
  final info = const SourceInfo(
    id: 'gdacs',
    name: 'GDACS · ONU y UE',
    layer: IntelLayer.environment,
    kind: SourceKind.official,
    license: 'Uso libre citando la fuente',
    attribution: 'GDACS, Comisión Europea y Naciones Unidas',
    home: 'https://www.gdacs.org',
    limits: 'Solo desastres con impacto humanitario; los avisos locales no salen aquí.',
  );

  @override
  List<Indicator> get indicators => const [alerts];

  @override
  Future<SourceResult> fetch(JsonFetcher net, SourceContext c) async {
    final now = c.now;
    final items = Feeds.parseGdacs(await net.get(Feeds.gdacsUri(now)));
    return SourceResult(items: stamp(items, now), points: [point(alerts.id, items.length.toDouble(), now)]);
  }
}

class UsgsSource extends IntelSource {
  static const quakes = Indicator(
    id: 'usgs.quakes_m45_24h',
    name: 'Terremotos M4,5+ en 24 h',
    layer: IntelLayer.environment,
    unit: 'terremotos',
  );

  @override
  final info = const SourceInfo(
    id: 'usgs',
    name: 'USGS · terremotos',
    layer: IntelLayer.environment,
    kind: SourceKind.scientific,
    license: 'Dominio público (EE. UU.)',
    attribution: 'Servicio Geológico de EE. UU. (USGS)',
    home: 'https://earthquake.usgs.gov',
    limits: 'Solo magnitud 4,5 o más; la marca de tsunami no es un aviso oficial.',
  );

  @override
  List<Indicator> get indicators => const [quakes];

  @override
  Future<SourceResult> fetch(JsonFetcher net, SourceContext c) async {
    final now = c.now;
    final items = Feeds.parseUsgs(await net.get(Feeds.usgsUri));
    return SourceResult(items: stamp(items, now), points: [point(quakes.id, items.length.toDouble(), now)]);
  }
}

class EonetSource extends IntelSource {
  @override
  final info = const SourceInfo(
    id: 'eonet',
    name: 'NASA EONET · satélite',
    layer: IntelLayer.environment,
    kind: SourceKind.scientific,
    license: 'Dominio público (NASA)',
    attribution: 'NASA Earth Observatory Natural Event Tracker',
    home: 'https://eonet.gsfc.nasa.gov',
    every: Duration(hours: 1),
    limits: 'Se actualiza con retraso de horas; no mide daños.',
  );

  @override
  Future<SourceResult> fetch(JsonFetcher net, SourceContext c) async =>
      SourceResult(items: stamp(Feeds.parseEonet(await net.get(Feeds.eonetUri)), c.now));
}

class SwpcSource extends IntelSource {
  static const geomagnetic = Indicator(
    id: 'swpc.g_scale',
    name: 'Tormenta geomagnética (escala G)',
    layer: IntelLayer.environment,
    unit: 'G',
  );

  @override
  final info = const SourceInfo(
    id: 'swpc',
    name: 'NOAA · clima espacial',
    layer: IntelLayer.environment,
    kind: SourceKind.official,
    license: 'Dominio público (EE. UU.)',
    attribution: 'NOAA, Space Weather Prediction Center',
    home: 'https://www.swpc.noaa.gov',
    every: Duration(minutes: 30),
    limits: 'Las previsiones a 3 días fallan a menudo en intensidad y hora.',
  );

  @override
  List<Indicator> get indicators => const [geomagnetic];

  @override
  Future<SourceResult> fetch(JsonFetcher net, SourceContext c) async {
    final now = c.now;
    final json = await net.get(Feeds.swpcUri);
    final items = Feeds.parseSwpc(json, now);
    final scale = Feeds.swpcScale(json, 'G').toDouble();
    return SourceResult(items: stamp(items, now), points: [point(geomagnetic.id, scale, now)]);
  }
}

class GdeltSource extends IntelSource {
  GdeltSource({this.gap = const Duration(seconds: 6)});

  /// GDELT pide 5 s entre llamadas.
  final Duration gap;

  static const pulse = Indicator(
    id: 'gdelt.conflict_pulse',
    name: 'Noticias de conflicto frente a lo normal',
    layer: IntelLayer.geopolitics,
    unit: '×',
    minChange: 0.3,
    // GDELT ya lo compara con sus 3 días: no se vigila dos veces.
    watch: false,
  );

  @override
  final info = const SourceInfo(
    id: 'gdelt',
    name: 'GDELT · prensa mundial',
    layer: IntelLayer.geopolitics,
    kind: SourceKind.aggregator,
    license: 'Uso libre con atribución',
    attribution: 'The GDELT Project',
    home: 'https://www.gdeltproject.org',
    limits: 'Mide cuánto se habla, no si es verdad; palabras clave en inglés, con ruido.',
  );

  @override
  List<Indicator> get indicators => const [pulse];

  @override
  Future<SourceResult> fetch(JsonFetcher net, SourceContext c) async {
    final now = c.now;
    List<WorldHeadline>? headlines;
    String? error;
    try {
      headlines = Feeds.parseGdeltHeadlines(await net.get(Feeds.gdeltHeadlinesUri())).take(15).toList();
    } catch (e) {
      error = FeedError.textOf(e);
    }
    if (gap > Duration.zero) await Future<void>.delayed(gap);
    WorldPulse? measured;
    var hasPulse = false;
    try {
      measured = Feeds.pulseOf(Feeds.parseGdeltVolume(await net.get(Feeds.gdeltVolumeUri())));
      hasPulse = true;
    } catch (e) {
      error ??= FeedError.textOf(e);
    }
    if (headlines == null && !hasPulse) throw FeedError(error ?? 'Sin datos');
    return SourceResult(
      items: stamp([?Feeds.pulseItem(measured, now)], now),
      points: [if (measured != null) point(pulse.id, measured.ratio, now)],
      headlines: headlines,
      pulse: measured,
      hasPulse: hasPulse,
      count: headlines?.length,
      warning: error,
      keepPreviousItems: !hasPulse,
    );
  }
}

class MeteoAlarmSource extends IntelSource {
  @override
  final info = const SourceInfo(
    id: 'meteoalarm',
    name: 'MeteoAlarm · avisos de tu país',
    layer: IntelLayer.local,
    kind: SourceKind.official,
    license: 'Datos de los servicios meteorológicos nacionales; uso libre citando la fuente',
    attribution: 'MeteoAlarm (EUMETNET) y el servicio meteorológico nacional',
    home: 'https://www.meteoalarm.org',
    every: Duration(hours: 1),
    limits: 'Todo el país, no solo tu zona: los naranjas lejanos no notifican. Solo países europeos.',
  );

  static String yellowId(String cc) => 'meteoalarm.yellow.$cc';
  static String severeId(String cc) => 'meteoalarm.severe.$cc';

  @override
  Indicator? describe(String indicatorId) {
    final parts = indicatorId.split('.');
    if (parts.length != 3 || parts.first != 'meteoalarm') return null;
    final yellow = parts[1] == 'yellow';
    return Indicator(
      id: indicatorId,
      name: yellow ? 'Avisos amarillos en tu país' : 'Avisos naranja o rojo en tu país',
      layer: IntelLayer.local,
      unit: 'avisos',
      region: parts[2],
      minChange: yellow ? 3 : 1,
    );
  }

  @override
  bool appliesTo(SourceContext c) => c.countryCode != null && Feeds.meteoalarmUri(c.countryCode!) != null;

  @override
  Future<SourceResult> fetch(JsonFetcher net, SourceContext c) async {
    final cc = c.countryCode!.toLowerCase();
    final parsed = Feeds.parseMeteoalarm(await net.get(Feeds.meteoalarmUri(cc)!), cc, c.now);
    return SourceResult(
      items: stamp(parsed.items, c.now),
      points: [
        point(yellowId(cc), parsed.yellow.toDouble(), c.now),
        point(severeId(cc), parsed.items.length.toDouble(), c.now),
      ],
    );
  }
}

class EmscSource extends IntelSource {
  static const near = Indicator(
    id: 'emsc.quakes_near_72h',
    name: 'Sismos M2,5+ a menos de 670 km en 3 días',
    layer: IntelLayer.local,
    unit: 'sismos',
    minChange: 3,
  );

  @override
  final info = const SourceInfo(
    id: 'emsc',
    name: 'EMSC · sismos cerca de ti',
    layer: IntelLayer.local,
    kind: SourceKind.scientific,
    license: 'CC-BY 4.0',
    attribution: 'Centro Sismológico Euromediterráneo (EMSC-CSEM)',
    home: 'https://www.emsc-csem.org',
    limits: 'Primeras estimaciones automáticas; magnitud y lugar se revisan en horas.',
  );

  @override
  List<Indicator> get indicators => const [near];

  @override
  bool appliesTo(SourceContext c) => c.here != null;

  @override
  Future<SourceResult> fetch(JsonFetcher net, SourceContext c) async {
    final items = Feeds.parseEmsc(await net.get(Feeds.emscUri(c.here!, c.now)), c.here);
    return SourceResult(items: stamp(items, c.now), points: [point(near.id, items.length.toDouble(), c.now)]);
  }
}
