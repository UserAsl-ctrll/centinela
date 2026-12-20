import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/watch.dart';
import 'package:centinela/core/watch_sweep.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:centinela/modules/watch/part.dart';
import 'package:centinela/modules/watch/store.dart';
import 'package:centinela/modules/watch/sweep/bursts.dart';
import 'package:centinela/modules/watch/sweep/gdelt_raw.dart';
import 'package:centinela/modules/watch/sweep/sweep_part.dart';
import 'package:centinela/modules/watch/watch_module.dart';
import 'package:flutter_test/flutter_test.dart';

/// Sábado 19-12-2026, 18:00 UTC.
final now = DateTime.utc(2026, 12, 19, 18);

String row({
  String id = '1',
  String root = '14',
  String code = '141',
  String fips = 'FR',
  String url = 'https://www.lemonde.fr/societe/article/2026/12/19/manifestation-violente-a-paris-contre-la-reforme_123456.html',
  int mentions = 12,
  int sources = 3,
  String place = 'Paris, Ile-de-France, France',
  String added = '20261219174500',
}) {
  final c = List<String>.filled(61, '');
  c[0] = id;
  c[1] = '20261219';
  c[7] = 'FRA';
  c[26] = code;
  c[27] = code;
  c[28] = root;
  c[29] = '3';
  c[30] = '-6.5';
  c[31] = '$mentions';
  c[32] = '$sources';
  c[33] = '$mentions';
  c[34] = '-4.2';
  c[51] = '4';
  c[52] = place;
  c[53] = fips;
  c[56] = '48.8566';
  c[57] = '2.3522';
  c[59] = added;
  c[60] = url;
  return c.join('\t');
}

Uint8List zip(List<String> rows) {
  final a = Archive()..addFile(ArchiveFile.bytes('20261219174500.export.CSV', utf8.encode(rows.join('\n'))));
  return ZipEncoder().encodeBytes(a);
}

Observation obs(String iso, String code, String url, {String title = 'Manifestation violente a Paris', String place = 'Paris'}) =>
    Observation(
      id: stableId('t', '$url$code'),
      sourceId: gdeltSource.id,
      at: now.subtract(const Duration(hours: 1)),
      title: title,
      summary: place,
      url: url,
      dimension: Dimension.world,
      countries: {iso},
      tags: {'cameo:${code.substring(0, 2)}', 'cameo:$code'},
      values: const {'mentions': 10},
    );

/// 28 días de historia normales y hoy un pico de protestas y disturbios en Francia.
WatchStore franceStore({bool history = true}) {
  final s = WatchStore();
  for (var d = 1; d <= 28 && history; d++) {
    final t = now.subtract(Duration(days: d));
    s
      ..put('gdelt:_slices', t, 24)
      ..put('gdelt:_all:all', t, 10000)
      ..put('gdelt:_all:14', t, 500)
      ..put('gdelt:_all:145', t, 40)
      ..put('gdelt:FR:all', t, 240)
      ..put('gdelt:FR:14', t, 24)
      ..put('gdelt:FR:145', t, 2);
  }
  s
    ..put('gdelt:_slices', now, 24)
    ..put('gdelt:_all:all', now, 10400)
    ..put('gdelt:_all:14', now, 600)
    ..put('gdelt:_all:145', now, 70)
    ..put('gdelt:FR:all', now, 400)
    ..put('gdelt:FR:14', now, 120)
    ..put('gdelt:FR:145', now, 30);
  s.add([
    for (final d in ['lemonde.fr', 'lefigaro.fr', 'france24.com', 'bbc.co.uk'])
      obs('FR', '145', 'https://www.$d/a/emeutes-paris-retraites-$d'),
  ]);
  return s;
}

