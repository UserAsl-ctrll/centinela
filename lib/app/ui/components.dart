import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Tarjeta base: blanca, muy redondeada, sombra suave.
class SurfaceCard extends StatelessWidget {
  const SurfaceCard({super.key, required this.child, this.padding = const EdgeInsets.all(Ui.pad), this.onTap});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      // Plana: sin sombra, el fondo gris ya separa la tarjeta.
      decoration: BoxDecoration(
        color: Ui.card,
        borderRadius: const BorderRadius.all(Radius.circular(Ui.rCard)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: const BorderRadius.all(Radius.circular(Ui.rCard)),
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Cabecera de tarjeta: nombre corto en gris, sin mayúsculas ("Batería", "Luz").
/// El icono va en gris; solo se colorea en rojo, cuando pide atención: así el color
/// significa algo en vez de decorar. Para un dato a la derecha, usar [CardHeader].
class TagPill extends StatelessWidget {
  const TagPill({super.key, required this.icon, required this.label, required this.tone});
  final IconData icon;
  final String label;
  final Tone tone;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: tone == Tone.red ? tone.fg : Ui.inkFaint),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Txt.caption.copyWith(color: Ui.inkSoft),
          ),
        ),
      ],
    );
  }
}

/// Cabecera de tarjeta completa: [tag] a la izquierda y un dato breve a la
/// derecha, en gris salvo que se le dé color ("España", "Puesta 16:53").
class CardHeader extends StatelessWidget {
  const CardHeader({super.key, required this.tag, this.trailing, this.trailingColor});
  final TagPill tag;
  final String? trailing;
  final Color? trailingColor;

  @override
  Widget build(BuildContext context) {
    // La etiqueta, como mucho al 60 %; el dato ocupa el resto, pegado a la derecha.
    // (Con Flexible + Expanded, el hueco que no usa la etiqueta quedaba sin repartir.)
    return LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxWidth * 0.6),
            child: tag,
          ),
          if (trailing != null) ...[
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                trailing!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: Txt.caption.copyWith(color: trailingColor ?? Ui.inkFaint),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Valor dentro de una frase: "Te queda (🔋 73 %) de batería".
/// Úsalo como `WidgetSpan(child: InlineValue(...))`.
class InlineValue extends StatelessWidget {
  const InlineValue({super.key, required this.icon, required this.text, this.tone});
  final IconData icon;
  final String text;

  /// Null = neutro. Con tono, el icono lleva el color (el texto nunca).
  final Tone? tone;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 2),
      padding: const EdgeInsets.fromLTRB(6, 2, 9, 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: Ui.line, width: 1.2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: tone?.fg ?? Ui.ink),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Txt.prose.copyWith(height: 1.3, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

/// Cifra protagonista con unidad pequeña: "73 %".
class BigNumber extends StatelessWidget {
  const BigNumber({super.key, required this.value, this.unit});
  final String value;
  final String? unit;

  @override
  Widget build(BuildContext context) {
    // Se encoge si no cabe (p. ej. "100 %" en una tarjeta estrecha).
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(value, style: Txt.display),
          if (unit != null)
            Padding(
              padding: const EdgeInsets.only(left: 6, bottom: 6),
              child: Text(
                unit!,
                style: Txt.title.copyWith(color: Ui.inkFaint, fontWeight: FontWeight.w400),
              ),
            ),
        ],
      ),
    );
  }
}

/// Barra de progreso gruesa con pista del mismo tono.
class ToneBar extends StatelessWidget {
  const ToneBar({super.key, required this.value, required this.tone, this.height = 14});
  final double value;
  final Tone tone;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: tone.bg),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: value.clamp(0, 1).toDouble(),
              child: DecoratedBox(
                decoration: BoxDecoration(color: tone.fg, borderRadius: BorderRadius.circular(99)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Fila compacta "etiqueta · barra · valor"; la destacada va en color.
class MiniBarRow extends StatelessWidget {
  const MiniBarRow({
    super.key,
    required this.label,
    required this.value,
    required this.trailing,
    required this.tone,
    this.highlighted = false,
  });
  final String label;
  final double value;
  final String trailing;
  final Tone tone;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final strong = Txt.label.copyWith(fontSize: 11, fontWeight: FontWeight.w700);
    final soft = Txt.label.copyWith(fontSize: 11, color: Ui.inkSoft);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(width: 22, child: Text(label, style: highlighted ? strong : soft)),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: SizedBox(
                height: 6,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: highlighted ? tone.bg : Ui.track),
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: value.clamp(0.04, 1).toDouble(),
                      child: ColoredBox(color: highlighted ? tone.fg : Ui.outline),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(
            width: 44,
            child: Text(trailing, textAlign: TextAlign.right, style: highlighted ? strong : soft),
          ),
        ],
      ),
    );
  }
}

