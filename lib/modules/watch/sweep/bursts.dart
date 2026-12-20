import 'dart:math';

import '../../../core/watch_sweep.dart';

/// Lo esperable para hoy y cuánto puede variar.
class Expectation {
  const Expectation({required this.expected, required this.sigma, required this.coldStart, required this.historyDays});

  /// Eventos esperables para las rebanadas leídas hoy.
  final double expected;
  final double sigma;
  final bool coldStart;

  /// Días con dato en la línea base.
  final int historyDays;

  double z(num count) => (count - expected) / sigma;
}

/// Detector de picos por país × tipo.
///
/// - Tasa por rebanada (eventos / rebanadas leídas ese día): así da igual
///   leer 1 de cada 4 rebanadas o todas.
/// - Línea base: mediana de 28 días, o la del mismo día de la semana si hay
///   al menos 3 (la protesta del sábado no es la del martes).
/// - Dispersión robusta: MAD, con suelo de Poisson.
/// - Arranque en frío (menos de 14 días): se mezcla con un prior global (la
///   proporción mundial de ese tipo sobre el volumen del país) y el umbral
///   sube.
abstract final class Bursts {
  static const minHistory = 14;
  static const minCount = 5;
  static const window = 28;

  static double median(List<double> v) {
    if (v.isEmpty) return 0;
    final s = [...v]..sort();
    final m = s.length ~/ 2;
    return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
  }

  /// [rates]: tasa por rebanada de los [window] días anteriores, del más
  /// antiguo (día −28) a ayer; null = sin rebanadas ese día.
  /// [weekdays]: el día de la semana de cada uno (mismo largo).
  static Expectation expect({
    required List<double?> rates,
    required List<int> weekdays,
    required int weekday,
    required num slices,
    double? priorRate,
  }) {
    final present = rates.whereType<double>().toList();
    final days = present.length;
    double base;
    double mad;
    if (days >= 3) {
      final same = [
        for (var i = 0; i < rates.length; i++)
          if (rates[i] != null && weekdays[i] == weekday) rates[i]!,
      ];
      final all = median(present);
      base = same.length >= 3 ? median(same) : all;
      mad = 1.4826 * median([for (final r in present) (r - all).abs()]);
    } else {
      base = 0;
      mad = 0;
    }
    final cold = days < minHistory;
    if (cold && priorRate != null) {
      // Cuantos menos días, más pesa el prior.
      final w = days / minHistory;
      base = w * base + (1 - w) * max(priorRate, base);
    }
    final expected = base * slices;
    final sigma = max(sqrt(expected + 1), mad * slices);
    return Expectation(expected: expected, sigma: sigma, coldStart: cold, historyDays: days);
  }

  /// 0 nada; 1 notable; 2 fuerte; 3 extremo. En frío pide más.
  static int level(double z, num count, {required bool coldStart}) {
    if (count < (coldStart ? 2 * minCount : minCount)) return 0;
    final t = coldStart ? const [5.0, 8.0, 12.0] : const [3.0, 5.0, 8.0];
    if (z >= t[2]) return 3;
    if (z >= t[1]) return 2;
    if (z >= t[0]) return 1;
    return 0;
  }

  /// Si todo el país sale más en las noticias (un gran suceso), cada tipo
  /// sube con él: se amortigua lo esperable (raíz del exceso de volumen).
  static double damp(double expected, {required num total, required double expectedTotal}) {
    if (expectedTotal <= 0) return expected;
    final r = total / expectedTotal;
    return r <= 1 ? expected : expected * sqrt(r);
  }

  // ─────────────────────────────────────────────────────────── Novedad ──

  static const _stop = {
    'this', 'that', 'with', 'from', 'have', 'will', 'after', 'over', 'into', 'about', 'their', 'more', 'than',
    'news', 'says', 'said', 'what', 'when', 'where', 'which', 'world', 'video', 'live', 'update', 'updates',
    'article', 'story', 'today', 'week', 'year', 'para', 'como', 'sobre', 'pour', 'dans', 'avec', 'plus', 'nach',
    'eine', 'oder', 'index', 'html', 'amp',
  };

  /// Palabras con contenido (≥4 letras) de un texto.
  static Set<String> tokens(String text) => {
    for (final w in text.toLowerCase().split(RegExp(r'[^a-záéíóúñüàèìòùçâêîôûäëïöß]+')))
      if (w.length >= 4 && !_stop.contains(w)) w,
  };

  /// Fracción de [now] que no se vio en los [window] días antes de [today].
  static double novelty(Set<String> now, Map<String, int> seen, int today, {int window = 30}) {
    if (now.isEmpty) return 0;
    var fresh = 0;
    for (final t in now) {
      final d = seen[t];
      if (d == null || d < today - window || d >= today) fresh++;
    }
    return fresh / now.length;
  }

  // ───────────────────────────────────────────────────────── Relevancia ──

  static const neighbours = {'FR', 'NL', 'DE', 'LU', 'GB'};
  static const euNato = {
    'AT', 'BG', 'HR', 'CY', 'CZ', 'DK', 'EE', 'FI', 'GR', 'HU', 'IE', 'IT', 'LV', 'LT', 'MT', 'PL', 'PT', 'RO', 'SK',
    'SI', 'ES', 'SE', 'NO', 'IS', 'AL', 'ME', 'MK', 'TR', 'US', 'CA',
  };
  static const widerEurope = {'UA', 'BY', 'RU', 'MD', 'RS', 'BA', 'XK', 'CH', 'GE', 'AM', 'AZ'};
  static const nearRegion = {'IL', 'PS', 'LB', 'SY', 'EG', 'LY', 'TN', 'DZ', 'MA', 'IR', 'IQ', 'JO', 'SA', 'YE'};
  static const exposure = {'CN', 'IN', 'JP', 'QA', 'AE', 'KZ'};

  /// Cercanía a Bélgica (geografía, UE/OTAN y dependencias).
  static double proximity(String iso) {
    if (iso == 'BE') return 1.0;
    if (neighbours.contains(iso)) return 0.9;
    if (euNato.contains(iso)) return 0.7;
    if (widerEurope.contains(iso)) return 0.6;
    if (nearRegion.contains(iso)) return 0.45;
    if (exposure.contains(iso)) return 0.4;
    return 0.3;
  }

  /// 0–1: severidad × cercanía × novedad × diversidad de medios.
  static double relevance({required SweepKind kind, required String iso, required double novelty, required int domains}) {
    final r =
        (0.4 + 0.6 * kind.severity) *
        proximity(iso) *
        (0.6 + 0.4 * novelty) *
        (0.5 + 0.5 * min(1, domains / 4));
    return r.clamp(0.0, 1.0).toDouble();
  }
}
