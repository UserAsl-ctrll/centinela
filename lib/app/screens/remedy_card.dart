import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/remedies.dart';
import '../ui/components.dart';
import '../ui/specimen.dart';
import '../ui/tokens.dart';

/// Las fichas de remedios (assets/saber/remedios.json), leídas una vez.
abstract final class RemedyAsset {
  static Future<Remedies>? _loading;

  static Future<Remedies> load() =>
      _loading ??= rootBundle.loadString('assets/saber/remedios.json').then(Remedies.parse);
}

/// Una ficha de remedio como lámina: qué es y para qué (titular a dos tonos),
/// la dosis en cifras grandes y, abierta, los apartados numerados: dosis
/// completa, cuándo no, cuándo no basta, qué dicen los estudios y la fuente.
class RemedyCard extends StatefulWidget {
  const RemedyCard({super.key, required this.remedy, this.open = false, this.index});
  final Remedy remedy;
  final bool open;

  /// Puesto en la respuesta o en la ficha de la planta: "(01)".
  final int? index;

  @override
  State<RemedyCard> createState() => _RemedyCardState();
}

class _RemedyCardState extends State<RemedyCard> {
  late var _open = widget.open;

  static final _ageNote = RegExp(r'\s*\((?:adultos|desde [^)]*|\d+ años o más)\)$', caseSensitive: false);

  static Tone _levelTone(Remedy r) => switch (r.level.id) {
    'A' || 'OMS' || 'EMA-WEU' => Tone.green,
    _ => Tone.blue,
  };

  static Tone _verdictTone(Verdict v) => switch (v) {
    Verdict.corroborated => Tone.green,
    Verdict.weak => Tone.amber,
    Verdict.contradicted => Tone.red,
    Verdict.none => Tone.neutral,
  };

  /// Tercera cifra: la edad mínima de la fuente.
  static SpecimenFigure? _ageFigure(Remedy r) => switch (r.minAge) {
    null => null,
    0 => (value: 'Todas', caption: 'las edades', color: null),
    >= 18 => (value: '18+', caption: 'años: solo adultos', color: null),
    1 => (value: '1+', caption: 'año, edad mínima', color: null),
    final a when a < 1 => (value: '${(a * 12).round()} m', caption: 'meses, edad mínima', color: null),
    final a => (value: '${a.round()}+', caption: 'años, edad mínima', color: null),
  };

