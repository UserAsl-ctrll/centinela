import 'dart:convert';

import 'package:centinela/app/screens/cbrn_screen.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/cbrn.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/protect.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/core/watch.dart';
import 'package:centinela/modules/watch/cbrn/cbrn_part.dart';
import 'package:centinela/modules/watch/cbrn/costly.dart';
import 'package:centinela/modules/watch/cbrn/notices.dart';
import 'package:centinela/modules/watch/cbrn/radiation.dart';
import 'package:centinela/modules/watch/cbrn/sources.dart';
import 'package:centinela/modules/watch/cbrn/travel.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:centinela/modules/watch/part.dart';
import 'package:centinela/modules/watch/store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Los recortes marcados «real» salen de las respuestas del 23 de diciembre
/// de 2026 (ver docs/FUENTES_NRBQ.md). Las series de subidas son simuladas:
/// no hay una emergencia real de la que recortar.
final now = DateTime.utc(2026, 12, 23, 7, 30);

CollectContext ctx(WatchNet net, WatchStore store, [DateTime? t]) =>
    CollectContext(net: net, now: t ?? now, store: store, home: 'BE');

// Real: Telerad.
const telerad = '''
{"features":[
{"attributes":{"Id":341,"Name":"IMA/C01","Location":"Treignes","Lat":50.09105,"Lon":4.68354,"Unite":"microSv/h","Station_Value":0.1,"Date_Time":"2026-12-23 07:00:00 UTC","StationType":"L"}},
{"attributes":{"Id":435,"Name":"IMA/D05","Location":"Kieldrecht","Lat":51.28896,"Lon":4.1703,"Unite":"microSv/h","Station_Value":0.08,"Date_Time":"2026-12-23 07:00:00 UTC","StationType":"L"}},
{"attributes":{"Id":593,"Name":"EMW/T01","Location":"Tihange","Lat":50.536275,"Lon":5.269555,"Unite":"cps","Station_Value":29.09,"Date_Time":"2026-12-23 07:00:00 UTC","StationType":"W"}},
{"attributes":{"Id":344,"Name":"IMA/C04","Location":"Agimont","Lat":50.1637709999999,"Lon":4.80746,"Unite":"NULL","Station_Value":null,"Date_Time":"","StationType":"L"}},
{"attributes":{"Id":446,"Name":"IMA/D16","Location":"Antwerpen-Watergang","Lat":51.2776789999999,"Lon":4.360588,"Unite":"microSv/h","Station_Value":0.08,"Date_Time":"2018-06-15 08:00:00 UTC","StationType":"L"}}
]}''';

// Real: BfS.
const bfs = '''
{"type":"FeatureCollection","features":[
{"type":"Feature","geometry":{"type":"Point","coordinates":[6.02,50.8]},"properties":{"kenn":"053130003","name":"Aachen-Laurensberg","site_status":1,"site_status_text":"in Betrieb","end_measure":"2026-12-23T06:00:00Z","value":0.095,"value_cosmic":0.045,"value_terrestrial":0.05,"unit":"µSv/h","validated":1}},
{"type":"Feature","geometry":{"type":"Point","coordinates":[6.58,50.97]},"properties":{"kenn":"053620082","name":"Bergheim-Glesch","site_status":2,"site_status_text":"defekt","end_measure":null,"value":null,"value_cosmic":null,"value_terrestrial":null,"unit":"µSv/h","validated":null}}
]}''';

// Real (dos estaciones de 244): STUK, Finlandia.
const stuk = '''
<wfs:FeatureCollection xmlns:wfs="http://www.opengis.net/wfs/2.0" xmlns:target="t" xmlns:gml="g" xmlns:gmlcov="c">
<target:Location gml:id="obsloc-fmisid-103170-pos"><gml:identifier>103170</gml:identifier>
<gml:name codeSpace="http://xml.fmi.fi/namespace/locationcode/name">Helsinki Vuosaaren Satama</gml:name>
<gml:name codeSpace="http://xml.fmi.fi/namespace/locationcode/geoid">-103170</gml:name></target:Location>
<target:Location gml:id="obsloc-fmisid-103171-pos"><gml:identifier>103171</gml:identifier>
<gml:name codeSpace="http://xml.fmi.fi/namespace/locationcode/name">Helsinki Suomenlinna</gml:name></target:Location>
<gmlcov:positions>
                60.22290 25.17880  1798006800
                60.14640 24.99030  1798006800
</gmlcov:positions>
<gml:doubleOrNilReasonTupleList>
                0.114 0.007 
                0.175 0.013 
</gml:doubleOrNilReasonTupleList></wfs:FeatureCollection>''';

/// Estaciones reales alrededor de Tihange, con lecturas simuladas.
const sites = [
  ('545', 'Amay', 50.539133, 5.292203),
  ('504', 'Tihange', 50.534455, 5.267382),
  ('532', 'Antheit', 50.54437, 5.25743),
  ('553', 'Bassenge', 50.764139, 5.614806),
  ('354', 'Braine-le-Comte', 50.60413, 4.14651),
  ('260', 'Westerlo', 51.08094, 4.90832),
];

