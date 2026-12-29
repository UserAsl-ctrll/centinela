import 'events.dart';

/// IA local de Centinela: un modelo pequeño para cada tarea, dentro del móvil.
/// Ninguno va en la APK: se descargan como los mapas y los libros, una vez, y
/// funcionan sin conexión. Solo se carga en memoria el que se está usando.
///
/// Regla de oro: los modelos no son la fuente de verdad. Leen lo que los
/// motores de Centinela ya han medido, lo explican y lo cuestionan; las
/// cifras que digan y no estén en los datos se marcan como no verificadas.

/// Para qué sirve cada modelo.
enum AiTask {
  intel('Inteligencia', 'Lee lo que recoge el vigía (mundo, tensión social, tu perfil) y te lo explica en claro.'),
  search('Búsqueda por significado', 'Encuentra en Saber y en el vigía lo que dice lo mismo con otras palabras. Sin él se busca por palabras.'),
  vision(
    'Visión',
    'Mira imágenes: en el vigía por satélite compara el antes y el después de un sitio y explica qué cambió, '
        'atado a lo medido. Sin veredictos de «comestible».',
  ),
  plants('Plantas', 'Propone especies candidatas de una foto y las cruza con las fichas y sus parecidos peligrosos.'),
  food('Alimentos', 'Lee fechas y etiquetas y guía las comprobaciones. Nunca dice que algo es seguro.'),
  hazards('Peligros', 'Fuego, humo, animales y daños visibles en vídeo, con un detector de licencia abierta.');

  const AiTask(this.label, this.description);
  final String label;
  final String description;
}

/// Un modelo del catálogo.
class AiModelSpec {
  const AiModelSpec({
    required this.id,
    required this.task,
    required this.name,
    required this.sizeBytes,
    required this.license,
    required this.licenseUrl,
    required this.ramMb,
    required this.note,
    this.available = true,
    this.recommended = false,
  });
  final String id;
  final AiTask task;
  final String name;
  final int sizeBytes;
  final String license;
  final String licenseUrl;

  /// Memoria aproximada que necesita en marcha.
  final int ramMb;
  final String note;

  /// False: está planificado pero aún no se puede instalar desde la app.
  final bool available;
  final bool recommended;

  String get sizeLabel => sizeBytes >= 1 << 30
      ? '${(sizeBytes / (1 << 30)).toStringAsFixed(1).replaceAll('.', ',')} GB'
      : '${(sizeBytes / (1 << 20)).round()} MB';
}

/// Catálogo: modelos comprobados (licencia abierta, sin cuenta para bajarlos).
abstract final class AiCatalog {
  /// El modelo que mira imágenes (Gemma 4 E2B, LiteRT-LM).
  static const visionModel = 'gemma-4-e2b';

  static const all = [
    AiModelSpec(
      id: 'qwen3.5-2b',
      task: AiTask.intel,
      name: 'Qwen3.5 2B',
      sizeBytes: 2119843840,
      license: 'Apache-2.0',
      licenseUrl: 'https://huggingface.co/Qwen/Qwen3.5-2B/blob/main/LICENSE',
      ramMb: 3000,
      note: 'El recomendado: entiende español, francés y neerlandés y razona bien para su tamaño.',
      recommended: true,
    ),
    AiModelSpec(
      id: 'qwen3.5-0.8b',
      task: AiTask.intel,
      name: 'Qwen3.5 0.8B (ligero)',
      sizeBytes: 486539264,
      license: 'Apache-2.0',
      licenseUrl: 'https://huggingface.co/Qwen/Qwen3.5-0.8B/blob/main/LICENSE',
      ramMb: 1200,
      note: 'Para móviles con poca memoria o batería: más rápido, pero explica peor.',
    ),
    AiModelSpec(
      id: 'embeddinggemma-270m',
      task: AiTask.search,
      name: 'EmbeddingGemma 2 (270M)',
      sizeBytes: 164626432,
      license: 'Apache-2.0',
      licenseUrl: 'https://www.apache.org/licenses/LICENSE-2.0',
      ramMb: 400,
      note: 'Convierte cada ficha, aviso y párrafo en un vector: así el buscador entiende sinónimos y frases. '
          'La primera vez prepara la biblioteca (un minuto); luego es instantáneo.',
      recommended: true,
    ),
    AiModelSpec(
      id: AiCatalog.visionModel,
      task: AiTask.vision,
      name: 'Gemma 4 E2B con visión',
      // gemma-4-E2B-it.litertlm de litert-community/gemma-4-E2B-it-litert-lm.
      sizeBytes: 2588147712,
      license: 'Apache-2.0',
      licenseUrl: 'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm',
      ramMb: 2500,
      note: 'Mira el antes y el después de cada cambio del vigía por satélite y explica qué se ve, qué puede ser '
          'y qué no se puede saber. Descárgalo con wifi; sin él, la explicación sale de las reglas.',
      recommended: true,
    ),
    AiModelSpec(
      id: 'qwen3.5-2b-vl',
      task: AiTask.vision,
      name: 'Qwen3.5 2B con visión',
      sizeBytes: 3152429056,
      license: 'Apache-2.0',
      licenseUrl: 'https://huggingface.co/Qwen/Qwen3.5-2B/blob/main/LICENSE',
      ramMb: 4000,
      note: 'Siguiente fase: describir fotos sin conexión.',
      available: false,
    ),
    AiModelSpec(
      id: 'iris-9',
      task: AiTask.plants,
      name: 'Iris 9 (1.569 especies)',
      sizeBytes: 9005584,
      license: 'CC BY 4.0',
      licenseUrl: 'https://github.com/brunopaiva15/iris',
      ramMb: 100,
      note: 'Siguiente fase. Acierta a la primera ~69 % y entre sus tres primeras ~82 %: solo propone candidatas.',
      available: false,
    ),
    AiModelSpec(
      id: 'ocr-local',
      task: AiTask.food,
      name: 'Lectura de etiquetas',
      sizeBytes: 0,
      license: '—',
      licenseUrl: '',
      ramMb: 100,
      note: 'Siguiente fase: fechas de caducidad y lotes, con preguntas guiadas.',
      available: false,
    ),
    AiModelSpec(
      id: 'hazard-detector',
      task: AiTask.hazards,
      name: 'Detector de peligros',
      sizeBytes: 0,
      license: 'Apache-2.0 (por elegir)',
      licenseUrl: '',
      ramMb: 300,
      note: 'Siguiente fase. Sin YOLO de Ultralytics: su licencia AGPL no encaja.',
      available: false,
    ),
  ];

