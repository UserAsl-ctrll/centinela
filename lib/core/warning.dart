/// Señales que anteceden a una guerra: un tablero de "indicadores y avisos"
/// (I&W) por país, en diez dimensiones.
///
/// La idea es la de los centros de alerta temprana: una señal sola no dice
/// nada; lo que avisa es la **convergencia** de varias dimensiones a la vez
/// (diplomacia que se rompe, tropas que se mueven, leyes de excepción,
/// propaganda…) y que se **sincronicen** en pocas semanas. Los hechos pesan
/// más que las palabras.
///
/// Es probabilidad, no certeza. Por eso cada país lleva al lado una segunda
/// opinión independiente y medida (el pronóstico VIEWS de Uppsala/PRIO) y la
/// lista de lo que Centinela no puede ver.
library;

import 'events.dart';

/// Las diez dimensiones. [act]: es un hecho (pesa más), no una palabra.
enum WarningDim {
  diplomatic('Diplomacia', 'Se rompe el diálogo: ultimátums, embajadores, evacuaciones', act: true),
  economic('Economía', 'Moneda que se hunde, desgaste largo, crisis como pretexto'),
  military('Militar', 'Movilización, reservistas, maniobras, aviones de apoyo', act: true),
  social('Sociedad', 'Acaparamiento, colas, miedo colectivo'),
  information('Propaganda', 'Construir al enemigo: provocaciones, pretextos, deshumanización'),
  legal('Leyes de excepción', 'Ley marcial, estado de emergencia, censura', act: true),
  logistics('Logística', 'Munición, combustible, hospitales de campaña, rutas', act: true),
  alliances('Alianzas', 'Pactos, apoyos, aislar al adversario'),
  internal('Crisis interna', 'Represión, cortes de internet, golpes'),
  structural('Estructura', 'Lo que dicen los modelos de largo plazo (historia de conflicto)');

  const WarningDim(this.label, this.question, {this.act = false});
  final String label;
  final String question;
  final bool act;
}

/// Una señal concreta, con su fuente.
class WarningIndicator {
  const WarningIndicator({required this.dim, required this.label, this.detail, this.url, this.strong = false});
  final WarningDim dim;
  final String label;
  final String? detail;
  final String? url;

  /// Muy por encima de lo normal (o un hecho grave).
  final bool strong;
}

/// La segunda opinión: probabilidad de conflicto armado estatal (≥25
/// muertos en el mes) del modelo VIEWS, para el próximo mes.
class ViewsForecast {
  const ViewsForecast({required this.probability, required this.fatalities, required this.year, required this.month});
  final double probability;
  final double fatalities;
  final int year;
  final int month;
}

/// Grado de convergencia (escala propia, en palabras).
enum WarningLevel {
  quiet('Sin señales'),
  watch('Vigilar'),
  attention('Atención'),
  convergence('Convergencia'),
  alert('Alerta');

  const WarningLevel(this.label);
  final String label;
}

class WarningCountry {
  const WarningCountry({
    required this.code,
    required this.name,
    this.indicators = const [],
    this.views,
    this.firstSeen = const {},
  });
  final String code;
  final String name;
  final List<WarningIndicator> indicators;
  final ViewsForecast? views;

  /// Cuándo se encendió cada dimensión (para la sincronía).
  final Map<WarningDim, DateTime> firstSeen;

  Set<WarningDim> get dims => {for (final i in indicators) i.dim};
  int get acts => dims.where((d) => d.act).length;

  /// Dimensiones que se encendieron en los últimos [days] días.
  int synchrony(DateTime now, {int days = 30}) =>
      dims.where((d) => firstSeen[d] != null && now.difference(firstSeen[d]!).inDays <= days).length;

  /// Una dimensión sola: vigilar. Dos: atención. Tres o más con algún hecho:
  /// convergencia. Cinco o más con dos hechos: alerta. Solo palabras, por
  /// muchas que sean, no pasan de atención.
  WarningLevel get level {
    final n = dims.length;
    if (n == 0) return WarningLevel.quiet;
    if (n >= 5 && acts >= 2) return WarningLevel.alert;
    if (n >= 3 && acts >= 1) return WarningLevel.convergence;
    if (n >= 2) return WarningLevel.attention;
    return WarningLevel.watch;
  }

  /// Dónde Centinela y VIEWS no coinciden: lo más interesante de mirar.
  String? get disagreement {
    final v = views;
    if (v == null) return null;
    if (v.probability >= 0.5 && dims.length <= 1) {
      return 'VIEWS ve conflicto probable y aquí apenas hay señales: puede que no las estemos viendo.';
    }
    if (v.probability < 0.1 && level.index >= WarningLevel.convergence.index) {
      return 'Las señales convergen y VIEWS aún no lo recoge: su modelo es mensual y mira la historia; esto es de esta semana.';
    }
    return null;
  }
}

class WarningBoard extends AppEvent {
  const WarningBoard({required super.source, required super.at, required this.countries, this.viewsRun});

  /// De más a menos convergencia.
  final List<WarningCountry> countries;

  /// Edición del pronóstico VIEWS usada.
  final String? viewsRun;

  WarningCountry? of(String code) => countries.where((c) => c.code == code).firstOrNull;

  /// Lo que Centinela no puede ver: dicho claro para no confundir silencio
  /// con calma.
  static const blindSpots = [
    'Imágenes de satélite de tropas y depósitos: son de pago; solo vemos lo que la prensa publica de ellas.',
    'Fuentes humanas, reuniones de élites y conversaciones privadas: no son públicas.',
    'Comunicaciones interceptadas y movimientos de capital en tiempo real.',
    'Engaño deliberado: quien prepara una sorpresa intenta que no se note.',
  ];

  @override
  bool get keepHistory => false;
}
