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
    expect(ids('¿Qué hago con una quemadura?'), ['miel_quemaduras']);
    expect(ids('mi hijo tiene tos, ¿le doy miel?').first, 'miel_tos');
    expect(ids('el niño tiene diarrea'), ['suero_oral']);
    expect(ids('¿cómo se hace suero casero?'), ['suero_oral']);
    expect(ids('cistitis que se repite'), ['arandano_itu']);
    expect(ids('¿Para qué sirve la miel?'), hasLength(3));
    expect(ids('¿Cómo hago fuego?'), isEmpty);
    expect(ids('¿Qué setas son comestibles?'), isEmpty);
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

  test('una ficha sin "no usar" no se carga', () {
    const bad = '''
{"version":1,"revisado":"x","aviso":"x",
 "niveles":{"A":{"orden":1,"texto":"t","corto":"c"}},
 "fichas":[{"id":"mala","remedio":"X","problema":"p","nivel":"A","como":"c","no_usar":[],
   "cuando_no_basta":"x","fuentes":[{"obra":"o","url":"https://x"}]}]}''';
    expect(() => Remedies.parse(bad), throwsFormatException);
  });

  test('ninguna ficha recomienda una planta de la lista negra', () {
    for (final r in remedies.remedies) {
      for (final t in r.scientific) {
        expect(safety.bannedFor('$t L.'), isNull, reason: '${r.id}: $t');
      }
    }
  });

  test('en la respuesta: la urgencia primero y la ficha después', () async {
    final a = await Ask.answer('el bebé tiene diarrea y no hace pis', safety: safety, remedies: remedies);
    expect(a.safety.alarms.map((x) => x.id), contains('deshidratacion'));
    expect(a.remedies.single.id, 'suero_oral');
    expect(a.empty, isFalse);
  });
}