  @override
  Widget build(BuildContext context) {
    final r = widget.remedy;
    final tone = _levelTone(r);
    // La edad ya va en su cifra: fuera el "(12 años o más)" del titular.
    final problem = r.problem.replaceFirst(_ageNote, '');
    final secondary = problem[0].toLowerCase() + problem.substring(1);
    final figures = <SpecimenFigure>[
      for (final f in r.figures) (value: f.value, caption: f.caption, color: null),
      ?_ageFigure(r),
    ];
    var n = 0;
    return SurfaceCard(
      onTap: () => setState(() => _open = !_open),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SpecimenHeader(
            left: widget.index == null ? 'Remedio' : '(${widget.index.toString().padLeft(2, '0')})',
            right: r.level.short,
            rightColor: tone.fg,
          ),
          const SizedBox(height: 14),
          SpecimenTitle(primary: r.name, secondary: '$secondary.', size: 25),
          if (!r.pregnancyOk) ...[
            const SizedBox(height: 10),
            Text('No en embarazo ni lactancia', style: Txt.mono.copyWith(color: Tone.amber.fg)),
          ],
          const SizedBox(height: 10),
          Text(r.how, style: sheetText),
          if (figures.isNotEmpty) ...[const SizedBox(height: 18), FigureRow(figures: figures)],
          if (r.evidence case final e?) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Icon(Icons.science_outlined, size: 15, color: _verdictTone(e.verdict).fg),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Estudios: ${e.verdict.text.toLowerCase()}',
                    style: Txt.label.copyWith(color: _verdictTone(e.verdict).fg),
                  ),
                ),
              ],
            ),
          ],
          if (_open) ...[
            SpecimenSection(
              index: ++n,
              label: 'Dosis',
              title: 'Cuánto y cada cuánto',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.dose ?? 'La fuente no da una dosis.', style: sheetText),
                  if (r.maxDuration case final d?) ...[
                    const SizedBox(height: 8),
                    Text('Duración: $d', style: sheetText),
                  ],
                  if (r.sourceDose case final d?) ...[
                    const SizedBox(height: 10),
                    Text('Texto original: «$d»', style: Txt.mono.copyWith(fontSize: 10.5)),
                  ],
                ],
              ),
            ),
            if (r.getting case final g?)
              SpecimenSection(
                index: ++n,
                label: 'Conseguirla',
                title: r.origin ?? 'Dónde',
                child: Text(g, style: sheetText),
              ),
            SpecimenSection(
              index: ++n,
              label: 'No usar',
              labelColor: Tone.red.fg,
              title: 'Cuándo no',
              child: _Bullets(items: r.dontUse, color: Tone.red.fg),
            ),
            if (r.interactions.isNotEmpty)
              SpecimenSection(
                index: ++n,
                label: 'Interacciones',
                labelColor: Tone.amber.fg,
                title: 'Con otras medicinas',
                child: _Bullets(items: r.interactions, color: Tone.amber.fg),
              ),
            if (r.pregnancy != null || r.children != null)
              SpecimenSection(
                index: ++n,
                label: 'Embarazo y niños',
                title: 'Quién puede tomarlo',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (r.pregnancy case final p?) Text('Embarazo y lactancia: $p', style: sheetText),
                    if (r.pregnancy != null && r.children != null) const SizedBox(height: 8),
                    if (r.children case final c?) Text('Niños: $c', style: sheetText),
                  ],
                ),
              ),
            SpecimenSection(
              index: ++n,
              label: 'Cuándo no basta',
              labelColor: Tone.red.fg,
              title: 'Busca ayuda si…',
              child: Text(r.notEnough, style: sheetText),
            ),
            if (r.evidence case final e?)
              SpecimenSection(
                index: ++n,
                label: 'Qué dicen los estudios',
                labelColor: _verdictTone(e.verdict).fg,
                title: e.verdict.text,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e.summary, style: sheetText),
                    for (final s in e.studies) ...[const SizedBox(height: 8), _Cite(text: s.work, url: s.url)],
                    const SizedBox(height: 8),
                    Text('Literatura revisada: ${e.checked}.', style: Txt.mono.copyWith(fontSize: 10.5)),
                  ],
                ),
              ),
            SpecimenSection(
              index: ++n,
              label: 'Fuente',
              title: r.level.text,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final s in r.sources) ...[_Cite(text: s.work, url: s.url), const SizedBox(height: 8)],
                  Text(
                    r.reviewedBy == null ? 'Pendiente de revisión por un sanitario.' : 'Revisada por ${r.reviewedBy}.',
                    style: Txt.bodySoft.copyWith(fontStyle: FontStyle.italic),
                  ),
                ],
              ),
            ),
          ] else ...[
            const SizedBox(height: 14),
            Text('Toca para ver la dosis completa, cuándo no usarlo y las fuentes.', style: Txt.bodySoft),
          ],
        ],
      ),
    );
  }
}

class _Bullets extends StatelessWidget {
  const _Bullets({required this.items, required this.color});
  final List<String> items;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final i in items)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 9, right: 10),
                  child: Container(width: 5, height: 5, color: color),
                ),
                Expanded(child: Text(i, style: sheetText)),
              ],
            ),
          ),
      ],
    );
  }
}

/// Cita con su enlace, seleccionable para copiarlo (sin conexión no se abre).
class _Cite extends StatelessWidget {
  const _Cite({required this.text, required this.url});
  final String text;
  final String url;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, style: Txt.bodySoft),
        SelectableText(url, style: Txt.mono.copyWith(fontSize: 10.5, color: Ui.sheetIndex)),
      ],
    );
  }
}
