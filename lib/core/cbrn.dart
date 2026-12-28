/// Radiación, química y biológica: **detección y aviso oficial**, nunca
/// predicción.
///
/// - Radiación: cada estación se compara con su propia normalidad. Una sola
///   estación alta no dice nada (lluvia, avería, obras). Hacen falta varias
///   vecinas, dos lecturas seguidas y que la lluvia no lo explique.
/// - Química y biológica: no hay sensores públicos en tiempo real. Solo se
///   repite lo que dice una autoridad.
/// - Sin lecturas recientes se dice «sin datos», nunca «normal».
library;

import 'events.dart';

enum RadiationState {
  normal('Normal', 'Las estaciones que vemos cerca de ti miden lo de siempre.'),
  elevated('Elevado y confirmado por varias', 'Varias estaciones vecinas miden más de lo suyo y la lluvia no lo explica.'),
  noData('Sin datos', 'No llegan lecturas recientes de cerca de ti: no sabemos cómo está.');

  const RadiationState(this.label, this.meaning);
  final String label;
  final String meaning;
}

/// Una estación de medida de radiación gamma del ambiente.
class RadStation {
  const RadStation({
    required this.id,
    required this.network,
    required this.name,
    required this.country,
    required this.lat,
    required this.lon,
    required this.nsv,
    required this.at,
    this.usual,
    this.limit,
    this.high = false,
    this.km,
  });
  final String id;

  /// Red que la mantiene («Telerad», «BfS», «STUK»).
  final String network;
  final String name;
  final String country;
  final double lat;
  final double lon;

  /// Última lectura, en nanosieverts por hora.
  final int nsv;
  final DateTime at;

  /// Lo suyo de siempre (null: aún lo estamos aprendiendo).
  final int? usual;

  /// A partir de aquí se sale de lo suyo.
  final int? limit;

  /// Por encima de su límite en la última lectura.
  final bool high;

  /// Distancia a ti.
  final double? km;
}

/// Un grupo de estaciones vecinas por encima de lo suyo.
class RadCluster {
  const RadCluster({
    required this.id,
    required this.place,
    required this.country,
    required this.lat,
    required this.lon,
    required this.stations,
    required this.maxNsv,
    required this.usual,
    required this.since,
    required this.at,
    required this.networks,
    this.km,
  });
  final String id;
  final String place;
  final String country;
  final double lat;
  final double lon;
  final int stations;
  final int maxNsv;
  final int usual;
  final DateTime since;
  final DateTime at;
  final Set<String> networks;
  final double? km;
}

enum CbrnKind {
  nuclear('Nuclear o radiológico'),
  chemical('Químico'),
  smoke('Humo'),
  biological('Biológico'),
  other('Otro aviso');

  const CbrnKind(this.label);
  final String label;
}

/// Algo que dice una autoridad u organismo oficial.
class CbrnNotice {
  const CbrnNotice({
    required this.id,
    required this.kind,
    required this.issuer,
    required this.title,
    required this.at,
    this.summary = '',
    this.url,
    this.until,
    this.places = const {},
    this.lat,
    this.lon,
    this.km,
    this.warning = false,
    this.ended = false,
  });
  final String id;
  final CbrnKind kind;
  final String issuer;
  final String title;
  final String summary;
  final DateTime at;
  final DateTime? until;
  final String? url;
  final Set<String> places;
  final double? lat;
  final double? lon;
  final double? km;

  /// Es una alerta que pide protegerse (no un comunicado informativo).
  final bool warning;

  /// La autoridad lo ha dado por terminado o ha caducado.
  final bool ended;
}

enum CostlyKind {
  travel('Consejo de viaje'),
  airspace('Espacio aéreo'),
  shipping('Seguro marítimo de guerra');

  const CostlyKind(this.label);
  final String label;
}

/// Una decisión que le cuesta algo a quien la toma: por eso dice más que una
/// declaración.
class CostlyMove {
  const CostlyMove({
    required this.id,
    required this.kind,
    required this.issuer,
    required this.title,
    required this.at,
    this.detail = '',
    this.places = const {},
    this.url,
    this.up,
  });
  final String id;
  final CostlyKind kind;
  final String issuer;
  final String title;
  final String detail;
  final DateTime at;
  final Set<String> places;
  final String? url;

  /// true: más grave; false: menos; null: ha cambiado y no sabemos hacia dónde.
  final bool? up;
}

/// Lo que enseña la pantalla «Radiación y riesgo químico».
class CbrnBoard extends AppEvent {
  const CbrnBoard({
    required super.source,
    required super.at,
    required this.radiation,
    this.note = '',
    this.nearby = const [],
    this.clusters = const [],
    this.notices = const [],
    this.moves = const [],
    this.silent = const [],
    this.stationsAlive = 0,
    this.learning = false,
    this.usesLocation = false,
  });

  /// Cómo está cerca de ti.
  final RadiationState radiation;

  /// Matiz en una frase (lluvia, una estación suelta, redes que no responden).
  final String note;

  /// Las estaciones con lectura reciente más cercanas.
  final List<RadStation> nearby;

  /// Subidas confirmadas en cualquier sitio que vigilamos.
  final List<RadCluster> clusters;

  /// Avisos y comunicados oficiales de los últimos siete días.
  final List<CbrnNotice> notices;

  /// Consejos de viaje, espacio aéreo y seguros que han cambiado.
  final List<CostlyMove> moves;

  /// Fuentes que ahora mismo no responden.
  final List<String> silent;

  /// Estaciones con lectura reciente en todas las redes.
  final int stationsAlive;

  /// Aún se aprende lo normal de las estaciones cercanas (unos dos días).
  final bool learning;

  /// Se mide desde tu posición (si no, desde el centro de tu país).
  final bool usesLocation;

  /// Lo normal en la naturaleza, para comparar (Oficina Federal alemana de
  /// Protección Radiológica: de 50 a 200 nSv/h según el terreno).
  static const naturalLow = 50;
  static const naturalHigh = 200;

  static const blindSpots = [
    'No existe una red pública de detección química en tiempo real. Una nube tóxica solo la conocemos si la '
        'autoridad avisa.',
    'Tampoco hay sensores públicos de agentes biológicos: los brotes se conocen días o semanas después.',
    'Una fuga radiactiva débil puede no notarse en estas estaciones. «Normal» quiere decir normal en las que vemos.',
    'Las lecturas llegan una vez por hora: esto detecta cuando ya ha pasado, no antes.',
    'No vemos las estaciones de Francia ni de Países Bajos: no hemos encontrado datos abiertos que podamos usar.',
  ];

  @override
  bool get keepHistory => false;
}
