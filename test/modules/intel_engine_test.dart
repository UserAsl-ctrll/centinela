import 'dart:io';

import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/modules/osint/anomaly.dart';
import 'package:centinela/modules/osint/codec.dart';
import 'package:centinela/modules/osint/fetcher.dart';
import 'package:centinela/modules/osint/indicators.dart';
import 'package:centinela/modules/osint/osint_module.dart';
import 'package:centinela/modules/osint/store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'osint_test.dart' show FakeFetcher, gdacs, headlines, item, swpc, usgs, volume;

void main() {
  final now = DateTime.utc(2026, 12, 17, 8);

  group('anomalías', () {
    const ind = Indicator(
      id: 'usgs.quakes_m45_24h',
      name: 'Terremotos',
      layer: IntelLayer.environment,
      unit: 'terremotos',
    );
    List<IndicatorPoint> series(List<double> values) => [
      for (var i = 0; i < values.length; i++)
        IndicatorPoint(
          indicatorId: ind.id,
          at: now.subtract(Duration(hours: 2 * (values.length - i))),
          value: values[i],
          sourceId: 'usgs',
          collectedAt: now,
        ),
    ];
    IndicatorPoint latest(double v) =>
        IndicatorPoint(indicatorId: ind.id, at: now, value: v, sourceId: 'usgs', collectedAt: now);

    test('sin historia suficiente aprende y no opina', () {
      final b = Anomaly.evaluate(ind, series(List.filled(20, 10.0)), latest(50));
      expect(b.ready, isFalse);
      expect(b.needed, Anomaly.minPoints);
      expect(Anomaly.signal(ind, b, now), isNull);
    });

    test('mediana y MAD: lo normal no salta; un pico sale como indicio', () {
      final values = [for (var i = 0; i < 60; i++) 8.0 + (i % 5)]; // 5 días entre 8 y 12
      final normal = Anomaly.evaluate(ind, series(values), latest(12));
      expect(normal.ready, isTrue);
      expect(normal.median, 10);
      expect(Anomaly.signal(ind, normal, now), isNull);

      final spike = Anomaly.evaluate(ind, series(values), latest(30));
      expect(spike.score, closeTo(20 / Anomaly.madToSigma, 1e-9));
      final s = Anomaly.signal(ind, spike, now)!;
      expect([s.claim, s.verification, s.hazard, s.layer, s.level], [
        Claim.signal,
        Verification.provisional,
        WorldHazard.signal,
        IntelLayer.environment,
        WorldLevel.high,
      ]);
      expect(s.title, 'Terremotos: 30 terremotos');
      expect(s.detail, contains('Lo habitual es 10 terremotos'));
      expect(s.detail, contains('Es un indicio, no un hecho'));
    });

    test('un recuento casi fijo no salta por una unidad; si bajar es lo malo, solo cuenta bajar', () {
      final flat = series(List.filled(60, 1.0));
      expect(Anomaly.evaluate(ind, flat, latest(2)).score, 2, reason: 'escala mínima = minChange / 2');
      expect(Anomaly.signal(ind, Anomaly.evaluate(ind, flat, latest(2)), now), isNull);
      expect(Anomaly.signal(ind, Anomaly.evaluate(ind, flat, latest(4)), now)!.level, WorldLevel.elevated);
      const reserves = Indicator(id: 'x', name: 'Reservas', layer: IntelLayer.energy, unit: '%', higherIsWorse: false);
      expect(Anomaly.levelOf(reserves, -6), WorldLevel.elevated);
      expect(Anomaly.levelOf(reserves, 6), isNull);
      expect(Anomaly.levelOf(ind, 3.4), isNull);
      expect(Anomaly.levelOf(ind, 3.6), WorldLevel.low);
    });

    test('varias señales en la misma capa forman una hipótesis, nunca un hecho', () {
      WorldItem sig(String id, WorldLevel l, IntelLayer layer) => WorldItem(
        id: id,
        feed: 'centinela',
        hazard: WorldHazard.signal,
        level: l,
        title: id,
        at: now,
        layer: layer,
        claim: Claim.signal,
      );
      expect(Anomaly.convergence([sig('a', WorldLevel.elevated, IntelLayer.energy)], now), isEmpty);
      final c = Anomaly.convergence([
        sig('a', WorldLevel.elevated, IntelLayer.energy),
        sig('b', WorldLevel.high, IntelLayer.energy),
        sig('c', WorldLevel.high, IntelLayer.economy),
      ], now).single;
      expect([c.id, c.claim, c.level, c.layer], [
        'signal:convergence:energy',
        Claim.hypothesis,
        WorldLevel.high,
        IntelLayer.energy,
      ]);
      expect(c.detail, contains('a; b'));
    });
  });

  group('etiquetas de cada fuente', () {
    test('verificación por defecto y capa', () {
      expect(Indicators.verificationOf('usgs'), Verification.confirmed);
      expect(Indicators.verificationOf('gdelt'), Verification.unverified);
      expect(Indicators.verificationOf('firms'), Verification.provisional);
      final pulse = item('gdelt:pulse', WorldLevel.elevated).copyWith();
      expect(Indicators.layerOf(WorldItem(id: 'g', feed: 'gdelt', hazard: WorldHazard.unrest, level: WorldLevel.low, title: 't', at: now)), IntelLayer.social);
      expect(Indicators.layerOf(pulse), IntelLayer.environment);
    });

    test('se guardan y se leen (y lo viejo, sin ellas, toma lo de siempre)', () {
      final s = WorldItem(
        id: 'signal:x',
        feed: 'centinela',
        hazard: WorldHazard.signal,
        level: WorldLevel.elevated,
        title: 'x',
        at: now,
        layer: IntelLayer.social,
        claim: Claim.hypothesis,
        verification: Verification.provisional,
      );
      final back = WorldCodec.decode(WorldCodec.encode(WorldMemory(items: [s, item('a', WorldLevel.low)])))!.items;
      expect([back[0].claim, back[0].verification, back[0].layer], [Claim.hypothesis, Verification.provisional, IntelLayer.social]);
      expect([back[1].claim, back[1].verification, back[1].layer], [Claim.fact, Verification.confirmed, IntelLayer.environment]);
    });
  });

  group('almacén de historia en archivos', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('intel_test'));
    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('añade, lee por fecha, salta líneas dañadas, poda por meses y borra', () async {
      final s = FileIntelStore(dir);
      final nov = DateTime.utc(2026, 11, 20);
      final dec = DateTime.utc(2026, 12, 17);
      IndicatorPoint p(String id, DateTime at, double v) =>
          IndicatorPoint(indicatorId: id, at: at, value: v, sourceId: 'usgs', collectedAt: at);

      await s.addItems([item('a', WorldLevel.high, at: nov), item('b', WorldLevel.low, at: dec)]);
      await s.addPoints([p('q', dec, 3), p('q', nov, 5), p('otro', dec, 9)]);

      expect((await s.items()).map((i) => i.id), ['a', 'b']);
      expect((await s.items(since: DateTime.utc(2026, 12))).map((i) => i.id), ['b']);
      expect((await s.points('q')).map((x) => x.value), [5, 3]);

      File('${dir.path}/points-2026-12.jsonl').writeAsStringSync('{"id":"q","a', mode: FileMode.append);
      expect((await s.points('q')).map((x) => x.value), [5, 3], reason: 'una línea cortada se salta');

      await s.prune(DateTime.utc(2026, 12, 5));
      expect((await s.items()).map((i) => i.id), ['b']);
      expect((await s.points('q')).map((x) => x.value), [3]);

      await s.clear();
      expect(await dir.exists(), isFalse);
      expect(await s.items(), isEmpty);
    });
  });

  group('en el Vigía', () {
    late FakeFetcher net;
    late MemoryIntelStore history;
    var clock = now;

    setUp(() {
      clock = now;
      net = FakeFetcher();
      history = MemoryIntelStore();
      net.responses
        ..['www.gdacs.org'] = gdacs([])
        ..['earthquake.usgs.gov'] = usgs([
          {'id': 'q0', 'mag': 4.8, 'lat': -30.0, 'lon': -71.0},
        ])
        ..['eonet.gsfc.nasa.gov'] = {'events': <Object>[]}
        ..['services.swpc.noaa.gov'] = swpc()
        ..['api.gdeltproject.orgArtList'] = headlines
        ..['api.gdeltproject.orgTimelineVol'] = volume(List<double>.filled(288, 1.0));
      // Cinco días aprendiendo: siempre 1 terremoto M4,5+.
      history.pointLog.addAll([
        for (var i = 1; i <= 60; i++)
          IndicatorPoint(
            indicatorId: Indicators.quakes.id,
            at: now.subtract(Duration(hours: 2 * i)),
            value: 1,
            sourceId: 'usgs',
            collectedAt: now,
          ),
      ]);
    });

    test('un pico sale como «Indicio», avisa como tal y no se reparte por la malla', () async {
      final m = OsintModule(
        fetcher: net,
        earlyWarning: false,
        store: MemoryWorldStore(),
        history: history,
        gdeltGap: Duration.zero,
        retryWait: Duration.zero,
        autoSchedule: false,
      );
      final host = ModuleHost(modules: [m], clock: () => clock);
      final snaps = <WorldSnapshot>[];
      final alerts = <Alert>[];
      host.bus.on<WorldSnapshot>().listen(snaps.add);
      host.bus.on<Alert>().listen(alerts.add);
      await host.startAll();

      await m.sweep(); // línea base
      await pumpEventQueue();
      expect(snaps.last.items.where((i) => i.claim != Claim.fact), isEmpty);
      final b = snaps.last.baselines.firstWhere((b) => b.indicatorId == Indicators.quakes.id);
      expect(b.ready, isTrue);
      expect(b.median, 1);

      clock = now.add(const Duration(minutes: 15));
      net.responses['earthquake.usgs.gov'] = usgs([
        for (var i = 0; i < 20; i++) {'id': 'q$i', 'mag': 4.6, 'lat': -30.0 + i, 'lon': -71.0},
      ]);
      await m.sweep();
      await pumpEventQueue();
      final s = snaps.last.items.singleWhere((i) => i.claim == Claim.signal);
      expect(s.verification, Verification.provisional);
      expect(s.feed, 'centinela');
      final a = alerts.singleWhere((a) => a.ruleId == 'world:${s.id}');
      expect(a.title, startsWith('Indicio: '));
      expect(history.pointLog.length, 60 + 2 * Indicators.all.length);

      // Borrar el historial lo borra todo.
      host.bus.publish(WorldClearHistory(source: 'ui', at: clock));
      await pumpEventQueue();
      expect(history.pointLog, isEmpty);
      expect(host.blackboard.latest<WorldHistoryCleared>(), isNotNull);
      await host.dispose();
    });
  });
}
