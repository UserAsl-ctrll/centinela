import 'package:material_ui/material_ui.dart';

/// Tokens del sistema visual. ÚNICO sitio con colores, radios y tipografía:
/// cambiar el aspecto de la app = cambiar este archivo.
///
/// Hay dos paletas (clara y oscura). La vigente se elige con [Ui.use] y la
/// interfaz se reconstruye entera al cambiarla (ver AppearanceScope).
class Palette {
  const Palette({
    required this.brightness,
    required this.bg,
    required this.card,
    required this.line,
    required this.ink,
    required this.onInk,
    required this.inkSoft,
    required this.inkFaint,
    required this.track,
    required this.outline,
    required this.navBar,
    required this.navActive,
    required this.navIcon,
    required this.navOnActive,
    required this.accent,
    required this.shadowAlpha,
    required this.tones,
    required this.map,
  });

  final Brightness brightness;

  /// Fondo de pantalla, tarjetas y separadores.
  final Color bg, card, line;

  /// Tinta principal. También relleno "fuerte" (botones, barra de navegación):
  /// lo que va encima de ese relleno usa [onInk].
  final Color ink, onInk;
  final Color inkSoft, inkFaint;

  /// Fondos suaves (chips, pistas de barras) y bordes/puntos del lienzo.
  final Color track, outline;

  /// Barra de navegación flotante (abajo): fondo, círculo del activo, iconos
  /// inactivos e icono del activo. En la oscura no se invierte: una barra
  /// blanca deslumbraría de noche.
  final Color navBar, navActive, navIcon, navOnActive;

  /// Dato destacado en la cabecera de una tarjeta (a la derecha, en mayúsculas).
  final Color accent;
  final double shadowAlpha;

  /// Por cada [Tone]: (texto/icono, fondo suave).
  final Map<Tone, (Color, Color)> tones;
  final MapPalette map;

  bool get isDark => brightness == Brightness.dark;

  static const light = Palette(
    brightness: Brightness.light,
    // Gris cálido algo más oscuro que antes: las tarjetas blancas destacan solas.
    bg: Color(0xFFE9E8E5),
    card: Color(0xFFFFFFFF),
    line: Color(0xFFEDECE9),
    ink: Color(0xFF111111),
    onInk: Color(0xFFFFFFFF),
    inkSoft: Color(0xFF6E6E6A),
    inkFaint: Color(0xFFA5A49F),
    track: Color(0xFFEFEEEB),
    outline: Color(0xFFD5D3CE),
    navBar: Color(0xFFFFFFFF),
    navActive: Color(0xFF111111),
    navIcon: Color(0xFF1C1C1B),
    navOnActive: Color(0xFFFFFFFF),
    accent: Color(0xFFF2551F),
    shadowAlpha: 1,
    tones: {
      Tone.violet: (Color(0xFF6B5BD6), Color(0xFFEEEBFC)),
      Tone.blue: (Color(0xFF1E9BF0), Color(0xFFE3F2FD)),
      Tone.red: (Color(0xFFE5484D), Color(0xFFFDECEC)),
      Tone.green: (Color(0xFF22A851), Color(0xFFE4F6EA)),
      Tone.amber: (Color(0xFFD98A0B), Color(0xFFFEF2DE)),
      Tone.neutral: (Color(0xFF6E6E6A), Color(0xFFF0EFEC)),
    },
    map: MapPalette(
      ocean: Color(0xFFDCE7EB),
      land: Color(0xFFF8F7F3),
      river: Color(0xFFA8CADB),
      border: Color(0xFFC9C2B6),
      road: Color(0xFFFFE3A0),
      roadCasing: Color(0xFFDDB35C),
      minor: Color(0xFFFFFFFF),
      minorCasing: Color(0xFFD5CFC3),
      dirtTrack: Color(0xFF9C7448),
      footpath: Color(0xFFC2452D),
      cliff: Color(0xFF6E6259),
      peak: Color(0xFF7A5230),
      water: Color(0xFF2C8DD6),
      halo: Color(0xFFFFFFFF),
      trackHalo: Color(0xFFFFFFFF),
      // Tintas de mapa topográfico: verde para el monte, ocre para el relieve.
      forest: Color(0xFFD3E6C1),
      scrub: Color(0xFFE3ECCD),
      grass: Color(0xFFEDF2DA),
      bare: Color(0xFFEEE8DC),
      crop: Color(0xFFF4F1E1),
      wetland: Color(0xFFD6EAE8),
      urban: Color(0xFFEDEAE5),
      building: Color(0xFFD3CBBF),
      contour: Color(0xFFDCC2A0),
      contourMajor: Color(0xFFC29C6E),
    ),
  );

