/// La columna de Centinela: señales → orígenes → **situaciones** → un solo
/// mostrador de avisos.
///
/// Una situación no es una noticia: es algo que cambia lo que puede pasar
/// («presión sobre el flanco báltico», «campaña contra proveedores»). Dice
/// cómo de probable es algo, cómo de seguros estamos, qué no se ve, qué lo
/// cambiaría, cómo te toca y qué hacer.
///
/// Reglas de la casa:
/// - Se cuentan **orígenes** independientes, nunca medios que copian.
/// - Las palabras solas no pasan de [ActionTier.watch].
/// - [ActionTier.act] exige fuente oficial o dos orígenes independientes de
///   tipo distinto. Es el nivel que suena, y su objetivo es acertar ≥ 95 %.
/// - Sin datos no hay calma: se dice «vigilando a ciegas».
/// - La IA nunca pone probabilidades ni dispara avisos.
library;

import 'events.dart';

/// Las capas. Todas pasan por la misma columna.
enum SituationDomain {
  military('Militar'),
  hybrid('Sabotaje e híbrido'),
  cyber('Ciberseguridad'),
  political('Política y diplomacia'),
  social('Social'),
  economic('Economía y suministro'),
  energy('Energía e infraestructura'),
  cbrn('Química, biológica y nuclear'),
  health('Salud'),
  natural('Catástrofes naturales'),
  space('Espacio');

  const SituationDomain(this.label);
  final String label;
}

/// Qué pide de ti. Solo [act] y [official] suenan.
enum ActionTier {
  watch('Vigilar', 'Lo seguimos. No tienes que hacer nada.'),
  prepare('Preparar', 'Conviene dejar algo listo, sin prisa.'),
  act('Actuar', 'Confirmado. Haz esto ahora.'),
  official('Emergencia oficial', 'Aviso de las autoridades. Sigue sus instrucciones.');

  const ActionTier(this.label, this.meaning);
  final String label;
  final String meaning;
}

/// De qué clase es una prueba. Lo que cuesta caro pesa más que lo que se dice.
enum EvidenceKind {
  official('Fuente oficial'),
  measurement('Medición'),
  costly('Decisión costosa'),
  press('Prensa'),
  social('Redes'),
  words('Declaraciones');

  const EvidenceKind(this.label);
  final String label;

  /// Solo palabras: nunca suben de [ActionTier.watch].
  bool get cheap => this == social || this == words;
}

class SituationEvidence {
  const SituationEvidence({
    required this.id,
    required this.kind,
    required this.origin,
    required this.title,
    required this.at,
    this.outlet = '',
    this.url,
    this.lang = 'es',
    this.against = false,
    this.interested = false,
  });

  /// Lo cuenta una parte interesada (un medio estatal sobre su propia guerra):
  /// se enseña, marcado, y no suma como origen independiente.
  final bool interested;
  final String id;
  final EvidenceKind kind;

  /// Quién lo originó de verdad (una agencia copiada por diez medios es uno).
  final String origin;
  final String outlet;
  final String title;
  final DateTime at;
  final String? url;
  final String lang;

  /// Va en contra de la explicación principal.
  final bool against;
}

/// Una explicación posible. Siempre hay una de «otra cosa».
class SituationHypothesis {
  const SituationHypothesis({required this.id, required this.label, this.support = 0, this.leading = false});
  final String id;
  final String label;

  /// Orígenes independientes que la apoyan.
  final int support;
  final bool leading;
}

enum Confidence {
  low('Baja'),
  medium('Media'),
  high('Alta');

  const Confidence(this.label);
  final String label;
}

/// Una pregunta con plazo y regla para saber después si acertó.
class SituationOutlook {
  const SituationOutlook({
    required this.forecastId,
    required this.question,
    required this.p,
    required this.low,
    required this.high,
    required this.baseRate,
    required this.horizon,
    this.scored = 0,
    this.basis = '',
  });

  /// El id en el registro de pronósticos.
  final String forecastId;
  final String question;
  final double p;
  final double low;
  final double high;

  /// Lo normal: cuánto pasa esto sin señales especiales.
  final double baseRate;
  final Duration horizon;

  /// Pronósticos de esta clase ya resueltos (0: aún sin historial).
  final int scored;

