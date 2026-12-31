/// Las piezas con las que se arman las situaciones: una prueba con su capa,
/// sus lugares y de qué habla. Todo lo que ve Centinela se traduce a esto.
library;

import 'situation.dart';

class SignalPiece {
  const SignalPiece({
    required this.evidence,
    required this.domain,
    this.fact,
    this.also = const {},
    this.states = const {},
    this.organizations = const {},
    this.chokepoints = const {},
    this.ideas = const {},
    this.headline,
    this.lat,
    this.lon,
    this.weak = false,
    this.aside = false,
    this.authority = false,
    this.urgent = false,
    this.resolved = false,
    this.capWatch = false,
    this.until,
  });
  final SituationEvidence evidence;

  /// Las piezas con el mismo hecho van juntas (el mismo suceso en la prensa).
  final String? fact;
  final SituationDomain domain;
  final Set<SituationDomain> also;
  final Set<String> states;
  final Set<String> organizations;
  final Set<String> chokepoints;

  /// Ideas del filtro geoestratégico (claves de `strategicIdeas`).
  final Set<String> ideas;

  /// Título en español, si lo hay.
  final String? headline;
  final double? lat;
  final double? lon;

  /// Señal débil: sola no abre una situación.
  final bool weak;

  /// Su titular, leído solo, no dice de qué va el suceso: cuenta como origen,
  /// pero no lo encabeza.
  final bool aside;

  /// Aviso de protección civil o de la autoridad competente para tu zona.
  final bool authority;

  /// Está pasando ahora y pide moverse ya.
  final bool urgent;

  /// Ya pasó.
  final bool resolved;

  /// No puede subir de «Vigilar» (su acierto aún no está medido).
  final bool capWatch;

  /// Hasta cuándo vale, si la fuente lo dice.
  final DateTime? until;

  /// La misma pieza, ya caducada.
  SignalPiece endedAt(DateTime t) => SignalPiece(
    evidence: evidence,
    domain: domain,
    fact: fact,
    also: also,
    states: states,
    organizations: organizations,
    chokepoints: chokepoints,
    ideas: ideas,
    headline: headline,
    lat: lat,
    lon: lon,
    weak: weak,
    aside: aside,
    authority: authority,
    urgent: urgent,
    resolved: resolved,
    capWatch: capWatch,
    until: t,
  );

  String get id => evidence.id;
  DateTime get at => evidence.at;
  Set<SituationDomain> get domains => {domain, ...also};

  Map<String, Object?> toJson() => {
    'i': evidence.id,
    'k': evidence.kind.name,
    'o': evidence.origin,
    't': evidence.title,
    'at': evidence.at.millisecondsSinceEpoch,
    if (evidence.outlet.isNotEmpty) 'ou': evidence.outlet,
    'u': ?evidence.url,
    'l': evidence.lang,
    if (evidence.against) 'ag': 1,
    if (evidence.interested) 'in': 1,
    'f': ?fact,
    'd': domain.name,
    if (also.isNotEmpty) 'al': [for (final d in also) d.name],
    if (states.isNotEmpty) 'st': states.toList(),
    if (organizations.isNotEmpty) 'or': organizations.toList(),
    if (chokepoints.isNotEmpty) 'ch': chokepoints.toList(),
    if (ideas.isNotEmpty) 'id': ideas.toList(),
    'h': ?headline,
    'la': ?lat,
    'lo': ?lon,
    if (weak) 'w': 1,
    if (aside) 'as': 1,
    if (authority) 'au': 1,
    if (urgent) 'ur': 1,
    if (resolved) 'r': 1,
    if (capWatch) 'c': 1,
    'un': ?until?.millisecondsSinceEpoch,
  };

  static SignalPiece? fromJson(Object? j) {
    if (j is! Map) return null;
    final domain = _domain(j['d']);
    final kind = EvidenceKind.values.where((k) => k.name == j['k']).firstOrNull;
    if (domain == null || kind == null || j['i'] is! String || j['at'] is! int) return null;
    Set<String> set(Object? l) => {for (final x in (l is List ? l : const [])) '$x'};
    return SignalPiece(
      evidence: SituationEvidence(
        id: j['i'] as String,
        kind: kind,
        origin: '${j['o']}',
        title: '${j['t']}',
        at: DateTime.fromMillisecondsSinceEpoch(j['at'] as int, isUtc: true),
        outlet: '${j['ou'] ?? ''}',
        url: j['u'] as String?,
        lang: '${j['l'] ?? 'es'}',
        against: j['ag'] == 1,
        interested: j['in'] == 1,
      ),
      fact: j['f'] as String?,
      domain: domain,
      also: {for (final d in set(j['al'])) ?_domain(d)},
      states: set(j['st']),
      organizations: set(j['or']),
      chokepoints: set(j['ch']),
      ideas: set(j['id']),
      headline: j['h'] as String?,
      lat: (j['la'] as num?)?.toDouble(),
      lon: (j['lo'] as num?)?.toDouble(),
      weak: j['w'] == 1,
      aside: j['as'] == 1,
      authority: j['au'] == 1,
      urgent: j['ur'] == 1,
      resolved: j['r'] == 1,
      capWatch: j['c'] == 1,
      until: j['un'] is int ? DateTime.fromMillisecondsSinceEpoch(j['un'] as int, isUtc: true) : null,
    );
  }

  static SituationDomain? _domain(Object? n) => SituationDomain.values.where((d) => d.name == n).firstOrNull;
}
