import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:centinela/core/brain.dart';
import 'package:centinela/core/central.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/key_value_store.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/personal.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/core/situation_signals.dart';
import 'package:centinela/core/situations.dart';
import 'package:centinela/core/translate.dart';
import 'package:centinela/core/watch.dart';
import 'package:centinela/modules/brain/brain_module.dart';
import 'package:centinela/modules/brain/codec.dart';
import 'package:centinela/modules/brain/device.dart';
import 'package:centinela/modules/central/central_module.dart';
import 'package:centinela/modules/central/net.dart';
import 'package:centinela/modules/osint/share.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:centinela/modules/watch/part.dart';
import 'package:centinela/modules/watch/store.dart';
import 'package:centinela/modules/watch/watch_module.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/central/enviado.dart';

DateTime now = DateTime.utc(2026, 12, 31, 12);

/// La red de la central, con sus averías.
class _Net implements CentralNet {
  final files = <String, List<int>>{};
  final asked = <String>[];
  String? down;

  @override
  Future<List<int>> get(String name, {required int maxBytes}) async {
    asked.add(name);
    if (down case final why?) throw HttpException(why);
    return files[name] ?? (throw const HttpException('La central ha contestado 404.'));
  }

  /// Publica como lo hace el servidor.
  void publish(DateTime at, {Map<String, Object?> all = const {}, Map<String, Object?>? fresh, DateTime? since, Map<String, Object?> memory = const {}}) {
    CentralFile put(String name, Map<String, Object?> parts) {
      final b = CentralPack.close(parts);
      final sha = CentralPack.hash(b);
      final f = CentralFile(name: '$name-${sha.substring(0, 10)}.json.gz', size: b.length, sha256: sha, made: at);
      files[f.name] = b;
      return f;
    }

    files[CentralIndex.fileName] = utf8.encode(
      jsonEncode(
        CentralIndex(
          made: at,
          now: put('ahora', all),
          memory: put('memoria', memory),
          news: fresh == null ? null : put('novedades', fresh),
          since: since,
          sourcesOk: 457,
          sourcesTotal: 479,
          headlines: 4902,
          byAi: true,
          line: 'Hoy no tienes que hacer nada.',
        ).toJson(),
      ),
    );
  }
}

class _Share implements CentralShare {
  _Share(this.centralKey);
  @override
  final String centralKey;
  final got = <(Object?, bool)>[];
  @override
  Object? centralExport(DateTime now, {required bool memory}) => null;
  @override
  Future<void> centralImport(Object? json, DateTime made, {required bool memory}) async => got.add((json, memory));
}

class _Reader implements Collector {
  _Reader(this.id, {this.fail = false});
  @override
  final String id;
  bool fail;
  int calls = 0;

  /// Si está puesto, no contesta hasta que se complete.
  Completer<void>? slow;
  @override
  Speed get speed => Speed.fast;
  @override
  bool get heavy => false;
  @override
  List<IntelSource> get sources => const [];
  @override
  Future<List<Observation>> collect(CollectContext c) async {
    calls++;
    await slow?.future;
    if (fail) throw const WatchNetError('Error 403');
    c.store.bump('n:$id', c.now);
    return [
      Observation(id: '$id:1', sourceId: id, at: c.now, title: 'Росія завдала удару', lang: 'uk', url: 'https://x.org/$id', dimension: Dimension.world),
    ];
  }
}

class _Part implements WatchPart {
  _Part(this.collectors);
  @override
  final List<Collector> collectors;
  @override
  String get id => 'p';
  @override
  Future<void> analyze(WatchRun run) async {
    if (run.fresh.isEmpty) return;
    run.alert(IntelAlert(source: 'watch', at: run.now, key: 'k', priority: IntelPriority.p1, title: 'Aviso', what: 'Algo', why: const ['x'], level: 1));
  }
}

Future<(ModuleHost, WatchModule, List<AppEvent>)> _watch(List<Collector> c) async {
  final m = WatchModule(parts: [_Part(c)], autoStart: false, translator: Translator(engine: null));
  final h = ModuleHost(modules: [m], clock: () => now);
  final out = <AppEvent>[];
  h.bus.all.listen(out.add);
  await h.startAll();
  return (h, m, out);
}

