import 'dart:convert';
import 'dart:io';

import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/modules/osint/anomaly.dart';
import 'package:centinela/modules/osint/codec.dart';
import 'package:centinela/modules/osint/delta.dart';
import 'package:centinela/modules/osint/feeds.dart';
import 'package:centinela/modules/osint/fetcher.dart';
import 'package:centinela/modules/osint/osint_module.dart';
import 'package:centinela/modules/osint/sources.dart';
import 'package:centinela/modules/osint/store.dart';
import 'package:flutter_test/flutter_test.dart';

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

Map<String, Object?> meteo(List<Map<String, Object?>> ws) => {
  'warnings': [
    for (final w in ws)
      {
        'uuid': 'u',
        'alert': {
          'identifier': w['idf'] ?? 'x',
          'msgType': w['msg'] ?? 'Alert',
          'status': 'Actual',
          'sent': '2026-12-17T06:00:00+00:00',
          'info': [
            {'language': 'en-GB', 'event': 'Moderate rain warning'},
            {
              'language': 'es-ES',
              'event': w['event'] ?? 'Aviso de lluvias',
              'onset': w['onset'] ?? '2026-12-17T07:00:00+00:00',
              'expires': w['expires'] ?? '2026-12-18T00:00:00+00:00',
              'instruction': 'Evite zonas inundables.',
              'description': 'Acumulados de 60 mm.',
              'web': 'https://www.aemet.es',
              'parameter': [
                {'valueName': 'awareness_level', 'value': w['level'] ?? '3; orange; Severe'},
                {'valueName': 'awareness_type', 'value': w['type'] ?? '10; Rain'},
              ],
              'area': [
                {
                  'areaDesc': w['area'] ?? 'Litoral de Huelva',
                  'geocode': [
                    {'valueName': 'EMMA_ID', 'value': w['emma'] ?? 'ES087'},
                  ],
                },
              ],
            },
          ],
        },
      },
  ],
};

Map<String, Object?> volume(List<double> values) => {
  'query_details': {'title': 'x'},
  'timeline': [
    {
      'series': 'Volume Intensity',
      'data': [
        for (var i = 0; i < values.length; i++) {'date': '20261214T${(i % 24).toString().padLeft(2, '0')}0000Z', 'value': values[i]},
      ],
    },
  ],
};

/// Red falsa: responde según el servidor. Si no hay respuesta, falla.
class FakeFetcher implements JsonFetcher {
  final responses = <String, Object?>{};
  final calls = <Uri>[];
  bool offline = false;

  @override
  Future<Object?> get(Uri uri) async {
    calls.add(uri);
    if (offline) throw const FeedError('Sin conexión');
    final key = uri.host + (uri.queryParameters['mode'] ?? '');
    if (!responses.containsKey(key)) throw const FeedError('Error 500');
    return responses[key];
  }
}

