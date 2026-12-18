import 'package:centinela/core/events.dart';
import 'package:centinela/core/rings.dart';
import 'package:centinela/modules/osint/engine/impact.dart';
import 'package:centinela/modules/osint/engine/series.dart';
import 'package:centinela/modules/osint/foresight.dart';
import 'package:centinela/modules/osint/military.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 18, 14);

Map<String, Object?> mil(List<(String, double, double)> planes) => {
  'ac': [
    for (final (t, lat, lon) in planes) {'hex': 'ae0001', 'flight': 'RCH123 ', 't': t, 'lat': lat, 'lon': lon},
    {'hex': 'ae0002', 't': 'K35R'}, // sin posición: no cuenta
    {'hex': 'ae0003', 't': 'F16', 'lat': 26.0, 'lon': 52.0}, // caza: no es de apoyo
  ],
};

SeriesBook history(int days, double value) {
  final b = SeriesBook();
  final t = MilitaryAir.theaters.first;
  for (var d = 1; d <= days; d++) {
    b.put(MilitaryAir.meta(t, AirRole.tanker), now.subtract(Duration(days: d)), value);
  }
  return b;
}

void main() {
  group('actividad aérea militar (solo recuentos por zona)', () {
    test('cuenta por zona y tipo de avión de apoyo', () {
      final c = MilitaryAir.count(mil([('K35R', 26, 52), ('KC46', 27, 55), ('E3TF', 25, 50), ('C17', 54, 20), ('K35R', 48, 2)]));
      expect(c[('gulf', AirRole.tanker)], 2);
      expect(c[('gulf', AirRole.surveillance)], 1);
      expect(c[('eastflank', AirRole.airlift)], 1);
      expect(c.values.fold(0, (a, b) => a + b), 4, reason: 'el de Francia no está en ninguna zona vigilada');
    });

    test('muchos más cisternas de lo normal sobre el Golfo es una señal, sin datos de ningún avión', () {
      final b = history(10, 2);
      final planes = [for (var i = 0; i < 9; i++) ('K35R', 26.0, 52.0)];
      final items = MilitaryAir.assess(b, MilitaryAir.count(mil(planes)), now);
      final it = items.single;
      expect(it.id, 'adsb:gulf:tanker');
      expect(it.level, WorldLevel.high);
      expect(it.title, 'Más aviones cisterna militares de lo normal: Golfo Pérsico (9; lo normal, 2)');
      expect(it.claim, Claim.signal);
      expect('${it.title} ${it.detail}', isNot(contains('RCH')));
      expect('${it.title} ${it.detail}', isNot(contains('ae0001')));
      expect(b.data['air:gulf:tanker']![SeriesBook.dayOf(now)], 9);
      expect(b.data['air:korea:airlift']![SeriesBook.dayOf(now)], 0, reason: 'los ceros también son historia');
    });

    test('sin una semana de historia, o con pocos aviones, no juzga', () {
      final planes = [for (var i = 0; i < 9; i++) ('K35R', 26.0, 52.0)];
      expect(MilitaryAir.assess(history(3, 2), MilitaryAir.count(mil(planes)), now), isEmpty);
      final few = [for (var i = 0; i < 3; i++) ('K35R', 26.0, 52.0)];
      expect(MilitaryAir.assess(history(10, 0), MilitaryAir.count(mil(few)), now), isEmpty);
      final normal = [for (var i = 0; i < 9; i++) ('K35R', 26.0, 52.0)];
      expect(MilitaryAir.assess(history(10, 8), MilitaryAir.count(mil(normal)), now), isEmpty);
    });

    WorldItem air() => MilitaryAir.assess(
      history(10, 2),
      MilitaryAir.count(mil([for (var i = 0; i < 9; i++) ('K35R', 26.0, 52.0)])),
      now,
    ).single;

    test('se cruza con otras señales de los países de la zona; sola no abre caso', () {
      expect(Foresight.evaluate([air()], now), isEmpty);
      final ir = WorldItem(
        id: 'state:IR',
        feed: 'state',
        hazard: WorldHazard.unrest,
        level: WorldLevel.elevated,
        title: 'EE. UU.: no viajar a Irán',
        at: now,
        country: 'IR',
      );
      final set = Foresight.evaluate([air(), ir], now).single;
      expect(set.country, 'IR');
      expect(set.signals, containsAll([SignalKind.militaryAir, SignalKind.travelBan]));
      expect(set.top.id, 'escalation');
      expect(set.top.forIt, contains(startsWith('Más aviones cisterna')));
    });

    test('llega a Bélgica por el petróleo y el gas', () {
      final by = {for (final i in Impact.evaluate([air()], const [], 'BE', now)) i.domain: i};
      expect(by[ImpactDomain.energy]!.level, greaterThanOrEqualTo(2));
      expect(by[ImpactDomain.energy]!.chains.first.origin, 'Actividad aérea militar inusual en el Golfo Pérsico');
      expect(by[ImpactDomain.prices]!.level, greaterThanOrEqualTo(1));
    });
  });

  group('tres capas', () {
    WorldItem at({String? country, double? km}) => WorldItem(
      id: 'x',
      feed: 'gdacs',
      hazard: WorldHazard.flood,
      level: WorldLevel.high,
      title: 'x',
      at: now,
      country: country,
      distanceKm: km,
    );

    test('Bélgica: cerca (150 km o todo el país), Europa y mundo', () {
      expect(Rings.ringOf(at(km: 40), 'BE'), Ring.near);
      expect(Rings.ringOf(at(country: 'BE', km: 190), 'BE'), Ring.near);
      expect(Rings.ringOf(at(country: 'FR', km: 400), 'BE'), Ring.region);
      expect(Rings.ringOf(at(country: 'UA', km: 1800), 'BE'), Ring.region);
      expect(Rings.ringOf(at(country: 'IR', km: 4300), 'BE'), Ring.world);
      expect(Rings.of('BE').regionName, 'Europa');
    });

    test('Estados Unidos: tu zona, el país y el mundo', () {
      expect(Rings.ringOf(at(country: 'US', km: 1500), 'US'), Ring.region);
      expect(Rings.ringOf(at(country: 'US', km: 100), 'US'), Ring.near);
      expect(Rings.ringOf(at(country: 'MX', km: 2000), 'US'), Ring.world);
    });
  });
}
