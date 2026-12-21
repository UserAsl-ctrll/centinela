import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:centinela/app/imint/network_kind.dart';
import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/imagery.dart';
import 'package:centinela/core/imint.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/watch.dart';
import 'package:centinela/modules/watch/imint/budget.dart';
import 'package:centinela/modules/watch/imint/imint_part.dart';
import 'package:centinela/modules/watch/imint/scenes.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:centinela/modules/watch/part.dart';
import 'package:centinela/modules/watch/store.dart';
import 'package:centinela/modules/watch/watch_module.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

final now = DateTime.utc(2026, 12, 21, 12);

const site = ImintSite(
  id: 'base-prueba',
  name: 'Base de prueba',
  zone: ImintZone.leningrad,
  side: ImintSide.russia,
  kind: SiteKind.base,
  lat: 58,
  lon: 30,
  why: 'Base pública de prueba.',
  sources: ['https://example.org/base'],
  priority: 1,
);

String catalog(List<ImintSite> sites) => jsonEncode({
  'sites': [for (final s in sites) s.toJson()],
});

/// Planetary Computer de prueba: el catálogo respeta las fechas pedidas, el
/// centro de las escenas ópticas está despejado y todas las teselas son
/// iguales (gris 4 opaco: vale como radar, como SCL «vegetación» y como NDVI).
class FakePc extends WatchNet {
  FakePc(this.features);
  final List<Map<String, Object?>> features;
  final requested = <Uri>[];

  static final Uint8List tile = () {
    final im = img.Image(width: 256, height: 256, numChannels: 2);
    for (var y = 0; y < 256; y++) {
      for (var x = 0; x < 256; x++) {
        im.setPixelRgba(x, y, 4, 4, 4, 255);
      }
    }
    return img.encodePng(im);
  }();

  int count(String part) => requested.where((u) => u.path.contains(part)).length;

  @override
  Future<Uint8List> bytes(Uri uri, {String accept = '*/*', Map<String, String> headers = const {}}) async {
    requested.add(uri);
    Uint8List json(Object o) => Uint8List.fromList(utf8.encode(jsonEncode(o)));
    if (uri.path.endsWith('/stac/v1/search')) {
      final range = uri.queryParameters['datetime']!.split('/');
      final from = DateTime.parse(range[0]), to = DateTime.parse(range[1]);
      bool inside(Map<String, Object?> f) {
        final t = DateTime.parse('${(f['properties']! as Map)['datetime']}');
        return !t.isBefore(from) && !t.isAfter(to);
      }

      return json({
        'type': 'FeatureCollection',
        'features': [
          for (final f in features)
            if (f['collection'] == uri.queryParameters['collections'] && inside(f)) f,
        ],
        'links': <Object>[],
      });
    }
    if (uri.path.contains('/item/point/')) {
      return json({
        'values': [4.0],
      });
    }
    if (uri.path.contains('/item/tiles/')) return tile;
    throw WatchNetError('Sin respuesta de prueba para $uri', status: 404);
  }
}

List<List<double>> ring(double s, double w, double n, double e) => [
  [w, s],
  [e, s],
  [e, n],
  [w, n],
  [w, s],
];

Map<String, Object?> radarScene(String id, DateTime t, String orbit, int rel, {bool half = false}) {
  final (s, w, n, e) = site.box;
  return {
    'id': id,
    'collection': PlanetaryComputer.radarCollection,
    'geometry': {
      'type': 'Polygon',
      'coordinates': [ring(s - 0.2, w - 0.2, n + 0.2, half ? site.lon : e + 0.2)],
    },
    'properties': {
      'datetime': t.toIso8601String(),
      'sar:instrument_mode': 'IW',
      'sar:polarizations': ['VV', 'VH'],
      'sat:orbit_state': orbit,
      'sat:relative_orbit': rel,
    },
  };
}

