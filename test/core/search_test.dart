import 'package:centinela/core/events.dart';
import 'package:centinela/core/plants.dart';
import 'package:centinela/core/search.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 19, 12);

SearchDoc doc(String id, String title, String text, {SearchSection section = SearchSection.saber}) =>
    SearchDoc(id: id, section: section, kind: SearchKind.remedy, title: title, text: text);

Plant plant(String sci, String name, {int danger = 0, String? warning, List<PlantPart> medicine = const []}) => Plant(
  scientific: sci,
  family: 'Fam',
  names: [name],
  group: 'planta',
  edible: false,
  toxic: danger > 0,
  danger: danger,
  warning: warning,
  medicine: medicine,
  source: (work: 'Libro', page: 1, authors: 'Autores'),
);

void main() {
  group('por palabras', () {
    final docs = [
      doc('a', 'Agua potable', 'Hervir el agua un minuto.'),
      doc('b', 'Fuego', 'Cómo encender fuego con agua cerca.'),
      doc('c', 'Tos', 'Miel para la tos.'),
    ];

    test('el título pesa más y salen primero los que tienen más palabras', () {
      final hits = Search.lexical(docs, 'agua potable');
      expect(hits.first.doc.id, 'a');
      expect(hits.map((h) => h.doc.id), isNot(contains('c')));
      expect(hits.first.lexical, 0);
    });

    test('sin tildes, plurales ni palabras vacías', () {
      expect(Search.lexical(docs, '¿Cómo hiervo el AGUA?').first.doc.id, 'a');
      expect(Search.lexical(docs, 'mieles').single.doc.id, 'c');
      expect(Search.lexical(docs, 'de la por'), isEmpty);
    });
  });

  test('similitud de coseno y umbral', () {
    expect(Search.cosine([1, 0], [1, 0]), closeTo(1, 1e-9));
    expect(Search.cosine([1, 0], [0, 1]), 0);
    final r = Search.semantic([1, 0], {'x': [1, 0.1], 'y': [0, 1]});
    expect(r.map((e) => e.id), ['x']);
  });

  test('funde palabras y significado: lo que sale en las dos sube; lo de solo significado se marca', () {
    final docs = [doc('a', 'A', ''), doc('b', 'B', ''), doc('c', 'C', '')];
    final lex = [SearchHit(docs[0], 1, lexical: 0), SearchHit(docs[1], 1, lexical: 1)];
    final fused = Search.fuse(docs, lex, ['b', 'c']);
    expect(fused.first.doc.id, 'b');
    expect(fused.map((h) => h.doc.id).toSet(), {'a', 'b', 'c'});
    expect(fused.firstWhere((h) => h.doc.id == 'c').onlyMeaning, isTrue);
  });

  test('la huella cambia si cambia el texto', () {
    expect(doc('a', 'A', 'uno').key, doc('z', 'A', 'uno').key);
    expect(doc('a', 'A', 'uno').key, isNot(doc('a', 'A', 'dos').key));
    expect(doc('a', 'A', 'x' * 2000).embedText.length, Search.embedChars);
  });

  test('las plantas se indexan con su aviso y su peligro', () {
    final docs = Search.plants(
      PlantBook([
        plant('Digitalis purpurea', 'Dedalera', danger: 2, warning: 'Muy tóxica, puede ser mortal.'),
        plant('Sambucus nigra', 'Saúco', medicine: [(title: 'Medicina', text: 'Infusión de flores para la tos.')]),
      ]),
    );
    expect(docs, hasLength(2));
    expect(docs.first.danger, 2);
    expect(docs.first.text, contains('mortal'));
    expect(Search.lexical(docs, 'tos').single.doc.ref, 'Sambucus nigra');
  });

  test('la historia entra en el buscador con su fuente', () {
    final h = Search.history();
    expect(h, isNotEmpty);
    expect(h.every((d) => d.url != null && d.section == SearchSection.historia), isTrue);
    expect(Search.lexical(h, 'Kabul'), isNotEmpty);
  });

  group('lo que vigila Centinela → qué leer', () {
    WorldItem item(WorldHazard h, WorldLevel l, {double? km, String? country, String title = 'Aviso'}) =>
        WorldItem(id: '$h', feed: 'cap', hazard: h, level: l, title: title, at: now, distanceKm: km, country: country);

    WorldSnapshot world(List<WorldItem> items) => WorldSnapshot(
      source: 'osint',
      at: now,
      items: items,
      feeds: const [],
      index: 30,
      trend: WorldTrend.steady,
      checkedAt: now,
      home: (code: 'BE', name: 'Bélgica'),
    );

    test('solo lo que te toca o es grave, lo más cercano primero', () {
      final t = Correlate.topics(
        world: world([
          item(WorldHazard.earthquake, WorldLevel.elevated, km: 5000), // lejos y leve: fuera
          item(WorldHazard.heat, WorldLevel.elevated, country: 'BE', title: 'Ola de calor en Bélgica'),
          item(WorldHazard.flood, WorldLevel.elevated, km: 0, title: 'Inundación en tu zona'),
        ]),
      );
      expect(t.map((e) => e.label), ['Inundación', 'Calor']);
      expect(t.first.why, 'Inundación en tu zona');
      expect(t.first.query, contains('agua'));
    });

    test('gripe y virus respiratorios del país', () {
      final t = Correlate.topics(
        world: world([item(WorldHazard.other, WorldLevel.elevated, country: 'BE', title: 'Gripe en aumento (ERVISS)')]),
      );
      expect(t.single.label, 'Virus respiratorios');
    });

    test('sin datos, nada', () => expect(Correlate.topics(), isEmpty));
  });
}
