import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../core/event_bus.dart';
import '../../core/imint.dart';
import '../../core/imint_explain.dart';
import '../../modules/ai/imint_prompt.dart';
import '../keys/user_keys.dart';

/// Lo que devuelve un POST.
typedef HttpReply = ({int status, String body});

/// Un POST con cuerpo JSON. Se inyecta en las pruebas.
typedef HttpPost = Future<HttpReply> Function(Uri url, Map<String, String> headers, String body);

/// Lo que se manda a un proveedor: dirección, cabeceras y cuerpo.
typedef CloudCall = ({Uri url, Map<String, String> headers, Map<String, Object?> body});

/// Los proveedores de la segunda opinión, en el orden en que se eligen (el
/// primero con clave).
enum CloudVisionProvider {
  gemini('Gemini', UserKeySpecs.gemini, UserKeySpecs.geminiModel, 'gemini-3.8-flash'),
  openai('OpenAI', UserKeySpecs.openai, UserKeySpecs.openaiModel, 'gpt-6.1-terra'),
  anthropic('Anthropic', UserKeySpecs.anthropic, UserKeySpecs.anthropicModel, 'claude-haiku-5-5');

  const CloudVisionProvider(this.label, this.keyId, this.modelKeyId, this.defaultModel);
  final String label;

  /// Dónde está su clave en [UserKeys].
  final String keyId;

  /// Dónde está el modelo elegido por el usuario (opcional).
  final String modelKeyId;
  final String defaultModel;
}

/// Segunda opinión del vigía por satélite con la IA en la nube del usuario.
///
/// Escucha las peticiones con `cloud: true` y las manda, con la clave del
/// usuario y solo a su servicio, al primer proveedor configurado (Gemini,
/// OpenAI o Anthropic): el mismo prompt que la IA del móvil
/// ([ImintPrompt]), con las dos imágenes en línea (base64), y la misma
/// validación ([ImintExplain.validate]). La clave nunca se escribe en un
/// mensaje ni en un registro.
///
/// Se engancha al bus en `main.dart` ([attach]), como las traducciones.
class CloudVisionService {
  CloudVisionService({
    UserKeys? keys,
    HttpPost? post,
    DateTime Function()? clock,
    this.timeout = const Duration(seconds: 90),
  }) : keys = keys ?? UserKeys(),
       _post = post ?? ioPost,
       _now = clock ?? DateTime.now;

  /// Quién publica los resultados.
  static const source = 'imint_cloud';

  /// Topes de la respuesta (los modelos que razonan gastan parte en pensar).
  static const maxOutputTokens = 4096;

  /// Versión de la API de Anthropic.
  static const anthropicVersion = '2026-10-21';

  final UserKeys keys;
  final HttpPost _post;
  final DateTime Function() _now;
  final Duration timeout;
  StreamSubscription<ImintExplainRequest>? _sub;

  /// Atiende las peticiones de segunda opinión del bus y publica la respuesta.
  void attach(EventBus bus) {
    unawaited(_sub?.cancel());
    _sub = bus.on<ImintExplainRequest>().where((e) => e.cloud).listen((e) => unawaited(explain(e).then(bus.publish)));
  }

  Future<void> detach() async {
    await _sub?.cancel();
    _sub = null;
  }

  /// El primer proveedor con clave y el modelo que se usará; null si no hay.
  Future<({CloudVisionProvider provider, String key, String model})?> configured() async {
    for (final p in CloudVisionProvider.values) {
      final key = (await keys.get(p.keyId))?.trim() ?? '';
      if (key.isEmpty) continue;
      var model = (await keys.get(p.modelKeyId))?.trim() ?? '';
      if (p == CloudVisionProvider.gemini && model.startsWith('models/')) model = model.substring(7);
      return (provider: p, key: key, model: model.isEmpty ? p.defaultModel : model);
    }
    return null;
  }

