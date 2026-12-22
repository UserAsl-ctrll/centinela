import 'geo.dart';

/// Un lugar nombrado en un texto.
class PlaceHit {
  const PlaceHit({required this.name, required this.point, required this.rank, this.region = false});

  /// Tal como venía escrito («Pokrovsk», «Запоріжжя»).
  final String name;
  final GeoPoint point;

  /// 3 ciudad, 2 pueblo, 1 aldea.
  final int rank;

  /// «Donetsk Oblast», «Харківська область»: la región, no la ciudad. El punto
  /// es el de la ciudad que le da nombre: orientativo.
  final bool region;
}

/// Sitúa en el mapa un texto por los lugares que nombra («ataque en Pokrovsk»),
/// en ucraniano, ruso, inglés, árabe, hebreo y español. Los datos salen de
/// `tool/gazetteer/build_gazetteer.py` (Overture Maps y Wikidata): ~98.000
/// nombres de Ucrania, la frontera rusa, Oriente Medio, Europa del Este, el Sahel
/// y España.
///
/// Para no poner puntos falsos:
/// - el nombre va con mayúscula (en las escrituras que la tienen);
/// - si le sigue otra palabra con mayúscula pegada, es una persona («Volodymyr
///   Zelensky»), salvo que sea «Oblast», «область»…;
/// - una aldea solo cuenta detrás de «en», «near», «біля», «под», «في»…;
/// - el generador quita los nombres cortos, las palabras corrientes y los que
///   se repiten en dos sitios de la misma importancia.
class Gazetteer {
  Gazetteer._(this._names) : _stems = _stemIndex(_names);

  final Map<String, (double, double, int)> _names;

  /// Raíz → nombre, para las ciudades y pueblos en cirílico de una palabra:
  /// «у Кременчуці», «из Запорожья» → Кременчук, Запорожье.
  final Map<String, String> _stems;
  int get length => _names.length;

  /// Formato: `nombre normalizado<TAB>lat<TAB>lon<TAB>rango`, una línea por nombre.
  static Gazetteer parse(String text) {
    final m = <String, (double, double, int)>{};
    for (final line in text.split('\n')) {
      final f = line.split('\t');
      if (f.length < 4) continue;
      m[f[0]] = (double.parse(f[1]), double.parse(f[2]), int.parse(f[3]));
    }
    return Gazetteer._(m);
  }

  static final _cyrillic = RegExp(r'^[\u0400-\u04FF]+$');
  static const _nameEnds = ['а', 'я', 'о', 'е', 'і', 'и', 'ь', 'й', 'ы'];
  static const _caseEnds = [
    'ого', 'ому', 'ою', 'ею', 'ом', 'ем', 'ам', 'ям', 'ах', 'ях', 'ої', 'ій', 'ий', 'им', 'ім', 'ой', 'ей', //
    'і', 'у', 'ю', 'а', 'я', 'е', 'и', 'о', 'ь', 'ы',
  ];

  /// La raíz de un nombre: sin la vocal final; con «і» → «о»/«е» (Харків → Харков-).
  static Iterable<String> _nameStems(String n) sync* {
    var s = n;
    for (final e in _nameEnds) {
      if (s.endsWith(e) && s.length - e.length >= 4) {
        s = s.substring(0, s.length - e.length);
        break;
      }
    }
    if (s.endsWith('ь') && s.length >= 5) s = s.substring(0, s.length - 1);
    yield s;
    final i = s.lastIndexOf('і');
    if (i >= s.length - 3 && i > 0) {
      yield '${s.substring(0, i)}о${s.substring(i + 1)}';
      yield '${s.substring(0, i)}е${s.substring(i + 1)}';
    }
  }

