import 'package:centinela/core/rates_math.dart';
import 'package:flutter_test/flutter_test.dart';

/// Los valores esperados están calculados aparte (SciPy), no con este código.
void main() {
  test('gamma y beta incompletas', () {
    expect(RatesMath.lnGamma(6.5), closeTo(5.662562059857139, 1e-10));
    expect(RatesMath.gammaP(6.5, 3), closeTo(0.05384704070021685, 1e-10));
    expect(RatesMath.gammaP(2.5, 9), closeTo(0.9970535954121197, 1e-10));
    expect(RatesMath.betaI(2.5, 21.5, 0.1), closeTo(0.544492016444665, 1e-10));
  });

  test('intervalo de Jeffreys', () {
    final a = RatesMath.jeffreys(2, 23);
    expect(a.low, closeTo(0.01851461345234932, 1e-9));
    expect(a.high, closeTo(0.25078726951779257, 1e-9));
    expect(RatesMath.jeffreys(0, 10).low, 0);
    expect(RatesMath.jeffreys(0, 10).high, closeTo(0.21719626750921053, 1e-9));
    expect(RatesMath.jeffreys(20, 20).low, closeTo(0.8833610170951246, 1e-9));
    expect(RatesMath.jeffreys(20, 20).high, 1);
    final none = RatesMath.jeffreys(0, 0);
    expect((none.low, none.high), (0, 1), reason: 'sin datos no se sabe nada');
  });

  test('frecuencia de Poisson y al menos uno en el plazo', () {
    final r = RatesMath.poissonRate(6, 1);
    expect(r.low, closeTo(2.504375255905165, 1e-8));
    expect(r.high, closeTo(12.367802442465774, 1e-8));
    // 6 cortes en 1817 días, a 90 días: 1 − e^(−6·90/1817).
    final p = RatesMath.atLeastOne(k: 6, observedDays: 1817, days: 90);
    expect(p.p, closeTo(0.2570995117211925, 1e-9));
    expect(p.low, closeTo(0.11666185883024749, 1e-8));
    expect(p.high, closeTo(0.4580624002435224, 1e-8));
  });

  test('por periodos: 2 de 23 meses, a un mes y a dos', () {
    expect(RatesMath.share(k: 2, n: 23, stepDays: 30, days: 30).p, closeTo(2 / 23, 1e-12));
    expect(RatesMath.share(k: 2, n: 23, stepDays: 30, days: 60).p, closeTo(1 - (21 / 23) * (21 / 23), 1e-12));
  });

  test('mover en momios: 20 % con ×3 da 3/7', () {
    expect(RatesMath.shift(0.2, 3), closeTo(3 / 7, 1e-12));
    expect(RatesMath.shift(0.2, 1), closeTo(0.2, 1e-12));
  });
}
