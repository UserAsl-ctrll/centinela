import 'package:centinela/core/events.dart';
import 'package:centinela/modules/osint/foresight.dart';
import 'package:centinela/modules/osint/risk.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 18, 12);

WorldItem it(String id, String feed, String cc, {WorldLevel level = WorldLevel.high, DateTime? at, WorldChange change = WorldChange.none}) =>
    WorldItem(id: id, feed: feed, hazard: WorldHazard.unrest, level: level, title: id, at: at ?? now, country: cc, change: change);

void main() {
  group('índice de inestabilidad', () {
    test('suma hechos con su peso, una vez por tipo, y explica de dónde sale', () {
      final items = [
        it('state:BY:od', 'state', 'BY'),
        it('easa:1', 'easa', 'BY'),
        it('sky:msq', 'sky', 'BY', level: WorldLevel.elevated),
        it('state:BY', 'state', 'BY', level: WorldLevel.elevated),
      ];
      final sets = Foresight.evaluate(items, now);
      final r = Risk.evaluate(items, sets, now, press: {'BY': 2.0, 'FR': 5.0}, dayAgo: {'BY': 50}).single;
      expect(r.code, 'BY');
      // 25 (aviso) + 25 (evacuación) + 15 (cielo, el peor de los dos) + 5 (prensa ×2) + 10 (cruzadas) = 80
      expect(r.score, closeTo(80, 1e-9));
      expect(r.band, 'Crítico');
      expect(r.delta, closeTo(30, 1e-9));
      expect(r.parts.where((p) => p.label == SignalKind.airspace.label), hasLength(1));
      expect(r.parts.first.points, 25);
    });

    test('lo crónico cuenta la mitad y nada pasa de 100', () {
      final old = now.subtract(const Duration(days: 400));
      final r = Risk.evaluate([it('state:YE', 'state', 'YE', level: WorldLevel.elevated, at: old)], const [], now).single;
      expect(r.score, 12.5);
      expect(r.delta, isNull);
      final many = [
        it('state:IR:od', 'state', 'IR', level: WorldLevel.critical),
        it('state:IR', 'state', 'IR', level: WorldLevel.elevated),
        it('easa:x', 'easa', 'IR', level: WorldLevel.critical),
        it('ioda:IR', 'ioda', 'IR', level: WorldLevel.critical),
        it('fx:IRR', 'fx', 'IR', level: WorldLevel.critical),
        it('ships:hormuz', 'ships', 'IR', level: WorldLevel.critical),
      ];
      expect(Risk.evaluate(many, Foresight.evaluate(many, now), now).single.score, 100);
    });
  });

  test('"muy probable" exige que converjan al menos dos tipos de actos', () {
    final one = Foresight.evaluate([
      it('state:BY:od', 'state', 'BY', change: WorldChange.fresh),
      WorldItem(
        id: 'poly:1',
        feed: 'poly',
        hazard: WorldHazard.unrest,
        level: WorldLevel.elevated,
        title: 'apuesta',
        at: now,
        country: 'BY',
        claim: Claim.forecast,
      ),
    ], now).single;
    expect(one.top.id, 'escalation');
    expect(one.top.likelihood, Likelihood.likely);
  });
}
