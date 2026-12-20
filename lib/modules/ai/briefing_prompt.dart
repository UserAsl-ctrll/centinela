import '../../core/ai.dart';
import '../../core/watch.dart';
import '../../core/watch_brief.dart';

/// Pulir el briefing: la IA reescribe cada bloque en prosa clara, con las
/// mismas citas y sin añadir nada. Si no puede, se queda la versión del
/// código.
abstract final class BriefingPrompt {
  static const system =
      'Eres el redactor del briefing diario de Centinela. Reescribe las notas numeradas en español claro, '
      'en 2 a 4 frases, sin añadir hechos, cifras, nombres ni opiniones que no estén en las notas. '
      'Conserva las citas entre corchetes, por ejemplo [N2], detrás de cada idea. '
      'Respeta el lenguaje de probabilidad tal cual (probable, improbable…) y la confianza. '
      'Si las notas dicen quién afirma algo, mantén quién lo afirma: no lo conviertas en un hecho.';

  /// Bloques que se pulen (las voces se dejan tal cual: cada bloque habla
  /// con sus palabras).
  static const sections = [
    BriefSection.essentials,
    BriefSection.changes,
    BriefSection.eastFlank,
    BriefSection.belgium,
    BriefSection.offRadar,
    BriefSection.topic,
    BriefSection.watch72h,
    BriefSection.scenarios,
  ];

  static List<AiEvidence> evidence(List<BriefItem> items) => [
    for (final (i, it) in items.indexed)
      AiEvidence(
        ref: 'N${i + 1}',
        text: [
          it.text,
          if (it.probability case final p?) '(${IcdBand.of(p).label})',
          if (it.confidence case final c?) '(${c.label.toLowerCase()})',
        ].join(' '),
        url: it.url,
      ),
  ];

  static String user(BriefSection s, List<AiEvidence> ev) => [
    'BLOQUE: ${s.label}',
    'NOTAS:',
    for (final e in ev) '[${e.ref}] ${e.text}',
  ].join('\n');

  /// Bloques con contenido de un briefing, en orden.
  static List<(BriefSection, List<BriefItem>)> of(DailyBriefing b) => [
    for (final s in sections)
      if (b.of(s).isNotEmpty) (s, b.of(s)),
  ];
}
