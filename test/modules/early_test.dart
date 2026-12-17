import 'dart:io';

import 'package:centinela/core/countries.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/modules/osint/early.dart';
import 'package:centinela/modules/osint/fetcher.dart';
import 'package:centinela/modules/osint/foresight.dart';
import 'package:centinela/modules/osint/osint_module.dart';
import 'package:centinela/modules/osint/store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'osint_test.dart' show FakeFetcher, gdacs, headlines, swpc, usgs, volume;

// Extractos reales de las fuentes (17/12/2026), recortados. En easa.xml el
// boletín de Egipto tiene fecha de prueba para que haya uno reciente.
final stateXml = File('test/fixtures/early/state.xml').readAsStringSync();
final easaXml = File('test/fixtures/early/easa.xml').readAsStringSync();

final now = DateTime.utc(2026, 12, 17, 12);

/// Catálogo de CISA: uno cada tres días durante dos meses y [lastWeek] esta semana.
Map<String, Object?> kev({int lastWeek = 2}) => {
  'title': 'CISA Catalog of Known Exploited Vulnerabilities',
  'count': 0,
  'vulnerabilities': [
    for (var d = 8; d <= 75; d += 3) {'cveID': 'CVE-2026-$d', 'dateAdded': _day(now.subtract(Duration(days: d)))},
    for (var i = 0; i < lastWeek; i++) {'cveID': 'CVE-2026-9$i', 'dateAdded': _day(now.subtract(Duration(days: i % 6)))},
  ],
};

