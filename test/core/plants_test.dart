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

/// Las muy tóxicas que el inventario no trae (tool/saber/build_venenosas.py).
final poisons = PlantBook.parse(File('assets/saber/venenosas.json').readAsStringSync());
final all = PlantBook.merge(book, poisons);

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

  group('venenosas que faltaban', () {
    test('plantas y setas mortales de España, completas y con dónde comprobarlo', () {
      final names = poisons.plants.map((p) => p.shortScientific).toSet();
      expect(
        names,
        containsAll([
          'Ricinus communis',
          'Oenanthe crocata',
          'Colchicum autumnale',
          'Nicotiana glauca',
          'Amanita phalloides',
          'Amanita verna',
          'Lepiota brunneoincarnata',
          'Galerina marginata',
          'Cortinarius orellanus',
          'Gyromitra esculenta',
        ]),
      );
      for (final p in poisons.plants) {
        expect(p.toxic && !p.edible && !p.medicinal, isTrue, reason: p.scientific);
        expect(p.danger, greaterThan(0), reason: p.scientific);
        expect(p.warning, isNotEmpty, reason: p.scientific);
        expect(p.description, isNotNull, reason: p.scientific);
        expect(p.habitat, isNotNull, reason: p.scientific);
        expect(p.poison.map((x) => x.title), ['Qué es peligroso', 'Síntomas', 'Qué hacer'], reason: p.scientific);
        expect(p.confusions, isNotEmpty, reason: p.scientific);
        expect(p.links, isNotEmpty, reason: p.scientific);
        expect(p.links.every((l) => l.startsWith('https://')), isTrue);
        expect(p.source.page, 0);
      }
      expect(poisons.plants.where((p) => p.group == 'hongo').length, greaterThanOrEqualTo(10));
      // Las setas mortales avisan de que los síntomas tardan y de que hay que ir ya.
      final phalloides = poisons.plants.firstWhere((p) => p.shortScientific == 'Amanita phalloides');
      expect(phalloides.danger, 2);
      expect(phalloides.poison[1].text, contains('6 a 24 horas'));
      expect(phalloides.poison[2].text, contains('urgencias'));
    });

    test('no repiten ninguna del inventario y se ordenan con ellas', () {
      final inventory = book.plants.map((p) => p.shortScientific).toSet();
      expect(poisons.plants.where((p) => inventory.contains(p.shortScientific)), isEmpty);
      expect(all.plants.length, book.plants.length + poisons.plants.length);
      final names = all.plants.map((p) => fold(p.name)).toList();
      expect(names, [...names]..sort());
    });

    test('se encuentran por su nombre y por aquello con lo que se confunden', () {
      expect(all.search('nabo del diablo').first.shortScientific, 'Oenanthe crocata');
      expect(all.search('ricino').first.shortScientific, 'Ricinus communis');
      expect(all.search('ajo de oso').map((p) => p.shortScientific), contains('Colchicum autumnale'));
      expect(all.search('gurumelo').map((p) => p.shortScientific), contains('Amanita verna'));
      expect(all.search('colmenilla').map((p) => p.shortScientific), contains('Gyromitra esculenta'));
      expect(all.search('', filter: PlantFilter.toxic).length, book.count(PlantFilter.toxic) + poisons.plants.length);
    });

    test('clave de la foto: género y especie, o solo el género', () {
      expect(byName('Sambucus nigra').photoKey, 'sambucus_nigra');
      expect(byName('Hedera').photoKey, 'hedera');
      expect(poisons.plants.first.photoKey, matches(RegExp(r'^[a-z]+(_[a-z]+)?$')));
    });
  });

  group('reconocerla y especies parecidas', () {
    final keys = PlantBook.parseKeys(File('assets/saber/reconocer.json').readAsStringSync());
    final full = PlantBook.fromAssets(
      plants: File('assets/saber/plantas.json').readAsStringSync(),
      poisons: File('assets/saber/venenosas.json').readAsStringSync(),
      keys: File('assets/saber/reconocer.json').readAsStringSync(),
    );
    Plant of(String scientific) => full.plants.firstWhere((p) => p.scientific.startsWith(scientific));

    test('todas las especies tienen su clave y dónde vive, y no sobra ninguna', () {
      expect(full.plants.length, book.plants.length + poisons.plants.length);
      expect(keys.length, full.plants.length);
      for (final p in full.plants) {
        expect(p.recognize, isNotEmpty, reason: p.scientific);
        expect(p.recognize.first.title, 'Clave', reason: p.scientific);
        expect(p.recognize.last.title, 'Dónde', reason: p.scientific);
        expect(p.recognize.every((r) => r.text.trim().isNotEmpty), isTrue, reason: p.scientific);
      }
    });

    test('la clave de las mortales lo dice', () {
      for (final s in ['Conium maculatum', 'Taxus baccata', 'Amanita phalloides', 'Nerium oleander', 'Datura stramonium']) {
        expect(of(s).recognize.first.text, matches(RegExp('[Mm]ortal|[Vv]enen|[Tt]óxic')), reason: s);
      }
    });

    test('las especies relacionadas van aparte, con su aviso si son tóxicas', () {
      final daphne = of('Daphne gnidium');
      expect(daphne.related.map((r) => r.scientific), contains(startsWith('Daphne mezereum')));
      final mezereum = daphne.related.firstWhere((r) => r.scientific.startsWith('Daphne mezereum'));
      expect(mezereum.danger, 2);
      expect(mezereum.warning, startsWith('Al igual que D. gnidium'));
      // Antes el aviso de una aulaga relacionada se colaba en esta, que no es tóxica.
      final genista = of('Genista hirsuta');
      expect(genista.toxic, isFalse);
      expect(genista.description, isNot(contains('\n')));
    });

    test('los avisos son frases enteras, no cortadas tras una abreviatura', () {
      for (final p in full.plants) {
        for (final w in [p.warning, for (final r in p.related) r.warning].whereType<String>()) {
          expect(w[0], isNot(matches(RegExp('[a-zñ]'))), reason: '${p.scientific}: $w');
        }
      }
    });

    test('un nombre de una especie parecida lleva a su ficha', () {
      expect(full.search('acebiño').map((p) => p.scientific), contains(startsWith('Ilex aquifolium')));
    });

    testWidgets('la ficha empieza por cómo reconocerla y pliega las parecidas', (t) async {
      Ui.use(Palette.light);
      t.view.physicalSize = const Size(390 * 2, 844 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(home: PlantScreen(plant: of('Daphne gnidium'))));
      await t.pumpAndSettle();
      final list = find.byType(Scrollable).last;
      await t.scrollUntilVisible(find.text('Cómo reconocerla'), 300, scrollable: list);
      expect(find.text('CLAVE'), findsOneWidget);
      expect(find.textContaining('Muy tóxica.'), findsWidgets);
      await t.scrollUntilVisible(find.text('Otras 2 especies de la misma ficha'), 300, scrollable: list);
      expect(find.text('2 son tóxicas: mira cuáles.'), findsOneWidget);
      expect(find.textContaining('Al igual que D. gnidium'), findsNothing);
      await t.tap(find.text('Otras 2 especies de la misma ficha'));
      await t.pumpAndSettle();
      expect(find.textContaining('Al igual que D. gnidium'), findsOneWidget);
      expect(find.text('Muy tóxica'), findsWidgets);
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
      expect(find.text('Si alguien se intoxica'), findsOneWidget);
      await t.tap(find.text('Toxicología 91 562 04 20'));
      expect(dialed, ['915620420']);

      await t.enterText(find.byType(TextField), 'cicuta');
      await t.pumpAndSettle();
      expect(find.text('Cicuta'), findsOneWidget);
      await t.tap(find.text('Cicuta'));
      await t.pumpAndSettle();
      expect(find.byType(PlantScreen), findsOneWidget);
      await t.scrollUntilVisible(find.text('Muy tóxica'), 300, scrollable: find.byType(Scrollable).last);
      expect(find.text('Muy tóxica'), findsWidgets);
      await t.scrollUntilVisible(find.textContaining('Fuente: IECTB'), 400, scrollable: find.byType(Scrollable).last);
      expect(find.textContaining('Fuente: IECTB'), findsOneWidget);
    });
  });
}
