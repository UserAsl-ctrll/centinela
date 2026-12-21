// ignore_for_file: avoid_print
import 'dart:io';
import 'dart:typed_data';

import 'package:centinela/app/map/tile_cache.dart';
import 'package:centinela/core/imagery.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('depurar', () async {
    final d = Directory.systemTemp.createTempSync('dbg');
    print('DBG 1');
    final c = TileCache(dir: () async => d, fetch: (u) async => Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4, 5]));
    print('DBG 2');
    final dd = await c.dir;
    print('DBG 3 $dd');
    print('DBG 4 ${await File('${d.path}/x').exists()}');
    print('DBG 5 ${await c.read('k')}');
    final src = EoxCloudless.current;
    print('DBG 6 ${(await c.tile(src, 1, 0, 0))?.length}');
    print('DBG 7');
    await c.flush();
    print('DBG 8 ${d.listSync().length}');
  }, timeout: const Timeout(Duration(seconds: 20)));
}
