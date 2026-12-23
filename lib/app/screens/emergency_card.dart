import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/events.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'triage_sheet.dart';

/// A quién llamar aquí. Sale de datos guardados en el móvil: funciona sin
/// cobertura de datos
/// (para llamar sí hace falta red de voz, de cualquier operador).
class EmergencyCard extends StatelessWidget {
  const EmergencyCard({super.key, required this.info, this.onCall});
  final EmergencyInfo? info;

  /// Para los tests; por defecto abre el marcador del teléfono con el número.
  final void Function(String number)? onCall;

  static const reachesText = {
    'todo': 'policía, ambulancia y bomberos',
    'ambulancia': 'ambulancia',
    'policia': 'policía',
    'bomberos': 'bomberos',
    'gsm': 'desde cualquier móvil, casi en todo el mundo',
  };

  static Future<void> dial(String number) => launchUrl(Uri(scheme: 'tel', path: number));

  @override
  Widget build(BuildContext context) {
    final c = info?.contact ?? EmergencyContact.unknown;
    final where = !c.known
        ? 'País sin identificar'
        : info!.fromMemory
        ? '${c.country} · última posición'
        : c.country;
    final call = onCall ?? dial;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: const TagPill(icon: Icons.emergency_outlined, label: 'Emergencia', tone: Tone.red),
            trailing: where,
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    BigNumber(value: c.number),
                    Text(reachesText[c.reaches] ?? c.reaches, style: Txt.bodySoft.copyWith(fontSize: 13)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Tone.red.fg, foregroundColor: Ui.onAccent),
                onPressed: () => call(c.number),
                icon: const Icon(Icons.call_rounded),
                label: Text('Llamar al ${c.number}'),
              ),
            ],
          ),
          if (c.others.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, number) in c.others)
                  SoftChip(icon: Icons.call_outlined, label: '$label $number', onTap: () => call(number)),
              ],
            ),
          ],
          const SizedBox(height: 12),
          SoftChip(icon: Icons.personal_injury_outlined, label: 'Triaje START', onTap: () => TriageSheet.show(context)),
        ],
      ),
    );
  }
}