  /// Negro puro de fondo: en pantallas OLED los píxeles negros no gastan
  /// batería, y de noche no deslumbra ni delata la posición.
  static const dark = Palette(
    brightness: Brightness.dark,
    bg: Color(0xFF000000),
    card: Color(0xFF161615),
    line: Color(0xFF262624),
    ink: Color(0xFFF2F1EE),
    onInk: Color(0xFF111111),
    inkSoft: Color(0xFFA3A29C),
    inkFaint: Color(0xFF6F6E69),
    track: Color(0xFF242422),
    outline: Color(0xFF3A3935),
    navBar: Color(0xFF1F1F1D),
    navActive: Color(0xFFF2F1EE),
    navIcon: Color(0xFF8A8984),
    navOnActive: Color(0xFF111111),
    accent: Color(0xFFFF7A45),
    shadowAlpha: 0,
    tones: {
      Tone.violet: (Color(0xFFA99CF5), Color(0xFF26213F)),
      Tone.blue: (Color(0xFF5CB8F7), Color(0xFF132636)),
      Tone.red: (Color(0xFFFF6B6F), Color(0xFF381719)),
      Tone.green: (Color(0xFF4CCB76), Color(0xFF132C1C)),
      Tone.amber: (Color(0xFFF2AE3D), Color(0xFF33250C)),
      Tone.neutral: (Color(0xFFA3A29C), Color(0xFF242422)),
    },
    map: MapPalette(
      ocean: Color(0xFF0D2130),
      land: Color(0xFF151514),
      river: Color(0xFF2B5468),
      border: Color(0xFF4A4740),
      road: Color(0xFF6E5C2F),
      roadCasing: Color(0xFF2C2618),
      minor: Color(0xFF4A4945),
      minorCasing: Color(0xFF242422),
      dirtTrack: Color(0xFFB38B5D),
      footpath: Color(0xFFC98A78),
      cliff: Color(0xFF8F857C),
      peak: Color(0xFFC9A27A),
      water: Color(0xFF5CB8F7),
      halo: Color(0xFF000000),
      // Tu camino de vuelta, lo más importante del mapa: borde claro para que
      // no se confunda con los senderos.
      trackHalo: Color(0xFFE8E6E1),
      forest: Color(0xFF16231A),
      scrub: Color(0xFF1B211A),
      grass: Color(0xFF1A1E17),
      bare: Color(0xFF221F1B),
      crop: Color(0xFF1D1C17),
      wetland: Color(0xFF122123),
      urban: Color(0xFF1E1D1B),
      building: Color(0xFF34312C),
      contour: Color(0xFF3A3024),
      contourMajor: Color(0xFF5C4A33),
    ),
  );
}

/// Colores del mapa para cada paleta.
class MapPalette {
  const MapPalette({
    required this.ocean,
    required this.land,
    required this.river,
    required this.border,
    required this.road,
    required this.roadCasing,
    required this.minor,
    required this.minorCasing,
    required this.dirtTrack,
    required this.footpath,
    required this.cliff,
    required this.peak,
    required this.water,
    required this.halo,
    required this.trackHalo,
    required this.forest,
    required this.scrub,
    required this.grass,
    required this.bare,
    required this.crop,
    required this.wetland,
    required this.urban,
    required this.building,
    required this.contour,
    required this.contourMajor,
  });
  final Color ocean, land, river, border;
  final Color road, roadCasing, minor, minorCasing, dirtTrack, footpath, cliff;
  final Color peak, water;

  /// Contorno de textos y marcas sobre el mapa, y del camino recorrido.
  final Color halo, trackHalo;

