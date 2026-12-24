import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/daylight.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/geo.dart';
import 'package:centinela/modules/intel/rules.dart';
import 'package:flutter_test/flutter_test.dart';

const sierra = GeoPoint(40.78, -4.0); // Guadarrama
GeoPoint north(GeoPoint p, double m) => GeoPoint(p.lat + m / 111195, p.lon);

void main() {
  late EventBus bus;
  late Blackboard board;
  final rule = DarknessRule();

  setUp(() {
    bus = EventBus();
    board = Blackboard(bus);
  });
  tearDown(() async {
    board.dispose();
    await bus.dispose();
  });

  /// Estoy en [here] a la hora [now] (UTC), con el campamento a [campM] al norte.
  Future<Alert?> at(
    DateTime now, {
    double? campM,
    GeoPoint here = sierra,
    WaypointKind kind = WaypointKind.camp,
  }) async {
    if (campM != null) {
      bus.publish(
        WaypointsChanged(
          source: 't',
          at: now,
          waypoints: [Waypoint(id: 'c', kind: kind, name: 'Campamento', point: north(here, campM), at: now)],
        ),
      );
    }
    final fix = LocationFix(source: 't', at: now, point: here, accuracyM: 8);
    bus.publish(fix);
    await pumpEventQueue();
    return rule.evaluate(fix, board, now);
  }

  // 21 dic. 2026 en la sierra: puesta ≈ 16:53 UTC, sin luz ≈ 17:24 UTC.
  final day = DateTime.utc(2026, 12, 21);
  final walk = Geo.walkMinutes(4000);

  test('el plan calcula la hora límite de salida', () async {
    await at(day.add(const Duration(hours: 13)), campM: 4000);
    final plan = DaylightPlan.read(board, day.add(const Duration(hours: 13)))!;
    expect(plan.target!.name, 'Campamento');
    expect(plan.walkMinutes, walk);
    expect(plan.darkAt!.difference(plan.today.sunset!).inMinutes, inInclusiveRange(27, 34));
    expect(plan.leaveBy, plan.darkAt!.subtract(Duration(minutes: walk)));
    expect(plan.fractionLeft, inExclusiveRange(0, 1));
  });

  test('a mediodía, con tiempo de sobra: nada', () async {
    expect(await at(day.add(const Duration(hours: 12)), campM: 4000), isNull);
  });

  test('cerca de la hora límite: "sal antes de las…"', () async {
    final noon = day.add(const Duration(hours: 12));
    await at(noon, campM: 4000);
    final leaveBy = DaylightPlan.read(board, noon)!.leaveBy!;
    final a = (await at(leaveBy.subtract(const Duration(minutes: 30))))!;
    expect(a.ruleId, 'dark_warning');
    expect(a.level, AlertLevel.warning);
    expect(a.title, startsWith('Sal antes de las '));
    expect(a.title, endsWith('hacia Campamento'));
    expect(a.body, contains('4,0 km al N'));
  });

  test('pasada la hora límite: crítico, llegarías de noche', () async {
    final a = (await at(DateTime.utc(2026, 12, 21, 16, 40), campM: 4000))!;
    expect(a.ruleId, 'dark_critical');
    expect(a.level, AlertLevel.critical);
    expect(a.title, 'No llegas con luz a Campamento');
    expect(a.body, contains('de noche'));
    expect(a.body, contains('frontal'));
  });

  test('vale también el coche si no hay campamento', () async {
    final a = (await at(DateTime.utc(2026, 12, 21, 16, 40), campM: 4000, kind: WaypointKind.vehicle))!;
    expect(a.ruleId, 'dark_critical');
  });

  test('ya en el campamento: nada, ni de día ni de noche', () async {
    expect(await at(DateTime.utc(2026, 12, 21, 16, 40), campM: 100), isNull);
    expect(await at(DateTime.utc(2026, 12, 21, 21), campM: 100), isNull);
  });

  test('ya de noche y lejos del campamento: avisa (antes callaba)', () async {
    final a = (await at(DateTime.utc(2026, 12, 21, 21), campM: 4000))!;
    expect(a.ruleId, 'dark_night');
    expect(a.level, AlertLevel.warning);
    expect(a.title, 'Es de noche y estás a 4,0 km de Campamento');
    expect(a.body, contains('al N'));
    expect(a.body, contains('frontal'));
    expect(a.body, contains('hasta que haya luz (hacia las '));
  });

  test('de noche sin nada marcado: no se inventa un destino', () async {
    expect(await at(DateTime.utc(2026, 12, 21, 21)), isNull);
  });

  test('sin nada marcado: una hora antes, cuánta luz queda', () async {
    expect(await at(DateTime.utc(2026, 12, 21, 15)), isNull);
    final a = (await at(DateTime.utc(2026, 12, 21, 16, 20)))!;
    expect(a.ruleId, 'dark_info');
    expect(a.level, AlertLevel.info);
    expect(a.body, contains('Guarda dónde está el campamento'));
  });

  test('sin GPS reciente no se inventa nada', () async {
    final now = DateTime.utc(2026, 12, 21, 16, 40);
    await at(now.subtract(const Duration(hours: 7)), campM: 4000);
    expect(DaylightPlan.read(board, now), isNull);
  });
}
