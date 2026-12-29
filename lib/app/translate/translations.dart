import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/event_bus.dart';
import '../../core/translate.dart';
import '../ui/tokens.dart';

/// Lo traducido, a mano de cualquier pantalla (también de las que se abren
/// encima). Se engancha al bus al arrancar la app.
abstract final class Translations {
  static final book = ValueNotifier<TranslationBook>(TranslationBook.empty);
  static StreamSubscription<TranslationBook>? _sub;

  /// El traductor del móvil, para lo que la persona pide traducir.
  static Translator? translator;

  static void attach(EventBus bus) {
    _sub?.cancel();
    _sub = bus.on<TranslationBook>().listen((b) => book.value = b);
  }

  /// El texto en español si está traducido (sin pista).
  static String es(String text) {
    final r = book.value.render(text);
    return r.translated ? r.text : text;
  }
}

/// Un texto que puede venir en otro idioma: se enseña en español con la
/// pista «Traducido del ruso · ver original»; un toque enseña el original.
class TrText extends StatefulWidget {
  const TrText(
    this.text, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
    this.prefix = '',
    this.suffix = '',
    this.hintSize = 10,
  }) : original = null,
       hint = null,
       doubtful = false;

  /// Un texto ya traducido por quien lo da (el briefing): [text] es el
  /// español y [original] lo que decía la fuente.
  const TrText.done(
    this.text, {
    super.key,
    required String this.original,
    required String this.hint,
    this.doubtful = false,
    this.style,
    this.maxLines,
    this.overflow,
    this.prefix = '',
    this.suffix = '',
    this.hintSize = 10,
  });

  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  /// Delante y detrás del texto, sin traducir («• », « — dominio»).
  final String prefix;
  final String suffix;
  final double hintSize;

  final String? original;
  final String? hint;
  final bool doubtful;

  @override
  State<TrText> createState() => _TrTextState();
}

class _TrTextState extends State<TrText> {
  bool _original = false;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<TranslationBook>(
    valueListenable: Translations.book,
    builder: (context, book, _) {
      final done = widget.original;
      final r = done != null
          ? (text: widget.text, original: done, hint: widget.hint ?? 'Traducido', doubtful: widget.doubtful, ok: true)
          : () {
              final x = book.render(widget.text);
              return (text: x.text, original: widget.text, hint: x.hint, doubtful: x.doubtful, ok: x.translated);
            }();
      if (!r.ok) {
        // En otro alfabeto y aún sin traducir: se dice, en vez de poner a la
        // persona a leer ruso. El original, a un toque.
        final script = Scripts.of(widget.text);
        if (!_original && done == null && script != Script.latin && script != Script.other) {
          final from = RegExp('[іїєґІЇЄҐ]').hasMatch(widget.text) ? 'uk' : Scripts.guess(script);
          return InkWell(
            onTap: () => setState(() => _original = true),
            child: Text(
              '${widget.prefix}Traduciendo${from == null ? '' : ' ${Langs.from(from)}'}… Toca para ver el original.${widget.suffix}',
              style: (widget.style ?? Txt.body).copyWith(color: Ui.inkSoft),
              maxLines: widget.maxLines,
              overflow: widget.overflow,
            ),
          );
        }
        return Text(
          '${widget.prefix}${widget.text}${widget.suffix}',
          style: widget.style,
          maxLines: widget.maxLines,
          overflow: widget.overflow,
        );
      }
      final hint = _original ? 'Original · ver traducido' : '${r.hint}${r.doubtful ? ' · dudosa' : ''} · ver original';
      final color = r.doubtful ? Tone.amber.fg : Ui.inkSoft;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${widget.prefix}${_original ? r.original : r.text}${widget.suffix}',
            style: widget.style,
            maxLines: _original ? null : widget.maxLines,
            overflow: _original ? null : widget.overflow,
          ),
          // Solo la pista cambia de idioma: el texto sigue abriendo la fuente
          // si quien lo enseña lo hace tocable.
          Semantics(
            button: true,
            label: _original ? 'Texto original. Toca para verlo traducido.' : '${r.hint}. Toca para ver el original.',
            excludeSemantics: true,
            child: InkWell(
              onTap: () => setState(() => _original = !_original),
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.translate_rounded, size: widget.hintSize + 2, color: color),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        hint,
                        style: Txt.caption.copyWith(fontSize: widget.hintSize, color: color),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}