  /// Cubierta del suelo y edificios (rellenos).
  final Color forest, scrub, grass, bare, crop, wetland, urban, building;

  /// Curvas de nivel: normales y maestras (con su cota).
  final Color contour, contourMajor;
}

abstract final class Ui {
  static Palette _p = Palette.light;
  static Palette get palette => _p;
  static bool get isDark => _p.isDark;

  /// Cambia la paleta vigente. Quien llama debe reconstruir la interfaz.
  static void use(Palette p) {
    if (identical(p, _p)) return;
    _p = p;
    Txt._cache = null;
  }

  // Superficies y tinta (según la paleta).
  static Color get bg => _p.bg;
  static Color get card => _p.card;
  static Color get line => _p.line;
  static Color get ink => _p.ink;
  static Color get onInk => _p.onInk;
  static Color get inkSoft => _p.inkSoft;
  static Color get inkFaint => _p.inkFaint;
  static Color get track => _p.track;
  static Color get outline => _p.outline;
  static Color get accent => _p.accent;

  // Acentos sólidos (iconos de módulos, lienzo): iguales en las dos paletas.
  static const lime = Color(0xFFE4F84A);
  static const magenta = Color(0xFFEE1FD0);
  static const cobalt = Color(0xFF2F6BF2);
  static const connector = Color(0xFFE5484D);

  /// Iconos y texto encima de un acento claro (lima, naranja…): siempre oscuro.
  static const onAccent = Color(0xFF111111);

  // Radios y espacios.
  static const rCard = 24.0;
  static const rInner = 14.0;
  static const pad = 20.0;
  static const gap = 12.0;

  /// Hueco inferior para que el contenido no quede bajo la barra flotante.
  static const navClearance = 104.0;

  static const font = 'Inter';

  /// Etiquetas, índices y pies de cifra de las fichas (plantas y remedios).
  static const mono = 'IBMPlexMono';

  /// Lámina de espécimen: fondo frío de las fichas, gris de la segunda línea del
  /// titular, azul de los índices y filetes. En oscuro el fondo sigue negro (OLED).
  static Color get sheet => isDark ? _p.bg : const Color(0xFFDDE4EA);
  static Color get sheetGrey => isDark ? const Color(0xFF7D8793) : const Color(0xFF8A96A3);
  static Color get sheetIndex => isDark ? const Color(0xFF8EB1DB) : const Color(0xFF33598A);
  static Color get sheetRule => isDark ? const Color(0xFF2B3038) : const Color(0xFFB7C1CC);

  /// Sombra con opacidad [alpha] (0..1) en la paleta clara; en la oscura no hay
  /// sombras (no se ven sobre negro): los bordes separan.
  static List<BoxShadow> shadowOf(double alpha, double blur, double dy) => _p.shadowAlpha == 0
      ? const []
      : [BoxShadow(color: Color.fromRGBO(0, 0, 0, alpha), blurRadius: blur, offset: Offset(0, dy))];

  // Casi invisible: sobre el fondo gris, la tarjeta blanca ya se separa sola.
  static List<BoxShadow> get shadow => shadowOf(0.035, 14, 2);
}

/// Tonos de etiqueta: color de texto/icono + fondo suave.
enum Tone {
  violet,
  blue,
  red,
  green,
  amber,
  neutral;

  Color get fg => Ui.palette.tones[this]!.$1;
  Color get bg => Ui.palette.tones[this]!.$2;
}

/// Estilos de texto con nombre propio (no los de Material, que confunden).
abstract final class Txt {
  static _TxtSet? _cache;
  static _TxtSet get _t => _cache ??= _TxtSet(Ui.palette);

  static TextStyle get display => _t.display;
  static TextStyle get headline => _t.headline;
  static TextStyle get title => _t.title;
  static TextStyle get prose => _t.prose;
  static TextStyle get body => _t.body;
  static TextStyle get bodySoft => _t.bodySoft;
  static TextStyle get label => _t.label;
  static TextStyle get caption => _t.caption;

  /// Etiqueta monoespaciada: "(01)", "01 RECONOCERLA", pies de cifra.
  static TextStyle get mono => _t.mono;

