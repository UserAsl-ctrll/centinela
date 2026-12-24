import 'package:centinela/core/events.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/core/watch.dart'
    show Bloc, IntelSource, Reliability, SourceHealth, SourceHealthReport, WatchSourceKind;
import 'package:centinela/modules/desk/coverage.dart';
import 'package:flutter_test/flutter_test.dart';

final t0 = DateTime.utc(2026, 12, 23, 6, 10);

void main() {
  late DateTime now;
  late CoverageLogic c;
  setUp(() {
    now = t0;
    c = CoverageLogic(now: () => now);
  });

  SourceHealthReport health(Map<String, bool> ok, {Map<String, DateTime> last = const {}}) => SourceHealthReport(
    source: 'watch',
    at: now,
    sources: const [],
    health: {
      for (final e in ok.entries)
        e.key: SourceHealth(
          sourceId: e.key,
          lastOk: e.value ? now : last[e.key],
          lastTry: now,
          every: const Duration(minutes: 15),
        ),
    },
  );
  const all = {'east-nato': true, 'dims:ccb': true, 'dims:kev': true, 'dims:certeu': true, 'cbrn:x': true};

  WorldSnapshot world(Map<String, bool> ok) => WorldSnapshot(
    source: 'osint',
    at: now,
    items: const [],
    feeds: [for (final e in ok.entries) WorldFeedStatus(id: e.key, name: e.key, ok: e.value)],
    index: 0,
    trend: WorldTrend.steady,
    checkedAt: now,
  );

  test('sin fuentes no hay calma: a ciegas en las capas clave', () {
    expect(c.evaluate().blind, isEmpty, reason: 'recién arrancada se da un margen');
    now = t0.add(const Duration(minutes: 50));
    final b = c.evaluate();
    expect(b.blind.map((l) => l.domain), containsAll(CoverageBoard.keyLayers));
    expect(b.blind.every((l) => l.alive == 0), isTrue);
    expect(b.line, isNotNull);
  });

  test('con todas las fuentes respondiendo no dice nada', () {
    c
      ..onHealth(health(all))
      ..onWorld(world({'gdacs': true, 'usgs': true}));
    final b = c.evaluate();
    expect(b.blind, isEmpty);
    expect((b.online, b.line), (true, null));
    expect(b.of(SituationDomain.cyber)!.expected, 3);
    expect(b.of(SituationDomain.space), isNull, reason: 'una capa sin fuentes propias no se inventa');
  });

  test('fuente rota: solo se queda a ciegas su capa', () {
    c
      ..onHealth(health(all))
      ..onWorld(world({'gdacs': true, 'usgs': true, 'cap': true}));
    final since = {for (final k in all.keys) k: t0};
    for (var m = 15; m <= 120; m += 15) {
      now = t0.add(Duration(minutes: m));
      c
        ..onHealth(health({'east-nato': true, 'dims:ccb': false, 'dims:kev': false, 'dims:certeu': false, 'cbrn:x': true}, last: since))
        ..onWorld(world({'gdacs': true, 'usgs': true, 'cap': false}));
      c.evaluate();
    }
    final b = c.evaluate();
    expect(b.online, isTrue);
    expect(b.blind.map((l) => l.domain), [SituationDomain.cyber]);
    expect(b.causes[SituationDomain.cyber], BlindCause.broken);
    expect(b.blind.single.blindSince, t0, reason: 'desde la última vez que respondió alguna');
    expect(b.line, contains('ciberseguridad'));
    // Vuelven: deja de estarlo al momento.
    c.onHealth(health(all));
    expect(c.evaluate().blind, isEmpty);
  });

  test('sin internet: lo dice así, no culpa a las fuentes', () {
    c
      ..onHealth(health(all))
      ..onWorld(world({'gdacs': true}));
    now = t0.add(const Duration(minutes: 40));
    c.onHealth(health({for (final k in all.keys) k: false}, last: {for (final k in all.keys) k: t0}));
    final b = c.evaluate();
    expect(b.online, isFalse);
    expect(b.causes.values.toSet(), {BlindCause.offline});
    expect(b.line, startsWith('Sin internet'));
  });

  test('si Android tuvo parada la app, también se dice', () {
    c.onHealth(health(all));
    now = t0.add(const Duration(hours: 5));
    final b = c.evaluate();
    expect(b.causes[SituationDomain.cyber], BlindCause.asleep);
    expect(b.line, startsWith('Vigilancia parada'));
  });

  test('desde cuándo está a ciegas sobrevive a un cierre', () {
    now = t0;
    c.evaluate();
    final again = CoverageLogic(now: () => now)..load(c.toJson());
    now = t0.add(const Duration(hours: 1));
    expect(again.evaluate().of(SituationDomain.cyber)!.blindSince, t0);
  });

  group('con cientos de fuentes', () {
    SourceHealthReport many(int ok, int total, {Set<SituationDomain> layers = const {SituationDomain.political}, Map<String, bool> own = const {}}) =>
        SourceHealthReport(
          source: 'watch',
          at: now,
          sources: [
            for (var i = 0; i < total; i++)
              IntelSource(
                id: 'news:f$i',
                name: 'f$i',
                bloc: Bloc.intl,
                kind: WatchSourceKind.media,
                reliability: Reliability.b,
                url: 'https://f$i.example',
                layers: layers,
              ),
          ],
          health: {
            for (var i = 0; i < total; i++)
              'news:f$i': SourceHealth(sourceId: 'news:f$i', lastOk: i < ok ? now : null, lastTry: now, every: const Duration(minutes: 45)),
            for (final e in own.entries)
              e.key: SourceHealth(sourceId: e.key, lastOk: e.value ? now : null, lastTry: now, every: const Duration(minutes: 15)),
          },
        );

    test('cada una cuenta en sus capas, y bastan unas cuantas', () {
      expect(CoverageLogic.needed(3), 1);
      expect(CoverageLogic.needed(12), 4);
      expect(CoverageLogic.needed(200), 12);
      c.onHealth(many(20, 200));
      final l = c.evaluate().of(SituationDomain.political)!;
      expect((l.alive, l.expected, l.blind), (20, 200, false));
      expect(c.evaluate().of(SituationDomain.social), isNull);
    });

    test('una que respondió y espera su turno por el tope de datos no está caída', () {
      final r = many(40, 40);
      c.onHealth(r);
      now = now.add(const Duration(hours: 4));
      // Otras fuentes siguen respondiendo: la app no está parada.
      c.onHealth(SourceHealthReport(
        source: 'watch',
        at: now,
        sources: r.sources,
        health: {...r.health, 'dims:kev': SourceHealth(sourceId: 'dims:kev', lastOk: now, lastTry: now)},
      ));
      expect(c.evaluate().of(SituationDomain.political)!.alive, 40);
    });

    test('si la app estuvo parada, no se da por visto', () {
      c.onHealth(many(40, 40));
      now = now.add(const Duration(hours: 5));
      final b = c.evaluate();
      expect(b.of(SituationDomain.political)!.alive, 0);
      expect(b.causes[SituationDomain.political], isNot(BlindCause.broken));
    });

    test('si caen casi todas, se dice', () {
      c.onHealth(many(5, 200));
      c.evaluate();
      now = now.add(const Duration(minutes: 50));
      c.onHealth(many(5, 200));
      expect(c.evaluate().of(SituationDomain.political)!.blind, isTrue);
    });

    test('que la prensa responda no tapa que falten los sensores de radiación', () {
      final r = many(20, 20, layers: const {SituationDomain.cbrn}, own: const {'cbrn:x': false});
      c.onHealth(r);
      c.evaluate();
      now = now.add(const Duration(minutes: 50));
      c.onHealth(many(20, 20, layers: const {SituationDomain.cbrn}, own: const {'cbrn:x': false}));
      final l = c.evaluate().of(SituationDomain.cbrn)!;
      expect((l.alive, l.expected, l.blind), (0, 1, true));
    });
  });
}
