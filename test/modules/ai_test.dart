import 'dart:async';
import 'dart:typed_data';

import 'package:centinela/core/ai.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/news.dart';
import 'package:centinela/core/personal.dart';
import 'package:centinela/core/search.dart';
import 'package:centinela/core/tension.dart';
import 'package:centinela/modules/ai/ai_module.dart';
import 'package:centinela/modules/ai/intel_prompt.dart';
import 'package:centinela/modules/ai/runtime.dart';
import 'package:centinela/modules/ai/search_prompt.dart';
import 'package:centinela/modules/ai/scheduler.dart';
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

  @override
  Stream<String> generateVision(
    String modelId, {
    required String system,
    required String prompt,
    required List<Uint8List> images,
    int maxOutputTokens = 600,
  }) => generate(modelId, system: system, prompt: prompt, maxOutputTokens: maxOutputTokens);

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
    calls.add(query ? 'query' : 'docs:${texts.length}');
    if (gate case final g?) await g.future;
    if (!query) embedded += texts.length;
    return [
      for (final t in texts)
        [
          for (final c in concepts) c.where(t.toLowerCase().split(RegExp('[^a-záéíóúñü]+')).toSet().contains).length.toDouble(),
          0.01,
        ],
    ];
  }

  /// Para comprobar el orden: cada llamada deja su rastro.
  final calls = <String>[];
  Completer<void>? gate;

  @override
  Future<void> warm(String modelId) async => calls.add('warm:$modelId');

  @override
  String? backendOf(String modelId) => 'cpu';

  @override
  Future<void> unload({bool chat = true, bool embedder = true}) async => unloads++;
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
      m = AiModule(
        runtime: rt,
        vectors: cache,
        autoEvery: const Duration(hours: 3),
        keepWarm: Duration.zero,
        startDelay: Duration.zero,
      );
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
      await pumpEventQueue();
      expect(rt.unloads, greaterThanOrEqualTo(1), reason: 'libera la memoria al rato de terminar');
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

    test('una situación se investiga con sus pruebas, aunque no sea un suceso de la prensa', () async {
      await boot(runtime: FakeRuntime()..installed.add('qwen3.5-2b'));
      host.bus.publish(
        StoryInvestigate(
          source: 'ui',
          at: now,
          storyId: 'sit:cables',
          evidence: const [AiEvidence(ref: 'N1', text: 'Guardia costera, fuente oficial, en contra: nada sospechoso')],
        ),
      );
      await pumpEventQueue();
      final d = host.blackboard.latest<StoryDossier>()!;
      expect(d.storyId, 'sit:cables');
      expect(d.failed, isNull);
      expect(d.unverified, contains('45'), reason: 'la cifra que la IA se inventa queda marcada');
      expect(rt.prompts.last, contains('[N1] Guardia costera'));
      host.bus.publish(StoryInvestigate(source: 'ui', at: now, storyId: 'sit:otra'));
      await pumpEventQueue();
      expect(host.blackboard.latest<StoryDossier>()!.failed, contains('ya no está'));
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
    late MemoryVectorCache cache;

    SearchDoc doc(String id, String title, String text) =>
        SearchDoc(id: id, section: SearchSection.saber, kind: SearchKind.remedy, title: title, text: text);
    final docs = [
      doc('miel', 'Miel: tos aguda', 'Una cucharada antes de dormir alivia la tos y el picor.'),
      doc('agua', 'Agua potable', 'Hervir el agua un minuto la hace segura para beber.'),
      doc('humo', 'Humo de incendio', 'Con humo, agáchate: el aire limpio está abajo.'),
    ];
    SearchCorpus corpus() => SearchCorpus(source: 'ui', at: now, name: 'saber', docs: docs);
    final historyKeys = {for (final d in Search.history()) d.key};

    Future<void> boot(Set<String> models, {MemoryVectorCache? vectors}) async {
      rt = FakeRuntime()..installed.addAll(models);
      cache = vectors ?? MemoryVectorCache();
      host = ModuleHost(
        modules: [AiModule(runtime: rt, vectors: cache, startDelay: Duration.zero)],
        clock: () => now,
      );
      await host.startAll();
      await pumpEventQueue();
    }

    tearDown(() => host.dispose());

    test('el modelo de búsqueda queda activo para su tarea', () async {
      await boot({'embeddinggemma-270m'});
      expect(host.blackboard.latest<AiState>()!.active[AiTask.search], 'embeddinggemma-270m');
    });

    test('prepara la biblioteca sola, por detrás, sin que nadie busque, y la guarda', () async {
      await boot({'embeddinggemma-270m'});
      host.bus.publish(corpus());
      await pumpEventQueue(times: 200);
      final st = host.blackboard.latest<SearchIndexState>()!;
      expect(st.ready, isTrue);
      expect(st.total, docs.length + historyKeys.length);
      expect(st.building, isFalse);
      expect(st.msPerDoc, isNotNull);
      expect(st.backend, 'cpu');
      expect(rt.calls.where((c) => c == 'query'), isEmpty, reason: 'nadie ha preguntado');
      expect((await cache.load('embeddinggemma-270m')).length, st.total);
    });

    test('al volver a arrancar no recalcula nada', () async {
      final saved = MemoryVectorCache();
      await boot({'embeddinggemma-270m'}, vectors: saved);
      host.bus.publish(corpus());
      await pumpEventQueue(times: 200);
      await host.dispose();
      await boot({'embeddinggemma-270m'}, vectors: saved);
      host.bus.publish(corpus());
      await pumpEventQueue(times: 200);
      expect(rt.embedded, 0);
      expect(host.blackboard.latest<SearchIndexState>()!.ready, isTrue);
    });

    test('encuentra por significado lo que no comparte palabras', () async {
      await boot({'embeddinggemma-270m'});
      host.bus.publish(corpus());
      await pumpEventQueue(times: 200);
      final results = <AiSearchResult>[];
      host.bus.on<AiSearchResult>().listen(results.add);
      host.bus.publish(AiSearchRequest(source: 'ui', at: now, query: 'me arde la garganta', docs: const []));
      await pumpEventQueue();
      expect(results.last.failed, isNull);
      expect(results.last.ids.first, 'miel');
      expect(Search.lexical(docs, 'me arde la garganta'), isEmpty, reason: 'por palabras no sale');
      host.bus.publish(AiSearchRequest(source: 'ui', at: now, query: 'beber', docs: const []));
      await pumpEventQueue();
      expect(results.last.ids.first, 'agua');
    });

    test('una pregunta pasa delante de la preparación de fondo', () async {
      await boot({'embeddinggemma-270m'});
      rt.gate = Completer<void>();
      final many = [...docs, for (var i = 0; i < 20; i++) doc('f$i', 'Ficha $i', 'Texto de la ficha número $i.')];
      host.bus.publish(SearchCorpus(source: 'ui', at: now, name: 'saber', docs: many));
      await pumpEventQueue(); // una tanda de fondo en marcha, esperando
      final mark = rt.calls.length;
      expect(rt.calls.last, startsWith('docs'));
      host.bus.publish(AiSearchRequest(source: 'ui', at: now, query: 'tos', docs: const []));
      await pumpEventQueue();
      rt.gate!.complete();
      rt.gate = null;
      await pumpEventQueue(times: 200);
      expect(rt.calls[mark], 'query', reason: 'justo después de la tanda que ya estaba en marcha');
      expect(rt.calls.skip(mark + 1).any((c) => c.startsWith('docs')), isTrue, reason: 'luego sigue el fondo');
      expect(host.blackboard.latest<SearchIndexState>()!.ready, isTrue);
    });

    test('en modo ahorro la biblioteca espera y lo dice', () async {
      await boot({'embeddinggemma-270m'});
      host.setEnergyMode(EnergyMode.saver);
      final before = rt.embedded;
      host.bus.publish(corpus());
      await pumpEventQueue(times: 50);
      final st = host.blackboard.latest<SearchIndexState>()!;
      expect(st.paused, contains('ahorro'));
      expect(st.ready, isFalse);
      expect(rt.embedded, before);
      host.setEnergyMode(EnergyMode.patrol);
      await pumpEventQueue(times: 200);
      expect(host.blackboard.latest<SearchIndexState>()!.ready, isTrue);
    });

    test('abrir el buscador carga el modelo antes de la primera pregunta', () async {
      await boot({'embeddinggemma-270m'});
      host.bus.publish(AiWarmUp(source: 'ui', at: now, task: AiTask.search));
      await pumpEventQueue();
      expect(rt.calls, contains('warm:embeddinggemma-270m'));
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

    test('si la IA está con otra cosa, la respuesta espera su turno (no «ocupada»)', () async {
      await boot({'qwen3.5-2b', 'embeddinggemma-270m'});
      rt.gate = Completer<void>();
      host.bus.publish(corpus());
      await pumpEventQueue();
      final answers = <AiAnswer>[];
      host.bus.on<AiAnswer>().listen(answers.add);
      host.bus.publish(AiAnswerRequest(source: 'ui', at: now, query: 'tos', docs: docs));
      await pumpEventQueue();
      expect(answers.first.queued, isTrue);
      rt.gate!.complete();
      rt.gate = null;
      await pumpEventQueue(times: 200);
      expect(answers.last.failed, isNull);
      expect(answers.last.text, isNotEmpty);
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

  group('planificador', () {
    test('lo urgente primero; a igualdad, por orden; la búsqueda nueva sustituye a la vieja', () async {
      final s = AiScheduler();
      final order = <String>[];
      final gate = Completer<void>();
      final first = s.run(AiPriority.background, () async {
        await gate.future;
        order.add('fondo1');
      });
      final f2 = s.run(AiPriority.background, () async => order.add('fondo2'));
      final old = s.run(AiPriority.interactive, () async => order.add('vieja'), key: 'query');
      final neu = s.run(AiPriority.interactive, () async => order.add('nueva'), key: 'query');
      final ans = s.run(AiPriority.answer, () async => order.add('respuesta'));
      await expectLater(old, throwsA(isA<AiSuperseded>()));
      gate.complete();
      await Future.wait([first, f2, neu, ans]);
      expect(order, ['fondo1', 'nueva', 'respuesta', 'fondo2']);
      expect(s.idle, isTrue);
    });
  });

  group('almacén de vectores', () {
    test('normaliza, ordena por parecido y respeta el umbral', () {
      final v = VectorStore()
        ..put('a', [3, 4])
        ..put('b', [0, 1])
        ..put('c', [-1, 0]);
      expect(VectorStore.dot(v.all['a']!, v.all['a']!), closeTo(1, 1e-6));
      final top = v.top(VectorStore.normalize([0, 1]), ['a', 'b', 'c']);
      expect(top.map((t) => t.key), ['b', 'a']);
    });

    test('el formato binario vuelve igual', () {
      final m = {
        'k1': [0.5, -0.25, 1.0],
        'ñandú': [1.0, 2.0],
      };
      final back = FileVectorCache.decode(FileVectorCache.encode(m));
      expect(back.keys, m.keys);
      expect(back['k1'], [0.5, -0.25, 1.0]);
      expect(back['ñandú'], [1.0, 2.0]);
    });
  });

  test('el fragmento para la IA se queda con lo que habla de la pregunta', () {
    final long = [
      'Arbusto de hasta 6 metros de los bosques húmedos.',
      'Las flores en infusión alivian la tos y el catarro.',
      'Los frutos crudos causan vómitos.',
      ...List.filled(12, 'Texto de relleno sobre el hábitat y la floración en primavera.'),
    ].join(' ');
    final s = SearchPrompt.snippet(long, 'tengo tos');
    expect(s, contains('tos'));
    expect(s.length, lessThanOrEqualTo(SearchPrompt.maxChars));
    expect(s, isNot(contains('relleno')));
    expect(SearchPrompt.snippet('corto', 'x'), 'corto');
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
