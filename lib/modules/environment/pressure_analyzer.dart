import '../../core/math.dart';

/// Lógica pura: convierte lecturas de presión en tendencia a 3 h.
///
/// Agrega a 1 muestra por minuto y conserva 3 h. Una caída de ≥3 hPa/3 h
/// es el umbral meteorológico clásico de empeoramiento del tiempo.
class PressureAnalyzer {
  PressureAnalyzer({this.window = const Duration(hours: 3), this.minData = const Duration(minutes: 30)});

  final Duration window;

  /// Datos mínimos antes de dar una tendencia (evita falsas alarmas al arrancar).
  final Duration minData;

  final _minutes = <TimedValue>[];
  DateTime? _bucketStart;
  double _bucketSum = 0;
  int _bucketCount = 0;

  void add(DateTime at, double hPa) {
    if (hPa < 300 || hPa > 1100) return; // lectura imposible a nivel de superficie
    final start = _bucketStart;
    if (start == null || at.difference(start) >= const Duration(minutes: 1)) {
      _flush();
      _bucketStart = at;
    }
    _bucketSum += hPa;
    _bucketCount++;
  }

  void _flush() {
    final start = _bucketStart;
    if (start == null || _bucketCount == 0) return;
    _minutes.add(TimedValue(start, _bucketSum / _bucketCount));
    _bucketSum = 0;
    _bucketCount = 0;
    final cutoff = start.subtract(window);
    _minutes.removeWhere((p) => p.at.isBefore(cutoff));
  }

  /// (presión actual, cambio por 3 h, minutos cubiertos) o null si faltan datos.
  ({double current, double changePer3h, int windowMinutes})? trend() {
    _flush();
    if (_minutes.length < 2) return null;
    final span = _minutes.last.at.difference(_minutes.first.at);
    if (span < minData) return null;
    final slope = slopePerHour(_minutes);
    if (slope == null) return null;
    return (current: _minutes.last.value, changePer3h: slope * 3, windowMinutes: span.inMinutes);
  }
}
