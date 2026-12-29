/// Leer una etiqueta: la fecha, qué significa esa fecha y qué alérgenos
/// nombra, en los idiomas de los envases que se venden en Bélgica (y en
/// español e inglés). El texto lo saca el móvil de la foto; aquí solo se
/// entiende. Nunca dice que algo sea seguro.
library;

import '../plants.dart' show fold;

/// No es lo mismo: pasada la de caducidad no se come; pasada la de consumo
/// preferente pierde calidad y hay que mirarlo.
enum DateKind { useBy, bestBefore, expiry, unknown }

class LabelDate {
  const LabelDate(this.date, this.kind, this.raw, {this.monthOnly = false});

  /// El último día que vale (el último del mes si solo pone el mes).
  final DateTime date;
  final DateKind kind;
  final String raw;
  final bool monthOnly;

  /// Días que faltan; negativo si ya pasó.
  int daysLeft(DateTime now) =>
      DateTime.utc(date.year, date.month, date.day).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
}

class LabelRead {
  const LabelRead({required this.text, this.dates = const [], this.allergens = const [], this.medicine = false});
  final String text;
  final List<LabelDate> dates;
  final List<String> allergens;

  /// Parece un medicamento.
  final bool medicine;

  /// La que manda: una de caducidad antes que cualquier otra, y la primera en llegar.
  LabelDate? get main {
    if (dates.isEmpty) return null;
    int rank(LabelDate d) => switch (d.kind) {
      DateKind.useBy => 0,
      DateKind.expiry => 1,
      DateKind.bestBefore => 2,
      DateKind.unknown => 3,
    };
    return ([...dates]..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : a.date.compareTo(b.date))).first;
  }
}

abstract final class LabelReader {
  static final _useBy = RegExp(
    r'(fecha de caducidad|caducidad|\bcaduca\b|\bcad\b|use by|te gebruiken tot|gebruiken tot|\btgt\b|a consommer jusqu|jusqu.?au|\bdlc\b|(zu )?verbrauchen bis|da consumare entro)',
  );
  static final _best = RegExp(
    r'(consumir preferentemente|preferentemente antes|cons\.? ?pref|best before|best by|\bbbe?\b|(ten ?minste )?houdbaar tot|\btht\b|de preference|\bddm\b|\bdluo\b|mindestens haltbar|\bmhd\b|preferibilmente)',
  );
  static final _exp = RegExp(r'(\bexp\b|expiry|expires|peremption|vervaldatum|verw(endbar)? bis)');
  static final _made = RegExp(r'(\bprod\b|\bfab\b|\bmfg\b|\bmfd\b|\bman\b|elaborad|envasad|fabricad|verpakt op|ingevroren|emballe le|abgepackt|packed on|produced)');
  static final _drug = RegExp(r'\b(\d+ ?mg|comprimid|capsul|jarabe|tablet|gelule|comprimes?\b|sirop|filmtablett|paracetamol|ibuprofen|amoxicil|pharma|laborator|bijsluiter|notice|prospecto|gotas|zalf|pomada)');

  static const _months = {
    'ene': 1, 'jan': 1, 'janv': 1, 'feb': 2, 'fev': 2, 'febr': 2, 'mar': 3, 'mrt': 3, 'mars': 3, 'maa': 3, 'mrz': 3, 'marz': 3, //
    'abr': 4, 'apr': 4, 'avr': 4, 'may': 5, 'mai': 5, 'mei': 5, 'jun': 6, 'juin': 6, 'jul': 7, 'juil': 7, 'ago': 8, 'aug': 8,
    'aout': 8, 'sep': 9, 'sept': 9, 'set': 9, 'oct': 10, 'okt': 10, 'nov': 11, 'dic': 12, 'dec': 12, 'dez': 12,
  };

  static final _iso = RegExp(r'\b(20\d\d)[-./ ](\d{1,2})[-./ ](\d{1,2})\b');
  static final _dmy = RegExp(r'\b(\d{1,2}) ?[-./ ] ?(\d{1,2}) ?[-./ ] ?((?:20)?\d\d)\b');
  static final _named = RegExp(r'\b(?:(\d{1,2}) ?[-./ ]? ?)?(ene|janv?|febr?|fev|mars?|maa|mrt|marz|mrz|abr|apr|avr|may|mai|mei|juin|jun|juil|jul|ago|aug|aout|sept?|set|o[ck]t|nov|di[c]|de[cz])[a-z]*\.? ?[-./ ]? ?((?:20)?\d\d)\b');
  static final _my = RegExp(r'\b(\d{1,2}) ?[-./] ?(20\d\d)\b');
  static final _shortMy = RegExp(r'\b(0[1-9]|1[0-2]) ?[-./] ?(\d\d)\b');

