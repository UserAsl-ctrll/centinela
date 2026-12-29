import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_litertlm/flutter_edge_ai_litertlm.dart';

import '../../core/ai.dart';
import '../../core/depot.dart' show JobState;
import 'model_files.dart';
import 'runtime.dart';

/// Motor real: LiteRT-LM en el móvil, a través de flutter_edge_ai. Es el
/// único archivo de Centinela que conoce el paquete: para cambiar de motor
/// basta con otra implementación de [AiRuntime].
///
/// Los archivos los baja y comprueba Centinela ([ModelFiles]); el paquete solo
/// los abre. Un modelo instalado por versiones anteriores sigue valiendo.
class EdgeAiRuntime implements AiRuntime, ShapedRuntime, PatientRuntime {
  EdgeAiRuntime({ModelFiles? files}) : _files = files ?? ModelFiles();
  final ModelFiles _files;
  bool _ready = false;
  InferenceModel? _model;
  String? _loaded;
  EmbeddingModel? _embedder;
  String? _embedderId;

  /// Modelos del catálogo de Centinela → variante exacta (fichero, versión y
  /// suma de comprobación fijados por el catálogo del paquete).
  static final _variants = <String, LiteRtLmVariant>{
    'qwen3.5-2b': LiteRtLmModels.qwen3_5_2b.int8,
    'qwen3.5-0.8b': LiteRtLmModels.qwen3_5_0_8b.mixed48H1024,
    // gemma-4-E2B-it.litertlm (litert-community/gemma-4-E2B-it-litert-lm):
    // texto, imagen y audio en un solo archivo; el codificador de imagen de
    // Gemma 4 corre en la CPU.
    'gemma-4-e2b': LiteRtLmModels.gemma4E2bIt.generic,
  };

  /// Modelos que ven imágenes: se cargan con el codificador de imagen.
  static const _vision = {'gemma-4-e2b'};

  /// Imágenes por mensaje (el antes y el después).
  static const maxImages = 2;

  /// Modelos de búsqueda (vectores).
  static final _embedders = <String, LiteRtEmbedderVariant>{
    'embeddinggemma-270m': LiteRtEmbedders.embeddinggemma2Text270m.generic,
  };

  LiteRtLmVariant _variant(String id) => _variants[id] ?? (throw AiUnsupported('Modelo desconocido: $id'));

  static ModelFile _file(String id) {
    final a = _embedders[id]?.model ?? _variants[id]?.file ?? (throw AiUnsupported('Modelo desconocido: $id'));
    return ModelFile(
      id: id,
      title: AiCatalog.byId(id)?.task == AiTask.search ? 'Búsqueda inteligente' : 'La inteligencia',
      name: a.installFilename,
      url: Uri.parse(a.url),
      sha256: a.sha256,
      bytes: a.sizeBytes,
    );
  }

  @override
  Future<void> init() async {
    if (_ready) return;
    try {
      await FlutterEdgeAi.initialize(
        inferenceEngines: const [LiteRtLmEngine()],
        embeddingBackends: const [LiteRtEmbeddingBackend()],
      );
      _ready = true;
    } catch (e) {
      throw AiUnsupported('Este móvil no puede ejecutar modelos locales ($e)');
    }
  }

  Future<InstallationInfo?> _installation(String id) async {
    final embedder = _embedders[id];
    final variantId = embedder?.id ?? _variant(id).id;
    final all = await FlutterEdgeAi.listInstallations(
      type: embedder == null ? ModelManagementType.inference : ModelManagementType.embedding,
    );
    return all.where((i) => i.catalogVariant == variantId && i.state == InstallationState.installed).firstOrNull;
  }

  @override
  Future<bool> isInstalled(String modelId) async =>
      await _files.file(_file(modelId)) != null || await _installation(modelId) != null;

  @override
  Stream<int> install(String modelId) => _files.fetch(_file(modelId));

  @override
  bool pending(String modelId) => _files.job(modelId) != null;

  @override
  String? waiting(String modelId) {
    final j = _files.job(modelId);
    return switch (j?.state) {
      JobState.waiting => j?.note,
      JobState.paused => 'La has parado. Toca para seguir.',
      JobState.checking => 'Comprobando que ha llegado entera.',
      _ => null,
    };
  }

  @override
  void hurry(String modelId, {bool anyNetwork = false}) =>
      _files.depot.resume(ModelFiles.jobId(modelId), anyNetwork: anyNetwork ? true : null);

  @override
  Future<void> remove(String modelId) async {
    if (_loaded == modelId || _embedderId == modelId) await unload();
    final i = await _installation(modelId);
    if (i != null) await FlutterEdgeAi.uninstallModel(i.installationId);
    await _files.remove(_file(modelId));
  }