RadReading reading(int i, int nsv, DateTime at) =>
    RadReading(id: 'be:${sites[i].$1}', name: sites[i].$2, lat: sites[i].$3, lon: sites[i].$4, nsv: nsv, at: at, country: 'BE');

/// Tres días de lecturas normales (80 nSv/h, ± 3) cada hora hasta [until].
WatchStore calm(DateTime until) {
  final s = WatchStore();
  final mem = RadMemory();
  for (var h = 72; h >= 1; h--) {
    final t = until.subtract(Duration(hours: h));
    mem.update([for (var i = 0; i < sites.length; i++) reading(i, 80 + (h + i) % 4, t)], t);
  }
  s.setPart(RadMemory.partKey('be'), mem.json);
  return s;
}

/// Una vuelta con estas lecturas (las demás, normales).
void feed(WatchStore s, DateTime t, Map<int, int> high) {
  final mem = RadMemory.of(s, 'be')
    ..update([for (var i = 0; i < sites.length; i++) reading(i, high[i] ?? 81, t)], t, locked: RadiationCollector.lockedIn(s));
  s.setPart(RadMemory.partKey('be'), mem.json);
}

class Bench {
  Bench(this.store, {CbrnPart? part, GeoPoint? here}) : part = part ?? CbrnPart() {
    // El tablero primero: escucha el bus desde que nace.
    board = Blackboard(bus);
    if (here != null) bus.publish(LocationFix(source: 't', at: now, point: here, accuracyM: 50));
  }
  final WatchStore store;
  final CbrnPart part;
  final bus = EventBus();
  late final Blackboard board;
  final events = <AppEvent>[];

  Future<CbrnBoard> run(DateTime t) async {
    events.clear();
    await Future<void>.delayed(Duration.zero);
    await part.analyze(
      WatchRun(now: t, store: store, home: 'BE', board: board, publish: events.add, alert: (_) => fail('esta parte no avisa sola')),
    );
    return events.whereType<CbrnBoard>().single;
  }

  List<StrategicSignal> get signals => events.whereType<StrategicSignal>().toList();
}

void rain(WatchStore s, DateTime t, double mm) {
  final want = s.part(RainCollector.wantKey) as Map;
  s.setPart(RainCollector.gotKey, {for (final k in want.keys) '$k': {'mm': mm, 'at': t.toIso8601String()}});
}

