import 'dart:io';

import 'package:centinela/app/library/library.dart';
import 'package:centinela/app/library/share.dart';
import 'package:centinela/core/zim.dart';
import 'package:flutter_test/flutter_test.dart';

const fixture = 'test/fixtures/saber_test.zim';

void main() {
  late Directory mine, theirs;
  late BookLibrary a, b;
  late BookShare share;

  setUp(() async {
    mine = await Directory.systemTemp.createTemp('a');
    theirs = await Directory.systemTemp.createTemp('b');
    File(fixture).copySync('${mine.path}/primeros_auxilios.zim');
    a = BookLibrary(directory: () async => mine);
    b = BookLibrary(directory: () async => theirs);
    await a.load();
    await b.load();
    share = await BookShare.start(a, address: InternetAddress.loopbackIPv4, port: 0, code: '424242');
  });
  tearDown(() async {
    await share.close();
    a.dispose();
    b.dispose();
    await mine.delete(recursive: true);
    await theirs.delete(recursive: true);
  });

  Uri base() => BookShare.peerBase('127.0.0.1:${share.port}')!;

  test('el otro móvil ve la lista con el código y descarga el libro entero y comprobado', () async {
    final list = await BookShare.list(base(), '424242');
    expect(list.single.id, 'primeros_auxilios');
    expect(list.single.title, 'Biblioteca de prueba');
    expect(list.single.bytes, File(fixture).lengthSync());

    await b.fetch(list.single.asCatalog);
    expect(b.download('primeros_auxilios'), isNull);
    expect(b.installed('primeros_auxilios')!.title, 'Biblioteca de prueba');
    expect(File('${theirs.path}/primeros_auxilios.zim').readAsBytesSync(), File(fixture).readAsBytesSync());
    expect(share.served, 1);
  });

  test('reanuda una copia a medias', () async {
    final list = await BookShare.list(base(), '424242');
    File('${theirs.path}/primeros_auxilios.zim.part').writeAsBytesSync(File(fixture).readAsBytesSync().sublist(0, 5000));
    await b.fetch(list.single.asCatalog);
    expect(File('${theirs.path}/primeros_auxilios.zim').readAsBytesSync(), File(fixture).readAsBytesSync());
  });

  test('sin el código no se ve ni se baja nada', () async {
    await expectLater(BookShare.list(base(), '000000'), throwsA(isA<FormatException>()));
    final c = HttpClient();
    addTearDown(c.close);
    final res = await (await c.getUrl(base().replace(path: '/centinela/libros/primeros_auxilios.zim'))).close();
    expect(res.statusCode, HttpStatus.forbidden);
    await res.drain<void>();
  });

  test('solo direcciones de la red local', () {
    expect(BookShare.isLanHost('192.168.43.1'), isTrue);
    expect(BookShare.isLanHost('10.0.0.7'), isTrue);
    expect(BookShare.isLanHost('172.20.1.1'), isTrue);
    expect(BookShare.isLanHost('172.40.1.1'), isFalse);
    expect(BookShare.isLanHost('8.8.8.8'), isFalse);
    expect(BookShare.isLanHost('ejemplo.org'), isFalse);
    expect(BookShare.peerBase('192.168.43.1'), Uri.parse('http://192.168.43.1:8790'));
    expect(BookShare.peerBase(' 192.168.1.20:9000 '), Uri.parse('http://192.168.1.20:9000'));
    expect(BookShare.peerBase('8.8.8.8:80'), isNull);
    expect(BookShare.newCode(), matches(RegExp(r'^\d{6}$')));
  });

  test('la suma MD5 del ZIM detecta un solo byte cambiado', () async {
    expect(await ZimArchive.verifyFile(fixture), isTrue);
    final bad = File('${theirs.path}/malo.zim')..writeAsBytesSync(File(fixture).readAsBytesSync());
    final bytes = bad.readAsBytesSync();
    bytes[20000] ^= 1;
    bad.writeAsBytesSync(bytes);
    expect(await ZimArchive.verifyFile(bad.path), isFalse);
    expect(await ZimArchive.verifyFile('pubspec.yaml'), isFalse);
  });
}
