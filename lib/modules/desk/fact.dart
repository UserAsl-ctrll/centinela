import '../../core/countries.dart';
import '../../core/events.dart';
import '../../core/news.dart';
import '../../core/rule_quality.dart';
import '../../core/situation.dart';

/// Lo que se mira de un aviso o de una situación para saber si cuenta un
/// hecho que ya conocemos.
class FactTrace {
  const FactTrace({
    required this.family,
    this.countries = const {},
    this.topic,
    this.words = const {},
    this.refs = const {},
    this.rule,
    this.situationId,
    this.byWords = true,
  });

  /// Qué parte de Centinela lo trae.
  final String family;
  final Set<String> countries;
  final String? topic;
  final Set<String> words;
  final Set<String> refs;
  final String? rule;
  final String? situationId;

  /// false: solo se une por identificador, nunca por parecido.
  final bool byWords;

  static FactTrace ofAlert(Alert a) {
    // Sin país declarado, los que nombra el título (las palabras ya vienen con
    // el país igualado: «Turquía» y «Turkey» son la misma).
    final countries = a.country != null
        ? {a.country!}
        : {for (final c in Countries.mentionedIn('${a.title} , ${NewsDesk.words(a.title).join(' ')}')) c.code};
    return FactTrace(
      family: familyOf(a.ruleId),
      countries: countries,
      topic: a.topic,
      words: wordsOf(a.title, countries),
      refs: refsOf(a.refs, '${a.title} ${a.body}'),
      rule: a.ruleId,
      byWords: a.level != AlertLevel.info && a.ruleId != 'world:more' && !a.ruleId.startsWith('personal:'),
    );
  }

  static FactTrace ofSituation(Situation s) => FactTrace(
    family: 'situation:${s.domain.name}',
    countries: s.places,
    topic: s.domain.name,
    words: wordsOf(s.title, s.places),
    refs: refsOf([for (final e in s.evidence) ...[e.id, ?e.url]], s.title),
    situationId: s.id,
  );

  /// `watch:news:…` → `watch:news`; `world:near:gdacs:…` → `world:gdacs`.
  static String familyOf(String ruleId) => RuleQuality.familyOf(ruleId);

  static String familyName(String f) => switch (f) {
    'watch:news' => 'Noticias',
    'watch:sweep' => 'Barrido de prensa mundial',
    'watch:east' => 'Flanco Este',
    'watch:dims' => 'Ciber, energía y espacio',
    'watch:imint' => 'Vigía por satélite',
    'watch:fix' => 'Casos',
    'family' => 'Nivel de tu familia',
    'tension' => 'Tensión social',
    'personal' => 'Lo que te importa',
    'storm' => 'Barómetro',
    _ when f.startsWith('world:') => 'Avisos del mundo (${f.substring(6).toUpperCase()})',
    _ when f.startsWith('situation:') =>
      'Situaciones: ${SituationDomain.values.where((d) => d.name == f.substring(10)).firstOrNull?.label ?? 'otras'}',
    _ => 'Otros avisos',
  };

  static final _cve = RegExp(r'cve-\d{4}-\d{3,}', caseSensitive: false);

  /// Los ids dados, más los que se reconocen en el texto (un fallo de
  /// seguridad tiene el mismo número lo cuente quien lo cuente).
  static Set<String> refsOf(Iterable<String> refs, String text) => {
    ...refs,
    for (final m in _cve.allMatches(text)) m.group(0)!.toUpperCase(),
  };

  static const _alias = {
    'disturbio': 'riot',
    'emeut': 'riot',
    'emeute': 'riot',
    'rellen': 'riot',
    'altercado': 'riot',
    'violent': 'riot',
    'violenta': 'riot',
    'violento': 'riot',
  };

  /// Palabras que salen en cualquier aviso: no unen nada.
  static const _weak = {
    'fuera', 'normal', 'aviso', 'nivel', 'alerta', 'critico', 'critica', 'cambio', 'mundo', 'attack', 'killed',
    'injured', 'war', 'police', 'government', 'president', 'minister', 'importante', 'grave', 'rectificacion', 'empeora',
    'indicio', 'nuevo', 'posible', 'zona', 'cerca', 'gran', 'grande', 'major', 'big', 'report', 'afirmacion', 'caso', //
  };