  /// De dónde sale el número: la cuenta, la fuente y si se ha ajustado.
  final String basis;
}

/// Algo concreto que ha pasado dentro de una situación: un suceso contado por
/// varios, no el nombre del tema.
class SituationEvent {
  const SituationEvent({required this.title, required this.at, required this.evidence, this.origins = 1, this.lang = 'es'});

  /// En español si se ha traducido; si no, como lo publicó su fuente.
  final String title;
  final DateTime at;

  /// Ids de sus pruebas.
  final List<String> evidence;

  /// Orígenes independientes que lo cuentan.
  final int origins;
  final String lang;
}

class Situation {
  const Situation({
    required this.id,
    required this.title,
    required this.domain,
    required this.tier,
    required this.firstAt,
    required this.updatedAt,
    required this.evidence,
    this.summary = '',
    this.also = const {},
    this.places = const {},
    this.actors = const {},
    this.lat,
    this.lon,
    this.hypotheses = const [],
    this.outlook,
    this.noOutlook,
    this.confidence = Confidence.low,
    this.unseen = const [],
    this.raises = const [],
    this.lowers = const [],
    this.impact = const [],
    this.actions = const [],
    this.reach = 0,
    this.trend = 0,
    this.version = 1,
    this.validUntil,
    this.closed = false,
    this.events = const [],
  });

  /// Estable mientras la situación siga viva.
  final String id;
  final String title;
  final String summary;
  final SituationDomain domain;

  /// Otras capas a las que toca (la convergencia es lo que importa).
  final Set<SituationDomain> also;
  final ActionTier tier;
  final DateTime firstAt;
  final DateTime updatedAt;

  /// De la más nueva a la más vieja.
  final List<SituationEvidence> evidence;

  /// Códigos de país (ISO de dos letras).
  final Set<String> places;
  final Set<String> actors;
  final double? lat;
  final double? lon;
  final List<SituationHypothesis> hypotheses;

  /// La probabilidad, si se puede dar honestamente; si no, [noOutlook] dice por qué.
  final SituationOutlook? outlook;
  final String? noOutlook;
  final Confidence confidence;

  /// Lo que no vemos.
  final List<String> unseen;

  /// Qué haría subir o bajar la valoración.
  final List<String> raises;
  final List<String> lowers;

  /// Cómo te puede tocar, y qué hacer (vacío: nada que hacer).
  final List<String> impact;
  final List<String> actions;

  /// 0 lejos, 1 Europa, 2 tu país.
  final int reach;

  /// −1 baja, 0 igual, 1 sube.
  final int trend;
  final int version;
  final DateTime? validUntil;
  final bool closed;

  /// Lo que ha pasado en las últimas horas, de lo más contado a lo menos.
  final List<SituationEvent> events;

  Set<String> get origins => {for (final e in evidence) if (!e.against && !e.interested) e.origin};
  Set<EvidenceKind> get kinds => {for (final e in evidence) if (!e.against) e.kind};
  Set<String> get outlets => {for (final e in evidence) if (e.outlet.isNotEmpty) e.outlet};

  /// ¿Cumple la regla para sonar? Oficial, o dos orígenes de tipo distinto y
  /// que no sean solo palabras.
  static bool corroborated(Iterable<SituationEvidence> evidence) {
    final ev = [for (final e in evidence) if (!e.against && !e.interested && !e.kind.cheap) e];
    if (ev.any((e) => e.kind == EvidenceKind.official)) return true;
    for (final a in ev) {
      for (final b in ev) {
        if (a.origin != b.origin && a.kind != b.kind) return true;
      }
    }
    return false;
  }
}

/// Cómo se ve cada capa ahora mismo.
class LayerCoverage {
  const LayerCoverage({required this.domain, required this.expected, required this.alive, this.blindSince});
  final SituationDomain domain;
  final int expected;
  final int alive;

  /// Desde cuándo no se ve lo mínimo (null: se ve).
  final DateTime? blindSince;
  bool get blind => blindSince != null;
}

/// Lo que enseña «Hoy»: situaciones abiertas, no titulares.
class SituationBoard extends AppEvent {
  const SituationBoard({
    required super.source,
    required super.at,
    required this.situations,
    this.weak = const [],
    this.closed = const [],
    this.coverage = const [],
    this.home = 'BE',
    this.read = 0,
    this.kept = 0,
  });

