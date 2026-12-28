import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/modules/osint/codec.dart';
import 'package:centinela/modules/osint/delta.dart';
import 'package:centinela/modules/osint/feeds.dart';
import 'package:centinela/modules/osint/fetcher.dart';
import 'package:centinela/modules/osint/osint_module.dart';
import 'package:flutter_test/flutter_test.dart';

import 'osint_regional_test.dart' show capWith, emsc, firmsHeader, firmsRow;

// Respuestas reducidas con la forma real de cada API.

Map<String, Object?> gdacs(List<Map<String, Object?>> events) => {
  'type': 'FeatureCollection',
  'features': [
    for (final e in events)
      {
        'type': 'Feature',
        'geometry': {
          'type': 'Point',
          'coordinates': [e['lon'] ?? 142.4, e['lat'] ?? 38.3],
        },
        'properties': {
          'eventtype': e['type'] ?? 'EQ',
          'eventid': e['id'] ?? 1,
          'episodeid': 1,
          'name': 'Earthquake in Japan',
          'alertlevel': e['level'] ?? 'Orange',
          'alertscore': 2,
          'country': e['country'] ?? 'Japan',
          'fromdate': e['from'] ?? '2026-12-17T06:10:00',
          'todate': '2026-12-17T06:10:00',
          'iscurrent': e['current'] ?? 'true',
          'url': {'report': 'https://www.gdacs.org/report.aspx?eventid=${e['id'] ?? 1}'},
          'severitydata': {'severity': 7.1, 'severitytext': 'Magnitude 7.1M, Depth:10km', 'severityunit': 'M'},
        },
      },
  ],
};

Map<String, Object?> usgs(List<Map<String, Object?>> quakes) => {
  'type': 'FeatureCollection',
  'features': [
    for (final q in quakes)
      {
        'type': 'Feature',
        'id': q['id'] ?? 'us7000abcd',
        'properties': {
          'mag': q['mag'] ?? 6.3,
          'place': q['place'] ?? '80 km E of Namie, Japan',
          'time': q['time'] ?? DateTime.utc(2026, 12, 17, 6, 10).millisecondsSinceEpoch,
          'url': 'https://earthquake.usgs.gov/earthquakes/eventpage/${q['id'] ?? 'us7000abcd'}',
          'alert': q['alert'],
          'tsunami': q['tsunami'] ?? 0,
          'title': 'M 6.3 - 80 km E of Namie, Japan',
        },
        'geometry': {
          'type': 'Point',
          'coordinates': [q['lon'] ?? 142.0, q['lat'] ?? 38.0, 10.0],
        },
      },
  ],
};

final eonet = {
  'title': 'EONET Events',
  'events': [
    {
      'id': 'EONET_1',
      'title': 'Typhoon Kalmaegi',
      'link': 'https://eonet.gsfc.nasa.gov/api/v3/events/EONET_1',
      'closed': null,
      'categories': [
        {'id': 'severeStorms', 'title': 'Severe Storms'},
      ],
      'sources': [
        {'id': 'JTWC', 'url': 'https://www.metoc.navy.mil/jtwc/products/wp3126.tcw'},
      ],
      'geometry': [
        {
          'magnitudeValue': 65.0,
          'magnitudeUnit': 'kts',
          'date': '2026-12-16T00:00:00Z',
          'type': 'Point',
          'coordinates': [128.0, 14.0],
        },
        {
          'magnitudeValue': 100.0,
          'magnitudeUnit': 'kts',
          'date': '2026-12-17T00:00:00Z',
          'type': 'Point',
          'coordinates': [126.5, 14.6],
        },
      ],
    },
  ],
};

Map<String, Object?> swpc({String g = '0', String gForecast = '0', String r = '0'}) => {
  for (final (k, gs) in [('-1', '0'), ('0', g), ('1', gForecast), ('2', '0'), ('3', '0')])
    k: {
      'DateStamp': '2026-12-17',
      'TimeStamp': '06:00:00',
      'R': {'Scale': k == '0' ? r : '0', 'Text': 'none', 'MinorProb': null, 'MajorProb': null},
      'S': {'Scale': '0', 'Text': 'none', 'Prob': null},
      'G': {'Scale': gs, 'Text': 'none'},
    },
};

final headlines = {
  'articles': [
    {
      'url': 'https://a.example/1',
      'title': 'Evacuación masiva tras el terremoto de 7,1',
      'seendate': '20261217T071500Z',
      'domain': 'a.example',
      'language': 'Spanish',
      'sourcecountry': 'Spain',
    },
    {
      'url': 'https://b.example/2',
      'title': 'Evacuación masiva tras el terremoto de 7,2',
      'seendate': '20261217T071500Z',
      'domain': 'b.example',
    },
    {'url': 'https://c.example/3', 'title': 'Otro asunto', 'seendate': '20261217T070000Z'},
  ],
};

