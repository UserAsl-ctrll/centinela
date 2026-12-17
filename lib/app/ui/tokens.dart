import 'package:material_ui/material_ui.dart';

/// Tokens del sistema visual. ÚNICO sitio con colores, radios y tipografía:
/// cambiar el aspecto de la app = cambiar este archivo.
abstract final class Ui {
  // Superficies y tinta.
  static const bg = Color(0xFFF3F2EF);
  static const card = Color(0xFFFFFFFF);
  static const line = Color(0xFFE9E7E3);
  static const ink = Color(0xFF111111);
  static const inkSoft = Color(0xFF6E6E6A);
  static const inkFaint = Color(0xFFA5A49F);
  static const track = Color(0xFFEDECE8);

  // Acentos sólidos (iconos de módulos, lienzo).
  static const lime = Color(0xFFE4F84A);
  static const magenta = Color(0xFFEE1FD0);
  static const cobalt = Color(0xFF2F6BF2);
  static const connector = Color(0xFFE5484D);

  // Radios y espacios.
  static const rCard = 28.0;
  static const rInner = 14.0;
  static const pad = 20.0;
  static const gap = 12.0;

  /// Hueco inferior para que el contenido no quede bajo la barra flotante.
  static const navClearance = 104.0;

  static const font = 'Inter';

  static const shadow = [BoxShadow(color: Color(0x0F000000), blurRadius: 24, offset: Offset(0, 8))];
}

/// Tonos de etiqueta: color de texto/icono + fondo suave.
enum Tone {
  violet(Color(0xFF6B5BD6), Color(0xFFEEEBFC)),
  blue(Color(0xFF1E9BF0), Color(0xFFE3F2FD)),
  red(Color(0xFFE5484D), Color(0xFFFDECEC)),
  green(Color(0xFF22A851), Color(0xFFE4F6EA)),
  amber(Color(0xFFD98A0B), Color(0xFFFEF2DE)),
  neutral(Color(0xFF6E6E6A), Color(0xFFF0EFEC));

  const Tone(this.fg, this.bg);
  final Color fg;
  final Color bg;
}

/// Estilos de texto con nombre propio (no los de Material, que confunden).
abstract final class Txt {
  static const display = TextStyle(
    fontFamily: Ui.font,
    fontSize: 64,
    height: 1,
    fontWeight: FontWeight.w500,
    letterSpacing: -2.5,
    color: Ui.ink,
  );
  static const headline = TextStyle(
    fontFamily: Ui.font,
    fontSize: 30,
    height: 1.15,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.9,
    color: Ui.ink,
  );
  static const title = TextStyle(
    fontFamily: Ui.font,
    fontSize: 22,
    height: 1.2,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.5,
    color: Ui.ink,
  );
  static const prose = TextStyle(
    fontFamily: Ui.font,
    fontSize: 17,
    height: 1.75,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.2,
    color: Ui.ink,
  );
  static const body = TextStyle(
    fontFamily: Ui.font,
    fontSize: 14,
    height: 1.4,
    fontWeight: FontWeight.w400,
    color: Ui.ink,
  );
  static const bodySoft = TextStyle(
    fontFamily: Ui.font,
    fontSize: 13,
    height: 1.4,
    fontWeight: FontWeight.w400,
    color: Ui.inkSoft,
  );
  static const label = TextStyle(
    fontFamily: Ui.font,
    fontSize: 13,
    height: 1.2,
    fontWeight: FontWeight.w500,
    color: Ui.ink,
  );
  static const caption = TextStyle(
    fontFamily: Ui.font,
    fontSize: 11,
    height: 1.2,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.6,
    color: Ui.inkFaint,
  );
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Ui.ink,
    brightness: Brightness.light,
  ).copyWith(primary: Ui.ink, onPrimary: Colors.white, surface: Ui.card, error: Tone.red.fg);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: Ui.font,
    scaffoldBackgroundColor: Ui.bg,
    splashFactory: InkSparkle.splashFactory,
    dialogTheme: const DialogThemeData(
      backgroundColor: Ui.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(Ui.rCard))),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Ui.card,
      showDragHandle: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Ui.rCard))),
    ),
    inputDecorationTheme: const InputDecorationTheme(border: InputBorder.none),
  );
}

/// Formato español: coma decimal.
String fmt1(double v) => v.toStringAsFixed(1).replaceAll('.', ',');

String fmtDuration(int minutes) =>
    minutes >= 60 ? '${minutes ~/ 60} h ${(minutes % 60).toString().padLeft(2, '0')} min' : '$minutes min';

String fmtClock(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// "418 KB", "1,8 MB".
String fmtBytes(int b) => b < 1024 * 1024 ? '${(b / 1024).ceil()} KB' : '${fmt1(b / (1024 * 1024))} MB';
