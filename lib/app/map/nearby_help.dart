import '../../core/geo.dart';
import 'world_map.dart';

/// El sitio de ayuda más cercano de un tipo (hospital, farmacia…), visto desde aquí.
class NearbyHelp {
  const NearbyHelp(this.point, this.distanceM, this.bearingDeg);
  final MapPoint point;
  final double distanceM;
  final double bearingDeg;

  String get kindName => kindNames[point.kind] ?? 'Ayuda';

  /// "4,2 km al NE"
  String get where => '${Geo.formatDistance(distanceM)} al ${Geo.compass(bearingDeg)}';

  static const kindNames = {
    MapKind.hospital: 'Hospital',
    MapKind.health: 'Centro de salud',
    MapKind.pharmacy: 'Farmacia',
    MapKind.police: 'Policía',
    MapKind.fire: 'Bomberos',
  };

  /// Más lejos de esto no se sugiere nada: en línea recta ya no dice gran cosa.
  static const maxKm = 80.0;

  /// El más cercano de cada tipo, en orden de urgencia (hospital primero).
  /// Los paquetes de zona llevan estos puntos; sin paquete de tu zona, lista vacía.
  static List<NearbyHelp> nearest(Iterable<WorldMap> maps, GeoPoint here) {
    final best = <int, NearbyHelp>{};
    for (final m in maps) {
      for (final p in m.emergencyPoints) {
        final d = Geo.distanceM(here, p.point);
        if (d > maxKm * 1000) continue;
        final prev = best[p.kind];
        if (prev == null || d < prev.distanceM) best[p.kind] = NearbyHelp(p, d, Geo.bearingDeg(here, p.point));
      }
    }
    return [
      for (final k in kindNames.keys)
        if (best[k] != null) best[k]!,
    ];
  }
}