  /// Los 14 alérgenos que la UE obliga a marcar, en español, francés,
  /// neerlandés, alemán e inglés. Por raíces.
  static const _allergens = {
    'Gluten': ['gluten', 'trigo', 'cebada', 'centeno', 'avena', 'ble', 'froment', 'orge', 'seigle', 'avoine', 'tarwe', 'gerst', 'rogge', 'haver', 'weizen', 'gerste', 'roggen', 'hafer', 'wheat', 'barley', 'rye', 'oats?'],
    'Leche': ['leche', 'lactosa', 'lait', 'lactose', 'melk', 'milch', 'milk', 'mantequilla', 'beurre', 'boter', 'nata', 'suero de leche', 'lactoserum', 'wei'],
    'Huevo': ['huevos?', 'oeufs?', 'œufs?', 'ei', 'eieren', 'eier', 'eggs?'],
    'Cacahuete': ['cacahuetes?', 'arachides?', 'pinda.?s?', "pinda's", 'erdnusse?', 'peanuts?', 'mani'],
    'Frutos de cáscara': ['frutos (secos|de cascara)', 'almendras?', 'avellanas?', 'nueces', 'nuez', 'anacardos?', 'pistachos?', 'fruits? a coque', 'amandes?', 'noisettes?', 'noix', 'noten', 'amandel(en)?', 'hazelno(o)?t(en)?', 'mandeln?', 'haselnusse?', 'nusse', 'nuts', 'almonds?', 'hazelnuts?', 'walnuts?', 'cashews?'],
    'Soja': ['soja', 'soya', 'soy'],
    'Pescado': ['pescado', 'poissons?', 'vis', 'fisch', 'fish', 'anchoas?', 'atun', 'thon'],
    'Crustáceos': ['crustaceos?', 'crustaces?', 'schaaldieren', 'krebstiere', 'crustaceans?', 'gambas?', 'crevettes?', 'garnalen'],
    'Moluscos': ['moluscos?', 'mollusques?', 'weekdieren', 'weichtiere', 'molluscs?', 'mejillones', 'moules', 'mosselen'],
    'Sésamo': ['sesamo', 'sesame', 'sesam(zaad)?'],
    'Mostaza': ['mostaza', 'moutarde', 'mosterd', 'senf', 'mustard'],
    'Apio': ['apio', 'celeri', 'selder(ij)?', 'sellerie', 'celery'],
    'Altramuz': ['altramuz', 'altramuces', 'lupins?', 'lupine', 'lupinen?'],
    'Sulfitos': ['sulfitos?', 'sulfites?', 'sulfieten', 'sulfite?', 'e ?22[0-8]'],
  };
  /// En neerlandés y alemán las palabras se pegan: tarwebloem, Weizenmehl, magermelk.
  static const _glued = {
    'Gluten': ['tarwe', 'weizen', 'gerste', 'rogge', 'dinkel', 'spelt'],
    'Leche': ['melk', 'milch', 'karnemelk'],
    'Huevo': ['eigeel', 'eiwit', 'eipoeder', 'eigelb'],
    'Cacahuete': ['pinda', 'erdnuss'],
    'Frutos de cáscara': ['hazelno', 'haselnuss', 'amandel', 'mandel', 'walnoot', 'walnuss', 'cashewno'],
    'Soja': ['soja'],
    'Sésamo': ['sesam'],
    'Mostaza': ['mosterd', 'senf'],
    'Apio': ['selderij', 'sellerie'],
    'Sulfitos': ['sulfiet', 'sulfit'],
  };
  static final _found = {
    for (final MapEntry(:key, :value) in _allergens.entries)
      key: RegExp(
        '(?<![a-z])(${value.map(fold).join('|')})(?![a-z])'
        '${_glued[key] == null ? '' : '|(?<![a-z])(volkoren|mager|volle|halfvolle|butter)?(${_glued[key]!.join('|')})'}',
      ),
  };

  static LabelRead read(String text) {
    final lines = [for (final l in text.split('\n')) if (l.trim().isNotEmpty) fold(l).replaceAll(RegExp(r'\s+'), ' ').trim()];
    final all = lines.join('\n');
    final dates = <LabelDate>[];
    for (final (i, l) in lines.indexed) {
      for (final (at, d) in _dates(l)) {
        // La marca suele ir justo delante; si no, en la línea de antes o en la de después.
        final before = l.substring(0, at.start), after = l.substring(at.end);
        final near = [before, if (i > 0) lines[i - 1], after, if (i + 1 < lines.length) lines[i + 1], if (i > 1) lines[i - 2]];
        DateKind? kind;
        var made = false;
        for (final t in near) {
          final k = _kind(t, last: identical(t, before));
          if (k == null) continue;
          made = k.$1;
          kind = k.$2;
          break;
        }
        if (made) continue;
        final x = LabelDate(d.$1, kind ?? DateKind.unknown, l.substring(at.start, at.end), monthOnly: d.$2);
        if (!dates.any((y) => y.date == x.date && y.kind == x.kind)) dates.add(x);
      }
    }
    return LabelRead(
      text: text.trim(),
      dates: dates,
      allergens: [for (final MapEntry(:key, :value) in _found.entries) if (value.hasMatch(all)) key],
      medicine: _drug.hasMatch(all),
    );
  }

