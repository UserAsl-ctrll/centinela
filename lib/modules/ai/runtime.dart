import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;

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

  /// Como [generate], mirando además [images] (PNG o JPEG, en ese orden y
  /// antes del texto) con un modelo de visión. Lanza [AiUnsupported] si
  /// [modelId] no ve imágenes.
  Stream<String> generateVision(
    String modelId, {
    required String system,
    required String prompt,
    required List<Uint8List> images,
    int maxOutputTokens = 600,
  });

  /// Vectores de [texts] con el modelo de búsqueda [modelId], en orden.
  /// [query]: true para la pregunta, false para los documentos (los modelos
  /// de búsqueda las tratan distinto).
  Future<List<List<double>>> embed(String modelId, List<String> texts, {required bool query});

  /// Carga [modelId] ya, para que su primer uso no espere.
  Future<void> warm(String modelId);

  /// Dónde corre [modelId] si está cargado: `cpu`, `gpu` o `npu`.
  String? backendOf(String modelId);

  /// Libera la memoria: el modelo de texto ([chat]) y/o el de búsqueda
  /// ([embedder]). Pueden estar los dos cargados a la vez (el de búsqueda
  /// ocupa ~400 MB): así buscar no obliga a recargar el de texto.
  Future<void> unload({bool chat = true, bool embedder = true});
}

/// Un motor que sabe obligar al modelo a responder con una forma JSON.
abstract interface class ShapedRuntime {
  /// Como [AiRuntime.generate], con la forma [schema]. Si el modelo cargado
  /// no lo admite, contesta libre: quien pide valida siempre.
  Stream<String> generateShaped(
    String modelId, {
    required String system,
    required String prompt,
    required Map<String, Object?> schema,
    int maxOutputTokens = 600,
  });
}

/// Un motor cuyas descargas siguen solas: se cortan, esperan y continúan.
abstract interface class PatientRuntime {
  /// Hay una descarga de [modelId] sin terminar.
  bool pending(String modelId);

  /// Por qué espera ahora, para una persona. Null si está bajando.
  String? waiting(String modelId);

  /// Sigue ya; con [anyNetwork], también con datos móviles.
  void hurry(String modelId, {bool anyNetwork = false});
}

/// La persona quitó la descarga: no es un fallo.
class AiDropped implements Exception {
  const AiDropped();
}

class AiUnsupported implements Exception {
  const AiUnsupported(this.reason);
  final String reason;
  @override
  String toString() => reason;
}

/// Por qué no ha contestado, dicho para quien lo lee. El detalle, al registro.
String modelFault(Object e) {
  debugPrint('IA: $e');
  return switch (e) {
    TimeoutException() => 'El modelo tardó demasiado.',
    AiUnsupported() => e.reason,
    UnsupportedError() => 'Este móvil no puede ejecutar este modelo.',
    _ => 'El modelo ha fallado. Prueba otra vez.',
  };
}
