import 'events.dart';

/// Tensión social en tu país (y tu ciudad): manifestaciones, huelgas,
/// altercados y disturbios. Se mide con datos de grupo, nunca de personas:
/// cuánto se convoca, cuánto se habla de choques, qué fechas se anuncian,
/// qué hay en las vías del tren, el nivel de amenaza oficial y el tiempo.
/// Cada factor dice de qué teoría sale y en qué se apoya.

/// Escalera de una ola de protesta, de menos a más. No todas las olas suben
/// todos los peldaños: la mayoría se quedan en convocatorias y marchas.
enum TensionStage {
  calm('Calma', 'Nada fuera de lo normal en la calle ni en las redes.'),
  grievance('Malestar', 'Hay motivos de queja (precios, reformas, recortes), pero poca movilización.'),
  calls('Convocatorias', 'Se anuncian fechas, se reparten llamamientos: la protesta se está organizando.'),
  mobilized('Movilización', 'Huelgas o marchas en curso o inminentes: afecta a transporte y servicios.'),
  clashes('Choques', 'Se habla de enfrentamientos con la policía, gases o detenciones.'),
  riots('Disturbios extendidos', 'Choques varios días o en varios sitios: evita las zonas afectadas.');

  const TensionStage(this.label, this.description);
  final String label;
  final String description;
}

/// Un factor de la tensión, con la teoría que lo explica.
class TensionFactor {
  const TensionFactor({
    required this.id,
    required this.label,
    required this.score,
    required this.detail,
    required this.theory,
    this.sources = const [],
  });
  final String id;
  final String label;

  /// 0–1.
  final double score;

  /// Qué se ha visto, con cifras.
  final String detail;

  /// Por qué importa (qué dice la investigación).
  final String theory;
  final List<SourceRef> sources;
}

/// Una publicación pública que alimenta la medida (sin guardar quién la
/// escribió: solo el texto, la hora y el enlace).
class TensionPost {
  const TensionPost({required this.text, required this.at, required this.url, required this.source, this.tags = const {}});
  final String text;
  final DateTime at;
  final String url;

  /// «Bluesky», «Telegram · canal», «Bluesky · vigía».
  final String source;

  /// protest, strike, violence, trigger.
  final Set<String> tags;
}

/// Una fecha con riesgo: anunciada en redes o en el tren, o que se repite
/// cada año.
class TensionDate {
  const TensionDate({required this.day, required this.what, required this.origin, this.mentions = 1});
  final DateTime day;
  final String what;

  /// «Anunciada», «Cada año», «Aviso del tren».
  final String origin;
  final int mentions;
}

/// Riesgo de altercados en un día (0 nada especial – 4 muy alto) y por qué.
class TensionDay {
  const TensionDay({required this.day, required this.risk, this.why = const []});
  final DateTime day;
  final int risk;
  final List<String> why;

  static const labels = ['Normal', 'Atención', 'Tenso', 'Alto', 'Muy alto'];
  String get label => labels[risk.clamp(0, 4)];
}

/// Un episodio pasado de tu ciudad: qué lo encendió, qué pasó y qué enseña.
class TensionPrecedent {
  const TensionPrecedent({
    required this.when,
    required this.title,
    required this.trigger,
    required this.happened,
    required this.lesson,
    required this.url,
    this.keywords = const [],
  });
  final String when;
  final String title;
  final String trigger;
  final String happened;
  final String lesson;
  final String url;

  /// Palabras que, si aparecen hoy, lo hacen relevante.
  final List<String> keywords;
}

/// Informe de tensión social de tu país.
class TensionReport extends AppEvent {
  const TensionReport({
    required super.source,
    required super.at,
    required this.country,
    required this.countryName,
    required this.level,
    required this.score,
    required this.stage,
    required this.headline,
    this.factors = const [],
    this.days = const [],
    this.dates = const [],
    this.posts = const [],
    this.places = const {},
    this.precedents = const [],
    this.threatLevel,
    this.advice = const [],
  });
  final String country;
  final String countryName;

  /// 0 calma – 4 muy alta.
  final int level;
  final double score;
  final TensionStage stage;
  final String headline;
  final List<TensionFactor> factors;

  /// Los próximos siete días.
  final List<TensionDay> days;
  final List<TensionDate> dates;

  /// Lo que más se está diciendo (las más recientes primero).
  final List<TensionPost> posts;

  /// Sitios de la ciudad que más se mencionan, con su número de menciones.
  final Map<String, int> places;
  final List<TensionPrecedent> precedents;

  /// Nivel de amenaza terrorista oficial (1–4), si se pudo leer.
  final int? threatLevel;
  final List<String> advice;

  static const levels = ['Calma', 'Atención', 'Tensión', 'Alta', 'Muy alta'];
  String get levelLabel => levels[level.clamp(0, 4)];

  @override
  bool get keepHistory => false;
}