  static Set<String> wordsOf(String text, Set<String> countries) {
    final names = {
      for (final c in countries)
        if (Countries.byCode(c) case final x?) ...{...NewsDesk.words(x.name), ...NewsDesk.words(x.english)},
    };
    return {
      for (final w in NewsDesk.words(text))
        if (!names.contains(w) && !_weak.contains(w)) _alias[w] ?? w,
    };
  }

  /// Lo que se cuenta por país entero (un pico de disturbios en Francia) une
  /// con cualquier hecho concreto de ese país y tema.
  static bool broad(String family) => family == 'watch:sweep' || family == 'tension';

  /// Temas atados a un sitio: mismo país y mismo tema suele ser lo mismo.
  static const _placeBound = {'military', 'hybrid', 'social', 'natural', 'health', 'energy', 'cbrn'};

  /// ¿Cuentan lo mismo? Conservador: ante la duda son dos hechos, porque unir
  /// de más esconde el segundo.
  static bool alike(FactTrace a, DeskFact f) {
    if (!a.byWords) return false;
    // Quien los trae ya los distingue, salvo que sea el mismo texto otra vez.
    if (f.families.contains(a.family)) {
      return a.countries.isNotEmpty &&
          a.words.length >= 3 && a.words.length == f.words.length &&
          f.words.containsAll(a.words) &&
          a.countries.length == f.countries.length &&
          f.countries.containsAll(a.countries);
    }
    final shared = a.words.intersection(f.words);
    final least = a.words.length < f.words.length ? a.words.length : f.words.length;
    final overlap = least == 0 ? 0.0 : shared.length / least;
    if (a.countries.isEmpty || f.countries.isEmpty) return shared.length >= 3 && overlap >= 0.5;
    if (a.countries.intersection(f.countries).isEmpty) return false;
    final wide = broad(a.family) || f.families.any(broad);
    if (a.topic == null || f.topic == null) return shared.length >= (wide ? 1 : 2);
    if (a.topic != f.topic) return shared.length >= 2 && overlap >= 0.5;
    if (!_placeBound.contains(a.topic)) return shared.length >= 2;
    return wide || shared.isNotEmpty;
  }
}

/// Un hecho del que se ha avisado (o que espera turno), con todo lo que lo
/// sostiene. Se guarda entero: sobrevive a un cierre de la app.
class DeskFact {
  DeskFact({required this.id, required this.title, required this.body, required this.firstAt, required this.lastAt});
  final String id;
  String title;
  String body;
  final DateTime firstAt;
  DateTime lastAt;

  Set<String> rules = {};
  Set<String> families = {};
  Set<String> refs = {};
  Set<String> countries = {};
  Set<String> words = {};
  String? topic;
  List<String> why = [];
  List<String> merged = [];

  /// Lo que dicen los avisos: 0 informativo, 1 importante, 2 crítico (−1: de
  /// momento solo lo trae una situación).
  int level = -1;
  bool official = false;
  bool authority = false;
  bool wordsOnly = true;
  int origins = 0;
  Set<String> originKeys = {};
  int? reach;

  String? situationId;
  int version = 0;

  /// Nivel que le da la situación, ya con la regla de confirmación aplicada.
  ActionTier situationTier = ActionTier.watch;

  ActionTier tier = ActionTier.watch;
  DateTime? deliveredAt;
  DateTime? soundedAt;
  ActionTier? soundedTier;

  /// Desde cuándo espera turno para sonar.
  DateTime? queuedAt;
  bool closed = false;

  static String? _iso(DateTime? t) => t?.toIso8601String();
  static DateTime? _date(Object? s) => s is String ? DateTime.tryParse(s) : null;
  static Set<String> _set(Object? l) => {for (final x in (l as List? ?? const [])) '$x'};
  static List<String> _list(Object? l) => [for (final x in (l as List? ?? const [])) '$x'];
  static ActionTier? tierNamed(Object? n) => ActionTier.values.where((t) => t.name == n).firstOrNull;