void main() {
  group('GDELT en bruto', () {
    test('FIPS no es ISO: Alemania es GM, Reino Unido UK, Rusia RS; Cisjordania y Gaza van a Palestina', () {
      expect(GdeltRaw.isoOfFips('GM'), 'DE');
      expect(GdeltRaw.isoOfFips('UK'), 'GB');
      expect(GdeltRaw.isoOfFips('RS'), 'RU');
      expect(GdeltRaw.isoOfFips('UP'), 'UA');
      expect(GdeltRaw.isoOfFips('FR'), 'FR');
      expect(GdeltRaw.isoOfFips('BE'), 'BE');
      expect(GdeltRaw.isoOfFips('WE'), 'PS');
      expect(GdeltRaw.isoOfFips('GZ'), 'PS');
      expect(GdeltRaw.isoOfFips(''), isNull);
    });

    test('lastupdate.txt da el fichero de eventos (en HTTPS) y su hora', () {
      const text =
          '150383 297a16b493de7cf6ca809a7cc31d0b93 http://data.gdeltproject.org/gdeltv2/20261219174500.export.CSV.zip\n'
          '318084 bb27f78ba45f69a17ea6ed7755e9f8ff http://data.gdeltproject.org/gdeltv2/20261219174500.mentions.CSV.zip\n'
          '10768507 ea8dde0beb0ba98810a92db068c0ce99 http://data.gdeltproject.org/gdeltv2/20261219174500.gkg.csv.zip\n';
      final u = GdeltRaw.exportFrom(text)!;
      expect(u.toString(), 'https://data.gdeltproject.org/gdeltv2/20261219174500.export.CSV.zip');
      expect(GdeltRaw.sliceOf(u.toString()), DateTime.utc(2026, 12, 19, 17, 45));
      expect(GdeltRaw.slice(DateTime.utc(2026, 12, 19, 17, 59, 30)).toString(), u.toString());
    });

    test('lee las 61 columnas del ZIP y descarta filas rotas', () {
      final rows = GdeltRaw.parseZip(zip([row(), 'roto\tcorto', row(id: '2', root: '19', code: '190', fips: 'UP')]));
      expect(rows, hasLength(2));
      expect(rows.first.iso, 'FR');
      expect(rows.first.root, '14');
      expect(rows.first.sources, 3);
      expect(rows.first.place, startsWith('Paris'));
      expect(rows.first.added, DateTime.utc(2026, 12, 19, 17, 45));
      expect(rows.last.iso, 'UA');
    });

    test('un título legible a partir del enlace', () {
      expect(
        GdeltRaw.titleFromUrl('https://www.lemonde.fr/societe/article/2026/12/19/manifestation-violente-a-paris_123456.html'),
        'Manifestation violente a paris',
      );
      expect(GdeltRaw.titleFromUrl('https://example.com/123456'), 'example.com');
    });

    test('cuenta por país y tipo y guarda solo lo que tiene eco (una vez por enlace)', () async {
      final s = WatchStore();
      final net = FakeWatchNet({
        'https://data.gdeltproject.org/gdeltv2/lastupdate.txt':
            '1 a http://data.gdeltproject.org/gdeltv2/20261219174500.export.CSV.zip\n',
        'https://data.gdeltproject.org/gdeltv2/20261219174500.export.CSV.zip': zip([
          row(),
          row(id: '2', code: '145'),
          row(id: '3', code: '145'),
          row(id: '4', sources: 1, mentions: 2, url: 'https://x.fr/a-b-c-d'),
          row(id: '5', root: '04', code: '040'),
        ]).toList(),
      });
      final ing = GdeltIngestor();
      final c = CollectContext(net: net, now: now, store: s, home: 'BE');
      final got = await GdeltLatest(ing).collect(c);
      expect(s.daily('gdelt:_slices', now, now), [1]);
      expect(s.daily('gdelt:FR:14', now, now), [4]);
      expect(s.daily('gdelt:FR:145', now, now), [2]);
      expect(s.daily('gdelt:FR:all', now, now), [5]);
      expect(got, hasLength(2));
      expect(got.where((o) => o.tags.contains('cameo:145')), hasLength(1));
      expect(await GdeltLatest(ing).collect(c), isEmpty, reason: 'la misma rebanada no se cuenta dos veces');
      expect(s.daily('gdelt:_slices', now, now), [1]);
    });
  });

  group('picos', () {
    test('la línea base respeta el día de la semana', () {
      final wd = [for (var i = 28; i >= 1; i--) now.subtract(Duration(days: i)).weekday];
      final rates = [for (final w in wd) w == DateTime.saturday ? 2.0 : 0.5];
      final e = Bursts.expect(rates: rates, weekdays: wd, weekday: DateTime.saturday, slices: 24);
      expect(e.expected, closeTo(48, 0.01));
      expect(e.coldStart, isFalse);
      final tue = Bursts.expect(rates: rates, weekdays: wd, weekday: DateTime.tuesday, slices: 24);
      expect(tue.expected, closeTo(12, 0.01));
    });

    test('arranque en frío: prior global y umbral más exigente', () {
      final none = List<double?>.filled(28, null);
      final wd = List.filled(28, 1);
      final e = Bursts.expect(rates: none, weekdays: wd, weekday: 6, slices: 24, priorRate: 10 / 24);
      expect(e.expected, closeTo(10, 0.01));
      expect(e.coldStart, isTrue);
      expect(Bursts.level(e.z(20), 20, coldStart: true), 0, reason: 'z≈3 no basta en frío');
      expect(Bursts.level(e.z(60), 60, coldStart: true), 3);
      expect(Bursts.level(4, 4, coldStart: false), 0, reason: 'mínimo absoluto');
    });

    test('si todo el país sale más en las noticias, se amortigua', () {
      expect(Bursts.damp(10, total: 400, expectedTotal: 100), closeTo(20, 0.01));
      expect(Bursts.damp(10, total: 50, expectedTotal: 100), 10);
    });

    test('relevancia: Francia pesa más que un país lejano', () {
      final fr = Bursts.relevance(kind: SweepKind.riot, iso: 'FR', novelty: 0.5, domains: 4);
      final far = Bursts.relevance(kind: SweepKind.riot, iso: 'PE', novelty: 0.5, domains: 4);
      expect(fr, greaterThan(0.5));
      expect(far, lessThan(fr / 2));
    });
  });

  group('caso Francia', () {
    test('disturbios en Francia: pico extremo, relevante, alerta crítica y aporte al briefing', () {
      final sweep = SweepPart.assess(franceStore(), now);
      expect(sweep.coldStart, isFalse);
      final fr = sweep.anomalies.single;
      expect(fr.country, 'FR');
      expect(fr.kind, SweepKind.riot, reason: 'la protesta queda absorbida por el disturbio');
      expect(fr.level, 3);
      expect(fr.domains, 4);
      expect(fr.relevance, greaterThan(0.5));
      expect(fr.trend, hasLength(14));
      final alerts = SweepPart.alerts(sweep, now);
      expect(alerts.single.priority, IntelPriority.p0);
      expect(alerts.single.meaning, contains('vecino'));
      expect(alerts.single.why.first, contains('C3'));
      final brief = SweepPart.brief(sweep, now);
      expect(brief.map((b) => b.section), containsAll([BriefSection.belgium, BriefSection.essentials]));
    });

    test('sin historia, el mismo pico necesita ser más grande', () {
      final sweep = SweepPart.assess(franceStore(history: false), now);
      expect(sweep.coldStart, isTrue);
      expect(sweep.anomalies.every((a) => a.coldStart), isTrue);
    });

    test('con un solo medio no hay anomalía', () {
      final s = franceStore();
      final only = WatchStore()
        ..add([obs('FR', '145', 'https://lemonde.fr/a'), obs('FR', '145', 'https://lemonde.fr/b')]);
      for (final k in s.countKeys('gdelt:')) {
        for (var d = 0; d <= 28; d++) {
          final t = now.subtract(Duration(days: d));
          final v = s.daily(k, t, t).first;
          if (v != null) only.put(k, t, v);
        }
      }
      expect(SweepPart.assess(only, now).anomalies, isEmpty);
    });
  });

  test('lo que no sale en titulares: nuevo, con pocos medios, como mucho 3 al día', () {
    final s = franceStore();
    s.add([
      for (final d in ['err.ee', 'postimees.ee'])
        obs('EE', '150', 'https://$d/narva-border-exercise-$d', title: 'Narva border exercise announced', place: 'Narva'),
    ]);
    final sweep = SweepPart.assess(s, now);
    final ee = sweep.offRadar.where((o) => o.country == 'EE').single;
    expect(ee.kind, SweepKind.posture);
    expect(ee.novelty, greaterThan(0.6));
    expect(ee.why, contains('2 medios'));
    expect(sweep.offRadar.where((o) => o.country == 'FR'), isEmpty, reason: 'Francia ya está entre los picos');
    // Ya enseñado: la segunda vuelta del día no lo repite como nuevo ni pasa de 3.
    s.add([
      for (final c in ['LT', 'LV', 'FI', 'PL'])
        for (final d in ['a.$c', 'b.$c'])
          obs(c, '170', 'https://$d/arrests-protest-$c-$d', title: 'Arrests at protest $c', place: c),
    ]);
    final again = SweepPart.assess(s, now);
    expect(again.offRadar.length, lessThanOrEqualTo(SweepPart.maxOffRadar));
  });

  test('como parte del centro: publica el barrido tras una vuelta', () async {
    final net = FakeWatchNet({
      'https://data.gdeltproject.org/gdeltv2/lastupdate.txt':
          '1 a http://data.gdeltproject.org/gdeltv2/20261219174500.export.CSV.zip\n',
      'https://data.gdeltproject.org/gdeltv2/': zip([row(), row(id: '2', code: '145')]).toList(),
    });
    final m = WatchModule(parts: [SweepPart()], net: net, autoStart: false);
    final host = ModuleHost(modules: [m], clock: () => now);
    await host.startAll();
    await m.cycle(force: true, full: true);
    final sweep = host.blackboard.latest<GlobalSweep>()!;
    expect(sweep.slicesToday, greaterThanOrEqualTo(1));
    expect(sweep.lastSlice, isNotNull);
    expect(m.store.health['gdelt-raw']!.failures, 0);
    await host.dispose();
  });
}
