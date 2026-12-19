/// El motor que ejecuta los modelos. El módulo de IA solo habla con esta
/// interfaz: el adaptador real ([EdgeAiRuntime]) usa LiteRT-LM en el móvil,
/// y los tests usan uno falso. Así se puede cambiar de motor (ONNX, llama.cpp)
/// sin tocar el resto.
abstract class AiRuntime {
  /// Prepara el motor. Lanza [AiUnsupported] si este móvil no puede.
  Future<void> init();

  Future<bool> isInstalled(String modelId);

  /// Descarga e instala; emite el progreso (0–100).
  Stream<int> install(String modelId);

  Future<void> remove(String modelId);

  /// Genera texto con [modelId] y lo devuelve a trozos.
  Stream<String> generate(String modelId, {required String system, required String prompt, int maxOutputTokens = 600});

  /// Vectores de [texts] con el modelo de búsqueda [modelId], en orden.
  /// [query]: true para la pregunta, false para los documentos (los modelos
  /// de búsqueda las tratan distinto).
  Future<List<List<double>>> embed(String modelId, List<String> texts, {required bool query});

  /// Libera la memoria del modelo cargado.
  Future<void> unload();
}

class AiUnsupported implements Exception {
  const AiUnsupported(this.reason);
  final String reason;
  @override
  String toString() => reason;
}
