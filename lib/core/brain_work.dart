/// Lo que la inteligencia (`modules/brain`) le pide al motor de modelos
/// (`modules/ai`). Los módulos no se importan entre sí: hablan por aquí.
library;

import 'events.dart';

/// Pide al modelo de análisis que escriba. Va a la cola del motor.
class AiTextRequest extends AppEvent {
  const AiTextRequest({
    required super.source,
    required super.at,
    required this.id,
    required this.system,
    required this.prompt,
    this.schema,
    this.maxTokens = 400,
    this.asked = false,
  });
  final String id;
  final String system;
  final String prompt;

  /// Forma obligada de la respuesta (esquema JSON). Si el motor no sabe
  /// obligar, contesta libre y quien pide lo valida igual.
  final Map<String, Object?>? schema;
  final int maxTokens;

  /// Alguien está esperando la respuesta.
  final bool asked;

  @override
  bool get keepHistory => false;
}

class AiTextResult extends AppEvent {
  const AiTextResult({
    required super.source,
    required super.at,
    required this.requestId,
    this.text = '',
    this.modelId,
    this.seconds = 0,
    this.failed,
  });
  final String requestId;
  final String text;
  final String? modelId;
  final int seconds;
  final String? failed;

  @override
  bool get keepHistory => false;
}
