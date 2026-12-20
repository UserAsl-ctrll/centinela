import 'dart:async';

import 'package:centinela/core/ai.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/personal.dart';
import 'package:centinela/core/search.dart';
import 'package:centinela/core/tension.dart';
import 'package:centinela/modules/ai/ai_module.dart';
import 'package:centinela/modules/ai/intel_prompt.dart';
import 'package:centinela/modules/ai/runtime.dart';
import 'package:centinela/modules/ai/vector_cache.dart';
import 'package:centinela/modules/osint/engine/impact.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 19, 21);

/// Motor falso: instala al momento y contesta un texto fijo.
class FakeRuntime implements AiRuntime {
  FakeRuntime({this.unsupported = false});
  final bool unsupported;
  final installed = <String>{};
  final prompts = <String>[];
  var answer =
      'SITUACIÓN: En Irán se cruzan evacuaciones y cielo cerrado [E1]. POR QUÉ IMPORTA: la energía puede encarecerse [E2], '
      'hasta un 45 % según algunos. VIGILAR: si más gobiernos evacuan [E1]. QUÉ HACER: revisa tu reserva de agua.';
  int unloads = 0;

  @override
  Future<void> init() async {
    if (unsupported) throw const AiUnsupported('Procesador sin soporte');
  }

  @override
  Future<bool> isInstalled(String modelId) async => installed.contains(modelId);

  @override
  Stream<int> install(String modelId) async* {
    for (final p in [0, 1, 30, 60, 100]) {
      yield p;
    }
    installed.add(modelId);
  }

  @override
  Future<void> remove(String modelId) async => installed.remove(modelId);

  @override
  Stream<String> generate(String modelId, {required String system, required String prompt, int maxOutputTokens = 600}) async* {
    prompts.add(prompt);
    for (final w in answer.split(' ')) {
      yield '$w ';
    }
  }

  /// Vectores de juguete: cada dimensión es un "concepto" con sus sinónimos,
  /// para comprobar que se encuentra lo que dice lo mismo con otras palabras.
  static const concepts = [
    {'garganta', 'tos', 'arde', 'picor'},
    {'agua', 'potable', 'beber', 'hervir'},
    {'humo', 'incendio', 'fuego'},
  ];
  var embedCalls = 0;
  var embedded = 0;

  @override
  Future<List<List<double>>> embed(String modelId, List<String> texts, {required bool query}) async {
    embedCalls++;
    if (!query) embedded += texts.length;
    return [
      for (final t in texts)
        [
          for (final c in concepts) c.where((w) => t.toLowerCase().contains(w)).length.toDouble(),
          0.01,
        ],
    ];
  }

  @override
  Future<void> unload() async => unloads++;
}

WorldSnapshot world({String hyp = 'escalation', Likelihood l = Likelihood.likely}) => WorldSnapshot(
  source: 'osint',
  at: now,
  items: const [],
  feeds: const [],
  index: 40,
  trend: WorldTrend.steady,
  checkedAt: now,
  home: (code: 'BE', name: 'Bélgica'),
  hypotheses: [
    WorldHypothesisSet(
      country: 'IR',
      countryName: 'Irán',
      signals: const {SignalKind.evacuation, SignalKind.airspace},
      hypotheses: [
        WorldHypothesis(
          id: hyp,
          title: 'Escalada armada en las próximas semanas',
          mechanism: '',
          likelihood: l,
          missing: const ['Más gobiernos evacuando.'],
          refutedBy: const ['Vuelven los vuelos.'],
        ),
      ],
    ),
  ],
  impacts: Impact.simulate('gulf_crisis', 1, 'BE'),
);

