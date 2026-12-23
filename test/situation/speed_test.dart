import 'package:centinela/core/origins.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/core/situation_signals.dart';
import 'package:centinela/core/situations.dart';
import 'package:centinela/core/strategic_filter.dart';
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
}
