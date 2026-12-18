import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/events.dart';
import '../map/nearby_help.dart';
import '../map/world_map.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'triage_sheet.dart';

/// Panel: a quién llamar aquí y el hospital, la farmacia… más cercanos.
/// Todo sale de datos guardados en el móvil: funciona sin cobertura de datos
/// (para llamar sí hace falta red de voz, de cualquier operador).
class EmergencyCard extends StatelessWidget {
  const EmergencyCard({super.key, required this.info, required this.help, required this.hasFix, this.onCall});
  final EmergencyInfo? info;
  final List<NearbyHelp> help;
  final bool hasFix;

  /// Para los tests; por defecto abre el marcador del teléfono con el número.
  final void Function(String number)? onCall;

  static const reachesText = {
    'todo': 'policía, ambulancia y bomberos',
    'ambulancia': 'ambulancia',
    'policia': 'policía',
    'bomberos': 'bomberos',
    'gsm': 'desde cualquier móvil, casi en todo el mundo',
  };

  static const kindIcons = {
    MapKind.hospital: Icons.local_hospital_rounded,
    MapKind.health: Icons.medical_services_outlined,
    MapKind.pharmacy: Icons.medication_outlined,
    MapKind.police: Icons.local_police_outlined,
    MapKind.fire: Icons.fire_truck_outlined,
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
          SoftChip(icon: Icons.personal_injury_outlined, label: 'Triaje de heridos (START)', onTap: () => TriageSheet.show(context)),
          const SizedBox(height: 14),
          if (help.isNotEmpty) ...[
            const Caption('Lo más cercano (en línea recta)'),
            const SizedBox(height: 6),
            for (final h in help) _HelpRow(h),
          ] else
            Text(
              hasFix
                  ? 'Descarga el mapa de tu zona (Mapa → Paquetes) para ver el hospital y la farmacia más cercanos.'
                  : 'Con GPS verás aquí el hospital y la farmacia más cercanos.',
              style: Txt.bodySoft.copyWith(fontSize: 13),
            ),
        ],
      ),
    );
  }
}

class _HelpRow extends StatelessWidget {
  const _HelpRow(this.h);
  final NearbyHelp h;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          IconSquare(
            icon: EmergencyCard.kindIcons[h.point.kind] ?? Icons.place_outlined,
            color: h.point.kind == MapKind.pharmacy ? Tone.green.bg : Tone.red.bg,
            iconColor: h.point.kind == MapKind.pharmacy ? Tone.green.fg : Tone.red.fg,
            size: 32,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(h.point.name, style: Txt.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                if (h.point.name != h.kindName) Text(h.kindName, style: Txt.bodySoft.copyWith(fontSize: 12)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(h.where, style: Txt.label.copyWith(color: Ui.inkSoft)),
        ],
      ),
    );
  }
}
