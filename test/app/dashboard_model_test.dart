import 'package:centinela/app/screens/dashboard_model.dart';
import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:flutter_test/flutter_test.dart';

AlertItem _a(AlertLevel l, String rule, {String? from, int minAgo = 1}) => AlertItem(
  l,
  'T $rule',
  'b',
  DateTime(2026, 1, 1, 12).subtract(Duration(minutes: minAgo)),
  from: from,
  ruleId: rule,
);

void main() {
  group('Situation', () {
    test('sin alertas: 10 y tranquilo', () {
      final s = Situation.assess([]);
      expect(s.score, 10);
      expect(s.level, SituationLevel.calm);
      expect(s.reason, 'Sin alertas en la última hora.');
    });

    test('resta por gravedad; las del grupo cuentan la mitad', () {
      final s = Situation.assess([_a(AlertLevel.critical, 'storm'), _a(AlertLevel.warning, 'x', from: 'Ana')]);
      expect(s.score, 2.8); // 10 − 6 − 1,25 = 2,75 → 2,8
      expect(s.level, SituationLevel.danger);
      expect(s.reason, 'T storm'); // manda la más grave
    });

    test('una regla repetida cuenta una vez, con su peor nivel', () {
      final s = Situation.assess([
        _a(AlertLevel.warning, 'battery', minAgo: 30),
        _a(AlertLevel.critical, 'battery', minAgo: 5),
        _a(AlertLevel.warning, 'battery', minAgo: 1),
      ]);
      expect(s.score, 4.0); // solo cuenta el crítico
    });

    test('un aviso basta para estar atento', () {
      expect(Situation.assess([_a(AlertLevel.warning, 'storm')]).level, SituationLevel.attentive);
    });

    test('nunca baja de 0 y marca peligro', () {
      final s = Situation.assess([for (var i = 0; i < 5; i++) _a(AlertLevel.critical, 'r$i')]);
      expect(s.score, 0);
      expect(s.level, SituationLevel.danger);
    });
  });

  test('barras de presión: tramos de 30 min, del más viejo al actual', () {
    final now = DateTime(2026, 1, 1, 12);
    PressureTrend t(int minAgo, double hPa) => PressureTrend(
      source: 't',
      at: now.subtract(Duration(minutes: minAgo)),
      currentHPa: hPa,
      changePer3h: 0,
      windowMinutes: 60,
    );
    final bars = DashboardModel.pressureBuckets([t(1, 1010), t(10, 1012), t(100, 1015), t(400, 999)], now);
    expect(bars, [null, null, 1015, null, null, 1011]); // 100 min → tramo 90–120
  });

  test('el modelo lee la pizarra: más cercanos primero y alertas del grupo', () async {
    final bus = EventBus();
    final board = Blackboard(bus);
    final now = DateTime.now();
    for (final (k, d) in [('aaaa0001', 40.0), ('bbbb0002', 3.0), ('cccc0003', 12.0)]) {
      bus.publish(ProximityDetected(source: 't', at: now, key: k, rssi: -60, distanceM: d, approaching: false));
    }
    bus.publish(
      PeerAlert(
        source: 'mesh',
        at: now,
        fromName: 'Ana',
        level: AlertLevel.critical,
        title: 'Riada',
        body: 'x',
        hops: 2,
      ),
    );
    await Future<void>.delayed(Duration.zero);

    final m = DashboardModel.read(board, now);
    expect(m.nearest.map((p) => p.distanceM), [3.0, 12.0, 40.0]);
    expect(m.nearbyCount, 3);
    expect(m.alerts.single.from, 'Ana');
    expect(m.situation.score, 7.0); // crítico del grupo: 10 − 3
    expect(m.situation.reason, 'Ana: Riada');
  });

  test('cercanía logarítmica 1 m → 1, 100 m → 0', () {
    expect(DashboardModel.closeness(1), 1);
    expect(DashboardModel.closeness(100), 0);
    expect(DashboardModel.closeness(10), closeTo(0.5, 1e-9));
  });
}
