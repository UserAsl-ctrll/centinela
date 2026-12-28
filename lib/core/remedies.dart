/// Fichas de remedios con evidencia (assets/saber/remedios.json): qué funciona
/// para qué, con qué nivel de prueba, cómo se usa, cuándo no y cuándo no basta.
///
/// Reglas que no se saltan:
/// - La dosis se copia de la fuente tal cual; si la fuente no la da, es null y
///   la ficha lo dice. Nadie (ni un modelo) la calcula.
/// - Una ficha sin "no usar", sin "cuándo no basta" o sin fuente no se carga.
/// - Van debajo de las tarjetas de seguridad ([Safety]), nunca en su lugar.
///
/// Lógica pura, sin Flutter.
library;

import 'dart:convert';

import 'plants.dart';

typedef RemedySource = ({String work, String url});

/// Qué dicen los estudios en humanos de lo que promete la ficha.
enum Verdict {
  corroborated('corroborada', 'Los estudios la respaldan'),
  weak('evidencia_debil', 'Pruebas débiles'),
  contradicted('contradicha', 'Los estudios la contradicen'),
  none('sin_estudios', 'Sin estudios en personas');

  const Verdict(this.id, this.text);
  final String id;
  final String text;

  static Verdict? byId(String? id) => values.where((v) => v.id == id).firstOrNull;
}

/// Revisión de la literatura para una ficha: veredicto, resumen llano y estudios clave.
typedef RemedyEvidence = ({Verdict verdict, String summary, List<RemedySource> studies, String checked});

/// Nivel de evidencia: "A" (revisión sistemática), "OMS", "EMA-WEU" (uso
/// bien establecido), "EMA-TU" (uso tradicional).
class EvidenceLevel {
  const EvidenceLevel({required this.id, required this.order, required this.text, required this.short});
  final String id;

  /// 1 = la más sólida.
  final int order;
  final String text;
  final String short;
}

class Remedy {
  Remedy({
    required this.id,
    required this.name,
    required this.scientific,
    required this.problem,
    required this.names,
    required this.problems,
    required this.level,
    required this.how,
    required this.dose,
    this.sourceDose,
    required this.maxDuration,
    required this.dontUse,
    required this.interactions,
    required this.pregnancy,
    required this.children,
    required this.notEnough,
    required this.sources,
    required this.reviewedBy,
    this.minAge,
    this.pregnancyOk = false,
    this.evidence,
    this.figures = const [],
    this.origin,
    this.getting,
  });

  final String id;

  /// "Miel", "Corteza de sauce"…
  final String name;

  /// Plantas de las que sale (para enlazar con su ficha de Saber).
  final List<String> scientific;

  /// Para qué: "Tos aguda en niños mayores de 1 año".
  final String problem;

  /// Palabras que la nombran ("miel") y que nombran el problema ("tos").
  final List<String> names;
  final List<String> problems;

  final EvidenceLevel level;
  final String how;

  /// Tal cual la da la fuente; null si no la da.
  final String? dose;

  /// La dosis en el idioma de la fuente, literal, para comprobar la traducción.
  final String? sourceDose;
  final String? maxDuration;
  final List<String> dontUse;
  final List<String> interactions;
  final String? pregnancy;
  final String? children;

  /// Cuándo hay que buscar otra cosa (médico, antibiótico, hospital).
  final String notEnough;
  final List<RemedySource> sources;

  /// Quién la ha revisado (sanitario); null = pendiente.
  final String? reviewedBy;

  /// Edad mínima en años que fija la fuente (0,5 = 6 meses); null si no fija ninguna.
  final double? minAge;

  /// La fuente no pone pegas en el embarazo ni en la lactancia.
  final bool pregnancyOk;

  /// Qué dicen los ensayos y revisiones; null si aún no se ha revisado.
  final RemedyEvidence? evidence;

  /// Cifras de la dosis para leer de un vistazo ("1–2 g" / "de planta en 150 ml").
  /// Sus números salen tal cual de [dose] (lo comprueba un test).
  final List<({String value, String caption})> figures;

  /// De dónde es la planta («Sudáfrica») y cómo conseguirla en Bélgica.
  final String? origin, getting;

  /// "Desde 3 años", "Solo adultos"… Para verlo sin abrir la ficha.
  String? get ageText => switch (minAge) {
    null => null,
    0 => 'Todas las edades',
    >= 18 => 'Solo adultos',
    final a when a < 1 => 'Desde ${(a * 12).round()} meses',
    1 => 'Desde 1 año',
    final a => 'Desde ${a.round()} años',
  };
}

/// Para quién parece la pregunta. Solo sirve para no enseñar lo que no toca.
typedef Patient = ({double? age, bool child, bool pregnant});

/// Lo que se enseña y lo que se oculta por edad o embarazo, y por qué.
typedef RemedyFind = ({List<Remedy> shown, int hidden, String? note});

