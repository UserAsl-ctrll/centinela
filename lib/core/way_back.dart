/// Volver por donde viniste, sin mapa: solo hace falta el camino grabado y
/// saber dónde estás. Puro: se prueba solo.
library;

import 'geo.dart';

/// Hacia dónde andar ahora mismo para deshacer el camino.
class WayBackStep {
  const WayBackStep({required this.next, required this.leftM, required this.offM, required this.arrived});

  /// El punto del camino al que apuntar.
  final GeoPoint next;

  /// Lo que queda de camino hasta el principio, en metros.
  final double leftM;

  /// A cuánto estás del camino.
  final double offM;
  final bool arrived;

  /// Te has salido: primero hay que volver al camino.
  bool get off => offM > WayBack.offTrackM;
}

abstract final class WayBack {
  /// Se apunta un poco por delante: a un punto pegado a ti la flecha bailaría
  /// con el error del GPS.
  static const aheadM = 40.0;
  static const offTrackM = 60.0;
  static const arrivedM = 20.0;

  /// Null si no hay camino que deshacer.
  static WayBackStep? next(List<GeoPoint> track, GeoPoint here) {
    if (track.length < 2) return null;
    var i = 0;
    var off = double.infinity;
    for (final (k, p) in track.indexed) {
      final d = Geo.distanceM(here, p);
      if (d < off) {
        off = d;
        i = k;
      }
    }
    var left = off;
    for (var k = i; k > 0; k--) {
      left += Geo.distanceM(track[k], track[k - 1]);
    }
    if (off > offTrackM) return WayBackStep(next: track[i], leftM: left, offM: off, arrived: false);
    var target = i;
    while (target > 0 && Geo.distanceM(here, track[target]) < aheadM) {
      target--;
    }
    return WayBackStep(
      next: track[target],
      leftM: left,
      offM: off,
      arrived: Geo.distanceM(here, track.first) <= arrivedM,
    );
  }
}
