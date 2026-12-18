import 'package:material_ui/material_ui.dart';

import '../../core/plants.dart';
import '../../core/remedies.dart';
import '../../core/safety.dart';
import '../library/library.dart';
import '../library/plant_photos.dart';
import '../ui/components.dart';
import '../ui/specimen.dart';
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
    final banned = safety?.bannedFor(p.scientific);
    final fichas = remedies?.forPlant(p.scientific) ?? const <Remedy>[];
    final deadly = p.danger == 2;
    var n = 0;
    return Scaffold(
      backgroundColor: Ui.sheet,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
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
            const SizedBox(height: 28),
            SpecimenHeader(
              left: p.family.isEmpty ? p.group : p.family,
              right: p.source.page > 0 ? 'Pág. ${p.source.page}' : null,
            ),
            const SizedBox(height: 18),
            SpecimenTitle(
              primary: p.name[0].toUpperCase() + p.name.substring(1),
              secondary: _binomial(p.scientific),
              italicSecondary: true,
            ),
            const SizedBox(height: 14),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: p.scientific, style: const TextStyle(fontStyle: FontStyle.italic)),
                  TextSpan(text: '${p.scientific.endsWith('.') ? '' : '.'}${names.isEmpty ? '' : ' También la llaman $names.'}'),
                ],
              ),
              style: sheetText,
            ),
            const SizedBox(height: 22),
            if (photos case final photos?) PlantPhotoCard(photos: photos, plant: p, catalog: catalog),
            const SizedBox(height: 6),
            FigureRow(
              figures: [
                (
                  value: deadly ? 'Muy' : (p.toxic ? 'Sí' : 'No'),
                  caption: 'tóxica, según la ficha',
                  color: deadly ? Tone.red.fg : (p.toxic ? Tone.amber.fg : null),
                ),
                (value: p.edible ? 'Sí' : 'No', caption: 'tiene partes que se comen', color: null),
                (
                  value: '${banned != null ? 0 : fichas.length}',
                  caption: 'fichas de remedio con pruebas',
                  color: null,
                ),
              ],
            ),
            const SizedBox(height: 24),
            if (banned case final b?) ...[
              BannedCard(plant: b),
              const SizedBox(height: Ui.gap),
            ],
            if (p.toxic) ...[_DangerCard(plant: p), const SizedBox(height: Ui.gap)],
            for (final (i, r) in fichas.indexed) ...[
              RemedyCard(remedy: r, index: i + 1),
              const SizedBox(height: Ui.gap),
            ],
            for (final c in safety?.confusionsFor(p.scientific) ?? const <Confusion>[]) ...[
              ConfusionCard(confusion: c),
              const SizedBox(height: Ui.gap),
            ],
            if (p.description case final d?)
              SpecimenSection(
                index: ++n,
                label: 'Reconocerla',
                title: 'Cómo es',
                child: Text(d, style: sheetText),
              ),
            if (p.habitat case final h?)
              SpecimenSection(
                index: ++n,
                label: 'Dónde y cuándo',
                title: 'Dónde vive y cuándo florece',
                child: Text(h, style: sheetText),
              ),
            if (p.general case final g?)
              SpecimenSection(
                index: ++n,
                label: 'Lo que se sabe',
                title: 'Lo que cuenta la gente',
                child: Text(g, style: sheetText),
              ),
            if (p.food.isNotEmpty)
              SpecimenSection(
                index: ++n,
                label: 'Se come',
                labelColor: Tone.green.fg,
                title: 'Qué se come y cómo',
                child: _Parts(parts: p.food),
              ),
            if (p.poison.isNotEmpty)
              SpecimenSection(
                index: ++n,
                label: 'Tóxica y nociva',
                labelColor: Tone.amber.fg,
                title: 'Qué hace daño',
                child: _Parts(parts: p.poison),
              ),
            if (p.medicine.isNotEmpty)
              SpecimenSection(
                index: ++n,
                label: 'Medicina popular',
                title: 'Lo que se usaba para curar',
                note: deadly || banned != null
                    ? 'Es muy tóxica: no la uses. Esto es lo que la gente contaba, no un tratamiento.'
                    : 'Remedios que la gente ha usado y contado; no son tratamientos comprobados. '
                          'Una planta medicinal también puede ser tóxica.',
                folded: true,
                summary: _summary(p.medicine),
                child: _Parts(parts: p.medicine),
              ),
            if (p.uses.isNotEmpty)
              SpecimenSection(
                index: ++n,
                label: 'Otros usos',
                title: 'Fibras, útiles y fuego',
                folded: true,
                summary: _summary(p.uses),
                child: _Parts(parts: p.uses),
              ),
            Container(
              margin: const EdgeInsets.only(top: 26),
              padding: const EdgeInsets.only(top: 14),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: Ui.sheetRule))),
              child: SelectableText(
                [
                  'Fuente: ${p.source.work}${p.source.page > 0 ? ', página ${p.source.page}' : ''}.'
                      '${p.source.authors.isEmpty ? '' : ' Autores: ${p.source.authors}.'}',
                  if (p.links.isNotEmpty) 'Para comprobarlo: ${p.links.join(' · ')}',
                ].join('\n'),
                style: Txt.mono.copyWith(fontSize: 10.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Conium maculatum L." → "Conium maculatum"; conserva "subsp." y "var.".
String _binomial(String scientific) {
  final w = scientific.split(' ');
  final n = w.length > 3 && (w[2] == 'subsp.' || w[2] == 'var.') ? 4 : 2;
  return w.take(n).join(' ');
}

String _summary(List<PlantPart> parts) =>
    parts.map((p) => _tidy(p.title)).where((t) => t.isNotEmpty).toSet().join(', ');

/// Subapartados ("Verduras y hortalizas", "Sistema digestivo"…) de un apartado.
class _Parts extends StatelessWidget {
  const _Parts({required this.parts});
  final List<PlantPart> parts;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, part) in parts.indexed) ...[
          if (i > 0) const SizedBox(height: 14),
          if (part.title.isNotEmpty) ...[
            Text(_tidy(part.title), style: Txt.label.copyWith(fontWeight: FontWeight.w600, fontSize: 14)),
            const SizedBox(height: 4),
          ],
          Text(part.text, style: sheetText),
        ],
      ],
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

/// "Comestibles-Verduras y hortalizas" → "Verduras y hortalizas".
String _tidy(String t) => t.replaceFirst(RegExp(r'^Comestibles[-/]'), '');
