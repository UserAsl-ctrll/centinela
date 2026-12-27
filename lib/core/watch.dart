/// El centro de inteligencia de Centinela: la ontología por capas que
/// comparten todas sus partes (ver docs/PLAN_MAESTRO.md, sección 2).
///
///   L0 Fuentes → L1 Observaciones → L2 Eventos → L3 Entidades/relaciones
///   → L4 Afirmaciones → L5 Hipótesis (ACH) → L6 Evaluaciones (ICD 203)
///   → L7 Alertas, briefing, pronósticos.
///
/// Aquí solo hay tipos y reglas puras (sin red ni disco): el módulo
/// `modules/watch` recoge, guarda y analiza; la interfaz pinta.
library;

import 'events.dart';
import 'situation.dart' show SituationDomain;

// ─────────────────────────────────────────────────────────── L0 Fuentes ──

/// De qué "bloque" habla una fuente. La neutralidad se consigue dando a
/// cada bloque el mismo espacio, no promediando.
enum Bloc {
  euNato('UE y OTAN'),
  us('EE. UU.'),
  russia('Rusia'),
  china('China'),
  iran('Irán'),
  turkey('Turquía'),
  india('India'),
  arab('Mundo árabe'),
  latam('América Latina'),
  africa('África'),
  asia('Asia-Pacífico'),
  intl('Internacional');

  const Bloc(this.label);
  final String label;
}

enum WatchSourceKind {
  official('Oficial'),
  agency('Agencia'),
  media('Medio'),
  thinkTank('Centro de análisis'),
  osint('OSINT'),
  sensor('Sensor/datos'),
  market('Mercado de predicción'),
  company('Empresa'),
  scientific('Ciencia');

  const WatchSourceKind(this.label);
  final String label;
}

/// Fiabilidad de la fuente (escala Admiralty/OTAN).
enum Reliability {
  a('A', 'Totalmente fiable'),
  b('B', 'Normalmente fiable'),
  c('C', 'Bastante fiable'),
  d('D', 'Normalmente poco fiable'),
  e('E', 'Poco fiable'),
  f('F', 'No se puede juzgar');

  const Reliability(this.code, this.label);
  final String code;
  final String label;
}

/// Credibilidad de la información (Admiralty/OTAN, 1–6).
enum Credibility {
  confirmed(1, 'Confirmada por otras fuentes'),
  probable(2, 'Probablemente cierta'),
  possible(3, 'Posiblemente cierta'),
  doubtful(4, 'Dudosa'),
  improbable(5, 'Improbable'),
  unknown(6, 'No se puede juzgar');

  const Credibility(this.n, this.label);
  final int n;
  final String label;
}

/// Código Admiralty completo, p. ej. "B2".
String admiralty(Reliability r, Credibility c) => '${r.code}${c.n}';

class IntelSource {
  const IntelSource({
    required this.id,
    required this.name,
    required this.bloc,
    required this.kind,
    required this.reliability,
    required this.url,
    this.country,
    this.lang = 'en',
    this.license = 'Titular y enlace',
    this.layers = const {},
  });

  /// Las capas que mira, si se sabe (para decir qué se está viendo).
  final Set<SituationDomain> layers;
  final String id;
  final String name;
  final Bloc bloc;
  final WatchSourceKind kind;
  final Reliability reliability;

  /// Página de la fuente (para "ver la fuente" y créditos).
  final String url;
  final String? country;
  final String lang;
  final String license;
}

/// Cada cuánto se recoge.
enum Speed {
  fast(Duration(minutes: 15)),
  medium(Duration(hours: 1)),
  heavy(Duration(hours: 6)),
  daily(Duration(hours: 24));

  const Speed(this.every);
  final Duration every;
}

/// A qué parte del centro pertenece una observación.
enum Dimension {
  world('Mundo'),
  eastFlank('Flanco Este'),
  voices('Voces'),
  belgium('Bélgica y UE'),
  tech('Tecnología y empleo'),
  resources('Recursos y suministro'),
  cyber('Ciber'),
  space('Espacio'),
  markets('Pronósticos'),
  imagery('Satélite');

  const Dimension(this.label);
  final String label;
}

// ───────────────────────────────────────────────────── L1 Observaciones ──

