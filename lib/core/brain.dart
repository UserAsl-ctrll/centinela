/// La inteligencia de Centinela: lee, compara versiones, busca problemas antes
/// de que pasen y recomienda. La persona no ve modelos ni nombres técnicos:
/// solo «Activar la inteligencia» y lo que sale de ella.
///
/// Reglas de la casa:
/// - Un solo interés: que la persona salga bien parada. Ni partidos, ni
///   bloques, ni ideología. Cada parte cuenta su versión y tiene su interés.
/// - Un dato se da por probado por sus pruebas, no por quién lo dice.
/// - La IA lee, compara, resume, busca y adapta consejos. Las cifras salen de
///   cuentas ([SituationOutlook]) y los avisos, del mostrador.
/// - Todo lo que afirma la IA lleva su fuente. Lo que no la tenga se quita o
///   sale en [SituationAnalysis.unverified].
library;

import 'events.dart';
import 'situation.dart';

// ─────────────────────────────────────────────── Encender la inteligencia ──

enum BrainPhase { off, unsupported, downloading, preparing, ready, working, paused, failed }

/// Orden: activar (elige sola los modelos según el móvil) o apagar.
class BrainActivate extends AppEvent {
  const BrainActivate({required super.source, required super.at, this.on = true, this.onMobileData = false});
  final bool on;
  final bool onMobileData;
}

class BrainState extends AppEvent {
  const BrainState({
    required super.source,
    required super.at,
    required this.phase,
    this.line = '',
    this.progress = 0,
    this.downloadBytes = 0,
    this.lastRun,
    this.readToday = 0,
    this.searchesToday = 0,
    this.analyses = true,
  });
  final BrainPhase phase;

  /// En claro y corta: «Leyendo 214 titulares», «Faltan 300 MB».
  final String line;

  /// 0–100 del total, aunque haya varios modelos.
  final int progress;
  final int downloadBytes;
  final DateTime? lastRun;
  final int readToday;
  final int searchesToday;

  /// En este móvil cabe el modelo que analiza. False: la inteligencia solo
  /// agrupa y busca por significado, y el análisis sale de reglas.
  final bool analyses;

  @override
  bool get keepHistory => false;
}

// ───────────────────────────────────────────────────── Versiones ──

enum ClaimStanding {
  proven('Probado'),
  partly('Probado en parte'),
  unproven('Sin probar'),
  contradicted('Las pruebas lo contradicen');

  const ClaimStanding(this.label);
  final String label;
}

/// Una afirmación con sus pruebas.
class Finding {
  const Finding({required this.text, required this.standing, this.evidence = const [], this.why = ''});
  final String text;
  final ClaimStanding standing;

  /// Ids de [SituationEvidence].
  final List<String> evidence;
  final String why;
}

/// Lo que cuenta una parte, qué gana contándolo y qué hay de verdad.
class SideVersion {
  const SideVersion({
    required this.side,
    required this.says,
    this.interest = '',
    this.omits = '',
    this.claims = const [],
  });

  /// «Rusia», «Ucrania», «Unión Europea», «Estados Unidos», «China»…
  final String side;
  final String says;
  final String interest;

  /// Lo que se calla y otros cuentan con pruebas.
  final String omits;
  final List<Finding> claims;
}

/// Un consejo concreto, con su motivo y de dónde sale.
class Advice {
  const Advice({
    required this.id,
    required this.text,
    required this.why,
    this.urgency = AdviceUrgency.calm,
    this.until,
    this.source = '',
    this.url,
    this.situationId,
    this.threatId,
  });
  final String id;

  /// Empieza por el verbo: «Evita el metro en hora punta».
  final String text;
  final String why;
  final AdviceUrgency urgency;
  final DateTime? until;
  final String source;
  final String? url;
  final String? situationId;
  final String? threatId;
}

enum AdviceUrgency {
  now('Ahora'),
  today('Hoy'),
  week('Esta semana'),
  calm('Sin prisa');

  const AdviceUrgency(this.label);
  final String label;
}

/// El análisis imparcial de una situación.
class SituationAnalysis extends AppEvent {
  const SituationAnalysis({
    required super.source,
    required super.at,
    required this.situationId,
    required this.situationVersion,
    required this.what,
    this.agreed = const [],
    this.disputed = const [],
    this.versions = const [],
    this.matters = '',
    this.next = const [],
    this.advice = const [],
    this.gaps = const [],
    this.evidence = const [],
    this.unverified = const [],
    this.byAi = false,
  });
  final String situationId;
  final int situationVersion;

