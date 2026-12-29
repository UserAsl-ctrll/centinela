import 'dart:convert';
import 'dart:io';

import 'package:centinela/core/plants.dart';
import 'package:centinela/core/remedies.dart';
import 'package:centinela/core/saber/ailments.dart';
import 'package:centinela/core/saber/chat.dart';
import 'package:centinela/core/saber/docs.dart';
import 'package:centinela/core/saber/garden.dart';
import 'package:centinela/core/saber/grounding.dart';
import 'package:centinela/core/saber/guides.dart';
import 'package:centinela/core/saber/manuals.dart';
import 'package:centinela/core/saber/videos.dart';
import 'package:flutter_test/flutter_test.dart';

const _a = 'assets/saber';

/// Lo que va de verdad en la app.
final catalog = ManualCatalog.parse(File('$_a/manuales.json').readAsStringSync());
final guides = GuideBook.parse(File('$_a/guias.json').readAsStringSync(), manualRef: catalog.refOf);
final videos = SkillVideo.parse(File('$_a/videos.json').readAsStringSync());
final garden = GardenBook.parse(File('$_a/huerto.json').readAsStringSync());
String unzip(String f) => utf8.decode(gzip.decode(File(f).readAsBytesSync()));
final manuals = [
  for (final c in catalog.cards)
    Manual.fromJson(jsonDecode(unzip('$_a/manuales/${c.id}.json.gz')) as Map<String, dynamic>),
];
final plants = PlantBook.fromAssets(
  plants: File('$_a/plantas.json').readAsStringSync(),
  poisons: File('$_a/venenosas.json').readAsStringSync(),
  keys: File('$_a/reconocer.json').readAsStringSync(),
  belgium: unzip('$_a/belgica.json.gz'),
);
final ailments = AilmentBook.parse(File('$_a/dolencias.json').readAsStringSync());
final remedies = Remedies.parse(File('$_a/remedios.json').readAsStringSync());
final index = DocsIndex.build(guides: guides, ailments: ailments, manuals: manuals, plants: plants);

String? idOf(Doc? d) => d?.guide?.id ?? d?.ailment?.id;

