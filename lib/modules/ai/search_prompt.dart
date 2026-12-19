import '../../core/ai.dart';
import '../../core/search.dart';

/// Lo que recibe el modelo de inteligencia para contestar con lo encontrado.
/// Igual que el resumen del vigía: fragmentos numerados, citas obligatorias
/// y las cifras que no estén en los fragmentos se marcan como no verificadas.
abstract final class SearchPrompt {
  static const maxDocs = 6;
  static const maxChars = 900;

  static const system =
      'Eres el bibliotecario de Centinela, una app de preparación ante crisis. Contestas en español, claro y breve '
      '(como mucho 6 frases). Usa SOLO los fragmentos numerados que se te dan y cita cada idea entre corchetes, '
      'por ejemplo [E2]. Si los fragmentos no contestan a la pregunta, dilo tal cual: «La biblioteca no lo dice». '
      'Nunca digas que una planta, seta o alimento es comestible o seguro: eso no se puede saber por una '
      'descripción. Ante una urgencia de salud, lo primero es llamar al 112. No des dosis que no estén en los fragmentos.';

  static List<AiEvidence> evidence(List<SearchDoc> docs) => [
    for (final (i, d) in docs.take(maxDocs).indexed)
      AiEvidence(
        ref: 'E${i + 1}',
        text: '${d.kind.label} · ${d.title}: ${d.text.length > maxChars ? '${d.text.substring(0, maxChars)}…' : d.text}',
        url: d.url,
      ),
  ];

  static String user(String question, List<AiEvidence> ev) => [
    'FRAGMENTOS:',
    for (final e in ev) '[${e.ref}] ${e.text}',
    '',
    'PREGUNTA: $question',
  ].join('\n');
}