void main() {
  group('evidencia y comprobación', () {
    test('la evidencia numera hipótesis, impacto, tensión y perfil', () {
      final ev = IntelPrompt.evidence(
        world: world(),
        tension: TensionReport(
          source: 'osint',
          at: now,
          country: 'BE',
          countryName: 'Bélgica',
          level: 2,
          score: 0.3,
          stage: TensionStage.calls,
          headline: 'Se están convocando protestas en Bélgica',
          places: const {'Gare du Nord': 4},
        ),
        profile: const PersonalProfile(deps: {Dependency.remoteWork}),
      );
      expect(ev.first.ref, 'E1');
      expect(ev.first.text, contains('Irán'));
      expect(ev.first.text, contains('Lo descartaría: Vuelven los vuelos.'));
      expect(ev.map((e) => e.text).join('\n'), contains('Impacto en Bélgica · Energía'));
      expect(ev.map((e) => e.text).join('\n'), contains('peldaño «Convocatorias»'));
      expect(ev.last.text, contains('trabajo por internet'));
      final prompt = IntelPrompt.user(ev, 'Bélgica');
      expect(prompt, contains('[E1] Irán'));
      expect(prompt, contains('QUÉ HACER:'));
    });

    test('separa las cuatro secciones aunque vengan con adornos', () {
      final s = IntelPrompt.sections('**Situación:** calma. \n## Por qué importa: nada.\nVigilar: el tren.\nQué hacer: nada especial.');
      expect(s, {'situation': 'calma.', 'why': 'nada.', 'watch': 'el tren.', 'doNow': 'nada especial.'});
      expect(IntelPrompt.sections('texto suelto')['situation'], '');
    });

    test('marca las cifras que no están en la evidencia', () {
      const ev = [AiEvidence(ref: 'E1', text: 'Tensión 2 de 4; 18 publicaciones; precio 120,5 €')];
      expect(IntelPrompt.unverified('Hay 18 publicaciones [E1] y el precio es 120.5; subirá un 45 % en 3 días.', ev), ['45']);
    });
  });

  group('módulo de IA', () {
    late FakeRuntime rt;
    late ModuleHost host;
    late List<AiBrief> briefs;
    late AiModule m;

    Future<void> boot({FakeRuntime? runtime, VectorCache? cache}) async {
      rt = runtime ?? FakeRuntime();
      m = AiModule(runtime: rt, vectors: cache, autoEvery: const Duration(hours: 3));
      host = ModuleHost(modules: [m], clock: () => now);
      briefs = [];
      host.bus.on<AiBrief>().listen(briefs.add);
      await host.startAll();
      await pumpEventQueue();
    }

    tearDown(() => host.dispose());

    test('sin modelo: lo dice y no explica nada', () async {
      await boot();
      final st = host.blackboard.latest<AiState>()!;
      expect(st.supported, isTrue);
      expect(st.active, isEmpty);
      expect(st.of('qwen3.5-2b').status, AiModelStatus.absent);
      host.bus.publish(AiBriefRequest(source: 'ui', at: now));
      await pumpEventQueue();
      expect(briefs.single.failed, contains('descarga un modelo'));
    });

    test('descarga, elige el modelo y explica con evidencia, citas y cifras sin verificar', () async {
      await boot();
      host.bus.publish(AiInstallRequest(source: 'ui', at: now, modelId: 'qwen3.5-2b'));
      await pumpEventQueue();
      final st = host.blackboard.latest<AiState>()!;
      expect(st.of('qwen3.5-2b').status, AiModelStatus.ready);
      expect(st.active[AiTask.intel], 'qwen3.5-2b');

      host.bus.publish(world());
      await pumpEventQueue();
      final b = briefs.single;
      expect(b.failed, isNull);
      expect(b.situation, contains('Irán'));
      expect(b.why, contains('energía'));
      expect(b.watch, contains('gobiernos'));
      expect(b.doNow, contains('agua'));
      expect(b.unverified, ['45']);
      expect(b.evidence.first.ref, 'E1');
      expect(rt.prompts.single, contains('[E1]'));
      expect(rt.unloads, greaterThanOrEqualTo(1), reason: 'libera la memoria al terminar');
      expect(host.blackboard.latest<AiState>()!.of('qwen3.5-2b').status, AiModelStatus.ready);
    });

    test('no repite si nada cambia, ni antes de tiempo, ni en ahorro; a petición, siempre', () async {
      await boot(runtime: FakeRuntime()..installed.add('qwen3.5-2b'));
      host.bus.publish(world());
      await pumpEventQueue();
      expect(briefs, hasLength(1));
      host.bus.publish(world(l: Likelihood.veryLikely)); // cambia, pero antes de 3 h
      await pumpEventQueue();
      expect(briefs, hasLength(1));
      host.bus.publish(AiBriefRequest(source: 'ui', at: now));
      await pumpEventQueue();
      expect(briefs, hasLength(2));
    });

    test('un móvil que no puede: se dice por qué y no se ofrece descargar', () async {
      await boot(runtime: FakeRuntime(unsupported: true));
      final st = host.blackboard.latest<AiState>()!;
      expect(st.supported, isFalse);
      expect(st.reason, 'Procesador sin soporte');
    });

    test('quitar un modelo lo deja sin uso', () async {
      await boot(runtime: FakeRuntime()..installed.add('qwen3.5-0.8b'));
      expect(host.blackboard.latest<AiState>()!.active[AiTask.intel], 'qwen3.5-0.8b');
      host.bus.publish(AiRemoveRequest(source: 'ui', at: now, modelId: 'qwen3.5-0.8b'));
      await pumpEventQueue();
      expect(host.blackboard.latest<AiState>()!.active, isEmpty);
    });
  });

  group('buscador con IA', () {
    late FakeRuntime rt;
    late ModuleHost host;

    SearchDoc doc(String id, String title, String text) =>
        SearchDoc(id: id, section: SearchSection.saber, kind: SearchKind.remedy, title: title, text: text);
    final docs = [
      doc('miel', 'Miel: tos aguda', 'Una cucharada antes de dormir alivia la tos y el picor.'),
      doc('agua', 'Agua potable', 'Hervir el agua un minuto la hace segura para beber.'),
      doc('humo', 'Humo de incendio', 'Con humo, agáchate: el aire limpio está abajo.'),
    ];

    Future<void> boot(Set<String> models, {VectorCache? cache}) async {
      rt = FakeRuntime()..installed.addAll(models);
      host = ModuleHost(modules: [AiModule(runtime: rt, vectors: cache)], clock: () => now);
      await host.startAll();
      await pumpEventQueue();
    }

    tearDown(() => host.dispose());

    test('el modelo de búsqueda queda activo para su tarea', () async {
      await boot({'embeddinggemma-270m'});
      expect(host.blackboard.latest<AiState>()!.active[AiTask.search], 'embeddinggemma-270m');
    });

    test('encuentra por significado lo que no comparte palabras y guarda los vectores', () async {
      final cache = MemoryVectorCache();
      await boot({'embeddinggemma-270m'}, cache: cache);
      final results = <AiSearchResult>[];
      host.bus.on<AiSearchResult>().listen(results.add);
      host.bus.publish(AiSearchRequest(source: 'ui', at: now, query: 'me arde la garganta', docs: docs));
      await pumpEventQueue();
      final last = results.last;
      expect(last.done, isTrue);
      expect(last.failed, isNull);
      expect(last.ids.first, 'miel');
      expect(Search.lexical(docs, 'me arde la garganta'), isEmpty, reason: 'por palabras no sale');
      expect(rt.embedded, 3);
      expect((await cache.load('embeddinggemma-270m')).length, 3);

      // La segunda vez no recalcula los documentos.
      host.bus.publish(AiSearchRequest(source: 'ui', at: now, query: 'beber', docs: docs));
      await pumpEventQueue();
      expect(rt.embedded, 3);
      expect(results.last.ids.first, 'agua');
    });

    test('sin modelo de búsqueda lo dice (y la pantalla busca solo por palabras)', () async {
      await boot({});
      final results = <AiSearchResult>[];
      host.bus.on<AiSearchResult>().listen(results.add);
      host.bus.publish(AiSearchRequest(source: 'ui', at: now, query: 'tos', docs: docs));
      await pumpEventQueue();
      expect(results.single.failed, contains('palabras'));
    });

    test('contesta con los fragmentos, citándolos, y marca las cifras inventadas', () async {
      await boot({'qwen3.5-2b'});
      rt.answer = 'Una cucharada de miel antes de dormir [E1]; en 14 días debería mejorar.';
      final answers = <AiAnswer>[];
      host.bus.on<AiAnswer>().listen(answers.add);
      host.bus.publish(AiAnswerRequest(source: 'ui', at: now, query: 'tos', docs: docs));
      await pumpEventQueue();
      final a = answers.last;
      expect(a.working, isFalse);
      expect(a.failed, isNull);
      expect(a.text, contains('[E1]'));
      expect(a.docs.first.id, 'miel');
      expect(a.unverified, ['14']);
      expect(rt.prompts.single, contains('[E1] Remedio · Miel'));
      expect(rt.prompts.single, contains('PREGUNTA: tos'));
    });

    test('sin modelo de inteligencia no contesta y dice qué descargar', () async {
      await boot({});
      final answers = <AiAnswer>[];
      host.bus.on<AiAnswer>().listen(answers.add);
      host.bus.publish(AiAnswerRequest(source: 'ui', at: now, query: 'tos', docs: docs));
      await pumpEventQueue();
      expect(answers.single.failed, contains('modelo de inteligencia'));
    });
  });

  test('el catálogo solo ofrece modelos con licencia abierta y tamaño conocido', () {
    for (final m in AiCatalog.all.where((m) => m.available)) {
      expect(m.license, 'Apache-2.0');
      expect(m.sizeBytes, greaterThan(0));
    }
    expect(AiCatalog.byId('qwen3.5-2b')!.sizeLabel, '2,0 GB');
    expect(AiCatalog.forTask(AiTask.intel).first.recommended, isTrue);
  });
}
