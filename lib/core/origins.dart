/// Contar orígenes, no medios: diez medios que copian una agencia son uno.
library;

import 'countries.dart';
import 'news.dart';
import 'strategic_filter.dart';
import 'watch.dart';

/// Un titular con lo justo para saber de quién sale.
/// Lo que el catálogo de fuentes sabe de quien firma un titular.
class OriginHint {
  const OriginHint({this.stake, this.owner, this.body = false});

  /// En nombre de quién habla: código de país, NATO, EU, UN…, o «company».
  final String? stake;
  final String? owner;

  /// Un organismo técnico o científico (OMS, un CERT, el OIEA): tiene sus
  /// propios datos, no copia a la prensa.
  final bool body;
}

typedef OriginText = ({String id, String title, String summary, String outlet, String? url, String lang, Bloc bloc});

abstract final class Origins {
  static final _agencies = <String, RegExp>{
    'reuters': RegExp(r'\breuters\b'),
    'afp': RegExp(r'\bafp\b|france presse'),
    'ap': RegExp(r'associated press|\(ap\)'),
    'efe': RegExp(r'\bagencia efe\b|\(efe\)'),
    'belga': RegExp(r'\(belga\)|agence belga|persbureau belga|belga news'),
    'dpa': RegExp(r'\bdpa\b'),
    'ansa': RegExp(r'\bansa\b'),
    'tass': RegExp(r'\btass\b'),
    'xinhua': RegExp(r'\bxinhua\b'),
    'interfax': RegExp(r'\binterfax\b'),
    'anadolu': RegExp(r'\banadolu\b'),
    'bloomberg': RegExp(r'\bbloomberg\b'),
  };

  /// De quién sale un titular. Si cita una agencia, de ella. Si no, los medios
  /// del mismo bloque e idioma cuentan como uno solo: suelen beber de la misma
  /// agencia sin decirlo. Es a propósito corto: para sonar hacen falta voces
  /// de verdad distintas.
  static String keyOf(NewsRef r) {
    if (r.stake case final s?) return s == 'company' ? 'empresa:${r.owner ?? r.outlet}' : 'estado:$s';
    final t = NewsDesk.fold('${r.title} ${r.summary}');
    for (final e in _agencies.entries) {
      if (e.value.hasMatch(t)) return 'agencia:${e.key}';
    }
    return 'prensa:${r.bloc.name}:${r.lang}';
  }

  static Set<String> ofNews(Iterable<NewsRef> refs) => {for (final r in refs) keyOf(r)};

  static bool isPress(String key) => key.startsWith('prensa:') || key.startsWith('agencia:');

  /// Los que de verdad son independientes. GDELT solo cuenta lo que dice la
  /// prensa: al lado de la prensa no añade nada, y él solo es uno.
  static Set<String> independent(Set<String> keys) =>
      keys.any(isPress) ? {for (final k in keys) if (k != 'gdelt') k} : keys;

  // ── Quién está detrás de cada titular ────────────────────────────────

  /// Medios que comparten dueño: lo que dice uno lo suele decir el otro.
  static const _owners = <String, Set<String>>{
    'mediahuis': {'nieuwsblad', 'standaard', 'gazet van antwerpen', 'het belang van limburg', 'irish independent', 'telegraaf'},
    'dpg': {'het laatste nieuws', 'hln', 'de morgen', 'volkskrant', 'algemeen dagblad', 'rtl nieuws'},
    'rossel': {'le soir', 'sudinfo', 'la voix du nord'},
    'ipm': {'la libre', 'la derniere heure', 'dh les sports'},
    'france-medias': {'france 24', 'france24', 'rfi'},
    'bbc': {'bbc'},
    'dw': {'dw', 'deutsche welle'},
    'euronews': {'euronews', 'africanews'},
    'springer': {'politico', 'bild', 'die welt', 'business insider'},
    'news-corp': {'wall street journal', 'wsj', 'the times', 'the sun', 'fox news'},
    'prisa': {'el pais', 'cadena ser'},
    'vocento': {'abc'},
  };

  /// Medios y canales del Estado, o que hablan por él, y de qué país.
  static const _stateVoices = <String, String>{
    'tass': 'RU', 'interfax': 'RU', 'ria': 'RU', 'kremlin': 'RU', 'mod_russia': 'RU', 'minoborony': 'RU', //
    'sputnik': 'RU', 'rossiya': 'RU', 'globalaffairs': 'RU', 'belta': 'BY', 'modmilby': 'BY',
    'cgtn': 'CN', 'xinhua': 'CN', 'global times': 'CN', 'china.org': 'CN', 'ecns': 'CN', //
    'mehr': 'IR', 'tehran times': 'IR', 'irna': 'IR', 'press tv': 'IR', 'anadolu': 'TR', 'trt': 'TR',
  };

