import 'package:xml/xml.dart';

import 'events.dart';

/// Puntos y caminos en los formatos que entienden las demás apps de mapas:
/// GPX (OsmAnd, Organic Maps, CoMaps, Gaia, Garmin…) y KML (ATAK, Google Earth,
/// OsmAnd). Así un punto marcado aquí se abre allí, y al revés.
abstract final class GeoFiles {
  static const _gpxSym = {
    WaypointKind.camp: 'Campground',
    WaypointKind.water: 'Drinking Water',
    WaypointKind.vehicle: 'Parking Area',
    WaypointKind.shelter: 'Lodging',
    WaypointKind.danger: 'Danger Area',
    WaypointKind.other: 'Waypoint',
  };

  static String _time(DateTime t) => t.toUtc().toIso8601String().replaceFirst(RegExp(r'\.\d+'), '');

  /// GPX 1.1 con los puntos (`wpt`) y, si hay, el camino recorrido (`trk`).
  static String gpx(List<Waypoint> points, {List<GeoPoint> track = const [], DateTime? now}) {
    final b = XmlBuilder()..processing('xml', 'version="1.0" encoding="UTF-8"');
    b.element(
      'gpx',
      attributes: {'version': '1.1', 'creator': 'Centinela', 'xmlns': 'http://www.topografix.com/GPX/1/1'},
      nest: () {
        if (now != null) b.element('metadata', nest: () => b.element('time', nest: _time(now)));
        for (final w in points) {
          b.element(
            'wpt',
            attributes: {'lat': w.point.lat.toStringAsFixed(7), 'lon': w.point.lon.toStringAsFixed(7)},
            nest: () {
              b.element('time', nest: _time(w.at));
              b.element('name', nest: w.name);
              b.element('sym', nest: _gpxSym[w.kind]);
              b.element('type', nest: w.kind.name);
            },
          );
        }
        if (track.length > 1) {
          b.element(
            'trk',
            nest: () {
              b.element('name', nest: 'Camino recorrido');
              b.element(
                'trkseg',
                nest: () {
                  for (final p in track) {
                    b.element('trkpt', attributes: {'lat': p.lat.toStringAsFixed(7), 'lon': p.lon.toStringAsFixed(7)});
                  }
                },
              );
            },
          );
        }
      },
    );
    return b.buildDocument().toXmlString(pretty: true);
  }

  /// KML 2.2: un `Placemark` por punto y una `LineString` con el camino.
  static String kml(List<Waypoint> points, {List<GeoPoint> track = const []}) {
    final b = XmlBuilder()..processing('xml', 'version="1.0" encoding="UTF-8"');
    b.element(
      'kml',
      attributes: {'xmlns': 'http://www.opengis.net/kml/2.2'},
      nest: () => b.element(
        'Document',
        nest: () {
          b.element('name', nest: 'Centinela');
          for (final w in points) {
            b.element(
              'Placemark',
              nest: () {
                b.element('name', nest: w.name);
                b.element('description', nest: w.kind.name);
                b.element('TimeStamp', nest: () => b.element('when', nest: _time(w.at)));
                b.element(
                  'Point',
                  nest: () => b.element(
                    'coordinates',
                    nest: '${w.point.lon.toStringAsFixed(7)},${w.point.lat.toStringAsFixed(7)},0',
                  ),
                );
              },
            );
          }
          if (track.length > 1) {
            b.element(
              'Placemark',
              nest: () {
                b.element('name', nest: 'Camino recorrido');
                b.element(
                  'LineString',
                  nest: () => b.element(
                    'coordinates',
                    nest: track.map((p) => '${p.lon.toStringAsFixed(7)},${p.lat.toStringAsFixed(7)},0').join(' '),
                  ),
                );
              },
            );
          }
        },
      ),
    );
    return b.buildDocument().toXmlString(pretty: true);
  }

  /// Puntos de un GPX (`wpt`) o un KML/KMZ ya descomprimido (`Placemark` con
  /// `Point`). Ignora rutas y caminos. Lanza [FormatException] si no es ninguno.
  static List<({String name, GeoPoint point, WaypointKind kind})> readPoints(String text) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(text);
    } on Object {
      throw const FormatException('No es un archivo GPX ni KML');
    }
    final root = doc.rootElement.localName;
    final out = <({String name, GeoPoint point, WaypointKind kind})>[];
    String? child(XmlElement e, String name) =>
        e.childElements.where((c) => c.localName == name).firstOrNull?.innerText.trim();
    if (root == 'gpx') {
      for (final w in doc.findAllElements('wpt', namespaceUri: '*')) {
        final lat = double.tryParse(w.getAttribute('lat') ?? ''), lon = double.tryParse(w.getAttribute('lon') ?? '');
        if (lat == null || lon == null || lat.abs() > 90 || lon.abs() > 180) continue;
        final name = child(w, 'name') ?? '';
        out.add((name: name, point: GeoPoint(lat, lon), kind: _kindOf(child(w, 'type'), child(w, 'sym'), name)));
      }
    } else if (root == 'kml') {
      for (final pm in doc.findAllElements('Placemark', namespaceUri: '*')) {
        final c = pm
            .findAllElements('Point', namespaceUri: '*')
            .firstOrNull
            ?.findAllElements('coordinates', namespaceUri: '*')
            .firstOrNull;
        if (c == null) continue;
        final parts = c.innerText.trim().split(',');
        if (parts.length < 2) continue;
        final lon = double.tryParse(parts[0].trim()), lat = double.tryParse(parts[1].trim());
        if (lat == null || lon == null || lat.abs() > 90 || lon.abs() > 180) continue;
        final name = child(pm, 'name') ?? '';
        out.add((name: name, point: GeoPoint(lat, lon), kind: _kindOf(child(pm, 'description'), null, name)));
      }
    } else {
      throw const FormatException('No es un archivo GPX ni KML');
    }
    return out;
  }

  /// El tipo: el nuestro si el archivo es de Centinela; si no, por el símbolo o
  /// el nombre («Fuente», «Water»…). Un campamento importado entra como punto:
  /// solo hay uno y es el tuyo.
  static WaypointKind _kindOf(String? type, String? sym, String name) {
    final ours = WaypointKind.values.where((k) => k.name == type).firstOrNull;
    if (ours != null && ours != WaypointKind.camp) return ours;
    final t = '${sym ?? ''} $name'.toLowerCase();
    if (RegExp(r'water|agua|fuente|manantial|spring|font').hasMatch(t)) return WaypointKind.water;
    if (RegExp(r'shelter|refugio|lodging|hut|cueva|cave|cabaña').hasMatch(t)) return WaypointKind.shelter;
    if (RegExp(r'danger|peligro|hazard').hasMatch(t)) return WaypointKind.danger;
    if (RegExp(r'parking|car|coche|vehículo|vehiculo').hasMatch(t)) return WaypointKind.vehicle;
    return WaypointKind.other;
  }
}
