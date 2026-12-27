import 'dart:convert';

import 'package:centinela/core/ai.dart';
import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/brain.dart';
import 'package:centinela/core/brain_work.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/key_value_store.dart';
import 'package:centinela/core/module.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/modules/brain/brain_module.dart';
import 'package:centinela/modules/brain/codec.dart';
import 'package:centinela/modules/brain/device.dart';
import 'package:centinela/modules/brain/net.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeProbe implements DeviceProbe {
  DeviceFacts facts = const DeviceFacts(ramMb: 7300, freeMb: 60000, cores: 8);
  @override
  Future<DeviceFacts> read() async => facts;
}

class FakeNet implements BrainNet {
  FakeNet([this.pages = const {}]);
  final Map<String, String> pages;
  final asked = <Uri>[];
  @override
  Future<({String text, Uri url, int bytes})> get(Uri uri, {Map<String, String> headers = const {}, String accept = '*/*', int maxBytes = 0}) async {
    BrainNet.guard(uri);
    asked.add(uri);
    for (final e in pages.entries) {
      if ('$uri'.startsWith(e.key)) return (text: e.value, url: uri, bytes: e.value.length);
    }
    throw const BrainNetError('Error 404', status: 404);
  }
}

class Rig {
  Rig({KeyValueStore? store, FakeNet? net, this.wifi = true}) : store = store ?? MemoryStore(), net = net ?? FakeNet();
  final KeyValueStore store;
  final FakeNet net;
  bool wifi;
  final probe = FakeProbe();
  final bus = EventBus();
  late final board = Blackboard(bus);
  final mode = ValueNotifier(EnergyMode.patrol);
  var now = DateTime(2026, 12, 23, 9);
  final seen = <AppEvent>[];
  late final BrainModule m = BrainModule(
    store: store,
    device: probe,
    net: net,
    unmetered: () async => wifi,
    loadAsset: (_) async => '{"actors":[]}',
    every: const Duration(days: 1),
    gdeltGap: Duration.zero,
  );

  Future<void> start() async {
    board;
    bus.all.listen(seen.add);
    await m.start(ModuleContext(bus: bus, blackboard: board, energyMode: mode, clock: () => now));
    await settle();
  }

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));
  Iterable<T> all<T>() => seen.whereType<T>();

  void ai(Map<String, AiModelState> models, {bool supported = true}) => bus.publish(
    AiState(
      source: 'ai',
      at: now,
      supported: supported,
      models: models,
      active: {
        for (final e in models.entries)
          if (e.value.status == AiModelStatus.ready)
            if (e.key == BrainPlan.strong) AiTask.intel: e.key else AiCatalog.byId(e.key)!.task: e.key,
      },
    ),
  );

  void battery(int level, {bool charging = false}) => bus.publish(BatteryStatus(source: 'e', at: now, level: level, charging: charging));

  /// Contesta como un modelo sencillo.
  void answer() => bus.on<AiTextRequest>().listen((r) {
    final text = r.system.contains('Resumes el día')
        ? '{"line":"Un día sin sobresaltos para quien vive en Bélgica","items":[]}'
        : r.system.contains('quién afirma')
        ? jsonEncode({'claims': [{'who': 'hecho', 'says': 'El cable del norte está cortado', 'denies': false, 'quote': 'cable del norte cortado'}]})
        : r.system.contains('Explicas')
        ? jsonEncode({'what': 'El cable del norte está cortado, según la prensa.', 'matters': 'No te afecta por ahora.', 'next': ['Que se repare en unos días']})
        : r.system.contains('Contestas')
        ? jsonEncode({'answer': 'Según las fuentes, el cable del norte está cortado.'})
        : '{"bad":[]}';
    bus.publish(AiTextResult(source: 'ai', at: now, requestId: r.id, text: text));
  });
}

const ready = AiModelState(status: AiModelStatus.ready);
const absent = AiModelState(status: AiModelStatus.absent);
const both = {BrainPlan.strong: ready, 'embeddinggemma-270m': ready};

Situation sit(DateTime at, {ActionTier tier = ActionTier.watch, int version = 1}) => Situation(
  id: 's1',
  title: 'Un cable del norte cortado',
  domain: SituationDomain.hybrid,
  tier: tier,
  firstAt: at,
  updatedAt: at,
  version: version,
  evidence: [SituationEvidence(id: 'e1', kind: EvidenceKind.press, origin: 'afp', title: 'Un cable del norte cortado', at: at)],
);
SituationBoard boardOf(DateTime at, List<Situation> s) => SituationBoard(source: 'sit', at: at, situations: s, read: 90);

