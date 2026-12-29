/// Contestar solo con la documentación. Primero lo escrito por personas (la
/// guía o los pasajes, tal cual); la IA, si está, lo resume y se comprueba
/// frase a frase. Si no está escrito, se dice.
library;

import '../plants.dart' show fold;
import '../search.dart';
import 'docs.dart';
import 'grounding.dart';

class SkillAnswer {
  const SkillAnswer({required this.question, required this.hits, this.urgent = false});
  final String question;

  /// Hay que llamar ya: manda la tarjeta de urgencias y las guías van debajo,
  /// solo como enlace.
  final bool urgent;

  /// Lo que contesta, de más a menos. Vacío: no está en la documentación.
  final List<DocHit> hits;

  bool get empty => hits.isEmpty;

  /// La guía que contesta de lleno, si la hay.
  Doc? get lead {
    if (hits.isEmpty || urgent) return null;
    final top = hits.first.score;
    for (final (i, h) in hits.indexed) {
      if (!h.doc.written) continue;
      // De las primeras, o que habla de todo lo preguntado.
      if ((i < 3 && h.score >= top * .6) || (h.coverage >= .99 && h.score >= top * .4)) return h.doc;
    }
    return null;
  }

  static final _concrete = RegExp(
    r'\b(cuant[oa]s?|cuando|que temperatura|a que|por que|puedo|se puede|es (malo|bueno|seguro|peligroso)|cual|hasta que)\b',
  );

  /// ¿Aporta algo que la IA lo resuma? Si una guía contesta de lleno, no: ya
  /// está escrita en pasos y un resumen solo puede dejarse uno. Sí en una
  /// pregunta concreta («¿cuántas gotas?») o si solo hay pasajes sueltos.
  bool get wantsAi => !empty && (lead == null || _concrete.hasMatch(fold(question)));

  /// Lo demás que se enseña debajo: otras guías y pasajes de los manuales.
  List<Doc> get rest {
    if (hits.isEmpty) return const [];
    final l = lead;
    final top = hits.first.score;
    return [
      for (final h in hits)
        if (h.doc != l && h.score >= top * (l == null ? .5 : .55)) h.doc,
    ].take(l == null ? 4 : 2).toList();
  }

  /// Los fragmentos que lee la IA.
  /// Con guía, solo la guía: lo demás despista.
  List<Doc> get evidence => lead == null ? rest.take(3).toList() : [lead!];

  /// Con una alarma de salud: solo guías de salud que hablen de lo preguntado.
  /// Ni manuales de hace décadas (el torniquete, para el final) ni plantas.
  SkillAnswer during({required bool urgent}) => SkillAnswer(
    question: question,
    urgent: urgent,
    hits: [
      for (final h in hits)
        if (h.doc.written && h.doc.health && h.coverage >= .7) h,
    ],
  );

  static SkillAnswer of(DocsIndex index, String question, {String? before}) =>
      SkillAnswer(question: question, hits: index.search(question, before: before));

  /// Para pedírselo a la IA.
  List<SearchDoc> get docs => [
    for (final d in evidence)
      SearchDoc(
        id: d.id,
        section: SearchSection.saber,
        kind: switch (d.kind) {
          DocKind.guide || DocKind.ailment => SearchKind.guide,
          DocKind.manual => SearchKind.manual,
          DocKind.plant => SearchKind.plant,
        },
        title: d.title,
        text: d.text,
      ),
  ];

  /// Lo que escribió la IA, ya comprobado contra lo que leyó. Null si no
  /// queda nada que enseñar.
  Grounded? verify(String text) => verifyWith(text, [for (final d in evidence) '${d.title}. ${d.text}']);

  static Grounded? verifyWith(String text, List<String> docs) {
    if (text.trim().isEmpty || Grounding.saysNothing(text)) return null;
    final g = Grounding.check(text, docs);
    // Si hubo que tirar la mitad, no es de fiar: mejor el texto original.
    if (g.empty || g.dropped.length > g.lines.length) return null;
    return g;
  }
}
