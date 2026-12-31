import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:centinela/core/depot.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// Un servidor con todos los males de internet, uno por ruta.
class RoughServer {
  RoughServer._(this.http, this.body);
  final HttpServer http;
  final Uint8List body;

  /// Cada petición: ruta y «Range».
  final seen = <(String, String?)>[];

  /// En `/corta`, cuánto da cada vez antes de cortar.
  int cut = 100000;

  /// En `/portal`, cuántas veces sale la página de entrada de la wifi.
  int portal = 0;
  int damaged = 0;
  int busy = 0;

  static Future<RoughServer> start(Uint8List body) async {
    final s = RoughServer._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0), body);
    s.http.listen((r) => unawaited(s._handle(r).catchError((Object _) {})));
    return s;
  }

  Uri url(String path) => Uri.parse('http://127.0.0.1:${http.port}/$path');

  Future<void> _handle(HttpRequest q) async {
    final path = q.uri.path.substring(1);
    final range = q.headers.value('range');
    seen.add((path, range));
    final res = q.response;
    if (path == 'no') return (res..statusCode = 404).close();
    if (path == 'ocupado' && busy-- > 0) return (res..statusCode = 503).close();
    if (path == 'portal' && portal-- > 0) {
      res.headers.contentType = ContentType.html;
      res.write('<html>Entra en la wifi</html>');
      return res.close();
    }
    final from = range == null ? 0 : int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)![1]!);
    if (from >= body.length) {
      res
        ..statusCode = 416
        ..headers.set('content-range', 'bytes */${body.length}');
      return res.close();
    }
    res
      ..statusCode = from > 0 ? 206 : 200
      ..contentLength = body.length - from;
    if (from > 0) res.headers.set('content-range', 'bytes $from-${body.length - 1}/${body.length}');
    var part = body.sublist(from);
    if (path == 'corta' && part.length > cut) {
      res.add(part.sublist(0, cut));
      await res.flush();
      (await res.detachSocket(writeHeaders: false)).destroy();
      return;
    }
    if (path == 'danado' && damaged-- > 0) part = Uint8List.fromList(part)..[0] ^= 1;
    res.add(part);
    await res.close();
  }
}

