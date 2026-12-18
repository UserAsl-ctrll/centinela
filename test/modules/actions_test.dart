import 'package:centinela/core/events.dart';
import 'package:centinela/modules/osint/actions.dart';
import 'package:centinela/modules/osint/engine/impact.dart';
import 'package:centinela/modules/osint/engine/recorders.dart';
import 'package:centinela/modules/osint/engine/series.dart';
import 'package:centinela/modules/osint/foresight.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 18, 14);

/// Respuesta de PortWatch (ArcGIS): un registro por paso y día.
Map<String, Object?> portwatch(Map<String, List<int>> byName) => {
  'features': [
    for (final e in byName.entries)
      for (final (i, n) in e.value.indexed)
        {
          'attributes': {
            'portname': e.key,
            'date': DateTime.utc(2026, 10, 10).add(Duration(days: i)).millisecondsSinceEpoch,
            'n_total': n,
          },
        },
  ],
};

List<int> series(int normal, int last, {int days = 67}) => [for (var i = 0; i < days; i++) i >= days - 7 ? last : normal];

void main() {
  group('barcos que evitan un paso (PortWatch)', () {
    final data = Ships.parse(
      portwatch({
        'Bab el-Mandeb Strait': series(70, 20),
        'Cape of Good Hope': series(50, 90),
        'Suez Canal': series(60, 58),
        'Strait of Hormuz': series(100, 45),
        'Otro paso': series(10, 1),
      }),
    );

    test('lee los pasos vigilados por su nombre', () {
      expect(data.keys.toSet(), {'bab', 'cape', 'suez', 'hormuz'});
      expect(data['bab']!.length, 67);
    });

    test('caídas fuertes y desvíos por el cabo son señal; lo normal no', () {
      final by = {for (final i in Ships.assess(data, now)) i.id: i};
      expect(by.keys.toSet(), {'ships:bab', 'ships:cape', 'ships:hormuz'});
      expect(by['ships:bab']!.title, 'Pasan menos barcos por el estrecho de Bab el-Mandeb (mar Rojo): −71 %');
      expect(by['ships:bab']!.level, WorldLevel.high);
      expect(by['ships:bab']!.country, 'YE');
      expect(by['ships:cape']!.title, startsWith('Más barcos rodean África'));
      expect(by['ships:cape']!.country, isNull, reason: 'es efecto del mar Rojo, no algo de Sudáfrica');
      expect(by['ships:hormuz']!.level, WorldLevel.high);
    });

    test('se cruza con otras señales del país y llega a Bélgica', () {
      final ships = Ships.assess(data, now);
      final ye = WorldItem(
        id: 'state:YE',
        feed: 'state',
        hazard: WorldHazard.unrest,
        level: WorldLevel.elevated,
        title: 'EE. UU.: no viajar a Yemen',
        at: now,
        country: 'YE',
      );
      final set = Foresight.evaluate([...ships, ye], now).firstWhere((s) => s.country == 'YE');
      expect(set.signals, contains(SignalKind.shipping));
      final by = {for (final i in Impact.evaluate(ships, const [], 'BE', now)) i.domain: i};
      expect(by[ImpactDomain.energy]!.level, greaterThanOrEqualTo(2), reason: 'Ormuz: petróleo y gas');
      expect(by[ImpactDomain.prices]!.level, greaterThanOrEqualTo(1), reason: 'rutas más largas, fletes más caros');
    });
  });

  group('aerolíneas que dejan de volar a una zona', () {
    final tlv = Skies.areas.firstWhere((a) => a.id == 'tlv');
    final bru = Skies.areas.firstWhere((a) => a.id == 'bru');

    test('cuenta solo los aviones en vuelo', () {
      expect(
        Skies.count({
          'ac': [
            {'lat': 32.0, 'lon': 34.9, 'alt_baro': 35000},
            {'lat': 32.0, 'lon': 34.9, 'alt_baro': 'ground'},
            {'alt_baro': 12000},
          ],
        }),
        1,
      );
    });

    test('lo normal es la misma hora de días anteriores; hacen falta 4 días', () {
      final log = <String, Map<int, int>>{};
      for (var d = 1; d <= 3; d++) {
        Skies.remember(log, 'tlv', now.subtract(Duration(days: d)), 40);
      }
      expect(Skies.normal(log['tlv']!, now), isNull);
      Skies.remember(log, 'tlv', now.subtract(const Duration(days: 4)), 44);
      Skies.remember(log, 'tlv', now.subtract(const Duration(days: 5, hours: 6)), 3); // otra hora: no cuenta
      expect(Skies.normal(log['tlv']!, now), 40);
      expect(Skies.assess(tlv, 30, 40, now), isNull);
      final it = Skies.assess(tlv, 8, 40, now)!;
      expect(it.title, 'Se vacía el cielo sobre Tel Aviv: 8 aviones (lo normal a esta hora, 40)');
      expect(it.level, WorldLevel.high);
      expect(Foresight.kindOf(it), SignalKind.airspace);
      expect(Skies.assess(tlv, 2, 6, now), isNull, reason: 'con poco tráfico, un hueco no es un vacío');
    });

    test('si se vacía el cielo de Bruselas, toca transporte y suministros en Bélgica', () {
      final it = Skies.assess(bru, 15, 40, now)!;
      final infra = Impact.evaluate([it], const [], 'BE', now).firstWhere((i) => i.domain == ImpactDomain.infrastructure);
      expect(infra.level, greaterThanOrEqualTo(1));
      expect(infra.chains.first.origin, 'Se vacía el cielo sobre tu zona');
    });

    test('la historia se guarda con el motor', () {
      final log = <String, Map<int, int>>{};
      Skies.remember(log, 'tlv', now, 40);
      final back = EngineCodec.decode(EngineCodec.encode(SeriesBook(), const [], null, sky: log));
      expect(back.sky['tlv']!.values.single, 40);
    });
  });

  group('precio de la electricidad', () {
    test('se dispara frente a lo normal: señal que llega a la factura', () {
      final start = DateTime.utc(2026, 10, 10);
      final ts = <int>[], ps = <double>[];
      for (var d = 0; d < 67; d++) {
        for (var h = 0; h < 24; h++) {
          ts.add(start.add(Duration(days: d, hours: h)).millisecondsSinceEpoch ~/ 1000);
          ps.add(d >= 60 ? 160 : 80);
        }
      }
      final daily = Power.parse({'unix_seconds': ts, 'price': ps, 'unit': 'EUR / MWh'});
      expect(daily.length, 67);
      final it = Power.assess('BE', 'Bélgica', daily, now)!;
      expect(it.title, 'Se dispara la electricidad en Bélgica: 160 €/MWh (+100 %)');
      expect(it.level, WorldLevel.elevated);
      final energy = Impact.evaluate([it], const [], 'BE', now).firstWhere((i) => i.domain == ImpactDomain.energy);
      expect(energy.level, greaterThanOrEqualTo(2));
      expect(Power.assess('BE', 'Bélgica', {for (final d in daily.keys) d: 80.0}, now), isNull);
      expect(Power.uri('BE', now).toString(), startsWith('https://api.energy-charts.info/price?bzn=BE'));
      expect(Power.uri('XX', now), isNull);
    });
  });
}
