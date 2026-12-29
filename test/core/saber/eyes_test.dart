import 'dart:io';
import 'dart:typed_data';

import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/plants.dart';
import 'package:centinela/core/saber/here.dart';
import 'package:centinela/core/saber/label.dart';
import 'package:centinela/core/saber/look.dart';
import 'package:centinela/core/saber/plant_eye.dart';
import 'package:centinela/core/safety.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  final now = DateTime(2026, 12, 29, 21);

  group('planta', () {
    final labels = PlantLabels.parse(File('assets/saber/iris/especies.json').readAsStringSync());
    final safety = Safety.parse(File('assets/saber/seguridad.json').readAsStringSync());
    final book = PlantBook.fromAssets(
      plants: File('assets/saber/plantas.json').readAsStringSync(),
      poisons: File('assets/saber/venenosas.json').readAsStringSync(),
      keys: File('assets/saber/reconocer.json').readAsStringSync(),
    );
    List<double> scores(Map<String, double> s) => [for (final x in labels.species) s[x] ?? 0.0];
    PlantSight see(List<Map<String, double>> photos) =>
        PlantEye.read([for (final p in photos) scores(p)], labels, book: book, safety: safety);

    test('la foto se reduce como en el entrenamiento (valores de Pillow)', () {
      final im = img.decodePng(File('test/fixtures/ojo.png').readAsBytesSync())!.convert(numChannels: 4);
      final t = PlantEye.tensor(Uint8List.fromList(im.toUint8List()), im.width, im.height);
      expect(t.length, 320 * 320 * 3);
      const want = {
        (0, 0): [46, 47, 144],
        (319, 319): [122, 206, 219],
        (10, 200): [132, 53, 84],
        (160, 160): [230, 127, 61],
        (300, 17): [152, 197, 29],
        (77, 251): [32, 86, 218],
      };
      want.forEach((p, rgb) {
        for (var c = 0; c < 3; c++) {
          expect(t[(p.$2 * 320 + p.$1) * 3 + c], closeTo(rgb[c], 1.6), reason: '$p canal $c');
        }
      });
    });

    test('las especies son las del modelo, y el modelo es el que se comprobó', () {
      expect(labels.species, hasLength(1569));
      expect(labels.species.toSet(), hasLength(1569));
      expect(File('assets/saber/iris/plantas.tflite').lengthSync(), 9005584);
      // Lo que se le dice a la persona que no conoce, de verdad no lo conoce.
      for (final s in ['Conium maculatum', 'Cicuta virosa', 'Oenanthe crocata', 'Mandragora autumnalis', 'Amanita phalloides']) {
        expect(labels.species, isNot(contains(s)));
      }
    });

    test('una destaca: clara, con su ficha', () {
      final r = see([
        {'Hypericum perforatum': .95, 'Ribes aureum': .02},
      ]);
      expect(r.verdict, PlantVerdict.clear);
      expect(r.guesses.first.plant, isNotNull);
      expect(r.guesses.first.likeness, 'Se parece mucho');
    });

    test('dudosa: varias; dos fotos se suman', () {
      final a = {'Sambucus nigra': .4, 'Sambucus ebulus': .35};
      expect(see([a]).verdict, PlantVerdict.several);
      final two = see([
        a,
        {'Sambucus nigra': .97},
      ]);
      expect(two.guesses.first.scientific, 'Sambucus nigra');
      expect(two.guesses.first.score, greaterThan(.7));
    });

    test('no la reconoce: lo dice y no da nombres', () {
      final r = see([
        {for (final s in labels.species.take(20)) s: .05},
      ]);
      expect(r.verdict, PlantVerdict.none);
      expect(r.guesses, isEmpty);
    });

    test('las venenosas llevan su aviso aunque el nombre se escriba de otra manera', () {
      final b = see([
        {'Atropa bella-donna': .9},
      ]).guesses.first;
      expect(b.dangerous, isTrue);
      expect(b.plant, isNotNull);
      expect(
        see([
          {'Allium ursinum': .9},
        ]).guesses.first.confusions,
        isNotEmpty,
      );
    });

    test('la familia de la cicuta avisa siempre, sea cual sea la candidata', () {
      for (final s in ['Anthriscus cerefolium', 'Daucus carota', 'Petroselinum crispum', 'Oenanthe javanica']) {
        expect(
          see([
            {s: .9},
          ]).hemlockKin,
          isTrue,
          reason: s,
        );
      }
      expect(
        see([
          {'Quercus robur': .9},
        ]).hemlockKin,
        isFalse,
      );
    });
  });

  group('etiqueta', () {
    LabelDate main(String t) => LabelReader.read(t).main!;
    void check(String text, DateTime date, DateKind kind, {bool month = false}) {
      final d = main(text);
      expect((d.date, d.kind, d.monthOnly), (date, kind, month), reason: text);
    }

    test('las marcas y las fechas de los envases de aquí', () {
      check('TENMINSTE HOUDBAAR TOT:\n12/03/2027', DateTime.utc(2027, 3, 12), DateKind.bestBefore);
      check('À consommer de préférence avant le 05.2027', DateTime.utc(2027, 5, 31), DateKind.bestBefore, month: true);
      check('Te gebruiken tot 02-01-27', DateTime.utc(2027, 1, 2), DateKind.useBy);
      check("À consommer jusqu'au : 31/12/26", DateTime.utc(2026, 12, 31), DateKind.useBy);
      check('Consumir preferentemente antes del fin de: JUN 2028', DateTime.utc(2028, 6, 30), DateKind.bestBefore, month: true);
      check('Fecha de caducidad\nL2231\n15 ENE 2027', DateTime.utc(2027, 1, 15), DateKind.useBy);
      check('BEST BEFORE 2027-08-09', DateTime.utc(2027, 8, 9), DateKind.bestBefore);
      check('Mindestens haltbar bis Ende: 11/2027', DateTime.utc(2027, 11, 30), DateKind.bestBefore, month: true);
      check('EXP 03/28', DateTime.utc(2028, 3, 31), DateKind.expiry, month: true);
      check('24 déc 2026', DateTime.utc(2026, 12, 24), DateKind.unknown);
    });

    test('la de fabricación no cuenta, y manda la de caducidad', () {
      final r = LabelReader.read('PROD 01/02/2026\nEXP 01/02/2029');
      expect(r.dates.single.date, DateTime.utc(2029, 2));
      final two = LabelReader.read('THT 10/10/2027\nTe gebruiken tot 05/01/2027');
      expect(two.main!.kind, DateKind.useBy);
    });

    test('ni precios, ni pesos, ni teléfonos', () {
      expect(LabelReader.read('Peso neto 500 g\n2,45 €\nTel 02 123 45 67\nLote 22 11 88').dates, isEmpty);
      expect(LabelReader.read('Énergie 1520/360 kJ/kcal\nper 100 g').dates, isEmpty);
    });

    test('alérgenos en cinco idiomas, sin confundir trozos de palabra', () {
      expect(LabelReader.read('Ingrédients: farine de blé, beurre, œufs, noisettes').allergens, ['Gluten', 'Leche', 'Huevo', 'Frutos de cáscara']);
      expect(LabelReader.read('Bevat: melk, soja. Kan sporen van pinda bevatten').allergens, ['Leche', 'Cacahuete', 'Soja']);
      expect(LabelReader.read('Volkoren tarwebloem, magere melkpoeder, eigeel, hazelnootpasta').allergens, [
        'Gluten', 'Leche', 'Huevo', 'Frutos de cáscara', //
      ]);
      expect(LabelReader.read('Contiene sulfitos y apio').allergens, ['Apio', 'Sulfitos']);
      expect(LabelReader.read('Tomate, agua, sal, servicio, visita').allergens, isEmpty);
    });

    test('caducado: ni probarlo. Preferente: míralo. Nunca «es seguro»', () {
      ({String title, String text, bool bad}) say(String t) {
        final r = LabelReader.read(t);
        return LabelReader.say(r, r.main!, now);
      }

      final old = say('Te gebruiken tot 20/12/2026');
      expect(old.bad, isTrue);
      expect(old.title, 'Caducó hace 9 días');
      expect(old.text, contains('no lo comas ni lo pruebes'));
      final best = say('THT 01/06/2026');
      expect(best.bad, isFalse);
      expect(best.text, contains('lata está hinchada'));
      final drug = say('Paracetamol 500 mg comprimidos\nEXP 10/2026');
      expect(drug.title, startsWith('Medicamento caducado'));
      expect(drug.text, contains('farmacia'));
      expect(say('Te gebruiken tot 29/12/2026').title, 'Caduca hoy');
      expect(say('12/2026').text, contains('No he leído si es de caducidad'));
      for (final t in ['THT 01/06/2026', 'THT 01/06/2028', 'Te gebruiken tot 05/01/2027', '12/03/2027']) {
        expect(say(t).text, isNot(matches(RegExp(r'\b(es seguro|puedes comerlo|se puede comer)\b'))));
      }
    });
  });

  group('lo que se ve', () {
    test('lee el formato, también con adornos', () {
      final r = LookPrompt.read(
        '**VEO:** Un cable eléctrico caído sobre la calzada mojada.\n**PELIGROS:** electrocución; incendio.\n'
        '**NO SE SABE:** Si el cable tiene corriente.\n',
      );
      expect(r.seen, startsWith('Un cable'));
      expect(r.dangers, ['Electrocución.', 'Incendio.']);
      expect(r.unknown, contains('corriente'));
    });

    test('si piensa en voz alta, vale lo último', () {
      final r = LookPrompt.read('Voy a analizar.\n1. VEO: algo\n2. PELIGROS: fuego\n\nVEO: Una víbora en un tronco.\nPELIGROS: mordedura\nNO SE SABE: nada');
      expect(r.seen, 'Una víbora en un tronco.');
      expect(r.dangers, ['Mordedura.']);
    });

    test('lo que siempre hay que decir sale aunque la IA no vea peligro', () {
      List<LookRule> of(String seen) => LookRule.of(PhotoLook(seen: seen));
      expect(of('Un racimo de bayas negras está colgando de una rama.').first.note, contains('No las comas'));
      expect(of('Dos setas grandes y blancas en el suelo.').first.note, contains('Ninguna foto sirve'));
      expect(of('Una serpiente de color marrón entre hojas secas.').first.guides, ['salud_vibora']);
      expect(of('Un edificio de dos pisos, con humo denso.').first.guides, contains('casa_incendio'));
      expect(of('Un vehículo todoterreno está atravesando agua con fuerza.').first.note, contains('No lo cruces'));
      expect(of('Una pared blanca con dos cuadros.'), isEmpty);
      final guides = File('assets/saber/guias.json').readAsStringSync();
      for (final r in LookRule.all) {
        for (final g in r.guides) {
          expect(guides, contains('"id":"$g"'));
        }
      }
    });

    test('si repite las instrucciones, no se enseña', () {
      expect(LookPrompt.read('Aquí está el análisis.\n* VEO: (qué es lo principal, 1-2 frases)\n* PELIGROS: cosas que se ven').empty, isTrue);
    });

    test('no llama peligro a cualquier cosa', () {
      final r = LookPrompt.read('VEO: Ramas en el suelo.\nPELIGROS: Ramas secas; No se distingue ningún peligro inmediato; vidrios rotos');
      expect(r.dangers, ['Vidrios rotos.']);
      expect(LookPrompt.read('VEO: x\nPELIGROS: Botella de líquido; caja de producto').dangers, isEmpty);
    });

    test('no deja decir que se come, que es seguro, dosis ni diagnósticos', () {
      final r = LookPrompt.read(
        'VEO: Una seta blanca con anillo. Es comestible.\nPELIGROS: ninguno a la vista\nNO SE SABE: No se puede saber si es comestible.\n'
        'RESPUESTA: Sí, se puede comer. Es un lugar seguro. Tome 500 mg. No comas setas por una foto.',
      );
      expect(r.seen, 'Una seta blanca con anillo.');
      expect(r.dangers, isEmpty);
      expect(r.unknown, contains('comestible'));
      expect(r.answer, 'No comas setas por una foto.');
      expect(r.dropped, 4);
    });
  });

  group('aquí y ahora', () {
    test('reconoce lo que se pregunta sin quitarle preguntas a las guías', () {
      HereTopic? of(String q) => HereAsk.of(q)?.topic;
      expect(HereAsk.of('¿Dónde hay agua cerca?')!.kind, WaypointKind.water);
      expect(HereAsk.of('llévame a la farmacia más cercana')!.kind, WaypointKind.health);
      expect(HereAsk.of('¿dónde está el supermercado?')!.kind, WaypointKind.food);
      expect(of('¿Qué pasa hoy?'), HereTopic.day);
      expect(of('¿hay algún peligro?'), HereTopic.day);
      expect(of('¿Va a haber guerra?'), HereTopic.day);
      expect(of('¿Qué me falta por preparar?'), HereTopic.prepare);
      expect(of('¿A qué hora anochece?'), HereTopic.light);
      expect(of('¿cuánta batería me queda?'), HereTopic.battery);
      expect(of('¿Dónde estoy?'), HereTopic.place);
      for (final q in [
        '¿Cómo potabilizo agua?',
        '¿Cómo hago fuego con lluvia?',
        '¿Qué pasa si bebo agua de mar?',
        '¿Cómo encuentro agua cerca de un río?',
        '¿Hay peligro si como setas crudas?',
        '¿Qué siembro para tener comida en invierno?',
        'me duele la cabeza',
        '¿Cómo construyo un refugio?',
        '¿Dónde pongo la trampa?',
      ]) {
        expect(of(q), isNull, reason: q);
      }
    });

    test('contesta con lo que sabe, y si no lo sabe lo dice', () async {
      final bus = EventBus();
      final board = Blackboard(bus);
      expect(Here.light(board, now).title, Here.noFix);
      expect(Here.battery(board).title, contains('Aún no sé'));
      bus
        ..publish(BatteryStatus(source: 't', at: now, level: 40, charging: false))
        ..publish(BatteryForecast(source: 't', at: now, level: 40, percentPerHour: 10, minutesToEmpty: 210));
      await pumpEventQueue();
      expect(Here.battery(board).title, '40 %: unas 3 h 30 min a este ritmo');
      expect(Here.prepare(board, now, const {}).lines, hasLength(3));
    });
  });
}
