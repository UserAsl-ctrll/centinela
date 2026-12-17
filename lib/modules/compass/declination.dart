import '../../core/geo.dart';
import 'declination_grid.dart';

/// Declinación magnética en [p] (grados, positiva = norte magnético al este).
/// Norte geográfico = rumbo magnético + declinación.
///
/// Interpola una rejilla de 5° del World Magnetic Model 2025: error mediano
/// 0,03° y p95 0,2° fuera de los polos (ver tool/declination).
double declinationDeg(GeoPoint p) {
  double at(int row, int col) => declinationTenths[row * declinationCols + col] / 10;
  double wrap(double d) => (d + 180) % 360 - 180;

  final fy = (p.lat.clamp(-90.0, 90.0) + 90) / declinationStep;
  final fx = (((p.lon + 180) % 360) + 360) % 360 / declinationStep;
  final y0 = fy.floor().clamp(0, declinationRows - 2);
  final x0 = fx.floor() % declinationCols;
  final x1 = (x0 + 1) % declinationCols;
  final ty = fy - y0;
  final tx = fx - fx.floor();
  // Cerca de los polos magnéticos los valores saltan de +180 a -180:
  // se interpola relativo a una esquina para no promediar mal el salto.
  final a = at(y0, x0);
  double v(int r, int c) => a + wrap(at(r, c) - a);
  final top = v(y0, x0) * (1 - tx) + v(y0, x1) * tx;
  final bottom = v(y0 + 1, x0) * (1 - tx) + v(y0 + 1, x1) * tx;
  return wrap(top * (1 - ty) + bottom * ty);
}
