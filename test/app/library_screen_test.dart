import 'dart:io';

import 'package:centinela/app/library/library.dart';
import 'package:centinela/app/screens/library_screen.dart';
import 'package:centinela/app/screens/survival_screen.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/module_host.dart';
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
    expect(find.text('Medicina'), findsOneWidget);
    expect(find.text('Cultivo'), findsOneWidget);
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
    expect(find.text('Tus archivos'), findsOneWidget);
    expect(find.text('Biblioteca de prueba'), findsWidgets);
  });

  testWidgets('Supervivencia enseña la biblioteca con lo que hay en el móvil', (tester) async {
    await pump(
      tester,
      Scaffold(
        body: SurvivalScreen(host: ModuleHost(modules: []), library: lib, onSearch: ({section}) {}),
      ),
    );
    await tester.scrollUntilVisible(find.text('Biblioteca (1 libro)'), 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Biblioteca (1 libro)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Biblioteca (1 libro)'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(LibraryScreen), findsOneWidget);
  });
}
