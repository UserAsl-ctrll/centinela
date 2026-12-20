import '../../../core/countries.dart';

/// Países y organizaciones que nombra un titular (en inglés, que es la
/// lengua común de casi todas las fuentes que se escuchan).
abstract final class VoiceEntities {
  /// Gentilicios frecuentes en titulares ("Russian troops", "Chinese envoy").
  static const demonyms = <String, String>{
    'russian': 'RU', 'ukrainian': 'UA', 'iranian': 'IR', 'israeli': 'IL', 'chinese': 'CN', 'taiwanese': 'TW',
    'american': 'US', 'british': 'GB', 'french': 'FR', 'german': 'DE', 'polish': 'PL', 'belarusian': 'BY',
    'syrian': 'SY', 'lebanese': 'LB', 'iraqi': 'IQ', 'turkish': 'TR', 'pakistani': 'PK', 'indian': 'IN',
    'venezuelan': 'VE', 'serbian': 'RS', 'georgian': 'GE', 'armenian': 'AM', 'azerbaijani': 'AZ',
    'sudanese': 'SD', 'ethiopian': 'ET', 'somali': 'SO', 'yemeni': 'YE', 'saudi': 'SA', 'egyptian': 'EG',
    'libyan': 'LY', 'nigerian': 'NG', 'congolese': 'CD', 'afghan': 'AF', 'japanese': 'JP', 'korean': 'KR',
    'filipino': 'PH', 'philippine': 'PH', 'vietnamese': 'VN', 'mexican': 'MX', 'colombian': 'CO',
    'moldovan': 'MD', 'lithuanian': 'LT', 'latvian': 'LV', 'estonian': 'EE', 'finnish': 'FI', 'belgian': 'BE',
    'spanish': 'ES', 'italian': 'IT', 'greek': 'GR', 'hungarian': 'HU', 'romanian': 'RO', 'palestinian': 'PS',
    'qatari': 'QA', 'emirati': 'AE', 'brazilian': 'BR', 'argentine': 'AR', 'cuban': 'CU',
  };

  /// Organizaciones: patrón en minúsculas → nombre que se enseña.
  static const orgs = <String, String>{
    'nato': 'OTAN',
    'european union': 'UE',
    'eu': 'UE',
    'united nations': 'ONU',
    'un security council': 'ONU',
    'security council': 'ONU',
    'iaea': 'OIEA',
    'world health organization': 'OMS',
    'imf': 'FMI',
    'opec': 'OPEP',
    'brics': 'BRICS',
    'g7': 'G7',
    'g20': 'G20',
    'hamas': 'Hamás',
    'hezbollah': 'Hezbolá',
    'houthi': 'Hutíes',
    'houthis': 'Hutíes',
    'asean': 'ASEAN',
    'african union': 'Unión Africana',
    'shanghai cooperation organization': 'OCS',
    'international criminal court': 'CPI',
    'icc': 'CPI',
    'taliban': 'Talibanes',
    'islamic state': 'Estado Islámico',
    'isis': 'Estado Islámico',
    'wagner': 'Wagner',
    'africa corps': 'Africa Corps',
    'osce': 'OSCE',
    'wto': 'OMC',
  };

  static String _norm(String s) => ' ${s.toLowerCase().replaceAll(RegExp(r"[^a-z0-9 ]"), ' ').replaceAll(RegExp(r'\s+'), ' ')} ';

  /// ISO2 de los países nombrados (por nombre o gentilicio). "North Korean"
  /// va a Corea del Norte, no a la del Sur.
  static Set<String> countries(String text) {
    final out = {for (final c in Countries.mentionedIn(text)) c.code};
    final t = _norm(text);
    for (final e in demonyms.entries) {
      if (t.contains(' ${e.key} ') || t.contains(' ${e.key}s ')) out.add(e.value);
    }
    if (t.contains(' north korean') || t.contains(' pyongyang ')) {
      out.add('KP');
      if (!t.contains(' south korea')) out.remove('KR');
    }
    return out;
  }

  /// Organizaciones nombradas (por su nombre en español).
  static Set<String> organizations(String text) {
    final t = _norm(text);
    return {
      for (final e in orgs.entries)
        if (t.contains(' ${e.key} ')) e.value,
    };
  }

  /// Todo junto: países (ISO2) y organizaciones.
  static Set<String> of(String text) => {...countries(text), ...organizations(text)};

  static const _stop = {
    'about', 'after', 'again', 'against', 'amid', 'also', 'among', 'around', 'because', 'been', 'before', 'being',
    'between', 'both', 'could', 'during', 'each', 'even', 'every', 'first', 'from', 'have', 'here', 'into', 'just',
    'last', 'many', 'more', 'most', 'much', 'must', 'next', 'only', 'other', 'over', 'said', 'says', 'should',
    'since', 'some', 'still', 'such', 'than', 'that', 'their', 'them', 'then', 'there', 'these', 'they', 'this',
    'those', 'through', 'under', 'until', 'very', 'want', 'wants', 'were', 'what', 'when', 'where', 'which',
    'while', 'will', 'with', 'within', 'without', 'would', 'year', 'years', 'today', 'news', 'report', 'reports',
    'video', 'photo', 'photos', 'live', 'update', 'updates', 'latest', 'world', 'week', 'weeks', 'days', 'monday',
    'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday', 'january', 'february', 'march', 'april',
    'june', 'july', 'august', 'september', 'october', 'november', 'december', 'president', 'minister',
    'government', 'official', 'officials', 'people', 'country', 'countries', 'state', 'states', 'time', 'make',
    'made', 'take', 'takes', 'call', 'calls', 'new', 'top', 'key', 'big', 'two', 'three', 'million', 'billion',
    'percent',
  };

  /// Palabras con contenido (minúsculas, sin plurales simples).
  static Set<String> tokens(String text) => {
    for (final w in text.toLowerCase().split(RegExp(r"[^a-z0-9áéíóúñüç]+")))
      if (w.length >= 4 && !_stop.contains(w) && !RegExp(r'^\d+$').hasMatch(w))
        w.length > 5 && w.endsWith('s') && !w.endsWith('ss') ? w.substring(0, w.length - 1) : w,
  };
}
