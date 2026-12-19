import 'package:centinela/core/events.dart';
import 'package:centinela/modules/osint/engine/impact.dart';
import 'package:centinela/modules/osint/slow_world.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 18, 12);

void main() {
  group('gripe y virus respiratorios (ECDC)', () {
    // Datos reales de Bélgica (ERVISS, consultas por síntomas de gripe por 100.000).
    const real = {
      '2022-W49': 252.4, '2023-W49': 294.5, '2024-W49': 204.6, '2025-W49': 233.8,
      '2026-W46': 157.5, '2026-W47': 215.0, '2026-W48': 246.1, '2026-W49': 398.8,
    };
    String csv(Map<String, double> m, {String country = 'Belgium'}) => [
      'survtype,countryname,yearweek,indicator,age,value',
      for (final e in m.entries) ...[
        'primary care syndromic,$country,${e.key},ILIconsultationrate,total,${e.value}',
        'primary care syndromic,$country,${e.key},ILIconsultationrate,65+,999',
        'primary care syndromic,$country,${e.key},ARIconsultationrate,total,1500',
      ],
    ].join('\n');

    test('lee solo las consultas por gripe del país, todas las edades', () {
      final s = Respiratory.parseCsv('${csv(real)}\n${csv({'2026-W49': 50}, country: 'France')}', 'Belgium');
      expect(s, hasLength(8));
      expect(s['2026-W49'], 398.8);
      expect(Respiratory.monday('2026-W49'), DateTime.utc(2026, 11, 30));
      expect(Respiratory.monday('2026-W01'), DateTime.utc(2025, 12, 29));
    });

    test('diciembre de 2026: avisa, por encima de cualquier invierno anterior y subiendo', () {
      final it = Respiratory.assess('BE', 'Bélgica', Respiratory.parseCsv(csv(real), 'Belgium'), now)!;
      expect(it.level, WorldLevel.elevated);
      expect(it.country, 'BE');
      expect(it.title, contains('399 consultas'));
      expect(it.detail, contains('1,6 veces lo normal'));
      expect(it.detail, contains('hace dos semanas eran 215'));
      expect(it.url, 'https://www.sciensano.be');
      final t = Respiratory.trend('Bélgica', Respiratory.parseCsv(csv(real), 'Belgium'), now)!;
      expect(t.value, 398.8);
      expect(t.before, closeTo(243.1, 0.01));
    });

    test('un invierno normal no avisa, y un dato viejo tampoco', () {
      final normal = {...real, '2026-W49': 250.0};
      expect(Respiratory.assess('BE', 'Bélgica', normal, now), isNull);
      expect(Respiratory.assess('BE', 'Bélgica', real, now.add(const Duration(days: 60))), isNull);
    });

    test('el doble de lo normal y subiendo es nivel alto', () {
      final it = Respiratory.assess('BE', 'Bélgica', {...real, '2026-W49': 600.0}, now)!;
      expect(it.level, WorldLevel.high);
    });

    test('la epidemia de tu país toca la salud en Bélgica', () {
      final it = Respiratory.assess('BE', 'Bélgica', real, now)!;
      final health = Impact.evaluate([it], const [], 'BE', now).firstWhere((i) => i.domain == ImpactDomain.health);
      expect(health.chains.first.origin, 'Brote de enfermedad en tu país');
    });
  });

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