Map<String, Object?> volume(List<double> values) => {
  'query_details': {'title': 'x'},
  'timeline': [
    {
      'series': 'Volume Intensity',
      'data': [
        for (var i = 0; i < values.length; i++)
          {'date': '20261214T${(i % 24).toString().padLeft(2, '0')}0000Z', 'value': values[i]},
      ],
    },
  ],
};

/// Red falsa: responde según el servidor (y el modo de GDELT o la ruta de
/// los avisos). Si no hay respuesta, falla.
class FakeFetcher implements JsonFetcher {
  final responses = <String, Object?>{};
  final calls = <Uri>[];
  bool offline = false;

  /// Errores de una sola vez por clave (p. ej. GDELT con 429 a ratos).
  final failOnce = <String, String>{};

  static String keyOf(Uri uri) {
    if (uri.host == 'alerts.kde.org') return 'kde${uri.path}';
    if (uri.host.startsWith('firms')) return 'firms';
    return uri.host + (uri.queryParameters['mode'] ?? '');
  }

  Object? _answer(Uri uri) {
    calls.add(uri);
    if (offline) throw const FeedError('Sin conexión');
    final key = keyOf(uri);
    if (failOnce.remove(key) case final error?) throw FeedError(error);
    if (!responses.containsKey(key)) throw const FeedError('Error 500');
    return responses[key];
  }

  @override
  Future<Object?> get(Uri uri) async => _answer(uri);

  @override
  Future<String> text(Uri uri) async => _answer(uri)! as String;
}

WorldItem item(
  String id,
  WorldLevel level, {
  DateTime? at,
  double? km,
  GeoPoint? point,
  String feed = 'gdacs',
  WorldHazard hazard = WorldHazard.earthquake,
}) =>
    WorldItem(
      id: id,
      feed: feed,
      hazard: hazard,
      level: level,
      title: id,
      at: at ?? DateTime.utc(2026, 12, 17),
      distanceKm: km,
      point: point,
    );

