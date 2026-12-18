import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/remedies.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';

/// Las fichas de remedios (assets/saber/remedios.json), leídas una vez.
abstract final class RemedyAsset {
  static Future<Remedies>? _loading;

  static Future<Remedies> load() =>
      _loading ??= rootBundle.loadString('assets/saber/remedios.json').then(Remedies.parse);
}

/// Una ficha de remedio: para qué, con qué evidencia, cómo, cuándo no y
/// cuándo no basta. Abierta, se lee entera; cerrada, solo lo esencial.
class RemedyCard extends StatefulWidget {
  const RemedyCard({super.key, required this.remedy, this.open = false});
  final Remedy remedy;
  final bool open;

  @override
  State<RemedyCard> createState() => _RemedyCardState();
}

class _RemedyCardState extends State<RemedyCard> {
  late var _open = widget.open;

  @override
  Widget build(BuildContext context) {
    final r = widget.remedy;
    final tone = switch (r.level.id) {
      'A' || 'OMS' || 'EMA-WEU' => Tone.green,
      _ => Tone.blue,
    };
    Widget field(String title, String text, {Color? color}) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Txt.label.copyWith(color: color)),
          const SizedBox(height: 2),
          Text(text, style: Txt.body),
        ],
      ),
    );
    Widget list(String title, List<String> items, {Color? color}) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Txt.label.copyWith(color: color)),
          for (final i in items)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 7, right: 8),
                    child: Icon(Icons.circle, size: 6, color: color ?? Ui.inkSoft),
                  ),
                  Expanded(child: Text(i, style: Txt.body)),
                ],
              ),
            ),
        ],
      ),
    );
    return SurfaceCard(
      onTap: () => setState(() => _open = !_open),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: TagPill(icon: Icons.healing_outlined, label: r.name, tone: tone),
            trailing: r.level.short,
            trailingColor: tone.fg,
          ),
          const SizedBox(height: 10),
          Text(r.problem, style: Txt.label),
          if ([r.ageText, if (!r.pregnancyOk) 'No en embarazo ni lactancia'].nonNulls.join(' · ') case final who
              when who.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(who, style: Txt.bodySoft.copyWith(fontSize: 12, color: Tone.amber.fg)),
            ),
          const SizedBox(height: 6),
          Text(r.how, style: Txt.body),
          field('Dosis', r.dose ?? 'La fuente no da una dosis.'),
          if (_open) ...[
            if (r.sourceDose case final d?)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Original: «$d»', style: Txt.bodySoft.copyWith(fontSize: 12)),
              ),
            if (r.maxDuration case final d?) field('Duración máxima', d),
            list('No usar', r.dontUse, color: Tone.red.fg),
            if (r.interactions.isNotEmpty) list('Interacciones', r.interactions, color: Tone.amber.fg),
            if (r.pregnancy case final p?) field('Embarazo y lactancia', p),
            if (r.children case final c?) field('Niños', c),
            field('Cuándo no basta', r.notEnough, color: Tone.red.fg),
            const SizedBox(height: 10),
            Text(r.level.text, style: Txt.bodySoft.copyWith(fontSize: 12)),
            for (final s in r.sources) ...[
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.menu_book_rounded, size: 14, color: Ui.inkSoft),
                  const SizedBox(width: 6),
                  Expanded(child: Text(s.work, style: Txt.bodySoft.copyWith(fontSize: 12))),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Text(
              r.reviewedBy == null ? 'Pendiente de revisión por un sanitario.' : 'Revisada por ${r.reviewedBy}.',
              style: Txt.bodySoft.copyWith(fontSize: 12, fontStyle: FontStyle.italic),
            ),
          ] else
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                'Toca para ver cuándo no usarlo, cuándo no basta y la fuente.',
                style: Txt.bodySoft.copyWith(fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}
