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
                  value: deadly
                      ? 'Muy'
                      : p.toxic
                      ? 'Sí'
                      : p.fromWiki
                      ? '¿?'
                      : 'No',
                  caption: 'tóxica, según la ficha',
                  color: deadly ? Tone.red.fg : (p.toxic ? Tone.amber.fg : null),
                ),
                if (!p.fromWiki) (value: p.edible ? 'Sí' : 'No', caption: 'tiene partes que se comen', color: null),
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
            if (p.fromWiki) ...[
              Text(
                'Ficha para reconocerla, no para comerla. ${p.toxic ? '' : 'Que no diga que es tóxica no quiere decir que no lo sea.'}',
                style: sheetText,
              ),
              const SizedBox(height: 24),
            ],
            for (final (i, r) in fichas.indexed) ...[
              RemedyCard(remedy: r, index: i + 1),
              const SizedBox(height: Ui.gap),
            ],
            for (final c in safety?.confusionsFor(p.scientific) ?? const <Confusion>[]) ...[
              ConfusionCard(confusion: c),
              const SizedBox(height: Ui.gap),
            ],
            if (p.recognize.isNotEmpty)
              SpecimenSection(
                index: ++n,
                label: 'Reconocerla',
                title: 'Cómo reconocerla',
                note: 'Comprueba todos los rasgos, no solo uno. Si dudas, no la comas.',
                child: TraitList(traits: p.recognize),
              ),
            if (p.description case final d?)
              SpecimenSection(
                index: ++n,
                label: p.recognize.isEmpty ? 'Reconocerla' : 'Descripción',
                title: p.recognize.isEmpty ? 'Cómo es' : 'La descripción completa',
                folded: p.recognize.isNotEmpty,
                summary: 'Con las medidas exactas, tal como la da la ficha.',
                child: Text(d, style: sheetText),
              ),
            if (p.habitat case final h?)
              SpecimenSection(
                index: ++n,
                label: 'Dónde y cuándo',
                title: 'Dónde vive y cuándo florece',
                child: Text(h, style: sheetText),
              ),
            if (p.related.isNotEmpty)
              SpecimenSection(
                index: ++n,
                label: 'Parecidas',
                labelColor: p.related.any((r) => r.danger > 0) ? Tone.amber.fg : null,
                title: p.related.length == 1 ? 'Otra especie de la misma ficha' : 'Otras ${p.related.length} especies de la misma ficha',
                note: _relatedNote(p.related),
                folded: true,
                summary: p.related.map((r) => r.names.isEmpty ? _binomial(r.scientific) : r.names.first).join(', '),
                child: _Related(related: p.related),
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

String? _relatedNote(List<RelatedPlant> related) {
  final toxic = related.where((r) => r.danger > 0).length;
  if (toxic == 0) return null;
  return toxic == 1 ? 'Una es tóxica: mira cuál.' : '$toxic son tóxicas: mira cuáles.';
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

/// Especies parecidas: nombre, nombre científico, cómo es y, si es tóxica, el aviso de la ficha.
class _Related extends StatelessWidget {
  const _Related({required this.related});
  final List<RelatedPlant> related;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, r) in related.indexed) ...[
          if (i > 0) const SizedBox(height: 18),
          Text.rich(
            TextSpan(
              children: [
                if (r.names.isNotEmpty) TextSpan(text: '${r.names.take(3).join(', ')}  '),
                TextSpan(
                  text: _binomial(r.scientific),
                  style: const TextStyle(fontStyle: FontStyle.italic, fontWeight: FontWeight.w400),
                ),
              ],
            ),
            style: Txt.label.copyWith(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          if (r.danger > 0) ...[
            const SizedBox(height: 6),
            TagPill(
              icon: r.danger == 2 ? Icons.dangerous_outlined : Icons.warning_amber_rounded,
              label: r.danger == 2 ? 'Muy tóxica' : 'Tóxica',
              tone: r.danger == 2 ? Tone.red : Tone.amber,
            ),
            if (r.warning?.isNotEmpty ?? false) ...[const SizedBox(height: 6), Text('«${r.warning}»', style: Txt.bodySoft)],
          ],
          const SizedBox(height: 4),
          Text(r.description, style: sheetText),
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