void main() {
  group('lectura de las redes', () {
    test('Telerad: solo aire, en nSv/h; sin valor no es cero', () {
      final r = RadParse.parseTelerad(telerad);
      expect(r.map((x) => x.name), ['Treignes', 'Kieldrecht', 'Antwerpen-Watergang']);
      expect(r.first.nsv, 100);
      expect(r.first.at, DateTime.utc(2026, 12, 23, 7));
    });

    test('BfS: la estación averiada no cuenta', () {
      final r = RadParse.parseBfs(bfs);
      expect(r.single.name, 'Aachen-Laurensberg');
      expect(r.single.nsv, 95);
      expect(r.single.lat, 50.8);
    });

    test('STUK: posiciones, valores y nombres en el mismo orden', () {
      final r = RadParse.parseStuk(stuk);
      expect(r.map((x) => (x.name, x.nsv)), [('Helsinki Vuosaaren Satama', 114), ('Helsinki Suomenlinna', 175)]);
      expect(r.first.at, DateTime.utc(2026, 12, 23, 6, 20));
      expect(now.difference(r.first.at) < RadRules.maxAge, isTrue);
    });

    test('respuesta sin lecturas recientes es un fallo, no calma', () async {
      final c = RadiationCollector(RadParse.telerad);
      final old = telerad.replaceAll('2026-12-23 07', '2026-12-20 07');
      final net = FakeWatchNet({'https://services2.arcgis.com': old});
      expect(() => c.collect(ctx(net, WatchStore())), throwsA(isA<WatchNetError>()));
      expect(() => c.collect(ctx(FakeWatchNet({'https://services2.arcgis.com': '<html>'}), WatchStore())), throwsA(isA<WatchNetError>()));
    });
  });

  group('detector de radiación', () {
    final t1 = now.subtract(const Duration(hours: 1));

    test('normal: todas en lo suyo', () async {
      final s = calm(t1);
      feed(s, t1, {});
      feed(s, now, {});
      final b = await Bench(s).run(now);
      expect(b.radiation, RadiationState.normal);
      expect(b.nearby.first.usual, inInclusiveRange(80, 83));
      expect(b.learning, isFalse);
    });

    test('una subida natural de lluvia como la real de Aquisgrán (de 102 a 117 nSv/h) ni se nota', () {
      final samples = [102, 103, 104, 102, 103, 105, 103, 102];
      expect(117 < RadRules.limit(RadRules.usual(samples), samples), isTrue);
    });

    test('una estación sola muy alta no es alarma', () async {
      final s = calm(t1);
      final bench = Bench(s);
      feed(s, t1, {0: 900});
      await bench.run(t1);
      feed(s, now, {0: 900});
      final b = await bench.run(now);
      expect(b.radiation, RadiationState.normal);
      expect(b.clusters, isEmpty);
      expect(b.note, contains('sin confirmar'));
      expect(bench.signals, isEmpty);
    });

    test('varias vecinas, pero una sola lectura: aún no', () async {
      final s = calm(now);
      final bench = Bench(s);
      feed(s, now, {0: 200, 1: 210, 2: 190, 3: 205});
      await bench.run(now);
      expect((s.part(RainCollector.wantKey) as Map), isEmpty);
      expect(bench.signals, isEmpty);
    });

    test('varias vecinas con lluvia no son alarma, y se dice por qué', () async {
      final s = calm(t1);
      final bench = Bench(s);
      feed(s, t1, {0: 150, 1: 155, 2: 148, 3: 150});
      feed(s, now, {0: 160, 1: 150, 2: 150, 3: 149});
      var b = await bench.run(now);
      expect(b.radiation, RadiationState.normal);
      expect(b.note, contains('no sabemos si es por la lluvia'));
      rain(s, now, 3.2);
      b = await bench.run(now);
      expect(b.radiation, RadiationState.normal);
      expect(b.note, contains('lluvia'));
      expect(bench.signals, isEmpty);
    });

    test('varias vecinas persistentes y sin lluvia: señal; al bajar, resuelta', () async {
      final s = calm(t1);
      final bench = Bench(s);
      feed(s, t1, {0: 200, 1: 210, 2: 190, 3: 205});
      feed(s, now, {0: 220, 1: 215, 2: 195, 3: 240});
      await bench.run(now);
      expect(bench.signals, isEmpty);
      rain(s, now, 0);
      final b = await bench.run(now);
      expect(b.radiation, RadiationState.elevated);
      expect(b.clusters.single.stations, 4);
      expect(b.clusters.single.maxNsv, 240);
      final sig = bench.signals.single;
      expect(sig.domain, SituationDomain.cbrn);
      expect(sig.evidence.kind, EvidenceKind.measurement);
      expect(sig.evidence.title, contains('Causa desconocida'));
      expect(sig.places, {'BE'});
      expect(sig.resolved, isFalse);
      // Sin cambios no se repite, y que empiece a llover no lo borra.
      rain(s, now, 5);
      expect((await bench.run(now)).radiation, RadiationState.elevated);
      expect(bench.signals, isEmpty);

      // Tras reiniciar la app sigue siendo el mismo grupo, y al bajar se cierra.
      final later = now.add(const Duration(hours: 1));
      final again = Bench(WatchStore.decode(s.encode()));
      feed(again.store, later, {});
      final c = await again.run(later);
      expect(c.radiation, RadiationState.normal);
      expect(again.signals.single.id, sig.id);
      expect(again.signals.single.resolved, isTrue);
    });

    test('un grupo confirmado que deja de responder no se da por acabado', () async {
      final s = calm(t1);
      final bench = Bench(s);
      feed(s, t1, {0: 200, 1: 210, 2: 190});
      feed(s, now, {0: 220, 1: 215, 2: 195});
      await bench.run(now);
      rain(s, now, 0);
      await bench.run(now);
      final b = await bench.run(now.add(const Duration(hours: 9)));
      expect(b.clusters, hasLength(1));
      expect(b.radiation, RadiationState.elevated);
      expect(bench.signals, isEmpty);
    });

    test('muy por encima de lo que explica una tormenta: cuenta aunque llueva', () {
      final t = calm(t1);
      feed(t, t1, {0: 900, 1: 950, 2: 800});
      feed(t, now, {0: 900, 1: 950, 2: 800});
      final g = RadRules.groups(RadMemory.of(t, 'be').tracks('Telerad'), now).single;
      expect(RadRules.judge(g, mm: 6), RadVerdict.confirmed);
    });

    test('toda la red a la vez es sospecha de fallo, no señal', () {
      RadTrack track(int i) => RadTrack(
        id: 'x$i',
        network: 'BfS',
        name: 'E$i',
        country: 'DE',
        point: GeoPoint(50 + i * 0.1, 7),
        recent: [(at: t1, nsv: 300), (at: now, nsv: 300)],
        samples: List.filled(10, 100),
      );
      final all = [for (var i = 0; i < 25; i++) track(i)];
      final sus = RadRules.suspicious(all, now);
      expect(sus, {'BfS'});
      expect(RadRules.judge(RadRules.groups(all, now).single, mm: 0, suspicious: sus), RadVerdict.networkWide);
    });

    test('fuente caída: «sin datos», nunca «normal»', () async {
      final empty = await Bench(WatchStore()).run(now);
      expect(empty.radiation, RadiationState.noData);
      expect(empty.nearby, isEmpty);

      final s = calm(now);
      s.health['cbrn-telerad'] = SourceHealth(sourceId: 'cbrn-telerad', lastTry: now, failures: 3, lastError: 'Error 500');
      final b = await Bench(s).run(now.add(const Duration(hours: 6)));
      expect(b.radiation, RadiationState.noData);
      expect(b.note, contains('No hay lecturas'));
      expect(b.silent, ['Telerad (FANC, Bélgica)']);
    });

    test('sin la red belga, Bélgica queda «sin datos», aunque queden lecturas guardadas', () async {
      final s = calm(now);
      feed(s, now, {});
      expect((await Bench(s, part: CbrnPart(telerad: false)).run(now)).radiation, RadiationState.noData);
    });

    test('con estaciones vivas pero lejos no se habla de tu zona', () async {
      final s = calm(now);
      feed(s, now, {});
      final b = await Bench(s, here: const GeoPoint(49.6, 6.13)).run(now); // Luxemburgo
      expect(b.radiation, RadiationState.noData);
    });

    test('la lluvia que no se sabe es null, no cero', () {
      // Real: Open-Meteo.
      expect(
        RainCollector.parse({
          'hourly': {
            'time': ['2026-12-23T01:00', '2026-12-23T02:00', '2026-12-23T03:00', '2026-12-23T04:00', '2026-12-23T05:00'],
            'precipitation': [0.50, 0.00, 0.00, 0.00, 0.00],
          },
        }),
        0.5,
      );
      expect(RainCollector.parse({'hourly': {'precipitation': [0.1, null, 0, 0]}}), isNull);
      expect(RainCollector.parse(null), isNull);
    });

    test('sin candidatos no se pide la lluvia', () async {
      final net = FakeWatchNet();
      await RainCollector().collect(ctx(net, WatchStore()));
      expect(net.requested, isEmpty);
    });
  });

  group('avisos oficiales', () {
    test('OIEA: fecha propia, solo lo que trata de seguridad nuclear, y como declaración', () async {
      // Real.
      const rss = '''<?xml version="1.0" encoding="utf-8"?><rss version="2.0"><channel><title>IAEA Top News</title>
<item><title>Sudan Restores Cancer Treatment with IAEA Support</title><link>http://www.iaea.org/newscenter/pressreleases/sudan-restores-cancer-treatment-with-iaea-support</link><description><![CDATA[]]></description><pubDate>
26-12-20  09:00
</pubDate></item>
<item><title>Update 380 – IAEA Director General Statement on Situation in Ukraine</title><link>http://www.iaea.org/newscenter/pressreleases/update-380-iaea-director-general-statement-on-situation-in-ukraine</link><description><![CDATA[]]></description><pubDate>
26-12-18  10:57
</pubDate></item></channel></rss>''';
      final part = CbrnPart();
      final c = part.collectors.firstWhere((x) => x.id == 'cbrn-iaea');
      final s = WatchStore();
      final t = DateTime.utc(2026, 12, 19);
      s.add(await c.collect(ctx(FakeWatchNet({'https://www.iaea.org': rss}), s, t)));
      final o = s.observations(tag: CbrnTag.notice).single;
      expect(o.at, DateTime.utc(2026, 12, 18, 10, 57));
      expect(o.countries, {'UA'});
      final bench = Bench(s, part: part);
      final b = await bench.run(t);
      expect(b.notices.single.warning, isFalse);
      expect(bench.signals.single.evidence.kind, EvidenceKind.words);
    });

    test('NL-Alert: pruebas fuera, humo dentro, y el fin cierra el aviso', () async {
      // Mensajes reales (recortados); la zona del humo se ha movido junto a la frontera.
      final j = {
        'data': [
          {
            'id': 'b2',
            'message': 'De situatie met de brand is weer veilig in Haambergweg Beringe. Is er geen rook meer? *** Safe again',
            'start_at': '2026-11-19T17:49:19Z',
            'stop_at': '2026-11-19T18:49:19Z',
            'area': ['51.33,5.95 51.34,5.96 51.33,5.97'],
          },
          {
            'id': 'b1',
            'message': 'Brand met rook in Haambergweg Beringe. Blijf uit de rook. *** Fire',
            'start_at': '2026-11-19T16:33:04Z',
            'stop_at': '2026-11-19T18:46:59Z',
            'area': ['51.33,5.95 51.34,5.96 51.33,5.97'],
          },
          {
            'id': 'b0',
            'message': 'Dit bericht is een test. Je hoeft niets te doen.',
            'start_at': '2026-11-19T11:00:02Z',
            'stop_at': '2026-11-19T11:30:02Z',
            'area': <String>[],
          },
        ],
      };
      final during = DateTime.utc(2026, 11, 19, 17);
      final list = NlAlertCollector.parse(j, during);
      expect(list.map((o) => o.id), ['cbrn:nl:b2', 'cbrn:nl:b1']);
      final fire = list.last;
      expect(fire.title, 'Brand met rook in Haambergweg Beringe.');
      expect(fire.tags, containsAll([CbrnTag.warning, CbrnTag.kind(CbrnKind.smoke)]));

      final s = WatchStore()..add([fire]);
      final bench = Bench(s, here: const GeoPoint(51.2, 5.7));
      final b = await bench.run(during);
      expect(b.notices.single.km, lessThan(30));
      expect(bench.signals.single.evidence.kind, EvidenceKind.official);

      // Lejos es una noticia, no una orden para ti.
      final far = Bench(WatchStore()..add([fire]), here: const GeoPoint(50.6, 3.4));
      await far.run(during);
      expect(far.signals.single.evidence.kind, EvidenceKind.words);

      s.add([list.first]);
      final after = await bench.run(DateTime.utc(2026, 11, 19, 18));
      expect(after.notices.every((n) => n.ended), isTrue);
      expect(bench.signals.single.id, 'cbrn:nl:b1');
      expect(bench.signals.single.resolved, isTrue);
    });

    test('CAP: el del tiempo se deja a la parte regional; el químico entra; prueba y caducado no', () {
      // Real (recortado): KNMI.
      const wind = '''<alert xmlns="urn:oasis:names:tc:emergency:cap:1.2"><identifier>2.49</identifier><sender>noreply@knmi.nl</sender><sent>2026-12-23T02:45:14+00:00</sent><status>Actual</status><msgType>Alert</msgType><info><language>en-GB</language><category>Met</category><event>Moderate Wind</event><severity>Moderate</severity><expires>2026-12-24T02:45:14+00:00</expires><headline>From Wednesday 23 December onwards: chance of wind</headline></info></alert>''';
      expect(CapCollector.parse(wind, 'x', now), isNull);
      // Simulado: no había ningún BE-Alert en vigor al sondear.
      String chem({String extra = '', String expires = '2026-12-23T12:00:00+00:00'}) =>
          '''<alert xmlns="urn:oasis:names:tc:emergency:cap:1.2"><identifier>1</identifier><sender>be-alert@crisiscentrum.be</sender><sent>2026-12-23T07:00:00+00:00</sent><status>Actual</status><msgType>Alert</msgType><info><language>nl-BE</language><category>Safety</category><event>Incident</event><responseType>Shelter</responseType><severity>Severe</severity><expires>$expires</expires><headline>Gevaarlijke stof vrijgekomen$extra</headline><description>Ga naar binnen.</description><area><areaDesc>Hoei</areaDesc><circle>50.52,5.24 5</circle></area></info></alert>''';
      final o = CapCollector.parse(chem(), 'abc', now)!;
      expect(o.countries, {'BE'});
      expect(o.lang, 'nl');
      expect(o.lat, 50.52);
      expect(o.tags, containsAll([CbrnTag.warning, CbrnTag.kind(CbrnKind.chemical)]));
      expect(CapCollector.parse(chem(extra: ' (oefening)'), 'abc', now), isNull);
      expect(CapCollector.parse(chem(expires: '2026-12-23T07:10:00+00:00'), 'abc', now), isNull);
      expect(CapCollector.parse('no es xml', 'abc', now), isNull);
    });

    test('CAP: cada aviso se pide una vez y desaparece cuando la lista lo quita', () async {
      final s = WatchStore();
      const body = '''<alert xmlns="urn:oasis:names:tc:emergency:cap:1.2"><sender>be-alert@crisiscentrum.be</sender><sent>2026-12-23T07:00:00+00:00</sent><status>Actual</status><msgType>Alert</msgType><info><language>fr-BE</language><category>Safety</category><severity>Severe</severity><headline>Nuage toxique</headline><area><circle>50.52,5.24 5</circle></area></info></alert>''';
      final net = FakeWatchNet({'https://alerts.kde.org/alert/area': '["8c94d714-6f42"]', 'https://alerts.kde.org/alert/8c94d714-6f42': body});
      s.add(await CapCollector().collect(ctx(net, s)));
      expect(await CapCollector().collect(ctx(net, s)), isEmpty);
      expect(net.requested, hasLength(3));
      final bench = Bench(s);
      expect((await bench.run(now)).notices.single.ended, isFalse);
      expect(bench.signals.single.evidence.kind, EvidenceKind.official);
      net.responses['https://alerts.kde.org/alert/area'] = '[]';
      await CapCollector().collect(ctx(net, s));
      expect((await bench.run(now)).notices.single.ended, isTrue);
      expect(bench.signals.single.resolved, isTrue);
    });

    test('OMS: brote real con su país, como declaración y en la capa de salud', () async {
      final o = WhoCollector.parse({
        'value': [
          {
            'ItemDefaultUrl': '/2026-DON638',
            'Summary': 'On 18 December 2026, the National Disease Control and Prevention Administration of China notified…',
            'PublicationDateAndTime': '2026-12-20T16:27:18Z',
            'Title': 'Middle East respiratory syndrome (MERS) - China',
            'DonId': '2026-DON638',
          },
        ],
      }, now).single;
      expect(o.countries, {'CN'});
      expect(o.url, endsWith('/2026-DON638'));
      final bench = Bench(WatchStore()..add([o]));
      await bench.run(DateTime.utc(2026, 12, 21));
      expect(bench.signals.single.domain, SituationDomain.health);
      expect(bench.signals.single.evidence.kind, EvidenceKind.words);
    });

    test('Reino Unido: alertas viejas fuera; una sin parar está en vigor', () {
      // Real (recortado).
      const feed = '''<feed xmlns="http://www.w3.org/2005/Atom"><entry><id>https://www.gov.uk/alerts/14-aug-2026-2</id><title>England, Wales</title><updated>2026-08-14T18:01:17.700655+00:00</updated><content type="xhtml"><div xmlns="http://www.w3.org/1999/xhtml"><p><strong>Stopped sending at 11:00pm (BST) on Friday 14 August 2026</strong></p><p>There is a very high risk of wildfires nationally.</p></div></content><link href="https://www.gov.uk/alerts/14-aug-2026-2"/></entry></feed>''';
      expect(UkAlertCollector.parse(feed, now), isEmpty);
      final o = UkAlertCollector.parse(feed, DateTime.utc(2026, 8, 15)).single;
      expect(o.title, 'Emergency alert: England, Wales');
      expect(o.tags, contains(CbrnTag.clear));
    });

    test('qué clase de aviso es, en los idiomas de la zona', () {
      expect(CbrnText.kind('Warnung vor einem Brandereignis. Rauchniederschlag'), CbrnKind.smoke);
      expect(CbrnText.kind('Brandgase - Lohmar'), CbrnKind.chemical);
      expect(CbrnText.kind('Nuage toxique à Tihange'), CbrnKind.chemical);
      expect(CbrnText.kind('Incident à la centrale nucléaire'), CbrnKind.nuclear);
      expect(CbrnText.isTest('Dit bericht is een test. Je hoeft niets te doen.'), isTrue);
      expect(CbrnText.isTest('Waterkwaliteit: test wijst op bacteriën'), isFalse);
      expect(CbrnText.kind('Radioactieve stoffen'), CbrnKind.nuclear);
      expect(CbrnText.kind('Stroomuitval in omgeving Raalte'), CbrnKind.other);
      expect(CbrnText.opcwRelevant('Ghana President John Dramani Mahama Visits the OPCW'), isFalse);
      expect(CbrnText.ecdcRelevant('Epidemiological update – 11 August 2026: Imported case of Andes hantavirus in the EU/EEA'), isTrue);
    });
  });

  group('consejos de viaje', () {
    // Real: textos de los gobiernos.
    const ukr = '<h2>In het kort</h2>\n <ul> <li>Rusland voert een oorlog tegen Oekraïne.</li> <li>De kleurcode van het reisadvies voor\n    Oekraïne is rood. Wat uw situatie ook is: reis er niet heen.</li> </ul>';
    const blr = '<ul>  <li>De kleurcode van het reisadvies is rood voor het\n    grensgebied     tussen Belarus en Oekraïne. Wat uw situatie ook is:\n    reis er niet     heen.</li>  <li>Voor de rest van Belarus geldt\n    kleurcode oranje.     Reis alleen hierheen als het noodzakelijk is.</li> </ul>';
    const est = '<li>De kleurcode van het reisadvies voor Estland is\n    groen. U kunt     erheen reizen.</li>';

    test('Países Bajos: el color sale del texto, con país y zonas', () {
      expect(TravelParse.nlText(ukr), const TravelLevel(4));
      expect(TravelParse.nlText(blr), const TravelLevel(3, 4));
      expect(TravelParse.nlText(est), const TravelLevel(1));
      expect(TravelParse.nlText('Dit veld wordt niet meer ondersteund'), isNull);
      expect(TravelParse.nl([{'isocode': 'EST', 'introduction': est}]), {'EE': const TravelLevel(1)});
    });

    test('Estados Unidos, Alemania y Reino Unido', () {
      expect(
        TravelParse.us([
          {'Title': 'United Arab Emirates - Level 3: Reconsider Travel', 'Link': 'https://travel.state.gov/x/destination.are.html', 'Category': ['AE']},
          {'Title': 'Tonga - Level 1: Exercise Normal Precautions', 'Link': 'https://travel.state.gov/x/tonga-travel-advisory.html'},
        ]),
        {'AE': const TravelLevel(3), 'TO': const TravelLevel(1)},
      );
      expect(
        TravelParse.de({
          'response': {
            'lastModified': 1787576330,
            '1': {'countryCode': 'UA', 'iso3CountryCode': 'UKR', 'warning': true, 'partialWarning': false, 'situationWarning': false, 'situationPartWarning': false},
            '2': {'countryCode': 'AM', 'warning': false, 'partialWarning': true, 'situationWarning': false, 'situationPartWarning': false},
            '3': {'countryCode': 'PL', 'warning': false, 'partialWarning': false, 'situationWarning': false, 'situationPartWarning': false},
          },
        }),
        {'UA': const TravelLevel(4), 'AM': const TravelLevel(1, 4), 'PL': const TravelLevel(1)},
      );
      TravelLevel? uk(List<String> s) => TravelParse.uk({'details': {'alert_status': s}});
      expect(uk(['avoid_all_travel_to_whole_country']), const TravelLevel(4));
      expect(uk(['avoid_all_travel_to_parts', 'avoid_all_but_essential_travel_to_parts']), const TravelLevel(1, 4));
      expect(uk([]), const TravelLevel(1));
      expect(TravelParse.uk({'details': <String, Object?>{}}), isNull);
    });

    test('Bélgica: se lee la frase oficial', () {
      TravelLevel? be(String t, String n) => TravelParse.be('<main><p>Laatst bijgewerkt op 1 juli 2026</p><p>$t</p></main>', n);
      expect(be('Alle reizen naar Oekraïne worden afgeraden. Oekraïne is een land in oorlog.', 'Oekraïne'), const TravelLevel(4));
      expect(
        be('Gezien de volatiele veiligheidssituatie in het Midden-Oosten, worden alle niet-essentiële reizen naar Israël en Jeruzalem afgeraden. Alle verplaatsingen naar de rest van het bezet Palestijns gebied worden ten zeerste afgeraden.', 'Israël'),
        const TravelLevel(3, 4),
      );
      expect(
        be('Mits inachtneming van de gebruikelijke voorzorgsmaatregelen, kan in principe in Moldavië veilig gereisd worden. Alle reizen naar Transnistrië, het gebied ten oosten van de Dnjestr, worden ten stelligste afgeraden.', 'Moldavië'),
        const TravelLevel(1, 4),
      );
      expect(be('Zolang de gebruikelijke voorzorgsmaatregelen nageleefd worden, kan er in Polen doorgaans veilig gereisd worden.', 'Polen'), const TravelLevel(1));
      expect(TravelParse.be('<html>otra página</html>', 'Polen'), isNull);
    });

    test('cambio de nivel: la primera vez se aprende; después se señala, y la vuelta atrás lo resuelve', () async {
      final s = WatchStore();
      List<TravelMove> tell(int level, DateTime t) {
        final b = TravelBook.of(s);
        final m = b.apply(TravelIssuer.us, {'PL': TravelLevel(level), 'BE': const TravelLevel(2)}, t);
        b.save(s);
        return m;
      }

      final t0 = now.subtract(const Duration(days: 2));
      expect(tell(1, t0), isEmpty);
      final bench = Bench(s);
      expect((await bench.run(t0)).moves, isEmpty);
      expect(bench.signals, isEmpty);

      expect(tell(3, t0.add(const Duration(hours: 6))).single.up, isTrue);
      final b = await bench.run(t0.add(const Duration(hours: 6)));
      expect(b.moves.single.title, 'Estados Unidos endurece su consejo de viaje a Polonia: solo viajes imprescindibles');
      expect(b.moves.single.up, isTrue);
      final sig = bench.signals.single;
      expect(sig.evidence.kind, EvidenceKind.costly);
      expect(sig.domain, SituationDomain.political);
      expect(sig.places, {'PL'});

      tell(1, now);
      final back = await bench.run(now);
      expect(back.moves.first.up, isFalse);
      expect(bench.signals.single.id, sig.id);
      expect(bench.signals.single.resolved, isTrue);
    });

    test('muchos cambios de golpe esperan a verse dos veces', () {
      final s = WatchStore();
      final codes = TravelParse.iso3To2.values.take(40).toList();
      Map<String, TravelLevel> all(int l) => {for (final c in codes) c: TravelLevel(l)};
      final b = TravelBook.of(s)..apply(TravelIssuer.nl, all(1), now);
      expect(b.apply(TravelIssuer.nl, all(4), now), isEmpty);
      expect(b.apply(TravelIssuer.nl, all(1), now), isEmpty);
      expect(b.apply(TravelIssuer.nl, all(4), now), isEmpty);
      expect(b.apply(TravelIssuer.nl, all(4), now), hasLength(40));
    });

    test('una respuesta a medias es un fallo', () {
      final net = FakeWatchNet({'https://www.auswaertiges-amt.de': '{"response":{}}'});
      expect(() => TravelCollector.germany.collect(ctx(net, WatchStore())), throwsA(isA<WatchNetError>()));
    });

    test('Reino Unido: solo se leen las páginas que han cambiado', () async {
      Map<String, Object?> child(String slug, String at) => {'base_path': '/foreign-travel-advice/$slug', 'public_updated_at': at};
      final index = {
        'links': {
          'children': [for (var i = 0; i < 120; i++) child('p$i', 'x'), child('poland', '2026-12-18T16:26:16Z')],
        },
      };
      final s = WatchStore();
      final net = FakeWatchNet({
        'https://www.gov.uk/api/content/foreign-travel-advice': jsonEncode(index),
        'https://www.gov.uk/api/content/foreign-travel-advice/poland': {'details': {'alert_status': <String>[]}},
      });
      await UkTravelCollector().collect(ctx(net, s));
      await UkTravelCollector().collect(ctx(net, s));
      expect(net.requested, hasLength(3));
      expect(TravelBook.of(s).levels['uk'], {'PL': 11});
    });
  });

  group('otras decisiones costosas', () {
    test('EASA: lo nuevo cuenta; una revisión se enseña, pero no es señal', () async {
      // Real (recortado); las fechas se miran desde octubre.
      const rss = '''<rss version="2.0"><channel><item><title>Airspace of Saudi Arabia</title><link>https://www.easa.europa.eu/domains/air-operations/czibs/czib-2026-09-r2</link><pubDate>Wed, 30 Sep 2026 00:00:00 +0300</pubDate></item>
<item><title>Airspace of Iran</title><link>https://www.easa.europa.eu/domains/air-operations/czibs/2025-03</link><pubDate>Mon, 07 Jul 2025 00:00:00 +0300</pubDate></item></channel></rss>''';
      final t = DateTime.utc(2026, 10, 2);
      final m = EasaCollector.parse(rss, t).single;
      expect(m.places, {'SA'});
      expect(m.up, isNull);
      final s = WatchStore();
      final net = FakeWatchNet({'https://www.easa.europa.eu': rss.replaceAll('2026-09-r2', '2026-09')});
      await EasaCollector().collect(ctx(net, s, t));
      final bench = Bench(s);
      expect((await bench.run(t)).moves.single.up, isTrue);
      expect(bench.signals.single.evidence.kind, EvidenceKind.costly);
      s.setPart(EasaCollector.partKey, [CostlyJson.write(m)]);
      final second = Bench(s);
      expect((await second.run(t)).moves, hasLength(1));
      expect(second.signals, isEmpty);
    });

    test('lista de zonas de riesgo para barcos: solo avisa cuando cambia el número', () async {
      // Real (recortado).
      String page(String n) =>
          '<p>The current listed areas are linked below:</p><a href="https://lmalloyds.com/wp-content/uploads/2026/09/JWLA-$n-Black-Sea.pdf">JWLA-$n</a>';
      expect(JwcCollector.parse(page('035'))!.number, 35);
      expect(JwcCollector.parse('<html></html>'), isNull);
      final s = WatchStore();
      final net = FakeWatchNet({'https://lmalloyds.com': page('035')});
      await JwcCollector().collect(ctx(net, s));
      expect(CostlyJson.stored(s, now), isEmpty);
      net.responses['https://lmalloyds.com'] = page('036');
      await JwcCollector().collect(ctx(net, s));
      await JwcCollector().collect(ctx(net, s));
      expect(CostlyJson.stored(s, now).single.title, contains('JWLA-036'));
      final bench = Bench(s);
      await bench.run(now);
      expect(bench.signals.single.domain, SituationDomain.economic);
    });
  });

  test('cada recolector tiene id propio y fuente con licencia', () {
    final part = CbrnPart();
    final ids = [for (final c in part.collectors) c.id];
    expect(ids.toSet(), hasLength(ids.length));
    for (final c in part.collectors) {
      // La lluvia no cuenta para la cobertura: casi nunca toca la red.
      expect(c.id, c is RainCollector ? 'aux-rain' : startsWith('cbrn-'));
      expect(c.sources.single.license, isNotEmpty);
    }
    expect(CbrnSources.telerad.license, contains('uso personal'));
    final without = CbrnPart(telerad: false);
    expect(without.collectors.map((c) => c.id), isNot(contains('cbrn-telerad')));
    expect(without.collectors, hasLength(part.collectors.length - 1));
  });

  test('la guía: refugiarse, yodo solo con las autoridades, sin dosis y con fuente fechada', () {
    for (final g in Protect.all) {
      final text = [g.first, ...g.steps, ...g.avoid, ...g.before].join(' ');
      expect(text, isNot(matches(RegExp(r'\d+\s*(mg|ml|miligramos)\b'))), reason: g.title);
      expect(g.sources, isNotEmpty);
      for (final s in g.sources) {
        expect(Uri.parse(s.url).host, anyOf(endsWith('nuclearrisk.be'), endsWith('crisiscenter.be'), endsWith('seveso.be')));
        expect(s.line, endsWith('Consultado el 23/12/2026.'));
      }
    }
    expect(Protect.nuclear.steps.join(' '), contains('solo si las autoridades lo dicen'));
    expect(Protect.nuclear.avoid, contains('No tomes yodo por tu cuenta.'));
    expect(Protect.of(CbrnKind.smoke), Protect.chemical);
  });

  testWidgets('la pantalla dice «sin datos» sin tablero y enseña estado, avisos y límites', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 2600 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final bus = EventBus();
    final board = Blackboard(bus);
    addTearDown(board.dispose);
    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: CbrnScreen(board: board, clock: () => now)));
    expect(find.text('Sin datos'), findsOneWidget);
    expect(find.text('Normal'), findsNothing);
    expect(find.textContaining('No existe una red pública de detección química en tiempo real'), findsOneWidget);

    bus.publish(
      CbrnBoard(
        source: 'watch',
        at: now,
        radiation: RadiationState.normal,
        nearby: [
          RadStation(id: 'be:504', network: 'Telerad', name: 'Tihange', country: 'BE', lat: 50.53, lon: 5.27, nsv: 70, at: now, usual: 72, km: 12),
        ],
        notices: [
          CbrnNotice(id: 'n', kind: CbrnKind.smoke, issuer: 'NL-Alert', title: 'Incendio con humo', at: now, warning: true),
        ],
        moves: [CostlyMove(id: 'm', kind: CostlyKind.travel, issuer: 'Alemania', title: 'Alemania endurece su consejo', at: now, up: true)],
        silent: const ['STUK (Finlandia)'],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Normal'), findsOneWidget);
    expect(find.text('70 nSv/h'), findsOneWidget);
    expect(find.text('Incendio con humo'), findsOneWidget);
    expect(find.text('Alemania endurece su consejo'), findsOneWidget);
    expect(find.text('• STUK (Finlandia)'), findsOneWidget);
    await tester.tap(find.text('Accidente nuclear'));
    await tester.pumpAndSettle();
    expect(find.textContaining('solo si las autoridades lo dicen'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
