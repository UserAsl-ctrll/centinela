import '../../core/countries.dart';
import '../../core/news.dart';
import '../../core/strategic_filter.dart';

/// Quién habla: junta «el Kremlin», «Moscú» y «TASS» en «Rusia». Los
/// tribunales, fiscalías y organismos se quedan aparte: no son la voz de su
/// gobierno.
abstract final class Sides {
  static const _names = <String, List<String>>{
    'Rusia': ['rusia', 'ruso', 'rusa', 'russia', 'russian', 'kremlin', 'moscu', 'moscow', 'moskou', 'moskau', 'moscou', 'mosca', 'putin', 'lavrov', 'peskov', 'zajarova', 'tass', 'росси', 'росі', 'кремл', 'москв', 'росатом'],
    'Ucrania': ['ucrania', 'ucraniano', 'ucraniana', 'ukraine', 'ukrainian', 'kiev', 'kyiv', 'zelenski', 'zelensky', 'zelenskyy', 'украин', 'україн', 'киев', 'київ'],
    'Estados Unidos': [
      'estados unidos', 'ee. uu.', 'ee.uu.', 'eeuu', 'united states', 'u.s.', 'us', 'usa', 'washington', 'casa blanca', //
      'white house', 'pentagono', 'pentagon', 'estadounidense', 'estadounidenses', 'trump', 'rubio', 'hegseth',
    ],
    'China': ['china', 'chino', 'pekin', 'beijing', 'chinese', 'xinhua'],
    'Unión Europea': ['union europea', 'ue', 'eu', 'european union', 'comision europea', 'european commission', 'bruselas', 'consejo europeo'],
    'OTAN': ['otan', 'nato', 'alianza atlantica'],
    'Irán': ['iran', 'irani', 'teheran', 'tehran', 'iranian'],
    'Israel': ['israel', 'israeli', 'netanyahu', 'fdi', 'idf'],
    'Hamás': ['hamas'],
    'Autoridades de Gaza': ['ministerio de sanidad de gaza', 'gaza', 'autoridades de gaza'],
    'Autoridad Palestina': ['autoridad palestina', 'palestina', 'palestinian authority'],
    'Polonia': ['polonia', 'polaco', 'varsovia', 'poland', 'warsaw', 'polish'],
    'Alemania': ['alemania', 'berlin', 'germany', 'german', 'aleman'],
    'Francia': ['francia', 'paris', 'france', 'french', 'frances'],
    'Reino Unido': ['reino unido', 'londres', 'united kingdom', 'uk', 'britain', 'british', 'britanico'],
    'Bélgica': ['belgica', 'belga', 'belgium', 'belgian'],
    'Países Bajos': ['paises bajos', 'netherlands', 'holanda', 'dutch', 'la haya'],
    'España': ['espana', 'espanol', 'espanola', 'madrid', 'spain', 'spanish', 'moncloa'],
    'Finlandia': ['finlandia', 'helsinki', 'finland', 'finnish'],
    'Suecia': ['suecia', 'estocolmo', 'sweden', 'swedish'],
    'Dinamarca': ['dinamarca', 'copenhague', 'denmark', 'danish'],
    'Noruega': ['noruega', 'oslo', 'norway'],
    'Estonia': ['estonia', 'tallin', 'tallinn'],
    'Letonia': ['letonia', 'riga', 'latvia'],
    'Lituania': ['lituania', 'vilna', 'vilnius', 'lithuania'],
    'Bielorrusia': ['bielorrusia', 'minsk', 'belarus', 'lukashenko'],
    'Turquía': ['turquia', 'ankara', 'turkey', 'turkiye', 'erdogan'],
    'Taiwán': ['taiwan', 'taipei'],
    'Filipinas': ['filipinas', 'manila', 'philippines', 'philippine'],
    'Japón': ['japon', 'tokio', 'japan'],
    'India': ['india', 'nueva delhi', 'new delhi'],
    'Pakistán': ['pakistan', 'islamabad'],
    'Corea del Norte': ['corea del norte', 'pyongyang', 'north korea'],
    'Corea del Sur': ['corea del sur', 'seul', 'south korea'],
    'Siria': ['siria', 'damasco', 'syria'],
    'Arabia Saudí': ['arabia saudi', 'arabia saudita', 'riad', 'riyadh', 'saudi arabia'],
    'Azerbaiyán': ['azerbaiyan', 'baku', 'azerbaijan'],
    'Georgia': ['georgia', 'tiflis', 'tbilisi'],
    'Venezuela': ['venezuela', 'caracas'],
    'Hungría': ['hungria', 'budapest', 'hungary'],
    'Serbia': ['serbia', 'belgrado', 'belgrade'],
    'Irak': ['irak', 'bagdad', 'iraq'],
    'Cuba': ['cuba', 'cubano', 'cubana', 'la habana', 'havana', 'diaz-canel'],
    'Malasia': ['malasia', 'malaysia'],
  };

