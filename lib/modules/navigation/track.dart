import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../../core/events.dart';
import '../../core/geo.dart';

/// Graba el camino recorrido ("miguitas de pan"). Puro: sin GPS ni disco.
///
/// - Ignora lecturas imprecisas (> [maxAccuracyM]).
/// - Solo añade un punto al moverse al menos [minStepM] (o el error del GPS,
///   si es mayor): estar quieto no llena el camino de ruido.
/// - Con más de [maxPoints], quita uno de cada dos: la forma se mantiene y la
///   memoria queda acotada (5000 puntos ≈ 40 KB).
class TrackRecorder {
  TrackRecorder({
    this.minStepM = 10,
    this.maxAccuracyM = 30,
    this.maxPoints = 5000,
    List<GeoPoint> initial = const [],
    double initialLengthM = 0,
  }) : _pts = List.of(initial),
       _lengthM = initialLengthM;

  final double minStepM;
  final double maxAccuracyM;
  final int maxPoints;
  final List<GeoPoint> _pts;
  double _lengthM;

  List<GeoPoint> get points => List.unmodifiable(_pts);

  /// Distancia andada (m), aunque se aclaren puntos.
  double get lengthM => _lengthM;

  /// true si el punto entra en el camino.
  bool add(GeoPoint p, double accuracyM) {
    if (accuracyM > maxAccuracyM) return false;
    if (_pts.isNotEmpty) {
      final d = Geo.distanceM(_pts.last, p);
      if (d < max(minStepM, accuracyM)) return false;
      _lengthM += d;
    }
    _pts.add(p);
    if (_pts.length > maxPoints) _thin();
    return true;
  }

  void _thin() {
    final last = _pts.last;
    final kept = [for (var i = 0; i < _pts.length; i += 2) _pts[i]];
    if (kept.last != last) kept.add(last);
    _pts
      ..clear()
      ..addAll(kept);
  }

  void clear() {
    _pts.clear();
    _lengthM = 0;
  }
}

/// Formatos de guardado compactos. Puros y con tests.
abstract final class NavCodec {
  /// Camino → base64 de enteros de 32 bits (grados × 10⁵ ≈ 1 m de precisión).
  static String encodeTrack(List<GeoPoint> pts, double lengthM) {
    final b = ByteData(4 + pts.length * 8)..setUint32(0, lengthM.round());
    for (var i = 0; i < pts.length; i++) {
      b
        ..setInt32(4 + i * 8, (pts[i].lat * 1e5).round())
        ..setInt32(8 + i * 8, (pts[i].lon * 1e5).round());
    }
    return base64.encode(b.buffer.asUint8List());
  }

  static (List<GeoPoint>, double)? decodeTrack(String s) {
    try {
      final raw = base64.decode(s);
      if (raw.length < 4 || (raw.length - 4) % 8 != 0) return null;
      final b = ByteData.sublistView(raw);
      final pts = [for (var o = 4; o < raw.length; o += 8) GeoPoint(b.getInt32(o) / 1e5, b.getInt32(o + 4) / 1e5)];
      return (pts, b.getUint32(0).toDouble());
    } catch (_) {
      return null;
    }
  }

  static String encodeWaypoints(List<Waypoint> w) => jsonEncode([
    for (final p in w)
      {
        'i': p.id,
        'k': p.kind.name,
        'n': p.name,
        'a': p.point.lat,
        'o': p.point.lon,
        't': p.at.millisecondsSinceEpoch,
        if (p.note.isNotEmpty) 'd': p.note,
      },
  ]);

  static List<Waypoint> decodeWaypoints(String s) {
    try {
      final list = jsonDecode(s) as List;
      return [
        for (final m in list.cast<Map<String, dynamic>>())
          Waypoint(
            id: m['i'] as String,
            kind: WaypointKind.values.where((k) => k.name == m['k']).firstOrNull ?? WaypointKind.other,
            name: m['n'] as String,
            point: GeoPoint((m['a'] as num).toDouble(), (m['o'] as num).toDouble()),
            at: DateTime.fromMillisecondsSinceEpoch(m['t'] as int),
            note: m['d'] as String? ?? '',
          ),
      ];
    } catch (_) {
      return const [];
    }
  }

  static String encodeZones(List<MapZone> z) => jsonEncode([
    for (final p in z)
      {
        'i': p.id,
        'k': p.kind.name,
        'n': p.name,
        'r': [
          for (final q in p.ring) ...[(q.lat * 1e6).round(), (q.lon * 1e6).round()],
        ],
        't': p.at.millisecondsSinceEpoch,
        if (p.note.isNotEmpty) 'd': p.note,
      },
  ]);

  static List<MapZone> decodeZones(String s) {
    try {
      return [
        for (final m in (jsonDecode(s) as List).cast<Map<String, dynamic>>())
          MapZone(
            id: m['i'] as String,
            kind: WaypointKind.values.where((k) => k.name == m['k']).firstOrNull ?? WaypointKind.other,
            name: m['n'] as String,
            ring: _ring((m['r'] as List).cast<num>()),
            at: DateTime.fromMillisecondsSinceEpoch(m['t'] as int),
            note: m['d'] as String? ?? '',
          ),
      ];
    } catch (_) {
      return const [];
    }
  }

  static List<GeoPoint> _ring(List<num> r) => [
    for (var i = 0; i + 1 < r.length; i += 2) GeoPoint(r[i] / 1e6, r[i + 1] / 1e6),
  ];
}