/// Preguntas de andar por casa y la guía o la dolencia que las contesta.
const questions = {
  '¿Cómo hago fuego con lluvia?': 'fuego_lluvia',
  'no tengo mechero y necesito encender una hoguera': 'fuego_sin_mechero',
  'como encender fuego en la nieve': 'fuego_nieve',
  '¿Cómo potabilizo agua?': 'agua_potabilizar',
  '¿puedo beber agua del río?': 'agua_potabilizar',
  'cuántas gotas de lejía por litro': 'agua_potabilizar',
  '¿cuánto hiervo el agua?': 'agua_potabilizar',
  'hacer un filtro de agua casero': 'agua_filtro',
  'dónde busco agua en el campo': 'agua_encontrar',
  'recoger agua de lluvia del tejado': 'agua_lluvia',
  'cómo hago un pozo': 'agua_manantial',
  '¿Cómo limpio una herida?': 'salud_herida',
  'la herida está roja y con pus': 'salud_infeccion',
  'sangra mucho la pierna': 'salud_hemorragia',
  'cómo se pone un torniquete': 'salud_hemorragia',
  'me he quemado con agua hirviendo': 'salud_quemadura',
  'creo que tengo la pierna rota': 'salud_fractura',
  'me torcí el tobillo': 'salud_esguince',
  'cómo quito una garrapata': 'salud_garrapata',
  'me ha mordido una víbora': 'salud_vibora',
  'tengo ampollas en los pies': 'salud_ampollas',
  'diarrea y vómitos desde ayer': 'salud_diarrea',
  'golpe de calor qué hago': 'salud_calor',
  'hacer una camilla para llevar a un herido': 'salud_transportar',
  'está tiritando mucho y no habla bien': 'frio_hipotermia',
  'tengo los dedos blancos y no los siento': 'frio_congelacion',
  'cómo hacer una cueva de nieve': 'frio_refugio_nieve',
  'me he caído en un lago helado': 'frio_hielo',
  'qué hago si hay una avalancha': 'montana_alud',
  'construir un refugio con ramas': 'refugio_ramas',
  'montar una lona como techo': 'refugio_lona',
  'me he perdido en el bosque': 'orientar_perdido',
  'encontrar el norte sin brújula': 'orientar_sol',
  'orientarme por las estrellas': 'orientar_estrellas',
  'cruzar un río andando': 'cruzar_rio',
  'pedir socorro con un espejo': 'senal_espejo',
  'cómo hago señales para que me rescaten': 'senal_rescate',
  '¿Cómo hago una trampa para peces?': 'comida_nasa',
  'pescar sin caña': 'comida_pesca',
  'poner un lazo para conejos': 'comida_lazo',
  'cómo se limpia un pescado': 'comida_pescado',
  'despellejar un conejo': 'comida_despiece',
  'ahumar carne': 'conservar_ahumar',
  'secar fruta para guardarla': 'conservar_secar',
  'hacer conservas en botes': 'conservar_botes',
  'cómo se hace chucrut': 'conservar_fermentar',
  'curar un jamón': 'conservar_curar',
  'cómo empiezo un huerto': 'huerto_empezar',
  'plantar patatas': 'huerto_patata',
  'hacer compost': 'huerto_compost',
  'guardar semillas de tomate': 'huerto_semillas',
  'guardar la cosecha en invierno sin nevera': 'huerto_guardar',
  'los caracoles y babosas se comen las lechugas': 'huerto_plagas',
  'cuidar gallinas': 'animales_gallinas',
  'coger un enjambre de abejas': 'animales_abejas',
  'hacer un estanque para peces': 'animales_peces',
  'qué nudo uso para atar dos cuerdas': 'cuerda_nudos',
  'hacer cuerda con plantas': 'cuerda_plantas',
  'afilar un cuchillo': 'campamento_cuchillo',
  'se ha ido la luz y tengo comida en la nevera': 'casa_cocinar',
  'no hay calefacción en casa': 'casa_calor',
  'cuánta agua guardo en casa': 'casa_agua',
  'qué comida compro para la despensa': 'casa_despensa',
  'qué hago si hay una explosión nuclear': 'nuclear_primeras',
  'hacer una letrina': 'construir_letrina',
  'fuga química cerca de casa': 'quimico_refugio',
  'hay un incendio en casa': 'casa_incendio',
  'se está inundando el sótano': 'casa_inundacion',
  'qué hago en un terremoto': 'casa_terremoto',
  'mi bebé tiene fiebre': 'salud_fiebre_nino',
  'me ha picado una avispa': 'salud_picadura',
  'me duelen las muelas': 'muelas',
  'mi mujer está de parto y no llega la ambulancia': 'salud_parto',
  'cómo hago pan': 'campamento_pan',
  'criar conejos': 'animales_conejos',
  'guardar trigo sin que le entren bichos': 'conservar_grano',
  'leer las curvas de nivel': 'orientar_relieve',
  'cómo se hace jabón': 'herramienta_jabon_duro',
  'cómo se construye una balsa': 'herramienta_balsa',
  'cómo hago unas raquetas de nieve': 'frio_raquetas',
  'cuánta agua necesito al día': 'casa_agua',
  'huele a gas y me duele la cabeza por la estufa': 'salud_monoxido',
  // Curar con plantas.
  'tengo gripe': 'gripe',
  'cómo curo la gripe con plantas': 'gripe',
  'cómo curo una herida con plantas': 'herida',
  'me duele la cabeza': 'cabeza',
  'tengo fiebre': 'fiebre',
  'me duele la garganta': 'garganta',
  'tengo tos con flemas': 'tos',
  'qué planta alivia la tos': 'tos',
  'estoy resfriado': 'resfriado',
  'sinusitis': 'sinusitis',
  'estoy estreñido': 'estrenimiento',
  'hemorroides': 'estrenimiento',
  'me arde el estómago': 'ardor',
  'tengo ganas de vomitar': 'nauseas',
  'me duele la tripa y tengo gases': 'gases',
  'me duele la espalda': 'espalda',
  'me duelen las rodillas': 'articulaciones',
  'me he dado un golpe': 'golpes',
  'dolor de oído': 'oido',
  'la herida está infectada': 'piel_infectada',
  'me pica la piel': 'picor',
  'hongos en los pies': 'hongos',
  'me escuece al orinar': 'orina',
  'me duele la regla': 'regla',
  'no puedo dormir': 'dormir',
  'cómo hago una pomada': 'hierbas_pomada',
  'cómo seco hierbas': 'hierbas_secar',
  'plantas medicinales': 'hierbas_huerto',
  // Trampas y casa propia.
  'trampa en el río': 'trampa_arroyo',
  'trampa para cangrejos': 'trampa_marisco',
  'cómo construyo una casa de barro': 'construir_tierra',
  'cómo hago una cabaña de troncos': 'construir_troncos',
  'tienda de nómadas': 'construir_tienda',
  'techo de paja': 'construir_paja',
  'cómo curto una piel': 'herramienta_curtir',
};

