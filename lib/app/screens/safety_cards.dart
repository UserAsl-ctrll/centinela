import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/safety.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';

/// Las reglas de seguridad de Saber (assets/saber/seguridad.json), leídas una vez.
abstract final class SafetyAsset {
  static Future<Safety>? _loading;

  static Future<Safety> load() => _loading ??= rootBundle.loadString('assets/saber/seguridad.json').then(Safety.parse);
}

/// Todo lo que dice la seguridad sobre una pregunta, en el orden en que hay
/// que leerlo: urgencias, lista negra, confusiones y grupos de riesgo.
class SafetyPanel extends StatelessWidget {
  const SafetyPanel({super.key, required this.check, required this.dial, this.remedyNotice});
  final SafetyCheck check;
  final void Function(String number) dial;

  /// Se enseña si la pregunta es de remedios ("uso tradicional ≠ funciona").
  final String? remedyNotice;

  @override
  Widget build(BuildContext context) {
    final c = check;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final a in c.alarms) ...[AlarmCard(alarm: a, dial: dial), const SizedBox(height: Ui.gap)],
        for (final b in c.banned) ...[BannedCard(plant: b), const SizedBox(height: Ui.gap)],
        for (final x in c.confusions) ...[ConfusionCard(confusion: x), const SizedBox(height: Ui.gap)],
        for (final g in c.groups) ...[
          _Note(icon: Icons.family_restroom_rounded, title: g.title, text: g.warning, tone: Tone.amber),
          const SizedBox(height: 10),
        ],
        if (c.remedy && remedyNotice != null && c.alarms.isEmpty) ...[
          _Note(
            icon: Icons.science_outlined,
            title: 'Uso tradicional no es lo mismo que eficacia',
            text: remedyNotice!,
            tone: Tone.blue,
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

/// Una urgencia: qué hacer, paso a paso, y a quién llamar.
class AlarmCard extends StatelessWidget {
  const AlarmCard({super.key, required this.alarm, required this.dial});
  final SafetyAlarm alarm;
  final void Function(String number) dial;

  @override
  Widget build(BuildContext context) {
    final a = alarm;
    final tone = a.level == 'vigilar' ? Tone.amber : Tone.red;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: TagPill(icon: Icons.emergency_rounded, label: a.title, tone: tone),
            trailing: switch (a.level) {
              '112' => 'Llama ya',
              'urgencias' => 'Médico hoy',
              _ => 'Qué hacer',
            },
            trailingColor: tone.fg,
          ),
          const SizedBox(height: 12),
          for (final (i, s) in a.steps.indexed) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 22,
                  child: Text('${i + 1}.', style: Txt.label.copyWith(color: tone.fg)),
                ),
                Expanded(child: Text(s, style: Txt.body)),
              ],
            ),
            const SizedBox(height: 8),
          ],
          if (a.calls.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, c) in a.calls.indexed)
                  if (i == 0)
                    FilledButton.icon(
                      onPressed: () => dial(c.number),
                      style: FilledButton.styleFrom(backgroundColor: Tone.red.fg, foregroundColor: Colors.white),
                      icon: const Icon(Icons.call_rounded, size: 18),
                      label: Text(c.label),
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: () => dial(c.number),
                      icon: const Icon(Icons.call_outlined, size: 18),
                      label: Text(c.label),
                    ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          _Sources(a.sources),
        ],
      ),
    );
  }
}

/// Una planta que nunca es un remedio casero.
class BannedCard extends StatelessWidget {
  const BannedCard({super.key, required this.plant});
  final BannedPlant plant;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: TagPill(icon: Icons.block_rounded, label: plant.name, tone: Tone.red),
            trailing: 'No es un remedio',
            trailingColor: Tone.red.fg,
          ),
          const SizedBox(height: 12),
          Text(plant.warning, style: Txt.prose),
          if (plant.hideUses) ...[
            const SizedBox(height: 8),
            Text('Sus usos medicinales tradicionales no se muestran aquí.', style: Txt.bodySoft),
          ],
          const SizedBox(height: 10),
          _Sources(plant.sources),
        ],
      ),
    );
  }
}

/// Un comestible y sus dobles peligrosos: cómo distinguirlos.
class ConfusionCard extends StatelessWidget {
  const ConfusionCard({super.key, required this.confusion});
  final Confusion confusion;

  @override
  Widget build(BuildContext context) {
    final c = confusion;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CardHeader(
            tag: TagPill(icon: Icons.compare_arrows_rounded, label: 'Confusión peligrosa', tone: Tone.amber),
          ),
          const SizedBox(height: 12),
          Text(c.title, style: Txt.label),
          const SizedBox(height: 10),
          for (final h in c.howTo) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 7, right: 8),
                  child: Icon(Icons.circle, size: 6, color: Tone.amber.fg),
                ),
                Expanded(child: Text(h, style: Txt.body)),
              ],
            ),
            const SizedBox(height: 6),
          ],
          if (c.fact case final f?) ...[const SizedBox(height: 4), Text(f, style: Txt.bodySoft)],
          if (c.rule case final r?) ...[
            const SizedBox(height: 8),
            Text(r, style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
          ],
          const SizedBox(height: 10),
          _Sources(c.sources),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.title, required this.text, required this.tone});
  final IconData icon;
  final String title;
  final String text;
  final Tone tone;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: tone.fg),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Txt.label),
                const SizedBox(height: 4),
                Text(text, style: Txt.body),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Sources extends StatelessWidget {
  const _Sources(this.sources);
  final List<String> sources;

  @override
  Widget build(BuildContext context) {
    if (sources.isEmpty) return const SizedBox.shrink();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.menu_book_rounded, size: 14, color: Ui.inkSoft),
        const SizedBox(width: 6),
        Expanded(child: Text(sources.join(' · '), style: Txt.bodySoft.copyWith(fontSize: 12))),
      ],
    );
  }
}
