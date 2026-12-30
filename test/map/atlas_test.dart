import 'dart:io';
import 'dart:typed_data';

import 'package:centinela/app/map/street_tile.dart';
import 'package:centinela/core/atlas.dart';
import 'package:centinela/core/ca_extra.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/geo_files.dart';
import 'package:centinela/core/imagery.dart';
import 'package:centinela/modules/navigation/track.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final book = AerialBook.parse(File('assets/mapa/fuentes.json').readAsStringSync());
  final streets = Streets.source('https://tiles.openfreemap.org/planet/v/{z}/{x}/{y}.pbf');

  test('cada ciudad, con la foto de su sitio', () {
    const where = {
      'be-vl': [GeoPoint(50.8467, 4.3525), GeoPoint(51.0536, 3.725), GeoPoint(51.2194, 4.4025), GeoPoint(51.2300, 2.9150)],
      'be-wa': [GeoPoint(50.465, 4.865), GeoPoint(50.6326, 5.5797), GeoPoint(50.4108, 4.4446)],
      'nl': [GeoPoint(52.373, 4.893)],
      'lu': [GeoPoint(49.611, 6.131)],
      'fr': [GeoPoint(50.637, 3.063), GeoPoint(41.92, 8.738), GeoPoint(43.296, 5.37)],
      'es': [GeoPoint(40.417, -3.703), GeoPoint(28.12, -15.43), GeoPoint(39.57, 2.65), GeoPoint(36.53, -6.29), GeoPoint(43.37, -8.4)],
      'de-nw': [GeoPoint(50.776, 6.084)],
      'ch': [GeoPoint(46.948, 7.447)],
    };
    for (final MapEntry(key: id, value: points) in where.entries) {
      for (final p in points) {
        expect(book.at(p)?.id, id, reason: '$p');
      }
    }
    // Sin foto oficial abierta: se dice y se ve el satélite.
    expect(book.at(const GeoPoint(41.9, 12.5)), isNull);
  });

  test('en la frontera de Flandes y Valonia salen las dos fotos', () {
    final ids = book.touching(GeoBox.around(const GeoPoint(50.733, 4.38), 6000)).map((s) => s.id);
    expect(ids, containsAll(['be-vl', 'be-wa']));
  });

  test('las direcciones: WMS con su caja, y filas contadas desde el sur', () {
    final vl = book.byId('be-vl')!.tiles.url(1, 1, 0);
    expect(vl, contains('BBOX=0.0000,0.0000,20037508.3428,20037508.3428'));
    expect(vl, startsWith('https://geo.api.vlaanderen.be/'));
    expect(book.byId('es')!.tiles.url(3, 2, 1), endsWith('/3/2/6.jpeg'));
    for (final s in book.sources) {
      expect(s.tiles.url(18, 1, 1), isNot(contains('{')), reason: s.id);
      expect(s.template, startsWith('https://'));
      expect(s.credit, isNotEmpty);
      expect(s.licence, isNotEmpty);
    }
  });

  test('en Bélgica hay foto de reserva, con su autor', () {
    for (final id in ['be-vl', 'be-wa']) {
      final s = book.byId(id)!;
      expect(s.tiles.fallback!.url(16, 1, 1), allOf(startsWith('https://wms.ngi.be/'), isNot(contains('{'))));
      expect(s.credits, contains('IGN/NGI'));
      expect(s.tiles.fallback!.id, isNot(id));
    }
    expect(book.byId('fr')!.tiles.fallback, isNull);
  });

  test('el certificado que Valonia no envía se puede leer', () {
    expect(ExtraCa.context, isNotNull);
  });

  test('una zona de 5 km: lo que hay que bajar y lo que pesa', () {
    final box = GeoBox.around(const GeoPoint(50.465, 4.865), 5000);
    expect(box.widthM, closeTo(5000, 60));
    final max = MapPlan(book, box, MapDetail.max, streets: streets);
    final high = MapPlan(book, box, MapDetail.high, streets: streets);
    expect(max.tooBig, isFalse);
    expect(max.aerial.single.id, 'be-wa');
    // Valonia sirve teselas de 512: su zoom 18 es el 19 de una de 256.
    expect(max.jobs.where((j) => j.src.id == 'be-wa').map((j) => j.z).reduce((a, b) => a > b ? a : b), 18);
    expect(max.bytes >> 20, inInclusiveRange(120, 320));
    expect(high.bytes, lessThan(max.bytes ~/ 2.5));
    // Las calles, dentro de lo que permite OpenFreeMap.
    expect(max.jobs.where((j) => j.src.id == Streets.id).length, lessThan(Streets.maxTiles));
    // Sin repetir ninguna.
    expect({for (final j in max.jobs) '${j.src.id}/${j.z}/${j.x}/${j.y}'}.length, max.jobs.length);
  });

  test('medio país de golpe, no', () {
    expect(MapPlan(book, GeoBox.around(const GeoPoint(50.5, 4.6), 20000), MapDetail.max).tooBig, isTrue);
    expect(MapPlan(book, GeoBox.around(const GeoPoint(50.5, 4.6), 20000), MapDetail.high).tooBig, isFalse);
  });

  test('zonas: dentro, fuera y cuánto miden', () {
    final c = Areas.circle(const GeoPoint(50.85, 4.35), 100);
    expect(Areas.m2(c), closeTo(31000, 700));
    expect(Areas.contains(c, const GeoPoint(50.85, 4.35)), isTrue);
    expect(Areas.contains(c, const GeoPoint(50.852, 4.35)), isFalse);
    expect(Areas.text(31000), '3,1 ha');
    expect(Areas.text(900), '900 m²');
    expect(Areas.text(2500000), '2,5 km²');
  });

  test('calles: carreteras, nombres y sitios útiles', () {
    final t = StreetTile.read(File('test/fixtures/calles_mini.pbf.gz').readAsBytesSync(), 14, 8390, 5496);
    expect(t.roads[RoadClass.main]!.length, 1, reason: 'el túnel no se pinta');
    expect(t.roads[RoadClass.street]!.length, 1);
    expect(t.roads[RoadClass.path]!.length, 1);
    expect(t.names.single.text, 'Rue Haute');
    expect(t.names.single.x, closeTo(.5, .01));
    expect(t.towns.single.text, 'Ixelas');
    // La marquesina del autobús no es un refugio.
    expect({for (final p in t.places) p.name: p.kind}, {
      'Pharmacie du Midi': WaypointKind.health,
      'Agua potable': WaypointKind.water,
      'Colruyt': WaypointKind.food,
    });
    final p = t.places.first.point;
    expect(p.lat, closeTo(50.84, .03));
    expect(p.lon, closeTo(4.36, .02));
  });

  test('una tesela cortada no rompe el mapa entero', () {
    final b = gzip.decode(File('test/fixtures/calles_mini.pbf.gz').readAsBytesSync());
    expect(() => StreetTile.read(Uint8List.fromList(b.sublist(0, 200)), 14, 1, 1), throwsFormatException);
  });

  test('la versión del planeta solo de su servidor', () {
    expect(Streets.templateOf('{"tiles":["https://tiles.openfreemap.org/planet/x/{z}/{x}/{y}.pbf"]}'), isNotNull);
    expect(Streets.templateOf('{"tiles":["https://otro.example/{z}/{x}/{y}.pbf"]}'), isNull);
    expect(Streets.templateOf('no es json'), isNull);
  });

  test('marcas y zonas: se guardan y vuelven iguales', () {
    final z = MapZone(
      id: 'a',
      kind: WaypointKind.food,
      name: 'Huerto',
      ring: const [GeoPoint(50.1, 4.1), GeoPoint(50.2, 4.1), GeoPoint(50.2, 4.2)],
      at: DateTime(2026),
      note: 'Llave bajo la maceta',
    );
    final w = Waypoint(id: 'b', kind: WaypointKind.friend, name: 'Ana', point: const GeoPoint(50.3, 4.3), at: DateTime(2026), note: '3.º B');
    final back = NavCodec.decodeZones(NavCodec.encodeZones([z])).single;
    expect((back.id, back.kind, back.name, back.note), ('a', WaypointKind.food, 'Huerto', 'Llave bajo la maceta'));
    expect(back.ring, z.ring);
    final wb = NavCodec.decodeWaypoints(NavCodec.encodeWaypoints([w])).single;
    expect((wb.kind, wb.note), (WaypointKind.friend, '3.º B'));
    expect(NavCodec.decodeZones('roto'), isEmpty);

    // De un Centinela a otro, por GeoJSON.
    final text = GeoFiles.geoJson([w], [z]);
    final p = GeoFiles.readPoints(text).single;
    expect((p.name, p.kind, p.note), ('Ana', WaypointKind.friend, '3.º B'));
    final q = GeoFiles.readZones(text).single;
    expect((q.name, q.kind, q.note, q.ring.length), ('Huerto', WaypointKind.food, 'Llave bajo la maceta', 3));
    expect(GeoFiles.readZones('<gpx/>'), isEmpty);
  });

  test('el fondo es el de licencia abierta', () {
    expect(EoxCloudless.open.template, contains('s2cloudless_3857'));
    expect(EoxCloudless.open.attribution, contains('2016'));
  });
}