void main() {
  group('qué se instala', () {
    test('según memoria, espacio y procesador', () {
      BrainPlan p(int ram, int free, {int cores = 8, bool arm = true}) => BrainPlan.choose(DeviceFacts(ramMb: ram, freeMb: free, cores: cores, arm64: arm));
      expect(p(7300, 60000).writer!.id, BrainPlan.strong);
      expect(p(5500, 60000).writer, isNull);
      expect(p(3700, 60000).writer, isNull, reason: 'con poca memoria, los análisis salen de reglas');
      expect(p(3700, 60000).models.single.id, BrainPlan.embeddings);
      expect(p(7300, 2500).problem, contains('Falta espacio'));
      expect(p(7300, 500).problem, contains('Libera'.toLowerCase()));
      expect(p(1900, 60000).problem, contains('poca memoria'));
      expect(p(7300, 60000, arm: false).problem, contains('procesador'));
      for (final m in p(7300, 60000).models) {
        expect(m.available, isTrue);
      }
    });
  });

  test('activar descarga todo de seguido, con un solo progreso y sin nombres', () async {
    final r = Rig();
    await r.start();
    r.ai({BrainPlan.strong: absent, 'embeddinggemma-270m': absent});
    await r.settle();
    expect(r.all<BrainState>().last.phase, BrainPhase.off);
    expect(r.all<BrainState>().last.downloadBytes, greaterThan(2000000000));
    r.bus.publish(BrainActivate(source: 'ui', at: r.now));
    await r.settle();
    expect(r.all<AiInstallRequest>().single.modelId, 'embeddinggemma-270m');
    r.ai({BrainPlan.strong: absent, 'embeddinggemma-270m': const AiModelState(status: AiModelStatus.downloading, progress: 50)});
    await r.settle();
    r.ai({BrainPlan.strong: absent, 'embeddinggemma-270m': ready});
    await r.settle();
    expect(r.all<AiInstallRequest>().last.modelId, BrainPlan.strong);
    r.ai({BrainPlan.strong: const AiModelState(status: AiModelStatus.downloading, progress: 50), 'embeddinggemma-270m': ready});
    await r.settle();
    expect(r.all<BrainState>().last.progress, inInclusiveRange(50, 60));
    r.ai(both);
    await r.settle();
    expect(r.all<BrainState>().last.phase, BrainPhase.ready);
    final progress = [for (final s in r.all<BrainState>()) if (s.phase == BrainPhase.downloading) s.progress];
    expect(progress, [...progress]..sort(), reason: 'nunca va hacia atrás');
    for (final s in r.all<BrainState>()) {
      expect(s.line.toLowerCase(), isNot(matches('qwen|gemma|modelo|token')));
    }
    await r.m.stop();
  });

  test('si se corta la descarga lo dice claro y sigue sola', () async {
    final r = Rig();
    await r.start();
    r.ai({BrainPlan.strong: absent, 'embeddinggemma-270m': ready});
    await r.settle();
    r.bus.publish(BrainActivate(source: 'ui', at: r.now));
    await r.settle();
    r.ai({BrainPlan.strong: const AiModelState(status: AiModelStatus.error, error: 'SocketException: Connection reset'), 'embeddinggemma-270m': ready});
    await r.settle();
    expect(r.all<BrainState>().last.phase, BrainPhase.failed);
    expect(r.all<BrainState>().last.line, contains('Sigue sola'));
    expect(r.all<AiInstallRequest>(), hasLength(1));
    r.now = r.now.add(const Duration(minutes: 2));
    await r.m.tick();
    await r.settle();
    expect(r.all<AiInstallRequest>(), hasLength(2));
    await r.m.stop();
  });

  test('sin wifi no gasta datos si no se le ha dicho', () async {
    final r = Rig(wifi: false);
    await r.start();
    r.ai({BrainPlan.strong: absent, 'embeddinggemma-270m': absent});
    r.bus.publish(BrainActivate(source: 'ui', at: r.now));
    await r.settle();
    expect(r.all<AiInstallRequest>(), isEmpty);
    expect(r.all<BrainState>().last.line, contains('wifi'));
    r.bus.publish(BrainActivate(source: 'ui', at: r.now, onMobileData: true));
    await r.settle();
    expect(r.all<AiInstallRequest>(), hasLength(1));
    await r.m.stop();
  });

  test('sin IA sale igual: análisis y día por reglas', () async {
    final r = Rig();
    await r.start();
    r.bus.publish(boardOf(r.now, [sit(r.now)]));
    await r.settle();
    expect(r.all<SituationAnalysis>().single.byAi, isFalse);
    expect(r.all<DayDigest>().single.byAi, isFalse);
    expect(r.all<AiTextRequest>(), isEmpty);
    await r.m.stop();
  });

  test('con IA: primero las reglas, luego el análisis y el día', () async {
    final r = Rig();
    r.answer();
    await r.start();
    r.ai(both);
    r.battery(80, charging: true);
    r.bus.publish(BrainActivate(source: 'ui', at: r.now));
    await r.settle();
    r.bus.publish(boardOf(r.now, [sit(r.now)]));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect([for (final a in r.all<SituationAnalysis>()) a.byAi], [false, true]);
    expect([for (final d in r.all<DayDigest>()) d.byAi], [false, true]);
    // Otra versión sin pruebas nuevas no gasta más IA ni pisa el análisis.
    final n = r.all<AiTextRequest>().length;
    r.bus.publish(boardOf(r.now, [sit(r.now, version: 2)]));
    await r.settle();
    expect(r.all<AiTextRequest>(), hasLength(n));
    expect(r.all<SituationAnalysis>(), hasLength(2));
    // Nunca avisa.
    expect(r.all<Alert>(), isEmpty);
    await r.m.stop();
    // Al volver a abrir, lo pensado sigue ahí.
    final again = Rig(store: r.store);
    await again.start();
    expect(again.all<SituationAnalysis>().single.byAi, isTrue);
    await again.m.stop();
  });

  test('descansa con poca batería, calor o ahorro; sin wifi solo lo urgente', () async {
    final r = Rig(wifi: false);
    r.answer();
    await r.start();
    r.ai(both);
    r.battery(15);
    r.bus.publish(BrainActivate(source: 'ui', at: r.now));
    r.bus.publish(boardOf(r.now, [sit(r.now, tier: ActionTier.act)]));
    await r.settle();
    expect(r.all<AiTextRequest>(), isEmpty);
    expect(r.all<BrainState>().last.line, contains('batería'));
    r.battery(60);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(r.all<SituationAnalysis>().last.byAi, isTrue, reason: 'lo urgente, siempre');
    await r.m.stop();

    final q = Rig(wifi: false);
    q.answer();
    await q.start();
    q.ai(both);
    q.battery(60);
    q.bus.publish(BrainActivate(source: 'ui', at: q.now));
    q.bus.publish(boardOf(q.now, [sit(q.now)]));
    await q.settle();
    expect(q.all<AiTextRequest>(), isEmpty);
    expect(q.all<BrainState>().last.phase, BrainPhase.paused);
    q.probe.facts = const DeviceFacts(ramMb: 7300, freeMb: 60000, cores: 8, hot: true);
    q.wifi = true;
    await q.m.tick();
    await q.settle();
    expect(q.all<BrainState>().last.line, contains('caliente'));
    expect(q.all<AiTextRequest>(), isEmpty);
    await q.m.stop();
  });

  group('buscar', () {
    final wiki = jsonEncode({
      'query': {
        'pages': {
          '1': {'pageid': 1, 'title': 'Cable del Báltico', 'extract': 'El cable del norte cortado en diciembre une dos países del Báltico. ${'La reparación tarda semanas. ' * 4}', 'fullurl': 'https://es.wikipedia.org/wiki/Cable'},
        },
      },
    });

    test('sin IA enseña lo encontrado y qué buscó', () async {
      final net = FakeNet({'https://es.wikipedia.org/w/api.php': wiki});
      final r = Rig(net: net);
      await r.start();
      r.bus.publish(ResearchRequest(source: 'ui', at: r.now, id: 'q', question: '¿Qué pasa con el cable del Báltico?'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final out = r.all<ResearchResult>().last;
      expect(out.working, isFalse);
      expect(out.queries.join(), contains('Wikipedia'));
      expect(out.evidence.single.url, contains('wikipedia'));
      expect(out.answer, contains('Sin la inteligencia'));
      await r.m.stop();
    });

    test('sin red lo dice, no se inventa nada', () async {
      final r = Rig();
      await r.start();
      r.bus.publish(ResearchRequest(source: 'ui', at: r.now, id: 'q', question: '¿Qué pasa con el cable del Báltico?'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(r.all<ResearchResult>().last.failed, contains('No se pudo buscar'));
      await r.m.stop();
    });
  });

  test('un análisis guardado vuelve igual', () {
    final a = SituationAnalysis(
      source: 'brain', at: DateTime(2026), situationId: 's', situationVersion: 3, what: 'Qué', byAi: true, //
      agreed: const [Finding(text: 'A', standing: ClaimStanding.proven, evidence: ['e'], why: 'w')],
      versions: const [SideVersion(side: 'X', says: 'dice', claims: [Finding(text: 'B', standing: ClaimStanding.unproven)])],
      gaps: const ['g'], unverified: const ['u'], next: const ['n'],
    );
    final b = BrainCodec.asAnalysis(jsonDecode(jsonEncode(BrainCodec.analysis(a))))!;
    expect(jsonEncode(BrainCodec.analysis(b)), jsonEncode(BrainCodec.analysis(a)));
    expect(b.agreed.single.standing, ClaimStanding.proven);
  });
}