/// Un dato bruto con hora: un titular, un comunicado, una celda GPS, un
/// recuento. Nunca datos de personas privadas.
class Observation {
  const Observation({
    required this.id,
    required this.sourceId,
    required this.at,
    required this.title,
    required this.dimension,
    this.summary = '',
    this.url,
    this.lang = 'en',
    this.countries = const {},
    this.tags = const {},
    this.values = const {},
    this.lat,
    this.lon,
    this.titleEs,
    this.summaryEs,
  });

  /// Estable: la misma noticia vista dos veces tiene el mismo id.
  final String id;
  final String sourceId;
  final DateTime at;
  final String title;
  final String summary;
  final String? url;
  final String lang;
  final Dimension dimension;

  /// ISO2 de los países de los que trata.
  final Set<String> countries;

  /// Etiquetas libres (código CAMEO, tipo de incidente, palabra clave…).
  final Set<String> tags;

  /// Medidas numéricas (recuento, tono, celdas con interferencia…).
  final Map<String, num> values;
  final double? lat;
  final double? lon;

  /// Traducción al español (en el móvil) del título y del resumen. El
  /// original se conserva siempre en [title] y [summary]: los análisis
  /// trabajan con él y la pantalla deja verlo con un toque.
  final String? titleEs;
  final String? summaryEs;

  bool get translated => titleEs != null || summaryEs != null;

  /// Lo que se enseña: el español si lo hay, si no el original.
  String get shownTitle => titleEs ?? title;
  String get shownSummary => summaryEs ?? summary;

  /// La misma observación con su traducción (null deja lo que hubiera).
  Observation withSpanish({String? title, String? summary}) => Observation(
    id: id,
    sourceId: sourceId,
    at: at,
    title: this.title,
    dimension: dimension,
    summary: this.summary,
    url: url,
    lang: lang,
    countries: countries,
    tags: tags,
    values: values,
    lat: lat,
    lon: lon,
    titleEs: title ?? titleEs,
    summaryEs: summary ?? summaryEs,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    's': sourceId,
    'at': at.toIso8601String(),
    't': title,
    if (summary.isNotEmpty) 'm': summary,
    'u': ?url,
    'l': lang,
    'd': dimension.name,
    if (countries.isNotEmpty) 'c': countries.toList(),
    if (tags.isNotEmpty) 'g': tags.toList(),
    if (values.isNotEmpty) 'v': values,
    'la': ?lat,
    'lo': ?lon,
    'te': ?titleEs,
    'me': ?summaryEs,
  };

  static Observation? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse('${j['at']}');
    final d = Dimension.values.where((x) => x.name == j['d']).firstOrNull;
    if (at == null || d == null || j['id'] is! String) return null;
    return Observation(
      id: j['id'] as String,
      sourceId: '${j['s']}',
      at: at,
      title: '${j['t'] ?? ''}',
      summary: '${j['m'] ?? ''}',
      url: j['u'] as String?,
      lang: '${j['l'] ?? 'en'}',
      dimension: d,
      countries: {for (final c in (j['c'] as List? ?? const [])) '$c'},
      tags: {for (final g in (j['g'] as List? ?? const [])) '$g'},
      values: {
        for (final e in ((j['v'] as Map?) ?? const {}).entries)
          if (e.value is num) '${e.key}': e.value as num,
      },
      lat: (j['la'] as num?)?.toDouble(),
      lon: (j['lo'] as num?)?.toDouble(),
      titleEs: j['te'] as String?,
      summaryEs: j['me'] as String?,
    );
  }
}

