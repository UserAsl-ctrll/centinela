import 'package:material_ui/material_ui.dart';

import '../../core/ai.dart';
import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'world_home.dart' show openSource;
import 'world_screen.dart' show fmtAgo;

/// Tarjeta «Lo explica la IA local»: la última explicación del modelo de
/// inteligencia, o cómo empezar si aún no hay modelo.
class AiCard extends StatelessWidget {
  const AiCard({super.key, required this.board, required this.bus, required this.now});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) {
    final st = board.latest<AiState>();
    final b = board.latest<AiBrief>();
    final model = st?.active[AiTask.intel];
    final working = model != null && st?.of(model).status == AiModelStatus.working;
    return SurfaceCard(
      onTap: () => AiSheet.show(context, board, bus, now),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: const TagPill(icon: Icons.auto_awesome_outlined, label: 'IA local', tone: Tone.violet),
            trailing: model == null ? null : 'SIN CONEXIÓN',
          ),
          const SizedBox(height: 8),
          if (st != null && !st.supported)
            Text(st.reason ?? 'Este móvil no puede ejecutar modelos locales.', style: Txt.bodySoft.copyWith(fontSize: 12))
          else if (model == null)
            Text(
              'Descarga un modelo pequeño y Centinela te explicará en claro lo que vigila, dentro del móvil y sin enviar nada. '
              'El recomendado ocupa ${AiCatalog.byId('qwen3.5-2b')!.sizeLabel}: mejor con wifi.',
              style: Txt.bodySoft.copyWith(fontSize: 12),
            )
          else if (working)
            Text('Leyendo lo que ha recogido el vigía…', style: Txt.bodySoft.copyWith(fontSize: 12))
          else if (b == null || b.failed != null)
            Text(b?.failed ?? 'Aún sin explicación: se hará sola en la próxima vuelta con cambios, o pídela ahora.', style: Txt.bodySoft.copyWith(fontSize: 12))
          else ...[
            Text(b.situation, style: Txt.body.copyWith(fontSize: 13), maxLines: 4, overflow: TextOverflow.ellipsis),
            if (b.doNow.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(b.doNow, style: Txt.body.copyWith(fontSize: 12, color: Tone.blue.fg), maxLines: 2, overflow: TextOverflow.ellipsis),
            ],
            const SizedBox(height: 6),
            Text(
              '${AiCatalog.byId(b.modelId)?.name ?? b.modelId} · ${fmtAgo(b.at, now())}'
              '${b.unverified.isEmpty ? '' : ' · ${b.unverified.length} cifra(s) sin verificar'}',
              style: Txt.caption.copyWith(letterSpacing: 0),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (model != null && !working)
                SoftChip(
                  icon: Icons.refresh_rounded,
                  label: 'Explicar ahora',
                  onTap: () => bus.publish(AiBriefRequest(source: 'ui', at: now())),
                ),
              SoftChip(icon: Icons.tune_rounded, label: 'Modelos', onTap: () => AiSheet.show(context, board, bus, now)),
            ],
          ),
        ],
      ),
    );
  }
}

/// La explicación completa (con su evidencia) y los modelos de cada tarea.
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
            Text('IA local', style: Txt.headline.copyWith(fontSize: 22)),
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
              _section('EN QUÉ SE BASA'),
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
    Widget action;
    if (!spec.available) {
      action = Text('PRÓXIMAMENTE', style: Txt.caption);
    } else {
      action = switch (s.status) {
        AiModelStatus.absent || AiModelStatus.error => TextButton(
          onPressed: supported ? () => bus.publish(AiInstallRequest(source: 'ui', at: now(), modelId: spec.id)) : null,
          child: Text('Descargar (${spec.sizeLabel})'),
        ),
        AiModelStatus.downloading => Text('${s.progress} %', style: Txt.label),
        AiModelStatus.working => Text('TRABAJANDO', style: Txt.caption),
        AiModelStatus.ready => TextButton(
          onPressed: () => bus.publish(AiRemoveRequest(source: 'ui', at: now(), modelId: spec.id)),
          child: const Text('Quitar'),
        ),
      };
    }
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
