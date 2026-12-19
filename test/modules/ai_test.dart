import 'dart:async';

import 'package:centinela/core/ai.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/personal.dart';
import 'package:centinela/core/tension.dart';
import 'package:centinela/modules/ai/ai_module.dart';
import 'package:centinela/modules/ai/intel_prompt.dart';
import 'package:centinela/modules/ai/runtime.dart';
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

    Future<void> boot({FakeRuntime? runtime}) async {
      rt = runtime ?? FakeRuntime();
      m = AiModule(runtime: rt, autoEvery: const Duration(hours: 3));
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

  test('el catálogo solo ofrece modelos con licencia abierta y tamaño conocido', () {
    for (final m in AiCatalog.all.where((m) => m.available)) {
      expect(m.license, 'Apache-2.0');
      expect(m.sizeBytes, greaterThan(0));
    }
    expect(AiCatalog.byId('qwen3.5-2b')!.sizeLabel, '2,0 GB');
    expect(AiCatalog.forTask(AiTask.intel).first.recommended, isTrue);
  });
}
