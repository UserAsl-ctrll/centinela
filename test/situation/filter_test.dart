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

  test('«seul» en francés no es Seúl', () {
    expect(StrategicFilter.places('Un seul homme arrêté à Liège').states, isNot(contains('KR')));
    expect(StrategicFilter.places('Protestas en Seúl contra el presidente').states, contains('KR'));
    expect(StrategicFilter.places('Talks open in Seoul').states, contains('KR'));
  });

  test('una avalancha en un concierto no es un ataque', () {
    for (final t in ['At least 21 killed in Cameroon crowd crush before French rapper show', 'Al menos 21 muertos en una avalancha humana en Camerún antes del concierto de un rapero francés']) {
      expect(StrategicFilter.judge(t).gate, StrategicGate.drop, reason: t);
    }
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

  group('con titulares reales', () {
    final real = ((jsonDecode(File('test/fixtures/strategic_real.json').readAsStringSync()) as Map)['items'] as List)
        .cast<Map<String, dynamic>>();
    ({int tp, int fp, int fn, int weak}) count(String split) {
      var tp = 0, fp = 0, fn = 0, weak = 0;
      for (final x in real.where((x) => x['split'] == split)) {
        final v = StrategicFilter.judge(x['title'] as String);
        final truth = x['in'] as bool;
        if (v.kept && truth) tp++;
        if (v.kept && !truth) fp++;
        if (!v.kept && truth) fn++;
        if (v.gate == StrategicGate.weak && truth) weak++;
      }
      return (tp: tp, fp: fp, fn: fn, weak: weak);
    }

    test('600 al azar, tres muestras de 200 sin repetir', () {
      expect(real, hasLength(600));
      expect({for (final x in real) x['title']}, hasLength(600));
    });

    // Los suelos van algo por debajo de lo medido (docs/FILTRO.md): avisan si
    // un cambio lo empeora. No son una nota.
    test('examen: titulares que no se vieron al mejorarlo', () {
      final c = count('examen');
      final precision = c.tp / (c.tp + c.fp), coverage = c.tp / (c.tp + c.fn), seen = (c.tp + c.weak) / (c.tp + c.fn);
      // ignore: avoid_print
      print('FILTRO, 200 REALES: precisión ${(precision * 100).round()} %, cobertura ${(coverage * 100).round()} %, '
          'con señales débiles ${(seen * 100).round()} %');
      expect(precision, greaterThan(0.75));
      expect(coverage, greaterThan(0.5));
      expect(seen, greaterThan(0.78));
    });

    test('la traducción rescata lo que el léxico no lee', () {
      const ar = 'إيران تواجه الشتاء بمنشآت متضررة';
      expect(StrategicFilter.judge(ar).gate, StrategicGate.drop);
      expect(StrategicFilter.judgeBoth(ar, 'Un ataque con misiles de Irán golpea Israel').kept, isTrue);
    });
  });
}