  /// Países sobre los que un medio estatal es parte, no testigo.
  static const _stakes = <String, Set<String>>{
    'RU': {'RU', 'UA', 'BY', 'NATO', 'EU', 'US', 'PL', 'LT', 'LV', 'EE', 'FI', 'SE', 'NO', 'DK', 'DE', 'MD', 'GE', 'RO'},
    'BY': {'BY', 'RU', 'UA', 'PL', 'LT', 'LV', 'NATO', 'EU'},
    'CN': {'CN', 'TW', 'HK', 'JP', 'PH', 'US', 'IN'},
    'IR': {'IR', 'IL', 'US', 'SA', 'IQ', 'YE', 'LB', 'SY'},
    'TR': {'TR', 'GR', 'CY', 'SY', 'IQ'},
    'UA': {'UA', 'RU', 'BY'},
    'US': {'US', 'RU', 'CN', 'IR', 'IL', 'UA', 'VE', 'CU', 'KP', 'TW', 'NATO'},
    'NATO': {'NATO', 'RU', 'UA', 'BY', 'US', 'EU'},
    'EU': {'EU', 'RU', 'UA', 'BY', 'GB', 'US', 'CN'},
    'IL': {'IL', 'PS', 'IR', 'LB', 'SY', 'YE', 'TR', 'QA'},
    'PS': {'PS', 'IL'},
    'QA': {'QA', 'PS', 'IL', 'SA', 'AE', 'EG'},
    'SA': {'SA', 'IR', 'YE', 'QA', 'IL'},
    'AE': {'AE', 'YE', 'SD', 'IR', 'QA'},
    'SY': {'SY', 'IL', 'TR', 'IR', 'LB'},
    'LB': {'LB', 'IL', 'SY', 'IR', 'US'},
    'IN': {'IN', 'PK', 'CN', 'BD'},
    'TW': {'TW', 'CN', 'US'},
    'KR': {'KR', 'KP', 'JP'},
    'JP': {'JP', 'CN', 'KP', 'KR', 'RU'},
    'GB': {'GB', 'RU', 'UA', 'EU', 'NATO'},
    'FR': {'FR', 'RU', 'UA', 'EU', 'NATO', 'ML', 'NE', 'BF', 'DZ'},
    'DE': {'DE', 'RU', 'UA', 'EU', 'NATO'},
    'PL': {'PL', 'RU', 'BY', 'UA', 'DE', 'EU', 'NATO'},
    'LT': {'LT', 'RU', 'BY', 'UA', 'NATO'},
    'LV': {'LV', 'RU', 'BY', 'UA', 'NATO'},
    'EE': {'EE', 'RU', 'UA', 'NATO'},
    'FI': {'FI', 'RU', 'NATO'},
    'VE': {'VE', 'US', 'CO', 'GY'},
    'CU': {'CU', 'US'},
  };

  static final _wordCache = <String, RegExp>{};
  static bool _hasWord(String text, String w) =>
      text.contains(w) && (_wordCache[w] ??= RegExp('(^|[^a-z0-9])${RegExp.escape(w)}([^a-z0-9]|\$)')).hasMatch(text);

  static final _otherInterfax = RegExp(r'interfax[- ]ukra\w*|interfax\.com\.ua');

  /// El Estado por el que habla un medio (null: ninguno que sepamos).
  static String? stateOf(String outlet, String? url) {
    // Interfax-Ukraine no es la Interfax de Moscú: son dos agencias distintas.
    final o = NewsDesk.fold('$outlet ${url ?? ''}').replaceAll(_otherInterfax, ' ');
    for (final e in _stateVoices.entries) {
      if (_hasWord(o, e.key)) return e.value;
    }
    return null;
  }

  /// ¿Es parte interesada en lo que cuenta? Un medio estatal ruso, sobre
  /// Rusia, Ucrania o la OTAN, sí: se enseña marcado y no cuenta como testigo.
  static bool interested(String outlet, String? url, Set<String> about) {
    final s = stateOf(outlet, url);
    return s != null && (_stakes[s] ?? {s}).any(about.contains);
  }

  /// Lo mismo, cuando el catálogo ya dice en nombre de quién habla. Una empresa
  /// siempre es parte en lo que cuenta; un Estado, en lo suyo y en lo de sus
  /// rivales.
  static bool interestedStake(String stake, Set<String> about) =>
      stake == 'company' || (_stakes[stake] ?? {stake}).any(about.contains);

  static String? _agencyIn(String folded) {
    for (final e in _agencies.entries) {
      if (e.value.hasMatch(folded)) return e.key;
    }
    return null;
  }

  static String? _ownerOf(String outlet) {
    final o = NewsDesk.fold(outlet);
    for (final e in _owners.entries) {
      if (e.value.any((w) => _hasWord(o, w))) return e.key;
    }
    return null;
  }

  /// Las palabras que cuentan de un titular, también en cirílico.
  static Set<String> bag(String title) => {
    ...NewsDesk.words(title),
    for (final t in StrategicFilter.tokens(title))
      if (t.length > 4 && t.codeUnitAt(0) >= 0x430) t.substring(0, 5),
  };

