import 'package:centinela/core/events.dart';
import 'package:centinela/modules/osint/foresight.dart';
import 'package:centinela/modules/osint/press.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 18, 12);

Map<String, Object?> timeline(List<double> perDay) {
  final start = DateTime.utc(now.year, now.month, now.day).subtract(Duration(days: perDay.length));
  String d(DateTime t) => '${t.year}${t.month.toString().padLeft(2, '0')}${t.day.toString().padLeft(2, '0')}T000000Z';
  return {
    'timeline': [
      {
        'series': 'Volume Intensity',
        'data': [for (final (i, v) in perDay.indexed) {'date': d(start.add(Duration(days: i))), 'value': v}],
      },
    ],
  };
}

void main() {
  WorldItem it(String id, String feed, {Claim claim = Claim.fact, WorldLevel level = WorldLevel.high}) =>
      WorldItem(id: id, feed: feed, hazard: WorldHazard.unrest, level: level, title: id, at: now, country: 'BY', claim: claim);

  test('la prensa sobre un país frente a lo normal', () {
    expect(Press.ratio(timeline([...List.filled(27, 1.0), 3, 3, 3]), now), closeTo(3, 1e-9));
    expect(Press.ratio(timeline(List.filled(10, 1.0)), now), isNull, reason: 'pocos días');
    expect(Press.uri('Belarus').toString(), contains('%22Belarus%22'));
  });

  test('hechos sin prensa: los actos van por delante y suben la confianza', () {
    final items = [it('state:BY:od', 'state'), it('easa:1', 'easa')];
    final base = Foresight.evaluate(items, now).single;
    final quiet = Foresight.evaluate(items, now, press: {'BY': 1.05}).single;
    expect(quiet.reading, PressReading.silence);
    expect(quiet.top.forIt, contains(startsWith('La prensa mundial apenas habla')));
    expect(quiet.top.likelihood.index, greaterThanOrEqualTo(base.top.likelihood.index));
    expect(Foresight.evaluate(items, now, press: {'BY': 3.0}).single.reading, PressReading.aligned);
  });

  test('mucho ruido y ningún hecho: se dice y resta', () {
    final items = [
      it('poly:1', 'poly', claim: Claim.forecast, level: WorldLevel.elevated),
      it('fx:BYN', 'fx'),
    ];
    // fx es un hecho de mercado: para "ningún hecho" se usa solo lo que no es acción.
    final onlyWords = Foresight.evaluate([items.first, it('state:BY', 'state', level: WorldLevel.elevated)], now, press: {'BY': 4.0});
    expect(onlyWords.single.reading, isNot(PressReading.silence));
    expect(PressReading.of({SignalKind.forecast, SignalKind.words}, 4.0), PressReading.noise);
    expect(PressReading.of({SignalKind.evacuation, SignalKind.airspace}, 1.0), PressReading.silence);
  });
}