  /// Las raíces posibles de una palabra declinada (Кременчуці → кременчук).
  static Iterable<String> _wordStems(String w) sync* {
    for (final e in _caseEnds) {
      if (!w.endsWith(e) || w.length - e.length < 4) continue;
      var b = w.substring(0, w.length - e.length);
      if (b.endsWith('ь') && b.length >= 5) b = b.substring(0, b.length - 1);
      yield b;
      if (e == 'і' || e == 'е') {
        const alt = {'ц': 'к', 'з': 'г', 'с': 'х'};
        final last = b.substring(b.length - 1);
        if (alt[last] case final a?) yield '${b.substring(0, b.length - 1)}$a';
      }
    }
  }

  static Map<String, String> _stemIndex(Map<String, (double, double, int)> names) {
    final out = <String, String>{};
    final rankOf = <String, int>{};
    final clash = <String>{};
    names.forEach((k, v) {
      if (v.$3 < 2 || k.contains(' ') || !_cyrillic.hasMatch(k)) return;
      for (final st in _nameStems(k)) {
        final prev = rankOf[st];
        if (prev == null || v.$3 > prev) {
          out[st] = k;
          rankOf[st] = v.$3;
          clash.remove(st);
        } else if (prev == v.$3 && out[st] != k) {
          clash.add(st);
        }
      }
    });
    clash.forEach(out.remove);
    return out;
  }

  /// Detrás de estas palabras, un nombre es un río o un camino, no un sitio
  /// («міст через Дніпро»).
  static const _notHere = {'через', 'вздовж', 'вдоль', 'берег', 'берегу', 'across', 'along', 'river', 'річка', 'река'};

  static final _token = RegExp(r"\p{L}[\p{L}\p{M}\d’ʼ'\-]*", unicode: true);
  static final _possessive = RegExp(r"['’ʼ]s$");

  /// Palabras que ponen un lugar detrás (para las aldeas).
  static const _context = {
    'in', 'near', 'at', 'outside', 'towards', 'toward', 'of', 'from', 'around', 'into', 'over', 'village', //
    'у', 'в', 'біля', 'під', 'поблизу', 'на', 'районі', 'напрямку', 'околицях', 'неподалік', 'від', 'з', 'до', //
    'около', 'под', 'близ', 'районе', 'направлении', 'возле', 'из', 'село', 'селе', 'селі', 'поселок', 'посёлок',
    'في', 'قرب', 'من', 'على', 'بلدة', 'قرية', 'en', 'cerca', 'de',
  };

  /// Detrás de un nombre: la región, no una persona.
  static const _area = {
    'oblast', 'region', 'district', 'raion', 'governorate', 'province', 'direction', 'axis', //
    'область', 'області', 'обл', 'район', 'районі', 'регион', 'напрямок', 'напрямку', 'направление',
  };
  static const _regionWords = {
    'oblast', 'region', 'district', 'raion', 'governorate', 'province', //
    'область', 'області', 'обл', 'регион',
  };

  /// Como mucho tantos lugares por texto: un resumen de 40 ciudades no es un sitio.
  static const maxPerText = 6;

