import 'dart:io';
import 'dart:typed_data';

import 'package:centinela/core/zim.dart';
import 'package:flutter_test/flutter_test.dart';

// test/fixtures/saber_test.zim lo genera tool/saber/make_test_zim.py con libzim (la
// biblioteca de referencia de openZIM): si este lector coincide con ella, lee los de Kiwix.
const fixture = 'test/fixtures/saber_test.zim';

void main() {
  late ZimArchive zim;
  setUp(() async => zim = await ZimArchive.openFile(fixture));
  tearDown(() => zim.close());

  test('lee la cabecera y los metadatos', () async {
    expect(zim.newNamespaceScheme, isTrue);
    expect(await zim.metadata('Title'), 'Biblioteca de prueba');
    expect(await zim.metadata('Language'), 'spa');
    final icon = await zim.metadataBytes('Illustration_48x48@1');
    expect(icon!.sublist(1, 4), 'PNG'.codeUnits);
    expect(await zim.metadata('NoExiste'), isNull);
  });

  test('portada, búsqueda por ruta y redirecciones', () async {
    expect((await zim.mainEntry())!.path, 'Inicio');
    final alias = (await zim.find('C', 'Quemadura'))!;
    expect(alias.isRedirect, isTrue);
    final real = await zim.resolve(alias);
    expect(real.path, 'Quemaduras');
    expect(String.fromCharCodes(await zim.content(real)), contains('20 minutos'));
    expect((await zim.find('C', 'Úlcera'))!.title, 'Úlcera'); // orden por bytes UTF-8
    expect(await zim.find('C', 'Nada'), isNull);
    expect((await zim.find('C', 'docs/manual.pdf'))!.mime, 'application/pdf');
  });

  test('descomprime los artículos largos', () async {
    final e = (await zim.find('C', 'Agua_potable'))!;
    final html = String.fromCharCodes(await zim.content(e));
    expect(html, startsWith('<!DOCTYPE html>'));
    expect(html.length, greaterThan(20000));
  });

  test('lo mismo desde memoria que desde archivo', () async {
    final mem = await ZimArchive.open(MemoryZimSource(File(fixture).readAsBytesSync()));
    final a = await zim.content((await zim.find('C', 'estilo.css'))!);
    final b = await mem.content((await mem.find('C', 'estilo.css'))!);
    expect(b, a);
  });

  test('índice de títulos: sin tildes, por palabra y alias detrás', () async {
    final index = await ZimTitleIndex.build(zim);
    expect(index.titles, containsAll(['Agua potable', 'Quemaduras', 'Úlcera', 'Inicio']));
    expect(index.search('quem').map((r) => r.path), ['Quemaduras', 'Quemadura']);
    expect(index.search('ULCERA').single.title, 'Úlcera');
    expect(index.search('potable').single.path, 'Agua_potable');
    expect(index.search('  '), isEmpty);
  });

  test('rechaza lo que no es un ZIM', () async {
    expect(
      () => ZimArchive.open(MemoryZimSource(Uint8List.fromList(List.filled(200, 7)))),
      throwsA(isA<ZimFormatException>()),
    );
  });
}
