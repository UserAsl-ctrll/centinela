/// Utilidades numéricas puras compartidas.
library;

class TimedValue {
  const TimedValue(this.at, this.value);
  final DateTime at;
  final double value;
}

/// Pendiente por mínimos cuadrados, en unidades por hora.
/// Null si hay menos de 2 puntos o todos en el mismo instante.
double? slopePerHour(List<TimedValue> points) {
  if (points.length < 2) return null;
  final t0 = points.first.at;
  final xs = [for (final p in points) p.at.difference(t0).inMilliseconds / 3600000.0];
  final ys = [for (final p in points) p.value];
  final n = points.length;
  final mx = xs.reduce((a, b) => a + b) / n;
  final my = ys.reduce((a, b) => a + b) / n;
  var num = 0.0, den = 0.0;
  for (var i = 0; i < n; i++) {
    num += (xs[i] - mx) * (ys[i] - my);
    den += (xs[i] - mx) * (xs[i] - mx);
  }
  if (den == 0) return null;
  return num / den;
}
