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

/// Una fuente del vigía. Añadir una fuente = una clase nueva y una línea en
/// [defaultSources]; el módulo no la conoce por su nombre.
abstract class IntelSource {
  SourceInfo get info;

  /// Indicadores que mide (para la historia y la detección de anomalías).
  List<Indicator> get indicators => const [];

  Future<SourceResult> fetch(JsonFetcher net, DateTime now);

  /// Ayuda: un punto de un indicador de esta fuente, recogido ahora.
  IndicatorPoint point(String indicatorId, double value, DateTime now, {DateTime? at}) =>
      IndicatorPoint(indicatorId: indicatorId, at: at ?? now, value: value, sourceId: info.id, collectedAt: now);

  List<WorldItem> stamp(List<WorldItem> items, DateTime now) => [for (final i in items) i.copyWith(collectedAt: now)];
}

/// Fuentes de la capa mundial, en el orden en que se enseñan.
List<IntelSource> defaultSources({Duration gdeltGap = const Duration(seconds: 6)}) => [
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
  Future<SourceResult> fetch(JsonFetcher net, DateTime now) async {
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
  Future<SourceResult> fetch(JsonFetcher net, DateTime now) async {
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
  Future<SourceResult> fetch(JsonFetcher net, DateTime now) async =>
      SourceResult(items: stamp(Feeds.parseEonet(await net.get(Feeds.eonetUri)), now));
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
  Future<SourceResult> fetch(JsonFetcher net, DateTime now) async {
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
  Future<SourceResult> fetch(JsonFetcher net, DateTime now) async {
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