  static AiModelSpec? byId(String id) => all.where((m) => m.id == id).firstOrNull;
  static List<AiModelSpec> forTask(AiTask t) => [for (final m in all) if (m.task == t) m];
}

enum AiModelStatus { absent, downloading, ready, working, error }

class AiModelState {
  const AiModelState({required this.status, this.progress = 0, this.error, this.note});
  final AiModelStatus status;

  /// Mientras se descarga: a qué espera (wifi, sitio, conexión).
  final String? note;

  /// 0–100 mientras se descarga.
  final int progress;
  final String? error;
}

/// Estado de la IA local: si el móvil la admite y cómo está cada modelo.
class AiState extends AppEvent {
  const AiState({
    required super.source,
    required super.at,
    required this.supported,
    this.reason,
    this.models = const {},
    this.active = const {},
  });

  /// False si este móvil no puede ejecutar los modelos (procesador, memoria).
  final bool supported;
  final String? reason;
  final Map<String, AiModelState> models;

  /// Modelo elegido para cada tarea.
  final Map<AiTask, String> active;

  AiModelState of(String id) => models[id] ?? const AiModelState(status: AiModelStatus.absent);

  @override
  bool get keepHistory => false;
}

class AiInstallRequest extends AppEvent {
  const AiInstallRequest({required super.source, required super.at, required this.modelId, this.anyNetwork = false});
  final String modelId;

  /// Vale con datos móviles.
  final bool anyNetwork;
}

class AiRemoveRequest extends AppEvent {
  const AiRemoveRequest({required super.source, required super.at, required this.modelId});
  final String modelId;
}

/// Pide al modelo de inteligencia que explique la situación ahora.
class AiBriefRequest extends AppEvent {
  const AiBriefRequest({required super.source, required super.at});
}

/// Una línea de evidencia que el modelo recibe, con su número para citarla.
class AiEvidence {
  const AiEvidence({required this.ref, required this.text, this.url});
  final String ref;
  final String text;
  final String? url;
}

/// La explicación del modelo de inteligencia.
class AiBrief extends AppEvent {
  const AiBrief({
    required super.source,
    required super.at,
    required this.modelId,
    required this.situation,
    required this.why,
    required this.watch,
    required this.doNow,
    required this.raw,
    required this.evidence,
    this.unverified = const [],
    this.seconds = 0,
    this.failed,
  });
  final String modelId;

  /// Qué está pasando, en dos o tres frases.
  final String situation;

  /// Por qué importa (qué conecta con qué).
  final String why;

  /// Qué vigilar los próximos días (qué lo confirmaría o lo descartaría).
  final String watch;

  /// Qué hacer.
  final String doNow;

  /// La respuesta tal cual, por si las secciones no salieron bien.
  final String raw;
  final List<AiEvidence> evidence;

  /// Cifras que el modelo dijo y que no están en los datos: no fiarse.
  final List<String> unverified;
  final int seconds;

  /// Si falló, por qué.
  final String? failed;

  @override
  bool get keepHistory => false;
}
