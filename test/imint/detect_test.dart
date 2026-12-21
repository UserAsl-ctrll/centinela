import 'dart:convert';
import 'dart:math' as math;

import 'package:centinela/core/imint.dart';
import 'package:centinela/core/imint_detect.dart';
import 'package:flutter_test/flutter_test.dart';

/// Última pasada de las series de prueba y el momento de la vuelta.
final last = DateTime.utc(2026, 12, 1);
final now = DateTime.utc(2026, 12, 2);

/// Parque de vehículos: 4 celdas al noreste (filas 1 y 2, columnas 5 y 6).
const park = [13, 14, 21, 22];

/// Bosque que se tala: 6 celdas al suroeste (filas 5 y 6, columnas 0 a 2).
const clearCells = [40, 41, 42, 48, 49, 50];

/// Explanada que se urbaniza: 4 celdas en el centro.
const works = [27, 28, 35, 36];

/// Campos de cultivo (cosecha cada agosto): 8 celdas al norte.
const fields = [0, 1, 2, 3, 8, 9, 10, 11];

const ruBase = ImintSite(
  id: 'ru-base',
  name: 'Base de prueba',
  zone: ImintZone.leningrad,
  side: ImintSide.russia,
  kind: SiteKind.base,
  lat: 58,
  lon: 30,
);

const natoBase = ImintSite(
  id: 'ru-base',
  name: 'Base aliada de prueba',
  zone: ImintZone.natoBaltic,
  side: ImintSide.nato,
  kind: SiteKind.base,
  lat: 58,
  lon: 26,
);

const ruCompound = ImintSite(
  id: 'ru-base',
  name: 'Instalación nueva de prueba',
  zone: ImintZone.karelia,
  side: ImintSide.russia,
  kind: SiteKind.newCompound,
  lat: 62,
  lon: 34,
);

/// Generador determinista (congruencial): las series son siempre iguales.
class Lcg {
  Lcg(this.state);
  int state;

  double next() {
    state = (state * 1103515245 + 12345) & 0x7fffffff;
    return state / 0x7fffffff;
  }

  /// Casi normal: suma de 4 uniformes, con media 0 y desviación 1.
  double gauss() => (next() + next() + next() + next() - 2) * 1.7320508075688772;
}

typedef CellFn = double Function(int day, int cell);
typedef OpticalFn = double Function(DateTime at, int day, int cell);

/// Sube [value] en [cells] desde el día [from] (relativo a la última pasada).
CellFn fill(double value, {int from = -12, List<int> cells = park}) =>
    (day, cell) => cells.contains(cell) && day >= from ? value : 0.0;

/// [value] en el parque hasta el día [until], y luego nada.
CellFn emptied(double value, {int until = -12}) => (day, cell) => park.contains(cell) && day < until ? value : 0.0;

/// Serie de radar: una pasada cada [step] días, con relieve fijo por celda,
/// tiempo distinto en cada pasada (todo el recuadro) y moteado.
List<SceneMeasure> radar(
  String siteId, {
  int seed = 1,
  int days = 180,
  int extra = 0,
  int step = 6,
  String track = 'asc:88',
  CellFn? metal,
  CellFn? db,
  double Function(int day)? weather,
}) {
  final rnd = Lcg(seed);
  final terrain = [for (var i = 0; i < ImintGrid.cells; i++) rnd.gauss() * 1.5];
  final out = <SceneMeasure>[];
  for (var d = -days; d <= extra; d += step) {
    final w = (weather?.call(d) ?? 0.0) + rnd.gauss() * 1.0;
    final main = <double?>[];
    final bright = <double?>[];
    final aux = <double?>[];
    for (var i = 0; i < ImintGrid.cells; i++) {
      final m = -8.0 + terrain[i] + w + rnd.gauss() * 0.3 + (db?.call(d, i) ?? 0.0);
      main.add(m);
      bright.add(math.max(0.0, 0.01 + rnd.gauss() * 0.003 + (metal?.call(d, i) ?? 0.0)));
      aux.add(m - 6 + rnd.gauss() * 0.3);
    }
    out.add(
      SceneMeasure(
        siteId: siteId,
        sceneId: 'S1_${track}_$d',
        at: last.add(Duration(days: d)),
        sensor: ImintSensor.s1,
        track: track,
        main: main,
        bright: bright,
        aux: aux,
      ),
    );
  }
  return out;
}

