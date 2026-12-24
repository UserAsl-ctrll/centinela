import 'dart:io';

import 'package:centinela/core/ask.dart';
import 'package:centinela/core/plants.dart';
import 'package:centinela/core/safety.dart';
import 'package:centinela/core/zim.dart';
import 'package:flutter_test/flutter_test.dart';

class _Book implements AskBook {
  _Book(this.articles);
  final Map<String, ({String title, String text})> articles;
  @override
  String get id => 'manual';
  @override
  String get title => 'Manual de supervivencia';
  @override
  Future<List<String>> candidates(List<String> words, int limit) async => articles.keys.toList();
  @override
  Future<({String title, String text})?> article(String path) async => articles[path];
}

class _Broken implements AskBook {
  @override
  String get id => 'roto';
  @override
  String get title => 'Roto';
  @override
  Future<List<String>> candidates(List<String> words, int limit) => throw StateError('dañado');
  @override
  Future<({String title, String text})?> article(String path) async => null;
}

Plant plant(String name, {String? general, int danger = 0, String? warning}) => Plant(
  scientific: 'Planta $name',
  family: 'Familia',
  names: [name],
  group: 'planta',
  edible: danger == 0,
  toxic: danger > 0,
  danger: danger,
  source: (work: 'Test', page: 0, authors: ''),
  general: general,
  warning: warning,
);

void main() {
  final safety = Safety.parse(File('assets/saber/seguridad.json').readAsStringSync());
  final manual = _Book({
    'agua': (
      title: 'Conseguir agua',
      text: '''<html><head><style>p{color:red}</style></head><body>
        <h1>Conseguir agua</h1>
        <p>Para potabilizar el agua, hiérvela al menos un minuto; en altura, tres minutos.</p>
        <p>Si no puedes hervirla, usa pastillas potabilizadoras y espera 30 minutos antes de beber.</p>
        <script>alert(1)</script>
        <p>El rocío se recoge al amanecer con un paño sobre la hierba &amp; luego se escurre.</p>
      </body></html>''',
    ),
    'fuego': (
      title: 'Hacer fuego',
      text: '<p>Para encender fuego necesitas yesca seca, astillas y leña de varios grosores.</p>',
    ),
  });

  test('palabras de la pregunta: sin tildes, sin vacías y sin repetir', () {
    expect(Ask.terms('¿Cómo puedo potabilizar el AGUA del río, el agua?'), ['potabilizar', 'agua', 'rio']);
    expect(Ask.terms('¿qué es eso?'), isEmpty);
    expect(Ask.stem('raíces'.replaceAll('í', 'i')), 'raiz');
    expect(Ask.stem('hongos'), 'hongo');
  });

  test('HTML a párrafos: sin scripts ni estilos, con entidades', () {
    final ps = Ask.paragraphs(manual.articles['agua']!.text);
    expect(ps, hasLength(3));
    expect(ps.first, startsWith('Para potabilizar el agua'));
    expect(ps.join(), isNot(contains('alert')));
    expect(ps.join(), isNot(contains('color:red')));
    expect(ps.last, contains('hierba & luego'));
  });

  test('responde con el párrafo que toca y dice de dónde sale', () async {
    final a = await Ask.answer('¿Cómo potabilizo agua sin hervirla?', books: [manual]);
    expect(a.empty, isFalse);
    expect(a.urgent, isFalse);
    final top = a.hits.first.passage;
    expect(top.text, contains('hervirla'));
    expect(top.source, 'Manual de supervivencia');
    expect(top.title, 'Conseguir agua');
    expect(top.book, 'manual');
    expect(top.path, 'agua');
    expect(a.hits.every((h) => h.passage.title == 'Conseguir agua'), isTrue, reason: 'el fuego no pinta nada');
    expect(a.hits.length, lessThanOrEqualTo(Ask.maxPerArticle));
  });

  test('si la biblioteca no lo dice, no se inventa nada', () async {
    final a = await Ask.answer('¿Cuál es la capital de Mongolia?', books: [manual]);
    expect(a.empty, isTrue);
  });

  test('una urgencia lo dice antes que nada', () async {
    final a = await Ask.answer('Sangra mucho la herida', books: [manual], safety: safety);
    expect(a.urgent, isTrue);
    expect(a.safety.alarms.first.id, 'hemorragia');
    expect((await Ask.answer('¿Cómo hago fuego?', books: [manual], safety: safety)).urgent, isFalse);
    final now = await Ask.answer('¡¡no respira!!', safety: safety);
    expect(now.urgent, isTrue, reason: 'aunque no haya nada que buscar');
  });

  test('lista negra: aviso fijo y sin sus usos medicinales', () async {
    final plants = PlantBook([
      Plant(
        scientific: 'Digitalis purpurea L.',
        family: 'Plantaginaceae',
        names: ['dedalera'],
        group: 'planta',
        edible: false,
        toxic: true,
        danger: 1,
        source: (work: 'Test', page: 0, authors: ''),
        general: 'La dedalera crece en bordes de bosque.',
        medicine: [
          (title: 'Medicina-Sistema circulatorio', text: 'La infusión de dedalera se tomaba para el corazón.'),
        ],
      ),
    ]);
    final a = await Ask.answer('infusión de dedalera para el corazón', plants: plants, safety: safety);
    expect(a.safety.banned.single.id, 'dedalera');
    expect(a.hits.map((h) => h.passage.text).join(), isNot(contains('se tomaba')));
    expect(a.warnings, isEmpty, reason: 'ya lleva el aviso fijo de la lista negra');
  });

  test('plantas: responde con su ficha y avisa si es tóxica', () async {
    final plants = PlantBook([
      plant('Saúco', general: 'Las flores del saúco se comen rebozadas; las bayas, solo cocinadas.'),
      plant('Cicuta', general: 'La cicuta se confunde con el perejil y el hinojo silvestre.', danger: 2, warning: 'Mortal.'),
    ]);
    final a = await Ask.answer('¿Se puede confundir el perejil con algo?', plants: plants);
    expect(a.hits.first.passage.title, 'Cicuta');
    expect(a.hits.first.passage.source, 'Fichas de plantas');
    expect(a.warnings, ['Cicuta: Mortal.']);
  });

  test('un libro dañado no deja sin respuesta', () async {
    final a = await Ask.answer('encender fuego con yesca', books: [_Broken(), manual]);
    expect(a.hits.first.passage.title, 'Hacer fuego');
  });

  test('párrafos largos se cortan por una palabra', () {
    final long = AskPassage(text: 'agua ${'palabra ' * 200}', title: 't', source: 's');
    final h = Ask.rank([long], ['agua']).single;
    expect(h.passage.text.length, lessThanOrEqualTo(Ask.maxPassageChars + 1));
    expect(h.passage.text, endsWith('…'));
  });

  test('con un ZIM de verdad: busca en sus artículos y cita la ruta', () async {
    final zim = await ZimArchive.openFile('test/fixtures/saber_test.zim');
    addTearDown(zim.close);
    final book = ZimAskBook(id: 'prueba', title: 'Biblioteca de prueba', zim: zim, index: await ZimTitleIndex.build(zim));
    final a = await Ask.answer('¿Qué hago con una quemadura?', books: [book]);
    final top = a.hits.first.passage;
    expect(top.text, 'Enfría la quemadura con agua corriente durante 20 minutos.');
    expect(top.title, 'Quemaduras');
    expect(top.path, 'Quemaduras');
    expect(top.book, 'prueba');
  });
}
