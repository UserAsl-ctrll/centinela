import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Piezas de la "lámina de espécimen": cómo se presentan las fichas de plantas y
/// de remedios. Una cabecera en monoespaciada, un titular a dos tonos (qué es /
/// para qué), una fila de cifras que se lee de un vistazo y apartados numerados
/// separados por filetes. Sin tarjetas dentro de la lámina: el blanco queda para
/// los avisos, que así destacan.

/// Fila de arriba: "(01)" a la izquierda, "USO TRADICIONAL · EMA" a la derecha.
class SpecimenHeader extends StatelessWidget {
  const SpecimenHeader({super.key, required this.left, this.right, this.rightColor});
  final String left;
  final String? right;
  final Color? rightColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(left.toUpperCase(), style: Txt.mono),
        if (right case final r?) ...[
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              r.toUpperCase(),
              textAlign: TextAlign.right,
              style: Txt.mono.copyWith(color: rightColor),
            ),
          ),
        ],
      ],
    );
  }
}

/// Titular a dos tonos: [primary] en tinta, [secondary] en gris, seguidos.
class SpecimenTitle extends StatelessWidget {
  const SpecimenTitle({super.key, required this.primary, this.secondary, this.size, this.italicSecondary = false});
  final String primary;
  final String? secondary;
  final double? size;

  /// Para el nombre científico.
  final bool italicSecondary;

  @override
  Widget build(BuildContext context) {
    final style = size == null ? Txt.specimen : Txt.specimen.copyWith(fontSize: size, letterSpacing: -size! / 28);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: primary),
          if (secondary case final s?)
            TextSpan(
              text: '\n$s',
              style: TextStyle(
                color: Ui.sheetGrey,
                fontStyle: italicSecondary ? FontStyle.italic : null,
                fontWeight: italicSecondary ? FontWeight.w500 : null,
              ),
            ),
        ],
      ),
      style: style,
    );
  }
}

typedef SpecimenFigure = ({String value, String caption, Color? color});

/// Fila de hasta tres cifras grandes con su pie, separadas por filetes verticales.
class FigureRow extends StatelessWidget {
  const FigureRow({super.key, required this.figures});
  final List<SpecimenFigure> figures;

  @override
  Widget build(BuildContext context) {
    if (figures.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.only(top: 16),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: Ui.sheetRule)),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, f) in figures.indexed) ...[
              if (i > 0) VerticalDivider(width: 25, thickness: 1, color: Ui.sheetRule),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: 40,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.bottomLeft,
                        child: Text(f.value, style: Txt.figure.copyWith(color: f.color)),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(f.caption.toUpperCase(), style: Txt.mono.copyWith(fontSize: 10.5)),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Apartado numerado: filete, "01 RECONOCERLA" en azul, un título y el contenido.
/// Si [folded], el contenido se pliega y se ve [summary] hasta que se toca.
class SpecimenSection extends StatefulWidget {
  const SpecimenSection({
    super.key,
    required this.index,
    required this.label,
    this.title,
    this.note,
    this.summary,
    this.folded = false,
    this.labelColor,
    required this.child,
  });

  final int index;
  final String label;
  final String? title;

  /// Aviso corto bajo el título (siempre visible).
  final String? note;

  /// Lo que se ve plegado.
  final String? summary;
  final bool folded;
  final Color? labelColor;
  final Widget child;

  @override
  State<SpecimenSection> createState() => _SpecimenSectionState();
}

class _SpecimenSectionState extends State<SpecimenSection> {
  late bool _open = !widget.folded;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final head = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${w.index.toString().padLeft(2, '0')} ${w.label.toUpperCase()}',
                style: Txt.mono.copyWith(color: w.labelColor ?? Ui.sheetIndex),
              ),
            ),
            if (w.folded)
              Icon(
                _open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                size: 20,
                color: Ui.sheetGrey,
                semanticLabel: _open ? 'Plegar' : 'Desplegar',
              ),
          ],
        ),
        if (w.title case final t?) ...[const SizedBox(height: 10), Text(t, style: Txt.title.copyWith(fontSize: 20))],
        if (w.note case final n?) ...[const SizedBox(height: 6), Text(n, style: Txt.bodySoft)],
      ],
    );
    return Container(
      margin: const EdgeInsets.only(top: 22),
      padding: const EdgeInsets.only(top: 16),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: Ui.sheetRule)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (w.folded)
            InkWell(onTap: () => setState(() => _open = !_open), borderRadius: BorderRadius.circular(8), child: head)
          else
            head,
          const SizedBox(height: 8),
          if (_open) w.child else if (w.summary case final s?) Text(s, style: Txt.bodySoft),
        ],
      ),
    );
  }
}

/// Texto de lectura de la lámina: algo más grande y aireado que el cuerpo normal.
TextStyle get sheetText => Txt.body.copyWith(fontSize: 15, height: 1.5, color: Ui.ink.withValues(alpha: 0.82));

/// Rasgos en dos columnas: la etiqueta en monoespaciada ("CLAVE", "HOJAS") y el texto,
/// separados por filetes. El primero va destacado: es el que mejor la distingue.
class TraitList extends StatelessWidget {
  const TraitList({super.key, required this.traits});
  final List<({String title, String text})> traits;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, t) in traits.indexed)
          Container(
            padding: EdgeInsets.only(top: i == 0 ? 2 : 10, bottom: 10),
            decoration: i == 0
                ? null
                : BoxDecoration(
                    border: Border(top: BorderSide(color: Ui.sheetRule)),
                  ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 78,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(t.title.toUpperCase(), style: Txt.mono.copyWith(color: Ui.sheetIndex, fontSize: 11)),
                  ),
                ),
                Expanded(
                  child: Text(
                    t.text,
                    style: i == 0 ? sheetText.copyWith(color: Ui.ink, fontWeight: FontWeight.w600) : sheetText,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