class Remedies {
  Remedies({required this.notice, required this.levels, required this.remedies, required this.reviewed});

  final String notice;
  final Map<String, EvidenceLevel> levels;
  final List<Remedy> remedies;
  final String reviewed;

  /// Fichas que se enseñan como mucho por pregunta.
  static const maxShown = 3;

  factory Remedies.parse(String source) {
    final j = jsonDecode(source) as Map<String, dynamic>;
    final levels = {
      for (final MapEntry(:key, :value) in (j['niveles'] as Map<String, dynamic>).entries)
        key: EvidenceLevel(
          id: key,
          order: value['orden'] as int,
          text: value['texto'] as String,
          short: value['corto'] as String,
        ),
    };
    List<String> strings(Object? l) => [...?(l as List?)?.cast<String>()];
    final remedies = <Remedy>[];
    for (final f in (j['fichas'] as List).cast<Map<String, dynamic>>()) {
      final id = f['id'] as String;
      final r = Remedy(
        id: id,
        name: f['remedio'] as String,
        scientific: strings(f['cientificos']),
        problem: f['problema'] as String,
        names: strings(f['nombres']),
        problems: strings(f['problemas']),
        level: levels[f['nivel']] ?? (throw FormatException('$id: nivel desconocido ${f['nivel']}')),
        how: f['como'] as String,
        dose: f['dosis'] as String?,
        sourceDose: f['dosis_fuente'] as String?,
        maxDuration: f['duracion_max'] as String?,
        dontUse: strings(f['no_usar']),
        interactions: strings(f['interacciones']),
        pregnancy: f['embarazo'] as String?,
        children: f['ninos'] as String?,
        notEnough: f['cuando_no_basta'] as String? ?? '',
        sources: [
          for (final s in (f['fuentes'] as List? ?? const []).cast<Map<String, dynamic>>())
            (work: s['obra'] as String, url: s['url'] as String),
        ],
        reviewedBy: f['revisado_por'] as String?,
        minAge: (f['edad_min'] as num?)?.toDouble(),
        pregnancyOk: f['embarazo_apto'] as bool? ?? false,
        evidence: _evidence(id, f['pruebas'] as Map<String, dynamic>?),
        origin: f['origen'] as String?,
        getting: f['conseguir'] as String?,
        figures: [
          for (final c in (f['cifras'] as List? ?? const []).cast<Map<String, dynamic>>())
            (value: c['valor'] as String, caption: c['pie'] as String),
        ],
      );
      if (!f.containsKey('edad_min') || f['embarazo_apto'] is! bool) {
        throw FormatException('$id: falta "edad_min" o "embarazo_apto"');
      }
      // Sin lo que protege, la ficha no entra.
      if (r.dontUse.isEmpty || r.notEnough.isEmpty || r.sources.isEmpty) {
        throw FormatException('$id: falta "no_usar", "cuando_no_basta" o "fuentes"');
      }
      remedies.add(r);
    }
    return Remedies(
      notice: j['aviso'] as String,
      levels: levels,
      remedies: remedies,
      reviewed: j['revisado'] as String,
    );
  }

  static RemedyEvidence? _evidence(String id, Map<String, dynamic>? p) {
    if (p == null) return null;
    final verdict =
        Verdict.byId(p['veredicto'] as String?) ??
        (throw FormatException('$id: veredicto desconocido ${p['veredicto']}'));
    final studies = [
      for (final s in (p['estudios'] as List? ?? const []).cast<Map<String, dynamic>>())
        (work: s['cita'] as String, url: s['url'] as String),
    ];
    // Un veredicto a favor o en contra sin estudios citados no vale.
    if (studies.isEmpty && verdict != Verdict.none) throw FormatException('$id: veredicto sin estudios');
    return (verdict: verdict, summary: p['resumen'] as String, studies: studies, checked: p['revisado'] as String);
  }

  late final Map<String, Remedy> _byId = {for (final r in remedies) r.id: r};
  Remedy? operator [](String id) => _byId[id];

  /// Fichas que responden a la pregunta (ya filtradas por edad y embarazo).
  List<Remedy> find(String question) => findFor(question).shown;

