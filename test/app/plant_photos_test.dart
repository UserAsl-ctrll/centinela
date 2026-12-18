import 'dart:io';

import 'package:centinela/app/library/library.dart';
import 'package:centinela/app/library/plant_photos.dart';
import 'package:centinela/app/screens/plant_screen.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/plants.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// El libro de fotos en pequeño (tool/saber/make_test_zim.py): saúco y oronja verde.
const fixture = 'test/fixtures/plantas_fotos_mini.zim';

final poisons = PlantBook.parse(File('assets/saber/venenosas.json').readAsStringSync());
final phalloides = poisons.plants.firstWhere((p) => p.shortScientific == 'Amanita phalloides');
final ricino = poisons.plants.firstWhere((p) => p.shortScientific == 'Ricinus communis');

/// Un Future nuevo en cada test (uno compartido queda atado a la zona del primero).
Future<List<CatalogBook>> catalog() => Future.value([
  CatalogBook(
    id: PlantPhotos.bookId,
    title: 'Fotos de plantas y setas',
    about: '',
    topic: 'Plantas',
    lang: 'es',
    mb: 11,
    url: Uri.parse('https://ejemplo.invalid/fotos.zim'),
  ),
]);

void main() {
  late Directory dir;
  late BookLibrary library;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('fotos');
    library = BookLibrary(directory: () async => dir);
  });
  tearDown(() async {
    library.dispose();
    await dir.delete(recursive: true);
  });

  /// Copia el libro y abre la biblioteca de nuevo, como al arrancar la app.
  Future<void> install() async {
    File(fixture).copySync('${dir.path}/${PlantPhotos.bookId}.zim');
    library.dispose();
    library = BookLibrary(directory: () async => dir);
    await library.load();
  }

  test('sin el libro no hay fotos; con él, cada foto con su autor y licencia', () async {
    await library.load();
    final none = PlantPhotos(library);
    expect(none.installed, isFalse);
    expect(await none.photo('amanita_phalloides'), isNull);

    await install();
    final photos = PlantPhotos(library);
    expect(photos.installed, isTrue);
    final p = (await photos.photo(phalloides.photoKey))!;
    expect(p.bytes.length, greaterThan(20));
    expect(String.fromCharCodes(p.bytes.sublist(8, 12)), 'WEBP');
    expect(p.credit, 'Luis Prueba · CC BY 3.0');
    expect(p.url, startsWith('https://commons.wikimedia.org/'));
    expect(await photos.photo(ricino.photoKey), isNull, reason: 'especie sin foto');
    expect(identical(await photos.photo(phalloides.photoKey), await photos.photo(phalloides.photoKey)), isTrue);

    // Si se borra el libro, deja de dar fotos (y lo cierra).
    await library.remove(library.installed(PlantPhotos.bookId)!);
    expect(await photos.photo(phalloides.photoKey), isNull);
    await photos.close();
  });

  group('ficha', () {
    setUp(() => Ui.use(Palette.light));

    Future<void> open(WidgetTester t, Plant plant, PlantPhotos photos) async {
      t.view.physicalSize = const Size(390 * 2, 844 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          home: PlantScreen(plant: plant, photos: photos, catalog: catalog()),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await t.pump();
      }
    }

    testWidgets('con el libro: la foto con su crédito', (t) async {
      await t.runAsync(install);
      final photos = PlantPhotos(library);
      // Leída fuera del reloj falso del test (E/S real); la ficha la toma de la caché.
      await t.runAsync(() => photos.photo(phalloides.photoKey));
      await open(t, phalloides, photos);
      expect(find.text('Foto: Luis Prueba · CC BY 3.0'), findsOneWidget);
      expect(find.bySemanticsLabel('Foto de oronja verde'), findsOneWidget);
      // Bajo la foto, la cifra del peligro.
      expect(find.text('Muy'), findsOneWidget);
      expect(find.text('TÓXICA, SEGÚN LA FICHA'), findsOneWidget);
      await t.runAsync(photos.close);
    });

    testWidgets('sin el libro: ofrece descargarlo', (t) async {
      await t.runAsync(library.load);
      await open(t, phalloides, PlantPhotos(library));
      expect(find.text('Descargar fotos'), findsOneWidget);
      expect(find.textContaining('11 MB'), findsOneWidget);
    });

    testWidgets('ficha de Centinela: sin página y con enlaces para comprobarla', (t) async {
      await t.runAsync(library.load);
      await open(t, ricino, PlantPhotos(library));
      await t.scrollUntilVisible(
        find.textContaining('Para comprobarlo'),
        400,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.textContaining('es.wikipedia.org/wiki/Ricinus_communis'), findsOneWidget);
      expect(find.textContaining('página'), findsNothing);
    });
  });
}
