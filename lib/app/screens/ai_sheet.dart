import 'package:material_ui/material_ui.dart';

import '../../core/ai.dart';
import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'world_home.dart' show openSource;
import 'world_screen.dart' show fmtAgo;

/// Para quien quiera verlo por dentro (Ajustes, Avanzado): la explicación
/// completa con su evidencia y los modelos de cada tarea.
class AiSheet extends StatelessWidget {
  const AiSheet({super.key, required this.board, required this.bus, required this.now});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  static Future<void> show(BuildContext context, Blackboard board, EventBus bus, DateTime Function() now) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Ui.bg,
        builder: (_) => AiSheet(board: board, bus: bus, now: now),
      );

  Widget _section(String t) => Padding(padding: const EdgeInsets.only(top: 18, bottom: 6), child: Text(t, style: Txt.caption));

  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.92,
    builder: (context, scroll) => ListenableBuilder(
      listenable: board,
      builder: (context, _) {
        final st = board.latest<AiState>();
        final b = board.latest<AiBrief>();
        return ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          children: [
            Text('Modelos de la inteligencia', style: Txt.headline.copyWith(fontSize: 22)),
            const SizedBox(height: 6),
            Text(
              'Un modelo pequeño para cada tarea, dentro del móvil: no envía nada y funciona sin conexión. Los modelos no '
              'son la fuente de verdad: explican lo que los motores de Centinela ya han medido, y cualquier cifra que digan '
              'y no esté en los datos se marca como sin verificar.',
              style: Txt.bodySoft.copyWith(fontSize: 12),
            ),
            if (st != null && !st.supported) ...[
              const SizedBox(height: 12),
              Text(st.reason ?? '', style: Txt.body.copyWith(fontSize: 13, color: Tone.red.fg)),
            ],
            if (b != null && b.failed == null) ...[
              _section('LA ÚLTIMA EXPLICACIÓN · ${fmtAgo(b.at, now()).toUpperCase()} · ${b.seconds} S'),
              for (final (t, v) in [
                ('Situación', b.situation),
                ('Por qué importa', b.why),
                ('Vigilar', b.watch),
                ('Qué hacer', b.doNow),
              ])
                if (v.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [Text(t, style: Txt.label), const SizedBox(height: 2), Text(v, style: Txt.body.copyWith(fontSize: 13))],
                    ),
                  ),
              if (b.unverified.isNotEmpty)
                Text(
                  'Cifras que el modelo dijo y no están en los datos (no te fíes de ellas): ${b.unverified.join(', ')}.',
                  style: Txt.body.copyWith(fontSize: 12, color: Tone.amber.fg),
                ),
              _section('En qué se basa'),
              for (final e in b.evidence)
                InkWell(
                  onTap: e.url == null ? null : () => openSource(e.url!),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('[${e.ref}] ${e.text}', style: Txt.bodySoft.copyWith(fontSize: 12)),
                  ),
                ),
            ] else if (b?.failed != null) ...[
              const SizedBox(height: 12),
              Text(b!.failed!, style: Txt.body.copyWith(fontSize: 13)),
            ],
            for (final t in AiTask.values) ...[
              _section(t.label.toUpperCase()),
              Text(t.description, style: Txt.bodySoft.copyWith(fontSize: 12)),
              const SizedBox(height: 8),
              for (final m in AiCatalog.forTask(t)) _ModelRow(spec: m, state: st, bus: bus, now: now),
            ],
            _section('VAN DENTRO DE LA APP'),
            Text(
              'Reconocer plantas por una foto: Iris 9, de Bruno Paiva (CC BY 4.0), 1.569 especies. Leer etiquetas: ML Kit, de '
              'Google. Los dos funcionan sin conexión y no hay que descargarlos.',
              style: Txt.bodySoft.copyWith(fontSize: 12),
            ),
          ],
        );
      },
    ),
  );
}

class _ModelRow extends StatelessWidget {
  const _ModelRow({required this.spec, required this.state, required this.bus, required this.now});
  final AiModelSpec spec;
  final AiState? state;
  final EventBus bus;
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) {
    final s = state?.of(spec.id) ?? const AiModelState(status: AiModelStatus.absent);
    final active = state?.active[spec.task] == spec.id;
    final supported = state?.supported ?? false;
    final action = switch (s.status) {
      AiModelStatus.absent || AiModelStatus.error => TextButton(
        onPressed: supported ? () => bus.publish(AiInstallRequest(source: 'ui', at: now(), modelId: spec.id)) : null,
        child: Text('Descargar (${spec.sizeLabel})'),
      ),
      AiModelStatus.downloading => Text('${s.progress} %', style: Txt.label),
      AiModelStatus.working => Text('Trabajando', style: Txt.caption),
      AiModelStatus.ready => TextButton(
        onPressed: () => bus.publish(AiRemoveRequest(source: 'ui', at: now(), modelId: spec.id)),
        child: const Text('Quitar'),
      ),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('${spec.name}${spec.recommended ? ' · recomendado' : ''}${active ? ' · en uso' : ''}', style: Txt.label),
                ),
                action,
              ],
            ),
            if (s.status == AiModelStatus.downloading) ...[
              const SizedBox(height: 6),
              LinearProgressIndicator(value: s.progress / 100, minHeight: 4),
              if (s.note case final n?) ...[const SizedBox(height: 4), Text(n, style: Txt.bodySoft.copyWith(fontSize: 12))],
            ],
            const SizedBox(height: 4),
            Text(spec.note, style: Txt.bodySoft.copyWith(fontSize: 12)),
            const SizedBox(height: 2),
            InkWell(
              onTap: spec.licenseUrl.isEmpty ? null : () => openSource(spec.licenseUrl),
              child: Text(
                'Licencia ${spec.license}${spec.sizeBytes > 0 ? ' · ${spec.sizeLabel}' : ''} · ~${(spec.ramMb / 1000).toStringAsFixed(1).replaceAll('.', ',')} GB de memoria',
                style: Txt.caption.copyWith(letterSpacing: 0),
              ),
            ),
            if (s.error != null) Text(s.error!, style: Txt.bodySoft.copyWith(fontSize: 12, color: Tone.red.fg)),
          ],
        ),
      ),
    );
  }
}