  /// Pide la segunda opinión. Nunca lanza: si algo falla, el resultado lo
  /// dice en [ImintExplainResult.failed] (y no trae explicación: una
  /// segunda opinión que no existe no se sustituye por las reglas).
  Future<ImintExplainResult> explain(ImintExplainRequest e) async {
    ImintExplainResult fail(String why) => ImintExplainResult(source: source, at: _now(), id: e.id, failed: why);
    final cfg = await configured();
    if (cfg == null) {
      return fail('Para pedir una segunda opinión, guarda una clave de Gemini, OpenAI o Anthropic en «Fuentes y claves».');
    }
    if (e.before.isEmpty || e.after.isEmpty) return fail('Faltan las imágenes de antes o de después.');
    final (:provider, :key, :model) = cfg;
    String scrub(Object o) {
      final s = '$o'.replaceAll(key, '•••');
      return s.length > 200 ? '${s.substring(0, 200)}…' : s;
    }

    final call = request(
      provider,
      model: model,
      key: key,
      system: ImintPrompt.system,
      prompt: ImintPrompt.user(e),
      images: [e.before, e.after],
    );
    final HttpReply reply;
    try {
      reply = await _post(call.url, call.headers, jsonEncode(call.body)).timeout(timeout);
    } on TimeoutException {
      return fail('${provider.label} tardó demasiado en contestar.');
    } catch (err) {
      return fail('No se pudo hablar con ${provider.label}: ${scrub(err)}');
    }
    if (reply.status < 200 || reply.status >= 300) {
      return fail('${provider.label} respondió ${reply.status}: ${scrub(errorOf(reply.body))}');
    }
    final text = textOf(provider, reply.body);
    if (text == null || text.trim().isEmpty) return fail('${provider.label} no devolvió texto.');
    final x = ImintExplain.validate(
      text,
      site: e.site,
      change: e.change,
      by: ImintPrompt.by('${provider.label} $model'),
      cloud: true,
      context: [e.beforeLabel, e.afterLabel],
    );
    if (x == null) return fail('La respuesta de ${provider.label} no trae el JSON pedido.');
    return ImintExplainResult(source: source, at: _now(), id: e.id, explanation: x);
  }

  // ───────────────────────────────────────────── Formato de cada API ──

  /// El tipo de imagen por sus primeros bytes (PNG si no se reconoce).
  static String mimeOf(List<int> b) {
    bool starts(List<int> sig, [int at = 0]) {
      if (b.length < at + sig.length) return false;
      for (var i = 0; i < sig.length; i++) {
        if (b[at + i] != sig[i]) return false;
      }
      return true;
    }

    if (starts(const [0xff, 0xd8, 0xff])) return 'image/jpeg';
    if (starts(const [0x52, 0x49, 0x46, 0x46]) && starts(const [0x57, 0x45, 0x42, 0x50], 8)) return 'image/webp';
    if (starts(const [0x47, 0x49, 0x46, 0x38])) return 'image/gif';
    return 'image/png';
  }

