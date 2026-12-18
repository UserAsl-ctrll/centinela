import 'package:material_ui/material_ui.dart';

import '../../core/plants.dart';
import '../../core/remedies.dart';
import '../../core/safety.dart';
import '../library/library.dart';
import '../library/plant_photos.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'plant_photo.dart';
import 'remedy_card.dart';
import 'safety_cards.dart';
import 'saber_screen.dart';

/// Ficha de una planta. Primero el peligro (si lo hay), luego cómo reconocerla y qué
/// se come. La medicina y los otros usos, plegados: son largos y son saber popular.
class PlantScreen extends StatelessWidget {
  const PlantScreen({
    super.key,
    required this.plant,
    this.dial,
    this.photos,
    this.catalog,
    this.safety,
    this.remedies,
  });
  final Plant plant;
  final void Function(String number)? dial;

  /// Fotos del libro descargado (null en algunos tests: sin fotos).
  final PlantPhotos? photos;

  /// Para tests; si no, el catálogo de la biblioteca (para descargar las fotos).
  final Future<List<CatalogBook>>? catalog;

  /// Reglas de seguridad de Saber: aviso fijo si está en la lista negra y sus confusiones peligrosas.
  final Safety? safety;

  /// Fichas de remedios con evidencia que salen de esta planta.
  final Remedies? remedies;

  @override
  Widget build(BuildContext context) {
    final p = plant;
    final (icon, tone) = plantLook(p);
    final names = {...p.names.skip(1), ...p.otherNames}.where((n) => n != p.name).take(12).join(', ');
    return Scaffold(
      backgroundColor: Ui.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Row(
              children: [
                RoundOutlineButton(
                  icon: Icons.arrow_back_rounded,
                  tooltip: 'Volver',
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                const Spacer(),
                IconSquare(icon: icon, color: tone.bg, iconColor: tone.fg, size: 40),
              ],
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.name[0].toUpperCase() + p.name.substring(1), style: Txt.headline),
                  const SizedBox(height: 4),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: p.scientific,
                          style: const TextStyle(fontStyle: FontStyle.italic),
                        ),
                        if (p.family.isNotEmpty) TextSpan(text: ' · ${p.family}'),
                      ],
                    ),
                    style: Txt.bodySoft,
                  ),
                  if (names.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text('También: $names', style: Txt.bodySoft.copyWith(fontSize: 13)),
                  ],
                  const SizedBox(height: 12),
                  PlantBadges(plant: p),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (photos case final photos?) PlantPhotoCard(photos: photos, plant: p, catalog: catalog),
            if (safety?.bannedFor(p.scientific) case final b?) ...[
              BannedCard(plant: b),
              const SizedBox(height: Ui.gap),
            ],
            if (p.toxic) ...[_DangerCard(plant: p), const SizedBox(height: Ui.gap)],
            for (final r in remedies?.forPlant(p.scientific) ?? const <Remedy>[]) ...[
              RemedyCard(remedy: r),
              const SizedBox(height: Ui.gap),
            ],
            for (final c in safety?.confusionsFor(p.scientific) ?? const <Confusion>[]) ...[
              ConfusionCard(confusion: c),
              const SizedBox(height: Ui.gap),
            ],
            if (p.description != null)
              _TextCard(icon: Icons.visibility_outlined, title: 'Cómo reconocerla', text: p.description!),
            if (p.habitat != null) _TextCard(icon: Icons.place_outlined, title: 'Dónde y cuándo', text: p.habitat!),
            if (p.general != null)
              _TextCard(icon: Icons.menu_book_outlined, title: 'Lo que se sabe de ella', text: p.general!),
            if (p.food.isNotEmpty)
              _PartsCard(icon: Icons.restaurant_rounded, tone: Tone.green, title: 'Se come', parts: p.food),
            if (p.poison.isNotEmpty)
              _PartsCard(
                icon: Icons.warning_amber_rounded,
                tone: Tone.amber,
                title: 'Tóxica y nociva',
                parts: p.poison,
              ),
            if (p.medicine.isNotEmpty)
              _PartsCard(
                icon: Icons.healing_outlined,
                tone: Tone.blue,
                title: 'Medicina popular',
                note: p.danger == 2 || safety?.bannedFor(p.scientific) != null
                    ? 'Es muy tóxica: no la uses. Esto es lo que la gente contaba, no un tratamiento.'
                    : 'Remedios que la gente ha usado y contado; no son tratamientos comprobados. '
                          'Una planta medicinal también puede ser tóxica.',
                parts: p.medicine,
                folded: true,
              ),
            if (p.uses.isNotEmpty)
              _PartsCard(
                icon: Icons.handyman_outlined,
                tone: Tone.neutral,
                title: 'Otros usos: fibras, útiles, fuego',
                parts: p.uses,
                folded: true,
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
              child: SelectableText(
                [
                  'Fuente: ${p.source.work}${p.source.page > 0 ? ', página ${p.source.page}' : ''}.'
                      '${p.source.authors.isEmpty ? '' : ' Autores: ${p.source.authors}.'}',
                  if (p.links.isNotEmpty) 'Para comprobarlo: ${p.links.join(' · ')}',
                ].join('\n'),
                style: Txt.bodySoft.copyWith(fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DangerCard extends StatelessWidget {
  const _DangerCard({required this.plant});
  final Plant plant;

  @override
  Widget build(BuildContext context) {
    final deadly = plant.danger == 2;
    final tone = deadly ? Tone.red : Tone.amber;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: TagPill(
              icon: deadly ? Icons.dangerous_outlined : Icons.warning_amber_rounded,
              label: deadly ? 'Muy tóxica' : 'Tóxica',
              tone: tone,
            ),
            trailing: 'Según la ficha',
            trailingColor: tone.fg,
          ),
          if (plant.warning?.isNotEmpty ?? false) ...[
            const SizedBox(height: 12),
            Text('«${plant.warning}»', style: Txt.prose),
          ],
          for (final c in plant.confusions) ...[
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.compare_arrows_rounded, size: 18, color: tone.fg),
                const SizedBox(width: 8),
                Expanded(child: Text(c, style: Txt.body)),
              ],
            ),
          ],
          if (plant.edible) ...[
            const SizedBox(height: 10),
            Text('Tiene partes que se comen: lee bien cuáles y cómo se preparan.', style: Txt.bodySoft),
          ],
        ],
      ),
    );
  }
}