  /// Código de la ficha de actor de cada parte.
  static const codes = <String, String>{
    'Rusia': 'RU', 'Ucrania': 'UA', 'Estados Unidos': 'US', 'China': 'CN', 'Unión Europea': 'EU', 'OTAN': 'NATO', //
    'Irán': 'IR', 'Israel': 'IL', 'Polonia': 'PL', 'Alemania': 'DE', 'Francia': 'FR', 'Reino Unido': 'GB', //
    'Bélgica': 'BE', 'Finlandia': 'FI', 'Estonia': 'EE', 'Letonia': 'LV', 'Lituania': 'LT', 'Bielorrusia': 'BY', //
    'Turquía': 'TR', 'Taiwán': 'TW', 'Japón': 'JP', 'India': 'IN', 'Pakistán': 'PK', 'Corea del Norte': 'KP', //
    'Siria': 'SY', 'Arabia Saudí': 'SA', 'Venezuela': 'VE', 'Hungría': 'HU', 'Serbia': 'RS',
  };
  static final _byCode = {for (final e in codes.entries) e.value: e.key};
  static String? ofCode(String? code) => _byCode[code];

  /// Instituciones que hablan por sí mismas, no por su gobierno.
  static final _institution = RegExp(
    r'fiscal|tribunal|juez|jueza|corte |court|prosecut|juzgado|justicia|judge|oiea|iaea|onu\b|\bun\b|naciones unidas|united nations|'
    r'\boms\b|\bwho\b|opaq|opcw|entso|enisa|ecdc|osce|human rights|amnist|cruz roja|red cross|comision de investigacion|'
    r'\boaci\b|icao|panel|experto|expert|comision indep|commission|mision de|investigadores|investigators|informe|report|periodista|journalist|hersh|operador|abogad|defensa del|lawyer',
  );

  static bool institution(String name) => _institution.hasMatch(NewsDesk.fold(name));

  /// Nombre de la parte. Lo que no se reconoce se queda como está, recortado.
  static String of(String raw) {
    final t = raw.replaceAll(RegExp(r'[«»"“”*]'), '').trim();
    if (t.isEmpty) return '';
    final f = NewsDesk.fold(t);
    if (RegExp(r'asamblea general|general assembly|^onu$|^un$|naciones unidas|united nations').hasMatch(f)) return 'ONU';
    if (_institution.hasMatch(f)) return _spanish(t, f);
    String? best;
    var at = 1 << 20;
    for (final e in _names.entries) {
      for (final n in e.value) {
        final i = _find(n, f);
        if (i >= 0 && i < at) {
          at = i;
          best = e.key;
        }
      }
    }
    if (best != null) return best;
    // Los demás países, por el léxico («Le Caire», «Addis Abeba»).
    final v = StrategicFilter.places(t);
    if (v.states.length == 1 && v.organizations.isEmpty) {
      if (ofCode(v.states.single) ?? Countries.byCode(v.states.single)?.name case final name?) return name;
    }
    return _cap(t);
  }

  static final _words = <String, RegExp>{};

