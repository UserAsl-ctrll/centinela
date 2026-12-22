import 'dart:io';
import 'dart:typed_data';

import 'package:centinela/app/map/mgrs_grid.dart';
import 'package:centinela/app/map/offline_areas.dart';
import 'package:centinela/app/map/tile_cache.dart';
import 'package:centinela/core/imagery.dart';
import 'package:flutter_test/flutter_test.dart';

/// Un JPEG mínimo (solo la cabecera cuenta para [TileCache.looksLikeImage]).
Uint8List jpeg(int n) => Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, ...List.filled(n, 1)]);

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('zonas'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('teselas: la de Los Escullos a zoom 15 y las que cubren una caja', () {
    // La tesela que contiene 36,80 N 2,10 O (fórmula de OpenStreetMap, calculada aparte).
    expect(TileMath.x(-2.10, 15), 16192);
    expect(TileMath.y(36.80, 15), 12777);
    const w = -2.15, s = 36.75, e = -2.05, n = 36.85;
    final tiles = TileMath.cover(w, s, e, n, 15).toList();
    expect(tiles.length, TileMath.count(w, s, e, n, 15));
    expect(tiles.toSet().length, tiles.length);
    expect(tiles.first.$1, TileMath.minZoom);
    // Unos 9×11 km: a zoom 15 son 10×11 teselas, y todos los zooms suman poco más.
    expect(tiles.where((t) => t.$1 == 15).length, inInclusiveRange(90, 130));
    expect(tiles.length, lessThan(200));
  });

  test('descarga una zona, la recuerda al volver a abrir y no repite teselas', () async {
    final asked = <String>[];
    final areas = OfflineAreas(
      dir: () async => dir,
      fetch: (url) async {
        asked.add(url);
        return jpeg(100);
      },
    );
    final a = await areas.download(
      name: 'Escullos',
      west: -2.12,
      south: 36.79,
      east: -2.10,
      north: 36.81,
      layers: {Ign.topo: 15, Ign.satellite: 16},
      now: () => DateTime(2026, 12, 22),
    );
    expect(a.complete, isTrue);
    expect(a.tiles, asked.length);
    expect(asked.first, contains('www.ign.es/wmts/mapa-raster?layer=MTN'));
    expect(asked.any((u) => u.contains('pnoa-ma') && u.contains('TileMatrix=16')), isTrue);
    expect(await areas.read(Ign.topo.id, 15, TileMath.x(-2.11, 15), TileMath.y(36.80, 15)), isNotNull);
    expect(areas.covers(Ign.topo.id, 36.80, -2.11), isTrue);
    expect(areas.covers(Ign.topo.id, 37.5, -2.11), isFalse);

    final again = OfflineAreas(dir: () async => dir, fetch: (url) async => throw StateError('no debe bajar'));
    await again.load();
    expect(again.areas.single.name, 'Escullos');
    expect(again.areas.single.layers, {Ign.topo.id: 15, Ign.satellite.id: 16});
    // La misma zona otra vez: todo está ya, no se pide nada.
    final b = await again.download(
      name: 'Otra vez',
      west: -2.12,
      south: 36.79,
      east: -2.10,
      north: 36.81,
      layers: {Ign.topo: 15},
    );
    expect(b.complete, isTrue);
  });

  test('al borrar una zona se quedan las teselas que usa otra', () async {
    final areas = OfflineAreas(dir: () async => dir, fetch: (url) async => jpeg(10));
    final big = await areas.download(
      name: 'Grande',
      west: -2.2,
      south: 36.7,
      east: -2.0,
      north: 36.9,
      layers: {Ign.topo: 13},
    );
    final small = await areas.download(
      name: 'Pequeña',
      west: -2.12,
      south: 36.79,
      east: -2.10,
      north: 36.81,
      layers: {Ign.topo: 14},
    );
    final x13 = TileMath.x(-2.11, 13), y13 = TileMath.y(36.80, 13);
    final x14 = TileMath.x(-2.11, 14), y14 = TileMath.y(36.80, 14);
    await areas.remove(small);
    expect(await areas.read(Ign.topo.id, 13, x13, y13), isNotNull, reason: 'la usa la grande');
    expect(await areas.read(Ign.topo.id, 14, x14, y14), isNull, reason: 'solo era de la pequeña');
    await areas.remove(big);
    expect(await areas.read(Ign.topo.id, 13, x13, y13), isNull);
    expect(areas.areas, isEmpty);
  });

  test('sin red: la zona queda a medias; demasiado grande: no empieza', () async {
    final areas = OfflineAreas(
      dir: () async => dir,
      fetch: (url) async => throw const TileError('HTTP 404', status: 404),
    );
    final a = await areas.download(
      name: 'Mar',
      west: -2.12,
      south: 36.79,
      east: -2.10,
      north: 36.81,
      layers: {Ign.topo: 12},
    );
    expect(a.complete, isFalse);
    expect(a.tiles, 0);
    expect(areas.areas, isEmpty, reason: 'sin ninguna tesela no se apunta');
    expect(
      () => areas.download(name: 'España', west: -9, south: 36, east: 3, north: 43.5, layers: {Ign.satellite: 18}),
      throwsA(isA<FormatException>()),
    );
  });

  test('cuadrícula militar: cada 1 km de cerca, 10 km y 100 km de lejos; cifras como en el mapa', () {
    expect(MgrsGrid.spacingFor(14), 1000);
    expect(MgrsGrid.spacingFor(11), 10000);
    expect(MgrsGrid.spacingFor(8), 100000);
    expect(MgrsGrid.spacingFor(5), isNull);
    // Este 581.000 m: «81» dentro del cuadrado de 100 km; norte 4.073.000: «73».
    expect(MgrsGrid.label(581000, 1000), '81');
    expect(MgrsGrid.label(4073000, 1000), '73');
    expect(MgrsGrid.label(4070000, 10000), '70');
    expect(MgrsGrid.label(600000, 100000), '600 km');
  });
}