class _TextCard extends StatelessWidget {
  const _TextCard({required this.icon, required this.title, required this.text});
  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Ui.gap),
      child: SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TagPill(icon: icon, label: title, tone: Tone.neutral),
            const SizedBox(height: 10),
            Text(text, style: Txt.body),
          ],
        ),
      ),
    );
  }
}

/// Apartado con subapartados ("Verduras y hortalizas", "Sistema digestivo"…), plegable.
class _PartsCard extends StatefulWidget {
  const _PartsCard({
    required this.icon,
    required this.tone,
    required this.title,
    required this.parts,
    this.note,
    this.folded = false,
  });
  final IconData icon;
  final Tone tone;
  final String title;
  final String? note;
  final List<PlantPart> parts;
  final bool folded;

  @override
  State<_PartsCard> createState() => _PartsCardState();
}

class _PartsCardState extends State<_PartsCard> {
  late bool _open = !widget.folded;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Ui.gap),
      child: SurfaceCard(
        onTap: () => setState(() => _open = !_open),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: TagPill(icon: widget.icon, label: widget.title, tone: widget.tone),
                ),
                Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: Ui.inkSoft),
              ],
            ),
            if (widget.note != null) ...[
              const SizedBox(height: 8),
              Text(widget.note!, style: Txt.bodySoft.copyWith(fontSize: 13)),
            ],
            if (_open)
              for (final part in widget.parts) ...[
                const SizedBox(height: 12),
                if (part.title.isNotEmpty)
                  Text(_tidy(part.title), style: Txt.label.copyWith(fontWeight: FontWeight.w600)),
                if (part.title.isNotEmpty) const SizedBox(height: 4),
                Text(part.text, style: Txt.body),
              ]
            else ...[
              const SizedBox(height: 8),
              Text(
                widget.parts.map((p) => _tidy(p.title)).where((t) => t.isNotEmpty).toSet().join(' · '),
                style: Txt.bodySoft.copyWith(fontSize: 13),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// "Comestibles-Verduras y hortalizas" → "Verduras y hortalizas".
String _tidy(String t) => t.replaceFirst(RegExp(r'^Comestibles[-/]'), '');