  /// Qué pasa, en dos o tres frases sin adjetivos.
  final String what;

  /// En lo que coinciden partes enfrentadas, o está probado.
  final List<Finding> agreed;
  final List<Finding> disputed;
  final List<SideVersion> versions;

  /// Por qué te importa a ti.
  final String matters;

  /// Qué puede venir ahora: caminos posibles, sin cifras inventadas.
  final List<String> next;
  final List<Advice> advice;
  final List<String> gaps;

  /// Pruebas nuevas que encontró buscando.
  final List<SituationEvidence> evidence;
  final List<String> unverified;

  /// False: salió de las reglas, sin IA.
  final bool byAi;
}

// ──────────────────────────────────────────────── Amenazas y portada ──

/// Un problema que aún no ha pasado, o que está empezando.
class Threat {
  const Threat({
    required this.id,
    required this.title,
    required this.domain,
    required this.severity,
    required this.stage,
    required this.why,
    this.weakness = '',
    this.outlook,
    this.confidence = Confidence.low,
    this.advice = const [],
    this.evidence = const [],
    this.situationId,
    this.firstAt,
    this.updatedAt,
    this.reach = 0,
    this.noOutlook,
    this.unconfirmed = false,
    this.topics = const {},
  });

  /// Por qué no hay porcentaje (null: lo hay, en [outlook]).
  final String? noOutlook;

  /// Lo propone la inteligencia y aún no lo respaldan dos orígenes.
  final bool unconfirmed;

  /// De qué va, para elegir consejos (ver `CrisisTopic`).
  final Set<String> topics;
  final String id;
  final String title;
  final SituationDomain domain;

  /// 1 molestia, 2 serio, 3 grave: cuánto daño te haría si pasa. No es lo
  /// probable que es.
  final int severity;
  final ThreatStage stage;
  final List<String> why;

  /// El punto débil conocido que lo hace posible («la red va justa en invierno»).
  final String weakness;
  final SituationOutlook? outlook;
  final Confidence confidence;
  final List<Advice> advice;
  final List<SituationEvidence> evidence;
  final String? situationId;
  final DateTime? firstAt;
  final DateTime? updatedAt;

  /// 0 lejos, 1 Europa, 2 tu país.
  final int reach;
}

enum ThreatStage {
  horizon('En el horizonte'),
  building('Tomando forma'),
  active('Ya está pasando');

  const ThreatStage(this.label);
  final String label;
}

class ThreatBoard extends AppEvent {
  const ThreatBoard({required super.source, required super.at, required this.threats});

  /// De la que más te importa a la que menos.
  final List<Threat> threats;
  Threat? of(String id) => threats.where((t) => t.id == id).firstOrNull;

  @override
  bool get keepHistory => false;
}

/// El día de un vistazo: es lo primero que se ve.
class DayDigest extends AppEvent {
  const DayDigest({
    required super.source,
    required super.at,
    required this.line,
    this.happened = const [],
    this.advice = const [],
    this.byAi = false,
  });

  /// Una frase: cómo está el día para ti.
  final String line;

  /// Lo que ha pasado, de tres a cinco cosas.
  final List<DigestItem> happened;

  /// Lo que conviene hacer, de más a menos urgente.
  final List<Advice> advice;
  final bool byAi;

  @override
  bool get keepHistory => false;
}

class DigestItem {
  const DigestItem({required this.text, this.effect = '', this.situationId, required this.at, this.origins = 0});
  final String text;

  /// Qué supone para ti, en pocas palabras.
  final String effect;
  final String? situationId;
  final DateTime at;
  final int origins;
}

// ─────────────────────────────────────────────────── Buscar en la red ──

/// Orden: que la inteligencia busque algo en Internet.
class ResearchRequest extends AppEvent {
  const ResearchRequest({required super.source, required super.at, required this.id, required this.question, this.situationId});
  final String id;
  final String question;
  final String? situationId;
}

class ResearchResult extends AppEvent {
  const ResearchResult({
    required super.source,
    required super.at,
    required this.id,
    required this.question,
    this.answer = '',
    this.findings = const [],
    this.evidence = const [],
    this.queries = const [],
    this.failed,
    this.working = false,
  });
  final String id;
  final String question;
  final String answer;
  final List<Finding> findings;
  final List<SituationEvidence> evidence;

