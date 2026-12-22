import 'package:centinela/core/events.dart';
import 'package:centinela/core/geo_files.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final at = DateTime.utc(2026, 12, 22, 9, 30);
  final points = [
    Waypoint(id: 'a', kind: WaypointKind.camp, name: 'Campamento', point: const GeoPoint(36.79, -2.09), at: at),
    Waypoint(id: 'b', kind: WaypointKind.water, name: 'Fuente <del> cerro', point: const GeoPoint(36.8, -2.1), at: at),
    Waypoint(id: 'c', kind: WaypointKind.danger, name: 'Cortado', point: const GeoPoint(36.81, -2.11), at: at),
  ];
  const track = [GeoPoint(36.79, -2.09), GeoPoint(36.795, -2.095), GeoPoint(36.8, -2.1)];

  test('GPX: ida y vuelta, con el camino como trk', () {
    final text = GeoFiles.gpx(points, track: track, now: at);
    expect(text, contains('<trkpt lat="36.7950000" lon="-2.0950000"/>'));
    expect(text, contains('Fuente &lt;del>'), reason: text); // los nombres se escapan
    final back = GeoFiles.readPoints(text);
    expect(back.map((p) => p.name), ['Campamento', 'Fuente <del> cerro', 'Cortado']);
    expect(back[1].point, points[1].point);
    // El campamento importado entra como punto: solo hay uno, el tuyo.
    expect(back.map((p) => p.kind), [WaypointKind.other, WaypointKind.water, WaypointKind.danger]);
  });

  test('KML: ida y vuelta (lon,lat en ese orden)', () {
    final text = GeoFiles.kml(points, track: track);
    expect(text, contains('<coordinates>-2.1000000,36.8000000,0</coordinates>'));
    final back = GeoFiles.readPoints(text);
    expect(back.length, 3);
    expect(back[2].point, points[2].point);
    expect(back[2].kind, WaypointKind.danger);
  });

  test('lee GPX y KML de otras apps (OsmAnd, ATAK)', () {
    const osmand = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="OsmAnd" xmlns="http://www.topografix.com/GPX/1/1">
  <wpt lat="37.0931" lon="-3.3967"><name>Refugio Poqueira</name><sym>Lodging</sym></wpt>
  <wpt lat="37.05" lon="-3.31"><name>Font</name></wpt>
  <wpt lat="200" lon="0"><name>Roto</name></wpt>
</gpx>''';
    final a = GeoFiles.readPoints(osmand);
    expect(a.map((p) => p.kind), [WaypointKind.shelter, WaypointKind.water]);

    const atak = '''<?xml version="1.0" encoding="UTF-8"?>
<kml xmlns="http://www.opengis.net/kml/2.2"><Document><Folder>
  <Placemark><name>PC-1</name><Point><coordinates>-3.31, 37.05 ,2100</coordinates></Point></Placemark>
  <Placemark><name>Ruta</name><LineString><coordinates>-3.3,37 -3.4,37.1</coordinates></LineString></Placemark>
</Folder></Document></kml>''';
    final b = GeoFiles.readPoints(atak);
    expect(b.single.name, 'PC-1');
    expect(b.single.point, const GeoPoint(37.05, -3.31));
  });

  test('GeoJSON: puntos sueltos, colecciones y multipunto; las líneas no', () {
    const geojson = '''{"type":"FeatureCollection","features":[
  {"type":"Feature","properties":{"name":"Fuente del Collado"},"geometry":{"type":"Point","coordinates":[-3.31,37.05,2100]}},
  {"type":"Feature","properties":{"title":"PC-2","marker-symbol":"danger"},"geometry":{"type":"Point","coordinates":[-3.32,37.06]}},
  {"type":"Feature","properties":{},"geometry":{"type":"MultiPoint","coordinates":[[-3.1,37.1],[-3.2,37.2],[500,0]]}},
  {"type":"Feature","properties":{"name":"Ruta"},"geometry":{"type":"LineString","coordinates":[[-3.3,37],[-3.4,37.1]]}}
]}''';
    final a = GeoFiles.readPoints(geojson);
    expect(a.map((p) => p.name), ['Fuente del Collado', 'PC-2', '', '']);
    expect(a.map((p) => p.kind), [WaypointKind.water, WaypointKind.danger, WaypointKind.other, WaypointKind.other]);
    expect(a.first.point, const GeoPoint(37.05, -3.31)); // GeoJSON va lon, lat
    final one = GeoFiles.readPoints('{"type":"Point","coordinates":[2.1,41.4]}');
    expect(one.single.point, const GeoPoint(41.4, 2.1));
    expect(() => GeoFiles.readPoints('{"hola":1}'), throwsFormatException);
    expect(() => GeoFiles.readPoints('{roto'), throwsFormatException);
  });

  test('lo que no es GPX, KML ni GeoJSON se rechaza', () {
    expect(() => GeoFiles.readPoints('hola'), throwsFormatException);
    expect(() => GeoFiles.readPoints('<html></html>'), throwsFormatException);
  });
}