/// Lo que no está escrito: no se contesta.
const offTopic = [
  '¿Quién ganó la liga?',
  'receta de tiramisú',
  'cómo programo en python',
  'invertir en bitcoin',
  'cuál es la capital de Mongolia',
  'arreglar la impresora',
  'letra de una canción de amor',
];

void main() {
  test('las guías: temas, enlaces, vídeos y páginas existen', () {
    expect(guides.guides.length, greaterThan(90));
    final vids = {for (final v in videos) v.id};
    for (final g in guides.guides) {
      expect(guides.topics.map((t) => t.id), contains(g.topic), reason: g.id);
      expect(g.steps.length, greaterThan(2), reason: g.id);
      expect(g.sources, isNotEmpty, reason: g.id);
      for (final s in g.see) {
        expect(guides[s], isNotNull, reason: '${g.id} → $s');
      }
      expect(vids, containsAll(g.videos), reason: g.id);
      for (final s in g.sources) {
        if (s.manual == null) continue;
        final m = manuals.firstWhere((m) => m.id == s.manual, orElse: () => fail('${g.id}: falta ${s.manual}'));
        expect(m.passages.any((p) => p.page == s.page), isTrue, reason: '${g.id}: ${s.label}');
      }
    }
    for (final t in guides.topics) {
      expect(guides.of(t.id), isNotEmpty, reason: t.id);
    }
  });

  test('las de Bélgica: ninguna se da por buena, y las que matan lo dicen', () {
    final be = plants.plants.where((p) => p.fromWiki).toList();
    expect(be.length, greaterThan(800));
    for (final p in be) {
      expect(p.edible, isFalse, reason: p.scientific);
      expect(p.food, isEmpty, reason: p.scientific);
      final said = fold('${p.description} ${p.habitat} ${p.confusions.join()} ${p.names.join(' ')}');
      expect(said, isNot(contains('comestible')), reason: p.scientific);
    }
    for (final s in ['Cicuta virosa', 'Convallaria majalis', 'Phytolacca americana', 'Heracleum mantegazzianum']) {
      final p = plants.plants.firstWhere((p) => p.shortScientific == s);
      expect(p.danger, 2, reason: s);
      expect(p.warning, isNotEmpty, reason: s);
    }
  });

  test('ninguna guía da una planta silvestre por buena', () {
    for (final g in guides.guides) {
      expect(fold(g.text), isNot(contains('comestible')), reason: g.id);
    }
  });

  test('los manuales: sin armas, con sus correcciones y casi todo en español', () {
    final all = [for (final m in manuals) ...m.passages];
    expect(all.length, greaterThan(9000));
    expect(all.where((p) => p.translated).length / all.length, greaterThan(.9));
    for (final p in all) {
      if (p.note case final n?) expect(catalog.notes[n], isNotNull);
      expect(p.en, isNot(matches(RegExp(r'\b(detonat|grenade|ambush|bow trap|pig spear)', caseSensitive: false))));
    }
    bool warned(String re) =>
        all.where((p) => RegExp(re, caseSensitive: false).hasMatch(p.en)).every((p) => p.note != null);
    expect(warned(r'induce vomiting'), isTrue);
    expect(warned(r'edibility test'), isTrue);
  });

  test('preguntas de andar por casa: sale la guía que toca', () {
    final missed = <String>[];
    var first = 0;
    questions.forEach((q, want) {
      final a = SkillAnswer.of(index, q);
      final got = [for (final h in a.hits) ?idOf(h.doc)];
      if (idOf(a.lead) == want) first++;
      if (!got.take(3).contains(want)) missed.add('$q → ${got.take(3)} (quería $want)');
    });
    // ignore: avoid_print
    print('primera: $first de ${questions.length}; fuera de las tres primeras: ${missed.length}\n${missed.join('\n')}');
    expect(missed.length / questions.length, lessThan(.03), reason: missed.join('\n'));
    expect(first / questions.length, greaterThan(.92));
  });

  test('lo que no está en la documentación no se contesta', () {
    final answered = {
      for (final q in offTopic)
        if (SkillAnswer.of(index, q) case final a when !a.empty) q: '${a.hits.first.doc.title}: ${a.hits.first.coverage}',
    };
    expect(answered, isEmpty);
  });

  test('sin resultados no falla nada', () {
    final a = SkillAnswer.of(index, 'receta de tiramisú');
    expect(a.lead, isNull);
    expect(a.rest, isEmpty);
    expect(a.docs, isEmpty);
    expect(a.wantsAi, isFalse);
  });

  test('sigue el hilo: «¿y si llueve?»', () {
    final a = SkillAnswer.of(index, '¿y si llueve?', before: '¿cómo enciendo un fuego?');
    expect(a.lead?.guide?.id, 'fuego_lluvia');
  });

  group('comprobar a la IA', () {
    const docs = [
      'Potabilizar. Hierve el agua 1 minuto. Con lejía, 2 gotas por litro y espera 30 minutos. No bebas agua de mar.',
      'Fuego. Junta yesca seca y astillas finas antes de encender.',
    ];
    List<String> ok(String s) => [for (final l in Grounding.check(s, docs).lines) l.text];

    test('pasa lo que está escrito, con su cita', () {
      expect(ok('Hierve el agua 1 minuto [E1]. Junta yesca seca antes de encender [E2].'), hasLength(2));
    });
    test('fuera: sin cita, con otra cifra o inventado', () {
      expect(ok('Hierve el agua un rato.'), isEmpty);
      expect(ok('Con lejía, 8 gotas por litro [E1].'), isEmpty);
      expect(ok('Añade vinagre y bicarbonato al cazo [E1].'), isEmpty);
    });
    test('los números con letras también se comprueban', () {
      const d = ['Llama al 112. Laderas de entre 30 y 45 grados. Espera 1 minuto.'];
      List<String> pass(String s) => [for (final l in Grounding.check(s, d).lines) l.text];
      expect(pass('Llama al mil ciento veintidós [E1].'), isEmpty);
      expect(pass('Llama al ciento doce [E1].'), hasLength(1));
      expect(pass('Laderas de entre treinta y cuarenta y cinco grados [E1].'), hasLength(1));
      expect(pass('Laderas de entre veinte y cuarenta y cinco grados [E1].'), isEmpty);
    });
    test('la cita del final del paso vale para todo el paso', () {
      expect(ok('Junta yesca seca. Junta astillas finas antes de encender [E2].'), hasLength(2));
    });
    test('con guía que contesta, manda la guía y no la IA', () {
      expect(SkillAnswer.of(index, '¿Cómo potabilizo agua?').wantsAi, isFalse);
      expect(SkillAnswer.of(index, 'cuántas gotas de lejía por litro').wantsAi, isTrue);
      expect(SkillAnswer.of(index, '¿cómo hago una hamaca?').wantsAi, isTrue);
    });
    test('«le duele X» no lleva a una guía de otra cosa', () {
      for (final q in ['le duele el pecho', 'le duele el brazo izquierdo', 'me duele el ojo']) {
        expect(SkillAnswer.of(index, q).lead, isNull, reason: q);
      }
      expect(idOf(SkillAnswer.of(index, 'mi hijo se ha quemado').lead), 'quemadura');
      expect(idOf(SkillAnswer.of(index, 'me duele la rodilla').lead), 'articulaciones');
      expect(idOf(SkillAnswer.of(index, 'me duele la tripa').lead), 'gases');
      expect(SkillAnswer.of(index, 'me duele el tobillo').lead?.guide?.id, 'salud_esguince');
    });
    test('en una urgencia: solo guías de salud y sin pasos por delante del 112', () {
      final a = SkillAnswer.of(index, 'cómo pongo un torniquete').during(urgent: true);
      expect(a.lead, isNull);
      expect(a.rest.first.guide?.id, 'salud_hemorragia');
      expect(a.rest.every((d) => d.health), isTrue);
    });
    test('fuera: lo contrario de lo escrito', () {
      expect(ok('Bebe agua de mar [E1].'), isEmpty);
      expect(ok('No bebas agua de mar [E1].'), hasLength(1));
    });
    test('nunca que algo se puede comer', () {
      expect(ok('La yesca es comestible [E2].'), isEmpty);
    });
    test('si dice que no lo sabe, no hay resumen', () {
      expect(SkillAnswer.of(index, '¿Cómo potabilizo agua?').verify('La documentación no lo dice.'), isNull);
    });
  });

  group('curar con plantas', () {
    test('25 dolencias completas: señales, pasos, médico, límite y fuentes', () {
      expect(ailments.ailments, hasLength(25));
      for (final a in ailments.ailments) {
        expect(ailments.groups.map((g) => g.id), contains(a.group), reason: a.id);
        expect(a.signs.length, greaterThan(1), reason: a.id);
        expect(a.steps.length, greaterThan(3), reason: a.id);
        expect(a.doctor, isNotEmpty, reason: a.id);
        expect(a.limit, isNotEmpty, reason: a.id);
        expect(a.helpers, isNotEmpty, reason: a.id);
        expect(a.sources, isNotEmpty, reason: a.id);
        for (final h in a.helpers) {
          expect(remedies[h.remedy], isNotNull, reason: '${a.id}: ${h.remedy}');
        }
        for (final g in a.guides) {
          expect(guides[g], isNotNull, reason: '${a.id}: $g');
        }
        for (final s in a.sources) {
          expect(s.url!.scheme, 'https', reason: a.id);
        }
      }
      expect(ailments.notice, contains('Ningún sanitario lo ha revisado'));
    });
    test('todas las fichas de remedio sirven en alguna dolencia', () {
      final used = {for (final a in ailments.ailments) for (final h in a.helpers) h.remedy};
      expect(remedies.remedies.map((r) => r.id).where((id) => !used.contains(id)), isEmpty);
    });
    test('nunca se dice que una planta cura una infección ni que se puede comer', () {
      final bad = RegExp(r'(sustituye|reemplaza) (a|al) (un )?(antibi|medic)|es comestible|se puede comer', caseSensitive: false);
      for (final a in ailments.ailments) {
        for (final s in [...a.steps, ...a.helpers.map((h) => h.note ?? '')]) {
          expect(s, isNot(matches(bad)), reason: a.id);
        }
      }
    });
    test('a un niño no se le enseña lo que es de adultos', () {
      final sauce = remedies['sauce_tradicional']!;
      expect(Person.adult.allows(sauce), isTrue);
      expect(Person.teen.allows(sauce), isFalse);
      expect(Person.child.allows(sauce), isFalse);
      expect(Person.pregnant.allows(sauce), isFalse);
      expect(Person.child.allows(remedies['tila_resfriado']!), isTrue);
      // La fuente no fija edad: solo adultos, por prudencia.
      expect(Person.child.allows(remedies['miel_quemaduras']!), isFalse);
    });
  });

  group('huerto', () {
    test('cada cultivo tiene fechas, y nada delicado sale fuera con heladas', () {
      expect(garden.crops.length, greaterThan(25));
      for (final c in garden.crops) {
        expect(c.when[GardenTask.harvest], isNotEmpty, reason: c.name);
        expect(c.when.values.expand((l) => l).every((q) => q >= 0 && q < 24), isTrue, reason: c.name);
      }
      final beans = garden.crops.firstWhere((c) => c.id == 'haricot');
      expect(beans.when[GardenTask.sowOutside]!.first, gardenHalf(DateTime(2026, 5, 20)));
    });
    test('la cuenta de comida es prudente', () {
      final p = GardenPlan.of(garden, m2: 100, people: 1);
      expect(p.days, inInclusiveRange(40, 110));
      expect(GardenPlan.of(garden, m2: 100, people: 2).days, closeTo(p.days / 2, .1));
    });
  });

  test('los vídeos: huella, licencia y subtítulos en orden', () {
    expect(videos.length, greaterThan(30));
    for (final v in videos) {
      expect(v.sha256, hasLength(64), reason: v.id);
      expect(v.url.scheme, 'https');
      expect(v.licence, isNotEmpty);
      expect(File('$_a/miniaturas/${v.id}.webp').existsSync(), isTrue, reason: v.id);
      if (v.spoken.isEmpty) continue;
      final s = Subtitles.parse(unzip('$_a/subtitulos/${v.id}.json.gz'));
      expect(s.lines, isNotEmpty, reason: v.id);
      expect(s.lines.every((l) => l.end >= l.start), isTrue, reason: v.id);
      expect(s.at(s.lines[1].start + 1), isNotNull);
    }
  });
}