  /// Lo que se buscó, a la vista.
  final List<String> queries;
  final String? failed;
  final bool working;
}

// ─────────────────────────────────────────── Propuestas de la inteligencia ──

/// Un informe público sobre un punto débil (la red eléctrica en invierno, un
/// fallo sin parche, un medicamento que escasea). Lo publica quien lo recoge;
/// la inteligencia lo lee y saca de él, si procede, una [ThreatProposal].
class WeaknessReport extends AppEvent {
  const WeaknessReport({
    required super.source,
    required super.at,
    required this.id,
    required this.title,
    required this.text,
    this.outlet = '',
    this.url,
    this.lang = 'es',
    this.kind = EvidenceKind.press,
    this.domain,
    this.countries = const {},
  });
  final String id;
  final String title;

  /// Lo que dice, recortado.
  final String text;
  final String outlet;
  final String? url;
  final String lang;
  final EvidenceKind kind;
  final SituationDomain? domain;
  final Set<String> countries;
}

/// Un problema posible, todavía sin pasar, sacado de un informe. No es un
/// aviso ni lleva probabilidad: quien arma las amenazas decide qué hacer.
class ThreatProposal extends AppEvent {
  const ThreatProposal({
    required super.source,
    required super.at,
    required this.id,
    required this.title,
    required this.domain,
    required this.weakness,
    required this.quote,
    required this.evidence,
    this.countries = const {},
    this.byAi = false,
  });

  /// Estable: el mismo informe da siempre el mismo id.
  final String id;

  /// Qué podría pasar, corto y sin alarmar.
  final String title;
  final SituationDomain domain;

  /// El punto débil que lo hace posible, en claro.
  final String weakness;

  /// Frase corta copiada del informe, comprobada letra a letra.
  final String quote;
  final List<SituationEvidence> evidence;

  /// Códigos de país (ISO de dos letras).
  final Set<String> countries;
  final bool byAi;
}

/// Qué piensa la inteligencia de un titular dudoso («señal débil»).
class SignalReview extends AppEvent {
  const SignalReview({
    required super.source,
    required super.at,
    required this.situationId,
    required this.strategic,
    this.domain,
    this.why = '',
  });
  final String situationId;
  final bool strategic;
  final SituationDomain? domain;
  final String why;
}

// ───────────────────────────────────────────────── Botón de emergencia ──

class SosContact {
  const SosContact({required this.name, required this.phone, this.sms = true, this.whatsapp = true});
  final String name;

  /// Con prefijo internacional.
  final String phone;
  final bool sms;
  final bool whatsapp;
}

enum SosPhase { idle, countdown, active, ended }

/// Cómo va la alarma: qué se ha enviado de verdad y qué no.
class SosState extends AppEvent {
  const SosState({
    required super.source,
    required super.at,
    required this.phase,
    this.startedAt,
    this.lat,
    this.lon,
    this.accuracyM,
    this.fixAt,
    this.sent = const {},
    this.failed = const {},
    this.drill = false,
    this.names = const {},
    this.delivered = const {},
    this.problem = '',
  });
  final SosPhase phase;
  final DateTime? startedAt;
  final double? lat;
  final double? lon;
  final double? accuracyM;
  final DateTime? fixAt;

  /// Por teléfono: hora del último SMS que el sistema dio por enviado.
  final Map<String, DateTime> sent;
  final Map<String, String> failed;

  /// Simulacro: no se envía ni se llama a nadie.
  final bool drill;

  /// Por teléfono: cómo se llama cada contacto de esta alarma.
  final Map<String, String> names;

  /// Por teléfono: cuándo confirmó la red que el SMS llegó (no todas lo dicen).
  final Map<String, DateTime> delivered;

  /// Por qué no se ha podido empezar o parar; vacío si no hay nada que decir.
  final String problem;

  @override
  bool get keepHistory => false;
}

class SosCommand extends AppEvent {
  const SosCommand({
    required super.source,
    required super.at,
    required this.start,
    this.drill = false,
    this.tellOk = false,
  });
  final bool start;
  final bool drill;

  /// Al parar: mandar «Estoy bien» a quien recibió la alarma.
  final bool tellOk;
}
