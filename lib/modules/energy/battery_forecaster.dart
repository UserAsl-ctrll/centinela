import '../../core/math.dart';

/// Lógica pura: estima cuánto dura la batería al ritmo actual.
class BatteryForecaster {
  BatteryForecaster({this.window = const Duration(minutes: 60), this.minData = const Duration(minutes: 10)});

  final Duration window;
  final Duration minData;
  static const emptyLevel = 5;

  final _samples = <TimedValue>[];

  void add(DateTime at, int level, {required bool charging}) {
    // Al cargar, el historial de descarga deja de valer.
    if (charging) {
      _samples.clear();
      return;
    }
    _samples.add(TimedValue(at, level.toDouble()));
    final cutoff = at.subtract(window);
    _samples.removeWhere((s) => s.at.isBefore(cutoff));
  }

  /// (% por hora de descarga, minutos hasta el 5 %) o null si faltan datos.
  ({double percentPerHour, int? minutesToEmpty})? forecast() {
    if (_samples.length < 2) return null;
    if (_samples.last.at.difference(_samples.first.at) < minData) return null;
    final slope = slopePerHour(_samples);
    if (slope == null) return null;
    final drain = -slope;
    if (drain <= 0.1) return (percentPerHour: drain, minutesToEmpty: null);
    final remaining = _samples.last.value - emptyLevel;
    final minutes = remaining <= 0 ? 0 : (remaining / drain * 60).round();
    return (percentPerHour: drain, minutesToEmpty: minutes);
  }
}