/// Serie óptica: una pasada cada [step] días; una de cada ocho, nublada.
List<SceneMeasure> optical(
  String siteId, {
  required OpticalFn ndvi,
  required OpticalFn soil,
  OpticalFn? texture,
  int seed = 2,
  int days = 420,
  int step = 5,
  DateTime? end,
  bool Function(int day)? snowy,
}) {
  final rnd = Lcg(seed);
  final lastDay = end ?? last;
  final out = <SceneMeasure>[];
  for (var d = -days; d <= 0; d += step) {
    final at = lastDay.add(Duration(days: d));
    final haze = rnd.gauss() * 0.02;
    final main = <double?>[];
    final bright = <double?>[];
    final aux = <double?>[];
    for (var i = 0; i < ImintGrid.cells; i++) {
      main.add(ndvi(at, d, i) + haze + rnd.gauss() * 0.02);
      bright.add(math.min(1.0, math.max(0.0, soil(at, d, i) + rnd.gauss() * 0.01)));
      aux.add((texture?.call(at, d, i) ?? 0.02) * (1 + rnd.gauss() * 0.05));
    }
    out.add(
      SceneMeasure(
        siteId: siteId,
        sceneId: 'S2_$d',
        at: at,
        sensor: ImintSensor.s2,
        cloud: d % 40 == 20 ? 0.8 : 0,
        snow: (snowy?.call(d) ?? false) ? 0.6 : 0,
        main: main,
        bright: bright,
        aux: aux,
      ),
    );
  }
  return out;
}

int dayOfYear(DateTime at) => at.difference(DateTime.utc(at.year)).inDays + 1;

/// Cultivo: verde de mayo a mediados de agosto; el resto, rastrojo.
double crop(DateTime at) {
  final d = dayOfYear(at);
  return d >= 120 && d < 230 ? 0.8 : 0.2;
}

/// Bosque caducifolio: más verde en verano (igual en todas sus celdas).
double forest(DateTime at) {
  final d = dayOfYear(at);
  return d >= 120 && d < 280 ? 0.8 : 0.55;
}

List<SceneMeasure> cleared({int days = 420, bool Function(int day)? snowy}) => optical(
  'ru-base',
  days: days,
  snowy: snowy,
  ndvi: (at, d, i) => clearCells.contains(i) && d >= -10 ? 0.15 : 0.75,
  soil: (at, d, i) => clearCells.contains(i) && d >= -10 ? 0.7 : 0.05,
);

final harvestEnd = DateTime.utc(2026, 10, 1);

List<SceneMeasure> harvest({required int days}) => optical(
  'ru-base',
  end: harvestEnd,
  days: days,
  ndvi: (at, d, i) => fields.contains(i) ? crop(at) : forest(at),
  soil: (at, d, i) => fields.contains(i) && crop(at) < 0.5 ? 0.6 : 0.05,
);

