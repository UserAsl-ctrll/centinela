import 'package:material_ui/material_ui.dart';

import '../../core/ai.dart';
import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/news.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'ai_sheet.dart';

/// «Investigar con la IA»: la IA del móvil ordena lo que dicen las fuentes de
/// un suceso o de una situación y contesta preguntas. No pone probabilidades
/// ni niveles, y lo que no sale en las fuentes se marca.
class InvestigateCard extends StatefulWidget {
  const InvestigateCard({
    super.key,
    required this.board,
    required this.bus,
    required this.now,
    required this.storyId,
    this.ids = const {},
    this.evidence,
    this.about = 'este suceso',
  });
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;
  final String storyId;

  /// Otros ids con los que se pudo investigar lo mismo.
  final Set<String> ids;

  /// Las pruebas de una situación; null si es un suceso de la prensa.
  final List<AiEvidence>? evidence;
  final String about;

  @override
  State<InvestigateCard> createState() => _InvestigateCardState();
}

class _InvestigateCardState extends State<InvestigateCard> {
  final _ask = TextEditingController();

  @override
  void dispose() {
    _ask.dispose();
    super.dispose();
  }

  void _investigate([String? q]) => widget.bus.publish(
    StoryInvestigate(source: 'ui', at: widget.now(), storyId: widget.storyId, question: q, evidence: widget.evidence),
  );

  void _send() {
    final q = _ask.text.trim();
    if (q.length < 3) return;
    _ask.clear();
    FocusScope.of(context).unfocus();
    _investigate(q);
  }

  @override
  Widget build(BuildContext context) {
    final ids = {...widget.ids, widget.storyId};
    final mine = widget.board.recent<StoryDossier>().where((d) => ids.contains(d.storyId)).toList();
    final main = mine.where((d) => d.question == null).firstOrNull;
    final asked = mine.where((d) => d.question != null).firstOrNull;
    final hasModel = widget.board.latest<AiState>()?.active.containsKey(AiTask.intel) ?? false;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CardHeader(tag: TagPill(icon: Icons.psychology_outlined, label: 'La IA lo investiga', tone: Tone.violet)),
          const SizedBox(height: 10),
          if (!hasModel) ...[
            Text(
              'Con un modelo descargado, la IA del móvil compara lo que dice cada fuente, busca contradicciones y contesta tus preguntas. Sin conexión y sin enviar nada fuera.',
              style: Txt.bodySoft.copyWith(fontSize: 13),
            ),
            TextButton(
              onPressed: () => AiSheet.show(context, widget.board, widget.bus, widget.now),
              child: const Text('Elegir modelo'),
            ),
          ] else ...[
            if (main == null)
              TextButton(onPressed: _investigate, child: Text('Investigar ${widget.about}'))
            else
              _dossier(main),
            if (asked != null) ...[
              const SizedBox(height: 14),
              Text(asked.question!, style: Txt.label),
              const SizedBox(height: 4),
              _dossier(asked),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _ask,
              onSubmitted: (_) => _send(),
              textInputAction: TextInputAction.send,
              decoration: InputDecoration(
                hintText: 'Pregunta sobre ${widget.about}',
                suffixIcon: IconButton(tooltip: 'Preguntar', icon: const Icon(Icons.arrow_upward_rounded), onPressed: _send),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _dossier(StoryDossier d) {
    if (d.working) return Text('Comparando las fuentes…', style: Txt.bodySoft);
    if (d.failed case final f?) return Text(f, style: Txt.bodySoft.copyWith(color: Tone.red.fg));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SelectableText(d.text, style: Txt.body),
        const SizedBox(height: 6),
        Text(
          d.unverified.isEmpty
              ? 'Escrito por la IA del móvil con ${d.evidence.length} notas de las fuentes de abajo. Puede equivocarse, y no cambia niveles ni avisos.'
              : 'Ojo: ${d.unverified.join(', ')} no sale en ninguna de las fuentes. No te fíes de esa cifra.',
          style: Txt.bodySoft.copyWith(fontSize: 12, color: d.unverified.isEmpty ? null : Tone.red.fg),
        ),
      ],
    );
  }
}
