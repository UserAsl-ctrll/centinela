/// Voces de todas las partes: qué dice cada bloque (UE y OTAN, EE. UU.,
/// Rusia, China, Irán, Turquía, India, mundo árabe, América Latina, África,
/// Asia-Pacífico) sobre los mismos temas, con el mismo espacio para cada uno
/// y con su procedencia a la vista.
///
/// La neutralidad no sale de promediar: sale de enseñar a todos, decir quién
/// habla (un gobierno, una agencia estatal, un medio público, uno
/// independiente) y señalar lo que cada uno calla.
library;

import 'countries.dart';
import 'events.dart';
import 'watch.dart';

/// Un titular de un bloque.
class VoiceItem {
  const VoiceItem({
    required this.sourceId,
    required this.sourceName,
    required this.bloc,
    required this.kind,
    required this.reliability,
    required this.title,
    required this.at,
    this.summary = '',
    this.url,
    this.lang = 'en',
  });
  final String sourceId;
  final String sourceName;
  final Bloc bloc;
  final WatchSourceKind kind;
  final Reliability reliability;
  final String title;
  final String summary;
  final String? url;
  final String lang;
  final DateTime at;

  /// Quién habla, en palabras: "Gobierno", "Agencia estatal", "Medio público"…
  String get voice => VoiceLabels.of(kind, sourceId);
}

/// Lo que dice un bloque sobre un tema (como mucho [VoiceTopic.perBloc]
/// titulares, para que nadie ocupe más que nadie).
class VoiceSlot {
  const VoiceSlot({required this.bloc, required this.items, this.omits = const []});
  final Bloc bloc;
  final List<VoiceItem> items;

  /// Países u organizaciones que nombran los demás bloques y este no.
  final List<String> omits;
}

/// Un tema del que hablan al menos dos bloques.
class VoiceTopic {
  const VoiceTopic({
    required this.id,
    required this.label,
    required this.headline,
    required this.slots,
    required this.firstAt,
    required this.lastAt,
    this.entities = const [],
    this.score = 0,
  });
  final String id;

  /// Nombre corto del tema (países y organizaciones, en español).
  final String label;

  /// El titular más representativo (de cualquier bloque).
  final String headline;

  /// Un hueco por bloque que habla de ello, en el orden fijo de [Bloc].
  final List<VoiceSlot> slots;
  final DateTime firstAt;
  final DateTime lastAt;

  /// Entidades del tema (ISO2 o nombre de organización).
  final List<String> entities;
  final double score;

  static const perBloc = 3;

  Set<Bloc> get blocs => {for (final s in slots) s.bloc};

  /// Bloques que NO hablan de este tema (entre los que tenemos fuentes).
  List<Bloc> silent(Iterable<Bloc> covered) => [
    for (final b in Bloc.values)
      if (covered.contains(b) && !blocs.contains(b)) b,
  ];
}

class VoicesBoard extends AppEvent {
  const VoicesBoard({
    required super.source,
    required super.at,
    required this.topics,
    required this.volume,
    required this.sources,
  });

  /// Del tema con más bloques al que menos.
  final List<VoiceTopic> topics;

  /// Titulares por bloque en las últimas 48 h: enseña la asimetría (unos
  /// publican mucho más que otros; por eso cada bloque tiene el mismo hueco).
  final Map<Bloc, int> volume;

  /// Las fuentes que se escuchan, con bloque y fiabilidad.
  final List<IntelSource> sources;

  Set<Bloc> get covered => {for (final s in sources) s.bloc};

  @override
  bool get keepHistory => false;
}

/// Etiquetas de procedencia, iguales para todos los bloques.
abstract final class VoiceLabels {
  /// Agencias o medios bajo control o financiación estatal directa.
  static const stateMedia = {
    'tass', 'cgtn', 'china-org', 'ecns', 'mehr', 'tehrantimes', 'bbc', 'dw', 'france24', 'aljazeera',
  };

  /// Medios públicos con independencia editorial reconocida (BBC, DW, France 24).
  static const publicService = {'bbc', 'dw', 'france24'};

  static String of(WatchSourceKind kind, String sourceId) {
    if (kind == WatchSourceKind.official) return 'Gobierno';
    if (kind == WatchSourceKind.thinkTank) return 'Centro de análisis';
    if (publicService.contains(sourceId)) return 'Medio público';
    if (stateMedia.contains(sourceId)) return kind == WatchSourceKind.agency ? 'Agencia estatal' : 'Medio estatal';
    return kind == WatchSourceKind.agency ? 'Agencia' : 'Medio';
  }

  /// Por qué la fiabilidad de una fuente oficial no es "verdad".
  static const officialNote =
      'Una fuente oficial es fiable para saber qué dice ese gobierno, no para saber si es verdad.';
}

/// Nombre en español de una entidad (ISO2 o organización).
String voiceEntityName(String e) => e.length == 2 && e.toUpperCase() == e ? (Countries.byCode(e)?.name ?? e) : e;
