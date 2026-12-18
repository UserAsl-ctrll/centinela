import 'package:centinela/core/brief.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/modules/osint/engine/casebook.dart';
import 'package:centinela/modules/osint/engine/home_sources.dart';
import 'package:centinela/modules/osint/engine/impact.dart';
import 'package:centinela/modules/osint/engine/series.dart';
import 'package:centinela/modules/osint/foresight.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 18, 12);

void main() {
  group('calibración con crisis pasadas (pruebas permanentes)', () {
    final results = {for (final r in Backtest.runAll()) r.id: r};

    test('el libro de casos se lee entero y cada señal tiene fuente', () {
      expect(Casebook.cases.length, greaterThanOrEqualTo(4));
      for (final c in Casebook.cases) {
        expect(c.signals, isNotEmpty);
        for (final s in c.signals) {
          expect(s.source.url, startsWith('https://'), reason: '${c.id}: ${s.item.id}');
        }
      }
    });

    test('Ucrania 2022: avisa un mes antes por la evacuación de la embajada', () {
      final r = results['ukraine-2022']!;
      expect(r.leadDays, greaterThanOrEqualTo(30));
      expect(r.peakLikelihood, Likelihood.veryLikely, reason: 'con el cielo cerrado, el 24 de febrero');
      expect(r.homeDomains, contains(ImpactDomain.security));
    });

    test('Sudán 2023: no avisa antes (y se dice)', () {
      final r = results['sudan-2023']!;
      expect(r.leadDays, isNotNull);
      expect(r.leadDays, lessThan(0));
      expect(r.lesson, contains('No avisó antes'));
    });

    test('mar Rojo 2023: lo crónico no se toma por nuevo', () {
      expect(results['redsea-2023']!.firstWarning, isNull);
    });

    test('Kabul 2021: casi cuatro meses antes; Irán 2025: dos días antes, por la región', () {
      expect(results['afghanistan-2021']!.leadDays, greaterThanOrEqualTo(100));
      expect(results['iran-2025']!.leadDays, inInclusiveRange(1, 3));
    });

    test('Níger 2023: golpe desde dentro, sin aviso (y se dice)', () {
      expect(results['niger-2023']!.leadDays, lessThan(0));
    });

    test('Yom Kipur 1973: el mismo indicador, cincuenta años antes (reconstruido)', () {
      final r = results['yomkippur-1973']!;
      expect(r.historical, isTrue);
      expect(r.leadDays, inInclusiveRange(1, 3));
    });

    test('energía 2022: impacto medio en precios en Bélgica meses antes del pico de inflación', () {
      final r = results['energy-2022']!;
      expect(r.leadDays, greaterThan(200));
      expect(r.homeDomains, containsAll([ImpactDomain.energy, ImpactDomain.prices]));
    });
  });

  group('el tiempo entre señales', () {
    WorldItem it(String id, String feed, DateTime at, {WorldLevel level = WorldLevel.high}) =>
        WorldItem(id: id, feed: feed, hazard: WorldHazard.unrest, level: level, title: id, at: at, country: 'BY');

    test('una evacuación sola ya abre un caso, como posible', () {
      final s = Foresight.evaluate([it('state:BY:od', 'state', now)], now).single;
      expect(s.top.id, 'escalation');
      expect(s.top.likelihood, Likelihood.evenChance);
    });

    test('aceleración y orden típico suben la confianza; lo crónico la baja', () {
      final slow = Foresight.timing([
        it('state:BY', 'state', now.subtract(const Duration(days: 40)), level: WorldLevel.elevated),
        it('state:BY:od', 'state', now.subtract(const Duration(days: 20))),
        it('easa:1', 'easa', now),
      ], now);
      expect(slow.sequence, isTrue);
      expect(slow.accelerating, isFalse);
      final fast = Foresight.timing([it('state:BY:od', 'state', now.subtract(const Duration(days: 2))), it('easa:1', 'easa', now)], now);
      expect(fast.accelerating, isTrue);
      final old = now.subtract(const Duration(days: 400));
      final chronic = Foresight.evaluate([it('state:BY', 'state', old, level: WorldLevel.elevated), it('easa:1', 'easa', old)], now).single;
      expect(chronic.top.id, 'routine');
      expect(chronic.hypotheses.firstWhere((h) => h.id == 'escalation').against, contains(contains('crónica')));
    });
  });

  group('el mapa de causas aprende', () {
    test('un patrón confirmado se convierte en un eslabón nuevo, marcado como aprendido', () {
      final b = SeriesBook()
        ..put(const SeriesMeta(id: 'wiki:fear:es', label: 'Miedo en Wikipedia', feed: 'wiki'), now, 1)
        ..put(const SeriesMeta(id: 'home:BE:security', label: 'Prensa: amenaza', feed: 'home', country: 'BE'), now, 1);
      DiscoveredLink link(PatternStatus s, double r) => DiscoveredLink(
        a: 'wiki:fear:es',
        b: 'home:BE:security',
        aLabel: 'Miedo en Wikipedia',
        bLabel: 'Prensa: amenaza',
        lagDays: 4,
        r: r,
        n: 120,
        q: 0.01,
        discoveredAt: now,
        status: s,
      );
      expect(Knowledge.builtIn.withLearned([link(PatternStatus.fresh, 0.6)], b, 'BE').learnedEdges, isEmpty, reason: 'sin confirmar, no');
      expect(Knowledge.builtIn.withLearned([link(PatternStatus.confirmed, -0.6)], b, 'BE').learnedEdges, isEmpty);
      final k = Knowledge.builtIn.withLearned([link(PatternStatus.confirmed, 0.6)], b, 'BE');
      final e = k.learnedEdges.single;
      expect([e.from, e.to], ['public_fear', 'terror_threat']);
      expect(e.weight, closeTo(0.36, 1e-9));
      expect(e.why, startsWith('Aprendido por Centinela'));

      final wiki = WorldItem(
        id: 'wiki:fear:es',
        feed: 'wiki',
        hazard: WorldHazard.signal,
        level: WorldLevel.high,
        title: 'Miedo',
        at: now,
        claim: Claim.signal,
      );
      final security = Impact.evaluate([wiki], const [], 'BE', now, knowledge: k).firstWhere((i) => i.domain == ImpactDomain.security);
      expect(security.chains.expand((c) => c.steps).any((s) => s.learned), isTrue);
      expect(Knowledge.builtIn.learnedEdges, isEmpty, reason: 'el conocimiento de partida no cambia');
    });
  });

  group('tendencias lentas y asilo', () {
    test('asilo: +30 % frente a hace un año es señal; las tendencias dicen de dónde salen', () {
      final series = {for (var i = 1; i <= 24; i++) '${i <= 12 ? 2025 : 2026}-${((i - 1) % 12 + 1).toString().padLeft(2, '0')}': i > 21 ? 3000.0 : 2000.0};
      final it = SlowSources.asylumItem('BE', 'Bélgica', series, now)!;
      expect(it.id, 'eurostat:BE:asylum');
      expect(it.title, 'Más peticiones de asilo en Bélgica: +50 % en 3 meses');
      expect(Impact.kindOf(it)!.kind, 'asylum');
      final flat = {for (final k in series.keys) k: 2000.0};
      expect(SlowSources.asylumItem('BE', 'Bélgica', flat, now), isNull);
      final t = SlowSources.trend('asylum', 'Asilo', 'personas', 'https://ec.europa.eu/x', series, sumYear: true)!;
      expect(t.value, 9 * 2000.0 + 3 * 3000.0);
      expect(t.before, 12 * 2000.0);
      expect(t.source!.url, 'https://ec.europa.eu/x');
      final pop = SlowSources.trend('population', 'Población', 'personas', 'https://e', {'2015': 11.2e6, '2025': 11.8e6})!;
      expect([pop.period, pop.beforePeriod], ['2025', '2015']);
    });
  });

  group('informe para la IA', () {
    test('conclusión primero, cada línea cita fuentes numeradas, y lo mismo en JSON', () {
      final evac = WorldItem(
        id: 'state:BY:od',
        feed: 'state',
        hazard: WorldHazard.unrest,
        level: WorldLevel.high,
        title: 'EE. UU. evacúa a su personal de Bielorrusia',
        at: now,
        country: 'BY',
        url: 'https://travel.state.gov/x',
      );
      final sets = Foresight.evaluate([evac], now);
      final snap = WorldSnapshot(
        source: 'osint',
        at: now,
        checkedAt: now,
        items: [evac],
        feeds: const [],
        index: 30,
        trend: WorldTrend.worse,
        hypotheses: sets,
        home: (code: 'BE', name: 'Bélgica'),
        impacts: Impact.evaluate([evac], sets, 'BE', now),
      );
      final b = IntelBrief.build(snap);
      expect(b.bluf, startsWith('Posible: escalada armada'));
      expect(b.bluf, contains('Bielorrusia'));
      expect(b.bluf, contains('En Bélgica, lo más expuesto'));
      final text = b.toText();
      expect(text, contains('CONCLUSIÓN'));
      expect(text, contains('[1] Departamento de Estado de EE. UU. (fiabilidad A) — https://travel.state.gov/x'));
      expect(text, contains('IMPACTO EN BÉLGICA'));
      expect(RegExp(r'\[1\]').allMatches(text).length, greaterThan(1), reason: 'las líneas citan la fuente');
      final j = b.toJson();
      expect((j['sources'] as List).first, containsPair('id', 1));
      expect(j['bluf'], b.bluf);
    });
  });
}