  Future<InferenceModel> _open(String modelId) async {
    if (_loaded == modelId && _model != null) return _model!;
    await unload(embedder: false);
    if (await _files.file(_file(modelId)) case final f?) {
      final v = _variant(modelId);
      await FlutterEdgeAi.installModel(modelType: v.modelType, fileType: v.fileType).fromFile(f.path).install();
    } else {
      final i = await _installation(modelId);
      if (i == null) throw const AiUnsupported('El modelo no está instalado');
      await FlutterEdgeAi.activateModel(i.installationId);
    }
    final vision = _vision.contains(modelId);
    final m = await FlutterEdgeAi.getActiveModel(
      maxTokens: 4096,
      preferredBackend: PreferredBackend.cpu,
      supportImage: vision ? true : null,
      maxNumImages: vision ? maxImages : null,
    );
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
  Stream<String> generateShaped(
    String modelId, {
    required String system,
    required String prompt,
    required Map<String, Object?> schema,
    int maxOutputTokens = 600,
  }) async* {
    final model = await _open(modelId);
    final format = ResponseFormat.jsonSchema(schema);
    if (model.refusalFor(format) != null) {
      yield* generate(modelId, system: system, prompt: prompt, maxOutputTokens: maxOutputTokens);
      return;
    }
    final chat = await model.openChat(
      temperature: 0.2,
      systemInstruction: system,
      maxOutputTokens: maxOutputTokens,
      responseFormat: format,
    );
    try {
      await chat.addQueryChunk(Message.text(text: prompt, isUser: true));
      await for (final r in chat.generateChatResponseAsync()) {
        if (r is TextResponse) yield r.token;
      }
    } finally {
      await chat.close();
    }
  }

  /// La imagen va en el mismo mensaje que el texto, como partes:
  /// `Message.withImages(text:, imageBytes: [...], isUser: true)`. Para
  /// Gemma 4 el motor pone primero las imágenes y luego el texto.
  @override
  Stream<String> generateVision(
    String modelId, {
    required String system,
    required String prompt,
    required List<Uint8List> images,
    int maxOutputTokens = 600,
  }) async* {
    if (!_vision.contains(modelId)) throw AiUnsupported('Este modelo no ve imágenes: $modelId');
    if (images.isEmpty || images.length > maxImages) throw AiUnsupported('Hacen falta entre 1 y $maxImages imágenes');
    final model = await _open(modelId);
    final chat = await model.openChat(
      temperature: 0.2,
      systemInstruction: system,
      maxOutputTokens: maxOutputTokens,
      supportImage: true,
    );
    try {
      await chat.addQueryChunk(Message.withImages(text: prompt, imageBytes: images, isUser: true));
      await for (final r in chat.generateChatResponseAsync()) {
        if (r is TextResponse) yield r.token;
      }
    } finally {
      await chat.close();
    }
  }

  /// EmbeddingGemma 2 genérico corre en la CPU en Android: LiteRT-LM no
  /// ofrece GPU para él en móviles y la NPU exige el modelo compilado para
  /// cada chip (y vectores distintos). Ver docs/IA_LOCAL.md.
  Future<EmbeddingModel> _openEmbedder(String modelId) async {
    if (_embedderId == modelId && _embedder != null) return _embedder!;
    await unload(chat: false);
    if (await _files.file(_file(modelId)) case final f?) {
      await FlutterEdgeAi.installEmbedder().modelFromFile(f.path).install();
    } else {
      final i = await _installation(modelId);
      if (i == null) throw const AiUnsupported('El modelo de búsqueda no está instalado');
      await FlutterEdgeAi.activateEmbedder(i.installationId);
    }
    final e = await FlutterEdgeAi.getActiveEmbedder(preferredBackend: PreferredBackend.cpu);
    _embedder = e;
    _embedderId = modelId;
    return e;
  }

  @override
  Future<void> warm(String modelId) async {
    if (_embedders.containsKey(modelId)) {
      await _openEmbedder(modelId);
    } else {
      await _open(modelId);
    }
  }

  @override
  String? backendOf(String modelId) {
    if (_embedderId == modelId) return _embedder?.activeBackend?.name ?? 'cpu';
    if (_loaded == modelId) return _model?.activeBackend?.name ?? 'cpu';
    return null;
  }

  @override
  Future<List<List<double>>> embed(String modelId, List<String> texts, {required bool query}) async {
    final embedder = await _openEmbedder(modelId);
    return embedder.embedAll(
      [for (final t in texts) EmbeddingInput.text(t)],
      taskType: query ? TaskType.retrievalQuery : TaskType.retrievalDocument,
    );
  }

  @override
  Future<void> unload({bool chat = true, bool embedder = true}) async {
    final m = chat ? _model : null;
    final e = embedder ? _embedder : null;
    if (chat) {
      _model = null;
      _loaded = null;
    }
    if (embedder) {
      _embedder = null;
      _embedderId = null;
    }
    if (m != null) await m.close();
    if (e != null) await e.close();
  }
}