/// Anillo de puntuación 0–10 abierto por abajo, con la cifra dentro.
class ScoreRing extends StatelessWidget {
  const ScoreRing({super.key, required this.score, required this.tone, required this.icon, this.size = 92});
  final double score;
  final Tone tone;
  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _RingPainter(score / 10, tone),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              fmt1(score),
              style: Txt.title.copyWith(color: tone.fg, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 2),
            Icon(icon, size: 16, color: tone.fg),
          ],
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.value, this.tone);
  final double value;
  final Tone tone;

  static const _start = pi * 0.75; // abre 90° por abajo
  static const _sweep = pi * 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 10.0;
    final rect = Offset.zero & size;
    final arc = rect.deflate(stroke / 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(arc, _start, _sweep, false, base..color = tone.bg);
    canvas.drawArc(arc, _start, _sweep * value.clamp(0.02, 1), false, base..color = tone.fg);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value || old.tone != tone;
}

/// Barras de una sola serie; la última (el "ahora") va en color.
/// Valores null = sin datos en ese tramo (hueco).
class MiniBarChart extends StatelessWidget {
  const MiniBarChart({super.key, required this.values, required this.tone, this.height = 56});
  final List<double?> values;
  final Tone tone;
  final double height;

  @override
  Widget build(BuildContext context) {
    final present = values.whereType<double>();
    if (present.isEmpty) return SizedBox(height: height);
    final lo = present.reduce(min);
    final hi = present.reduce(max);
    // Suelo bajo el mínimo: así una variación pequeña (1 hPa) se ve.
    final span = max(hi - lo, 1.0);
    double frac(double v) => 0.25 + 0.75 * (v - lo) / span;

    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < values.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: values[i] == null
                  ? const SizedBox()
                  : FractionallySizedBox(
                      heightFactor: frac(values[i]!),
                      alignment: Alignment.bottomCenter,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: i == values.length - 1 ? tone.fg : Ui.outline,
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                        ),
                      ),
                    ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Texto pequeño en gris para rotular bloques (sin mayúsculas: se lee mejor).
class Caption extends StatelessWidget {
  const Caption(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Text(text, style: Txt.caption);
}

/// Cuadrado de icono sólido (nodos de módulos, filas).
class IconSquare extends StatelessWidget {
  const IconSquare({super.key, required this.icon, required this.color, required this.iconColor, this.size = 36});
  final IconData icon;
  final Color color;
  final Color iconColor;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(size * 0.3)),
      child: Icon(icon, size: size * 0.55, color: iconColor),
    );
  }
}

/// Píldora pequeña con icono, opcionalmente pulsable (sugerencias, estados).
class SoftChip extends StatelessWidget {
  const SoftChip({super.key, required this.icon, required this.label, this.onTap, this.iconColor});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Ui.track,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: iconColor ?? Ui.inkSoft),
              const SizedBox(width: 6),
              Flexible(child: Text(label, style: Txt.label.copyWith(fontSize: 12), overflow: TextOverflow.ellipsis)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Campo de texto tipo "prompt": píldora blanca con botón negro redondo.
class PromptBar extends StatelessWidget {
  const PromptBar({
    super.key,
    required this.controller,
    required this.hint,
    required this.onSend,
    this.leading = Icons.chat_bubble_outline,
    this.maxLength,
    this.focusNode,
  });
  final TextEditingController controller;
  final String hint;
  final VoidCallback onSend;
  final IconData leading;
  final int? maxLength;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
      decoration: BoxDecoration(
        color: Ui.card,
        borderRadius: BorderRadius.circular(99),
        boxShadow: Ui.shadowOf(0.1, 20, 6),
      ),
      child: Row(
        children: [
          Icon(leading, size: 18, color: Ui.inkSoft),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              maxLength: maxLength,
              style: Txt.body,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => onSend(),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: Txt.body.copyWith(color: Ui.inkFaint),
                counterText: '',
                isDense: true,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Enviar',
            onPressed: onSend,
            style: IconButton.styleFrom(backgroundColor: Ui.ink, foregroundColor: Ui.onInk),
            icon: const Icon(Icons.arrow_upward_rounded, size: 20),
          ),
        ],
      ),
    );
  }
}

/// Avatar con iniciales.
class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar({super.key, required this.name, this.size = 40});
  final String name;
  final double size;

  static String initials(String name) {
    final parts = name.trim().split(RegExp(r'[\s\-_]+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    final first = parts.first.characters.first;
    final second = parts.length > 1 ? parts[1].characters.first : '';
    return (first + second).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: Ui.ink, shape: BoxShape.circle),
      child: Text(
        initials(name),
        style: Txt.label.copyWith(color: Ui.onInk, fontSize: size * 0.32),
      ),
    );
  }
}

