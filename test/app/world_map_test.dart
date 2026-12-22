import 'dart:io';

import 'package:centinela/app/map/world_map.dart';
import 'package:centinela/core/geo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final bytes = File('assets/map/world.cwm').readAsBytesSync();
  final map = WorldMap.parse(bytes);

  bool land(double lat, double lon, {double zoom = 20}) {
    final (x, y) = Geo.toMercator(GeoPoint(lat, lon));
    return map.isLand(x, y, zoom: zoom);
  }

  test('el mapa del mundo cabe en menos de 1,5 MB', () {
    expect(bytes.length, lessThan(1500 * 1024));
    expect(map.tilesets.length, 4);
  });

  test('elige el nivel de detalle por zoom y tipo de capa', () {
    expect(map.tilesetFor(MapKind.land, 1)!.tileZ, 0);
    expect(map.tilesetFor(MapKind.land, 4)!.tileZ, 3);
    expect(map.tilesetFor(MapKind.land, 12)!.tileZ, 6);
    expect(map.tilesetFor(MapKind.lake, 12)!.tileZ, 3); // los lagos no tienen nivel 1:10M
    expect(map.tilesetFor(MapKind.place, 0), isNotNull);
  });

  for (final zoom in [1.0, 4.0, 12.0]) {
    test('tierra y agua donde tocan (zoom $zoom)', () {
      expect(land(40.4168, -3.7038, zoom: zoom), isTrue, reason: 'Madrid');
      expect(land(-33.87, 151.0, zoom: zoom), isTrue, reason: 'Sídney');
      expect(land(35.0, -40.0, zoom: zoom), isFalse, reason: 'Atlántico');
      expect(land(-10.0, -140.0, zoom: zoom), isFalse, reason: 'Pacífico');
    });
  }

  test('los lagos son agua aunque estén dentro de un continente', () {
    expect(land(-1.0, 33.0, zoom: 4), isFalse, reason: 'lago Victoria');
    expect(land(-1.0, 36.8, zoom: 4), isTrue, reason: 'Nairobi');
  });

  test('las costas de detalle separan bien Gibraltar (14 km de estrecho)', () {
    expect(land(36.14, -5.35, zoom: 12), isTrue, reason: 'Gibraltar');
    expect(land(35.96, -5.50, zoom: 12), isFalse, reason: 'mitad del estrecho');
    expect(land(35.78, -5.81, zoom: 12), isTrue, reason: 'Tánger');
  });

  test('ciudades con nombre', () {
    final set = map.tilesetFor(MapKind.place, 5)!;
    final names = <String>{};
    for (var x = 0; x < set.tilesPerSide; x++) {
      for (var y = 0; y < set.tilesPerSide; y++) {
        names.addAll(set.tile(x, y)?.places.map((p) => p.name) ?? const []);
      }
    }
    expect(names.length, greaterThan(7000));
    // En español (NAME_ES de Natural Earth).
    expect(names, containsAll(['Madrid', 'Tokio', 'São Paulo', 'Reikiavik', 'Moscú', 'El Cairo', 'Pekín']));
    expect(names, isNot(contains('Moscow')));
  });
}
