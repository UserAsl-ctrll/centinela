import '../../core/blackboard.dart';
import '../../core/events.dart';
import '../../core/geo.dart';
import '../../core/saber/here.dart';
import '../screens/guide_screen.dart' show fmtDistance;
import 'map_sheets.dart';
import 'map_tiles.dart';

/// «¿Dónde hay agua cerca?»: lo marcado por la persona y lo del mapa guardado,
/// lo más cercano primero. Funciona sin conexión si la zona está descargada.
Future<HereAnswer> nearAnswer(Blackboard board, WaypointKind kind, {Future<List<NearSpot>> Function(GeoPoint from)? find}) async {
  final from =
      board.latest<LocationFix>()?.point ??
      board.latest<WaypointsChanged>()?.waypoints.where((w) => w.kind == WaypointKind.home).firstOrNull?.point;
  if (from == null) return const HereAnswer(topic: HereTopic.near, title: Here.noFix);
  final found = await (find ?? _find)(from);
  final all = <NearSpot>[
    for (final w in board.latest<WaypointsChanged>()?.waypoints ?? const <Waypoint>[])
      if (w.kind == kind) (kind: kind, name: w.name, what: 'marcado por ti', point: w.point),
    for (final p in found)
      if (p.kind == kind) p,
  ]..sort((a, b) => Geo.distanceM(from, a.point).compareTo(Geo.distanceM(from, b.point)));
  final what = switch (kind) {
    WaypointKind.water => 'agua',
    WaypointKind.health => 'un sitio de salud',
    WaypointKind.emergency => 'policía ni bomberos',
    WaypointKind.shelter => 'un refugio',
    WaypointKind.food => 'comida',
    _ => 'lo que buscas',
  };
  if (all.isEmpty) {
    return HereAnswer(
      topic: HereTopic.near,
      title: 'No encuentro $what cerca',
      note: found.isEmpty
          ? 'No tengo guardado el mapa de esta zona. Descárgalo con internet y te lo diré también sin él.'
          : 'No sale en el mapa a menos de 8 km. Puede haberlo y no estar apuntado: pregunta a la gente de aquí.',
    );
  }
  return HereAnswer(
    topic: HereTopic.near,
    title: 'Lo más cerca, a ${fmtDistance(Geo.distanceM(from, all.first.point))}',
    lines: [
      for (final p in all.take(5))
        HereLine(
          p.name,
          detail: [
            if (p.what != p.name) p.what,
            '${fmtDistance(Geo.distanceM(from, p.point))} al ${Geo.compass(Geo.bearingDeg(from, p.point))}',
          ].join(' · '),
          point: p.point,
        ),
    ],
    note: kind == WaypointKind.water
        ? 'Sale de OpenStreetMap: comprueba que funciona. Si no es agua de red, trátala antes de beber.'
        : 'Sale de OpenStreetMap y en línea recta. Con una emergencia, llama al 112 antes de ir.',
  );
}

typedef NearSpot = ({WaypointKind kind, String name, String what, GeoPoint point});

Future<List<NearSpot>> _find(GeoPoint from) async {
  final tiles = StreetTiles();
  try {
    return [for (final p in await nearestPlaces(tiles, from)) (kind: p.kind, name: p.name, what: p.what, point: p.point)];
  } finally {
    tiles.dispose();
  }
}
