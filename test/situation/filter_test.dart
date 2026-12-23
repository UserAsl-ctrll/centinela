import 'dart:convert';
import 'dart:io';

import 'package:centinela/core/situation.dart';
import 'package:centinela/core/strategic_filter.dart';
import 'package:flutter_test/flutter_test.dart';

typedef Gold = ({String id, String split, String lang, String title, bool enters, bool synthetic});

class Score {
  int tp = 0, fp = 0, fn = 0, tn = 0;
  int get n => tp + fp + fn + tn;
  double get accuracy => n == 0 ? 0 : (tp + tn) / n;
  double get precision => tp + fp == 0 ? 0 : tp / (tp + fp);
  double get coverage => tp + fn == 0 ? 0 : tp / (tp + fn);
  void add({required bool said, required bool truth}) {
    if (said && truth) tp++;
    if (said && !truth) fp++;
    if (!said && truth) fn++;
    if (!said && !truth) tn++;
  }

  static String _pc(double x) => '${(x * 100).toStringAsFixed(1)} %';

  @override
  String toString() => 'n=$n · acierto ${_pc(accuracy)} · precisión ${_pc(precision)} · cobertura ${_pc(coverage)} '
      '(entran bien $tp, entran de más $fp, se escapan $fn, fuera bien $tn)';
}

void main() {
  final raw = jsonDecode(File('test/fixtures/strategic_gold.json').readAsStringSync()) as Map<String, dynamic>;
  final gold = <Gold>[
    for (final j in (raw['items'] as List).cast<Map<String, dynamic>>())
      (
        id: j['id'] as String,
        split: j['split'] as String,
        lang: j['lang'] as String,
        title: j['title'] as String,
        enters: j['in'] as bool,
        synthetic: j['synthetic'] as bool,
      ),
  ];

  Score score(Iterable<Gold> list) {
    final s = Score();
    for (final g in list) {
      s.add(said: StrategicFilter.judge(g.title).kept, truth: g.enters);
    }
    return s;
  }

  test('el conjunto: 200 titulares, 120 para ajustar y 80 de examen, sin repetir', () {
    expect(gold, hasLength(200));
    expect(gold.where((g) => g.split == 'tune'), hasLength(120));
    expect(gold.where((g) => g.split == 'exam'), hasLength(80));
    expect({for (final g in gold) g.title}, hasLength(200));
    expect({for (final g in gold) g.lang}, containsAll(['es', 'en', 'fr', 'nl', 'de', 'uk', 'ru', 'pl']));
  });

  test('examen: al menos 90 % en los 80 que no se usaron para ajustar', () {
    final exam = [for (final g in gold) if (g.split == 'exam') g];
    final all = score(exam);
    // Se publica tal cual en el registro de la prueba, por separado.
    // ignore: avoid_print
    print(
      'FILTRO GEOESTRATÉGICO\n'
      '  ajuste:              ${score(gold.where((g) => g.split == 'tune'))}\n'
      '  examen (todo):       $all\n'
      '  examen (repositorio): ${score(exam.where((g) => !g.synthetic))}\n'
      '  examen (redactados): ${score(exam.where((g) => g.synthetic))}\n'
      '  fallos del examen:   ${[for (final g in exam) if (StrategicFilter.judge(g.title).kept != g.enters) g.id].join(', ')}',
    );
    expect(all.accuracy, greaterThanOrEqualTo(0.9));
  });

  test('no se deja engañar por trozos de palabra', () {
    expect(StrategicFilter.places('Detenido por el asesinato de su vecina').organizations, isEmpty);
    expect(StrategicFilter.places('A brigade of cooks').states, isEmpty);
    expect(StrategicFilter.places('Cumbre de la OTAN en Vilna').organizations, {'NATO'});
    expect(StrategicFilter.places('Tell us about it, who knows').states, isEmpty);
    expect(StrategicFilter.places('US and UN talks').states, {'US'});
    expect(StrategicFilter.judge('Krieg der Sterne: neue Serie').gate, StrategicGate.drop);
  });

  test('dice por qué, y de qué capa', () {
    final v = StrategicFilter.judge('Cortan otro cable submarino entre Finlandia y Alemania');
    expect(v.gate, StrategicGate.keep);
    expect(v.rule, StrategicRule.movesIndicator);
    expect(v.reason, contains('cables submarinos'));
    expect(v.domain, SituationDomain.hybrid);
    expect(v.states, {'FI', 'DE'});
    final out = StrategicFilter.judge('El Sevilla gana la copa de fútbol');
    expect(out.reason, contains('deporte'));
  });

  test('una amenaza son palabras; un ataque, un hecho', () {
    expect(StrategicFilter.judge('Moscow threatens NATO').words, isTrue);
    expect(StrategicFilter.judge('Russian missiles strike Kyiv').words, isFalse);
  });

  test('lo raro sin confirmar no se borra: va a señales débiles', () {
    expect(StrategicFilter.judge('Magnitude 7 earthquake shakes a remote island').gate, StrategicGate.weak);
  });
}
