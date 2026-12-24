import 'package:centinela/core/news.dart';
import 'package:centinela/core/origins.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/core/situation_signals.dart';
import 'package:centinela/core/situations.dart';
import 'package:centinela/core/strategic_filter.dart';
import 'package:centinela/core/watch.dart' show Bloc;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('2.000 piezas en menos de 300 ms', () {
    final now = DateTime.utc(2026, 12, 23, 12);
    const states = ['BE', 'FR', 'EE', 'UA', 'IR', 'BR', 'CN', 'TW', 'ES', 'IN', 'MX', 'JP'];
    final pieces = [
      for (var i = 0; i < 2000; i++)
        SignalPiece(
          fact: 'f${i ~/ 2}',
          evidence: SituationEvidence(
            id: 'e$i',
            kind: EvidenceKind.press,
            origin: 'o${i % 9}',
            outlet: 'm${i % 40}',
            title: 'Suceso ${i ~/ 2} con palabras propias numero$i lugar${i % 300}',
            at: now.subtract(Duration(minutes: i)),
          ),
          domain: SituationDomain.values[i % 8],
          states: {states[i % 12]},
          ideas: const {'cyber', 'infra'},
        ),
    ];
    // Una vuelta de calentamiento: se mide el motor, no el arranque de Dart.
    SituationEngine().build(pieces, SituationContext(now: now));
    final sw = Stopwatch()..start();
    final b = SituationEngine().build(pieces, SituationContext(now: now));
    sw.stop();
    // ignore: avoid_print
    print('2.000 piezas: ${sw.elapsedMilliseconds} ms, ${b.situations.length} abiertas');
    expect(sw.elapsedMilliseconds, lessThan(300));
  });

  test('2.000 titulares por el filtro y los orígenes, en menos de 300 ms', () {
    const base = [
      'Russian drone crosses into Estonian airspace near Narva',
      'Huelga general paraliza los puertos de Amberes',
      'Ракетний удар по Києву: загинули двоє людей',
      'Late goal wins the cup for the home side',
    ];
    final titles = [for (var i = 0; i < 2000; i++) '${base[i % 4]} $i'];
    titles.take(50).forEach(StrategicFilter.judge);
    final sw = Stopwatch()..start();
    var kept = 0;
    for (final t in titles) {
      if (StrategicFilter.judge(t).kept) kept++;
      Origins.interested('Medio', 'https://medio.example/$kept', const {'RU'});
    }
    sw.stop();
    // ignore: avoid_print
    print('2.000 titulares: ${sw.elapsedMilliseconds} ms');
    expect(kept, 1500);
    expect(sw.elapsedMilliseconds, lessThan(300));
  });

  test('5.000 titulares se agrupan sin trabar el móvil', () {
    final now = DateTime.utc(2026, 12, 23, 12);
    const who = ['Russia', 'Iran', 'China', 'Israel', 'Ukraine', 'NATO', 'Turkey', 'India'];
    const what = ['sanctions', 'missile', 'cable', 'election', 'drought', 'strike', 'talks', 'outbreak', 'pipeline', 'summit'];
    final refs = [
      for (var i = 0; i < 5000; i++)
        NewsRef(
          id: 'r$i',
          outlet: 'm${i % 300}',
          title: '${who[i % 8]} ${what[(i ~/ 8) % 10]} report number$i near place${i % 700} district${i % 90}',
          at: now.subtract(Duration(seconds: 30 * i)),
          bloc: Bloc.values[i % 12],
        ),
    ];
    NewsDesk.cluster(refs.take(200).toList());
    final sw = Stopwatch()..start();
    final g = NewsDesk.cluster(refs);
    sw.stop();
    // ignore: avoid_print
    print('5.000 titulares agrupados: ${sw.elapsedMilliseconds} ms, ${g.length} sucesos');
    expect(g.fold(0, (n, x) => n + x.length), 5000);
    expect(sw.elapsedMilliseconds, lessThan(1500));
  });

  test('3.000 titulares distintos por el filtro en menos de 300 ms', () {
    const base = [
      'Russian drone crosses into Estonian airspace near Narva',
      'Huelga general paraliza los puertos de Amberes',
      'Late goal wins the cup for the home side',
    ];
    final titles = [for (var i = 0; i < 3000; i++) '${base[i % 3]} caso $i'];
    final sw = Stopwatch()..start();
    final kept = titles.where((t) => StrategicFilter.judge(t).kept).length;
    sw.stop();
    // ignore: avoid_print
    print('3.000 titulares por el filtro: ${sw.elapsedMilliseconds} ms');
    expect(kept, 2000);
    expect(sw.elapsedMilliseconds, lessThan(300));
  });
}
