import '../../../core/watch.dart';

/// Un actor reconocible en un texto (Estado u organización, nunca personas
/// privadas). Los cargos públicos cuentan como su institución.
typedef ActorTerm = ({RegExp re, String code, String name, Bloc bloc});

/// Palabras completas en cualquier alfabeto (la frontera de palabra de las
/// expresiones regulares solo entiende ASCII).
RegExp _words(String alternatives, {bool caseSensitive = false}) =>
    RegExp('(?<![\\p{L}])(?:$alternatives)(?![\\p{L}])', caseSensitive: caseSensitive, unicode: true);

/// Detecta sucesos con atribución en disputa y extrae afirmaciones por
/// reglas («X acusa a Y», «Y lo niega»). La IA local puede proponer otras
/// por el mismo contrato ([ClaimExtractor]).
abstract final class CaseRules {
  /// Incidentes que suelen tener atribución en disputa.
  static final incident = RegExp(
    r'explos|blast|sabotag|arson|cyber.?attack|cyberattaque|ciberataque|hack(ed|ers|ing)|drone|cable (cut|damage)|'
    r'undersea cable|incendi|взрыв|диверс|поджог|кибератак|eksploz|diverzij|sabotaż|wybuch|podpal|dywers|cyberatak|'
    r'câble|kabl|кабел|беспилот|dron',
    caseSensitive: false,
  );

  /// Verbos de atribución y de negación (EN, ES, FR, RU, PL y serbio).
  static final accuse = _words(
    r'blame[sd]?|accus\p{L}*|behind|responsib\p{L}*|attribu\p{L}*|culpa\p{L}*|acus\p{L}*|detrás|responsable|'
    r'vincula\p{L}*|atribuy\p{L}*|denuncia\p{L}*|relie|associe|'
    r'обвин\p{L}*|причаст\p{L}*|связыва\p{L}*|связал\p{L}*|optuž\p{L}*|krivi\p{L}*|carried out by|orchestrated|'
    r'oskarż\p{L}*|obwini\p{L}*|wiąże|łączy',
  );
  static final deny = _words(
    r'den(?:y|ies|ied)|rejects?|dismiss\p{L}*|nieg\p{L}*|rechaz\p{L}*|desmient\p{L}*|dément\p{L}*|démenti\p{L}*|rejett\p{L}*|'
    r'отрица\p{L}*|отверг\p{L}*|опроверг\p{L}*|беспочвенн\p{L}*|negira\p{L}*|zaprzecz\p{L}*|odrzuc\p{L}*|dementuj\p{L}*',
  );
  static final claimResponsibility = RegExp(
    r'claim(s|ed)? responsibility|reivindic|revendiqu|взял\S* на себя ответственност|przyznaj\S* się',
    caseSensitive: false,
  );

  static final _judicial = RegExp(r'arrest|detain|charged|indict|convict|court|detenid|imputad|арест|задерж|uhapš', caseSensitive: false);
  static final _technical = RegExp(r'forensic|traces of|malware|explosive residue|cctv analysis|investigators found|forense|restos de|криминалист', caseSensitive: false);
  static final _pattern = RegExp(r'same (method|pattern)|similar to (previous|earlier)|modus operandi|mismo patrón', caseSensitive: false);
  static final _media = RegExp(r'video|footage|vídeo|imágenes|видео', caseSensitive: false);
  static final _motive = RegExp(r'motive|benefit|interest in|móvil|beneficia', caseSensitive: false);

