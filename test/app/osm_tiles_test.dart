import 'dart:io';
import 'dart:typed_data';

import 'package:centinela/app/map/mvt.dart';
import 'package:centinela/app/map/offline_areas.dart';
import 'package:centinela/app/map/osm_tiles.dart';
import 'package:centinela/app/map/tile_cache.dart';
import 'package:centinela/app/map/world_map.dart';
import 'package:centinela/core/imagery.dart';
import 'package:flutter_test/flutter_test.dart';

/// Tesela real de OpenFreeMap (OpenStreetMap, ODbL): zoom 12 sobre Chamonix.
Uint8List chamonix() => File('test/fixtures/osm_12_2126_1458.pbf.gz').readAsBytesSync();

void main() {
  test('tesela vectorial: tierra, agua, bosque, caminos, pueblos y cumbres', () {
    final t = Mvt.toMapTile(chamonix(), 12, 2126, 1458);
    expect(t.parts[MapKind.land], hasLength(1));
    for (final k in [MapKind.lake, MapKind.forest, MapKind.bare, MapKind.road, MapKind.minor, MapKind.stream]) {
      expect(t.parts[k], isNotEmpty, reason: 'tipo $k');
    }
    // La zona militar de OpenStreetMap (landuse=military) que hay en la tesela.
    expect(t.parts[MapKind.military], isNotEmpty);
    final names = {for (final p in t.places) p.name};
    expect(names, contains('Chamonix-Mont-Blanc'));
    expect(names, contains('Aiguille du Plan 3673 m'));
    expect(names, isNot(contains('Aiguille du Midi 3842 m'))); // cae en el margen: es de la vecina
    // Todo dentro de la tesela (lo del margen lo pone la vecina).
    for (final p in t.places) {
      expect(p.x, inInclusiveRange(0, Mvt.extent - 1));
      expect(p.y, inInclusiveRange(0, Mvt.extent - 1));
    }
    // Un pueblo grande se escribe antes que una aldea.
    final town = t.places.firstWhere((p) => p.name == 'Chamonix-Mont-Blanc');
    final hamlets = t.places.where((p) => p.kind == MapKind.place && p.minZoom >= 13);
    expect(hamlets, isNotEmpty);
    expect(town.minZoom, lessThan(hamlets.first.minZoom));
  });

  test('tesela vacía (mar abierto) y tesela dañada', () {
    expect(Mvt.toMapTile(Uint8List(0), 14, 0, 0).parts, isEmpty);
    expect(() => Mvt.toMapTile(Uint8List.fromList([0x1A, 0xFF]), 14, 0, 0), throwsFormatException);
    expect(TileCache.looksValid(Osm.base, Uint8List(0)), isTrue);
    expect(TileCache.looksValid(Osm.base, chamonix()), isTrue);
    expect(TileCache.looksValid(Osm.base, Uint8List.fromList('<html>'.codeUnits)), isFalse);
  });

  test('la plantilla vigente sale del TileJSON y solo de OpenFreeMap', () {
    expect(
      Osm.templateFrom(
        '{"tilejson":"3.0.0","tiles":["https://tiles.openfreemap.org/planet/20270101_pt/{z}/{x}/{y}.pbf"]}',
      ),
      'https://tiles.openfreemap.org/planet/20270101_pt/{z}/{x}/{y}.pbf',
    );
    expect(Osm.templateFrom('{"tiles":["https://otro.example/{z}/{x}/{y}.pbf"]}'), isNull);
    expect(Osm.templateFrom('no es json'), isNull);
  });

  test('se carga al mirar y, mientras llega la de más zoom, se ve la de menos', () async {
    final asked = <String>[];
    final cache = TileCache(
      dir: () async => null,
      fetch: (url) async {
        asked.add(url);
        if (url.endsWith('/12/2126/1458.pbf')) return chamonix();
        throw const TileError('HTTP 404', status: 404);
      },
    );
    final osm = OsmTiles(
      areas: OfflineAreas(dir: () async => null),
      cache: cache,
      decode: _sync,
    );
    var repaints = 0;
    osm.addListener(() => repaints++);
    final map = osm.map;
    final z12 = map.tilesetFor(MapKind.road, 12.4)!;
    expect(z12.tileZ, 12);
    expect(z12.tile(2126, 1458), isNull); // pedida
    await pumpEventQueue();
    expect(z12.tile(2126, 1458), isNotNull);
    expect(repaints, 1);
    expect(asked.single, contains('tiles.openfreemap.org'));

    // A zoom 14 aún no está: sirve la de zoom 12 que la cubre.
    final z14 = map.tilesetFor(MapKind.road, 14.2)!;
    expect(z14.tile(8504, 5834), isNull);
    final (set, parent) = map.standIn(z14, 8504, 5834)!;
    expect(set.tileZ, 12);
    expect((parent.x, parent.y), (2126, 1458));
    // Pasados 30 s se vuelve a intentar la que falló; antes, no.
    await pumpEventQueue();
    z14.tile(8504, 5834);
    await pumpEventQueue();
    expect(asked.where((u) => u.endsWith('/14/8504/5834.pbf')), hasLength(1));
    osm.dispose();
  });

  test('descarga para el mapa mundial: límites de OpenFreeMap y guardada con gzip', () async {
    final dir = Directory.systemTemp.createTempSync('zonas_osm');
    addTearDown(() => dir.deleteSync(recursive: true));
    // Unos 115×110 km pasan de 3.000 teselas: no se deja (70×70 km, sí).
    expect(OfflineAreas.tooBig(6.0, 45.4, 7.5, 46.4, {Osm.source: 14}), contains('3.000'));
    expect(OfflineAreas.tooBig(6.4, 45.6, 7.3, 46.2, {Osm.source: 14}), isNull);
    expect(OfflineAreas.tooBig(6.85, 45.9, 6.9, 45.94, {Osm.source: 14}), isNull);

    final raw = Uint8List.fromList(gzip.decode(chamonix()));
    var inFlight = 0, peak = 0;
    final areas = OfflineAreas(
      dir: () async => dir,
      fetch: (url) async {
        peak = (++inFlight) > peak ? inFlight : peak;
        await Future<void>.delayed(const Duration(milliseconds: 2));
        inFlight--;
        return raw; // el servidor la da sin comprimir (HttpClient la descomprime)
      },
    );
    final a = await areas.download(
      name: 'Chamonix',
      west: 6.86,
      south: 45.91,
      east: 6.88,
      north: 45.93,
      layers: {Osm.source: 14},
    );
    expect(a.complete, isTrue);
    expect(peak, lessThanOrEqualTo(4)); // como pide OpenFreeMap
    final saved = (await areas.read('osm', 12, 2126, 1458))!;
    expect(saved.sublist(0, 2), [0x1F, 0x8B]);
    expect(saved.length, lessThan(raw.length));
    expect(Mvt.toMapTile(saved, 12, 2126, 1458).places, isNotEmpty);
  });
}

Future<MapTile> _sync(Uint8List b, int z, int x, int y) async => Mvt.toMapTile(b, z, x, y);
