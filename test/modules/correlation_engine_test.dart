import 'dart:math';

import 'package:centinela/core/events.dart';
import 'package:centinela/modules/osint/engine/discovery.dart';
import 'package:centinela/modules/osint/engine/home_sources.dart';
import 'package:centinela/modules/osint/engine/impact.dart';
import 'package:centinela/modules/osint/engine/recorders.dart';
import 'package:centinela/modules/osint/engine/series.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 18, 9);

/// Normal(0, 1) de Box–Muller, con semilla fija.
double Function() gauss(int seed) {
  final r = Random(seed);
  return () => sqrt(-2 * log(1 - r.nextDouble())) * cos(2 * pi * r.nextDouble());
}

/// Pone en el libro una serie a partir de sus cambios diarios (los últimos [n] días).
void putChanges(SeriesBook b, String id, List<double> changes, {String feed = 'test', String? country}) {
  var level = 100.0;
  final n = changes.length;
  for (var i = 0; i < n; i++) {
    level += changes[i];
    b.put(SeriesMeta(id: id, label: id, feed: feed, country: country), now.subtract(Duration(days: n - 1 - i)), level);
  }
}

void main() {
  group('descubridor de correlaciones', () {
    test('encuentra solo, entre ruido, una serie que se adelanta 5 días a otra', () {
      final g = gauss(7);
      const n = 181;
      final a = [for (var i = 0; i < n; i++) g()];
      final b = [for (var i = 0; i < n; i++) (i >= 5 ? 0.8 * a[i - 5] : 0) + 0.6 * g()];
      final book = SeriesBook();
      putChanges(book, 'guia', a);
      putChanges(book, 'sigue', b);
      for (var k = 0; k < 20; k++) {
        putChanges(book, 'ruido$k', [for (var i = 0; i < n; i++) g()]);
      }
      final links = Discovery.discover(book, now);
      expect(links, isNotEmpty);
      final top = links.first;
      expect([top.a, top.b, top.lagDays], ['guia', 'sigue', 5]);
      expect(top.r, greaterThan(0.5));
      expect(top.q, lessThan(0.05));
      final noise = links.where((l) => l.a.startsWith('ruido') && l.b.startsWith('ruido'));
      expect(noise.length, lessThanOrEqualTo(1), reason: 'la corrección por comparaciones múltiples frena el azar');
    });

    test('dos series que solo suben con el tiempo no se toman por relacionadas', () {
      final g = gauss(11);
      final book = SeriesBook();
      putChanges(book, 'precio', [for (var i = 0; i < 181; i++) 2 + g()]);
      putChanges(book, 'poblacion', [for (var i = 0; i < 181; i++) 3 + g()]);
      expect(Discovery.discover(book, now), isEmpty);
    });

    test('la probabilidad de casualidad se calcula bien', () {
      expect(Discovery.pValue(0, 100), closeTo(1, 1e-6));
      expect(Discovery.pValue(0.5, 100), lessThan(1e-5));
      expect(Discovery.pValue(0.1, 50), greaterThan(0.4));
    });

    test('lo descubierto se confirma con datos nuevos, o se descarta', () {
      final g = gauss(3);
      const n = 241;
      final a = [for (var i = 0; i < n; i++) g()];
      final kept = [for (var i = 0; i < n; i++) (i >= 2 ? 0.8 * a[i - 2] : 0) + 0.5 * g()];
      // Tras el descubrimiento (día 180) la relación se invierte.
      final broken = [for (var i = 0; i < n; i++) (i >= 2 ? (i < 180 ? 0.8 : -0.8) * a[i - 2] : 0) + 0.5 * g()];
      final book = SeriesBook();
      putChanges(book, 'a', a);
      putChanges(book, 'b', kept);
      putChanges(book, 'c', broken);
      DiscoveredLink link(String b) => DiscoveredLink(
        a: 'a',
        b: b,
        aLabel: 'a',
        bLabel: b,
        lagDays: 2,
        r: 0.8,
        n: 180,
        q: 0.001,
        discoveredAt: now.subtract(const Duration(days: 60)),
      );
      final out = {for (final l in Discovery.update([link('b'), link('c')], const [], book, now)) l.b: l};
      expect(out['b']!.status, PatternStatus.confirmed);
      expect(out['b']!.checkedN, greaterThanOrEqualTo(Discovery.minCheck));
      expect(out['c']!.status, PatternStatus.refuted);
    });
  });

  group('memoria de series', () {
    test('se guarda y se lee igual, y olvida lo muy viejo', () {
      final b = SeriesBook();
      const m = SeriesMeta(id: 'fx:TRY', label: 'Moneda de Turquía', feed: 'fx', country: 'TR');
      b.put(m, now, 3.5);
      b.put(m, now.subtract(const Duration(days: 500)), 3.0);
      b.prune(now);
      final c = SeriesBook.decode(b.encode());
      expect(c.meta['fx:TRY']!.country, 'TR');
      expect(c.data['fx:TRY']!.length, 1);
      expect(c.aligned('fx:TRY', SeriesBook.dayOf(now), SeriesBook.dayOf(now)), [3.5]);
      expect(SeriesBook.decode('basura').length, 0);
    });

    test('las monedas del BCE entran como series por país', () {
      final b = SeriesBook();
      Recorders.fx(b, {
        'rates': {
          '2026-12-16': {'TRY': 50.0, 'USD': 1.1},
          '2026-12-17': {'TRY': 51.0, 'USD': 1.1},
        },
      });
      expect(b.meta['fx:TRY']!.country, 'TR');
      expect(b.data['fx:TRY']!.length, 2);
    });
  });

  group('impacto en tu país', () {
    WorldItem item(String id, String feed, String? country, {WorldLevel level = WorldLevel.high, Claim claim = Claim.fact}) => WorldItem(
      id: id,
      feed: feed,
      hazard: WorldHazard.unrest,
      level: level,
      title: id,
      at: now,
      country: country,
      claim: claim,
      url: 'https://example.org/$id',
    );

    test('la base de conocimiento es coherente', () {
      final k = Knowledge.builtIn;
      for (final edges in k.edges.values) {
        for (final e in edges) {
          expect(k.nodes, contains(e.from));
          expect(k.nodes, contains(e.to));
          expect(e.weight, inInclusiveRange(0, 1));
          expect(e.why, isNotEmpty);
        }
      }
      for (final e in k.entries) {
        expect(k.nodes, contains(e.node));
      }
      for (final n in k.nodes.keys.where((n) => n.startsWith('out:'))) {
        expect(ImpactDomain.values.map((d) => d.name), contains(n.substring(4)));
      }
      final be = k.profiles['BE']!;
      expect(be.exposure.keys.toSet(), ImpactDomain.values.toSet());
      for (final x in be.exposure.values) {
        expect(x.refs, isNotEmpty, reason: 'cada exposición dice de dónde sale');
      }
    });

    test('una evacuación en Bielorrusia llega a Bélgica por la OTAN, el gas y la migración, con fuentes', () {
      final impacts = Impact.evaluate(
        [item('state:BY:od', 'state', 'BY')],
        const [],
        'BE',
        now,
        feedName: (f) => 'Fuente $f',
      );
      final by = {for (final i in impacts) i.domain: i};
      final security = by[ImpactDomain.security]!;
      expect(security.level, greaterThanOrEqualTo(1));
      final chain = security.chains.first;
      expect(chain.origin, contains('Bielorrusia'));
      expect(chain.steps.map((s) => s.label), contains('Alerta en la OTAN'));
      expect(chain.sources.first.name, 'Fuente state');
      expect(chain.sources.first.url, 'https://example.org/state:BY:od');
      expect(by[ImpactDomain.energy]!.level, greaterThanOrEqualTo(1));
      expect(by[ImpactDomain.migration]!.level, greaterThanOrEqualTo(1));
      expect(impacts.first.score, greaterThanOrEqualTo(impacts.last.score));
    });

    test('un pico en la prensa belga sobre pensiones toca las pensiones', () {
      final impacts = Impact.evaluate(
        [item('home:BE:pensions', 'home', 'BE', level: WorldLevel.elevated, claim: Claim.signal)],
        const [],
        'BE',
        now,
      );
      final p = impacts.firstWhere((i) => i.domain == ImpactDomain.pensions);
      expect(p.level, greaterThanOrEqualTo(1));
      expect(p.chains.first.origin, 'Se dispara el debate sobre pensiones');
    });

    test('«muy probable» exige dos orígenes distintos', () {
      final one = Impact.evaluate([item('state:BY:od', 'state', 'BY', level: WorldLevel.critical)], const [], 'BE', now);
      expect(one.every((i) => i.likelihood != Likelihood.veryLikely), isTrue);
    });

    test('sin señales, nada; un país sin perfil, nada', () {
      expect(Impact.evaluate(const [], const [], 'BE', now).every((i) => i.level == 0), isTrue);
      expect(Impact.evaluate([item('state:BY:od', 'state', 'BY')], const [], 'XX', now), isEmpty);
    });

    test('una correlación se explica con el mapa de causas si hay camino', () {
      final b = SeriesBook()
        ..put(const SeriesMeta(id: 'ioda:BY', label: 'Cortes en Bielorrusia', feed: 'ioda', country: 'BY'), now, 1)
        ..put(const SeriesMeta(id: 'kev:week', label: 'Ciberataques', feed: 'kev'), now, 1);
      final l = DiscoveredLink(
        a: 'ioda:BY',
        b: 'kev:week',
        aLabel: 'a',
        bLabel: 'b',
        lagDays: 7,
        r: 0.5,
        n: 90,
        q: 0.01,
        discoveredAt: now,
      );
      expect(Impact.explain(l, b, 'BE'), 'Conflicto cerca de la UE → Oleada de ciberataques');
    });
  });

  group('fuentes de tu país', () {
    test('GDELT: serie diaria, pico frente a lo normal y artículos como fuentes', () {
      final start = now.subtract(const Duration(days: 60));
      String d(DateTime t) =>
          '${t.year}${t.month.toString().padLeft(2, '0')}${t.day.toString().padLeft(2, '0')}T000000Z';
      final data = [
        for (var i = 0; i < 60; i++)
          {'date': d(start.add(Duration(days: i))), 'value': i >= 57 ? 3.0 : 1.0 + (i % 3) * 0.05},
      ];
      final daily = HomeSources.parseDaily({
        'timeline': [
          {'series': 'Volume Intensity', 'data': data},
        ],
      });
      expect(daily.length, 60);
      final t = HomeSources.themes['BE']!.first;
      final it = HomeSources.themeItem('BE', 'Bélgica', t, daily, [
        WorldHeadline(title: 'Réforme des pensions', url: 'https://lesoir.be/1', at: now, domain: 'lesoir.be'),
      ], now)!;
      expect(it.id, 'home:BE:pensions');
      expect(it.country, 'BE');
      expect(it.claim, Claim.signal);
      expect(it.refs.single.url, 'https://lesoir.be/1');
      expect(it.title, contains('pensiones'));
      final calm = {for (final e in daily.entries) e.key: 1.0};
      expect(HomeSources.themeItem('BE', 'Bélgica', t, calm, const [], now), isNull);
    });

    test('Eurostat (JSON-stat): inflación alta o subiendo, con su enlace', () {
      Map<String, Object?> stat(List<double> v) => {
        'version': '2.0',
        'id': ['freq', 'unit', 'coicop', 'geo', 'time'],
        'size': [1, 1, 1, 1, v.length],
        'dimension': {
          'time': {
            'category': {
              'index': {for (var i = 0; i < v.length; i++) '2026-${(i + 1).toString().padLeft(2, '0')}': i},
            },
          },
        },
        'value': {for (var i = 0; i < v.length; i++) '$i': v[i]},
      };
      final s = HomeSources.parseJsonStat(stat([2.0, 2.1, 2.2, 2.3, 3.5]));
      expect(s['2026-05'], 3.5);
      final it = HomeSources.hicpItem('BE', 'Bélgica', s, now)!;
      expect(it.id, 'eurostat:BE:hicp');
      expect(it.title, 'Inflación en Bélgica: 3,5 % (mayo de 2026)');
      expect(it.url, startsWith('https://ec.europa.eu/eurostat'));
      expect(HomeSources.hicpItem('BE', 'Bélgica', HomeSources.parseJsonStat(stat([2.0, 2.0, 2.0, 2.0, 2.1])), now), isNull);
      final u = HomeSources.unempItem('BE', 'Bélgica', HomeSources.parseJsonStat(stat([5.5, 5.6, 5.8, 6.0, 6.2])), now)!;
      expect(u.level, WorldLevel.elevated);
    });
  });
}
