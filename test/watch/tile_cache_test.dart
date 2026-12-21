import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:centinela/app/map/tile_cache.dart';
import 'package:centinela/core/imagery.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_tiles.dart';

// En su propio archivo, sin pruebas de widgets: E/S real de disco.
final now = DateTime.utc(2026, 12, 20, 12);

Uint8List pngBytes() => FakeTiles.png(4, 4, (_, _) => (10, 20, 30));

void main() {
  group('caché de teselas en disco', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('teselas'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('guarda, sirve sin red, caduca y respeta el límite', () async {
      var clock = now;
      var fetches = 0;
      Object? fail;
      final cache = TileCache(
        dir: () async => dir,
        clock: () => clock,
        fetch: (url) async {
          fetches++;
          if (fail != null) throw fail;
          return pngBytes();
        },
      );
      final eox = EoxCloudless.current;
      expect(await cache.tile(eox, 3, 4, 2), isNotNull);
      await cache.flush();
      expect(fetches, 1);
      expect(await cache.tile(eox, 3, 4, 2), isNotNull);
      expect(fetches, 1, reason: 'segunda vez, del disco');
      expect(dir.listSync().single.path, endsWith(TileCache.fileName('eox2025/3/4/2')));

      // Sin red y caducada: el mosaico abierto se sigue viendo.
      clock = now.add(const Duration(days: 200));
      fail = const TileError('sin red');
      expect(await cache.tile(eox, 3, 4, 2), isNotNull);
      expect(fetches, 2);

      // Una capa con clave no se enseña caducada.
      final esri = Basemaps.byId(Basemaps.esri).source('k')!;
      fail = null;
      clock = now;
      await cache.tile(esri, 3, 4, 2);
      await cache.flush();
      clock = now.add(const Duration(hours: 13));
      fail = const TileError('sin red');
      await expectLater(cache.tile(esri, 3, 4, 2), throwsA(isA<TileError>()));
      expect(await cache.tile(esri, 3, 4, 2, offlineOnly: true), isNull);

      // Límite: se borran las más antiguas.
      cache.maxBytes = pngBytes().length * 3;
      fail = null;
      for (var i = 0; i < 6; i++) {
        clock = now.add(Duration(minutes: i));
        await cache.write('x/$i', pngBytes());
      }
      expect(await cache.size(), lessThanOrEqualTo(cache.maxBytes));
      expect(await cache.read('x/5'), isNotNull);
      expect(await cache.read('x/0'), isNull);
      await cache.clear();
      expect(await cache.size(), 0);
    });

    test('no guarda errores disfrazados de imagen y diagnostica la clave mala', () async {
      final cache = TileCache(
        dir: () async => dir,
        fetch: (url) async => url.contains('json') ? Uint8List.fromList(utf8.encode('{"error":"x"}')) : throw const TileError('HTTP 401', status: 401),
      );
      final bad = Basemaps.byId(Basemaps.esri).source('mala')!;
      for (var i = 0; i < 4; i++) {
        await expectLater(cache.tile(bad, 3, i, 0), throwsA(isA<TileError>()));
      }
      expect(cache.issue(bad), ImageryIssue.badKey);
      cache.resetHealth(bad.id);
      expect(cache.issue(bad), isNull);
      const jsonSrc = TileSource(
        id: 'j',
        label: 'j',
        template: 'https://x/{z}/{x}/{y}.json',
        attribution: '',
        cacheFor: Duration(days: 1),
      );
      await expectLater(cache.tile(jsonSrc, 1, 0, 0), throwsA(isA<TileError>()));
      expect(dir.listSync(), isEmpty);
      expect(TileCache.looksLikeImage(pngBytes()), isTrue);
      expect(TileCache.looksLikeImage(Uint8List.fromList([0xFF, 0xD8, 0, 0, 0, 0, 0, 0])), isTrue);
    });
  });

}
