import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Lógica pura: convierte avistamientos Bluetooth (id, RSSI) en
/// "algo está a ~X m y se acerca / no se acerca".
///
/// El RSSI es ruidoso: se suaviza con media exponencial y solo se declara
/// "acercándose" si sube de forma sostenida. La distancia es orientativa.
class ProximityTracker {
  ProximityTracker({
    String? salt,
    this.smoothing = 0.3,
    this.approachWindow = const Duration(seconds: 20),
    this.approachDeltaDb = 6,
    this.forgetAfter = const Duration(seconds: 60),
    this.minEmitInterval = const Duration(seconds: 2),
    this.rssiAt1m = -59,
    this.pathLossExponent = 2.5,
  }) : _salt = salt ?? _randomSalt();

  final double smoothing;
  final Duration approachWindow;
  final double approachDeltaDb;
  final Duration forgetAfter;
  final Duration minEmitInterval;

  /// RSSI típico a 1 m de un móvil (dBm).
  final double rssiAt1m;

  /// 2 = espacio libre; 2,5–3 = exterior con obstáculos.
  final double pathLossExponent;

  final String _salt;
  final _tracks = <String, _Track>{};

  int get trackedCount => _tracks.length;

  /// Registra un avistamiento. Devuelve una lectura si toca emitir.
  ProximityReading? observe(String deviceId, int rssi, DateTime at, {String? name}) {
    _tracks.removeWhere((_, t) => at.difference(t.lastSeen) > forgetAfter);
    final t = _tracks.putIfAbsent(deviceId, () => _Track(rssi.toDouble()));
    t.smoothed = t.smoothed + smoothing * (rssi - t.smoothed);
    t.lastSeen = at;
    t.history.add((at: at, rssi: t.smoothed));
    t.history.removeWhere((h) => at.difference(h.at) > approachWindow);

    final last = t.lastEmit;
    if (last != null && at.difference(last) < minEmitInterval) return null;
    t.lastEmit = at;

    final oldest = t.history.first;
    final enoughHistory = at.difference(oldest.at) >= approachWindow * 0.5;
    final approaching = enoughHistory && (t.smoothed - oldest.rssi) >= approachDeltaDb;
    return ProximityReading(
      key: anonymize(deviceId),
      rssi: t.smoothed.round(),
      distanceM: distanceFromRssi(t.smoothed),
      approaching: approaching,
      label: name,
    );
  }

  /// Modelo log-distancia: d = 10^((RSSI@1m − RSSI) / (10·n)).
  double distanceFromRssi(double rssi) => pow(10, (rssiAt1m - rssi) / (10 * pathLossExponent)).toDouble();

  /// Nunca se guarda ni se muestra el identificador real del dispositivo.
  String anonymize(String deviceId) => sha256.convert(utf8.encode('$_salt|$deviceId')).toString().substring(0, 8);

  static String _randomSalt() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }
}

class ProximityReading {
  const ProximityReading({
    required this.key,
    required this.rssi,
    required this.distanceM,
    required this.approaching,
    this.label,
  });
  final String key;
  final int rssi;
  final double distanceM;
  final bool approaching;
  final String? label;
}

class _Track {
  _Track(this.smoothed);
  double smoothed;
  DateTime lastSeen = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? lastEmit;
  final history = <({DateTime at, double rssi})>[];
}
