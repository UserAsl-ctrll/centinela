import 'dart:io';

import 'package:centinela/core/ask.dart';
import 'package:centinela/core/remedies.dart';
import 'package:centinela/core/safety.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final remedies = Remedies.parse(File('assets/saber/remedios.json').readAsStringSync());
  final safety = Safety.parse(File('assets/saber/seguridad.json').readAsStringSync());
  List<String> ids(String q) => [for (final r in remedies.find(q)) r.id];

  test('encuentra la ficha por el problema o por el remedio', () {
    expect(ids('¿Qué hago con una quemadura?'), ['miel_quemaduras', 'aloe_quemaduras']);
    expect(ids('mi hijo tiene tos, ¿le doy miel?').first, 'miel_tos');
    expect(ids('el niño tiene diarrea').first, 'suero_oral');
    expect(ids('¿cómo se hace suero casero?'), ['suero_oral']);
    expect(ids('cistitis que se repite'), ['arandano_itu', 'gayuba', 'vara_oro_orina']);
    expect(ids('tos con flemas').first, 'miel_tos');
    expect(ids('me duele la garganta'), containsAll(['llanten_garganta', 'malvavisco_garganta']));
    expect(ids('me mareo en el coche'), ['jengibre_mareo']);
    expect(ids('no puedo dormir'), contains('valeriana'));
    expect(ids('tengo lumbago'), ['sauce_lumbalgia', 'cayena_espalda']);
    expect(ids('¿Para qué sirve la miel?'), hasLength(3));
    expect(ids('¿Cómo hago fuego?'), isEmpty);
    expect(ids('¿Qué setas son comestibles?'), isEmpty);
  });

  test('quién pregunta: edad, niño y embarazo', () {
    expect(Remedies.patientOf('mi hijo de 5 años tiene tos'), (age: 5.0, child: true, pregnant: false));
    expect(Remedies.patientOf('el bebé de 8 meses tiene gases').age, closeTo(0.67, 0.01));
    expect(Remedies.patientOf('el bebé tiene gases'), (age: 0.0, child: true, pregnant: false));
    expect(Remedies.patientOf('el niño tiene diarrea'), (age: null, child: true, pregnant: false));
    expect(Remedies.patientOf('mi hija tiene doce años y le duele la garganta').age, 12);
    expect(Remedies.patientOf('estoy embarazada y tengo tos').pregnant, isTrue);
    expect(Remedies.patientOf('doy el pecho y no puedo dormir').pregnant, isTrue);
    // Lo que no es una edad.
    expect(Remedies.patientOf('tengo tos de 3 meses'), (age: null, child: false, pregnant: false));
    expect(Remedies.patientOf('hace 3 años tuve cistitis'), (age: null, child: false, pregnant: false));
    expect(Remedies.patientOf('llevo 2 días con fiebre'), (age: null, child: false, pregnant: false));
  });

  test('no enseña lo que la fuente no admite para quien pregunta, y lo dice', () {
    // Niño sin edad: fuera lo que es solo desde 12 años.
    final nino = remedies.findFor('el niño tiene diarrea');
    expect(nino.shown.map((r) => r.id), ['suero_oral']);
    expect(nino.hidden, 6);
    expect(nino.note, contains('di la edad'));
    // Con edad: lo que la fuente admite a esa edad.
    expect(ids('mi hijo de 5 años tiene gases'), ['manzanilla_digestivo', 'menta_digestivo']);
    expect(remedies['milenrama_digestivo']!.minAge, 12);
    expect(ids('mi hijo de 14 años tiene gases'), contains('milenrama_digestivo'));
    // Bebé: nunca miel por boca.
    expect(ids('el bebé tiene tos'), isNot(contains('miel_tos')));
    expect(ids('mi hijo de 2 años tiene tos'), contains('miel_tos'));
    // Embarazo: solo lo que la fuente no desaconseja.
    final emb = remedies.findFor('estoy embarazada y tengo gases');
    expect(emb.shown.map((r) => r.id), ['manzanilla_digestivo']);
    expect(emb.note, contains('embarazo'));
    // Un adulto lo ve todo y no hay nota.
    expect(remedies.findFor('tengo gases').note, isNull);
  });

  test('cada ficha dice desde qué edad y si vale en el embarazo', () {
    for (final r in remedies.remedies) {
      if (r.level.id.startsWith('EMA')) expect(r.minAge, isNotNull, reason: r.id);
    }
    expect(remedies.remedies.firstWhere((r) => r.id == 'manzanilla_digestivo').ageText, 'Desde 6 meses');
    expect(remedies.remedies.firstWhere((r) => r.id == 'tila_resfriado').ageText, 'Desde 4 años');
    expect(remedies.remedies.firstWhere((r) => r.id == 'gayuba').ageText, 'Solo adultos');
  });

  test('las cifras grandes copian números de la dosis, no se inventan', () {
    final number = RegExp(r'\d+(?:,\d+)?');
    for (final r in remedies.remedies) {
      final inDose = {for (final m in number.allMatches(r.dose ?? '')) m[0]};
      for (final f in r.figures) {
        for (final m in number.allMatches(f.value)) {
          expect(inDose, contains(m[0]), reason: '${r.id}: "${f.value}" no sale de la dosis');
        }
      }
      expect(r.figures.length, lessThanOrEqualTo(2), reason: r.id);
    }
    expect(remedies.remedies.where((r) => r.dose != null && r.figures.isEmpty).map((r) => r.id), ['arandano_itu']);
  });

  test('los niveles de evidencia son los conocidos', () {
    final levels = [for (final r in remedies.remedies) r.level.order];
    expect(levels.every((o) => o >= 1 && o <= 4), isTrue);
  });

  test('cada ficha trae lo que protege: no usar, cuándo no basta y fuente', () {
    for (final r in remedies.remedies) {
      expect(r.dontUse, isNotEmpty, reason: r.id);
      expect(r.notEnough, isNotEmpty, reason: r.id);
      expect(r.sources, isNotEmpty, reason: r.id);
      for (final s in r.sources) {
        expect(s.url, startsWith('https://'), reason: r.id);
      }
      expect(r.reviewedBy, isNull, reason: 'nadie la ha revisado aún: no se puede decir que sí');
    }
  });

  test('las fichas EMA traen la dosis traducida, el texto original y la monografía', () {
    final ema = [
      for (final r in remedies.remedies)
        if (r.level.id.startsWith('EMA')) r,
    ];
    expect(ema, hasLength(greaterThanOrEqualTo(15)));
    for (final r in ema) {
      expect(r.dose, isNotNull, reason: r.id);
      expect(r.sourceDose, isNotNull, reason: r.id);
      expect(
        r.sources.every((s) => s.url.startsWith('https://www.ema.europa.eu/en/medicines/herbal/')),
        isTrue,
        reason: r.id,
      );
      expect(r.reviewedBy, isNull, reason: r.id);
    }
  });

  test('las fichas de una planta salen en su ficha de Saber', () {
    expect([for (final r in remedies.forPlant('Salix alba L.')) r.id], ['sauce_lumbalgia', 'sauce_tradicional']);
    expect([for (final r in remedies.forPlant('Thymus vulgaris L.')) r.id], ['tomillo_tos']);
    expect(remedies.forPlant('Thymus mastichina L.'), isEmpty);
  });

  test('una ficha sin "no usar" no se carga', () {
    const bad = '''
{"version":1,"revisado":"x","aviso":"x",
 "niveles":{"A":{"orden":1,"texto":"t","corto":"c"}},
 "fichas":[{"id":"mala","remedio":"X","problema":"p","nivel":"A","como":"c","no_usar":[],
   "cuando_no_basta":"x","fuentes":[{"obra":"o","url":"https://x"}]}]}''';
    expect(() => Remedies.parse(bad), throwsFormatException);
  });

  test('una planta de la lista negra, solo por fuera y si la lista lo permite', () {
    for (final r in remedies.remedies) {
      for (final t in r.scientific) {
        final banned = safety.bannedFor('$t L.');
        if (banned == null) continue;
        expect(banned.hideUses, isFalse, reason: '${r.id}: $t');
        expect(r.dontUse.join(' ').toLowerCase(), matches(RegExp('trag|beb|boca')), reason: '${r.id}: $t');
      }
    }
  });

  test('en la respuesta: la urgencia primero y la ficha después', () async {
    final a = await Ask.answer('el bebé tiene diarrea y no hace pis', safety: safety, remedies: remedies);
    expect(a.safety.alarms.map((x) => x.id), contains('deshidratacion'));
    expect(a.remedies.first.id, 'suero_oral');
    expect(a.empty, isFalse);
  });

  test('las 89 fichas dicen qué han encontrado los estudios, con citas comprobables', () {
    expect(remedies.remedies, hasLength(89));
    final count = <Verdict, int>{};
    for (final r in remedies.remedies) {
      final e = r.evidence;
      expect(e, isNotNull, reason: r.id);
      count[e!.verdict] = (count[e.verdict] ?? 0) + 1;
      expect(e.summary.length, greaterThan(20), reason: r.id);
      expect(e.checked, isNotEmpty, reason: r.id);
      if (e.verdict != Verdict.none) expect(e.studies, isNotEmpty, reason: r.id);
      for (final s in e.studies) {
        expect(s.url, startsWith('https://'), reason: r.id);
        expect(s.work, isNotEmpty, reason: r.id);
      }
    }
    expect(count[Verdict.corroborated], 9);
    expect(remedies.remedies.every((r) => r.origin != null && r.getting != null), isTrue);
    expect(remedies.remedies.firstWhere((r) => r.id == 'miel_tos').evidence!.verdict, Verdict.corroborated);
    expect(remedies.remedies.firstWhere((r) => r.id == 'frambueso').evidence!.verdict, Verdict.none);
  });

  test('avisos de seguridad añadidos tras revisar las monografías', () {
    expect(remedies.remedies.firstWhere((r) => r.id == 'sauce_lumbalgia').dontUse.join(' '), contains('coagulación'));
    for (final id in ['valeriana', 'melisa', 'lavanda', 'pasiflora']) {
      expect(remedies.remedies.firstWhere((r) => r.id == id).dontUse.join(' '), contains('no conduzcas'), reason: id);
    }
    expect(remedies.remedies.firstWhere((r) => r.id == 'romero_bano').dontUse.join(' '), contains('Tensión alta'));
  });
}
