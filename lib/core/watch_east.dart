/// Flanco Este (Europa–Rusia): el tablero que separa el ruido híbrido de
/// siempre de un cambio de verdad.
///
/// Siete dimensiones, cada una con su valor de hoy, lo normal de los últimos
/// 90 días, el percentil y la tendencia. Un cambio de régimen es estar por
/// encima del percentil 95 al menos dos días seguidos, o un hecho con daños
/// confirmado por dos fuentes oficiales. Al lado, la cronología de incidentes
/// con quién afirma qué y cuánto está atribuido.
library;

import 'events.dart';
import 'watch.dart';

/// Las dimensiones del flanco. [act]: hechos (pesan más que palabras).
enum EastDim {
  sabotage('Sabotaje e incendios', 'Explosiones, incendios provocados y daños en infraestructuras', act: true),
  incursion('Incursiones', 'Drones, misiles o aviones que entran en el espacio aéreo de la UE/OTAN', act: true),
  gnss('Interferencia GPS', 'Aviones con la precisión de navegación degradada sobre el Báltico y el Mar Negro', act: true),
  seabed('Cables y barcos', 'Daños a cables o gasoductos y barcos casi parados encima', act: true),
  military('Postura militar', 'Movimientos de tropas, maniobras, aviones militares de apoyo', act: true),
  cyber('Ciber', 'Ataques informáticos contra Estados del flanco', act: true),
  rhetoric('Amenazas y declaraciones', 'Advertencias, ultimátums, «objetivos legítimos»', act: false);

  const EastDim(this.label, this.what, {required this.act});
  final String label;
  final String what;
  final bool act;
}

/// Cómo está una dimensión frente a su historia.
enum EastState {
  calm('Tranquilo'),
  chronic('Lo de siempre'),
  elevated('Por encima de lo normal'),
  regime('Cambio de régimen');

  const EastState(this.label);
  final String label;
}

class EastIndicator {
  const EastIndicator({
    required this.dim,
    required this.value,
    required this.state,
    required this.unit,
    this.baseline,
    this.p95,
    this.percentile,
    this.trend7,
    this.trend30,
    this.days = 0,
    this.detail = '',
  });
  final EastDim dim;

  /// Hoy (recuento de incidentes, o % de aviones con GPS degradado).
  final double value;
  final EastState state;
  final String unit;

  /// Mediana de los 90 días anteriores (null si aún no hay historia).
  final double? baseline;
  final double? p95;

  /// Percentil de hoy frente a esos 90 días (0–100).
  final double? percentile;

  /// Últimos 7 días frente a los 7 anteriores (1 = igual).
  final double? trend7;

  /// Últimos 30 días frente a los 60 anteriores (por día).
  final double? trend30;

  /// Días con dato en la línea base (con menos de 14 no hay "régimen").
  final int days;
  final String detail;
}

/// Cuánto está atribuido un incidente.
enum EastAttribution {
  official('Atribuido oficialmente'),
  pattern('Encaja en el patrón'),
  unknown('Sin atribuir');

  const EastAttribution(this.label);
  final String label;
}

class EastIncident {
  const EastIncident({
    required this.id,
    required this.at,
    required this.country,
    required this.dim,
    required this.type,
    required this.title,
    required this.sourceId,
    required this.source,
    this.url,
    this.claimantBloc = Bloc.intl,
    this.official = false,
    this.attribution = EastAttribution.unknown,
    this.blamed,
    this.damage = false,
    this.sources = 1,
    this.officialSources = 0,
  });
  final String id;
  final DateTime at;

  /// ISO2 del país donde ocurre.
  final String country;
  final EastDim dim;
  final EventType type;
  final String title;
  final String sourceId;

  /// Quién lo cuenta (nombre de la fuente).
  final String source;
  final String? url;
  final Bloc claimantBloc;

  /// Lo cuenta una fuente oficial.
  final bool official;
  final EastAttribution attribution;

  /// A quién se señala, si se señala a alguien (p. ej. «Rusia»).
  final String? blamed;
  final bool damage;