/// Id estable a partir de un texto (FNV-1a de 32 bits, en hex).
String stableId(String prefix, String text) {
  var h = 0x811c9dc5;
  for (final c in text.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return '$prefix:${h.toRadixString(16)}';
}

// ─────────────────────────────────────────────────────────── L2 Eventos ──

/// Tipos de evento (simplificación de PLOVER/CAMEO y ACLED).
enum EventType {
  protest('Protesta', act: false),
  riot('Disturbios', act: true),
  violence('Violencia contra civiles', act: true),
  clash('Combates', act: true),
  strike('Ataque a distancia (misiles, drones)', act: true),
  incursion('Incursión (espacio aéreo, frontera, aguas)', act: true),
  sabotage('Sabotaje', act: true),
  cyber('Ciberataque', act: true),
  jamming('Interferencia GPS / guerra electrónica', act: true),
  mobilize('Movimiento o postura militar', act: true),
  coerce('Coerción (detenciones, prohibiciones, expulsiones)', act: true),
  threaten('Amenaza o ultimátum', act: false),
  sanction('Sanción o control de exportaciones', act: true),
  agreement('Acuerdo o alianza', act: true),
  statement('Declaración', act: false),
  disaster('Catástrofe', act: true),
  accident('Accidente', act: true),
  technology('Tecnología', act: true),
  economy('Economía y suministro', act: true),
  other('Otro', act: false);

  const EventType(this.label, {required this.act});
  final String label;

  /// Es un hecho (pesa más que una palabra).
  final bool act;
}

/// Un suceso: varias observaciones sobre lo mismo.
class WatchEvent {
  const WatchEvent({
    required this.id,
    required this.type,
    required this.title,
    required this.at,
    this.countries = const {},
    this.observationIds = const [],
    this.sourceIds = const {},
    this.blocs = const {},
    this.burst,
    this.novelty,
    this.relevance = 0,
    this.dimension = Dimension.world,
  });
  final String id;
  final EventType type;
  final String title;
  final DateTime at;
  final Set<String> countries;
  final List<String> observationIds;
  final Set<String> sourceIds;

  /// De qué bloques hay fuentes (diversidad).
  final Set<Bloc> blocs;

  /// Cuánto se sale de lo normal (z) y cuánto se parece a lo ya visto (0–1).
  final double? burst;
  final double? novelty;

  /// 0–1: cuánto te importa en Bélgica.
  final double relevance;
  final Dimension dimension;

  /// Independientes: fuentes distintas.
  int get independent => sourceIds.length;
}

// ─────────────────────────────────────── L3 Entidades y relaciones ──

enum EntityKind { state, government, military, organization, company, infrastructure, place, group }

/// Un actor o cosa. Estados, organizaciones, infraestructuras: nunca
/// personas privadas. [qid]: Wikidata, si se conoce.
class Entity {
  const Entity({required this.id, required this.name, required this.kind, this.qid, this.country});
  final String id;
  final String name;
  final EntityKind kind;
  final String? qid;
  final String? country;
}

enum RelationKind { ally, rival, dependsOn, supplies, sanctions, attacks, negotiates, hosts }

class Relation {
  const Relation({required this.from, required this.to, required this.kind, required this.since, this.sourceId});
  final String from;
  final String to;
  final RelationKind kind;
  final DateTime since;
  final String? sourceId;
}

// ─────────────────────────────────────────────── L4 Afirmaciones ──

/// Qué tipo de prueba aporta una afirmación (de más a menos peso).
enum EvidenceType {
  judicial('Judicial (detenciones, sentencias)', 4),
  technical('Técnica/forense', 3),
  pattern('Patrón (coincide con operaciones previas)', 2),
  motive('Móvil u oportunidad', 1),
  unauthenticatedMedia('Vídeo o imagen sin autenticar', 0),
  none('Ninguna', 0);

  const EvidenceType(this.label, this.weight);
  final String label;
  final int weight;
}

enum ClaimStatus {
  unverified('Sin verificar'),
  corroborated('Corroborada por fuentes independientes'),
  official('Confirmada oficialmente'),
  denied('Desmentida'),
  retracted('Retractada');

  const ClaimStatus(this.label);
  final String label;
}

/// Quién afirma qué, con qué prueba y con qué fiabilidad.
class IntelClaim {
  const IntelClaim({
    required this.id,
    required this.caseId,
    required this.text,
    required this.claimant,
    required this.at,
    required this.sourceId,
    this.claimantBloc = Bloc.intl,
    this.url,
    this.lang = 'en',
    this.evidence = EvidenceType.none,
    this.reliability = Reliability.f,
    this.credibility = Credibility.unknown,
    this.status = ClaimStatus.unverified,
    this.supports = const {},
    this.contradicts = const {},
    this.origin,
    this.byAi = false,
  });
  final String id;
  final String caseId;
  final String text;

  /// Quién lo dice (institución, gobierno, medio).
  final String claimant;
  final Bloc claimantBloc;
  final DateTime at;
  final String sourceId;
  final String? url;
  final String lang;
  final EvidenceType evidence;
  final Reliability reliability;
  final Credibility credibility;
  final ClaimStatus status;

  /// Ids de hipótesis que apoya o contradice.
  final Set<String> supports;
  final Set<String> contradicts;

  /// De dónde sale de verdad (p. ej. "nyt:2026-12-19"): tres medios que
  /// citan el mismo artículo son una sola fuente.
  final String? origin;

  /// La clasificación la propuso la IA local (y se enseña así).
  final bool byAi;

  String get code => admiralty(reliability, credibility);
  String get originKey => origin ?? url ?? id;
}

// ────────────────────────────────────── L5 Hipótesis y L6 Evaluaciones ──

class Hypothesis {
  const Hypothesis({required this.id, required this.caseId, required this.label, this.actor});
  final String id;
  final String caseId;
  final String label;

  /// Actor al que señala, si es una atribución.
  final String? actor;
}

/// Lenguaje de probabilidad (ICD 203).
enum IcdBand {
  almostNoChance('Casi imposible', 0.01, 0.05),
  veryUnlikely('Muy improbable', 0.05, 0.20),
  unlikely('Improbable', 0.20, 0.45),
  evenChance('Tan probable como no', 0.45, 0.55),
  likely('Probable', 0.55, 0.80),
  veryLikely('Muy probable', 0.80, 0.95),
  almostCertain('Casi seguro', 0.95, 0.99);

  const IcdBand(this.label, this.low, this.high);
  final String label;
  final double low;
  final double high;

  static IcdBand of(double p) => values.firstWhere((b) => p < b.high, orElse: () => almostCertain);

  String get range => '${(low * 100).round()}–${(high * 100).round()} %';
}

enum Confidence {
  low('Confianza baja'),
  moderate('Confianza moderada'),
  high('Confianza alta');

  const Confidence(this.label);
  final String label;
}

class Assessment {
  const Assessment({
    required this.hypothesisId,
    required this.probability,
    required this.confidence,
    this.rationale = '',
    this.missing = '',
  });
  final String hypothesisId;
  final double probability;
  final Confidence confidence;

  /// Por qué, en una frase (lo arma el código).
  final String rationale;

  /// Lo que falta para estar más seguros.
  final String missing;

  IcdBand get band => IcdBand.of(probability);
}

/// Un caso abierto: un suceso con atribución o interpretación en disputa
/// (sabotaje, explosión, ciberataque, incursión).
class IntelCase {
  const IntelCase({
    required this.id,
    required this.title,
    required this.at,
    this.summary = '',
    this.countries = const {},
    this.hypotheses = const [],
    this.claims = const [],
    this.assessments = const [],
    this.eventIds = const [],
    this.interests = const [],
  });
  final String id;
  final String title;
  final DateTime at;
  final String summary;
  final Set<String> countries;
  final List<Hypothesis> hypotheses;
  final List<IntelClaim> claims;
  final List<Assessment> assessments;
  final List<String> eventIds;

  /// "Quién gana": contexto de intereses (genera hipótesis, no las confirma).
  final List<String> interests;
}

// ───────────────────────────────────────────────────────── L7 Salidas ──

enum IntelPriority {
  p0('Crítica'),
  p1('Importante'),
  p2('Contexto'),
  correction('Rectificación');

  const IntelPriority(this.label);
  final String label;
}

/// Una alerta del centro: qué pasa, por qué lo creemos, qué significa para
/// ti y qué podrías hacer.
class IntelAlert extends AppEvent {
  const IntelAlert({
    required super.source,
    required super.at,
    required this.key,
    required this.priority,
    required this.title,
    required this.what,
    required this.why,
    this.meaning = '',
    this.actions = const [],
    this.dimension = Dimension.world,
    this.basis = const [],
    this.url,
    this.level = 0,
    this.official = false,
    this.origins = 1,
    this.originKeys = const {},
    this.country,
    this.topic,
    this.reach,
    this.wordsOnly = false,
  });

  /// Lo mismo que en [Alert]: con qué respaldo cuenta, para que el mostrador
  /// decida si suena.
  final bool official;
  final int origins;
  final Set<String> originKeys;
  final String? country;
  final String? topic;
  final int? reach;
  final bool wordsOnly;

  /// Para no repetir: misma clave y mismo nivel = no se vuelve a avisar.
  final String key;
  final IntelPriority priority;
  final String title;
  final String what;

  /// Fuentes, código Admiralty y umbral cruzado.
  final List<String> why;
  final String meaning;
  final List<String> actions;
  final Dimension dimension;

  /// Ids de observaciones, afirmaciones o eventos en que se apoya.
  final List<String> basis;
  final String? url;

  /// Nivel dentro de la clave (sube = se vuelve a avisar).
  final int level;
}

/// Cómo está cada fuente.
class SourceHealth {
  const SourceHealth({
    required this.sourceId,
    this.lastOk,
    this.lastTry,
    this.lastError,
    this.failures = 0,
    this.observations24h = 0,
    this.every,
  });

  /// Cada cuánto se espera algo de ella (null: no se sabe).
  final Duration? every;
  final String sourceId;
  final DateTime? lastOk;
  final DateTime? lastTry;
  final String? lastError;

  /// Fallos seguidos.
  final int failures;
  final int observations24h;

  bool fresh(DateTime now, Duration maxAge) => lastOk != null && now.difference(lastOk!) <= maxAge;

  /// ¿Responde? Un día de margen, o tres veces su ritmo si se mira menos (con
  /// datos móviles, muchas fuentes se leen cada día o dos y no están caídas).
  bool alive(DateTime now) {
    final t = (every ?? Duration.zero) * 3;
    return fresh(now, t > const Duration(hours: 24) ? t : const Duration(hours: 24));
  }
}

class SourceHealthReport extends AppEvent {
  const SourceHealthReport({
    required super.source,
    required super.at,
    required this.sources,
    required this.health,
    this.notes = const {},
    this.parts = const {},
  });

  /// Piezas del análisis que están fallando («news», «guardar»…), con su
  /// error: un análisis roto no puede parecer calma. Vacío: todo bien.
  final Map<String, SourceHealth> parts;
  final List<IntelSource> sources;
  final Map<String, SourceHealth> health;

  /// Por dónde se leyó cada fuente con varias vías («Leída por respaldo:
  /// Telegram…»), por id de recolector.
  final Map<String, String> notes;

  @override
  bool get keepHistory => false;
}

/// Orden: recoger ya (botón "actualizar" o modo vigilancia).
class WatchRefresh extends AppEvent {
  const WatchRefresh({required super.source, required super.at, this.full = false});

  /// También lo pesado.
  final bool full;
}

/// Modo vigilancia: en una crisis, lo rápido cada 5 min en vez de cada 15.
class WatchVigilance extends AppEvent {
  const WatchVigilance({required super.source, required super.at, required this.on});
  final bool on;

  @override
  bool get keepHistory => false;
}

/// Tu valoración de una alerta (post-mortem).
enum AlertFeedback { useful, noise, late }

class IntelAlertFeedback extends AppEvent {
  const IntelAlertFeedback({required super.source, required super.at, required this.key, required this.feedback});
  final String key;
  final AlertFeedback feedback;
}

// ─────────────────────────────────────────────────── Aportes al briefing ──

/// Los nueve bloques del briefing diario (PLAN_MAESTRO.md, sección 8).
enum BriefSection {
  essentials('Lo esencial'),
  changes('Qué ha cambiado desde ayer'),
  eastFlank('Flanco Este'),
  belgium('Bélgica y UE: impacto para ti'),
  offRadar('Lo que no sale en titulares'),
  topic('Tema del día'),
  watch72h('Qué vigilar en 72 h'),
  scenarios('Escenarios'),
  voices('Voces de todas las partes');

  const BriefSection(this.label);
  final String label;
}

/// Una frase candidata para el briefing, con su porqué.
class BriefItem {
  const BriefItem({
    required this.section,
    required this.text,
    required this.at,
    this.weight = 0.5,
    this.basis = const [],
    this.url,
    this.bloc,
    this.confidence,
    this.probability,
  });
  final BriefSection section;

  /// Frase ya redactada por código (la IA puede pulirla, nunca inventarla).
  final String text;
  final DateTime at;

  /// Importancia 0–1 (el ensamblador ordena y recorta por esto).
  final double weight;

  /// Ids en que se apoya (observaciones, afirmaciones, eventos).
  final List<String> basis;
  final String? url;
  final Bloc? bloc;
  final Confidence? confidence;
  final double? probability;
}

/// Lo que una parte aporta al briefing en esta vuelta (sustituye a su
/// aporte anterior).
class BriefContribution extends AppEvent {
  const BriefContribution({required super.source, required super.at, required this.part, required this.items});
  final String part;
  final List<BriefItem> items;
}
