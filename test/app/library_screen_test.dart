import 'dart:io';

import 'package:centinela/app/library/library.dart';
import 'package:centinela/app/screens/library_screen.dart';
import 'package:centinela/app/screens/saber_screen.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/plants.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const fixture = 'test/fixtures/saber_test.zim';

const catalog = [
  CatalogBook(
    id: 'prueba',
    title: 'Primeros auxilios',
    about: 'Libro de prueba.',
    topic: 'Medicina',
    lang: 'es',
    mb: 1,
  ),
  CatalogBook(
    id: 'grande',
    title: 'Appropedia',
    about: 'Hidroponía y cultivo vertical.',
    topic: 'Cultivo',
    lang: 'en',
    mb: 555,
  ),
];

void main() {
  late Directory dir;
  late BookLibrary lib;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('biblioteca');
    File(fixture).copySync('${dir.path}/prueba.zim');
    File('${dir.path}/otro.zim.part').writeAsBytesSync(List.filled(2 << 20, 0));
    lib = BookLibrary(directory: () async => dir);
    await lib.load();
  });
  tearDown(() async {
    lib.dispose();
    await dir.delete(recursive: true);
  });

  Future<void> pump(WidgetTester tester, Widget w) async {
    await tester.binding.setSurfaceSize(const Size(390, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: w));
    await tester.pumpAndSettle();
  }

  testWidgets('por temas, con lo instalado listo para abrir', (tester) async {
    final opened = <String>[];
    await pump(tester, LibraryScreen(library: lib, catalog: Future.value(catalog), open: (_, b) => opened.add(b.id)));
    expect(find.text('MEDICINA'), findsOneWidget);
    expect(find.text('CULTIVO'), findsOneWidget);
    expect(find.textContaining('1 libro en el móvil'), findsOneWidget);
    expect(find.text('Descargar · 555 MB'), findsOneWidget);
    await tester.tap(find.text('Abrir'));
    expect(opened, ['prueba']);
  });

  testWidgets('los libros grandes piden confirmación', (tester) async {
    await pump(tester, LibraryScreen(library: lib, catalog: Future.value(catalog)));
    await tester.tap(find.text('Descargar · 555 MB'));
    await tester.pumpAndSettle();
    expect(find.textContaining('con wifi'), findsOneWidget);
    await tester.tap(find.text('Ahora no'));
    await tester.pumpAndSettle();
    expect(lib.download('grande'), isNull);
  });

  testWidgets('importar un .zim', (tester) async {
    await pump(tester, LibraryScreen(library: lib, catalog: Future.value(catalog), pick: () async => fixture));
    await tester.runAsync(() async {
      await tester.tap(find.text('Importar .zim'));
      for (var i = 0; i < 50 && lib.installed('saber_test') == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await tester.pumpAndSettle();
    expect(find.text('TUS ARCHIVOS'), findsOneWidget);
    expect(find.text('Biblioteca de prueba'), findsWidgets);
  });

  testWidgets('Saber enseña la biblioteca encima de las plantas', (tester) async {
    final book = PlantBook.parse('{"fuente":"IECTB","especies":[]}');
    await pump(
      tester,
      Scaffold(
        body: SaberScreen(book: Future.value(book), library: lib),
      ),
    );
    expect(find.text('BIBLIOTECA'), findsOneWidget);
    expect(find.text('1 LIBRO'), findsOneWidget);
    expect(find.text('Abrir biblioteca'), findsOneWidget);
    expect(find.text('PLANTAS SILVESTRES DE ESPAÑA'), findsOneWidget);
  });
}