  /// (es de fabricación, qué tipo). [last]: manda la marca más cercana al final.
  static (bool, DateKind)? _kind(String t, {bool last = false}) {
    (int, bool, DateKind)? best;
    void look(RegExp r, bool made, DateKind k) {
      final all = r.allMatches(t);
      if (all.isEmpty) return;
      final at = last ? all.last.end : -all.first.start;
      if (best == null || at > best!.$1) best = (at, made, k);
    }

    look(_best, false, DateKind.bestBefore);
    look(_useBy, false, DateKind.useBy);
    look(_exp, false, DateKind.expiry);
    look(_made, true, DateKind.unknown);
    return switch (best) {
      (_, final m, final k) => (m, k),
      null => null,
    };
  }

  static List<(({int start, int end}), (DateTime, bool))> _dates(String l) {
    final out = <(({int start, int end}), (DateTime, bool))>[];
    void add(RegExpMatch m, int? day, int month, int year) {
      if (out.any((o) => m.start < o.$1.end && m.end > o.$1.start)) return;
      final y = year < 100 ? 2000 + year : year;
      if (y < 2015 || y > 2045 || month < 1 || month > 12) return;
      final end = DateTime.utc(y, month + 1, 0).day;
      if (day != null && (day < 1 || day > end)) return;
      out.add(((start: m.start, end: m.end), (DateTime.utc(y, month, day ?? end), day == null)));
    }

    int n(String? s) => int.parse(s!);
    for (final m in _iso.allMatches(l)) {
      add(m, n(m[3]), n(m[2]), n(m[1]));
    }
    for (final m in _dmy.allMatches(l)) {
      add(m, n(m[1]), n(m[2]), n(m[3]));
    }
    for (final m in _named.allMatches(l)) {
      add(m, m[1] == null ? null : n(m[1]), _months[m[2]] ?? 0, n(m[3]));
    }
    for (final m in _my.allMatches(l)) {
      add(m, null, n(m[1]), n(m[2]));
    }
    // «03/27» a secas solo con una marca al lado: si no, puede ser cualquier cosa.
    if (_best.hasMatch(l) || _useBy.hasMatch(l) || _exp.hasMatch(l)) {
      for (final m in _shortMy.allMatches(l)) {
        add(m, null, n(m[1]), n(m[2]));
      }
    }
    return out;
  }

  /// Qué significa la fecha hoy, para una persona: título, explicación y si es malo.
  static ({String title, String text, bool bad}) say(LabelRead r, LabelDate d, DateTime now) {
    final left = d.daysLeft(now);
    final past = left < 0;
    final when = _when(left);
    if (r.medicine) {
      return past
          ? (title: 'Medicamento caducado $when', text: 'No lo tomes. Llévalo a la farmacia: allí lo recogen y te dicen con qué cambiarlo.', bad: true)
          : (
              title: left == 0 ? 'Caduca hoy' : 'Caduca $when',
              text: 'Vale si se ha guardado como dice el envase. Una vez abierto, colirios y jarabes duran mucho menos: míralo en el prospecto.',
              bad: false,
            );
    }
    return switch (d.kind) {
      DateKind.useBy => past
          ? (
              title: 'Caducó $when',
              text: 'Es fecha de caducidad: no lo comas ni lo pruebes. Los microbios peligrosos no se ven ni se huelen.',
              bad: true,
            )
          : (
              title: left == 0 ? 'Caduca hoy' : 'Caduca $when',
              text: 'Es fecha de caducidad y solo cuenta si ha estado siempre en frío y cerrado. Si se ha cortado la luz o ya está abierto, no te fíes de ella.',
              bad: false,
            ),
      DateKind.bestBefore => past
          ? (
              title: 'La fecha pasó $when',
              text:
                  'Es consumo preferente, no caducidad: pierde sabor o textura. Antes de usarlo mira el envase y el interior. '
                  'Tíralo si la lata está hinchada, golpeada en la junta u oxidada, si sale gas al abrir, o si hay moho, mal olor o bichos.',
              bad: false,
            )
          : (
              title: left == 0 ? 'La fecha es hoy' : 'Vence $when',
              text: 'Es consumo preferente: hasta entonces, cerrado y bien guardado, mantiene su calidad. Úsalo antes que lo que venza después.',
              bad: false,
            ),
      DateKind.expiry || DateKind.unknown => (
        title: past ? 'La fecha pasó $when' : (left == 0 ? 'La fecha es hoy' : 'Vence $when'),
        text:
            'No he leído si es de caducidad o de consumo preferente. Búscalo en el envase: con «caducidad» (te gebruiken tot, à consommer jusqu’au) '
            'no se come pasada la fecha; con «consumo preferente» (ten minste houdbaar tot, de préférence avant) hay que mirarlo antes.',
        bad: past,
      ),
    };
  }

  static String _when(int left) {
    final n = left.abs();
    final span = n == 1
        ? '1 día'
        : n < 60
        ? '$n días'
        : n < 730
        ? '${(n / 30.4).round()} meses'
        : '${(n / 365.25).round()} años';
    return left < 0 ? 'hace $span' : 'en $span';
  }
}
