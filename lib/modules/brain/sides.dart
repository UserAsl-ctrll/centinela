import '../../core/news.dart';

/// Quién habla: junta «el Kremlin», «Moscú» y «TASS» en «Rusia». Los
/// tribunales, fiscalías y organismos se quedan aparte: no son la voz de su
/// gobierno.
abstract final class Sides {
  static const _names = <String, List<String>>{
    'Rusia': ['rusia', 'ruso', 'rusa', 'russia', 'russian', 'kremlin', 'moscu', 'moscow', 'putin', 'lavrov', 'peskov', 'zajarova', 'tass'],
    'Ucrania': ['ucrania', 'ucraniano', 'ucraniana', 'ukraine', 'ukrainian', 'kiev', 'kyiv', 'zelenski', 'zelensky', 'zelenskyy'],
    'Estados Unidos': [
      'estados unidos', 'ee. uu.', 'ee.uu.', 'eeuu', 'united states', 'u.s.', 'us', 'usa', 'washington', 'casa blanca', //
      'white house', 'pentagono', 'pentagon', 'estadounidense', 'estadounidenses',
    ],
    'China': ['china', 'chino', 'pekin', 'beijing', 'chinese', 'xinhua'],
    'Unión Europea': ['union europea', 'ue', 'eu', 'european union', 'comision europea', 'bruselas', 'consejo europeo'],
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
    'España': ['espana', 'madrid', 'spain', 'spanish', 'moncloa'],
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
    'Arabia Saudí': ['arabia saudi', 'arabia saudita', 'riad', 'saudi arabia'],
    'Azerbaiyán': ['azerbaiyan', 'baku', 'azerbaijan'],
    'Georgia': ['georgia', 'tiflis', 'tbilisi'],
    'Venezuela': ['venezuela', 'caracas'],
    'Hungría': ['hungria', 'budapest', 'hungary'],
    'Serbia': ['serbia', 'belgrado', 'belgrade'],
    'Irak': ['irak', 'bagdad', 'iraq'],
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
    r'\boaci\b|icao|investigadores|investigators|informe|report|periodista|journalist|hersh|operador|abogad|defensa del|lawyer',
  );

  static bool institution(String name) => _institution.hasMatch(NewsDesk.fold(name));

  /// Nombre de la parte. Lo que no se reconoce se queda como está, recortado.
  static String of(String raw) {
    final t = raw.replaceAll(RegExp(r'[«»"“”*]'), '').trim();
    if (t.isEmpty) return '';
    final f = NewsDesk.fold(t);
    if (_institution.hasMatch(f)) return _cap(t);
    String? best;
    var at = 1 << 20;
    for (final e in _names.entries) {
      for (final n in e.value) {
        final m = RegExp('(^|[^a-z0-9])${RegExp.escape(n)}([^a-z0-9]|\$)').firstMatch(f);
        if (m != null && m.start < at) {
          at = m.start;
          best = e.key;
        }
      }
    }
    return best ?? _cap(t);
  }

  /// ¿Se reconoce como Estado, alianza o autoridad?
  static bool known(String side) => _names.containsKey(side);

  static String _cap(String t) {
    final s = t.replaceFirst(RegExp(r'^(?:el|la|los|las|the)\s+', caseSensitive: false), '');
    final c = s.isEmpty ? t : s[0].toUpperCase() + s.substring(1);
    return c.length > 48 ? '${c.substring(0, 47).trimRight()}…' : c;
  }
}