Map<String, Object?> opticalScene(String id, DateTime t, double cloud) {
  final (s, w, n, e) = site.box;
  return {
    'id': id,
    'collection': PlanetaryComputer.collection,
    'geometry': {
      'type': 'Polygon',
      'coordinates': [ring(s - 0.2, w - 0.2, n + 0.2, e + 0.2)],
    },
    'properties': {'datetime': t.toIso8601String(), 'eo:cloud_cover': cloud, 's2:processing_baseline': '05.11'},
  };
}

DateTime ago(int days, int hour) => DateTime.utc(now.year, now.month, now.day, hour).subtract(Duration(days: days));

/// 125 días de catálogo: dos pistas de radar que cubren todo el recuadro
/// cada 6 días, una que solo cubre la mitad y una pasada óptica cada 5 días.
List<Map<String, Object?>> scenes() => [
  for (var d = 125; d >= 1; d -= 6) radarScene('S1_88_$d', ago(d, 16), 'ascending', 88),
  for (var d = 122; d >= 1; d -= 6) radarScene('S1_131_$d', ago(d, 4), 'descending', 131),
  for (var d = 124; d >= 1; d -= 12) radarScene('S1_160_$d', ago(d, 16), 'ascending', 160, half: true),
  for (var d = 120; d >= 1; d -= 5) opticalScene('S2_$d', ago(d, 10), ((d * 37) % 70).toDouble()),
];

/// Generador determinista (el mismo que en las pruebas de la detección).
class Lcg {
  Lcg(this.state);
  int state;

  double next() {
    state = (state * 1103515245 + 12345) & 0x7fffffff;
    return state / 0x7fffffff;
  }

  double gauss() => (next() + next() + next() + next() - 2) * 1.7320508075688772;
}

/// Parque de vehículos al noreste que se llena en las 3 últimas pasadas.
const park = [13, 14, 21, 22];