  /// Dónde sale [name] en [folded] (−1: no sale). En cirílico, la raíz.
  static int _find(String name, String folded) => name.codeUnitAt(0) >= 0x400
      ? folded.indexOf(name)
      : ((_words[name] ??= RegExp('(?:^|[^a-z0-9])${RegExp.escape(name)}(?![a-z0-9])')).firstMatch(folded)?.start ?? -1);

  /// ¿El texto nombra de verdad a [side]? El modelo a veces pone en boca de
  /// alguien que ni aparece.
  static bool mentioned(String side, String text) {
    final f = NewsDesk.fold(text);
    if (_names[side] case final names?) return names.any((n) => _find(n, f) >= 0);
    if (_states[side] case final code?) return StrategicFilter.places(text).states.contains(code);
    final s = NewsDesk.fold(side);
    for (final (a, b) in _pairs) {
      if (a.hasMatch(s)) return b.hasMatch(f);
    }
    return s.split(RegExp(r'[^\p{L}0-9]+', unicode: true)).any((w) => w.length > 3 && f.contains(w.length > 6 ? w.substring(0, 6) : w));
  }

  /// La misma institución, como la dice el modelo y como sale en el original.
  static final _pairs = <(RegExp, RegExp)>[
    (RegExp('fiscal|prosecut'), RegExp('fiscal|prosecut|parquet|anklage|bundesanwalt|прокур')),
    (RegExp('tribunal|corte|court|juez'), RegExp('tribunal|corte|court|judge|juez|rechtbank|gericht|cour |суд')),
    (RegExp(r'\bonu\b|naciones unidas|asamblea general|general assembly'), RegExp(r'\bonu\b|\bun\b|naciones unidas|united nations|assembly|оон')),
    (RegExp('oiea|iaea'), RegExp('oiea|iaea|atomic energy|магатэ')),
    (RegExp(r'\boms\b|\bwho\b|organizacion mundial de la salud'), RegExp(r'\boms\b|\bwho\b|world health')),
  ];

  /// Con su artículo, para dentro de una frase: «la ONU», «el OIEA».
  static String withArticle(String side) {
    final f = NewsDesk.fold(side);
    if (RegExp(r'^(?:fiscalia|onu|otan|union europea|comision|oms|autoridad|mision|corte|oaci|opaq|tripulacion|agencia|presidencia|oposicion|cia|asamblea)\b').hasMatch(f)) {
      return 'la $side';
    }
    if (RegExp(r'^(?:tribunal|oiea|panel|gobierno|ministerio|presidente|ecdc|operador|informe|kremlin)\b').hasMatch(f)) return 'el $side';
    if (RegExp(r'^autoridades\b').hasMatch(f)) return 'las $side';
    if (RegExp(r'^(?:inspectores|investigadores|documentos|fiscales)\b').hasMatch(f)) return 'los $side';
    return side.startsWith('La ') ? 'l${side.substring(1)}' : side;
  }

  /// ¿Habla [side] en este texto, o solo se la nombra? «Rusia niega…»,
  /// «según Rusia…».
  static bool voiced(String side, String text) {
    final names = _names[side] ?? [NewsDesk.fold(side)];
    for (final part in NewsDesk.fold(text).split(RegExp(r'[.;,]|\bmientras\b|\by (?=\w+ (?:lo )?(?:dice|afirma|sostiene|niega|acusa|asegura|rechaza))'))) {
      for (final n in names) {
        final i = _find(n, part);
        if (i < 0) continue;
        final after = part.substring(i, i + 60 > part.length ? part.length : i + 60);
        if (_voice.hasMatch(after)) return true;
        final before = part.substring(i < 24 ? 0 : i - 24, i + 1);
        if (RegExp(r'\b(?:segun|para)\b').hasMatch(before)) return true;
      }
    }
    return false;
  }

  static final _voice = RegExp(
    r'\b(?:dice|afirma|sostiene|niega|asegura|acusa|rechaza|considera|denuncia|atribuye|alega|defiende|reconoce|admite|pide|exige|insta|presenta|califica|responde|cree|descarta|apunta|dijo|nego|afirmo|acuso)',
  );