void main() {
  setUp(() => now = DateTime.utc(2026, 12, 31, 12));

  group('el paquete', () {
    test('va y vuelve, y uno tocado no se abre', () {
      final b = CentralPack.close({'a': {'x': 'ñ'}});
      expect(CentralPack.open(b, sha256: CentralPack.hash(b)), {'a': {'x': 'ñ'}});
      expect(() => CentralPack.open([...b]..[12] ^= 1, sha256: CentralPack.hash(b)), throwsFormatException);
    });

    test('uno que al abrirse no cabe se corta', () {
      final b = gzip.encode(List.filled(CentralPack.maxOpen + 100000, 32));
      expect(() => CentralPack.open(b, sha256: CentralPack.hash(b)), throwsFormatException);
    });

    test('una portada rota o con un nombre raro no vale', () {
      expect(CentralIndex.parse('<html>'), isNull);
      expect(CentralIndex.parse('{"v":1}'), isNull);
      expect(CentralFile.fromJson({'n': '../../x', 'h': 'a', 'at': now.toIso8601String()}), isNull);
    });
  });

  group('recoger', () {
    late _Net net;
    late _Share a;
    late MemoryCentralDisk disk;
    late MemoryStore store;
    final said = <CentralState>[];

    Future<CentralModule> open({bool wifi = true}) async {
      final m = CentralModule(shares: [a], net: net, disk: disk, store: store, unmetered: () async => wifi, autoStart: false);
      final h = ModuleHost(modules: [m], clock: () => now);
      h.bus.on<CentralState>().listen(said.add);
      await h.startAll();
      return m;
    }

    setUp(() {
      net = _Net();
      a = _Share('a');
      disk = MemoryCentralDisk();
      store = MemoryStore();
      said.clear();
    });

    test('baja la memoria y lo de ahora una vez; sin novedades, solo la portada', () async {
      net.publish(now, all: {'a': 1}, memory: {'a': 'larga'});
      final m = await open();
      await m.check();
      expect(a.got, [(1, false), ('larga', true)], reason: 'primero, lo que se lee');
      await pumpEventQueue();
      expect(said.last.alive(now), isTrue);
      expect(said.last.sourcesOk, 457);
      net.asked.clear();
      await m.check();
      expect(net.asked, [CentralIndex.fileName]);
      expect(a.got, hasLength(2));
    });

    test('quien está al día baja solo las novedades; quien no, todo', () async {
      net.publish(now, all: {'a': 'todo'});
      final m = await open();
      await m.check();
      final first = now;
      now = now.add(const Duration(minutes: 20));
      net.publish(now, all: {'a': 'todo'}, fresh: {'a': 'poco'}, since: first);
      await m.check();
      expect(a.got.last, ('poco', false));
      now = now.add(const Duration(hours: 9));
      net.publish(now, all: {'a': 'entero'}, fresh: {'a': 'trozo'}, since: now.subtract(const Duration(hours: 3)));
      await m.check();
      expect(a.got.last, ('entero', false));
    });

    test('al volver a abrir, sin red, sale lo último', () async {
      net.publish(now, all: {'a': 'todo'}, memory: {'a': 'larga'});
      await (await open()).check();
      now = now.add(const Duration(minutes: 20));
      net.publish(now, all: {'a': 'x'}, fresh: {'a': 'poco'}, since: now.subtract(const Duration(minutes: 20)));
      final m = await open();
      await m.restore();
      await m.check();
      a.got.clear();
      net.down = 'Sin conexión con la central.';
      final again = await open();
      await again.restore();
      expect(a.got, [('larga', true), ('poco', false)]);
      await again.check();
      await pumpEventQueue();
      expect(said.last.problem, contains('Sin conexión'));
      expect(said.last.made, now);
    });

    test('un paquete dañado o uno viejo reenviado no entran', () async {
      net.publish(now, all: {'a': 'bueno'});
      final m = await open();
      await m.check();
      a.got.clear();
      net.publish(now.subtract(const Duration(hours: 5)), all: {'a': 'viejo'});
      await m.check();
      expect(a.got, isEmpty);
      now = now.add(const Duration(minutes: 20));
      net.publish(now, all: {'a': 'nuevo'});
      for (final k in net.files.keys.where((k) => k.startsWith('ahora')).toList()) {
        net.files[k] = [...net.files[k]!]..[14] ^= 3;
      }
      await m.check();
      expect(a.got, isEmpty);
      await pumpEventQueue();
      expect(said.last.problem, contains('distinto'));
      // Lleva tiempo sin nada bueno: el móvil sabe que tiene que leer él.
      now = now.add(const Duration(hours: 1));
      expect(said.last.alive(now), isFalse);
    });

    test('apagada no pregunta, y se recuerda', () async {
      net.publish(now, all: {'a': 1});
      final m = CentralModule(shares: [a], net: net, disk: disk, store: store, autoStart: false);
      final h = ModuleHost(modules: [m], clock: () => now);
      await h.startAll();
      h.bus.publish(CentralSwitch(source: 'ui', at: now, on: false));
      await pumpEventQueue();
      await m.check();
      expect(net.asked, isEmpty);
      await (await open()).check();
      expect(net.asked, isEmpty);
    });

    test('nadie espera a la central más de la cuenta', () async {
      final m = CentralModule(shares: [a], net: net, gatePatience: const Duration(milliseconds: 20), autoStart: false);
      await m.first();
    });
  });

  test('lo que leyó la central no se vuelve a pedir; lo que allí falla, sí; y si calla, todo', () async {
    final (_, server, _) = await _watch([_Reader('bien'), _Reader('mal', fail: true)]);
    await server.cycle();
    await pumpEventQueue();
    final packet = jsonDecode(jsonEncode(server.centralExport(now, memory: false)));

    final good = _Reader('bien'), bad = _Reader('mal');
    final (host, phone, out) = await _watch([good, bad]);
    now = now.add(const Duration(minutes: 5));
    await phone.centralImport(packet, now.subtract(const Duration(minutes: 5)), memory: false);
    expect(phone.store.observation('bien:1'), isNotNull);
    expect(phone.store.daily('n:bien', now, now), [1]);
    await phone.cycle();
    expect(good.calls, 0, reason: 'ya está leído');
    expect(bad.calls, 1, reason: 'allí falló: se lee desde aquí');

    // Lo que avisó la central suena una vez, por el mostrador de este móvil.
    await pumpEventQueue();
    expect(out.whereType<Alert>(), hasLength(1));
    await phone.centralImport(packet, now, memory: false);
    await pumpEventQueue();
    expect(out.whereType<Alert>(), hasLength(1));
    expect(phone.store.daily('n:bien', now, now), [1], reason: 'sumar dos veces no dobla la cuenta');

    // Una hora sin noticias de la central: el móvil lee él.
    now = now.add(const Duration(minutes: 61));
    await phone.cycle();
    expect(good.calls, 1);
    await host.stopAll();
  });

  test('la central entra a mitad de una vuelta y ahorra lo que queda', () async {
    final (_, server, _) = await _watch([for (var i = 0; i < 12; i++) _Reader('r$i')]);
    await server.cycle();
    final packet = jsonDecode(jsonEncode(server.centralExport(now, memory: false)));

    final readers = [for (var i = 0; i < 12; i++) _Reader('r$i')];
    final stuck = readers.first.slow = Completer<void>();
    final (host, phone, _) = await _watch(readers);
    final round = phone.cycle();
    await pumpEventQueue();
    final entered = phone.centralImport(packet, now, memory: false);
    await pumpEventQueue();
    expect(readers.last.calls, 0, reason: 'aún va por la primera tanda');
    stuck.complete();
    await entered;
    await round;
    expect(readers.last.calls, 0, reason: 'la central ya lo había leído');
    expect(phone.store.observation('r11:1'), isNotNull);
    await host.stopAll();
  });

  test('la central no reparte medios vetados ni los da por leídos', () {
    final s = WatchStore();
    Observation o(String id, String url) => Observation(id: id, sourceId: 'news:$id', at: now, title: 'Un titular cualquiera', url: url, dimension: Dimension.world);
    s.add([o('bbc', 'https://www.bbc.com/a'), o('tass', 'https://tass.com/politics/1'), o('ria', 'https://ria.ru/1')]);
    for (final id in ['news:bbc', 'news:tass', 'news:ria']) {
      s.health[id] = SourceHealth(sourceId: id, lastOk: now, lastTry: now);
    }
    s
      ..setPart('vigil', true)
      ..setPart('imint', {'x': 1})
      ..setPart('east', {'incidents': <Object>[]});
    final j = jsonDecode(jsonEncode(s.toCentral(now, memory: false))) as Map;
    expect([for (final x in j['obs'] as List) (x as Map)['id']], ['bbc']);
    expect((j['health'] as Map).keys, ['news:bbc']);
    expect((j['parts'] as Map).keys, ['east'], reason: 'lo de la persona no sale');
  });

  test('las traducciones de la central valen para lo que ya se tenía', () async {
    final (host, phone, _) = await _watch([_Reader('a')]);
    await phone.cycle();
    await phone.centralImport({
      'es': [
        TranslationEntry(original: 'Росія завдала удару', es: 'Rusia lanzó un ataque', lang: 'uk', via: TranslationVia.ai, at: now).toJson(),
      ],
    }, now, memory: false);
    expect(phone.store.observation('a:1')!.titleEs, 'Rusia lanzó un ataque');
    await host.stopAll();
  });

  test('traducir por tandas: lo que cuadra entra, lo raro no, y no se repite', () async {
    final (host, m, _) = await _watch([_Reader('a')]);
    await m.cycle();
    final sent = <List<String>>[];
    final r = await m.translate!.bulk((t) async {
      sent.add(t);
      return [for (final x in t) x.startsWith('Росія') ? 'Rusia lanzó un ataque' : ''];
    }, budget: const Duration(seconds: 5));
    expect((r.done, r.left), (1, 0));
    expect(sent, [
      ['Росія завдала удару'],
    ]);
    expect(m.store.observation('a:1')!.titleEs, 'Rusia lanzó un ataque');
    // Si el traductor falla, no se queda dando vueltas.
    final t = Translator(engine: null);
    expect(t.accept('Загинуло 23 людини', 'uk', 'Murieron 32 personas')!.doubtful, isTrue, reason: 'las cifras no cuadran');
    expect(t.accept('Загинуло 23 людини', 'uk', ''), isNull);
    await host.stopAll();
  });

  test('las situaciones: mandan las de la central y no se pierden las del móvil', () {
    SignalPiece p(String id, String title, {Set<String> states = const {}}) => SignalPiece(
      evidence: SituationEvidence(id: id, kind: EvidenceKind.press, origin: id, outlet: id, title: title, at: now, url: 'https://$id.org/1'),
      domain: SituationDomain.cyber,
      states: states,
    );
    final ctx = SituationContext(now: now);
    final server = SituationEngine()..build([p('a', 'Ransomware paraliza hospitales de Gante', states: {'BE'})], ctx);
    final phone = SituationEngine()
      ..build([p('a', 'Ransomware paraliza hospitales de Gante', states: {'BE'}), p('z', 'Portugal sufre un apagón de comunicaciones', states: {'PT'})], ctx);
    final theirs = jsonDecode(jsonEncode(server.toShare())) as Map;
    final mine = SituationEngine.without(jsonDecode(jsonEncode(phone.toJson())) as Map<String, Object?>, theirs);
    expect((theirs['g'] as List), hasLength(1));
    expect((mine['g']! as List), hasLength(1), reason: 'solo la que la central no tiene');
    final joined = SituationEngine()
      ..load(theirs)
      ..load(mine);
    expect(joined.length, 2);
  });

  test('el mundo va y vuelve, sin lo que depende de dónde estás', () {
    final item = WorldItem(id: 'i', feed: 'usgs', hazard: WorldHazard.values.first, level: WorldLevel.high, title: 'Terremoto', at: now);
    final s = WorldShare(
      world: {'usgs': (at: now, items: [item], baselines: const [])},
      slow: {
        'kev': (at: now, items: const [], baselines: const [WorldBaseline(indicatorId: 'k', name: 'n', unit: 'u', points: 3, needed: 9, latest: 2)]),
        'tension': (at: now, items: [item], baselines: const []),
        'cap': (at: now, items: [item], baselines: const []),
      },
      headlines: [WorldHeadline(title: 'T', url: 'https://a.org', at: now)],
      pulse: const WorldPulse(ratio: 1.4, level: WorldLevel.low, bars: [1, null, 2]),
      trends: const [SlowTrend(id: 'hicp', label: 'Inflación', value: 2.1, unit: '%', period: 'nov')],
      cycle: const [CycleCountry(code: 'BE', name: 'Bélgica', checks: [CycleCheck(label: 'Deuda', value: '105 %', stressed: true)])],
    );
    final j = jsonDecode(jsonEncode(s.toJson())) as Map;
    expect((j['slow'] as Map).keys, ['kev']);
    final back = WorldShare.fromJson(j);
    expect(jsonEncode(back.toJson()), jsonEncode(j));
    expect(back.world['usgs']!.items.single.title, 'Terremoto');
    expect(back.pulse!.bars, [1, null, 2]);
    expect(WorldShare.fromJson('nada').world, isEmpty);
    expect(WorldShare.fromJson({'world': {'usgs': {'at': 1, 'i': [{'id': 3}]}}}).world['usgs']!.items, isEmpty);
  });

  test('sin IA en el móvil, el análisis y el día salen con lo que pensó la central', () async {
    final brain = BrainModule(store: MemoryStore(), device: _Probe(), loadAsset: (_) async => '{}');
    final h = ModuleHost(modules: [brain], clock: () => now);
    final out = <AppEvent>[];
    h.bus.all.listen(out.add);
    await h.startAll();
    final s = Situation(
      id: 's1',
      title: 'Tensión en el Báltico',
      domain: SituationDomain.hybrid,
      tier: ActionTier.watch,
      firstAt: now,
      updatedAt: now,
      evidence: [SituationEvidence(id: 'e', kind: EvidenceKind.press, origin: 'o', outlet: 'o', title: 'Un cable cortado', at: now)],
    );
    h.bus.publish(SituationBoard(source: 'situation', at: now, situations: [s], read: 100, kept: 5));
    await pumpEventQueue();
    expect(out.whereType<SituationAnalysis>().last.byAi, isFalse);
    final a = SituationAnalysis(source: 'brain', at: now, situationId: 's1', situationVersion: 1, what: 'Se ha cortado un cable.', byAi: true);
    await brain.centralImport({
      'done': [BrainCodec.analysis(a)],
      'line': 'Hoy no tienes que hacer nada.',
      'day': [
        {'t': 'Se ha cortado un cable en el Báltico.', 'e': '', 's': 's1', 'at': now.toIso8601String(), 'n': 1},
      ],
    }, now, memory: false);
    await pumpEventQueue();
    final got = out.whereType<SituationAnalysis>().last;
    expect((got.what, got.source, got.byAi), ('Se ha cortado un cable.', 'central', true));
    expect(out.whereType<DayDigest>().last.happened.single.text, contains('Báltico'));
    expect(out.whereType<DayDigest>().last.line, 'Hoy no tienes que hacer nada.');
    // Al día siguiente ya no vale.
    now = now.add(const Duration(hours: 20));
    h.bus.publish(PersonalState(source: 'x', at: now, profile: const PersonalProfile()));
    h.bus.publish(SituationBoard(source: 'situation', at: now, situations: [s], read: 100, kept: 5));
    await pumpEventQueue();
    expect(out.whereType<DayDigest>().last.line, isNot('Hoy no tienes que hacer nada.'));
    await h.stopAll();
  });

  test('las novedades: solo lo que no se había publicado', () {
    final log = SentLog(File('x'), {}, []);
    Map<String, Object?> all(List<String> ids) => {
      'watch': {
        'obs': [for (final i in ids) {'id': i}],
        'es': <Object?>[],
        'health': {'h': 1},
      },
    };
    expect(log.since(now), isNull);
    log.note(all(['a', 'b']), now);
    final later = now.add(const Duration(minutes: 20));
    final since = log.since(later)!;
    expect(since, now);
    final got = log.only(all(['a', 'b', 'c']), since)['watch']! as Map;
    expect(got['obs'], [{'id': 'c'}]);
    expect(got['health'], {'h': 1});
    // Tras horas parada no hay novedades que valgan: se da todo.
    expect(log.since(now.add(const Duration(hours: 5))), isNull);
  });

  test('mientras la IA vuelve a pensar, se manda lo que ya había pensado', () async {
    final log = await ThoughtLog.load(File('no-existe'));
    Map<String, Object?> a(String id) => {'id': id, 'at': now.toIso8601String(), 'what': id};
    log.merge({'done': [a('s1'), a('s2')], 'line': 'Hoy nada.', 'day': [{'t': 'x'}]}, {'s1', 's2'}, now);
    // Se acaban de leer las noticias: la IA aún no ha dicho nada y s2 se cerró.
    final got = log.merge({'done': <Object?>[]}, {'s1'}, now.add(const Duration(minutes: 20)));
    expect([for (final x in got['done']! as List) (x as Map)['id']], ['s1']);
    expect(got['line'], 'Hoy nada.');
    // Horas después ya no vale.
    final late = log.merge({'done': <Object?>[]}, {'s1'}, now.add(const Duration(hours: 15)));
    expect(late['done'], isEmpty);
    expect(late.containsKey('day'), isFalse);
  });
}

class _Probe implements DeviceProbe {
  @override
  Future<DeviceFacts> read() async => const DeviceFacts(ramMb: 4000, freeMb: 10000, cores: 8);
}
