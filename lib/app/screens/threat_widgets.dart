import 'package:material_ui/material_ui.dart';

import '../../core/brain.dart';
import '../../core/sanctions.dart';
import '../../core/today.dart';
import '../advice_done.dart';
import '../translate/translations.dart';
import '../ui/tokens.dart';
import 'situation_widgets.dart';
import 'world_home.dart' show openSource;

/// Piezas de amenazas y consejos: las mismas en la portada, en la lista y en
/// las fichas.

Tone severityTone(int s) => s >= 3
    ? Tone.red
    : s == 2
    ? Tone.amber
    : Tone.neutral;

/// Líneas de una fila compacta: una, salvo que la persona use letra grande;
/// entonces se deja sitio en vez de cortar.
int compactLines(BuildContext context, [int normal = 1]) =>
    MediaQuery.textScalerOf(context).scale(10) > 12 ? normal + 3 : normal;

/// El título de una fila compacta: algo junto, para que quepan más palabras.
TextStyle get compactTitle => Txt.body.copyWith(fontSize: 15, height: 1.3, fontWeight: FontWeight.w600, letterSpacing: -0.2);

/// Gravedad de 1 a 3: tres barras que suben. Para quien no ve, en palabras.
class SeverityBar extends StatelessWidget {
  const SeverityBar(this.severity, {super.key});
  final int severity;

  @override
  Widget build(BuildContext context) {
    final n = severity.clamp(1, 3);
    return Semantics(
      label: 'Gravedad: ${ThreatText.severity(n).toLowerCase()}, $n de 3',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 1; i <= 3; i++)
            Container(
              width: 5,
              height: 5.0 + 4 * i,
              margin: EdgeInsets.only(left: i == 1 ? 0 : 3),
              decoration: BoxDecoration(
                color: i <= n ? severityTone(n).fg : Ui.outline,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
        ],
      ),
    );
  }
}

/// Una amenaza en una lista: capa, qué es, en qué punto está, lo probable que
/// es si hay cifra, y lo grave que sería.
class ThreatRow extends StatelessWidget {
  const ThreatRow({super.key, required this.threat, required this.onTap, this.grouped = false});
  final Threat threat;

  /// Bajo el título de su etapa: en vez de repetirla, se dice dónde. Hay más
  /// sitio y el título puede ocupar dos líneas.
  final bool grouped;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = threat;
    final likely = ThreatText.likely(t.outlook);
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Ui.rInner),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              Icon(domainLook(t.domain), size: 20, color: Ui.ink, semanticLabel: t.domain.label),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      Translations.es(t.title),
                      style: compactTitle,
                      maxLines: compactLines(context, grouped ? 2 : 1),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      '${grouped ? ThreatText.reach(t.reach) : t.stage.label}${likely.isEmpty ? '' : ', $likely'}',
                      style: Txt.bodySoft.copyWith(height: 1.3),
                      maxLines: compactLines(context),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              // La barra sola se confunde con la cobertura: lleva su palabra.
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SeverityBar(t.severity),
                  const SizedBox(height: 2),
                  ExcludeSemantics(
                    child: Text(ThreatText.severity(t.severity), style: Txt.bodySoft.copyWith(fontSize: 12, height: 1.2)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Un consejo: qué hacer, para cuándo y «Hecho». Al tocarlo, el porqué.
class AdviceRow extends StatelessWidget {
  const AdviceRow({super.key, required this.advice, required this.done, required this.onDone});
  final Advice advice;
  final bool done;
  final ValueChanged<bool> onDone;

  @override
  Widget build(BuildContext context) {
    final a = advice;
    final urgent = a.urgency == AdviceUrgency.now;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => _why(context),
              borderRadius: BorderRadius.circular(Ui.rInner),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      Translations.es(a.text),
                      style: Txt.body.copyWith(
                        fontSize: 15,
                        height: 1.25,
                        fontWeight: FontWeight.w500,
                        color: done ? Ui.inkSoft : null,
                      ),
                      maxLines: compactLines(context, 2),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (urgent && !done) ...[
                          Icon(Icons.priority_high_rounded, size: 14, color: Tone.red.fg),
                          const SizedBox(width: 2),
                        ],
                        Flexible(
                          child: Text(
                            done ? 'Hecho' : a.urgency.label,
                            style: Txt.bodySoft.copyWith(
                              height: 1.3,
                              color: urgent && !done ? Ui.ink : null,
                              fontWeight: urgent && !done ? FontWeight.w700 : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (done)
            TextButton(onPressed: () => onDone(false), child: const Text('Deshacer'))
          else
            OutlinedButton(
              key: ValueKey('consejo:${a.id}'),
              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14)),
              onPressed: () => onDone(true),
              child: const Text('Hecho'),
            ),
        ],
      ),
    );
  }

  void _why(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(Translations.es(advice.text), style: Txt.title),
          const SizedBox(height: 10),
          Text(
            advice.why.isEmpty ? 'No tenemos apuntado el motivo.' : 'Por qué: ${Translations.es(advice.why)}',
            style: Txt.body.copyWith(fontSize: 15),
          ),
          if (advice.source.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('De dónde sale: ${advice.source}', style: Txt.bodySoft),
          ],
          // Los medios sancionados en la UE no se enlazan.
          if (advice.url case final u? when !EuSanctions.isBlockedUrl(u)) ...[
            const SizedBox(height: 6),
            TextButton(onPressed: () => openSource(u), child: const Text('Abrir la fuente')),
          ],
        ],
      ),
    ),
  );
}

/// Los consejos de una ficha, dentro de su tarjeta, con sus marcas.
class AdviceList extends StatelessWidget {
  const AdviceList({super.key, required this.advice, required this.now});
  final List<Advice> advice;
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: AdviceDone.marks,
    builder: (context, _, _) => Column(
      children: [
        for (final (i, a) in advice.indexed) ...[
          if (i > 0) Divider(height: 1, color: Ui.line),
          AdviceRow(
            advice: a,
            done: AdviceDone.isDone(a, now()),
            onDone: (v) => AdviceDone.mark(a, now(), done: v).ignore(),
          ),
        ],
      ],
    ),
  );
}