  /// Fuentes distintas que lo cuentan (y de ellas, oficiales).
  final int sources;
  final int officialSources;

  /// Hecho con daños confirmado: oficial y al menos dos fuentes.
  bool get confirmed => damage && officialSources >= 1 && sources >= 2;

  EastIncident copyWith({int? sources, int? officialSources, EastAttribution? attribution, String? blamed, bool? damage}) =>
      EastIncident(
        id: id,
        at: at,
        country: country,
        dim: dim,
        type: type,
        title: title,
        sourceId: sourceId,
        source: source,
        url: url,
        claimantBloc: claimantBloc,
        official: official,
        attribution: attribution ?? this.attribution,
        blamed: blamed ?? this.blamed,
        damage: damage ?? this.damage,
        sources: sources ?? this.sources,
        officialSources: officialSources ?? this.officialSources,
      );

  Map<String, Object?> toJson() => {
    'id': id,
    'at': at.toIso8601String(),
    'c': country,
    'd': dim.name,
    't': type.name,
    'ti': title,
    's': sourceId,
    'sn': source,
    'u': ?url,
    'b': claimantBloc.name,
    'o': official,
    'a': attribution.name,
    'bl': ?blamed,
    'dm': damage,
    'n': sources,
    'no': officialSources,
  };

  static EastIncident? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse('${j['at']}');
    final dim = EastDim.values.where((d) => d.name == j['d']).firstOrNull;
    final type = EventType.values.where((t) => t.name == j['t']).firstOrNull;
    if (at == null || dim == null || type == null) return null;
    return EastIncident(
      id: '${j['id']}',
      at: at,
      country: '${j['c']}',
      dim: dim,
      type: type,
      title: '${j['ti']}',
      sourceId: '${j['s']}',
      source: '${j['sn']}',
      url: j['u'] as String?,
      claimantBloc: Bloc.values.where((b) => b.name == j['b']).firstOrNull ?? Bloc.intl,
      official: j['o'] == true,
      attribution: EastAttribution.values.where((a) => a.name == j['a']).firstOrNull ?? EastAttribution.unknown,
      blamed: j['bl'] as String?,
      damage: j['dm'] == true,
      sources: (j['n'] as num?)?.toInt() ?? 1,
      officialSources: (j['no'] as num?)?.toInt() ?? 0,
    );
  }
}

class EastFlankBoard extends AppEvent {
  const EastFlankBoard({required super.source, required super.at, required this.indicators, this.incidents = const []});

  /// Una por dimensión, en el orden de [EastDim].
  final List<EastIndicator> indicators;

  /// Últimos 30 días, lo más reciente primero.
  final List<EastIncident> incidents;

  EastIndicator? of(EastDim d) => indicators.where((i) => i.dim == d).firstOrNull;

  /// El peor estado del tablero.
  EastState get worst =>
      indicators.fold(EastState.calm, (w, i) => i.state.index > w.index ? i.state : w);

  /// Países de la UE y la OTAN en primera línea (los que interesan para las
  /// alertas): del Ártico al Mar Negro, más Alemania.
  static const frontline = {'NO', 'FI', 'SE', 'EE', 'LV', 'LT', 'PL', 'DE', 'DK', 'SK', 'HU', 'RO', 'BG', 'MD', 'CZ'};

  /// Todo lo que entra en el flanco (más Rusia, Bielorrusia y Ucrania).
  static const countries = {...frontline, 'RU', 'BY', 'UA'};

  /// Lo que este tablero no ve (dicho claro).
  static const blindSpots = [
    'Movimientos de tropas sin fuente pública: sin satélite de pago ni fuentes humanas, solo vemos lo que se publica.',
    'Barcos con el AIS apagado: los que quieren pasar desapercibidos no emiten. Y los barcos solo se miran en el golfo de Finlandia.',
    'Ataques informáticos que nadie denuncia en público.',
    'Atribución: casi nunca hay pruebas públicas; «encaja en el patrón» no es «probado».',
  ];

  @override
  bool get keepHistory => false;
}