  /// Primero las que nombran el remedio y el problema, luego el problema,
  /// luego solo el remedio; a igualdad, la evidencia más sólida. Antes se
  /// quitan las que la fuente no admite para quien pregunta (un bebé, un niño,
  /// una embarazada), y se dice cuántas.
  RemedyFind findFor(String question) {
    final q = fold(question);
    final who = patientOf(question);
    final scored = <(Remedy, int)>[];
    var hidden = 0;
    for (final r in remedies) {
      final byProblem = r.problems.any((p) => _mentions(q, p));
      final byName = r.names.any((n) => _mentions(q, n));
      if (!byProblem && !byName) continue;
      if (!fits(r, who)) {
        hidden++;
        continue;
      }
      scored.add((r, (byProblem ? 2 : 0) + (byName ? 1 : 0)));
    }
    scored.sort((a, b) => a.$2 != b.$2 ? b.$2 - a.$2 : a.$1.level.order - b.$1.level.order);
    String? note;
    if (hidden > 0) {
      final n = hidden == 1 ? '1 ficha' : '$hidden fichas';
      final whyAge = who.child && who.age == null
          ? 'que no son para niños pequeños (di la edad para afinar)'
          : who.age != null && who.age! < 18
          ? 'que la fuente no admite a esa edad'
          : null;
      final whyPregnant = who.pregnant ? 'no recomendadas en el embarazo o la lactancia' : null;
      note = 'Se ocultan $n ${[whyAge, whyPregnant].nonNulls.join(' o ')}.';
    }
    return (shown: [for (final (r, _) in scored.take(maxShown)) r], hidden: hidden, note: note);
  }

  /// ¿La fuente lo admite para quien pregunta?
  static bool fits(Remedy r, Patient who) {
    if (who.pregnant && !r.pregnancyOk) return false;
    final min = r.minAge;
    if (min == null || min == 0) return true;
    if (who.age case final age?) return age >= min;
    // Niño sin edad: se supone pequeño; fuera lo que es solo de 12 años en adelante.
    return !(who.child && min >= 12);
  }

  static const _numbers = {
    'un': 1, 'una': 1, 'uno': 1, 'dos': 2, 'tres': 3, 'cuatro': 4, 'cinco': 5, 'seis': 6, 'siete': 7, //
    'ocho': 8, 'nueve': 9, 'diez': 10, 'once': 11, 'doce': 12, 'quince': 15,
  };
  static const _person =
      r'(?:bebes?|nin[oa]s?|crios?|crias?|hij[oa]s?|peques?|pequen[oa]s?|chaval(?:es|a|as)?|chiquill[oa]s?|adolescentes?)';
  // "niño de 5 años", "bebé de 8 meses", "tiene 4 años"; no "tos de 3 meses" ni "hace 3 años".
  static final _age = RegExp(
    '(?:^|[^a-z0-9])(?:$_person(?: de|,? que tiene)?|tiene|cumple|cumplio|edad de) '
    r'(\d{1,2}|un|una|uno|dos|tres|cuatro|cinco|seis|siete|ocho|nueve|diez|once|doce|quince) '
    r'(anos?|mes(?:es)?)(?![a-z0-9])',
  );
  static final _baby = RegExp(r'(?:^|[^a-z0-9])(bebes?|recien nacid[oa]s?|lactantes?|neonat[oa]s?)(?![a-z0-9])');
  static final _kid = RegExp(
    r'(?:^|[^a-z0-9])(nin[oa]s?|crios?|crias?|hij[oa]s?|peques?|pequen[oa]s?|chaval(?:es|a|as)?|chiquill[oa]s?)(?![a-z0-9])',
  );
  static final _teen = RegExp(r'(?:^|[^a-z0-9])adolescentes?(?![a-z0-9])');
  static final _pregnant = RegExp(
    r'(?:^|[^a-z0-9])(embarazad[ao]s?|embarazo|gestante|encinta|lactancia|(?:doy|da|das|dar|dando) (?:el )?pecho|amamant[a-z]*)(?![a-z0-9])',
  );

  /// Edad (si la dice), si habla de un niño y si de un embarazo o lactancia.
  static Patient patientOf(String question) {
    final q = fold(question);
    double? age;
    if (_age.firstMatch(q) case final m?) {
      final n = int.tryParse(m[1]!) ?? _numbers[m[1]]!;
      final unit = m[2]!;
      age = unit.startsWith('ano') ? n.toDouble() : n / 12;
    }
    final baby = _baby.hasMatch(q);
    final child = baby || _kid.hasMatch(q) || _teen.hasMatch(q) || (age != null && age < 18);
    age ??= baby ? 0 : (_teen.hasMatch(q) ? 12 : null);
    return (age: age, child: child, pregnant: _pregnant.hasMatch(q));
  }

  /// Fichas de una planta de Saber ("Salix alba L." → corteza de sauce).
  List<Remedy> forPlant(String scientific) => [
    for (final r in remedies)
      if (r.scientific.any((t) => scientific == t || scientific.startsWith('$t '))) r,
  ];

  /// ¿La pregunta nombra este remedio («miel para la tos»)?
  static bool named(Remedy r, String question) {
    final q = fold(question);
    return r.names.any((n) => _mentions(q, n));
  }

  static bool _mentions(String folded, String word) {
    final w = RegExp.escape(fold(word));
    return RegExp('(^|[^a-z0-9])$w(s|es)?(?![a-z0-9])').hasMatch(folded);
  }
}