List<SceneMeasure> filling(String siteId, DateTime last, {String track = 'asc:88'}) {
  final rnd = Lcg(1);
  final terrain = [for (var i = 0; i < ImintGrid.cells; i++) rnd.gauss() * 1.5];
  final out = <SceneMeasure>[];
  for (var d = -180; d <= 0; d += 6) {
    final w = rnd.gauss() * 1.0;
    final main = <double?>[], bright = <double?>[], aux = <double?>[];
    for (var i = 0; i < ImintGrid.cells; i++) {
      final full = park.contains(i) && d >= -12;
      final m = -8.0 + terrain[i] + w + rnd.gauss() * 0.3 + (full ? 6 : 0);
      main.add(m);
      bright.add(math.max(0.0, 0.01 + rnd.gauss() * 0.003 + (full ? 0.25 : 0)));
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

ImintExplanation explanation(String by, {bool cloud = false}) => ImintExplanation(
  before: 'Explanada vacía.',
  now: 'Explanada con ecos brillantes.',
  change: 'Más metal al noreste.',
  causes: const ['Vehículos aparcados', 'Contenedores'],
  cannotTell: 'Cuántos ni de quién.',
  confidence: ImintConfidence.medium,
  by: by,
  cloud: cloud,
);

class Harness {
  Harness(this.part, {WatchStore? store, WatchNet? net}) : store = store ?? WatchStore(), net = net ?? FakePc(scenes()) {
    board = Blackboard(bus);
    bus.all.listen(events.add);
    part.attach(WatchListenContext(bus: bus, readStore: () => this.store, net: this.net, now: () => clock));
  }

  final ImintPart part;
  final WatchStore store;
  final WatchNet net;
  final bus = EventBus();
  late final Blackboard board;
  final events = <AppEvent>[];
  final alerts = <IntelAlert>[];
  DateTime clock = now;

  FakePc get pc => net as FakePc;

  Future<void> settle() async {
    for (var i = 0; i < 3; i++) {
      await pumpEventQueue();
      await part.settled();
    }
  }

  Future<void> analyze() async {
    await part.analyze(
      WatchRun(now: clock, store: store, home: 'BE', board: board, publish: bus.publish, alert: alerts.add),
    );
    await settle();
  }

  /// Una vuelta del lote [batch] (los lotes salen del catálogo, al cargarlo).
  Future<List<Observation>> collect([int batch = 0]) async {
    await part.load(store);
    return part.collectors[batch].collect(CollectContext(net: net, now: clock, store: store, home: 'BE'));
  }

  Future<void> publish(AppEvent e) async {
    bus.publish(e);
    await settle();
  }

  List<T> all<T>() => events.whereType<T>().toList();
  T last<T>() => events.whereType<T>().last;
}

ImintPart newPart({
  List<ImintSite> sites = const [site],
  int maxPasses = 100,
  int mobileCap = ImintBudget.defaultCap,
  int wifiCap = ImintPart.defaultWifiCap,
  Future<bool> Function()? unmetered,
}) => ImintPart(
  load: (_) async => catalog(sites),
  maxPassesPerRound: maxPasses,
  workFor: const Duration(hours: 1),
  mobileCap: mobileCap,
  wifiCap: wifiCap,
  unmetered: unmetered,
);

void main() {
  group('catálogo y lotes', () {
    test('lotes de 8 sitios, de prioridad 1 primero, a ritmo lento', () async {
      final many = [
        for (var i = 0; i < 10; i++)
          ImintSite(
            id: 's$i',
            name: 'Sitio $i',
            zone: ImintZone.values[i % ImintZone.values.length],
            side: ImintSide.russia,
            kind: SiteKind.base,
            lat: 55 + i * 0.1,
            lon: 30,
            priority: i.isEven ? 2 : 1,
          ),
      ];
      final p = newPart(sites: many);
      await p.load(WatchStore());
      expect(p.collectors.map((c) => c.id), ['imint:1', 'imint:2']);
      expect(p.collectors.every((c) => c.speed == Speed.heavy && c.heavy), isTrue);
      expect(p.sites.take(5).every((s) => s.priority == 1), isTrue);
      expect(p.collectors.first.sources.single.name, contains('lote 1'));
    });

    test('sin catálogo no hace nada y lo dice', () async {
      final p = ImintPart(load: (_) async => throw Exception('no está'));
      final h = Harness(p);
      await h.analyze();
      expect(p.collectors, isEmpty);
      final b = h.last<ImintBoard>();
      expect(b.sites, isEmpty);
      expect(b.note, contains('Falta el catálogo'));
      expect(h.alerts, isEmpty);

      final empty = Harness(ImintPart(load: (_) async => ''));
      await empty.analyze();
      expect(empty.last<ImintBoard>().note, contains('vacío'));
    });
  });

  group('recoger', () {
    test('carga inicial repartida: 6 de referencia por pista y todo lo reciente', () async {
      final h = Harness(newPart());
      expect(await h.collect(), isEmpty, reason: 'no genera observaciones');
      final s = h.part.series(h.store, site.id);
      expect(s.keys.toSet(), {'s1:asc:88', 's1:desc:131', 's2'}, reason: 'dos pistas de radar (las que más cubren) y el óptico');
      final recentFrom = now.subtract(const Duration(days: 14));
      for (final e in s.entries) {
        final base = [for (final m in e.value) if (m.at.isBefore(recentFrom)) m];
        final recent = [for (final m in e.value) if (!m.at.isBefore(recentFrom)) m];
        expect(base, hasLength(6), reason: e.key);
        expect(recent, hasLength(2), reason: '${e.key}: todas las de los últimos 14 días');
        expect(base.first.at.isBefore(now.subtract(const Duration(days: 100))), isTrue, reason: e.key);
        expect(base.last.at.isAfter(now.subtract(const Duration(days: 34))), isTrue, reason: e.key);
        if (e.key.startsWith('s1')) {
          for (var i = 1; i < base.length; i++) {
            expect(base[i].at.difference(base[i - 1].at).inDays, greaterThanOrEqualTo(12), reason: e.key);
          }
        } else {
          // Óptico: una por tramo, la menos nublada.
          final step = const Duration(days: 106).inHours / 6;
          final slots = {for (final m in base) (m.at.difference(now.subtract(const Duration(days: 120))).inHours / step).floor()};
          expect(slots, hasLength(6));
        }
      }
      // Las medidas guardadas valen para detectar (misma serie, mismo sitio).
      expect(s['s1:asc:88']!.first.track, 'asc:88');
      expect(s['s1:asc:88']!.first.aux, hasLength(ImintGrid.cells), reason: 'con VH');

      await h.analyze();
      final b = h.last<ImintBoard>();
      final st = b.status[site.id]!;
      expect(st.scenes, 24);
      expect(st.lastS1, isNotNull);
      expect(st.lastS2, isNotNull);
      expect(st.note, isNull);
      expect(b.note, isNull);
      expect(b.usedToday, greaterThan(0));
      expect(b.budgetToday, ImintBudget.defaultCap);

      // Sin pasadas nuevas solo se mira el catálogo.
      final tiles = h.pc.count('/item/tiles/');
      h.clock = now.add(const Duration(hours: 6));
      await h.collect();
      expect(h.pc.count('/item/tiles/'), tiles);
      expect(h.part.series(h.store, site.id).values.expand((l) => l), hasLength(24));
    });

    test('el tope de pasadas por vuelta reparte la carga inicial', () async {
      final h = Harness(newPart(maxPasses: 4));
      await h.collect();
      expect(h.part.series(h.store, site.id).values.expand((l) => l), hasLength(4));
      await h.analyze();
      expect(h.last<ImintBoard>().status[site.id]!.note, 'Carga inicial: 4 de 24 pasadas medidas; sigue en la próxima vuelta.');
      expect(h.last<ImintBoard>().note, contains('Carga inicial: 0 de 1 sitios'));

      final searches = h.pc.count('/stac/');
      h.clock = now.add(const Duration(hours: 6));
      await h.collect();
      expect(h.pc.count('/stac/'), searches, reason: 'la cola guardada no vuelve a mirar el catálogo');
      expect(h.part.series(h.store, site.id).values.expand((l) => l), hasLength(8));
    });

    test('el tope de datos para y deja la nota', () async {
      final h = Harness(newPart(mobileCap: 2000));
      await h.collect();
      expect(h.pc.requested, hasLength(1), reason: 'tras el catálogo de radar ya no queda');
      await h.analyze();
      final b = h.last<ImintBoard>();
      expect(b.note, contains('Tope diario'));
      expect(b.status[site.id]!.note, contains('Tope diario'));
      expect(b.budgetToday, 2000);
      expect(b.usedToday, greaterThan(2000));
      await h.collect();
      expect(h.pc.requested, hasLength(1), reason: 'con el tope gastado no se pide nada');

      // Con wifi, el tope es el grande y sigue.
      final wifi = Harness(newPart(mobileCap: 2000, wifiCap: 50 * 1024 * 1024, unmetered: () async => true));
      await wifi.collect();
      await wifi.analyze();
      expect(wifi.last<ImintBoard>().budgetToday, 50 * 1024 * 1024);
      expect(wifi.last<ImintBoard>().note, isNull);
      expect(wifi.part.series(wifi.store, site.id), isNotEmpty);
    });

    test('red sin medir: wifi o cable sin datos móviles', () async {
      expect(NetworkKind.isUnmetered([ConnectivityResult.wifi]), isTrue);
      expect(NetworkKind.isUnmetered([ConnectivityResult.ethernet]), isTrue);
      expect(NetworkKind.isUnmetered([ConnectivityResult.mobile]), isFalse);
      expect(NetworkKind.isUnmetered([ConnectivityResult.wifi, ConnectivityResult.mobile]), isFalse);
      expect(NetworkKind.isUnmetered([ConnectivityResult.none]), isFalse);
      expect(await NetworkKind(check: () async => [ConnectivityResult.wifi]).unmetered(), isTrue);
      expect(await NetworkKind(check: () async => throw Exception('sin permiso')).unmetered(), isFalse);
    });

    test('reparto en el tiempo: la más cercana al centro de cada tramo', () {
      final from = DateTime.utc(2026, 1, 1);
      final passes = [
        for (var d = 0; d < 60; d += 3)
          ImintPass(sensor: ImintSensor.s1, at: from.add(Duration(days: d)), items: ['p$d'], track: 'asc:1'),
      ];
      final got = ImintPart.spread(passes, 3, from, from.add(const Duration(days: 60)));
      expect([for (final p in got) p.id], ['p9', 'p30', 'p51']);
      expect(ImintPart.spread(passes, 0, from, from), isEmpty);
      expect(ImintPart.spread(passes.take(2).toList(), 5, from, from), hasLength(2));
    });
  });

  group('analizar', () {
    late Harness h;
    late SiteChange change;

    setUp(() async {
      h = Harness(newPart());
      await h.part.load(h.store);
      h.part.putMeasures(h.store, site, filling(site.id, now.subtract(const Duration(days: 1))));
      await h.analyze();
      change = h.last<ImintBoard>().changes.single;
    });

    test('un cambio importante: alerta P1 en claro y explicación pedida sola', () async {
      expect(change.level, ChangeLevel.warning);
      expect(change.kind, ChangeKind.vehiclesUp);
      final a = h.alerts.single;
      expect(a.key, 'imint:${change.id}');
      expect(a.key, ImintPart.alertKey(change.id));
      expect(a.priority, IntelPriority.p1);
      expect(a.level, ChangeLevel.warning.index);
      expect(a.dimension, Dimension.imagery);
      expect(a.title, 'Más vehículos o material en Base de prueba');
      expect(a.what, contains('Leningrado y Pskov, lado Rusia'));
      expect(a.what, contains('Desde el'));
      expect(a.what, contains('al noreste'));
      expect(a.why.first, contains('Radar Sentinel-1 (órbita ascendente 88)'));
      expect(a.why.last, 'Por qué se vigila: Base pública de prueba.');
      expect(a.meaning, contains('no se puede saber cuántos vehículos'));
      expect(a.url, 'https://example.org/base');

      final r = h.all<ImintExplainRequest>().single;
      expect(r.id, ImintPart.requestId(change.id, cloud: false));
      expect(r.cloud, isFalse);
      expect(r.site.id, site.id);
      expect(r.change.id, change.id);
      expect(r.beforeLabel, startsWith('Radar · '));
      expect(r.afterLabel, startsWith('Radar · '));
      expect(r.before.take(4), [0x89, 0x50, 0x4e, 0x47], reason: 'PNG');
      expect(img.decodePng(Uint8List.fromList(r.after))!.width, greaterThan(0));

      // Briefing: en el bloque del flanco este, con su peso.
      final brief = h.last<BriefContribution>();
      expect(brief.part, 'imint');
      final item = brief.items.single;
      expect(item.section, BriefSection.eastFlank);
      expect(item.weight, greaterThan(0.6));
      expect(item.basis, [change.id]);
      expect(item.text, contains('Base de prueba'));

      // Otra vuelta: ni alerta repetida ni otra petición.
      await h.analyze();
      expect(h.alerts, hasLength(1));
      expect(h.all<ImintExplainRequest>(), hasLength(1));
    });

    test('ImintAsk prepara las imágenes y pide la explicación con el cloud pedido', () async {
      final tiles = h.pc.count('/item/tiles/');
      await h.publish(ImintAsk(source: 'pantalla', at: now, changeId: change.id, cloud: true));
      final r = h.all<ImintExplainRequest>().last;
      expect(r.cloud, isTrue);
      expect(r.id, '${change.id}#nube');
      expect(ImintPart.changeOf(r.id), change.id);
      expect(r.before, isNotEmpty);
      expect(h.pc.count('/item/tiles/'), tiles, reason: 'las imágenes del mismo cambio se reutilizan');

      await h.publish(ImintAsk(source: 'pantalla', at: now, changeId: 'no-existe'));
      final failed = h.last<ImintExplainResult>();
      expect(failed.id, 'no-existe#movil');
      expect(failed.explanation, isNull);
      expect(failed.failed, contains('ya no está'));
    });

    test('ImintAsk sin datos para las imágenes: resultado con el fallo en claro', () async {
      final broke = Harness(newPart(mobileCap: 1));
      await broke.part.load(broke.store);
      broke.part.putMeasures(broke.store, site, filling(site.id, now.subtract(const Duration(days: 1))));
      await broke.analyze();
      expect(broke.all<ImintExplainRequest>(), isEmpty, reason: 'sin datos, la automática espera');
      final id = broke.last<ImintBoard>().changes.single.id;
      // Gasta el día entero.
      ImintBudget(broke.store, cap: 1, clock: () => now).spend(10);
      await broke.publish(ImintAsk(source: 'pantalla', at: now, changeId: id));
      final r = broke.last<ImintExplainResult>();
      expect(r.failed, contains('Tope diario'));
      expect(r.explanation, isNull);
    });

    test('las explicaciones se guardan por cambio: una del móvil y una de la nube', () async {
      await h.publish(
        ImintExplainResult(source: 'ai', at: now, id: ImintPart.requestId(change.id, cloud: false), explanation: explanation('reglas')),
      );
      expect(h.last<ImintBoard>().explanations[change.id]!.map((x) => x.by), ['reglas']);

      await h.publish(
        ImintExplainResult(
          source: 'ai',
          at: now,
          id: ImintPart.requestId(change.id, cloud: false),
          explanation: explanation('gemma-4-e2b · prompt i1'),
        ),
      );
      expect(h.last<ImintBoard>().explanations[change.id]!.map((x) => x.by), ['gemma-4-e2b · prompt i1']);

      await h.publish(
        ImintExplainResult(
          source: 'imint_cloud',
          at: now,
          id: ImintPart.requestId(change.id, cloud: true),
          explanation: explanation('Gemini · prompt i1', cloud: true),
        ),
      );
      final list = h.last<ImintBoard>().explanations[change.id]!;
      expect([for (final x in list) (x.by, x.cloud)], [('gemma-4-e2b · prompt i1', false), ('Gemini · prompt i1', true)]);

      // Un fallo sin explicación o de un cambio que no existe no toca nada.
      await h.publish(ImintExplainResult(source: 'imint_cloud', at: now, id: '${change.id}#nube', failed: 'sin clave'));
      await h.publish(ImintExplainResult(source: 'ai', at: now, id: 'otro#movil', explanation: explanation('x')));
      expect(h.last<ImintBoard>().explanations.keys, [change.id]);
      expect(h.last<ImintBoard>().explanations[change.id], hasLength(2));
    });

    test('lo guardado sobrevive a guardar y leer', () async {
      await h.publish(
        ImintExplainResult(source: 'ai', at: now, id: '${change.id}#movil', explanation: explanation('reglas')),
      );
      final before = h.last<ImintBoard>();
      final stored = WatchStore.fromJson(jsonDecode(jsonEncode(h.store.toJson())));

      final again = Harness(newPart(), store: stored);
      again.clock = now.add(const Duration(hours: 1));
      await again.analyze();
      final b = again.last<ImintBoard>();
      expect([for (final c in b.changes) c.id], [for (final c in before.changes) c.id]);
      expect(b.changes.single.since, change.since);
      expect(b.changes.single.level, ChangeLevel.warning);
      expect(b.explanations[change.id]!.single.by, 'reglas');
      expect(b.status[site.id]!.scenes, before.status[site.id]!.scenes);
      expect(b.status[site.id]!.lastS1, before.status[site.id]!.lastS1);
      expect(again.alerts, isEmpty, reason: 'ya se avisó');
      expect(again.all<ImintExplainRequest>(), isEmpty, reason: 'ya está explicado');

      // Las series, con la precisión guardada.
      final a = h.part.series(h.store, site.id)['s1:asc:88']!;
      final c = again.part.series(stored, site.id)['s1:asc:88']!;
      expect(c, hasLength(a.length));
      for (var i = 0; i < a.length; i++) {
        expect(c[i].sceneId, a[i].sceneId);
        expect(c[i].at, a[i].at);
        for (var k = 0; k < ImintGrid.cells; k++) {
          expect(c[i].main[k]!, closeTo(a[i].main[k]!, 0.006));
          expect(c[i].bright[k]!, closeTo(a[i].bright[k]!, 0.00006));
        }
      }
    });
  });

  group('almacén', () {
    test('las medidas en JSON compacto: huecos, escalas y sensor', () {
      final m = SceneMeasure(
        siteId: 'x',
        sceneId: 'S2_1',
        at: DateTime.utc(2026, 12, 1, 10),
        sensor: ImintSensor.s2,
        valid: 0.75,
        cloud: 0.125,
        main: [0.71234, null, -0.2],
        bright: [0.05, 0.5, null],
        aux: [0.0123, 0.0456, 0.0789],
      );
      final j = jsonDecode(jsonEncode(ImintSeriesCodec.encode(m)));
      final back = ImintSeriesCodec.decode('x', m.seriesKey, j)!;
      expect(back.sensor, ImintSensor.s2);
      expect(back.track, isNull);
      expect(back.valid, 0.75);
      expect(back.cloud, 0.125);
      expect(back.main[0], closeTo(0.7123, 1e-4));
      expect(back.main[1], isNull);
      expect(back.bright[2], isNull);
      expect(back.aux[0], closeTo(0.0123, 1e-4));

      final r = SceneMeasure(
        siteId: 'x',
        sceneId: 'S1_1',
        at: DateTime.utc(2026, 12, 1, 4),
        sensor: ImintSensor.s1,
        track: 'desc:131',
        main: const [23.456, double.nan],
      );
      final rb = ImintSeriesCodec.decode('x', r.seriesKey, ImintSeriesCodec.encode(r))!;
      expect(rb.track, 'desc:131');
      expect(rb.main[0], closeTo(23.46, 1e-9));
      expect(rb.main[1], isNull);
      expect(rb.bright, isEmpty);
      expect(ImintPass.fromMeasure(rb).vh, isFalse);
      expect(ImintSeriesCodec.decode('x', 's2', {'i': 'a'}), isNull);
    });

    test('hasta 60 pasadas por serie', () {
      final p = newPart();
      final store = WatchStore();
      final long = [
        for (final m in filling(site.id, now))
          ...[m, SceneMeasure(siteId: site.id, sceneId: '${m.sceneId}b', at: m.at.subtract(const Duration(days: 3)), sensor: ImintSensor.s1, track: 'asc:88', main: m.main)],
      ];
      p.putMeasures(store, site, long);
      final s = p.series(store, site.id)['s1:asc:88']!;
      expect(s, hasLength(ImintPart.keepPerSeries));
      expect(s.last.at, now, reason: 'se quedan las más nuevas');
    });
  });

  test('el vigía engancha la parte al bus al arrancar', () async {
    final p = newPart();
    final m = WatchModule(parts: [p], net: FakePc(scenes()), autoStart: false);
    final host = ModuleHost(modules: [m], clock: () => now);
    final results = <ImintExplainResult>[];
    host.bus.on<ImintExplainResult>().listen(results.add);
    await host.startAll();
    await pumpEventQueue();
    expect(host.blackboard.latest<ImintBoard>(), isNotNull);
    host.bus.publish(ImintAsk(source: 'pantalla', at: now, changeId: 'nada', cloud: true));
    for (var i = 0; i < 3; i++) {
      await pumpEventQueue();
      await p.settled();
    }
    expect(results.single.id, 'nada#nube');
    expect(results.single.failed, isNotNull);
    await m.stop();
    host.bus.publish(ImintAsk(source: 'pantalla', at: now, changeId: 'otra'));
    await pumpEventQueue();
    await p.settled();
    expect(results, hasLength(1), reason: 'al parar se desengancha');
    await host.dispose();
  });
}