  List<PlaceHit> find(String text) {
    final toks = [for (final m in _token.allMatches(text)) (m[0]!.replaceFirst(_possessive, ''), m.start, m.end)];
    final out = <PlaceHit>[];
    final seen = <String>{};
    var i = 0;
    while (i < toks.length && out.length < maxPerText) {
      var matched = 0;
      for (var n = 3; n >= 1 && matched == 0; n--) {
        if (i + n > toks.length) continue;
        final raw = text.substring(toks[i].$2, toks[i + n - 1].$3);
        var key = normalize(raw);
        var hit = _names[key];
        var label = raw.replaceFirst(_possessive, '');
        // «по Белгороду»: si la forma exacta es solo una aldea, gana la ciudad declinada.
        if ((hit == null || hit.$3 < 2) && n == 1 && _cyrillic.hasMatch(key)) {
          for (final st in _wordStems(key)) {
            if (_stems[st] case final k?) {
              key = k;
              hit = _names[k];
              // La forma del diccionario: «у Кременчуці» → Кременчук.
              label = k[0].toUpperCase() + k.substring(1);
              break;
            }
          }
        }
        if (hit == null) continue;
        final (lat, lon, rank) = hit;
        if (!_capitalized(toks[i].$1)) continue;
        final next = i + n < toks.length ? toks[i + n] : null;
        final glued = next != null && text.substring(toks[i + n - 1].$3, next.$2).trim().isEmpty;
        final nextWord = next?.$1.toLowerCase() ?? '';
        if (glued && _capitalized(next.$1) && _hasCase(next.$1) && !_area.contains(nextWord)) continue;
        final prevTok = i > 0 ? toks[i - 1] : null;
        final prev = prevTok?.$1.toLowerCase() ?? '';
        if (rank < 2 && !_context.contains(prev)) continue;
        if (_notHere.contains(prev)) continue;
        // «Michel Issa»: dos palabras con mayúscula seguidas son un nombre de
        // persona (las ciudades grandes, sí: «Russian Kherson» es raro).
        final prevGlued = prevTok != null && text.substring(prevTok.$3, toks[i].$2).trim().isEmpty;
        if ((rank < 3 || label != raw) &&
            prevGlued &&
            _hasCase(prevTok.$1) &&
            _capitalized(prevTok.$1) &&
            !_context.contains(prev)) {
          continue;
        }
        matched = n;
        if (seen.add(key)) {
          out.add(
            PlaceHit(
              name: label,
              point: GeoPoint(lat, lon),
              rank: rank,
              region: glued && _regionWords.contains(nextWord),
            ),
          );
        }
      }
      i += matched == 0 ? 1 : matched;
    }
    return out;
  }

  static bool _hasCase(String w) => w.toLowerCase() != w.toUpperCase();

  static bool _capitalized(String w) {
    final c = w.substring(0, 1);
    return !_hasCase(c) || c == c.toUpperCase();
  }

  // La misma tabla que tool/gazetteer/build_gazetteer.py: si cambia aquí, cambia allí.
  static const _fold = {
    'a': 'àáâãäåāăą', 'c': 'çćčĉċ', 'd': 'ďđ', 'e': 'èéêëēĕėęě', 'g': 'ğĝġģ', 'h': 'ĥħ', //
    'i': 'ìíîïĩīĭįı', 'j': 'ĵ', 'k': 'ķ', 'l': 'ĺļľŀł', 'n': 'ñńņňŉ', 'o': 'òóôõöøōŏő', //
    'r': 'ŕŗř', 's': 'śŝşšș', 't': 'ţťŧț', 'u': 'ùúûüũūŭůűų', 'w': 'ŵ', 'y': 'ýÿŷ', 'z': 'źżž', //
    'ss': 'ß', 'и': 'й', 'е': 'ё', 'і': 'ї', 'у': 'ў', 'ا': 'أإآ', 'ه': 'ة', 'ي': 'ى',
  };
  static final Map<int, String> _foldMap = {
    for (final e in _fold.entries)
      for (final c in e.value.runes) c: e.key,
  };
  static final _apostrophes = RegExp(r"[’ʼ'`ʹ]");
  static final _dashes = RegExp(r'[-‐–—]');
  static final _spaces = RegExp(r'\s+');

  static bool _mark(int o) =>
      (o >= 0x0300 && o <= 0x036F) || (o >= 0x064B && o <= 0x065F) || o == 0x0670 || (o >= 0x0591 && o <= 0x05C7);

  static String normalize(String s) {
    final b = StringBuffer();
    for (final r in s.toLowerCase().runes) {
      if (_mark(r)) continue;
      b.write(_foldMap[r] ?? String.fromCharCode(r));
    }
    return b.toString().replaceAll(_apostrophes, '').replaceAll(_dashes, ' ').replaceAll(_spaces, ' ').trim();
  }
}