  /// La llamada a la API REST de [p], con las imágenes en línea (base64) y
  /// delante del texto, en el orden dado (antes, después).
  static CloudCall request(
    CloudVisionProvider p, {
    required String model,
    required String key,
    required String system,
    required String prompt,
    required List<List<int>> images,
  }) {
    final pics = [for (final i in images) (mime: mimeOf(i), data: base64Encode(i))];
    return switch (p) {
      // generateContent con inline_data:
      // https://ai.google.dev/api/generate-content
      CloudVisionProvider.gemini => (
        url: Uri.https('generativelanguage.googleapis.com', '/v1beta/models/$model:generateContent'),
        headers: {'x-goog-api-key': key, 'content-type': 'application/json'},
        body: {
          'system_instruction': {
            'parts': [
              {'text': system},
            ],
          },
          'contents': [
            {
              'role': 'user',
              'parts': [
                for (final i in pics)
                  {
                    'inline_data': {'mime_type': i.mime, 'data': i.data},
                  },
                {'text': prompt},
              ],
            },
          ],
          'generation_config': {'response_mime_type': 'application/json', 'max_output_tokens': maxOutputTokens},
        },
      ),
      // Responses con input_image en una URL data: (base64):
      // https://developers.openai.com/api/docs/guides/images-vision
      CloudVisionProvider.openai => (
        url: Uri.https('api.openai.com', '/v1/responses'),
        headers: {'authorization': 'Bearer $key', 'content-type': 'application/json'},
        body: {
          'model': model,
          'instructions': system,
          'input': [
            {
              'role': 'user',
              'content': [
                for (final i in pics) {'type': 'input_image', 'image_url': 'data:${i.mime};base64,${i.data}', 'detail': 'high'},
                {'type': 'input_text', 'text': prompt},
              ],
            },
          ],
          'max_output_tokens': maxOutputTokens,
        },
      ),
      // Messages con bloques de imagen en base64:
      // https://platform.claude.com/docs/en/build-with-claude/vision
      CloudVisionProvider.anthropic => (
        url: Uri.https('api.anthropic.com', '/v1/messages'),
        headers: {'x-api-key': key, 'anthropic-version': anthropicVersion, 'content-type': 'application/json'},
        body: {
          'model': model,
          'max_tokens': maxOutputTokens,
          'system': system,
          'messages': [
            {
              'role': 'user',
              'content': [
                for (final i in pics)
                  {
                    'type': 'image',
                    'source': {'type': 'base64', 'media_type': i.mime, 'data': i.data},
                  },
                {'type': 'text', 'text': prompt},
              ],
            },
          ],
        },
      ),
    };
  }

  static Object? _json(String body) {
    try {
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }

  static List<Object?> _list(Object? v) => v is List ? v : const [];

  /// El texto de la respuesta de [p]; null si no trae.
  static String? textOf(CloudVisionProvider p, String body) {
    final j = _json(body);
    if (j is! Map) return null;
    final parts = <String>[];
    switch (p) {
      case CloudVisionProvider.gemini:
        // candidates[0].content.parts[].text (sin los de razonamiento).
        final first = _list(j['candidates']).firstOrNull;
        final content = first is Map ? first['content'] : null;
        for (final part in _list(content is Map ? content['parts'] : null)) {
          if (part is Map && part['thought'] != true && part['text'] is String) parts.add(part['text'] as String);
        }
      case CloudVisionProvider.openai:
        // output[] de tipo message → content[] de tipo output_text.
        for (final item in _list(j['output'])) {
          if (item is! Map || item['type'] != 'message') continue;
          for (final c in _list(item['content'])) {
            if (c is Map && c['type'] == 'output_text' && c['text'] is String) parts.add(c['text'] as String);
          }
        }
      case CloudVisionProvider.anthropic:
        // content[] de tipo text.
        for (final c in _list(j['content'])) {
          if (c is Map && c['type'] == 'text' && c['text'] is String) parts.add(c['text'] as String);
        }
    }
    return parts.isEmpty ? null : parts.join();
  }

  /// El mensaje de error de las tres APIs (error.message), o el principio
  /// del cuerpo.
  static String errorOf(String body) {
    final j = _json(body);
    if (j is Map && j['error'] is Map && (j['error'] as Map)['message'] is String) {
      return (j['error'] as Map)['message'] as String;
    }
    final t = body.trim();
    return t.length > 160 ? '${t.substring(0, 160)}…' : t;
  }

  /// POST real con dart:io.
  static Future<HttpReply> ioPost(Uri url, Map<String, String> headers, String body) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.postUrl(url);
      headers.forEach(req.headers.set);
      req.add(utf8.encode(body));
      final res = await req.close();
      final text = await res.transform(utf8.decoder).join();
      return (status: res.statusCode, body: text);
    } finally {
      client.close(force: true);
    }
  }
}