void main() {
  final now = DateTime.utc(2026, 12, 17, 8);

  group('lectura de fuentes', () {
    test('GDACS: nivel, tipo, punto, fecha UTC y descarta lo que ya no está activo', () {
      final items = Feeds.parseGdacs(
        gdacs([
          {'id': 1, 'level': 'Red'},
          {'id': 2, 'type': 'TC', 'level': 'Orange', 'country': 'Philippines'},
          {'id': 3, 'current': 'false'},
          {'id': 4, 'type': 'XX'},
        ]),
      );
      expect(items.map((i) => i.id), ['gdacs:EQ:1', 'gdacs:TC:2']);
      final eq = items.first;
      expect(eq.level, WorldLevel.critical);
      expect(eq.hazard, WorldHazard.earthquake);
      expect(eq.title, 'Terremoto · Japan');
      expect(eq.point, const GeoPoint(38.3, 142.4));
      expect(eq.at, DateTime.utc(2026, 12, 17, 6, 10));
      expect(eq.detail, contains('Magnitude 7.1M'));
      expect(eq.url, 'https://www.gdacs.org/report.aspx?eventid=1');
      expect(items[1].level, WorldLevel.high);
      expect(items[1].hazard, WorldHazard.cyclone);
    });

    test('GDACS: una respuesta rara no rompe nada', () {
      expect(Feeds.parseGdacs(null), isEmpty);
      expect(Feeds.parseGdacs({'features': 'x'}), isEmpty);
      expect(
        Feeds.parseGdacs({
          'features': [1, null, {}],
        }),
        isEmpty,
      );
    });

    test('USGS: alerta PAGER, magnitud y tsunami', () {
      final items = Feeds.parseUsgs(
        usgs([
          {'id': 'a', 'mag': 6.3},
          {'id': 'b', 'mag': 5.1, 'tsunami': 1},
          {'id': 'c', 'mag': 6.0, 'alert': 'red'},
          {'id': 'd', 'mag': 7.4},
        ]),
      );
      expect(items.map((i) => i.level), [
        WorldLevel.elevated,
        WorldLevel.elevated,
        WorldLevel.critical,
        WorldLevel.high,
      ]);
      expect(items[0].title, 'Terremoto M6,3');
      expect(items[1].hazard, WorldHazard.tsunami);
      expect(items[1].detail, contains('tsunami'));
      expect(items[0].at, DateTime.utc(2026, 12, 17, 6, 10));
      expect(items[0].point, const GeoPoint(38.0, 142.0));
    });

    test('EONET: última posición del ciclón y su viento', () {
      final i = Feeds.parseEonet(eonet).single;
      expect(i.id, 'eonet:EONET_1');
      expect(i.level, WorldLevel.high); // 100 kt: huracán mayor
      expect(i.point, const GeoPoint(14.6, 126.5));
      expect(i.detail, contains('185 km/h'));
      expect(i.url, contains('jtwc'));
    });

    test('NOAA: tormenta geomagnética actual y prevista', () {
      expect(Feeds.parseSwpc(swpc(), now), isEmpty);
      final items = Feeds.parseSwpc(swpc(g: '2', gForecast: '4', r: '3'), now);
      expect(items.map((i) => i.id), ['swpc:G', 'swpc:Gf', 'swpc:R']);
      expect(items[0].level, WorldLevel.elevated);
      expect(items[1].level, WorldLevel.critical);
      expect(items[1].title, 'Prevista tormenta geomagnética G4');
      expect(items[2].level, WorldLevel.high);
    });

    test('GDELT: titulares sin repetidos y fecha bien leída', () {
      final h = Feeds.parseGdeltHeadlines(headlines);
      expect(h.map((x) => x.url), ['https://a.example/1', 'https://c.example/3']);
      expect(h.first.at, DateTime.utc(2026, 12, 17, 7, 15));
      expect(h.first.country, 'Spain');
    });

    test('GDELT: el pulso detecta un pico frente a lo normal', () {
      final calm = List<double>.filled(288, 1.0);
      expect(Feeds.pulseOf(calm)!.level, WorldLevel.low);
      expect(Feeds.pulseOf(calm)!.ratio, closeTo(1, 1e-9));
      expect(Feeds.pulseItem(Feeds.pulseOf(calm), now), isNull);

      final spike = [...List<double>.filled(279, 1.0), ...List<double>.filled(9, 3.0)];
      final p = Feeds.pulseOf(spike)!;
      expect(p.ratio, closeTo(3, 1e-9));
      expect(p.level, WorldLevel.critical);
      expect(p.bars, hasLength(12));
      expect(Feeds.pulseItem(p, now)!.title, 'Pico de noticias de conflicto ×3,0');

      expect(Feeds.pulseOf(List<double>.filled(20, 1.0)), isNull, reason: 'pocos datos');
      expect(Feeds.parseGdeltVolume(volume([1, 2, 3])), [1, 2, 3]);
    });

    test('las direcciones son las de cada API', () {
      final g = Feeds.gdacsUri(now).toString();
      expect(g, startsWith('https://www.gdacs.org/gdacsapi/api/events/geteventlist/SEARCH?'));
      expect(g, contains('alertlevel=orange;red'));
      expect(g, contains('todate=2026-12-17'));
      expect(Feeds.gdeltHeadlinesUri().queryParameters['query'], contains('sourcelang:spanish'));
      expect(Feeds.gdeltVolumeUri().queryParameters['mode'], 'TimelineVol');
    });
  });

  group('motor de cambios', () {
    test('primera vuelta = línea base; luego avisa de lo nuevo y de lo que empeora, una sola vez', () {
      final t0 = now;
      var d = WorldDelta.compute(current: [item('a', WorldLevel.high)], previous: [], seen: {}, now: t0);
      expect(d.alerting, isEmpty);
      expect(d.items.single.change, WorldChange.none);

      final t1 = t0.add(const Duration(minutes: 15));
      d = WorldDelta.compute(
        current: [item('a', WorldLevel.high), item('b', WorldLevel.elevated)],
        previous: d.items,
        seen: d.seen,
        now: t1,
      );
      expect(d.alerting, {'b'});
      expect(d.items.map((i) => i.change), [WorldChange.none, WorldChange.fresh]);

      final t2 = t1.add(const Duration(minutes: 15));
      d = WorldDelta.compute(
        current: [item('a', WorldLevel.critical), item('b', WorldLevel.elevated)],
        previous: d.items,
        seen: d.seen,
        now: t2,
      );
      expect(d.alerting, {'a'});
      expect(d.items.first.change, WorldChange.escalated);
      expect(d.items[1].change, WorldChange.fresh, reason: 'sigue marcado 12 h');

      // Baja y vuelve a subir al mismo nivel: no se repite el aviso.
      final t3 = t2.add(const Duration(minutes: 15));
      d = WorldDelta.compute(current: [item('a', WorldLevel.high)], previous: d.items, seen: d.seen, now: t3);
      expect(d.calmed, 2, reason: 'a baja de nivel y b (amarillo) desaparece');
      expect(d.alerting, isEmpty);
      d = WorldDelta.compute(current: [item('a', WorldLevel.critical)], previous: d.items, seen: d.seen, now: t3);
      expect(d.alerting, isEmpty);

      // Pasadas 12 h ya no sale como "empeora".
      d = WorldDelta.compute(
        current: [item('a', WorldLevel.critical)],
        previous: d.items,
        seen: d.seen,
        now: t2.add(const Duration(hours: 13)),
      );
      expect(d.items.single.change, WorldChange.none);
    });

    test('prioridad: rojo = FLASH; naranja cerca = FLASH; amarillo lejos = solo en la lista', () {
      WorldItem fresh(WorldLevel l, {double? km}) => item('x', l, km: km).copyWith(change: WorldChange.fresh);
      expect(WorldTier.of(fresh(WorldLevel.critical)), WorldTier.flash);
      expect(WorldTier.of(fresh(WorldLevel.high, km: 120)), WorldTier.flash);
      expect(WorldTier.of(fresh(WorldLevel.high)), WorldTier.priority);
      expect(WorldTier.of(fresh(WorldLevel.elevated, km: 120)), WorldTier.priority);
      expect(WorldTier.of(fresh(WorldLevel.elevated)), WorldTier.routine);
      expect(WorldTier.of(item('x', WorldLevel.critical)), WorldTier.routine, reason: 'sin cambio no avisa');
    });

    test('índice: calma sin sucesos, sube con lo grave y con lo cercano', () {
      expect(WorldIndex.score([], null, now), 0);
      final far = WorldIndex.score([item('a', WorldLevel.critical)], null, now);
      final near = WorldIndex.score([item('a', WorldLevel.critical, km: 50)], null, now);
      expect(far, greaterThan(30));
      expect(near, greaterThan(far));
      expect(WorldIndex.band(0), 'Calma');
      expect(WorldIndex.band(70), 'Crisis');
      expect(WorldIndex.trend(40, 30), WorldTrend.worse);
      expect(WorldIndex.trend(31, 30), WorldTrend.steady);
    });

    test('el mismo terremoto en GDACS y USGS cuenta una vez, con el nivel más alto', () {
      final merged = mergeDuplicates([
        item('usgs:1', WorldLevel.elevated, feed: 'usgs', point: const GeoPoint(38.0, 142.0)),
        item('gdacs:EQ:1', WorldLevel.high, point: const GeoPoint(38.3, 142.4)),
        item('usgs:2', WorldLevel.low, feed: 'usgs', point: const GeoPoint(-20, -70)),
      ]);
      expect(merged.map((i) => i.id), ['gdacs:EQ:1', 'usgs:2']);
    });

    test('dos incendios distintos en la misma región no se funden en uno', () {
      const fire = WorldHazard.wildfire;
      final merged = mergeDuplicates([
        // Mismo incendio en dos fuentes (a ~10 km): uno solo.
        item('gdacs:WF:1', WorldLevel.high, hazard: fire, point: const GeoPoint(40.0, -4.0)),
        item('eonet:1', WorldLevel.elevated, feed: 'eonet', hazard: fire, point: const GeoPoint(40.08, -4.05)),
        // Otro incendio a ~300 km: antes (600 km) desaparecía.
        item('eonet:2', WorldLevel.elevated, feed: 'eonet', hazard: fire, point: const GeoPoint(42.7, -4.0)),
      ]);
      expect(merged.map((i) => i.id), ['gdacs:WF:1', 'eonet:2']);
    });

    test('un ciclón sigue contando una vez aunque las fuentes difieran cientos de km', () {
      const cy = WorldHazard.cyclone;
      final merged = mergeDuplicates([
        item('gdacs:TC:1', WorldLevel.high, hazard: cy, point: const GeoPoint(20.0, 130.0)),
        item('eonet:9', WorldLevel.elevated, feed: 'eonet', hazard: cy, point: const GeoPoint(22.5, 131.0)),
      ]);
      expect(merged.map((i) => i.id), ['gdacs:TC:1']);
    });

    test('cada tipo de suceso tiene su radio', () {
      expect(mergeWindow(WorldHazard.wildfire).$1, lessThan(mergeWindow(WorldHazard.cyclone).$1));
      expect(mergeWindow(WorldHazard.earthquake), (150, const Duration(hours: 2)));
      for (final h in WorldHazard.values.where((h) => h != WorldHazard.signal)) {
        expect(mergeWindow(h).$1, greaterThan(0), reason: '$h');
      }
      expect(mergeWindow(WorldHazard.signal).$1, 0, reason: 'los indicios no se funden entre sí');
    });
  });

  test('la memoria se guarda y se recupera igual', () {
    final mem = WorldMemory(
      items: [item('a', WorldLevel.high, km: 12.5, point: const GeoPoint(1, 2)).copyWith(change: WorldChange.fresh)],
      seen: {'a': SeenItem(WorldLevel.high, firstSeen: now, lastSeen: now, escalatedAt: now)},
      index: 42,
      headlines: [WorldHeadline(title: 't', url: 'u', at: now, domain: 'd')],
      pulse: const WorldPulse(ratio: 1.5, level: WorldLevel.elevated, bars: [1.0, null, 2.0]),
      feeds: const [WorldFeedStatus(id: 'usgs', name: 'USGS', ok: false, error: 'Sin conexión')],
      checkedAt: now,
    );
    final back = WorldCodec.decode(WorldCodec.encode(mem))!;
    final i = back.items.single;
    expect(
      [i.id, i.level, i.change, i.distanceKm, i.point],
      ['a', WorldLevel.high, WorldChange.fresh, 12.5, const GeoPoint(1, 2)],
    );
    expect(back.seen['a']!.escalatedAt, now);
    expect(back.index, 42);
    expect(back.pulse!.bars, [1.0, null, 2.0]);
    expect(back.feeds.single.error, 'Sin conexión');
    expect(back.checkedAt, now);
    expect(WorldCodec.decode('{roto'), isNull);
    expect(WorldCodec.decode('{"v":99}'), isNull);
  });

  group('módulo', () {
    late FakeFetcher net;
    late MemoryWorldStore store;
    var clock = now;

    setUp(() {
      clock = now;
      net = FakeFetcher();
      store = MemoryWorldStore();
      net.responses
        ..['www.gdacs.org'] = gdacs([
          {'id': 1, 'level': 'Orange'},
        ])
        ..['earthquake.usgs.gov'] = usgs([
          {'id': 'far', 'mag': 4.8, 'lat': -30.0, 'lon': -71.0},
        ])
        ..['eonet.gsfc.nasa.gov'] = {'events': <Object>[]}
        ..['services.swpc.noaa.gov'] = swpc()
        ..['api.gdeltproject.orgArtList'] = headlines
        ..['api.gdeltproject.orgTimelineVol'] = volume(List<double>.filled(288, 1.0));
    });

    Future<(ModuleHost, OsintModule, List<WorldSnapshot>, List<Alert>)> boot({WorldStore? personal}) async {
      final m = OsintModule(
        fetcher: net,
        personalStore: personal,
        earlyWarning: false,
        store: store,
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
      await pumpEventQueue();
      return (host, m, snaps, alerts);
    }

    test('primera vuelta: foto del mundo sin avisos; luego avisa de lo nuevo grave', () async {
      final (host, m, snaps, alerts) = await boot();
      expect(snaps, isEmpty, reason: 'sin nada guardado no hay foto hasta la primera vuelta');

      await m.sweep();
      await pumpEventQueue();
      final s = snaps.last;
      expect(s.fromCache, isFalse);
      expect(s.items.map((i) => i.id), ['gdacs:EQ:1', 'usgs:far']);
      expect(s.feeds.map((f) => f.ok), everyElement(isTrue));
      expect(s.feeds.map((f) => f.id), ['gdacs', 'usgs', 'eonet', 'swpc', 'gdelt']);
      expect(s.headlines, hasLength(2));
      expect(s.pulse!.level, WorldLevel.low);
      expect(s.index, greaterThan(0));
      expect(alerts, isEmpty, reason: 'la primera vuelta es la línea base');
      expect(host.blackboard.latest<WorldSnapshot>(), same(s));

      // Aparece un terremoto rojo y otro naranja; el naranja anterior sigue igual.
      clock = now.add(const Duration(minutes: 15));
      net.responses['www.gdacs.org'] = gdacs([
        {'id': 1, 'level': 'Orange'},
        {'id': 2, 'level': 'Red', 'lat': 10.0, 'lon': 10.0, 'country': 'Chad'},
        {'id': 3, 'level': 'Orange', 'type': 'FL', 'lat': -5.0, 'lon': 30.0, 'country': 'Tanzania'},
      ]);
      await m.sweep();
      await pumpEventQueue();
      expect(alerts.map((a) => (a.ruleId, a.level)), [
        ('world:gdacs:EQ:2', AlertLevel.critical),
        ('world:gdacs:FL:3', AlertLevel.warning),
      ]);
      expect(alerts.first.title, 'Terremoto · Chad');
      expect(snaps.last.changed.map((i) => i.id), unorderedEquals(['gdacs:EQ:2', 'gdacs:FL:3']));
      expect(snaps.last.items.first.id, 'gdacs:EQ:2', reason: 'lo rojo, arriba');

      // La vuelta siguiente no repite los avisos.
      clock = now.add(const Duration(minutes: 30));
      await m.sweep();
      await pumpEventQueue();
      expect(alerts, hasLength(2));
      await host.dispose();
    });

    test('si el nivel de la familia subió con la app cerrada, avisa al reabrir (y no repite)', () async {
      final personal = MemoryWorldStore();
      final fix = LocationFix(source: 't', at: now, point: const GeoPoint(10.5, 10.5), accuracyM: 10);
      final (host, m, _, before) = await boot(personal: personal);
      host.bus.publish(fix);
      await pumpEventQueue();
      await m.sweep();
      await pumpEventQueue();
      expect(before.where((a) => a.ruleId.startsWith('family:')), isEmpty);
      await host.dispose();

      // Con la app cerrada, algo grave cerca.
      net.responses['www.gdacs.org'] = gdacs([
        {'id': 2, 'level': 'Orange', 'lat': 10.0, 'lon': 10.0, 'country': 'Chad'},
      ]);
      clock = now.add(const Duration(hours: 5));
      final (host2, m2, _, after) = await boot(personal: personal);
      host2.bus.publish(fix);
      await pumpEventQueue();
      await m2.sweep();
      await pumpEventQueue();
      final a = after.singleWhere((a) => a.ruleId == 'family:2');
      expect(a.official, isTrue);
      expect(a.why, isNotEmpty);
      expect(a.refs, contains('gdacs:EQ:2'), reason: 'el mostrador lo junta con el aviso del propio suceso');
      await host2.dispose();

      final (host3, m3, _, again) = await boot(personal: personal);
      host3.bus.publish(fix);
      await pumpEventQueue();
      await m3.sweep();
      await pumpEventQueue();
      expect(again.where((a) => a.ruleId.startsWith('family:')), isEmpty);
      await host3.dispose();
    });

    test('cerca de mi posición avisa con más prioridad y lo dice', () async {
      final (host, m, _, alerts) = await boot();
      await m.sweep(); // línea base
      host.bus.publish(LocationFix(source: 't', at: now, point: const GeoPoint(10.5, 10.5), accuracyM: 10));
      await pumpEventQueue();
      net.responses['earthquake.usgs.gov'] = usgs([
        {'id': 'far', 'mag': 4.8, 'lat': -30.0, 'lon': -71.0},
        {'id': 'near', 'mag': 6.1, 'lat': 10.0, 'lon': 10.0},
      ]);
      clock = now.add(const Duration(minutes: 15));
      await m.sweep();
      await pumpEventQueue();
      final a = alerts.single;
      expect(a.ruleId, 'world:near:usgs:near');
      expect(a.level, AlertLevel.warning); // amarillo cerca = PRIORITY
      expect(a.title, startsWith('Terremoto M6,1 a 7'));
      expect(a.title, endsWith('km de ti'));
      await host.dispose();
    });

    test('una fuente caída conserva lo último; sin red se ve lo guardado', () async {
      final (host, m, snaps, _) = await boot();
      await m.sweep();
      await pumpEventQueue();

      net.responses.remove('www.gdacs.org');
      clock = now.add(const Duration(minutes: 15));
      await m.sweep();
      await pumpEventQueue();
      final partial = snaps.last;
      expect(partial.feeds.firstWhere((f) => f.id == 'gdacs').ok, isFalse);
      expect(partial.feeds.firstWhere((f) => f.id == 'gdacs').error, 'Error 500');
      expect(partial.items.map((i) => i.id), contains('gdacs:EQ:1'), reason: 'lo último que dio GDACS');

      net.offline = true;
      await m.sweep();
      await pumpEventQueue();
      final off = snaps.last;
      expect(off.fromCache, isTrue);
      expect(off.items.map((i) => i.id), contains('gdacs:EQ:1'));
      expect(off.feeds.every((f) => !f.ok), isTrue);
      await host.dispose();

      // Al reabrir la app sin red, lo guardado sale al momento.
      final (host2, _, snaps2, _) = await boot();
      expect(snaps2.single.fromCache, isTrue);
      expect(snaps2.single.items.map((i) => i.id), contains('gdacs:EQ:1'));
      await host2.dispose();
    });

    test('el botón Actualizar lanza una vuelta', () async {
      final (host, _, snaps, _) = await boot();
      host.bus.publish(WorldRefresh(source: 'ui', at: now));
      await pumpEventQueue();
      await pumpEventQueue();
      expect(snaps, isNotEmpty);
      expect(net.calls, hasLength(6));
      await host.dispose();
    });
    test('GDELT con 429 a ratos: el segundo intento vale y la fuente sale bien', () async {
      final (host, m, snaps, _) = await boot();
      net.failOnce['api.gdeltproject.orgArtList'] = 'Error 429';
      net.failOnce['eonet.gsfc.nasa.gov'] = 'No responde';
      await m.sweep();
      await pumpEventQueue();
      final s = snaps.last;
      expect(s.feeds.every((f) => f.ok), isTrue);
      expect(s.headlines, hasLength(2));

      // Si solo falla una de las dos llamadas, GDELT sigue contando como bien.
      net.responses.remove('api.gdeltproject.orgTimelineVol');
      await m.sweep();
      await pumpEventQueue();
      final g = snaps.last.feeds.firstWhere((f) => f.id == 'gdelt');
      expect(g.ok, isTrue);
      expect(g.error, 'Error 500');
      await host.dispose();
    });

    test('lo rápido se publica antes de esperar a GDELT', () async {
      final (host, m, snaps, _) = await boot();
      await m.sweep();
      await pumpEventQueue();
      // La primera vez, tres fotos: lo rápido (segundos), todo menos la prensa
      // y con la prensa.
      expect(snaps, hasLength(3));
      expect(snaps.first.headlines, isEmpty, reason: 'primera foto: aún sin prensa');
      expect(snaps[1].headlines, isEmpty);
      expect(snaps.last.headlines, hasLength(2));
      expect(snaps.first.items.map((i) => i.id), containsAll(['gdacs:EQ:1', 'usgs:far']));
      await host.dispose();
    });

    group('regional: lo que te afecta a ti', () {
      const toledo = GeoPoint(39.86, -4.02);

      void regional() {
        net.responses
          ..['kde/alert/area'] = ['yo', 'vecino', 'prueba']
          ..['kde/alert/yo'] = capWith(id: 'yo')
          // Otro aviso de la misma fuente, en otra zona (no te afecta).
          ..['kde/alert/vecino'] = capWith(id: 'vecino')
              .replaceAll('Valle del Tajo', 'Sierra de Gredos')
              .replaceAll(
                RegExp(r'<polygon>[^<]+</polygon>'),
                '<polygon>40.2,-5.2 40.3,-5.2 40.3,-5.1 40.2,-5.2</polygon>',
              )
          ..['kde/alert/prueba'] = capWith(id: 'prueba', status: 'Test')
          ..['www.seismicportal.eu'] = emsc([
            {'id': 'q', 'mag': 3.9, 'lat': 39.9, 'lon': -4.1},
          ])
          ..['firms'] = [firmsHeader, firmsRow(39.87, -4.03), firmsRow(39.871, -4.031)].join('\n');
      }

      test('sin posición no se mira lo regional', () async {
        regional();
        final (host, m, snaps, _) = await boot();
        await m.sweep();
        await pumpEventQueue();
        expect(snaps.last.here, isNull);
        expect(snaps.last.feeds.map((f) => f.id), isNot(contains('cap')));
        expect(net.calls.where((u) => u.host == 'alerts.kde.org'), isEmpty);
        await host.dispose();
      });

      test('el aviso de tu zona avisa ya en la primera vuelta; el de al lado, no', () async {
        regional();
        final (host, m, snaps, alerts) = await boot();
        host.bus.publish(LocationFix(source: 't', at: now, point: toledo, accuracyM: 10));
        await pumpEventQueue();
        await m.sweep();
        await pumpEventQueue();

        final s = snaps.last;
        expect(s.here, toledo);
        expect(s.feeds.map((f) => f.id), containsAll(['cap', 'emsc', 'firms']));
        expect(s.feeds.firstWhere((f) => f.id == 'cap').count, 2, reason: 'la prueba no cuenta');
        final near = s.nearby;
        expect(near.first.feed, 'cap');
        expect(near.first.affectsYou, isTrue);
        expect(near.first.place, 'Valle del Tajo');
        expect(near.map((i) => i.feed), containsAll(['cap', 'emsc', 'firms']));
        expect(near.where((i) => i.affectsYou), hasLength(1));
        final yellow = s.items.where((i) => i.level == WorldLevel.elevated).toList();
        expect(yellow, hasLength(greaterThan(1)));
        expect(yellow.first.affectsYou, isTrue, reason: 'a igual nivel, lo que te afecta va primero');

        // Solo avisa lo que te afecta: es la línea base para todo lo demás.
        expect(alerts.single.title, 'Aviso de vientos de nivel amarillo en tu zona');
        expect(alerts.single.level, AlertLevel.warning);

        // Cada aviso se baja una vez: la vuelta siguiente solo pide la lista.
        final xmlCalls = net.calls.where((u) => u.path.startsWith('/alert/') && u.path != '/alert/area').length;
        expect(xmlCalls, 3);
        clock = now.add(const Duration(minutes: 15));
        await m.sweep();
        await pumpEventQueue();
        expect(net.calls.where((u) => u.path.startsWith('/alert/') && u.path != '/alert/area').length, 3);
        expect(net.calls.where((u) => u.host.startsWith('firms')), hasLength(1), reason: 'el satélite, cada hora');
        expect(alerts, hasLength(1));

        // Sube a naranja: "Empeora".
        net.responses
          ..['kde/alert/area'] = ['yo2']
          ..['kde/alert/yo2'] = capWith(id: 'yo2', colour: 'naranja');
        clock = now.add(const Duration(minutes: 30));
        await m.sweep();
        await pumpEventQueue();
        // Detrás va el nivel de tu familia, que sale de este mismo aviso.
        final worse = alerts.lastWhere((a) => a.ruleId.startsWith('world:'));
        expect(worse.title, 'Empeora: Aviso de vientos de nivel amarillo en tu zona');
        expect(worse.level, AlertLevel.critical, reason: 'naranja donde estás = FLASH');
        expect(worse.authority, isTrue);
        expect(alerts.last.ruleId, 'family:3');
        expect(alerts.last.refs, contains(worse.refs.first), reason: 'el mostrador los junta en una entrega');
        await host.dispose();
      });

      test('la primera posición lanza una vuelta sin esperar a la patrulla; moverse poco, no', () async {
        regional();
        final m = OsintModule(
          fetcher: net,
          earlyWarning: false,
          store: store,
          gdeltGap: Duration.zero,
          retryWait: Duration.zero,
          moveDelay: const Duration(milliseconds: 20),
        );
        final host = ModuleHost(modules: [m], clock: () => clock);
        final snaps = <WorldSnapshot>[];
        host.bus.on<WorldSnapshot>().listen(snaps.add);
        await host.startAll();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(snaps, isNotEmpty, reason: 'la vuelta de arranque');
        expect(snaps.last.here, isNull);

        host.bus.publish(LocationFix(source: 't', at: now, point: toledo, accuracyM: 10));
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(snaps.last.here, toledo);
        expect(snaps.last.nearby.first.affectsYou, isTrue);

        final count = snaps.length;
        host.bus.publish(LocationFix(source: 't', at: now, point: const GeoPoint(39.87, -4.03), accuracyM: 10));
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(snaps, hasLength(count), reason: 'a 1 km no hace falta otra vuelta');

        // 60 km más allá sí: lo regional del sitio nuevo.
        host.bus.publish(LocationFix(source: 't', at: now, point: const GeoPoint(40.42, -3.70), accuracyM: 10));
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(snaps.length, greaterThan(count));
        expect(snaps.last.here, const GeoPoint(40.42, -3.70));
        await host.dispose();
      });

      test('recuerda dónde estabas: al reabrir sin GPS sigue mirando tu zona', () async {
        regional();
        final (host, m, _, _) = await boot();
        host.bus.publish(LocationFix(source: 't', at: now, point: toledo, accuracyM: 10));
        await pumpEventQueue();
        await m.sweep();
        await pumpEventQueue();
        await host.dispose();

        final (host2, m2, snaps2, _) = await boot();
        expect(snaps2.single.here, toledo, reason: 'la foto guardada');
        await m2.sweep();
        await pumpEventQueue();
        expect(snaps2.last.here, toledo);
        expect(snaps2.last.nearby.first.affectsYou, isTrue);
        await host2.dispose();
      });
    });

    group('avisos que llegan por la malla', () {
      const here = GeoPoint(40.0, -4.0);
      WorldItem storm({WorldLevel level = WorldLevel.high, String id = 'cap:es:tormenta-1'}) => WorldItem(
        id: id,
        feed: 'cap',
        hazard: WorldHazard.storm,
        level: level,
        title: 'Tormentas fuertes',
        detail: 'Granizo y rachas de 90 km/h.',
        place: 'Sierra de Guadarrama',
        point: const GeoPoint(40.1, -4.0), // ≈ 11 km
        at: now,
        via: 'Ana · 1 salto',
      );
      MeshWorldItem relayed(WorldItem i) =>
          MeshWorldItem(source: 'mesh', at: clock, item: i, fromNode: 'aaaaaaaa', fromName: 'Ana', hops: 1);

      test('sin cobertura: entra en la foto y avisa al momento, diciendo quién lo trajo', () async {
        net.offline = true;
        final (host, _, snaps, alerts) = await boot();
        host.bus.publish(LocationFix(source: 't', at: now, point: here, accuracyM: 10));
        host.bus.publish(relayed(storm()));
        await pumpEventQueue();

        final item = snaps.last.items.single;
        expect(item.via, 'Ana · 1 salto');
        expect(item.distanceKm, closeTo(11, 1));
        final a = alerts.single;
        expect(a.level, AlertLevel.critical); // naranja a menos de 50 km = FLASH
        expect(a.body, contains('Llegó por la malla: Ana · 1 salto'));

        // El mismo aviso otra vez (otro móvil lo reenvía): nada nuevo.
        host.bus.publish(relayed(storm()));
        await pumpEventQueue();
        expect(alerts, hasLength(1));
        await host.dispose();
      });

      test('se guarda, y con cobertura lo de la fuente propia manda', () async {
        final (host, m, snaps, _) = await boot();
        host.bus.publish(LocationFix(source: 't', at: now, point: here, accuracyM: 10));
        host.bus.publish(relayed(storm()));
        await pumpEventQueue();
        await m.sweep();
        await pumpEventQueue();
        expect(snaps.last.items.where((i) => i.relayed).single.id, 'cap:es:tormenta-1', reason: 'sigue tras la vuelta');
        await host.dispose();

        final (host2, _, snaps2, _) = await boot();
        expect(snaps2.single.items.where((i) => i.relayed), hasLength(1), reason: 'sobrevive a reabrir');
        await host2.dispose();

        expect(WorldCodec.decode(WorldCodec.encode(WorldMemory(items: [storm()])))!.items.single.via, 'Ana · 1 salto');
      });

      test('pasado un día sin noticias, desaparece', () async {
        net.offline = true;
        final (host, m, snaps, _) = await boot();
        host.bus.publish(relayed(storm()));
        await pumpEventQueue();
        expect(snaps.last.items, hasLength(1));
        clock = now.add(OsintModule.relayedKeep + const Duration(minutes: 1));
        host.bus.publish(relayed(storm(id: 'cap:es:otro')));
        await pumpEventQueue();
        expect(snaps.last.items.map((i) => i.id), ['cap:es:otro']);
        await host.dispose();
      });
    });
  });
}
