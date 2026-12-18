import '../../core/events.dart';

/// Indicadores que el Vigía mide en cada vuelta para saber qué es "lo normal"
/// y notar cuándo algo se sale (ver [Anomaly]). Solo recuentos de fuentes
/// oficiales o científicas: nada de personas ni de movimientos.
abstract final class Indicators {
  static const quakes = Indicator(
    id: 'usgs.quakes_m45_24h',
    name: 'Terremotos M4,5+ en el mundo (24 h)',
    layer: IntelLayer.environment,
    unit: '',
    minChange: 3,
  );

  static const disasters = Indicator(
    id: 'gdacs.orange_red',
    name: 'Desastres en alerta naranja o roja',
    layer: IntelLayer.environment,
    unit: '',
    minChange: 1,
  );

  static const wildfires = Indicator(
    id: 'eonet.wildfires',
    name: 'Incendios activos vistos por satélite',
    layer: IntelLayer.environment,
    unit: '',
    minChange: 5,
  );

  static const all = [quakes, disasters, wildfires];

  /// Fuente de la que sale cada indicador: solo se mide si respondió.
  static String feedOf(Indicator i) => i.id.split('.').first;

  /// Valor de cada indicador con los sucesos de esta vuelta.
  static double measure(Indicator i, List<WorldItem> items) => switch (i.id) {
    'usgs.quakes_m45_24h' => items.where((x) => x.feed == 'usgs').length.toDouble(),
    'gdacs.orange_red' => items.where((x) => x.feed == 'gdacs' && x.level.index >= WorldLevel.high.index).length.toDouble(),
    'eonet.wildfires' => items.where((x) => x.feed == 'eonet' && x.hazard == WorldHazard.wildfire).length.toDouble(),
    _ => 0,
  };

  /// Cuánto fiarse de cada fuente por defecto (A–E).
  static Verification verificationOf(String feed) => switch (feed) {
    // Prensa: muchas noticias no hacen un hecho.
    'gdelt' || 'home' => Verification.unverified,
    // Un punto caliente del satélite puede ser una quema agrícola o una fábrica.
    'firms' => Verification.provisional,
    // Lo que se apuesta no es lo que pasa.
    'poly' => Verification.unverified,
    // Medidas de Centinela sobre datos públicos: indicios.
    'kev' || 'wiki' || 'ioda' || 'adsb' || 'sky' || 'ships' => Verification.provisional,
    _ => Verification.confirmed,
  };

  static IntelLayer layerOf(WorldItem i) => switch (i.feed) {
    'state' || 'poly' => IntelLayer.geopolitics,
    'easa' => IntelLayer.security,
    'gdelt' => IntelLayer.social,
    _ => i.hazard == WorldHazard.unrest ? IntelLayer.social : i.layer,
  };
}