void main() {
  group('radar', () {
    test('un parque que se llena: vehiclesUp, con fecha, lugar y frase', () {
      final changes = ImintDetector.detect(ruBase, radar('ru-base', metal: fill(0.25), db: fill(6)), now: now);
      expect(changes, hasLength(1));
      final c = changes.single;
      expect(c.kind, ChangeKind.vehiclesUp);
      expect(c.sensor, ImintSensor.s1);
      expect(c.track, 'asc:88');
      expect(c.cells, park);
      expect(c.since, last.subtract(const Duration(days: 12)), reason: 'CUSUM: empieza en la pasada del día -12');
      expect(c.at, last);
      expect(c.areaHa, closeTo(156.25, 0.1));
      expect(
        c.summary,
        'Desde el 19/11 sube la señal de metal al noreste del recuadro '
        '(unas 160 ha, 3 pasadas de radar lo confirman).',
      );
      expect(c.measures['z']!, greaterThan(3));
      expect(c.measures['t']!, greaterThan(3));
      expect(c.measures['passes'], 3);
      expect(c.measures['cells'], 4);
      expect(c.measures['ha'], 156);
      expect(c.measures['metalPts']!, closeTo(25, 2));
      expect(c.measures['vvDb']!, closeTo(6, 1));
      expect(c.beforeScene, 'S1_asc:88_-18');
      expect(c.afterScene, 'S1_asc:88_0');
      expect(c.magnitude, greaterThan(3));
    });

    test('un parque que se vacía: vehiclesDown', () {
      final changes = ImintDetector.detect(ruBase, radar('ru-base', metal: emptied(0.25), db: emptied(6)), now: now);
      expect(changes, hasLength(1));
      expect(changes.single.kind, ChangeKind.vehiclesDown);
      expect(changes.single.cells, park);
      expect(changes.single.measures['z']!, lessThan(-3));
      expect(changes.single.summary, startsWith('Desde el 19/11 baja la señal de metal al noreste'));
    });

    test('en una instalación nueva, subir el radar es obra', () {
      final changes = ImintDetector.detect(ruCompound, radar('ru-base', metal: fill(0.25), db: fill(6)), now: now);
      expect(changes.single.kind, ChangeKind.construction);
    });

    test('un cambio de tiempo en todo el recuadro no salta', () {
      final series = radar(
        'ru-base',
        weather: (d) => d >= -12 ? -4.0 : 0.0,
        metal: (d, i) => d >= -12 ? 0.03 : 0.0,
      );
      expect(ImintDetector.detect(ruBase, series, now: now), isEmpty);
    });

    test('un solo pico ruidoso no salta', () {
      for (final day in [0, -6, -12]) {
        CellFn spike(double v) => (d, i) => park.contains(i) && d == day ? v : 0.0;
        final series = radar('ru-base', metal: spike(0.3), db: spike(8));
        expect(ImintDetector.detect(ruBase, series, now: now), isEmpty, reason: 'pico en el día $day');
      }
    });

    test('el ruido solo no salta', () {
      for (var seed = 1; seed <= 20; seed++) {
        expect(ImintDetector.detect(ruBase, radar('ru-base', seed: seed), now: now), isEmpty, reason: 'semilla $seed');
      }
    });

    test('una sola celda solo vale si el cambio es muy grande', () {
      final strong = ImintDetector.detect(ruBase, radar('ru-base', metal: fill(0.3, cells: [13])), now: now);
      expect(strong.single.cells, [13]);
      final weak = ImintDetector.detect(ruBase, radar('ru-base', metal: fill(0.045, cells: [13])), now: now);
      expect(weak, isEmpty);
    });

    test('un cambio visto en las 2 últimas pasadas también se detecta', () {
      final changes = ImintDetector.detect(
        ruBase,
        radar('ru-base', metal: fill(0.06, from: -6, cells: [13, 14])),
        now: now,
      );
      expect(changes, hasLength(1));
      expect(changes.single.cells, [13, 14]);
      expect(changes.single.since, last.subtract(const Duration(days: 6)));
      expect(changes.single.measures['passes'], 2);
    });

    test('dos órbitas que ven lo mismo suben la confianza', () {
      final alone = ImintDetector.detect(ruBase, radar('ru-base', metal: fill(0.25)), now: now).single;
      final both = ImintDetector.detect(ruBase, [
        ...radar('ru-base', metal: fill(0.25)),
        ...radar('ru-base', seed: 5, track: 'desc:131', metal: fill(0.2, from: -10)),
      ], now: now);
      expect(both, hasLength(2));
      expect({for (final c in both) c.track}, {'asc:88', 'desc:131'});
      for (final c in both) {
        expect(c.measures['agree'], 1);
      }
      final asc = both.firstWhere((c) => c.track == 'asc:88');
      expect(asc.confidence, greaterThan(alone.confidence));
      expect(asc.id, isNot(both.firstWhere((c) => c.track == 'desc:131').id));
    });

    test('series viejas, de otro sitio o del futuro no cuentan', () {
      final series = radar('ru-base', metal: fill(0.25));
      expect(ImintDetector.detect(ruBase, series, now: last.add(const Duration(days: 90))), isEmpty);
      final other = radar('otro', metal: fill(0.25));
      expect(ImintDetector.detect(ruBase, other, now: now), isEmpty);
      // Con la vuelta antes de que empiece el cambio, las pasadas posteriores no se miran.
      expect(ImintDetector.detect(ruBase, series, now: last.subtract(const Duration(days: 13))), isEmpty);
    });
  });

  group('óptico', () {
    test('un desbroce persistente: clearing, comparado con el año anterior', () {
      final changes = ImintDetector.detect(ruBase, cleared(), now: now);
      expect(changes, hasLength(1));
      final c = changes.single;
      expect(c.kind, ChangeKind.clearing);
      expect(c.sensor, ImintSensor.s2);
      expect(c.track, isNull);
      expect(c.cells, clearCells);
      expect(c.since, last.subtract(const Duration(days: 10)));
      expect(c.measures['ndvi']!, lessThan(-0.4));
      expect(c.measures['soilPts']!, greaterThan(40));
      expect(c.measures['soilPtsVsYear']!, greaterThan(40));
      expect(c.summary, contains('desaparece la vegetación al suroeste del recuadro'));
      expect(c.summary, contains('3 pasadas ópticas lo confirman'));
      expect(c.level, ChangeLevel.warning);
    });

    test('sin el año anterior, el óptico no pasa de vigilar', () {
      final c = ImintDetector.detect(ruBase, cleared(days: 150), now: now).single;
      expect(c.kind, ChangeKind.clearing);
      expect(c.confidence, lessThanOrEqualTo(0.6));
      expect(c.level, ChangeLevel.watch);
    });

    test('una obra en una explanada: construction', () {
      final series = optical(
        'ru-base',
        ndvi: (at, d, i) => works.contains(i) ? (d >= -10 ? 0.1 : 0.2) : 0.75,
        soil: (at, d, i) => works.contains(i) ? (d >= -10 ? 0.9 : 0.4) : 0.05,
        texture: (at, d, i) => works.contains(i) && d >= -10 ? 0.05 : 0.02,
      );
      final c = ImintDetector.detect(ruBase, series, now: now).single;
      expect(c.kind, ChangeKind.construction);
      expect(c.cells, works);
      expect(c.summary, contains('aparece suelo construido o removido en el centro del recuadro'));
      expect(c.measures['texturePct']!, greaterThan(50));
    });

    test('la cosecha de cada año no salta si se compara con el año anterior', () {
      expect(ImintDetector.detect(ruBase, harvest(days: 760), now: harvestEnd.add(const Duration(days: 1))), isEmpty);
      // Control: sin el año anterior sí saltaría, pero con confianza limitada.
      final blind = ImintDetector.detect(ruBase, harvest(days: 200), now: harvestEnd.add(const Duration(days: 1)));
      expect(blind.single.cells, fields);
      expect(blind.single.confidence, lessThanOrEqualTo(0.6));
    });

    test('las pasadas con nieve se descartan', () {
      expect(ImintDetector.detect(ruBase, cleared(snowy: (d) => d > -14), now: now), isEmpty);
    });

    test('el óptico tranquilo no salta', () {
      for (var seed = 1; seed <= 10; seed++) {
        final series = optical('ru-base', seed: seed, ndvi: (at, d, i) => 0.75, soil: (at, d, i) => 0.05);
        expect(ImintDetector.detect(ruBase, series, now: now), isEmpty, reason: 'semilla $seed');
      }
    });
  });

  group('id, fusión y niveles', () {
    test('el id es estable entre vueltas y la fusión conserva el inicio', () {
      final full = radar('ru-base', extra: 6, metal: fill(0.25), db: fill(6));
      final first = ImintDetector.detect(ruBase, full, now: now);
      final later = last.add(const Duration(days: 7));
      final second = ImintDetector.detect(ruBase, full, now: later);
      expect(first.single.id, second.single.id);
      expect(second.single.at, last.add(const Duration(days: 6)));
      expect(second.single.measures['passes'], 4);
      final merged = ImintDetector.merge(first, second, now: later);
      expect(merged, hasLength(1));
      expect(merged.single.id, first.single.id);
      expect(merged.single.since, first.single.since);
      expect(merged.single.at, second.single.at);
      expect(merged.single.summary, contains('4 pasadas de radar lo confirman'));
    });

    test('la fusión reconoce el mismo cambio aunque crezca una celda', () {
      SiteChange change(String id, List<int> cells, DateTime since, DateTime at, {ChangeKind kind = ChangeKind.vehiclesUp}) =>
          SiteChange(
            id: id,
            siteId: 'ru-base',
            kind: kind,
            level: ChangeLevel.watch,
            sensor: ImintSensor.s1,
            track: 'asc:88',
            since: since,
            at: at,
            cells: cells,
            areaHa: cells.length * 39.1,
            confidence: 0.6,
            summary: '',
            measures: const {'passes': 2, 'z': 5},
          );
      final known = [
        change('viejo', park, DateTime.utc(2026, 11, 1), DateTime.utc(2026, 11, 20)),
        change('otro', [60], DateTime.utc(2026, 10, 1), DateTime.utc(2026, 11, 10), kind: ChangeKind.clearing),
        change('antiguo', [5], DateTime.utc(2026, 6, 1), DateTime.utc(2026, 7, 1)),
      ];
      final fresh = [change('nuevo', [...park, 30], DateTime.utc(2026, 11, 19), DateTime.utc(2026, 12, 1))];
      final merged = ImintDetector.merge(known, fresh, now: now);
      expect([for (final c in merged) c.id], ['viejo', 'otro']);
      expect(merged.first.since, DateTime.utc(2026, 11, 1));
      expect(merged.first.at, DateTime.utc(2026, 12, 1));
      expect(merged.first.cells, [...park, 30]);
      expect(merged.first.summary, startsWith('Desde el 1/11 sube la señal de metal'));
    });

    test('el id depende del sitio, el tipo, la serie y las celdas', () {
      final a = ImintDetector.idFor('s', ChangeKind.vehiclesUp, 's1:asc:88', [22, 13, 14, 21]);
      expect(a, ImintDetector.idFor('s', ChangeKind.vehiclesUp, 's1:asc:88', park));
      expect(a, isNot(ImintDetector.idFor('s', ChangeKind.vehiclesDown, 's1:asc:88', park)));
      expect(a, isNot(ImintDetector.idFor('s', ChangeKind.vehiclesUp, 's1:desc:131', park)));
      expect(a, isNot(ImintDetector.idFor('s', ChangeKind.vehiclesUp, 's1:asc:88', [13, 14])));
      expect(a, isNot(ImintDetector.idFor('t', ChangeKind.vehiclesUp, 's1:asc:88', park)));
    });

    test('niveles: importante solo en el lado ruso o bielorruso', () {
      final ru = ImintDetector.detect(ruBase, radar('ru-base', metal: fill(0.25), db: fill(6)), now: now).single;
      final nato = ImintDetector.detect(natoBase, radar('ru-base', metal: fill(0.25), db: fill(6)), now: now).single;
      expect(ru.level, ChangeLevel.warning);
      expect(nato.level, ChangeLevel.watch);
      expect(nato.confidence, ru.confidence);
      expect(ru.confidence, greaterThanOrEqualTo(0.7));
      expect(ru.confidence, lessThanOrEqualTo(0.98));

      const port = ImintSite(
        id: 'p',
        name: 'Puerto',
        zone: ImintZone.kaliningrad,
        side: ImintSide.russia,
        kind: SiteKind.port,
        lat: 54.7,
        lon: 20.5,
      );
      expect(ImintDetector.levelFor(ruBase, 40, 0.8), ChangeLevel.warning);
      expect(ImintDetector.levelFor(ruBase, 5, 0.9), ChangeLevel.watch, reason: 'menos de 10 ha');
      expect(ImintDetector.levelFor(ruBase, 40, 0.65), ChangeLevel.watch);
      expect(ImintDetector.levelFor(ruBase, 40, 0.4), ChangeLevel.info);
      expect(ImintDetector.levelFor(natoBase, 400, 0.95), ChangeLevel.watch);
      expect(ImintDetector.levelFor(port, 400, 0.95), ChangeLevel.watch, reason: 'un puerto no es un sitio militar');
    });

    test('confianza: un cambio más débil y breve queda por debajo', () {
      final strong = ImintDetector.detect(ruBase, radar('ru-base', metal: fill(0.25), db: fill(6)), now: now).single;
      final weak = ImintDetector.detect(
        ruBase,
        radar('ru-base', metal: fill(0.06, from: -6, cells: [13, 14])),
        now: now,
      ).single;
      expect(weak.confidence, lessThan(strong.confidence));
      expect(weak.confidence, inInclusiveRange(0.5, 0.69));
      expect(weak.level, ChangeLevel.watch);
    });

    test('dónde: compuestos bien escritos', () {
      expect(ImintDetector.where(park), 'al noreste');
      expect(ImintDetector.where([0, 1, 8]), 'al noroeste');
      expect(ImintDetector.where([62, 63]), 'al sureste');
      expect(ImintDetector.where(clearCells), 'al suroeste');
      expect(ImintDetector.where([3, 4]), 'al norte');
      expect(ImintDetector.where([59, 60]), 'al sur');
      expect(ImintDetector.where([31, 39]), 'al este');
      expect(ImintDetector.where([24, 32]), 'al oeste');
      expect(ImintDetector.where(works), 'en el centro');
      expect(ImintDetector.where(const []), 'en el recuadro');
    });

    test('el área sale del tamaño de celda del recuadro', () {
      expect(ImintDetector.cellAreaHa(ruBase), closeTo(39.0625, 1e-9));
      const small = ImintSite(
        id: 's',
        name: 'S',
        zone: ImintZone.kola,
        side: ImintSide.russia,
        kind: SiteKind.base,
        lat: 69,
        lon: 33,
        halfKm: 2,
      );
      expect(ImintDetector.cellAreaHa(small), closeTo(25, 1e-9));
    });
  });

  group('serializar y leer', () {
    test('un cambio sale igual de su JSON', () {
      final c = ImintDetector.detect(ruBase, radar('ru-base', metal: fill(0.25), db: fill(6)), now: now).single;
      final back = SiteChange.fromJson(jsonDecode(jsonEncode(c.toJson())))!;
      expect(back.id, c.id);
      expect(back.siteId, c.siteId);
      expect(back.kind, c.kind);
      expect(back.level, c.level);
      expect(back.sensor, c.sensor);
      expect(back.track, c.track);
      expect(back.since, c.since);
      expect(back.at, c.at);
      expect(back.cells, c.cells);
      expect(back.areaHa, c.areaHa);
      expect(back.magnitude, c.magnitude);
      expect(back.confidence, c.confidence);
      expect(back.summary, c.summary);
      expect(back.beforeScene, c.beforeScene);
      expect(back.afterScene, c.afterScene);
      expect(back.beforeAt, c.beforeAt);
      expect(back.afterAt, c.afterAt);
      expect(back.measures, c.measures);
      expect(ImintDetector.summarize(back), c.summary);
    });

    test('las medidas guardadas en JSON dan el mismo cambio', () {
      final series = radar('ru-base', metal: fill(0.25), db: fill(6));
      final stored = [for (final m in series) SceneMeasure.fromJson(jsonDecode(jsonEncode(m.toJson())))!];
      final a = ImintDetector.detect(ruBase, series, now: now).single;
      final b = ImintDetector.detect(ruBase, stored, now: now).single;
      expect(b.id, a.id);
      expect(b.kind, a.kind);
      expect(b.since, a.since);
    });

    test('el catálogo ignora las entradas malas', () {
      final sites = ImintCatalog.parse({
        'sites': [
          ruBase.toJson(),
          {...ruBase.toJson(), 'name': 'Repetido'},
          {...natoBase.toJson(), 'id': 'sin-zona', 'zone': 'marte'},
          {...natoBase.toJson(), 'id': 'lat-texto', 'lat': 'norte'},
          {...natoBase.toJson(), 'id': 'lat-mala', 'lat': 200},
          {...natoBase.toJson(), 'id': 'sin-lado', 'side': null},
          {...natoBase.toJson(), 'id': 'recuadro-malo', 'halfKm': 0},
          {...natoBase.toJson(), 'id': 'fuentes-texto', 'sources': 'https://example.org'},
          'no soy un sitio',
          null,
          {...natoBase.toJson(), 'id': 'bien'},
        ],
      });
      expect([for (final s in sites) s.id], ['ru-base', 'bien']);
      expect(sites.first.name, 'Base de prueba');
      expect(ImintCatalog.parse([ruBase.toJson()]), hasLength(1));
      expect(ImintCatalog.parse('basura'), isEmpty);
      expect(ImintCatalog.parse(null), isEmpty);
    });
  });
}
