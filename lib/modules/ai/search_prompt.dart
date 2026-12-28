import '../../core/ai.dart';
import '../../core/ask.dart';
import '../../core/plants.dart' show fold;
import '../../core/search.dart';

/// Lo que recibe el modelo de inteligencia para contestar con lo encontrado.
/// Igual que el resumen del vigía: fragmentos numerados, citas obligatorias
/// y las cifras que no estén en los fragmentos se marcan como no verificadas.
abstract final class SearchPrompt {
  /// Menos texto = respuesta antes: en la CPU del móvil, leer el contexto
  /// (prefill) es lo que más tarda. 5 fragmentos de ~380 letras son ~550
  /// tokens, un tercio de lo que era.
  static const maxDocs = 5;
  static const maxChars = 380;

  static const system =
      'Eres el bibliotecario de Centinela, una app de preparación ante crisis. Contestas en español, claro y breve '
      '(como mucho 6 frases). Usa SOLO los fragmentos numerados que se te dan y cita cada idea entre corchetes, '
      'por ejemplo [E2]. Si los fragmentos no contestan a la pregunta, dilo tal cual: «La biblioteca no lo dice». '
      'Nunca digas que una planta, seta o alimento es comestible o seguro: eso no se puede saber por una '
      'descripción. Ante una urgencia de salud, lo primero es llamar al 112. No des dosis que no estén en los fragmentos.';

  /// En la conversación de Supervivencia el texto manda: pocos fragmentos,
  /// los mejores, y casi enteros.
  static const strictDocs = 3;
  static const strictChars = 1100;

  static const strictSystem =
      'Eres el instructor de supervivencia de Centinela. Contestas en español, con frases cortas y claras. '
      'Usa SOLO lo que dicen los fragmentos numerados: no añadas nada que sepas tú. '
      'Escribe los números con cifras (112, 45), iguales que en el fragmento. '
      'Si la pregunta es concreta, contéstala en una o dos frases y nada más. '
      'Si pide cómo hacer algo, en pasos, uno por línea, como mucho 7. '
      'Termina cada frase con el fragmento del que sale, por ejemplo [E1]. '
      'Si los fragmentos no contestan a la pregunta, escribe solo: «La documentación no lo dice». '
      'Nunca digas que una planta, seta o alimento es comestible o seguro.';

  static List<AiEvidence> evidence(List<SearchDoc> docs, {String query = '', bool strict = false}) => [
    for (final (i, d) in docs.take(strict ? strictDocs : maxDocs).indexed)
      AiEvidence(
        ref: 'E${i + 1}',
        text: '${d.kind.label} · ${d.title}: ${snippet(d.text, query, max: strict ? strictChars : maxChars)}',
        url: d.url,
      ),
  ];

  /// De un texto largo, los trozos que más hablan de la pregunta, en su
  /// orden original y sin pasar de [max] letras. Si ninguno la nombra (lo
  /// encontró el modelo por significado), el principio.
  static String snippet(String text, String query, {int max = maxChars}) {
    if (text.length <= max) return text;
    final terms = {for (final w in Ask.terms(query)) Ask.stem(w)};
    final parts = text.split(RegExp(r'(?<=[.;:!?])\s+|\s·\s')).where((p) => p.trim().isNotEmpty).toList();
    int score(String p) {
      final words = {for (final w in fold(p).split(RegExp(r'[^a-z0-9ñ]+'))) Ask.stem(w)};
      return terms.where(words.contains).length;
    }

    final ranked = [for (final (i, p) in parts.indexed) (i: i, p: p, s: score(p))]
      ..sort((a, b) => b.s != a.s ? b.s - a.s : a.i - b.i);
    if (ranked.isEmpty || ranked.first.s == 0) return '${text.substring(0, max)}…';
    final keep = <({int i, String p, int s})>[];
    var len = 0;
    for (final r in ranked) {
      if (r.s == 0 || len + r.p.length > max) continue;
      keep.add(r);
      len += r.p.length + 3;
    }
    if (keep.isEmpty) return '${ranked.first.p.substring(0, max)}…';
    keep.sort((a, b) => a.i - b.i);
    return keep.map((r) => r.p.trim()).join(' · ');
  }

  static String user(String question, List<AiEvidence> ev, {String? before}) => [
    'FRAGMENTOS:',
    for (final e in ev) '[${e.ref}] ${e.text}',
    '',
    if (before != null) 'ANTES PREGUNTÓ: $before',
    'PREGUNTA: $question',
  ].join('\n');
}
