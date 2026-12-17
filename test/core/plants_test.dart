import 'dart:io';

import 'package:centinela/app/screens/plant_screen.dart';
import 'package:centinela/app/screens/saber_screen.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/plants.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// La base real que lleva la app (tool/saber/build_plantas.py).
final book = PlantBook.parse(File('assets/saber/plantas.json').readAsStringSync());

Plant byName(String scientific) => book.plants.firstWhere((p) => p.scientific.startsWith(scientific));

void main() {
  group('base de plantas', () {
    test('trae las fichas del inventario, con su fuente', () {
      expect(book.plants.length, greaterThan(300));
      expect(book.source, contains('Inventario Español'));
      for (final p in book.plants) {
        expect(p.names, isNotEmpty, reason: p.scientific);
        expect(p.source.page, greaterThan(0), reason: p.scientific);
        expect(p.description ?? p.general, isNotNull, reason: p.scientific);
      }
    });

    test('las venenosas clave de España están y avisan', () {
      for (final s in [
        'Conium maculatum',
        'Nerium oleander',
        'Taxus baccata',
        'Aconitum napellus',
        'Atropa belladonna',
        'Datura stramonium',
        'Digitalis purpurea',
        'Mandragora autumnalis',
      ]) {
        final p = byName(s);
        expect(p.toxic, isTrue, reason: s);
        expect(p.warning, isNotEmpty, reason: s);
      }
      expect(byName('Conium maculatum').danger, 2);
      expect(byName('Conium maculatum').medicinal, isFalse, reason: 'mortal: no se ofrece como medicinal');
      expect(book.search('', filter: PlantFilter.medicinal).any((p) => p.danger == 2), isFalse);
      expect(byName('Taxus baccata').danger, 2);
    });

    test('las comestibles de siempre se marcan como tales', () {
      for (final s in [
        'Silene vulgaris',
        'Scolymus hispanicus',
        'Portulaca oleracea',
        'Rubus ulmifolius',
        'Foeniculum vulgare',
        'Arbutus unedo',
      ]) {
        expect(byName(s).edible, isTrue, reason: s);
        expect(byName(s).food, isNotEmpty, reason: s);
      }
    });

    test('la berra avisa de que se confunde con el berro', () {
      final berra = byName('Apium nodiflorum');
      expect(berra.confusions.join(' '), contains('berro'));
    });
  });

  group('búsqueda', () {
    test('sin tildes ni mayúsculas, primero por nombre', () {
      expect(book.search('SAUCO').first.scientific, startsWith('Sambucus'));
      expect(book.search('cicuta').first.scientific, startsWith('Conium'));
      expect(book.search('Taxus').first.name, 'tejo');
    });

    test('también por lo que dice la ficha', () {
      final r = book.search('mermelada');
      expect(r.length, greaterThan(3));
      expect(r.any((p) => p.scientific.startsWith('Arbutus')), isTrue);
    });

    test('los filtros se combinan con la búsqueda', () {
      final toxic = book.search('', filter: PlantFilter.toxic);
      expect(toxic.every((p) => p.toxic), isTrue);
      expect(book.count(PlantFilter.edible), greaterThan(100));
      expect(book.search('cicuta', filter: PlantFilter.edible).any((p) => p.scientific.startsWith('Conium')), isFalse);
    });

    test('fold quita tildes', () => expect(fold('Árbol Ñandú güito'), 'arbol nandu guito'));
  });

  group('pantallas', () {
    setUp(() => Ui.use(Palette.light));

    testWidgets('Saber: aviso de intoxicación, filtros y ficha', (t) async {
      t.view.physicalSize = const Size(390 * 2, 844 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final dialed = <String>[];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SaberScreen(book: Future.value(book), dial: dialed.add),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('SI ALGUIEN SE INTOXICA'), findsOneWidget);
      await t.tap(find.text('Toxicología 91 562 04 20'));
      expect(dialed, ['915620420']);

      await t.enterText(find.byType(TextField), 'cicuta');
      await t.pumpAndSettle();
      expect(find.text('Cicuta'), findsOneWidget);
      await t.tap(find.text('Cicuta'));
      await t.pumpAndSettle();
      expect(find.byType(PlantScreen), findsOneWidget);
      expect(find.text('MUY TÓXICA'), findsWidgets);
      await t.scrollUntilVisible(find.textContaining('Fuente: IECTB'), 400, scrollable: find.byType(Scrollable).last);
      expect(find.textContaining('Fuente: IECTB'), findsOneWidget);
    });
  });
}