String _day(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Formato de la API de Wikimedia: lecturas por día; el último, [last].
Map<String, Object?> wiki({int normal = 300, int last = 300}) {
  final end = now.subtract(const Duration(days: 1));
  return {
    'items': [
      for (var i = 62; i >= 0; i--)
        {
          'project': 'es.wikipedia',
          'article': 'Guerra_nuclear',
          'granularity': 'daily',
          'timestamp': '${_day(end.subtract(Duration(days: i))).replaceAll('-', '')}00',
          'access': 'all-access',
          'agent': 'user',
          'views': i == 0 ? last : normal + (i % 7) * 5,
        },
    ],
  };
}

/// Formato de Frankfurter (tipos del BCE).
Map<String, Object?> fx({double tryFrom = 50, double tryTo = 50}) => {
  'amount': 1.0,
  'base': 'EUR',
  'start_date': '2026-12-04',
  'end_date': '2026-12-17',
  'rates': {
    '2026-12-04': {'TRY': tryFrom, 'USD': 1.0801},
    '2026-12-10': {'TRY': (tryFrom + tryTo) / 2, 'USD': 1.0855},
    '2026-12-17': {'TRY': tryTo, 'USD': 1.0711},
  },
};

/// Formato de la API pública de Polymarket (gamma): eventos con sus mercados.
List<Map<String, Object?>> poly() => [
  {
    'title': 'Will the U.S. invade Iran before 2027?',
    'slug': 'will-the-us-invade-iran-before-2027',
    'markets': [
      {
        'id': '501',
        'question': 'Will the U.S. invade Iran before 2027?',
        'outcomePrices': '["0.30", "0.70"]',
        'volume': '83835796.0',
        'oneWeekPriceChange': 0.12,
        'closed': false,
      },
    ],
  },
  {
    'title': 'Venezuela leader end of 2026?',
    'slug': 'venezuela-leader-end-of-2026',
    'markets': [
      {
        'id': '502',
        'question': 'Will Delcy Rodríguez be the leader of Venezuela end of 2026?',
        'outcomePrices': '["0.15", "0.85"]',
        'volume': '4386065.8',
        'oneWeekPriceChange': 0.117,
        'closed': false,
      },
    ],
  },
  {
    'title': 'Russia x NATO',
    'slug': 'russia-nato',
    'markets': [
      {
        'id': '503',
        'question': 'NATO x Russia military clash by March?',
        'outcomePrices': '["0.04", "0.96"]',
        'volume': '9000000',
        'oneWeekPriceChange': 0.01,
        'closed': false,
      },
      {
        'id': '504',
        'question': 'Russia military action against an EU country by June?',
        'outcomePrices': '["0.40", "0.60"]',
        'volume': '20000',
        'closed': false,
      },
    ],
  },
];

void main() {
  group('países', () {
    test('por código FIPS (Departamento de Estado), por nombre y en un texto', () {
      expect(Countries.byFips('BO')!.code, 'BY');
      expect(Countries.byFips('SP')!.name, 'España');
      expect(Countries.byEnglishName('the Russian Federation')!.code, 'RU');
      expect(Countries.byEnglishName('Saudi Arabia')!.name, 'Arabia Saudita');
      expect(Countries.mentionedIn('Will the U.S. invade Iran before 2027?').map((c) => c.code), unorderedEquals(['IR', 'US']));
      expect(Countries.mentionedIn('Can you help us?'), isEmpty);
      final es = Countries.byCode('es')!.center;
      expect(es.lat, closeTo(40, 1.5));
      expect(es.lon, closeTo(-3.7, 1.5));
    });
  });

  group('embajadas y avisos de viaje', () {
    final items = Early.parseState(stateXml, now);

    test('la evacuación pesa más que el aviso; lo normal no sale', () {
      expect(items.map((i) => i.id), unorderedEquals(['state:OM', 'state:BY:od', 'state:HT']));
      final by = items.firstWhere((i) => i.id == 'state:BY:od');
      expect(by.level, WorldLevel.high);
      expect(by.title, 'EE. UU. evacúa a su personal de Bielorrusia');
      expect(by.country, 'BY');
      expect(by.detail, contains('nivel 4 de 4 por disturbios'));
      expect(Foresight.kindOf(by), SignalKind.evacuation);
    });

    test('nivel 4 = no viajar; nivel 3 solo si ha cambiado hace poco; con sus motivos', () {
      final ht = items.firstWhere((i) => i.id == 'state:HT');
      expect(ht.level, WorldLevel.elevated);
      expect(ht.title, 'EE. UU.: no viajar a Haití');
      expect(ht.detail, allOf(contains('delincuencia'), contains('secuestros'), contains('terrorismo')));
      final om = items.firstWhere((i) => i.id == 'state:OM');
      expect(om.level, WorldLevel.low);
      expect(om.detail, contains('conflicto armado'));
      expect(om.point, isNotNull);
      // El mismo aviso de Omán, un mes después, ya no es "reciente".
      expect(Early.parseState(stateXml, now.add(const Duration(days: 30))).map((i) => i.id), isNot(contains('state:OM')));
    });
  });

  group('espacio aéreo (EASA)', () {
    final items = Early.parseEasa(easaXml, now);

    test('país o zona, reciente = alto, lo de hace más de un año no sale', () {
      expect(items.map((i) => i.id), unorderedEquals(['easa:czib-2026-09-r2', 'easa:czib-2026-07r4', 'easa:2026-01-r2', 'easa:czib-2026-10']));
      final eg = items.firstWhere((i) => i.id == 'easa:czib-2026-10');
      expect([eg.country, eg.level, eg.title], ['EG', WorldLevel.high, 'Espacio aéreo de riesgo: Egipto']);
      final sa = items.firstWhere((i) => i.id == 'easa:czib-2026-09-r2');
      expect([sa.country, sa.level], ['SA', WorldLevel.elevated]);
      final gulf = items.firstWhere((i) => i.id == 'easa:czib-2026-07r4');
      expect(gulf.country, isNull);
      expect(gulf.place, 'el golfo Pérsico');
      expect(gulf.point!.lat, closeTo(26.5, 0.1));
      expect(items.firstWhere((i) => i.id == 'easa:2026-01-r2').country, 'VE');
      expect(sa.at, DateTime.utc(2026, 9, 29, 21));
    });
  });

  group('ciberataques (CISA)', () {
    test('una semana normal no dice nada; un pico es un indicio', () {
      final calm = Early.parseKev(kev(), now);
      expect(calm.baseline.ready, isTrue);
      expect(calm.signal, isNull);
      final spike = Early.parseKev(kev(lastWeek: 25), now).signal!;
      expect([spike.claim, spike.layer, spike.feed], [Claim.signal, IntelLayer.infrastructure, 'kev']);
      expect(spike.title, startsWith('Más ciberataques de lo normal: 2'));
      expect(spike.detail, contains('indicio'));
    });
  });

  group('lo que preocupa (Wikipedia)', () {
    test('suma por día y avisa solo si se sale de lo normal', () {
      final days = Early.parseWikiViews(wiki());
      expect(days, hasLength(63));
      expect(Early.fearSignal('es', days, now).signal, isNull);
      final s = Early.fearSignal('es', Early.parseWikiViews(wiki(last: 3000)), now).signal!;
      expect([s.claim, s.verification, s.layer], [Claim.signal, Verification.provisional, IntelLayer.social]);
      expect(s.detail, contains('3000 lecturas ayer'));
      expect(Early.wikiUri('es', 'Refugio_antiaéreo', now).toString(), contains('Refugio_antia%C3%A9reo/daily/'));
    });
  });

  group('monedas', () {
    test('una caída fuerte frente al euro, con su país; lo estable no sale', () {
      expect(Early.parseFx(fx(), now), isEmpty);
      final t = Early.parseFx(fx(tryTo: 57), now).single;
      expect([t.id, t.country, t.level, t.layer], ['fx:TRY', 'TR', WorldLevel.high, IntelLayer.economy]);
      expect(t.title, 'Se hunde la moneda de Turquía: −12 % en 3 días');
      expect(Foresight.kindOf(t), SignalKind.currency);
    });
  });

  group('mercados de predicción', () {
    test('solo conflictos con dinero de verdad; previsión, nunca hecho', () {
      final items = Early.parsePolymarket(poly(), now);
      expect(items.map((i) => i.id), ['poly:501']);
      final ir = items.single;
      expect([ir.claim, ir.verification, ir.country, ir.level], [
        Claim.forecast,
        Verification.unverified,
        'IR',
        WorldLevel.elevated,
      ]);
      expect(ir.title, '«Will the U.S. invade Iran before 2027?» 30 % (+12 en 7 días)');
      expect(ir.url, 'https://polymarket.com/event/will-the-us-invade-iran-before-2027');
    });
  });

  group('hipótesis', () {
    WorldItem it(String id, String feed, String cc, {WorldLevel level = WorldLevel.high, DateTime? at}) => WorldItem(
      id: id,
      feed: feed,
      hazard: WorldHazard.unrest,
      level: level,
      title: '$feed $cc',
      at: at ?? now,
      country: cc,
    );

    test('evacuación + cielo cerrado + apuestas: escalada muy probable, nunca segura', () {
      final sets = Foresight.evaluate([
        it('state:BY:od', 'state', 'BY'),
        it('easa:x', 'easa', 'BY'),
        it('poly:1', 'poly', 'BY', level: WorldLevel.elevated),
        it('state:HT', 'state', 'HT', level: WorldLevel.elevated), // una sola señal: nada
      ], now, here: const GeoPoint(54.69, 25.28)); // Vilna
      final by = sets.single;
      expect(by.countryName, 'Bielorrusia');
      expect(by.signals, {SignalKind.evacuation, SignalKind.airspace, SignalKind.forecast});
      expect(by.top.id, 'escalation');
      expect(by.top.likelihood, Likelihood.veryLikely);
      expect(by.top.forIt, containsAll(['state BY', 'easa BY', 'poly BY']));
      expect(by.top.missing, isNotEmpty);
      expect(by.hypotheses.map((h) => h.id), contains('routine'), reason: 'siempre se considera la coincidencia');
      expect(by.distanceKm, lessThan(400));
      expect(Likelihood.values.map((l) => l.label), isNot(contains('Seguro')));

      final family = Foresight.family([], sets);
      expect(family.level, 4);
      expect(family.label, 'Actuar');
      expect(family.reasons.single, startsWith('Bielorrusia'));
      expect(family.actions.first, contains('instrucciones oficiales'));
    });

    test('moneda que se hunde + no viajar: crisis interna por delante de la escalada', () {
      final set = Foresight.evaluate([it('fx:TRY', 'fx', 'TR'), it('state:TR', 'state', 'TR', level: WorldLevel.elevated)], now).single;
      expect(set.top.id, 'internal');
      expect(set.top.likelihood, Likelihood.evenChance);
    });

    test('señales viejas no cuentan (salvo avisos de embajadas y de espacio aéreo)', () {
      final old = now.subtract(const Duration(days: 40));
      expect(Foresight.evaluate([it('fx:TRY', 'fx', 'TR', at: old), it('poly:1', 'poly', 'TR', at: old)], now), isEmpty);
      expect(Foresight.evaluate([it('state:BY:od', 'state', 'BY', at: old), it('easa:x', 'easa', 'BY', at: old)], now), hasLength(1));
    });

    test('nivel familiar: lo que te afecta a ti manda', () {
      expect(Foresight.family([], []).level, 1);
      final red = WorldItem(
        id: 'cap:1',
        feed: 'cap',
        hazard: WorldHazard.flood,
        level: WorldLevel.critical,
        title: 'Inundaciones',
        at: now,
        distanceKm: 0,
      );
      expect(Foresight.family([red], []).level, 4);
      expect(Foresight.family([red.copyWith(level: WorldLevel.elevated)], []).level, 2);
      final forecast = WorldItem(
        id: 'poly:9',
        feed: 'poly',
        hazard: WorldHazard.unrest,
        level: WorldLevel.critical,
        title: 'Apuesta',
        at: now,
        distanceKm: 0,
        claim: Claim.forecast,
      );
      expect(Foresight.family([forecast], []).level, 1, reason: 'una apuesta no sube el nivel por sí sola');
    });
  });

  group('en el Vigía', () {
    test('las fuentes nuevas entran, cada una a su ritmo, con hipótesis y nivel familiar', () async {
      final net = FakeFetcher();
      net.responses
        ..['www.gdacs.org'] = gdacs([])
        ..['earthquake.usgs.gov'] = usgs([])
        ..['eonet.gsfc.nasa.gov'] = {'events': <Object>[]}
        ..['services.swpc.noaa.gov'] = swpc()
        ..['api.gdeltproject.orgArtList'] = headlines
        ..['api.gdeltproject.orgTimelineVol'] = volume(List<double>.filled(288, 1.0))
        ..['cadataapi.state.gov'] = stateXml
        ..['www.easa.europa.eu'] = easaXml
        ..['www.cisa.gov'] = kev()
        ..['wikimedia.org'] = wiki()
        ..['api.frankfurter.dev'] = fx()
        ..['gamma-api.polymarket.com'] = poly();
      var clock = now;
      final m = OsintModule(
        fetcher: net,
        store: MemoryWorldStore(),
        history: MemoryIntelStore(),
        gdeltGap: Duration.zero,
        retryWait: Duration.zero,
        autoSchedule: false,
      );
      final host = ModuleHost(modules: [m], clock: () => clock);
      final snaps = <WorldSnapshot>[];
      host.bus.on<WorldSnapshot>().listen(snaps.add);
      await host.startAll();
      await m.sweep();
      await pumpEventQueue();

      final s = snaps.last;
      final ids = s.items.map((i) => i.id).toSet();
      expect(ids, containsAll(['state:BY:od', 'easa:czib-2026-10', 'poly:501']));
      for (final f in ['state', 'easa', 'kev', 'wiki', 'fx', 'poly']) {
        expect(s.feeds.firstWhere((x) => x.id == f).ok, isTrue, reason: f);
      }
      expect(s.items.firstWhere((i) => i.id == 'poly:501').verification, Verification.unverified);
      expect(s.items.firstWhere((i) => i.id == 'state:BY:od').layer, IntelLayer.geopolitics);
      expect(s.baselines.map((b) => b.indicatorId), containsAll(['cisa.kev_week', 'wiki.fear.es', 'wiki.fear.en']));
      expect(s.family, isNotNull);

      // 15 min después: Polymarket (cada hora) y lo demás (cada 6–12 h) no se vuelven a pedir.
      final before = net.calls.length;
      clock = now.add(const Duration(minutes: 15));
      await m.sweep();
      await pumpEventQueue();
      final again = net.calls.skip(before).map((u) => u.host).toSet();
      expect(again, isNot(contains('cadataapi.state.gov')));
      expect(again, isNot(contains('gamma-api.polymarket.com')));
      expect(snaps.last.items.map((i) => i.id), contains('state:BY:od'), reason: 'se reutiliza lo último');
      await host.dispose();
    });
  });

  group('cortes de internet (IODA)', () {
    // Formato real de la API (17/12/2026), recortado.
    final ioda = {
      'type': 'outages.summary',
      'error': null,
      'data': [
        {
          'scores': {'ping-slash24.median': 2117.6, 'bgp.median': 483.5, 'overall': 1024017.9},
          'event_cnt': 2,
          'entity': {'code': 'VI', 'name': 'Us Virgin Islands', 'type': 'country'},
        },
        {
          'scores': {'bgp.median': 423823.1, 'overall': 423823.1},
          'event_cnt': 1,
          'entity': {'code': 'CM', 'name': 'Cameroon', 'type': 'country'},
        },
        {
          'scores': {'overall': 3200.0},
          'event_cnt': 1,
          'entity': {'code': 'ES', 'name': 'Spain', 'type': 'country'},
        },
      ],
    };

    test('solo los cortes grandes, con su país; no sabe la causa y lo dice', () {
      final items = Early.parseIoda(ioda, now);
      expect(items.map((i) => i.id), ['ioda:VI', 'ioda:CM']);
      final cm = items.last;
      expect([cm.level, cm.country, cm.layer, cm.verification], [
        WorldLevel.elevated,
        'CM',
        IntelLayer.infrastructure,
        Verification.provisional,
      ]);
      expect(cm.title, 'Se cae internet en Camerún');
      expect(cm.detail, contains('no sabe cuál'));
      expect(items.first.level, WorldLevel.high);
      expect(Foresight.kindOf(cm), SignalKind.blackout);
      final uri = Early.iodaUri(now);
      expect(int.parse(uri.queryParameters['until']!) - int.parse(uri.queryParameters['from']!), 86400);
    });

    test('corte de internet + evacuación: refuerza la escalada', () {
      WorldItem it(String id, String feed) =>
          WorldItem(id: id, feed: feed, hazard: WorldHazard.unrest, level: WorldLevel.high, title: id, at: now, country: 'CM');
      final set = Foresight.evaluate([it('state:CM:od', 'state'), it('ioda:CM', 'ioda')], now).single;
      expect(set.top.id, 'escalation');
      expect(set.top.likelihood, Likelihood.likely);
      expect(set.top.forIt, contains('ioda:CM'));
      expect(set.evidence.first.id, 'state:CM:od', reason: 'lo de más peso, primero');
    });
  });
}
