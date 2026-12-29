import 'dart:io';
import 'dart:typed_data';

import 'package:centinela/app/map/map_packs.dart';
import 'package:centinela/app/sat/photo_tiles.dart';
import 'package:centinela/core/atlas.dart';
import 'package:centinela/core/geo.dart';
import 'package:centinela/core/imagery.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _jpeg(String url) => Uint8List.fromList([0xFF, 0xD8, ...url.codeUnits]);

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('mapas'));
  tearDown(() => tmp.deleteSync(recursive: true));

  final streets = Streets.source('https://tiles.openfreemap.org/planet/v/{z}/{x}/{y}.pbf');
  final plan = MapPlan(const AerialBook([]), GeoBox.around(const GeoPoint(50.46, 4.86), 9000), MapDetail.high, streets: streets);

  MapPacks packs(TileFetch f) => MapPacks(dir: () async => tmp, fetch: f);

  test('baja una zona, se lee sin red y sigue ahí al volver a abrir', () async {
    final a = packs((u) async => _jpeg(u));
    await a.download(plan, name: 'Casa');
    expect(a.job, isNull);
    expect(a.last!.problem, isNull);
    final p = a.packs.single;
    expect((p.name, p.complete, p.total), ('Casa', true, plan.jobs.length));

    final b = packs((_) async => throw const SocketException('sin red'));
    await b.load();
    expect(b.packs.single.complete, isTrue);
    for (final j in plan.jobs.where((j) => j.src.id != Streets.id)) {
      final got = await b.read(j.src.id, j.z, j.x, j.y);
      expect(got, _jpeg(j.src.url(j.z, j.x, j.y)));
    }
    // Las calles se guardan comprimidas.
    final s = plan.jobs.firstWhere((j) => j.src.id == Streets.id);
    final street = await b.read(s.src.id, s.z, s.x, s.y);
    expect(gzip.decode(street!), _jpeg(s.src.url(s.z, s.x, s.y)));
    expect(await b.read('eox2016', 14, 1, 1), isNull);
  });

  test('si se corta la red, sigue donde iba y no repite lo bajado', () async {
    var n = 0;
    final a = packs((u) async {
      if (++n > 10) throw const SocketException('sin red');
      return _jpeg(u);
    });
    await a.download(plan, name: 'Casa');
    expect(a.last!.problem, isNotNull);
    final half = a.packs.single;
    expect(half.complete, isFalse);
    expect(half.done, greaterThan(0));

    final asked = <String>[];
    final b = packs((u) async {
      asked.add(u);
      return _jpeg(u);
    });
    await b.load();
    await b.download(plan, name: 'Casa', resume: b.packs.single);
    expect(b.packs.single.complete, isTrue);
    expect(b.packs.length, 1);
    expect(asked.length, plan.jobs.length - half.done);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('si un servidor no contesta, la foto sale del de reserva', () async {
    final book = AerialBook.parse(File('assets/mapa/fuentes.json').readAsStringSync());
    final zone = MapPlan(book, GeoBox.around(const GeoPoint(50.465, 4.865), 1500), MapDetail.high, streets: streets);
    var refused = 0;
    final a = packs((u) async {
      if (u.contains('wallonie')) {
        refused++;
        throw const HandshakeException('certificado incompleto');
      }
      return _jpeg(u);
    });
    await a.download(zone, name: 'Casa');
    expect(a.last!.problem, isNull);
    expect(a.packs.single.complete, isTrue);
    expect(refused, lessThan(40), reason: 'a la cuarta seguida deja de insistir');
    final j = zone.jobs.firstWhere((j) => j.src.id == 'be-wa');
    expect(String.fromCharCodes((await a.read('be-wa', j.z, j.x, j.y))!), contains('wms.ngi.be'));
  });

  test('un índice a medio escribir no estropea lo demás', () async {
    final a = packs((u) async => _jpeg(u));
    await a.download(plan, name: 'Casa');
    final d = Directory('${tmp.path}/${a.packs.single.id}');
    final index = File('${d.path}/indice.bin');
    // La app se cerró mientras escribía la última línea.
    index.writeAsBytesSync(index.readAsBytesSync().sublist(0, index.lengthSync() - 7));
    final b = packs((u) async => _jpeg(u));
    await b.load();
    expect(b.packs.single.done, plan.jobs.length - 1);
    await b.download(plan, name: 'Casa', resume: b.packs.single);
    expect(b.packs.single.complete, isTrue);
  });

  test('donde no hay foto (404) se apunta y no se vuelve a pedir', () async {
    var n = 0;
    final a = packs((u) async {
      n++;
      throw const TileError('no', status: 404);
    });
    await a.download(plan, name: 'Mar');
    expect(a.packs.single.complete, isTrue);
    expect(n, plan.jobs.length);
    expect(await a.read(EoxCloudless.open.id, plan.jobs.first.z, plan.jobs.first.x, plan.jobs.first.y), isNull);
  });

  test('parar, cambiar el nombre y borrar', () async {
    late MapPacks a;
    a = packs((u) async {
      a.job!.stop();
      return _jpeg(u);
    });
    await a.download(plan, name: 'Casa');
    expect(a.last!.stopped, isTrue);
    expect(a.packs.single.complete, isFalse);
    final id = a.packs.single.id;
    await a.rename(id, 'Pueblo');
    expect(a.packs.single.name, 'Pueblo');
    await a.remove(id);
    expect(a.packs, isEmpty);
    expect(Directory('${tmp.path}/$id').existsSync(), isFalse);
  });

  test('las calles, cuatro a la vez como mucho', () async {
    var now = 0, most = 0;
    final a = packs((u) async {
      if (!u.contains('openfreemap')) return _jpeg(u);
      most = ++now > most ? now : most;
      await Future<void>.delayed(const Duration(milliseconds: 2));
      now--;
      return _jpeg(u);
    });
    await a.download(plan, name: 'Casa');
    expect(most, lessThanOrEqualTo(Streets.parallel));
  });
}
