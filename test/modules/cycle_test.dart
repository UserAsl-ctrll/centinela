import 'package:centinela/core/events.dart';
import 'package:centinela/core/precedents.dart';
import 'package:centinela/modules/osint/cycle.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 18);

void main() {
  group('ciclo largo', () {
    test('lee el FMI sin años de previsión y el Banco Mundial', () {
      final imf = Cycle.parseImf({
        'values': {
          'GGXWDG_NGDP': {
            'USA': {'2015': 105.0, '2026': 122.0, '2027': 125.0},
          },
        },
      }, 'GGXWDG_NGDP', now);
      expect(imf['USA'], {2015: 105.0, 2026: 122.0});
      final wb = Cycle.parseWb([
        {'page': 1},
        [
          {'countryiso3code': 'BEL', 'date': '2023', 'value': 1.47},
          {'countryiso3code': 'BEL', 'date': '2024', 'value': null},
        ],
      ]);
      expect(wb['BEL'], {2023: 1.47});
      expect(Cycle.parseWb({'message': 'error'}), isEmpty);
    });

    test('seis señales de desgaste, cada una con su dato y su fuente', () {
      Map<String, Map<int, double>> one(Map<int, double> s) => {'BEL': s};
      final c = Cycle.assess(
        'BE',
        'BEL',
        debt: one({2015: 105, 2025: 108}),
        deficit: one({2025: -4.6}),
        share: one({2005: 0.9, 2025: 0.5}),
        fertility: one({2023: 1.47}),
        oldAge: one({2013: 28, 2023: 31}),
        military: one({2013: 0.9, 2023: 1.3}),
        health: one({2012: 8.0, 2022: 7.6}),
      );
      expect(c.name, 'Bélgica');
      expect(c.checks, hasLength(6));
      expect(c.stress, 5, reason: 'el peso en el mundo baja menos de un punto');
      expect(c.checks.first.value, '108 % del PIB en 2025; 105 % en 2015');
      expect(c.checks.last.label, 'Cañones o mantequilla');
      expect(c.checks.last.stressed, isTrue);
      expect(c.checks.every((k) => k.source != null), isTrue);

      final calm = Cycle.assess('IN', 'IND', debt: one({}), deficit: one({}), share: {'IND': {2005: 4.0, 2025: 8.5}},
          fertility: {'IND': {2023: 1.98}}, oldAge: const {}, military: const {}, health: const {});
      expect(calm.checks.map((k) => k.label), ['Peso en la economía mundial', 'Natalidad']);
      expect(calm.stress, 0);
    });

    test('la historia por tipo de señal, ordenada y con fuente', () {
      final ps = Precedents.forKinds({SignalKind.evacuation, SignalKind.airspace});
      expect(ps.first.year, 1973);
      expect(ps.map((p) => p.title), containsAll(['Kabul', 'Ucrania', 'Irán']));
      for (final l in [...Precedents.byKind.values.expand((x) => x)]) {
        expect(l.url, startsWith('https://'));
      }
      expect(Precedents.lessons.map((l) => l.title), contains('Disuasión nuclear'));
    });
  });
}