  static final _spoke = RegExp(
    r'\b(?:sa(?:y|ys|id)|den(?:y|ies|ied)|claim|accus|acknowledg|admit|announc|call|reject|blam|insist|told|consider|warn|urg|agree|'
    r'dic|dij|nieg|neg|afirm|acus|reconoc|admit|anunci|rechaz|sostien|asegur|culp|advi|pid|exig|responsab|zeg|ontken|dit|nie |affirm|заяв|отриц|обвин|запереч|звинув|каже)',
  );

  /// ¿El original pone a [side] diciendo algo? «China no ha dado los datos»
  /// habla de China, pero no lo dice China.
  static bool spoke(String side, String text) {
    final names = _names[side] ?? [NewsDesk.fold(side)];
    for (final part in NewsDesk.fold(text).split(RegExp(r'[.;]'))) {
      for (final n in names) {
        final i = _find(n, part);
        if (i >= 0 && _spoke.hasMatch(part.substring(i, i + 60 > part.length ? part.length : i + 60))) return true;
      }
    }
    return false;
  }

  /// La primera parte que nombra una frase: de quién se habla.
  static String? subject(String text) {
    final f = NewsDesk.fold(text);
    String? best;
    var at = 1 << 20;
    for (final e in _names.entries) {
      for (final n in e.value) {
        final i = _find(n, f);
        if (i >= 0 && i < at) {
          at = i;
          best = e.key;
        }
      }
    }
    return best;
  }

  /// ¿Se reconoce como Estado, alianza o autoridad?
  static bool known(String side) => _names.containsKey(side) || _states.containsKey(side);
  static final _states = {for (final c in Countries.all) c.name: c.code};

  static final _person = RegExp(r'^\p{Lu}\p{Ll}+(?:[ -]\p{Lu}[\p{L}.-]*){1,3}$', unicode: true);

  /// Un nombre de persona suelto no es una parte: lo son los Estados, los
  /// organismos y las empresas.
  static bool person(String side) => !known(side) && !institution(side) && _person.hasMatch(side);

  static final _en = <RegExp, String>{
    RegExp(r'^european officials$', caseSensitive: false): 'Autoridades europeas',
    RegExp(r'^(?:western )?officials$', caseSensitive: false): 'Autoridades',
    RegExp(r'^expert panel$', caseSensitive: false): 'Panel de expertos',
    RegExp(r'^independent commission.*$', caseSensitive: false): 'Comisión independiente',
    RegExp(r'^(?:un|onu) (?:mission|expert|human).*$', caseSensitive: false): 'ONU',
    RegExp(r'^defen[cs]e$', caseSensitive: false): 'La defensa',
    RegExp(r'^inspect(?:or|eur)s?$', caseSensitive: false): 'Inspectores',
    RegExp(r'^researchers$', caseSensitive: false): 'Investigadores',
    RegExp(r'\bpresident\b', caseSensitive: false): 'Presidente',
  };

  /// Las fiscalías y tribunales que el modelo deja en inglés o en francés.
  static String _spanish(String t, String f) {
    if (RegExp('prosecut|parquet').hasMatch(f)) {
      final c = _country(f);
      return c == null ? 'Fiscalía' : 'Fiscalía de $c';
    }
    if (RegExp(r'\bcourt\b').hasMatch(f)) {
      final c = _country(f);
      return c == null ? 'Tribunal' : 'Tribunal de $c';
    }
    return _cap(t);
  }

  static String? _country(String f) => _names.entries.where((e) => e.value.any((n) => _find(n, f) >= 0)).firstOrNull?.key;

  static String _cap(String t) {
    final s = t.replaceFirst(RegExp(r'^(?:el|la|los|las|the)\s+', caseSensitive: false), '');
    var c = s.isEmpty ? t : s[0].toUpperCase() + s.substring(1);
    if (RegExp(r'^(.+) crew$', caseSensitive: false).firstMatch(c) case final m?) c = 'Tripulación del ${m.group(1)}';
    for (final e in _en.entries) {
      c = c.replaceFirst(e.key, e.value);
    }
    return c.length > 48 ? '${c.substring(0, 47).trimRight()}…' : c;
  }
}
