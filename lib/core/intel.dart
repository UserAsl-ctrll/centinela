/// Modelo común del motor de inteligencia (la «ontología» de Centinela).
///
/// Todas las capas y motores hablan con estas piezas: así una fuente nueva
/// solo tiene que traducir sus datos a ellas, y los motores (cambios,
/// anomalías, correlación, impacto local) no saben de qué fuente vienen.
library;

/// Capa de inteligencia (A–I del diseño).
enum IntelLayer {
  geopolitics('A', 'Geopolítica'),
  economy('B', 'Economía'),
  social('C', 'Sociedad'),
  security('D', 'Defensa y seguridad'),
  logistics('E', 'Logística'),
  energy('F', 'Energía'),
  infrastructure('G', 'Infraestructura'),
  environment('H', 'Desastres y clima'),
  local('I', 'Local');

  const IntelLayer(this.letter, this.label);
  final String letter;
  final String label;
}

/// Grado de verificación (A–E). Nunca se cuentan como independientes dos
/// datos con el mismo origen (mismo teletipo, misma agencia).
enum Verification {
  /// A: fuente oficial o evidencia sólida.
  confirmed('A', 'Confirmado', 'Fuente oficial o evidencia sólida'),

  /// B: dos o más fuentes independientes coinciden.
  corroborated('B', 'Corroborado', 'Varias fuentes independientes coinciden'),

  /// C: dato provisional (primeras estimaciones, cifras que se revisan).
  provisional('C', 'Provisional', 'Dato provisional que puede revisarse'),

  /// D: una sola fuente no oficial.
  unverified('D', 'Sin verificar', 'Una sola fuente no oficial'),

  /// E: hay fuentes que lo contradicen o huele a desinformación.
  disputed('E', 'Contradictorio', 'Hay fuentes que lo contradicen');

  const Verification(this.letter, this.label, this.meaning);
  final String letter;
  final String label;
  final String meaning;
}

/// Qué tipo de afirmación es. La interfaz las pinta distinto para no
/// presentar nunca una posibilidad como si fuera un hecho.
enum Claim {
  /// Algo que ha pasado o está pasando.
  fact('Hecho'),

  /// Una medida que se sale de lo normal: puede anticipar algo, o no.
  signal('Indicio'),

  /// Una explicación posible que el sistema propone.
  hypothesis('Hipótesis'),

  /// Una previsión publicada por una fuente (no por Centinela).
  forecast('Previsión');

  const Claim(this.label);
  final String label;
}

/// Tipo de fuente: pesa en la verificación por defecto.
enum SourceKind { official, scientific, press, aggregator }

/// Un indicador que se mide en el tiempo (precio, recuento, escala…).
class Indicator {
  const Indicator({
    required this.id,
    required this.name,
    required this.layer,
    required this.unit,
    this.region,
    this.higherIsWorse = true,
    this.minChange = 1,
    this.watch = true,
  });

  /// Estable: `fuente.medida[.región]`, p. ej. `usgs.quakes_m45_24h`.
  final String id;
  final String name;
  final IntelLayer layer;
  final String unit;

  /// Código ISO del país o región; null = mundial.
  final String? region;

  /// Hacia dónde empeora (para detectar deterioros, no solo cambios).
  final bool higherIsWorse;

  /// El cambio más pequeño que importa, en su unidad: evita que un indicador
  /// casi siempre igual (p. ej. 1 desastre activo) salte por una unidad.
  final double minChange;

  /// false = la fuente ya lo compara con lo normal (no se vigila dos veces).
  final bool watch;
}

/// Un valor de un indicador en un momento, con su procedencia.
class IndicatorPoint {
  const IndicatorPoint({
    required this.indicatorId,
    required this.at,
    required this.value,
    required this.sourceId,
    required this.collectedAt,
  });
  final String indicatorId;

  /// Momento al que se refiere el valor (no cuándo se descargó).
  final DateTime at;
  final double value;
  final String sourceId;
  final DateTime collectedAt;
}