  Map<String, Object?> toJson() => {
    'id': id,
    't': title,
    'b': body,
    'f': _iso(firstAt),
    'l': _iso(lastAt),
    'r': rules.toList(),
    'fa': families.toList(),
    're': refs.toList(),
    'c': countries.toList(),
    'w': words.toList(),
    'to': ?topic,
    'y': why,
    'm': merged,
    'lv': level,
    'o': official,
    'au': authority,
    'wo': wordsOnly,
    'n': origins,
    'k': originKeys.toList(),
    'rc': ?reach,
    's': ?situationId,
    'v': version,
    'st': situationTier.name,
    'ti': tier.name,
    'd': ?_iso(deliveredAt),
    'so': ?_iso(soundedAt),
    'sot': ?soundedTier?.name,
    'q': ?_iso(queuedAt),
    'x': closed,
  };

  static DeskFact? fromJson(Object? j) {
    if (j is! Map) return null;
    final f = _date(j['f']), l = _date(j['l']);
    if (j['id'] is! String || f == null || l == null) return null;
    return DeskFact(id: j['id'] as String, title: '${j['t']}', body: '${j['b']}', firstAt: f, lastAt: l)
      ..rules = _set(j['r'])
      ..families = _set(j['fa'])
      ..refs = _set(j['re'])
      ..countries = _set(j['c'])
      ..words = _set(j['w'])
      ..topic = j['to'] as String?
      ..why = _list(j['y'])
      ..merged = _list(j['m'])
      ..level = (j['lv'] as num?)?.toInt() ?? -1
      ..official = j['o'] == true
      ..authority = j['au'] == true
      ..wordsOnly = j['wo'] == true
      ..origins = (j['n'] as num?)?.toInt() ?? 0
      ..originKeys = _set(j['k'])
      ..reach = (j['rc'] as num?)?.toInt()
      ..situationId = j['s'] as String?
      ..version = (j['v'] as num?)?.toInt() ?? 0
      ..situationTier = tierNamed(j['st']) ?? ActionTier.watch
      ..tier = tierNamed(j['ti']) ?? ActionTier.watch
      ..deliveredAt = _date(j['d'])
      ..soundedAt = _date(j['so'])
      ..soundedTier = tierNamed(j['sot'])
      ..queuedAt = _date(j['q'])
      ..closed = j['x'] == true;
  }
}

/// Un aviso que sonó y cómo acabó.
class LedgerEntry {
  LedgerEntry({
    required this.factId,
    required this.title,
    required this.at,
    required this.tier,
    required this.families,
    required this.official,
  });
  final String factId;
  final String title;
  final DateTime at;
  final ActionTier tier;
  final Set<String> families;
  bool official;

  SoundedOutcome outcome = SoundedOutcome.open;
  String reason = '';

  /// La última vez que se vio que dos orígenes (o uno oficial) lo sostenían.
  DateTime? supportAt;

  /// Se acabó sin que nadie lo desmintiera.
  bool ended = false;

  Map<String, Object?> toJson() => {
    'id': factId,
    't': title,
    'at': at.toIso8601String(),
    'ti': tier.name,
    'fa': families.toList(),
    'o': official,
    'r': outcome.name,
    'y': reason,
    's': ?supportAt?.toIso8601String(),
    'e': ended,
  };

  static LedgerEntry? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = DeskFact._date(j['at']);
    if (at == null) return null;
    return LedgerEntry(
        factId: '${j['id']}',
        title: '${j['t']}',
        at: at,
        tier: DeskFact.tierNamed(j['ti']) ?? ActionTier.prepare,
        families: DeskFact._set(j['fa']),
        official: j['o'] == true,
      )
      ..outcome = SoundedOutcome.values.where((o) => o.name == j['r']).firstOrNull ?? SoundedOutcome.open
      ..reason = '${j['y'] ?? ''}'
      ..supportAt = DeskFact._date(j['s'])
      ..ended = j['e'] == true;
  }
}
