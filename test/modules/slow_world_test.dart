import 'package:centinela/core/events.dart';
import 'package:centinela/modules/osint/engine/impact.dart';
import 'package:centinela/modules/osint/slow_world.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 18, 12);

void main() {
  group('brotes (OMS)', () {
    Map<String, Object?> don(String title, int daysAgo, String slug) => {
      'Title': title,
      'PublicationDateAndTime': now.subtract(Duration(days: daysAgo)).toIso8601String(),
      'UrlName': slug,
    };

    test('lee los avisos recientes, con país, gravedad y enlace', () {
      final items = Outbreaks.parse({
        'value': [
          don('Marburg virus disease - Ethiopia', 3, '2026-DON700'),
          don('Cholera – Multi-country', 5, '2026-DON701'),
          don('Dengue - Brazil', 60, '2026-DON600'),
        ],
      }, now);
      expect(items, hasLength(2));
      final m = items.first;
      expect([m.id, m.country, m.level], ['who:2026-DON700', 'ET', WorldLevel.high]);
      expect(m.url, 'https://www.who.int/emergencies/disease-outbreak-news/item/2026-DON700');
      expect(items.last.country, isNull);
      expect(items.last.level, WorldLevel.elevated);
    });

    test('un brote grave en Europa toca la salud en Bélgica', () {
      final it = Outbreaks.parse({
        'value': [don('Avian influenza A(H5N1) - France', 2, 'x')],
      }, now).single;
      final health = Impact.evaluate([it], const [], 'BE', now).firstWhere((i) => i.domain == ImpactDomain.health);
      expect(health.level, greaterThanOrEqualTo(1));
      expect(health.chains.first.origin, 'Brote de enfermedad en Europa');
    });
  });

  group('alimentos (FAO)', () {
    test('encuentra el CSV en la página y lo lee con fechas de varios formatos', () {
      final link = FoodPrices.csvLink('<a href="/fileadmin/templates/worldfood/Reports_and_docs/Food_price_indices_data_dec.csv">CSV</a>');
      expect(link.toString(), 'https://www.fao.org/fileadmin/templates/worldfood/Reports_and_docs/Food_price_indices_data_dec.csv');
      expect(FoodPrices.csvLink('<a href="otra.csv">x</a>'), isNull);
      final s = FoodPrices.parseCsv('FAO Food Price Index\nDate,Food Price Index,Meat\n2025-10,120.1,110\n"11/2025","121.5",111\n2025-12-01,124.3,112\n');
      expect(s, {'2025-10': 120.1, '2025-11': 121.5, '2025-12': 124.3});
    });

    test('+25 % en un año es señal y entra por el riesgo alimentario', () {
      final series = {for (var m = 1; m <= 15; m++) '${m <= 12 ? 2025 : 2026}-${((m - 1) % 12 + 1).toString().padLeft(2, '0')}': m > 12 ? 125.0 : 100.0};
      final it = FoodPrices.assess(series, now)!;
      expect(it.title, 'Suben los alimentos en el mundo: +25 % en un año (índice FAO)');
      expect(it.level, WorldLevel.elevated);
      final prices = Impact.evaluate([it], const [], 'BE', now).firstWhere((i) => i.domain == ImpactDomain.prices);
      expect(prices.level, greaterThanOrEqualTo(1));
      expect(FoodPrices.assess({for (final k in series.keys) k: 100.0}, now), isNull);
      expect(FoodPrices.trend(series)!.before, 100);
    });
  });

  test('ciberataques: últimos 12 meses frente a los anteriores', () {
    String d(int daysAgo) => now.subtract(Duration(days: daysAgo)).toIso8601String().substring(0, 10);
    final t = CyberTrend.fromKev({
      'vulnerabilities': [
        for (var i = 0; i < 30; i++) {'dateAdded': d(10 + i)},
        for (var i = 0; i < 20; i++) {'dateAdded': d(400 + i)},
      ],
    }, now)!;
    expect([t.value, t.before], [30, 20]);
    expect(t.label, contains('mundo'));
  });
}
