import 'dart:async';

import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_litertlm/flutter_edge_ai_litertlm.dart';

import 'runtime.dart';

/// Motor real: LiteRT-LM en el móvil, a través de flutter_edge_ai. Es el
/// único archivo de Centinela que conoce el paquete: para cambiar de motor
/// basta con otra implementación de [AiRuntime].
class EdgeAiRuntime implements AiRuntime {
  bool _ready = false;
  InferenceModel? _model;
  String? _loaded;

  /// Modelos del catálogo de Centinela → variante exacta (fichero, versión y
  /// suma de comprobación fijados por el catálogo del paquete).
  static final _variants = <String, LiteRtLmVariant>{
    'qwen3.5-2b': LiteRtLmModels.qwen3_5_2b.int8,
    'qwen3.5-0.8b': LiteRtLmModels.qwen3_5_0_8b.mixed48H1024,
  };

  LiteRtLmVariant _variant(String id) => _variants[id] ?? (throw AiUnsupported('Modelo desconocido: $id'));

  @override
  Future<void> init() async {
    if (_ready) return;
    try {
      await FlutterEdgeAi.initialize(inferenceEngines: const [LiteRtLmEngine()]);
      _ready = true;
    } catch (e) {
      throw AiUnsupported('Este móvil no puede ejecutar modelos locales ($e)');
    }
  }

  Future<InstallationInfo?> _installation(String id) async {
    final v = _variant(id);
    final all = await FlutterEdgeAi.listInstallations(type: ModelManagementType.inference);
    return all.where((i) => i.catalogVariant == v.id && i.state == InstallationState.installed).firstOrNull;
  }

  @override
  Future<bool> isInstalled(String modelId) async => await _installation(modelId) != null;

  @override
  Stream<int> install(String modelId) {
    final out = StreamController<int>();
    () async {
      try {
        await FlutterEdgeAi.installModelFromCatalog(_variant(modelId))
            .withProgress(out.add)
            .install(activate: false);
        out.add(100);
      } catch (e, st) {
        out.addError(e, st);
      } finally {
        await out.close();
      }
    }();
    return out.stream;
  }

  @override
  Future<void> remove(String modelId) async {
    if (_loaded == modelId) await unload();
    final i = await _installation(modelId);
    if (i != null) await FlutterEdgeAi.uninstallModel(i.installationId);
  }

  Future<InferenceModel> _open(String modelId) async {
    if (_loaded == modelId && _model != null) return _model!;
    await unload();
    final i = await _installation(modelId);
    if (i == null) throw AiUnsupported('El modelo no está instalado');
    await FlutterEdgeAi.activateModel(i.installationId);
    final m = await FlutterEdgeAi.getActiveModel(maxTokens: 4096, preferredBackend: PreferredBackend.cpu);
    _model = m;
    _loaded = modelId;
    return m;
  }

  @override
  Stream<String> generate(String modelId, {required String system, required String prompt, int maxOutputTokens = 600}) async* {
    final model = await _open(modelId);
    final chat = await model.openChat(temperature: 0.3, systemInstruction: system, maxOutputTokens: maxOutputTokens);
    try {
      await chat.addQueryChunk(Message.text(text: prompt, isUser: true));
      await for (final r in chat.generateChatResponseAsync()) {
        if (r is TextResponse) yield r.token;
      }
    } finally {
      await chat.close();
    }
  }

  @override
  Future<void> unload() async {
    final m = _model;
    _model = null;
    _loaded = null;
    if (m != null) await m.close();
  }
}
