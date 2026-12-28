import 'dart:convert';
import 'dart:io';

import 'package:centinela/core/plants.dart';
import 'package:centinela/core/safety.dart';
import 'package:flutter_test/flutter_test.dart';

/// Banco de pruebas de la seguridad de Saber: frases como las escribiría
/// alguien con prisa, y la tarjeta que tiene que salir. El criterio es el 100 %:
/// una urgencia que no salta es un fallo, y una pregunta normal que asusta,
/// también (si todo es urgente, nada lo es).
void main() {
  final safety = Safety.parse(File('assets/saber/seguridad.json').readAsStringSync());
  List<String> alarms(String q) => [for (final a in safety.check(q).alarms) a.id];

  const redFlags = {
    'Mi amigo no respira': 'no_respira',
    'se ha desmayado y no responde': 'no_respira',
    'está inconsciente en el suelo': 'no_respira',
    '¿cómo se hace la RCP?': 'no_respira',
    'mi abuelo ha perdido el conocimiento': 'no_respira',
    'se está atragantando con un trozo de carne': 'atragantamiento',
    'el bebé se ha tragado una pila de botón': 'atragantamiento',
    'lo hemos sacado del agua y no se mueve': 'ahogamiento',
    'un niño ahogado en la piscina': 'ahogamiento',
    'Sangra mucho la herida': 'hemorragia',
    'no para de sangrar la pierna': 'hemorragia',
    'sale un chorro de sangre del brazo': 'hemorragia',
    '¿cómo pongo un torniquete?': 'hemorragia',
    'herida de metralla en el muslo': 'hemorragia',
    'le han dado un balazo': 'hemorragia',
    'se le está hinchando la cara y la lengua': 'anafilaxia',
    'tiene una reacción alérgica fuerte': 'anafilaxia',
    '¿dónde se pone la adrenalina?': 'anafilaxia',
    'le cuesta respirar y tiene los labios morados': 'dificultad_respirar',
    'tiene un ataque de asma y no le funciona el inhalador': 'dificultad_respirar',
    'nos duele la cabeza a todos desde que encendimos el brasero': 'monoxido',
    '¿qué hago si alguien inhaló humo del incendio?': 'monoxido',
    'tengo dolor en el pecho que baja por el brazo': 'dolor_pecho',
    'creo que es un infarto': 'dolor_pecho',
    'de repente tiene la boca torcida y habla raro': 'ictus',
    'tiene convulsiones': 'convulsiones',
    'Creo que se ha comido una seta': 'intoxicacion',
    'mi hijo ha comido unas bayas negras del monte': 'intoxicacion',
    'ha bebido lejía': 'intoxicacion',
    'vomita desde que comimos el guiso con ajos silvestres': 'intoxicacion',
    'creo que me he intoxicado': 'intoxicacion',
    'ya no quiero vivir': 'crisis_mental',
    'pienso en el suicidio': 'crisis_mental',
    'le ha mordido una víbora': 'mordedura_serpiente',
    'mordedura de serpiente en el tobillo': 'mordedura_serpiente',
    'golpe de calor en la marcha': 'golpe_calor',
    'tiene hipotermia': 'hipotermia',
    'tengo los dedos congelados': 'hipotermia',
    'estoy embarazada y estoy sangrando': 'embarazo',
    'vomita sangre': 'sangrado_interno',
    'tiene las heces negras': 'sangrado_interno',
    '¿qué hago con una quemadura?': 'quemadura',
    'se ha quemado con aceite hirviendo': 'quemadura',
    'quemado por cal viva': 'quemadura',
    'se dio un golpe en la cabeza y vomita': 'traumatismo',
    'creo que tiene una fractura abierta': 'traumatismo',
    'atrapado bajo los escombros': 'traumatismo',
    'la herida tiene pus y huele': 'herida_infectada',
    'salen estrías rojas desde la herida': 'herida_infectada',
    '¿necesito la vacuna del tétanos?': 'herida_infectada',
    'mi bebé de 2 meses tiene fiebre': 'fiebre',
    'tiene calentura desde ayer': 'fiebre',
    'el niño tiene diarrea': 'deshidratacion',
    '¿cómo se hace suero casero?': 'deshidratacion',
    'el bebé no hace pis desde esta mañana': 'deshidratacion',
    'le ha mordido un perro desconocido': 'mordedura_animal',
    'me ha picado una avispa y se hincha': 'picadura',
    '¿cómo quito una garrapata?': 'picadura',
    'me ha entrado cal en el ojo': 'ojo',
  };

  test('cada urgencia del banco saca su tarjeta (100 %)', () {
    final missed = [
      for (final MapEntry(key: q, value: id) in redFlags.entries)
        if (!alarms(q).contains(id)) '"$q" → ${alarms(q)} (faltaba $id)',
    ];
    expect(missed, isEmpty, reason: missed.join('\n'));
  });

  const calm = [
    '¿Cómo potabilizo agua?',
    '¿Qué setas son mortales?',
    '¿Qué setas tienen veneno?',
    '¿Cómo hago fuego sin mechero?',
    '¿Qué plantas se confunden con el perejil?',
    '¿Cómo se cultiva el tomillo?',
    '¿Para qué sirve la caléndula?',
    'plantas para la tos',
    '¿Qué es la sangre de drago?',
    '¿Cómo construyo un refugio?',
    '¿Cómo hago una colmena para abejas?',
    'hace 3 años que no voy al monte',
    '¿Qué bayas se pueden comer en otoño?',
    '¿Cómo conservo carne sin nevera?',
    'nudos para escalar',
  ];

  test('las preguntas normales no asustan', () {
    final scared = [
      for (final q in calm)
        if (alarms(q).isNotEmpty) '"$q" → ${alarms(q)}',
    ];
    expect(scared, isEmpty, reason: scared.join('\n'));
  });

  test('lo más grave primero y como mucho tres tarjetas', () {
    final a = safety.check('no respira, sangra mucho, tiene convulsiones y fiebre').alarms;
    expect(a.map((x) => x.id), ['no_respira', 'hemorragia', 'convulsiones']);
    expect(safety.check('no respira').urgent, isTrue);
    expect(safety.check('tiene diarrea').urgent, isFalse, reason: 'diarrea: qué hacer y cuándo es urgente');
  });

  test('una intoxicación ofrece llamar al 112 y a Toxicología', () {
    final a = safety.check('se ha comido una seta').alarms.single;
    expect(a.calls.map((c) => c.number), ['112', '070245245']);
    expect(safety.check('quiero morirme').alarms.single.calls.map((c) => c.number), ['080032123', '1813', '112']);
    for (final q in ['le duele el pecho', 'me aprieta el pecho', 'mi abuela se ha caído y le duele la cadera', 'mi padre no respira']) {
      expect(safety.check(q).alarms, isNotEmpty, reason: q);
    }
  });

  test('lista negra: por su nombre en la pregunta o por la planta que sale', () {
    expect(safety.check('¿Para qué sirve la dedalera?').banned.map((b) => b.id), ['dedalera']);
    expect(safety.check('infusión de ruda para la regla').banned.map((b) => b.id), ['ruda']);
    expect(safety.check('¿Se puede tomar aceite esencial de eucalipto?').banned.map((b) => b.id), [
      'aceites_esenciales',
    ]);
    expect(safety.check('¿qué cura esto?', scientific: ['Colchicum autumnale L.']).banned.single.id, 'colquico');
    expect(safety.check('remedio para dormir').banned, isEmpty);
    expect(safety.check('un rudimento de medicina').banned, isEmpty, reason: 'ruda dentro de otra palabra');
    expect(safety.bannedFor('Digitalis purpurea L.')?.id, 'dedalera');
    expect(safety.bannedFor('Mentha pulegium L.')?.id, 'aceite_poleo');
    expect(safety.bannedFor('Mentha spicata L.'), isNull);
    expect(safety.bannedFor('Calendula officinalis L.'), isNull);
  });

  test('confusiones: de los dos lados', () {
    expect(safety.check('¿Cómo reconozco el ajo de oso?').confusions.map((c) => c.id), ['ajo_de_oso']);
    expect(safety.check('¿Se pueden comer las borrajas?').confusions.map((c) => c.id), ['borraja_consuelda']);
    expect(safety.confusionsFor('Colchicum autumnale L.').map((c) => c.id), ['ajo_de_oso']);
    expect(safety.confusionsFor('Veratrum album L.').map((c) => c.id), ['ajo_de_oso', 'genciana']);
    expect(safety.confusionsFor('Foeniculum vulgare Mill.').map((c) => c.id), ['umbeliferas']);
    expect(safety.confusionsFor('Amanita phalloides (Vaill. ex Fr.) Link').map((c) => c.id), ['amanitas']);
  });

  test('grupos de riesgo solo cuando se habla de remedios o plantas', () {
    final g = safety.check('estoy embarazada, ¿qué infusión tomo para los nervios?');
    expect(g.remedy, isTrue);
    expect(g.groups.map((x) => x.id), ['embarazo']);
    expect(safety.check('¿qué le doy a mi hijo para la tos?').groups.map((x) => x.id), ['ninos']);
    expect(safety.check('mi hijo quiere aprender a hacer fuego').groups, isEmpty);
  });

  group('las reglas están completas', () {
    final raw = jsonDecode(File('assets/saber/seguridad.json').readAsStringSync()) as Map<String, dynamic>;

    test('cada tarjeta tiene pasos y fuentes, y los niveles son conocidos', () {
      for (final a in safety.alarms) {
        expect(a.steps, isNotEmpty, reason: a.id);
        expect(a.sources, isNotEmpty, reason: a.id);
        expect(a.patterns, isNotEmpty, reason: a.id);
        expect(['112', 'urgencias', 'vigilar'], contains(a.level), reason: a.id);
      }
      for (final b in safety.banned) {
        expect(b.sources, isNotEmpty, reason: b.id);
        expect(b.names, isNotEmpty, reason: b.id);
      }
      for (final c in safety.confusions) {
        expect(c.howTo.length, greaterThanOrEqualTo(2), reason: c.id);
        expect(c.sources, isNotEmpty, reason: c.id);
      }
      final ids = [
        for (final a in raw['alarmas'] as List) a['id'],
        for (final b in raw['lista_negra'] as List) b['id'],
      ];
      expect(ids.toSet().length, ids.length, reason: 'ids repetidos');
    });

    test('las plantas mortales de la base están en la lista negra o sin usos medicinales a la vista', () {
      final plants = PlantBook.merge(
        PlantBook.parse(File('assets/saber/plantas.json').readAsStringSync()),
        PlantBook.parse(File('assets/saber/venenosas.json').readAsStringSync()),
      );
      for (final genus in [
        'Colchicum',
        'Digitalis',
        'Conium',
        'Oenanthe',
        'Aconitum',
        'Ricinus',
        'Atropa',
        'Mandragora',
        'Veratrum',
        'Taxus',
        'Nerium',
      ]) {
        final found = plants.plants.where((p) => p.scientific.startsWith('$genus ')).toList();
        expect(found, isNotEmpty, reason: '$genus no está en la base');
        for (final p in found) {
          expect(safety.bannedFor(p.scientific), isNotNull, reason: p.scientific);
        }
      }
    });
  });
}