WorldItem item(String id, WorldLevel level, {DateTime? at, double? km, GeoPoint? point, String feed = 'gdacs'}) =>
    WorldItem(
      id: id,
      feed: feed,
      hazard: WorldHazard.earthquake,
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
      expect(Feeds.parseGdacs({'features': [1, null, {}]}), isEmpty);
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
      expect(items.map((i) => i.level), [WorldLevel.elevated, WorldLevel.elevated, WorldLevel.critical, WorldLevel.high]);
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
      expect(items[1].title, 'Tormenta geomagnética G4 en los próximos días');
      expect(items[1].claim, Claim.forecast);
      expect(items[0].claim, Claim.fact);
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
    expect([i.id, i.level, i.change, i.distanceKm, i.point], ['a', WorldLevel.high, WorldChange.fresh, 12.5, const GeoPoint(1, 2)]);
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
    late MemoryIntelStore history;
    var clock = now;

    setUp(() {
      clock = now;
      net = FakeFetcher();
      store = MemoryWorldStore();
      history = MemoryIntelStore();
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

    Future<(ModuleHost, OsintModule, List<WorldSnapshot>, List<Alert>)> boot() async {
      final m = OsintModule(
        fetcher: net,
        store: store,
        history: history,
        gdeltGap: Duration.zero,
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
      await m.sweep(force: true);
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

    test('cada fuente va a su ritmo; en Ahorro, 4 veces menos; Actualizar las consulta todas', () async {
      final (host, m, _, _) = await boot();
      Set<String> asked() => net.calls.map((u) => u.host).toSet();
      await m.sweep();
      expect(net.calls, hasLength(6));

      net.calls.clear();
      clock = now.add(const Duration(minutes: 15));
      await m.sweep();
      expect(asked(), {'www.gdacs.org', 'earthquake.usgs.gov', 'api.gdeltproject.org'});

      net.calls.clear();
      clock = now.add(const Duration(minutes: 30));
      await m.sweep();
      expect(asked(), contains('services.swpc.noaa.gov'));
      expect(asked(), isNot(contains('eonet.gsfc.nasa.gov')), reason: 'EONET va cada hora');

      net.calls.clear();
      host.setEnergyMode(EnergyMode.saver);
      clock = now.add(const Duration(minutes: 45));
      await m.sweep();
      expect(net.calls, isEmpty, reason: 'en Ahorro, las de 15 min pasan a 1 h');

      await m.sweep(force: true);
      expect(net.calls, hasLength(6));
      await host.dispose();
    });

    test('con país y posición se activa la capa regional; el naranja del país no notifica, el rojo sí', () async {
      final (host, m, snaps, alerts) = await boot();
      host.bus
        ..publish(LocationFix(source: 't', at: now, point: const GeoPoint(37.18, -3.6), accuracyM: 10))
        ..publish(
          EmergencyInfo(
            source: 't',
            at: now,
            contact: const EmergencyContact(countryCode: 'es', country: 'España', number: '112', reaches: 'todo'),
          ),
        );
      await pumpEventQueue();
      net.responses['feeds.meteoalarm.org'] = meteo([
        {'level': '3; orange; Severe'},
      ]);
      net.responses['www.seismicportal.eu'] = null; // HTTP 204: ningún sismo cerca
      await m.sweep();
      expect(snaps.last.feeds.map((f) => f.id), ['meteoalarm', 'emsc', 'gdacs', 'usgs', 'eonet', 'swpc', 'gdelt']);
      expect(snaps.last.feeds.firstWhere((f) => f.id == 'emsc').ok, isTrue);
      expect(snaps.last.items.map((i) => i.id), contains('meteoalarm:es:ES087:10:2026-12-17'));
      expect(net.calls.firstWhere((u) => u.host == 'feeds.meteoalarm.org').path, endsWith('feeds-spain'));

      clock = now.add(const Duration(hours: 1));
      net.responses['feeds.meteoalarm.org'] = meteo([
        {'level': '3; orange; Severe'},
        {'level': '3; orange; Severe', 'emma': 'ES614', 'type': '1; Wind'},
        {'level': '4; red; Extreme', 'emma': 'ES700', 'type': '12; Flooding'},
      ]);
      await m.sweep();
      expect(alerts.map((a) => (a.ruleId, a.level)), [('world:meteoalarm:es:ES700:12:2026-12-17', AlertLevel.critical)]);
      expect(
        snaps.last.baselines.map((b) => b.indicatorId),
        containsAll(['meteoalarm.yellow.es', 'meteoalarm.severe.es', 'emsc.quakes_near_72h', 'usgs.quakes_m45_24h']),
      );
      expect(snaps.last.baselines.map((b) => b.indicatorId), isNot(contains('gdelt.conflict_pulse')));
      expect(snaps.last.baselines.every((b) => !b.ready), isTrue, reason: 'aún aprendiendo');
      await host.dispose();
    });

    test('un indicador fuera de lo normal sale como indicio, sin notificar', () async {
      // Cinco días de historia: un terremoto M4,5+ en 24 h, medido cada hora.
      await history.addPoints([
        for (var h = 120; h > 6; h--)
          IndicatorPoint(
            indicatorId: UsgsSource.quakes.id,
            at: now.subtract(Duration(hours: h)),
            value: 1,
            sourceId: 'usgs',
            collectedAt: now,
          ),
      ]);
      final (host, m, snaps, alerts) = await boot();
      await m.sweep(); // línea base
      expect(snaps.last.items.where((i) => i.hazard == WorldHazard.signal), isEmpty);

      clock = now.add(const Duration(minutes: 15));
      net.responses['earthquake.usgs.gov'] = usgs([
        for (var i = 0; i < 6; i++) {'id': 'q$i', 'mag': 4.6, 'lat': -30.0 + i * 5, 'lon': -71.0},
      ]);
      await m.sweep();
      final signal = snaps.last.items.firstWhere((i) => i.id == 'signal:usgs.quakes_m45_24h');
      expect([signal.claim, signal.change, signal.level], [Claim.signal, WorldChange.fresh, WorldLevel.high]);
      expect(alerts, isEmpty, reason: 'un indicio alto no notifica');
      final b = snaps.last.baselines.firstWhere((b) => b.indicatorId == UsgsSource.quakes.id);
      expect([b.ready, b.median, b.latest], [true, 1, 6]);
      expect(b.score, closeTo(10, 1e-9), reason: '(6 − 1) / 0,5');
      await host.dispose();
    });

    test('guarda la historia: cada suceso al aparecer o cambiar de nivel, y los indicadores', () async {
      final (host, m, _, _) = await boot();
      await m.sweep();
      expect(history.itemLog.map((i) => i.id), ['gdacs:EQ:1', 'usgs:far']);
      expect(history.itemLog.first.collectedAt, now);

      clock = now.add(const Duration(minutes: 15));
      net.responses['www.gdacs.org'] = gdacs([
        {'id': 1, 'level': 'Red'},
      ]);
      await m.sweep();
      expect(history.itemLog, hasLength(3), reason: 'usgs:far no ha cambiado: no se repite');
      expect((history.itemLog.last.id, history.itemLog.last.level), ('gdacs:EQ:1', WorldLevel.critical));

      expect((await history.points(UsgsSource.quakes.id)).map((p) => p.value), [1, 1]);
      expect((await history.points(GdacsSource.alerts.id)).map((p) => p.value), [1, 1]);
      expect((await history.points(GdeltSource.pulse.id)).map((p) => p.value), [1, 1]);
      expect((await history.points(SwpcSource.geomagnetic.id)).single.value, 0);
      await host.dispose();
    });

    test('Borrar historial vacía la historia y vuelve a una línea base sin avisos', () async {
      final (host, m, snaps, alerts) = await boot();
      final cleared = <WorldHistoryCleared>[];
      host.bus.on<WorldHistoryCleared>().listen(cleared.add);
      await m.sweep();
      history.itemLog.add(item('viejo', WorldLevel.low));

      host.bus.publish(WorldClearHistory(source: 'ui', at: now));
      await pumpEventQueue();
      await pumpEventQueue();
      expect(cleared, hasLength(1));
      expect(history.itemLog.map((i) => i.id), ['gdacs:EQ:1', 'usgs:far'], reason: 'solo la nueva línea base');
      expect(alerts, isEmpty);
      expect(snaps.last.items.every((i) => i.change == WorldChange.none), isTrue);
      expect(WorldCodec.decode(store.data)!.seen.keys, unorderedEquals(['gdacs:EQ:1', 'usgs:far']));
      await host.dispose();
    });
  });

  group('registro de fuentes', () {
    test('siete fuentes (regionales primero) con capa, licencia, atribución, ritmo e indicadores únicos', () {
      final s = defaultSources();
      expect(s.map((x) => x.info.id), ['meteoalarm', 'emsc', 'gdacs', 'usgs', 'eonet', 'swpc', 'gdelt']);
      expect(s.every((x) => x.info.attribution.isNotEmpty && x.info.license.isNotEmpty), isTrue);
      expect(s.firstWhere((x) => x.info.id == 'gdelt').info.layer, IntelLayer.geopolitics);
      expect(s.firstWhere((x) => x.info.id == 'eonet').info.every, const Duration(hours: 1));
      final ids = [for (final x in s) ...x.indicators.map((i) => i.id)];
      expect(ids.toSet(), hasLength(ids.length));
      expect(ids.every((i) => s.any((x) => i.startsWith('${x.info.id}.'))), isTrue, reason: 'id = fuente.medida');
    });

    test('GDELT a medias: avisa y conserva lo que falta; sin nada, falla', () async {
      final half = FakeFetcher()..responses['api.gdeltproject.orgArtList'] = headlines;
      final r = await GdeltSource(gap: Duration.zero).fetch(half, SourceContext(now: now));
      expect(r.headlines, hasLength(2));
      expect(r.hasPulse, isFalse);
      expect(r.keepPreviousItems, isTrue);
      expect(r.warning, 'Error 500');

      final spike = FakeFetcher()
        ..responses['api.gdeltproject.orgTimelineVol'] = volume([
          ...List<double>.filled(279, 1.0),
          ...List<double>.filled(9, 3.0),
        ]);
      final r2 = await GdeltSource(gap: Duration.zero).fetch(spike, SourceContext(now: now));
      expect(r2.headlines, isNull);
      final pulseItem = r2.items.single;
      expect([pulseItem.claim, pulseItem.layer, pulseItem.verification], [
        Claim.signal,
        IntelLayer.geopolitics,
        Verification.provisional,
      ]);
      expect(r2.points.single.value, closeTo(3, 1e-9));
      expect(OsintModule.alertTitle(pulseItem.copyWith(change: WorldChange.fresh)), startsWith('Indicio: Pico'));

      await expectLater(GdeltSource(gap: Duration.zero).fetch(FakeFetcher(), SourceContext(now: now)), throwsA(isA<FeedError>()));
    });

    test('NOAA: la escala se lee del JSON y la previsión se avisa como previsión', () async {
      final net = FakeFetcher()..responses['services.swpc.noaa.gov'] = swpc(g: '2', gForecast: '4');
      final r = await SwpcSource().fetch(net, SourceContext(now: now));
      expect(r.points.single.value, 2);
      final forecast = r.items.firstWhere((i) => i.id == 'swpc:Gf');
      expect(forecast.collectedAt, now);
      expect(
        OsintModule.alertTitle(forecast.copyWith(change: WorldChange.fresh)),
        'Previsión: Tormenta geomagnética G4 en los próximos días',
      );
    });
  });

  test('un suceso guarda capa, verificación, tipo y fecha de recogida; se leen memorias viejas', () {
    final i = WorldItem(
      id: 'gdelt:pulse',
      feed: 'gdelt',
      hazard: WorldHazard.unrest,
      level: WorldLevel.high,
      title: 't',
      at: now,
      layer: IntelLayer.geopolitics,
      verification: Verification.provisional,
      claim: Claim.signal,
      collectedAt: now,
    );
    final back = WorldCodec.itemFromJson(jsonDecode(jsonEncode(WorldCodec.itemToJson(i))) as Map<String, dynamic>);
    expect([back.layer, back.verification, back.claim, back.collectedAt], [
      IntelLayer.geopolitics,
      Verification.provisional,
      Claim.signal,
      now,
    ]);
    final old = WorldCodec.itemFromJson({'id': 'usgs:x', 'feed': 'usgs', 'hz': 'earthquake', 'lv': 1, 'ti': 't', 'at': 0, 'ch': 0});
    expect([old.layer, old.verification, old.claim, old.collectedAt], [
      IntelLayer.environment,
      Verification.confirmed,
      Claim.fact,
      null,
    ]);
  });

  group('capa regional', () {
    test('MeteoAlarm: naranja y rojo como sucesos, amarillos contados, versiones unidas', () {
      final r = Feeds.parseMeteoalarm(
        meteo([
          {'level': '3; orange; Severe'},
          {'level': '4; red; Extreme', 'idf': 'v2'}, // nueva versión, más grave, del mismo aviso
          {
            'level': '3; orange; Severe',
            'type': '5; high-temperature',
            'emma': 'ES614',
            'area': 'Vega del Guadalquivir',
            'onset': '2026-12-18T10:00:00+00:00',
          },
          {'level': '2; yellow; Moderate', 'emma': 'ES150'},
          {'level': '2; yellow; Moderate', 'emma': 'ES150', 'idf': 'dup'},
          {'level': '2; yellow; Moderate', 'emma': 'ES151'},
          {'level': '3; orange; Severe', 'emma': 'ES999', 'expires': '2026-12-17T01:00:00+00:00'},
          {'level': '4; red; Extreme', 'emma': 'ES998', 'msg': 'Cancel'},
        ]),
        'ES',
        now,
      );
      expect(r.yellow, 2);
      expect(r.items.map((i) => i.id), ['meteoalarm:es:ES087:10:2026-12-17', 'meteoalarm:es:ES614:5:2026-12-18']);
      final rain = r.items.first;
      expect([rain.level, rain.hazard, rain.layer, rain.claim], [
        WorldLevel.critical,
        WorldHazard.flood,
        IntelLayer.local,
        Claim.fact,
      ]);
      expect(rain.title, 'Aviso rojo · Aviso de lluvias');
      expect(rain.place, 'Litoral de Huelva');
      expect(rain.detail, 'Evite zonas inundables. Acumulados de 60 mm.');
      expect(rain.point, isNull);
      final heat = r.items.last;
      expect([heat.hazard, heat.claim, heat.level], [WorldHazard.heat, Claim.forecast, WorldLevel.high]);
      expect(Feeds.meteoalarmUri('ES').toString(), 'https://feeds.meteoalarm.org/api/v1/warnings/feeds-spain');
      expect(Feeds.meteoalarmUri('us'), isNull);
      expect(Feeds.parseMeteoalarm(null, 'es', now).items, isEmpty);
    });

    test('EMSC: sismos cercanos, campos con o sin mayúscula; un M4 cercano sube a medio', () {
      final json = {
        'type': 'FeatureCollection',
        'features': [
          {
            'type': 'Feature',
            'properties': {
              'unid': '20261217_0000001',
              'time': '2026-12-17T07:30:00.0Z',
              'lat': 37.2,
              'lon': -3.6,
              'depth': 10.0,
              'mag': 4.1,
              'magtype': 'ml',
              'flynn_region': 'SOUTHERN SPAIN',
              'auth': 'IGN',
            },
          },
          {
            'type': 'Feature',
            'properties': {
              'Source_id': '2',
              'Time': '2026-12-17T06:00:00Z',
              'Lat': 36.0,
              'Lon': -10.0,
              'Mag': 5.2,
              'Flynn_region': 'AZORES-CAPE ST. VINCENT RIDGE',
            },
          },
          {
            'type': 'Feature',
            'properties': {'unid': '3', 'time': '2026-12-17T05:00:00Z', 'lat': 40.0, 'lon': 0.0, 'mag': 3.0},
          },
        ],
      };
      const here = GeoPoint(37.18, -3.6); // Granada
      final items = Feeds.parseEmsc(json, here);
      expect(items.map((i) => i.id), ['emsc:20261217_0000001', 'emsc:2', 'emsc:3']);
      expect(items[0].level, WorldLevel.elevated, reason: 'M4,1 a 2 km');
      expect(items[0].place, 'Southern Spain');
      expect(items[0].at, DateTime.utc(2026, 12, 17, 7, 30));
      expect([items[0].verification, items[0].layer], [Verification.provisional, IntelLayer.local]);
      expect(items[1].level, WorldLevel.elevated);
      expect(items[1].place, 'Azores-cape St. Vincent Ridge');
      expect(items[2].level, WorldLevel.low);
      expect(Feeds.parseEmsc(null, here), isEmpty, reason: 'HTTP 204: ningún sismo');
      final uri = Feeds.emscUri(here, now);
      expect(uri.queryParameters, containsPair('latitude', '37.180'));
      expect(uri.queryParameters, containsPair('maxradius', '6.0'));
      expect(uri.queryParameters, containsPair('starttime', '2026-12-14T08:00:00'));
    });

    test('las fuentes regionales solo preguntan si saben dónde estás', () {
      final m = MeteoAlarmSource();
      final e = EmscSource();
      expect(m.appliesTo(SourceContext(now: now)), isFalse);
      expect(m.appliesTo(SourceContext(now: now, countryCode: 'es')), isTrue);
      expect(m.appliesTo(SourceContext(now: now, countryCode: 'us')), isFalse);
      expect(e.appliesTo(SourceContext(now: now)), isFalse);
      expect(e.appliesTo(SourceContext(now: now, here: const GeoPoint(40, -3))), isTrue);
      final ind = m.describe('meteoalarm.yellow.es')!;
      expect([ind.region, ind.minChange, ind.layer], ['es', 3, IntelLayer.local]);
      expect(m.describe('usgs.quakes_m45_24h'), isNull);
    });

    test('prioridad: indicios casi nunca notifican; un naranja del país sin zona, tampoco', () {
      WorldItem fresh(WorldItem i) => i.copyWith(change: WorldChange.fresh);
      WorldItem sig(WorldLevel l) =>
          WorldItem(id: 's', feed: 'centinela', hazard: WorldHazard.signal, level: l, title: 's', at: now, claim: Claim.signal);
      expect(WorldTier.of(fresh(sig(WorldLevel.critical))), WorldTier.priority);
      expect(WorldTier.of(fresh(sig(WorldLevel.high))), WorldTier.routine);
      WorldItem warn(WorldLevel l) => WorldItem(
        id: 'w',
        feed: 'meteoalarm',
        hazard: WorldHazard.storm,
        level: l,
        title: 'w',
        at: now,
        layer: IntelLayer.local,
      );
      expect(WorldTier.of(fresh(warn(WorldLevel.high))), WorldTier.routine);
      expect(WorldTier.of(fresh(warn(WorldLevel.critical))), WorldTier.flash);
    });
  });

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
      // 60 medidas cada 2 h (5 días) entre 8 y 12.
      final values = [for (var i = 0; i < 60; i++) 8.0 + (i % 5)];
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

    test('varias señales en la misma capa forman una hipótesis', () {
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
      final three = Anomaly.convergence([for (final id in ['x', 'y', 'z']) sig(id, WorldLevel.low, IntelLayer.local)], now);
      expect(three.single.level, WorldLevel.elevated);
      expect(Anomaly.fmt(14), '14');
      expect(Anomaly.fmt(2.26), '2,3');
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

      await s.addItems([
        item('a', WorldLevel.high).copyWith(collectedAt: nov),
        item('b', WorldLevel.low).copyWith(collectedAt: dec),
      ]);
      await s.addPoints([p('q', dec, 3), p('q', nov, 5), p('otro', dec, 9)]);

      expect((await s.items()).map((i) => i.id), ['a', 'b']);
      expect((await s.items(since: DateTime.utc(2026, 12))).map((i) => i.id), ['b']);
      expect((await s.points('q')).map((x) => x.value), [5, 3]);
      expect(dir.listSync().map((f) => f.uri.pathSegments.last).toSet(), {
        'items-2026-11.jsonl',
        'items-2026-12.jsonl',
        'points-2026-11.jsonl',
        'points-2026-12.jsonl',
      });

      // El móvil se apagó a mitad de una línea: el resto se sigue leyendo.
      File('${dir.path}/points-2026-12.jsonl').writeAsStringSync('{"id":"q","a', mode: FileMode.append);
      expect((await s.points('q')).map((x) => x.value), [5, 3]);

      await s.prune(DateTime.utc(2026, 12, 5));
      expect((await s.items()).map((i) => i.id), ['b']);
      expect((await s.points('q')).map((x) => x.value), [3]);

      await s.clear();
      expect(await dir.exists(), isFalse);
      expect(await s.items(), isEmpty);
      await s.addItems([item('c', WorldLevel.low).copyWith(collectedAt: dec)]);
      expect((await s.items()).single.id, 'c', reason: 'tras borrar se puede seguir guardando');
    });
  });
}
