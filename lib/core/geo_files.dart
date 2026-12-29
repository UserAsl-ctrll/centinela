import 'dart:convert';

import 'package:xml/xml.dart';

import 'events.dart';

/// Un sitio leído de un archivo.
typedef GeoMark = ({String name, GeoPoint point, WaypointKind kind, String note});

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
    WaypointKind.home: 'Residence',
    WaypointKind.meeting: 'Flag, Blue',
    WaypointKind.friend: 'Residence',
    WaypointKind.food: 'Shopping Center',
    WaypointKind.health: 'Medical Facility',
    WaypointKind.emergency: 'Danger Area',
    WaypointKind.supplies: 'Building',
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

  /// Puntos y zonas en GeoJSON: lo que se pasa de un Centinela a otro (y lo
  /// abre cualquier programa de mapas).
  static String geoJson(List<Waypoint> points, List<MapZone> zones) => const JsonEncoder.withIndent(' ').convert({
    'type': 'FeatureCollection',
    'features': [
      for (final w in points)
        {
          'type': 'Feature',
          'properties': {'name': w.name, 'type': w.kind.name, if (w.note.isNotEmpty) 'note': w.note},
          'geometry': {
            'type': 'Point',
            'coordinates': [_deg(w.point.lon), _deg(w.point.lat)],
          },
        },
      for (final z in zones)
        {
          'type': 'Feature',
          'properties': {'name': z.name, 'type': z.kind.name, if (z.note.isNotEmpty) 'note': z.note},
          'geometry': {
            'type': 'Polygon',
            'coordinates': [
              [
                for (final p in [...z.ring, z.ring.first]) [_deg(p.lon), _deg(p.lat)],
              ],
            ],
          },
        },
    ],
  });

  static double _deg(double v) => (v * 1e6).round() / 1e6;

  /// Las zonas de un GeoJSON (polígonos; sin agujeros). Lista vacía si no trae
  /// o si no es un GeoJSON.
  static List<({String name, String note, List<GeoPoint> ring, WaypointKind kind})> readZones(String text) {
    final out = <({String name, String note, List<GeoPoint> ring, WaypointKind kind})>[];
    final Object? root;
    try {
      root = jsonDecode(text);
    } on FormatException {
      return out;
    }
    final features = root is Map && root['features'] is List ? root['features'] as List : [root];
    for (final f in features) {
      if (f is! Map) continue;
      final g = f['geometry'], p = f['properties'] is Map ? f['properties'] as Map : const <String, Object?>{};
      if (g is! Map || g['type'] != 'Polygon') continue;
      final outer = g['coordinates'] is List && (g['coordinates'] as List).isNotEmpty ? (g['coordinates'] as List).first : null;
      if (outer is! List) continue;
      final ring = <GeoPoint>[
        for (final c in outer.take(500))
          if (c is List && c.length > 1 && c[0] is num && c[1] is num && (c[1] as num).abs() <= 90 && (c[0] as num).abs() <= 180)
            GeoPoint((c[1] as num).toDouble(), (c[0] as num).toDouble()),
      ];
      if (ring.length > 1 && ring.first == ring.last) ring.removeLast();
      if (ring.length < 3) continue;
      final name = '${p['name'] ?? p['nombre'] ?? ''}'.trim();
      final type = p['type'] is String ? p['type'] as String : null;
      out.add((name: name, note: '${p['note'] ?? ''}'.trim(), ring: ring, kind: _kindOf(type, null, name)));
    }
    return out;
  }

  /// Puntos de un GPX (`wpt`), un KML/KMZ ya descomprimido (`Placemark` con
  /// `Point`) o un GeoJSON (`Point` y `MultiPoint`: posiciones, objetivos,
  /// datos tácticos de otras apps). Ignora rutas y caminos. Lanza
  /// [FormatException] si no es ninguno.
  static List<GeoMark> readPoints(String text) {
    final trimmed = text.trimLeft();
    if (trimmed.startsWith('{')) return _geoJsonPoints(trimmed);
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(text);
    } on Object {
      throw const FormatException('No es un archivo GPX ni KML');
    }
    final root = doc.rootElement.localName;
    final out = <GeoMark>[];
    String? child(XmlElement e, String name) =>
        e.childElements.where((c) => c.localName == name).firstOrNull?.innerText.trim();
    if (root == 'gpx') {
      for (final w in doc.findAllElements('wpt', namespaceUri: '*')) {
        final lat = double.tryParse(w.getAttribute('lat') ?? ''), lon = double.tryParse(w.getAttribute('lon') ?? '');
        if (lat == null || lon == null || lat.abs() > 90 || lon.abs() > 180) continue;
        final name = child(w, 'name') ?? '';
        out.add((name: name, point: GeoPoint(lat, lon), kind: _kindOf(child(w, 'type'), child(w, 'sym'), name), note: ''));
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
        out.add((name: name, point: GeoPoint(lat, lon), kind: _kindOf(child(pm, 'description'), null, name), note: ''));
      }
    } else {
      throw const FormatException('No es un archivo GPX ni KML');
    }
    return out;
  }

  /// GeoJSON (RFC 7946): FeatureCollection, Feature o geometría suelta.
  /// Nombre en `name`, `title` o `nombre`; tipo en `type` (si es nuestro),
  /// `marker-symbol` o el propio nombre.
  static List<GeoMark> _geoJsonPoints(String text) {
    final Object? root;
    try {
      root = jsonDecode(text);
    } on FormatException {
      throw const FormatException('No es un archivo GeoJSON válido');
    }
    if (root is! Map || root['type'] is! String) throw const FormatException('No es un archivo GeoJSON válido');
    final out = <GeoMark>[];
    GeoPoint? pos(Object? c) {
      if (c is! List || c.length < 2 || c[0] is! num || c[1] is! num) return null;
      final lon = (c[0] as num).toDouble(), lat = (c[1] as num).toDouble();
      return lat.abs() > 90 || lon.abs() > 180 ? null : GeoPoint(lat, lon);
    }

    void geometry(Object? g, Map<dynamic, dynamic> props) {
      if (g is! Map) return;
      final name = '${props['name'] ?? props['title'] ?? props['nombre'] ?? ''}'.trim();
      final note = props['note'] is String ? (props['note'] as String).trim() : '';
      final sym = props['marker-symbol'] is String ? props['marker-symbol'] as String : null;
      final type = props['type'] is String ? props['type'] as String : null;
      void add(GeoPoint? p) {
        if (p != null) out.add((name: name, point: p, kind: _kindOf(type, sym, name), note: note));
      }

      switch (g['type']) {
        case 'Point':
          add(pos(g['coordinates']));
        case 'MultiPoint':
          if (g['coordinates'] case final List cs) {
            for (final c in cs) {
              add(pos(c));
            }
          }
        case 'GeometryCollection':
          if (g['geometries'] case final List gs) {
            for (final x in gs) {
              geometry(x, props);
            }
          }
      }
    }

    void feature(Object? f) {
      if (f is! Map) return;
      geometry(f['geometry'], f['properties'] is Map ? f['properties'] as Map : const {});
    }

    switch (root['type']) {
      case 'FeatureCollection':
        if (root['features'] case final List fs) fs.forEach(feature);
      case 'Feature':
        feature(root);
      default:
        geometry(root, const {});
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
    if (RegExp(r'food|comida|supermercado|tienda').hasMatch(t)) return WaypointKind.food;
    if (RegExp(r'hospital|farmacia|pharmacy|medical').hasMatch(t)) return WaypointKind.health;
    if (RegExp(r'parking|car|coche|vehículo|vehiculo').hasMatch(t)) return WaypointKind.vehicle;
    return WaypointKind.other;
  }
}
