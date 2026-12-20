/// Las dimensiones nuevas del centro de inteligencia (PLAN_MAESTRO.md, 3.2):
/// tecnología, IA y empleo; recursos, energía y suministro; ciber; espacio;
/// y mercados de predicción (segunda opinión, nunca disparan alertas).
///
/// Un solo evento ([DimensionsBoard]) lleva las cinco: la pizarra guarda el
/// último de cada tipo, y cinco eventos del mismo tipo se pisarían.
library;

import 'events.dart';
import 'watch.dart';

/// Estado de un indicador frente a su umbral.
enum IndicatorState {
  normal('Normal'),
  watch('Vigilar'),
  alert('Alerta'),
  unknown('Sin dato');

  const IndicatorState(this.label);
  final String label;
}

/// Una medida con su umbral, tendencia y fuente.
class DimIndicator {
  const DimIndicator({
    required this.id,
    required this.label,
    required this.state,
    this.value,
    this.unit = '',
    this.threshold,
    this.change,
    this.source = '',
    this.url,
    this.note = '',
    this.at,
  });
  final String id;
  final String label;
  final IndicatorState state;
  final double? value;
  final String unit;

  /// Umbral a partir del cual se vigila o se alerta (en las mismas unidades).
  final double? threshold;

  /// Cambio frente al periodo anterior (mismas unidades), si se sabe.
  final double? change;
  final String source;
  final String? url;

  /// Qué significa (una frase).
  final String note;
  final DateTime? at;

  String get valueText {
    final v = value;
    if (v == null) return 'sin dato';
    final s = v.abs() >= 100 || v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);
    return unit.isEmpty ? s : '$s $unit';
  }
}

/// Algo destacado de una dimensión: un anuncio, un aviso, un lanzamiento.
class DimItem {
  const DimItem({
    required this.id,
    required this.title,
    required this.at,
    required this.source,
    this.url,
    this.label = '',
    this.detail = '',
    this.weight = 0.5,
    this.countries = const {},
  });
  final String id;
  final String title;
  final DateTime at;
  final String source;
  final String? url;

  /// Etiqueta de procedencia o tipo (p. ej. «Afirmación corporativa»).
  final String label;
  final String detail;

  /// Importancia 0–1 (ordena la lista).
  final double weight;
  final Set<String> countries;
}

/// Una dimensión: sus indicadores y lo destacado.
class DimensionBoard {
  const DimensionBoard({
    required this.dimension,
    this.indicators = const [],
    this.items = const [],
    this.summary = '',
  });
  final Dimension dimension;
  final List<DimIndicator> indicators;
  final List<DimItem> items;

  /// Una frase de estado (la arma el código).
  final String summary;

  IndicatorState get worst => indicators.fold(
    IndicatorState.unknown,
    (w, i) => i.state == IndicatorState.unknown
        ? w
        : w == IndicatorState.unknown || i.state.index > w.index
        ? i.state
        : w,
  );
}

/// Las cinco dimensiones juntas.
class DimensionsBoard extends AppEvent {
  const DimensionsBoard({required super.source, required super.at, required this.boards});
  final Map<Dimension, DimensionBoard> boards;

  DimensionBoard? of(Dimension d) => boards[d];

  /// Las que cubre esta parte, en orden de pantalla.
  static const covered = [Dimension.tech, Dimension.resources, Dimension.cyber, Dimension.space, Dimension.markets];

  @override
  bool get keepHistory => false;
}