void main() {
  late Directory dir;
  late RoughServer server;
  late Depot depot;
  final body = Uint8List.fromList(List.generate(1 << 20, (i) => (i * 31) & 0xFF));
  final sha = '${sha256.convert(body)}';
  var net = (online: true, free: true);
  int? free;
  late StreamController<void> changes;
  final work = <String?>[];

  Depot make() => Depot(
    queueFile: () async => File('${dir.path}/cola.json'),
    backoff: const [0],
    stall: const Duration(seconds: 2),
    platform: DepotPlatform(
      net: () async => net,
      netChanges: () => changes.stream,
      freeBytes: () async => free,
      onWork: (line, _) => work.add(line),
    ),
  )..register('x', const DepotKind());

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('cola');
    server = await RoughServer.start(body);
    net = (online: true, free: true);
    free = null;
    work.clear();
    changes = StreamController<void>.broadcast();
    depot = make();
  });
  tearDown(() async {
    depot.dispose();
    await changes.close();
    await server.http.close(force: true);
    for (var i = 0; i < 20; i++) {
      try {
        await dir.delete(recursive: true);
        break;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  DepotJob job(String path, {int? bytes, bool anyNetwork = false, bool hash = true, List<Uri>? urls}) => DepotJob(
    id: 'x:$path',
    kind: 'x',
    title: path,
    path: '${dir.path}/$path.bin',
    urls: urls ?? [server.url(path)],
    sha256: hash ? sha : null,
    bytes: bytes ?? body.length,
    anyNetwork: anyNetwork,
  );
  File file(String path) => File('${dir.path}/$path.bin');
  Future<void> until(bool Function() ok) async {
    for (var i = 0; i < 400 && !ok(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(ok(), isTrue, reason: 'no llegó a pasar');
  }

  test('una red que se corta diez veces: llega entero y sin repetir nada', () async {
    depot.add(job('corta'));
    expect(await depot.done('x:corta'), isTrue);
    expect(file('corta').readAsBytesSync(), body);
    expect(server.seen.length, greaterThanOrEqualTo(10));
    final starts = [for (final (_, r) in server.seen.skip(1)) int.parse(RegExp(r'\d+').firstMatch(r ?? '0')![0]!)];
    expect(starts, [...starts]..sort());
    expect(starts.last, greaterThan(body.length ~/ 2));
    expect(depot.jobs, isEmpty);
    expect(work.last, isNull); // el móvil vuelve a poder dormir
  });

  test('si Android cierra la app, al volver sigue donde iba', () async {
    server.cut = 300000;
    depot.add(job('corta'));
    final part = File('${dir.path}/corta.bin.part');
    await until(() => part.existsSync() && part.lengthSync() > 0);
    depot.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final had = part.lengthSync();
    server.seen.clear();
    server.cut = 1 << 30;

    depot = make();
    await depot.start();
    expect(depot.job('x:corta')!.running, isTrue);
    expect(await depot.done('x:corta'), isTrue);
    expect(file('corta').readAsBytesSync(), body);
    expect(server.seen.first.$2, 'bytes=$had-');
    expect(File('${dir.path}/cola.json').existsSync(), isTrue);
  });

  test('antes de bajar el primer byte ya está apuntada', () async {
    final slow = Completer<void>();
    depot.dispose();
    depot = Depot(
      queueFile: () async {
        await slow.future;
        return File('${dir.path}/cola.json');
      },
      backoff: const [0],
    )..register('x', const DepotKind());
    depot.add(job('libre'));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(server.seen, isEmpty);
    slow.complete();
    await until(() => server.seen.isNotEmpty);
    expect(File('${dir.path}/cola.json').readAsStringSync(), contains('x:libre'));
    await until(() => depot.jobs.isEmpty);
  });

  test('lo parado por la persona no sigue solo, ni al volver a abrir', () async {
    net = (online: true, free: false);
    depot.add(job('libre', bytes: 100 << 20, hash: false));
    await until(() => depot.job('x:libre')!.state == JobState.waiting);
    depot.pause('x:libre');
    final queue = File('${dir.path}/cola.json');
    await until(() => queue.existsSync() && queue.readAsStringSync().contains('paused'));
    depot.dispose();
    net = (online: true, free: true);
    depot = make();
    await depot.start();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(depot.job('x:libre')!.state, JobState.paused);
    expect(server.seen, isEmpty);
    depot.resume('x:libre');
    expect(await depot.done('x:libre'), isTrue);
  });

  test('lo grande espera al wifi, lo dice, y sigue en cuanto lo hay', () async {
    net = (online: true, free: false);
    depot.add(job('libre', bytes: 100 << 20, hash: false));
    await until(() => depot.job('x:libre')!.wait == WaitFor.wifi);
    expect(depot.job('x:libre')!.note, contains('wifi'));
    expect(server.seen, isEmpty);
    net = (online: true, free: true);
    changes.add(null);
    expect(await depot.done('x:libre'), isTrue);
  });

  test('con permiso, baja con datos móviles', () async {
    net = (online: true, free: false);
    depot.add(job('libre', bytes: 100 << 20, hash: false));
    await until(() => depot.job('x:libre')!.wait == WaitFor.wifi);
    depot.resume('x:libre', anyNetwork: true);
    expect(await depot.done('x:libre'), isTrue);
  });

  test('llega dañado: se descarta y se vuelve a bajar', () async {
    server.damaged = 1;
    depot.add(job('danado'));
    expect(await depot.done('x:danado'), isTrue);
    expect(file('danado').readAsBytesSync(), body);
    expect(server.seen.length, 2);
  });

  test('dañado siempre: se rinde y lo dice, sin dejar nada a medias', () async {
    server.damaged = 99;
    depot.add(job('danado'));
    expect(await depot.done('x:danado'), isFalse);
    expect(depot.job('x:danado')!.error, contains('distinto del original'));
    expect(server.seen.length, Depot.maxDamaged);
    expect(file('danado').existsSync(), isFalse);
    expect(File('${dir.path}/danado.bin.part').existsSync(), isFalse);
  });

  test('la página de entrada de una wifi no pisa lo que ya había', () async {
    File('${dir.path}/portal.bin.part').writeAsBytesSync(body.sublist(0, 400000));
    server.portal = 2;
    depot.add(job('portal'));
    expect(await depot.done('x:portal'), isTrue);
    expect(file('portal').readAsBytesSync(), body);
    expect([for (final (_, r) in server.seen) r], everyElement('bytes=400000-'));
  });

  test('sin sitio: dice cuánto falta y espera', () async {
    free = 100 << 20;
    depot.add(job('libre'));
    await until(() => depot.job('x:libre')!.wait == WaitFor.space);
    expect(depot.job('x:libre')!.note, contains('libera 201 MB'));
    free = 1 << 30;
    depot.kick();
    expect(await depot.done('x:libre'), isTrue);
  });

  test('servidor ocupado: insiste. Si no lo tiene, prueba otro y si no lo dice', () async {
    server.busy = 3;
    depot.add(job('ocupado'));
    expect(await depot.done('x:ocupado'), isTrue);

    depot.add(job('dos', urls: [server.url('no'), server.url('libre')]));
    expect(await depot.done('x:dos'), isTrue);

    depot.add(job('no'));
    expect(await depot.done('x:no'), isFalse);
    expect(depot.job('x:no')!.error, 'El servidor respondió 404.');
  });

  test('ya estaba entero: ni pregunta', () async {
    File('${dir.path}/libre.bin.part').writeAsBytesSync(body);
    depot.add(job('libre'));
    expect(await depot.done('x:libre'), isTrue);
    expect(server.seen, isEmpty);
  });

  test('quitarla borra lo bajado', () async {
    net = (online: true, free: false);
    File('${dir.path}/libre.bin.part').writeAsBytesSync(body.sublist(0, 1000));
    depot.add(job('libre', bytes: 100 << 20, hash: false));
    await until(() => depot.job('x:libre')!.state == JobState.waiting);
    await depot.drop('x:libre');
    expect(depot.jobs, isEmpty);
    expect(File('${dir.path}/libre.bin.part').existsSync(), isFalse);
  });

  test('muchas a la vez: tres como mucho, y llegan todas', () async {
    var most = 0;
    depot.addListener(() => most = max(most, depot.jobs.where((j) => j.state == JobState.running).length));
    for (var i = 0; i < 12; i++) {
      depot.add(job('libre$i'));
    }
    await until(() => depot.jobs.isEmpty);
    expect(most, lessThanOrEqualTo(3));
    for (var i = 0; i < 12; i++) {
      expect(file('libre$i').lengthSync(), body.length);
    }
  });

  test('tamaños y tiempos para leer', () {
    expect(Depot.sizeLabel(0), '1 MB');
    expect(Depot.sizeLabel(2588147712), '2,4 GB');
    expect(Depot.timeLabel(const Duration(seconds: 20)), 'menos de 1 min');
    expect(Depot.timeLabel(const Duration(minutes: 75)), '1 h 15 min');
  });
}
