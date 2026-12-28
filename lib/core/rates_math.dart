/// Las cuentas de los pronósticos: frecuencias, plazos e intervalos.
///
/// Todo es determinista y se prueba contra valores calculados aparte
/// (test/forecast/rates_math_test.dart). No hay nada aprendido aquí.
library;

import 'dart:math' as math;

/// Un porcentaje con su margen (95 %).
class RateEstimate {
  const RateEstimate({required this.p, required this.low, required this.high});
  final double p;
  final double low;
  final double high;
}

abstract final class RatesMath {
  /// Logaritmo de la función gamma (Lanczos).
  static double lnGamma(double x) {
    const g = [
      676.5203681218851,
      -1259.1392167224028,
      771.32342877765313,
      -176.61502916214059,
      12.507343278686905,
      -0.13857109526572012,
      9.9843695780195716e-6,
      1.5056327351493116e-7,
    ];
    if (x < 0.5) return math.log(math.pi / math.sin(math.pi * x)) - lnGamma(1 - x);
    final y = x - 1;
    var a = 0.99999999999980993;
    for (var i = 0; i < g.length; i++) {
      a += g[i] / (y + i + 1);
    }
    final t = y + g.length - 0.5;
    return 0.5 * math.log(2 * math.pi) + (y + 0.5) * math.log(t) - t + math.log(a);
  }

  /// Gamma incompleta regularizada P(a, x).
  static double gammaP(double a, double x) {
    if (x <= 0) return 0;
    final front = math.exp(-x + a * math.log(x) - lnGamma(a));
    if (x < a + 1) {
      var term = 1 / a, sum = term, n = a;
      for (var i = 0; i < 2000; i++) {
        n += 1;
        term *= x / n;
        sum += term;
        if (term.abs() < sum.abs() * 1e-15) break;
      }
      return math.min(1, sum * front);
    }
    var b = x + 1 - a, c = 1e300, d = 1 / b, h = d;
    for (var i = 1; i < 2000; i++) {
      final an = -i * (i - a);
      b += 2;
      d = an * d + b;
      if (d.abs() < 1e-300) d = 1e-300;
      c = b + an / c;
      if (c.abs() < 1e-300) c = 1e-300;
      d = 1 / d;
      final del = d * c;
      h *= del;
      if ((del - 1).abs() < 1e-15) break;
    }
    return math.max(0, 1 - front * h);
  }

  /// Beta incompleta regularizada I_x(a, b).
  static double betaI(double a, double b, double x) {
    if (x <= 0) return 0;
    if (x >= 1) return 1;
    final front = math.exp(lnGamma(a + b) - lnGamma(a) - lnGamma(b) + a * math.log(x) + b * math.log(1 - x));
    return x < (a + 1) / (a + b + 2) ? front * _betaCf(a, b, x) / a : 1 - front * _betaCf(b, a, 1 - x) / b;
  }

  static double _betaCf(double a, double b, double x) {
    const tiny = 1e-300;
    var c = 1.0, d = 1 - (a + b) * x / (a + 1);
    if (d.abs() < tiny) d = tiny;
    d = 1 / d;
    var h = d;
    for (var m = 1; m < 1000; m++) {
      final m2 = 2 * m;
      var aa = m * (b - m) * x / ((a + m2 - 1) * (a + m2));
      d = 1 + aa * d;
      if (d.abs() < tiny) d = tiny;
      c = 1 + aa / c;
      if (c.abs() < tiny) c = tiny;
      d = 1 / d;
      h *= d * c;
      aa = -(a + m) * (a + b + m) * x / ((a + m2) * (a + m2 + 1));
      d = 1 + aa * d;
      if (d.abs() < tiny) d = tiny;
      c = 1 + aa / c;
      if (c.abs() < tiny) c = tiny;
      d = 1 / d;
      final del = d * c;
      h *= del;
      if ((del - 1).abs() < 1e-15) break;
    }
    return h;
  }

  /// El valor en el que una función creciente llega a [target].
  static double _solve(double Function(double) f, double target, double lo, double hi) {
    var a = lo, b = hi;
    for (var i = 0; i < 200; i++) {
      final m = (a + b) / 2;
      if (f(m) < target) {
        a = m;
      } else {
        b = m;
      }
    }
    return (a + b) / 2;
  }

  /// Intervalo de Jeffreys del 95 % para «[k] de [n]».
  static ({double low, double high}) jeffreys(int k, int n) {
    if (n <= 0) return (low: 0, high: 1);
    final a = k + 0.5, b = n - k + 0.5;
    double cdf(double x) => betaI(a, b, x);
    return (low: k == 0 ? 0 : _solve(cdf, 0.025, 0, 1), high: k == n ? 1 : _solve(cdf, 0.975, 0, 1));
  }

  /// Intervalo de Jeffreys del 95 % para la frecuencia de sucesos: [k]
  /// sucesos en un tiempo [t] (en la unidad que sea).
  static ({double low, double high}) poissonRate(double k, double t) {
    final a = k + 0.5;
    final top = a + 12 * math.sqrt(a) + 20;
    double cdf(double x) => gammaP(a, x);
    return (low: k <= 0 ? 0 : _solve(cdf, 0.025, 0, top) / t, high: _solve(cdf, 0.975, 0, top) / t);
  }

  /// Probabilidad de al menos un suceso en [days] días, si ha habido [k] en
  /// [observedDays] (Poisson: llegan sueltos y sin memoria).
  static RateEstimate atLeastOne({required double k, required double observedDays, required double days}) {
    final i = poissonRate(k, observedDays);
    double p(double rate) => 1 - math.exp(-rate * days);
    return RateEstimate(p: p(k / observedDays), low: p(i.low), high: p(i.high));
  }

  /// Lo mismo cuando se cuentan periodos («2 de 23 meses»): [k] de [n]
  /// periodos de [stepDays] días.
  static RateEstimate share({required int k, required int n, required double stepDays, required double days}) {
    final i = jeffreys(k, n);
    double p(double q) => 1 - math.pow(1 - q, days / stepDays).toDouble();
    return RateEstimate(p: p(k / n), low: p(i.low), high: p(i.high));
  }

  /// Mueve una probabilidad con una razón de verosimilitud (en momios).
  static double shift(double p, double ratio) {
    if (p <= 0 || p >= 1) return p;
    final o = p / (1 - p) * ratio;
    return o / (1 + o);
  }
}