  /// Quién es quién (orden: lo más específico primero).
  static final actors = <ActorTerm>[
    (re: _words(r'GRU|FSB|SVR|ФСБ|ГРУ|Kremlin|Kreml\p{L}*|Moscow|Moscú|Moscou|Moskw\p{L}*|Russia\p{L}*|Russie|Rusia|Rus[oa]s?|Rosj\p{L}*|Rosyj\p{L}*|rus[oa]s?|Zakharova|Zajárova|Peskov|Lavrov|Росси\p{L}*|Кремл\p{L}*|Москв\p{L}*'), code: 'RU', name: 'Rusia', bloc: Bloc.russia),
    (re: _words(r'CIA|Pentagon|Washington|White House|U\.?S\.? (?:officials|intelligence)|United States|American|EE\. ?UU\.?|Estados Unidos|USA|США'), code: 'US', name: 'EE. UU.', bloc: Bloc.us),
    (re: _words(r'Kyiv|Kiev|Kijów|Ukrain\p{L}*|Ucrania\p{L}*|SBU|HUR|Украин\p{L}*|Киев\p{L}*'), code: 'UA', name: 'Ucrania', bloc: Bloc.euNato),
    (re: _words(r'NATO|OTAN|НАТО', caseSensitive: true), code: 'NATO', name: 'OTAN', bloc: Bloc.euNato),
    (re: _words(r'Beijing|China|Chinese|Chine|Chiny|Pekín|Pékin|Pekin\p{L}*|Китай\p{L}*|Пекин\p{L}*'), code: 'CN', name: 'China', bloc: Bloc.china),
    (re: _words(r'Tehran|Iran\p{L}*|Irán|Teherán|Téhéran|Teheran|Иран\p{L}*|Тегеран\p{L}*'), code: 'IR', name: 'Irán', bloc: Bloc.iran),
    (re: _words(r'Minsk|Минск\p{L}*|Belarus\p{L}*|Bélarus|Bielorrusia|Białoru\p{L}*|Белорус\p{L}*|Беларус\p{L}*'), code: 'BY', name: 'Bielorrusia', bloc: Bloc.russia),
    (re: _words(r'Belgrade|Belgrado|Serbia\p{L}*|Serbian|Serbie|Vu[cč]i[cć]|Srbij\p{L}*|Beograd\p{L}*|Сербия|Сербии'), code: 'RS', name: 'Serbia', bloc: Bloc.intl),
    (re: _words(r'Warsaw|Varsovia|Varsovie|Warszaw\p{L}*|Poland|Polish|Polonia|Pologne|Polsk\p{L}*|Польш\p{L}*|Варшав\p{L}*'), code: 'PL', name: 'Polonia', bloc: Bloc.euNato),
    (re: _words(r'Berlin|Berlín|Germany|German|Alemania|Allemagne|Niemc\p{L}*|Niemieck\p{L}*|Германи\p{L}*'), code: 'DE', name: 'Alemania', bloc: Bloc.euNato),
    (re: _words(r'London|Londres|Britain|British|UK|Reino Unido|[Bb]ritannique|[Bb]rytyjsk\p{L}*|[Bb]ritánic\p{L}*|[Бб]ританск\p{L}*', caseSensitive: true), code: 'GB', name: 'Reino Unido', bloc: Bloc.euNato),
    (re: _words(r'Paris|París|France|French|Francia|Francj\p{L}*|Франци\p{L}*'), code: 'FR', name: 'Francia', bloc: Bloc.euNato),
    (re: _words(r'Brussels|Bruselas|Bruxelles|Belgium|Belgian|Bélgica|Belgique|Belgi\p{L}*|Бельги\p{L}*'), code: 'BE', name: 'Bélgica', bloc: Bloc.euNato),
    (re: _words(r'Lithuania\p{L}*|Lituan\p{L}*|Litw\p{L}*|Литв\p{L}*|Vilnius|Wilno|Wilnie'), code: 'LT', name: 'Lituania', bloc: Bloc.euNato),
    (re: _words(r'Latvia\p{L}*|Letonia|Lettonie|Łotw\p{L}*|Латви\p{L}*|Riga'), code: 'LV', name: 'Letonia', bloc: Bloc.euNato),
    (re: _words(r'Estoni\p{L}*|Эстони\p{L}*|Tallinn'), code: 'EE', name: 'Estonia', bloc: Bloc.euNato),
    (re: _words(r'Finland\p{L}*|Finnish|Finlandia|Finlandii|fińsk\p{L}*|finlandais\p{L}*|finlandes\p{L}*|Финлянди\p{L}*|финск\p{L}*|Helsinki'), code: 'FI', name: 'Finlandia', bloc: Bloc.euNato),
    (re: _words(r'Romania\p{L}*|Rumanía|Roumanie|Rumuni\p{L}*|Румыни\p{L}*|Bucharest|Bucarest'), code: 'RO', name: 'Rumanía', bloc: Bloc.euNato),
    (re: _words(r'Israel\p{L}*'), code: 'IL', name: 'Israel', bloc: Bloc.intl),
  ];

  /// Medios que suelen ser el origen real de una noticia que repiten otros.
  static final _origins = <(RegExp, String)>[
    (RegExp(r'New York Times|\bNYT\b', caseSensitive: false), 'nyt'),
    (RegExp(r'Washington Post', caseSensitive: false), 'wapo'),
    (RegExp(r'Wall Street Journal|\bWSJ\b', caseSensitive: false), 'wsj'),
    (RegExp(r'\bReuters\b', caseSensitive: false), 'reuters'),
    (RegExp(r'\bAFP\b|France[- ]Presse', caseSensitive: false), 'afp'),
    (RegExp(r'\bAP\b|Associated Press'), 'ap'),
    (RegExp(r'\bTASS\b', caseSensitive: false), 'tass'),
    (RegExp(r'\bBloomberg\b', caseSensitive: false), 'bloomberg'),
    (RegExp(r'Daily Mail', caseSensitive: false), 'dailymail'),
    (RegExp(r'\bBBC\b'), 'bbc'),
  ];

  /// Actores que aparecen, con su posición en el texto.
  static List<({ActorTerm actor, int at})> actorsIn(String text) {
    final out = <({ActorTerm actor, int at})>[];
    for (final a in actors) {
      final m = a.re.firstMatch(text);
      if (m != null && !out.any((x) => x.actor.code == a.code)) out.add((actor: a, at: m.start));
    }
    out.sort((a, b) => a.at - b.at);
    return out;
  }