  /// De la que más importa a la que menos.
  final List<Situation> situations;

  /// Señales débiles: raras, sin confirmar. No avisan.
  final List<Situation> weak;

  /// Cerradas hace poco (para decir «se acabó»).
  final List<Situation> closed;
  final List<LayerCoverage> coverage;
  final String home;

  /// Titulares leídos y los que pasaron el filtro geoestratégico.
  final int read;
  final int kept;

  List<LayerCoverage> get blind => [for (final c in coverage) if (c.blind) c];
  Situation? of(String id) => [...situations, ...weak, ...closed].where((s) => s.id == id).firstOrNull;

  @override
  bool get keepHistory => false;
}

/// Por qué no se ve una capa.
enum BlindCause {
  offline('sin internet'),
  broken('las fuentes no responden'),
  asleep('Centinela estuvo parada');

  const BlindCause(this.label);
  final String label;
}

/// Qué capas se están viendo y cuáles no, calculado con la salud real de las
/// fuentes. Un silencio con la capa a ciegas no es calma.
class CoverageBoard extends AppEvent {
  const CoverageBoard({
    required super.source,
    required super.at,
    required this.layers,
    this.online = true,
    this.offlineSince,
    this.causes = const {},
  });
  final List<LayerCoverage> layers;

  /// ¿Responde alguna fuente? Si no responde ninguna, falta internet.
  final bool online;
  final DateTime? offlineSince;

  /// Por qué está a ciegas cada capa que lo está.
  final Map<SituationDomain, BlindCause> causes;

  /// Las que no pueden faltar: si se quedan a ciegas mucho rato, se avisa.
  static const keyLayers = [SituationDomain.military, SituationDomain.cyber, SituationDomain.natural];

  List<LayerCoverage> get blind => [for (final l in layers) if (l.blind) l];
  LayerCoverage? of(SituationDomain d) => layers.where((l) => l.domain == d).firstOrNull;

  /// Una línea para la notificación fija y la pantalla (null: se ve todo).
  String? get line {
    if (blind.isEmpty) return null;
    if (!online) return 'Sin internet: vigilando a ciegas desde ${clock(offlineSince ?? blind.first.blindSince!, at)}';
    if (causes.values.isNotEmpty && causes.values.every((c) => c == BlindCause.asleep)) {
      return 'Vigilancia parada desde ${clock(blind.first.blindSince!, at)}';
    }
    if (blind.length == layers.length) return 'Vigilando a ciegas: no responde ninguna fuente';
    final keys = [for (final l in blind) if (keyLayers.contains(l.domain)) l];
    final shown = keys.isEmpty ? blind : keys;
    final more = blind.length - 1;
    return 'A ciegas en ${shown.first.domain.label.toLowerCase()} desde ${clock(shown.first.blindSince!, at)}'
        '${more == 0 ? '' : ' (y $more ${more == 1 ? 'capa más' : 'capas más'})'}';
  }

  /// «las 06:10», o «el 21/12 a las 06:10» si no es de hoy.
  static String clock(DateTime t, DateTime now) {
    String two(int n) => n.toString().padLeft(2, '0');
    final l = t.toLocal(), n = now.toLocal();
    final hour = 'las ${two(l.hour)}:${two(l.minute)}';
    return l.year == n.year && l.month == n.month && l.day == n.day ? hour : 'el ${l.day}/${l.month} a $hour';
  }

  @override
  bool get keepHistory => false;
}

/// Lo que de verdad llega a la persona: sale solo del mostrador único.
///
/// Cómo suena: `act` y `official` suenan fuerte y sin cupo; `prepare` puede
/// sonar una vez, flojo y con cupo diario, si está confirmado; `watch` nunca.
class AlertDelivery extends AppEvent {
  const AlertDelivery({
    required super.source,
    required super.at,
    required this.id,
    required this.tier,
    required this.title,
    required this.body,
    required this.sound,
    this.why = const [],
    this.situationId,
    this.kind = DeliveryKind.fresh,
    this.merged = const [],
    this.queued = false,
    this.immediate = false,
  });

