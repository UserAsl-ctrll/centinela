import 'package:material_ui/material_ui.dart';

import '../../core/triage.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';

Tone triageTone(TriageColor c) => switch (c) {
  TriageColor.red => Tone.red,
  TriageColor.yellow => Tone.amber,
  TriageColor.green => Tone.green,
  TriageColor.black => Tone.neutral,
};

/// Triaje START paso a paso, con recuento por colores para varios heridos.
class TriageSheet extends StatefulWidget {
  const TriageSheet({super.key});

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Ui.bg,
    builder: (_) => const TriageSheet(),
  );

  @override
  State<TriageSheet> createState() => _TriageSheetState();
}

class _TriageSheetState extends State<TriageSheet> {
  var _path = <TriageStep>[Start.first];
  final _tally = {for (final c in TriageColor.values) c: 0};

  TriageStep get _step => _path.last;

  void _answer(bool yes) => setState(() {
    final n = Start.next(_step, yes);
    _path = [..._path, n];
    if (n.result != null) _tally[n.result!] = _tally[n.result!]! + 1;
  });

  void _back() => setState(() {
    if (_path.length < 2) return;
    final r = _step.result;
    if (r != null) _tally[r] = _tally[r]! - 1;
    _path = _path.sublist(0, _path.length - 1);
  });

  @override
  Widget build(BuildContext context) {
    final r = _step.result;
    final done = _tally.values.fold(0, (a, b) => a + b);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          Text('Triaje de heridos', style: Txt.headline.copyWith(fontSize: 22)),
          const SizedBox(height: 4),
          Text(
            'Método START: para muchos heridos y pocas manos. Menos de un minuto por persona. Llama al 112 en cuanto puedas.',
            style: Txt.bodySoft,
          ),
          const SizedBox(height: 16),
          if (r == null) ...[
            Text(_step.text, style: Txt.headline.copyWith(fontSize: 20)),
            const SizedBox(height: 8),
            Text(_step.help, style: Txt.body),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: FilledButton(onPressed: () => _answer(true), child: const Text('Sí')),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton(onPressed: () => _answer(false), child: const Text('No')),
                ),
              ],
            ),
          ] else
            Container(
              padding: const EdgeInsets.all(Ui.pad),
              decoration: BoxDecoration(color: triageTone(r).bg, borderRadius: BorderRadius.circular(Ui.rCard)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${r.label.toUpperCase()} · ${r.meaning}', style: Txt.headline.copyWith(fontSize: 20, color: triageTone(r).fg)),
                  const SizedBox(height: 8),
                  Text(r.action, style: Txt.body),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => setState(() => _path = [Start.first]),
                    icon: const Icon(Icons.person_add_alt_1_rounded),
                    label: const Text('Siguiente herido'),
                  ),
                ],
              ),
            ),
          if (_path.length > 1)
            TextButton.icon(onPressed: _back, icon: const Icon(Icons.undo_rounded), label: const Text('Corregir la última respuesta')),
          if (done > 0) ...[
            const SizedBox(height: 16),
            Text('HERIDOS CLASIFICADOS: $done', style: Txt.caption),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in TriageColor.values)
                  if (_tally[c]! > 0) TagPill(icon: Icons.circle, label: '${c.label}: ${_tally[c]}', tone: triageTone(c)),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Text(
            'Orientativo, no sustituye a un sanitario. Con pocos heridos y ayuda disponible no se hace triaje: se atiende '
            'a cada uno. Vuelve a valorar a los heridos cada pocos minutos: pueden cambiar de color.',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
        ],
      ),
    );
  }
}