  static EvidenceType evidenceOf(String text) {
    if (_judicial.hasMatch(text)) return EvidenceType.judicial;
    if (_technical.hasMatch(text)) return EvidenceType.technical;
    if (_pattern.hasMatch(text)) return EvidenceType.pattern;
    if (_media.hasMatch(text)) return EvidenceType.unauthenticatedMedia;
    if (_motive.hasMatch(text)) return EvidenceType.motive;
    return EvidenceType.none;
  }

  /// El origen real de la información (para la independencia).
  static String originOf(Observation o) {
    final t = '${o.title} ${o.summary}';
    for (final (re, key) in _origins) {
      if (re.hasMatch(t)) return key;
    }
    final host = o.url == null ? null : Uri.tryParse(o.url!)?.host;
    return (host == null || host.isEmpty) ? o.sourceId : host.replaceFirst(RegExp(r'^www\.'), '');
  }

  static bool isIncident(Observation o) => incident.hasMatch('${o.title} ${o.summary}');

  static bool isDisputed(Observation o) {
    final t = '${o.title} ${o.summary}';
    return incident.hasMatch(t) && (accuse.hasMatch(t) || deny.hasMatch(t) || claimResponsibility.hasMatch(t));
  }

  static String actorName(String code) => actors.where((a) => a.code == code).firstOrNull?.name ?? code;
}

/// Lo que se sabe de la fuente de una observación (de la salud del centro).
typedef SourceInfo = ({Reliability reliability, Bloc bloc, String name});

/// Propone afirmaciones de una observación para un caso.
abstract class ClaimExtractor {
  Future<List<IntelClaim>> extract(Observation o, IntelCase c, SourceInfo? source);
}

/// Por reglas: quien habla es el primer actor antes del verbo; a quien
/// señala, el primero después. Si niega, contradice la hipótesis que le
/// señala a él.
class RuleClaimExtractor implements ClaimExtractor {
  const RuleClaimExtractor();

  @override
  Future<List<IntelClaim>> extract(Observation o, IntelCase c, SourceInfo? source) async {
    final text = '${o.title}. ${o.summary}'.trim();
    final verbAccuse = CaseRules.accuse.firstMatch(text);
    final verbDeny = CaseRules.deny.firstMatch(text);
    final verbClaim = CaseRules.claimResponsibility.firstMatch(text);
    final verb = [verbAccuse, verbDeny, verbClaim].whereType<RegExpMatch>().fold<RegExpMatch?>(
      null,
      (best, m) => best == null || m.start < best.start ? m : best,
    );
    if (verb == null) return const [];
    final found = CaseRules.actorsIn(text);
    final before = found.where((a) => a.at < verb.start).toList();
    final after = found.where((a) => a.at > verb.start).toList();
    final speaker = before.isEmpty ? null : before.last.actor;
    final origin = CaseRules.originOf(o);
    final claimant = speaker?.name ?? source?.name ?? o.sourceId;
    final bloc = speaker?.bloc ?? source?.bloc ?? Bloc.intl;
    Hypothesis? hypOf(String code) => c.hypotheses.where((h) => actorCodes(h.actor).contains(code)).firstOrNull;

    final supports = <String>{};
    final contradicts = <String>{};
    if (identical(verb, verbDeny)) {
      // «X niega»: contradice la hipótesis que señala a X.
      final denier = speaker?.code ?? (found.isEmpty ? null : found.first.actor.code);
      final h = denier == null ? null : hypOf(denier);
      if (h != null) contradicts.add(h.id);
    } else if (identical(verb, verbClaim)) {
      final h = speaker == null ? null : hypOf(speaker.code);
      if (h != null) supports.add(h.id);
    } else {
      // «X acusa a Y» / «Y, detrás de…»: apoya la hipótesis de Y.
      final target = after.where((a) => a.actor.code != speaker?.code).firstOrNull?.actor ??
          before.where((a) => a.actor.code != speaker?.code).firstOrNull?.actor;
      final h = target == null ? null : hypOf(target.code);
      if (h != null) {
        supports.add(h.id);
        contradicts.addAll(c.hypotheses.where((x) => x.id != h.id).map((x) => x.id));
      }
    }
    if (supports.isEmpty && contradicts.isEmpty) return const [];
    return [
      IntelClaim(
        id: stableId('claim', '${c.id}|$claimant|${supports.join(',')}|${contradicts.join(',')}|$origin'),
        caseId: c.id,
        text: o.title,
        claimant: claimant,
        claimantBloc: bloc,
        at: o.at,
        sourceId: o.sourceId,
        url: o.url,
        lang: o.lang,
        evidence: CaseRules.evidenceOf(text),
        reliability: source?.reliability ?? Reliability.f,
        credibility: Credibility.unknown,
        supports: supports,
        contradicts: contradicts,
        origin: origin,
      ),
    ];
  }
}

/// Códigos de actor de una hipótesis ("UA,US" → {UA, US}).
Set<String> actorCodes(String? actor) => {
  for (final a in (actor ?? '').split(',').map((s) => s.trim().toUpperCase()))
    if (a.isNotEmpty) a,
};
