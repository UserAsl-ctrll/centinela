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
}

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
      );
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

  /// Fichas que responden a la pregunta: primero las que nombran el remedio y
  /// el problema, luego el problema, luego solo el remedio; y a igualdad, la
  /// evidencia más sólida.
  List<Remedy> find(String question) {
    final q = fold(question);
    final scored = <(Remedy, int)>[];
    for (final r in remedies) {
      final byProblem = r.problems.any((p) => _mentions(q, p));
      final byName = r.names.any((n) => _mentions(q, n));
      if (!byProblem && !byName) continue;
      scored.add((r, (byProblem ? 2 : 0) + (byName ? 1 : 0)));
    }
    scored.sort((a, b) => a.$2 != b.$2 ? b.$2 - a.$2 : a.$1.level.order - b.$1.level.order);
    return [for (final (r, _) in scored.take(maxShown)) r];
  }

  /// Fichas de una planta de Saber ("Salix alba L." → corteza de sauce).
  List<Remedy> forPlant(String scientific) => [
    for (final r in remedies)
      if (r.scientific.any((t) => scientific == t || scientific.startsWith('$t '))) r,
  ];

  static bool _mentions(String folded, String word) {
    final w = RegExp.escape(fold(word));
    return RegExp('(^|[^a-z0-9])$w(s|es)?(?![a-z0-9])').hasMatch(folded);
  }
}