  /// Parecido de dos titulares por sus palabras (0–1).
  static double likeness(Set<String> a, Set<String> b) {
    if (a.isEmpty || b.isEmpty) return 0;
    final common = a.where(b.contains).length;
    return common / (a.length + b.length - common);
  }

  /// El mismo texto con un par de palabras cambiadas.
  static const copyOver = 0.75;

  /// De quién sale cada titular de un mismo suceso, por id. Por este orden:
  /// 1. habla por un Estado: ese Estado;
  /// 2. cita una agencia: la agencia;
  /// 3. es casi igual que otro anterior: el origen de aquel;
  /// 4. comparte dueño con otro medio ya visto: el origen de aquel;
  /// 5. si no, los del mismo bloque e idioma cuentan como uno.
  ///
  /// [hints] trae, por id, lo que dice el catálogo: manda sobre lo que se
  /// adivina por el nombre.
  static Map<String, String> of(List<OriginText> items, {Map<String, OriginHint> hints = const {}}) {
    final out = <String, String>{};
    final seen = <({Set<String> words, String origin})>[];
    // Los que citan agencia, primero: así sus copias heredan la agencia.
    final cited = <String, String>{};
    for (final x in items) {
      final h = hints[x.id];
      final state = h == null ? stateOf(x.outlet, x.url) : h.stake;
      if (state == 'company') {
        cited[x.id] = 'empresa:${h?.owner ?? x.outlet}';
      } else if (state != null) {
        cited[x.id] = 'estado:$state';
      } else if (_agencyIn(NewsDesk.fold('${x.title} ${x.summary}')) case final a?) {
        cited[x.id] = 'agencia:$a';
      } else if (h?.body ?? false) {
        cited[x.id] = 'organismo:${h?.owner ?? x.outlet}';
      }
    }
    final byOwner = <String, String>{};
    for (final x in [
      for (final i in items) if (cited.containsKey(i.id)) i,
      for (final i in items) if (!cited.containsKey(i.id)) i,
    ]) {
      final words = bag(x.title);
      var origin = cited[x.id];
      if (origin == null) {
        if (words.length >= 4) {
          origin = seen.where((s) => likeness(s.words, words) >= copyOver).firstOrNull?.origin;
        }
        final own = 'prensa:${x.bloc.name}:${x.lang}';
        final owner = hints[x.id]?.owner ?? _ownerOf(x.outlet);
        origin ??= owner == null ? own : byOwner[owner] ??= own;
      }
      out[x.id] = origin;
      seen.add((words: words, origin: origin));
    }
    return out;
  }

  /// El origen, dicho para quien lee.
  static String label(String key) {
    final p = key.split(':');
    return switch (p.first) {
      'agencia' => 'Agencia ${_agencyNames[p.last] ?? p.last}',
      'estado' when _blocks.containsKey(p.last) => 'Voz oficial: ${_blocks[p.last]}',
      'estado' => 'Voz del Estado: ${_stateNames[p.last] ?? Countries.byCode(p.last)?.name ?? p.last}',
      'empresa' => 'La propia empresa: ${p.skip(1).join(':')}',
      'organismo' => 'Organismo: ${p.skip(1).join(':')}',
      'prensa' when p.length == 3 =>
        'Prensa ${_blocNames[p[1]] ?? p[1]} en ${_langNames[p[2]] ?? p[2]}',
      _ => key,
    };
  }

  static const _agencyNames = {
    'reuters': 'Reuters', 'afp': 'AFP', 'ap': 'AP', 'efe': 'EFE', 'belga': 'Belga', 'dpa': 'dpa', 'ansa': 'ANSA', //
    'tass': 'TASS', 'xinhua': 'Xinhua', 'interfax': 'Interfax', 'anadolu': 'Anadolu', 'bloomberg': 'Bloomberg',
  };
  static const _blocks = {'NATO': 'OTAN', 'EU': 'Unión Europea', 'UN': 'Naciones Unidas', 'OPEC': 'OPEP'};
  static const _stateNames = {'RU': 'Rusia', 'BY': 'Bielorrusia', 'CN': 'China', 'IR': 'Irán', 'TR': 'Turquía'};
  static const _blocNames = {
    'euNato': 'europea', 'us': 'de EE. UU.', 'russia': 'rusa', 'china': 'china', 'iran': 'iraní', 'turkey': 'turca', //
    'india': 'india', 'arab': 'árabe', 'latam': 'latinoamericana', 'africa': 'africana', 'asia': 'asiática',
    'intl': 'internacional',
  };
  static const _langNames = {
    'es': 'español', 'en': 'inglés', 'fr': 'francés', 'nl': 'neerlandés', 'de': 'alemán', 'uk': 'ucraniano', //
    'ru': 'ruso', 'pl': 'polaco', 'ro': 'rumano',
  };
}
