import '../../core/geo.dart';

/// Detecta pasos en la aceleración (módulo del vector, con gravedad).
///
/// Dos filtros: uno lento sigue la gravedad y uno rápido la señal; un paso es
/// subir [threshold] m/s² por encima de lo lento y volver a bajar, con al menos
/// [minGap] desde el anterior (nadie da más de ~3 pasos por segundo).
class StepDetector {
  static const threshold = 1.2;
  static const minGap = Duration(milliseconds: 300);

  double _slow = 9.81;
  double _fast = 9.81;
  bool _above = false;
  DateTime? _last;

  /// true si con esta muestra se completa un paso.
  bool add(DateTime t, double magnitude) {
    _slow += (magnitude - _slow) * 0.02;
    _fast += (magnitude - _fast) * 0.3;
    final d = _fast - _slow;
    if (!_above && d > threshold) {
      _above = true;
    } else if (_above && d < 0) {
      _above = false;
      if (_last == null || t.difference(_last!) >= minGap) {
        _last = t;
        return true;
      }
    }
    return false;
  }
}

/// Navegación a estima a pie: desde la última posición buena del GPS, cada
/// paso avanza [stepLength] metros en el rumbo de la brújula.
///
/// La longitud del paso se calibra sola con el GPS (distancia entre dos
/// posiciones buenas / pasos dados entre ellas). El error crece con lo andado
/// (~8 % de la distancia): sirve para unos cientos de metros o pocos
/// kilómetros, no para un día entero.
class DeadReckoning {
  DeadReckoning({this.stepLength = 0.72});

  double stepLength;
  GeoPoint? position;
  double _baseAccuracy = 20;
  double walkedM = 0;

  GeoPoint? _calFrom;
  int _calSteps = 0;

  /// Precisión del GPS necesaria para anclar o calibrar.
  static const goodFixM = 25.0;

  /// Error que se añade por metro andado.
  static const driftPerM = 0.08;

  double get accuracyM => _baseAccuracy + driftPerM * walkedM;

  /// Una posición del GPS: si es buena, ancla y calibra el paso.
  void anchor(GeoPoint p, double accuracyM) {
    if (accuracyM > goodFixM) return;
    if (_calFrom != null && _calSteps >= 40) {
      final d = Geo.distanceM(_calFrom!, p);
      if (d >= 30) stepLength = (d / _calSteps).clamp(0.45, 1.0);
    }
    if (_calFrom == null || _calSteps >= 40) {
      _calFrom = p;
      _calSteps = 0;
    }
    position = p;
    _baseAccuracy = accuracyM;
    walkedM = 0;
  }

  /// Un paso en el rumbo [headingDeg] (norte geográfico). Null sin ancla.
  GeoPoint? step(double headingDeg) {
    final p = position;
    if (p == null) return null;
    _calSteps++;
    walkedM += stepLength;
    return position = Geo.destination(p, stepLength, headingDeg);
  }
}