  /// Seguridad inmediata (SOS, batería, volver con luz): sin cupo ni espera.
  final bool immediate;

  /// Va por el canal fuerte.
  bool get loud => sound && tier.index >= ActionTier.act.index;

  /// El mismo mientras sea el mismo hecho: una actualización sustituye a la
  /// notificación anterior.
  final String id;
  final ActionTier tier;
  final String title;
  final String body;
  final bool sound;

  /// En qué se basa (para abrirla con sus pruebas).
  final List<String> why;
  final String? situationId;
  final DeliveryKind kind;

  /// Avisos de otros módulos que contaban lo mismo.
  final List<String> merged;

  /// Esperaba en la cola por el cupo del día.
  final bool queued;
}

enum DeliveryKind { fresh, update, correction, allClear }

/// La notificación ya está puesta: el mostrador deja de guardarla por si la
/// app se cerraba antes de enseñarla.
class DeliveryShown extends AppEvent {
  const DeliveryShown({required super.source, required super.at, required this.id, required this.deliveredAt});
  final String id;
  final DateTime deliveredAt;

  @override
  bool get keepHistory => false;
}

/// Cómo acabó un aviso que sonó.
enum SoundedOutcome {
  open('Por comprobar'),
  confirmed('Confirmado'),
  wrong('Equivocado'),
  unverified('No se pudo comprobar');

  const SoundedOutcome(this.label);
  final String label;
}

/// Un aviso que sonó, para enseñar el historial entero (también los fallos).
class SoundedAlert {
  const SoundedAlert({
    required this.id,
    required this.title,
    required this.at,
    required this.tier,
    required this.family,
    this.outcome = SoundedOutcome.open,
    this.reason = '',
  });
  final String id;
  final String title;
  final DateTime at;
  final ActionTier tier;

  /// De qué parte de Centinela salió («Noticias», «Avisos del mundo»…).
  final String family;
  final SoundedOutcome outcome;

  /// Por qué se da por confirmado, equivocado o sin comprobar.
  final String reason;
}

/// La nota de los avisos que suenan: cuántos acertaron.
class ActionScore extends AppEvent {
  const ActionScore({
    required super.source,
    required super.at,
    required this.sounded,
    required this.confirmed,
    required this.wrong,
    this.open = 0,
    this.unverified = 0,
    this.stricter = const [],
    this.note = '',
    this.log = const [],
  });
  final int sounded;
  final int confirmed;
  final int wrong;
  final int open;

  /// Pasó el plazo y no se pudo saber: ni acierto ni fallo. Se cuenta aparte
  /// para no maquillar la nota.
  final int unverified;

  /// De dónde se exige ahora un origen más para sonar, por haber fallado.
  final List<String> stricter;

  /// La nota explicada en una o dos frases, lista para enseñar.
  final String note;

  /// Los últimos que sonaron, del más nuevo al más viejo.
  final List<SoundedAlert> log;

  /// Objetivo de precisión de lo que suena.
  static const target = 0.95;

  /// Mínimo de avisos resueltos para dar un porcentaje.
  static const minN = 20;
  double? get precision => confirmed + wrong == 0 ? null : confirmed / (confirmed + wrong);
  bool get enough => confirmed + wrong >= minN;

  @override
  bool get keepHistory => false;
}

/// Una prueba suelta que aporta otra parte de la app (radiación, química,
/// salud, energía…). El módulo de situaciones la une a lo que ya hay en ese
/// lugar y esa capa; quien la publica no avisa por su cuenta.
class StrategicSignal extends AppEvent {
  const StrategicSignal({
    required super.source,
    required super.at,
    required this.id,
    required this.domain,
    required this.evidence,
    this.places = const {},
    this.lat,
    this.lon,
    this.resolved = false,
    this.headline,
  });

  /// Estable: la misma señal puesta al día lleva el mismo id.
  final String id;
  final SituationDomain domain;
  final SituationEvidence evidence;

  /// Códigos de país (ISO de dos letras).
  final Set<String> places;
  final double? lat;
  final double? lon;

  /// Ya pasó: la señal vuelve a lo normal.
  final bool resolved;

  /// Título propuesto si abre una situación por sí sola.
  final String? headline;

  @override
  bool get keepHistory => true;
}