/// Botón redondo con borde (ajustes, acciones de cabecera).
class RoundOutlineButton extends StatelessWidget {
  const RoundOutlineButton({super.key, required this.icon, required this.tooltip, required this.onPressed});
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: Ui.card,
        side: BorderSide(color: Ui.line),
        foregroundColor: Ui.ink,
      ),
      icon: Icon(icon, size: 20),
    );
  }
}

/// Fondo punteado tipo lienzo.
class DottedBackground extends StatelessWidget {
  const DottedBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _DotsPainter(Ui.outline), child: child);
}

class _DotsPainter extends CustomPainter {
  _DotsPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    const step = 18.0;
    for (var y = step / 2; y < size.height; y += step) {
      for (var x = step / 2; x < size.width; x += step) {
        canvas.drawCircle(Offset(x, y), 0.9, p);
      }
    }
  }

  @override
  bool shouldRepaint(_DotsPainter old) => old.color != color;
}

/// Barra de navegación flotante: píldora oscura, el activo en un círculo claro.
class FloatingNavBar extends StatelessWidget {
  const FloatingNavBar({super.key, required this.items, required this.index, required this.onSelect});
  final List<({IconData icon, String label})> items;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: Ui.palette.navBar,
        borderRadius: BorderRadius.circular(99),
        boxShadow: Ui.shadowOf(0.12, 24, 8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < items.length; i++)
            Tooltip(
              message: items[i].label,
              child: Semantics(
                selected: i == index,
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelect(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOut,
                    width: 48,
                    height: 44,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      color: i == index ? Ui.palette.navActive : Colors.transparent,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Icon(
                      items[i].icon,
                      size: 21,
                      color: i == index ? Ui.palette.navOnActive : Ui.palette.navIcon,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Acceso a otra pantalla en media anchura: icono, nombre y una línea de lo que hay.
/// Dos, lado a lado, ocupan lo que antes ocupaba una tarjeta de entrada.
class EntryTile extends StatelessWidget {
  const EntryTile({
    super.key,
    required this.icon,
    required this.title,
    required this.detail,
    required this.onTap,
    this.tone = Tone.blue,
  });
  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback onTap;
  final Tone tone;

  @override
  Widget build(BuildContext context) => SurfaceCard(
    padding: const EdgeInsets.all(16),
    onTap: onTap,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconSquare(icon: icon, color: tone.bg, iconColor: tone.fg, size: 34),
            const Spacer(),
            Icon(Icons.chevron_right_rounded, color: Ui.inkFaint),
          ],
        ),
        const SizedBox(height: 14),
        Text(title, style: Txt.label.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(detail, style: Txt.bodySoft.copyWith(fontSize: 12), maxLines: 3, overflow: TextOverflow.ellipsis),
      ],
    ),
  );
}

/// Barra inferior: la pestaña abierta es una píldora con su nombre; las demás,
/// iconos. Cinco huecos caben de sobra en un móvil de 360 dp.
class HomeNavBar extends StatelessWidget {
  const HomeNavBar({super.key, required this.items, required this.index, required this.onSelect});

  final List<({IconData icon, String label})> items;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: Ui.palette.navBar,
        borderRadius: BorderRadius.circular(99),
        boxShadow: Ui.shadowOf(0.12, 24, 8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < items.length; i++)
            Tooltip(
              message: items[i].label,
              child: Semantics(
                selected: i == index,
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelect(i),
                  child: AnimatedContainer(
                    // Flutter no anima de ancho libre (píldora con texto) a ancho fijo.
                    key: ValueKey(i == index),
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOut,
                    width: i == index ? null : 48,
                    height: 44,
                    padding: i == index ? const EdgeInsets.symmetric(horizontal: 16) : null,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: i == index ? Ui.palette.navActive : Colors.transparent,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: i == index
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(items[i].icon, size: 20, color: Ui.palette.navOnActive),
                              const SizedBox(width: 7),
                              Text(
                                items[i].label,
                                style: Txt.label.copyWith(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: Ui.palette.navOnActive,
                                ),
                              ),
                            ],
                          )
                        : Icon(items[i].icon, size: 21, color: Ui.palette.navIcon),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Selector de dos o más opciones en píldora (Patrulla / Ahorro).
class PillToggle<T> extends StatelessWidget {
  const PillToggle({super.key, required this.options, required this.value, required this.onChanged});
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: Ui.card, borderRadius: BorderRadius.circular(99)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (v, label) in options)
            GestureDetector(
              onTap: () => onChanged(v),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: BoxDecoration(
                  color: v == value ? Ui.palette.navActive : Colors.transparent,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  label,
                  style: Txt.label.copyWith(fontSize: 13, color: v == value ? Ui.palette.navOnActive : Ui.ink),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