  /// Titular de ficha: nombre grande y apretado; la segunda línea, en [Ui.sheetGrey].
  static TextStyle get specimen => _t.specimen;

  /// Cifra grande de la fila de datos ("1–2 g", "12+").
  static TextStyle get figure => _t.figure;
}

class _TxtSet {
  _TxtSet(Palette p)
    : display = TextStyle(
        fontFamily: Ui.font,
        fontSize: 64,
        height: 1,
        // Cifras grandes y finas, muy juntas: se leen de un vistazo sin gritar.
        fontWeight: FontWeight.w400,
        letterSpacing: -3.2,
        color: p.ink,
      ),
      headline = TextStyle(
        fontFamily: Ui.font,
        fontSize: 30,
        height: 1.15,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.9,
        color: p.ink,
      ),
      title = TextStyle(
        fontFamily: Ui.font,
        fontSize: 22,
        height: 1.2,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.5,
        color: p.ink,
      ),
      prose = TextStyle(
        fontFamily: Ui.font,
        fontSize: 17,
        height: 1.75,
        fontWeight: FontWeight.w400,
        letterSpacing: -0.2,
        color: p.ink,
      ),
      body = TextStyle(fontFamily: Ui.font, fontSize: 14, height: 1.4, fontWeight: FontWeight.w400, color: p.ink),
      bodySoft = TextStyle(
        fontFamily: Ui.font,
        fontSize: 13,
        height: 1.4,
        fontWeight: FontWeight.w400,
        color: p.inkSoft,
      ),
      label = TextStyle(fontFamily: Ui.font, fontSize: 13, height: 1.2, fontWeight: FontWeight.w500, color: p.ink),
      caption = TextStyle(
        fontFamily: Ui.font,
        fontSize: 12.5,
        height: 1.2,
        fontWeight: FontWeight.w500,
        letterSpacing: 0,
        color: p.inkSoft,
      ),
      mono = TextStyle(
        fontFamily: Ui.mono,
        fontSize: 11.5,
        height: 1.35,
        letterSpacing: 0.6,
        color: p.inkSoft,
      ),
      specimen = TextStyle(
        fontFamily: Ui.font,
        fontSize: 34,
        height: 1.06,
        fontWeight: FontWeight.w600,
        letterSpacing: -1.3,
        color: p.ink,
      ),
      figure = TextStyle(
        fontFamily: Ui.font,
        fontSize: 38,
        height: 1,
        fontWeight: FontWeight.w400,
        letterSpacing: -1.6,
        color: p.ink,
      );

  final TextStyle display, headline, title, prose, body, bodySoft, label, caption, mono, specimen, figure;
}

ThemeData buildTheme([Palette? palette]) {
  final p = palette ?? Ui.palette;
  final scheme = ColorScheme.fromSeed(
    seedColor: p.ink,
    brightness: p.brightness,
  ).copyWith(primary: p.ink, onPrimary: p.onInk, surface: p.card, onSurface: p.ink, error: p.tones[Tone.red]!.$1);
  return ThemeData(
    useMaterial3: true,
    brightness: p.brightness,
    colorScheme: scheme,
    fontFamily: Ui.font,
    scaffoldBackgroundColor: p.bg,
    splashFactory: InkSparkle.splashFactory,
    dialogTheme: DialogThemeData(
      backgroundColor: p.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(Ui.rCard))),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.card,
      dragHandleColor: p.inkFaint,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Ui.rCard))),
    ),
    inputDecorationTheme: const InputDecorationTheme(border: InputBorder.none),
    textSelectionTheme: TextSelectionThemeData(cursorColor: p.ink),
  );
}

/// Formato español: coma decimal.
String fmt1(double v) => v.toStringAsFixed(1).replaceAll('.', ',');

String fmtDuration(int minutes) =>
    minutes >= 60 ? '${minutes ~/ 60} h ${(minutes % 60).toString().padLeft(2, '0')} min' : '$minutes min';

String fmtClock(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// "418 KB", "1,8 MB".
String fmtBytes(int b) => b < 1024 * 1024 ? '${(b / 1024).ceil()} KB' : '${fmt1(b / (1024 * 1024))} MB';
