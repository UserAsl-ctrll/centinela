// La IA de la central: un modelo abierto servido por llama.cpp en la misma
// máquina. Contesta a las mismas peticiones que la IA del móvil, así que el
// resto del motor no nota la diferencia. Sin claves ni cuentas.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:centinela/core/ai.dart';
import 'package:centinela/core/brain_work.dart';
import 'package:centinela/core/module.dart';
import 'package:centinela/core/translate.dart';
import 'package:centinela/modules/brain/device.dart';

/// Una máquina que siempre puede: sin batería, sin calor.
class ServerFacts implements DeviceProbe {
  @override
  Future<DeviceFacts> read() async => const DeviceFacts(ramMb: 16000, freeMb: 20000, cores: 8);
}

/// El traductor (traductor.py).
class TongueServer {
  TongueServer(this.url);
  final Uri url;
  final _http = HttpClient();

  Future<bool> open({Duration patience = const Duration(minutes: 2)}) async {
    final sw = Stopwatch()..start();
    while (sw.elapsed < patience) {
      try {
        final res = await (await _http.getUrl(url).timeout(const Duration(seconds: 3))).close().timeout(const Duration(seconds: 3));
        await res.drain<void>();
        if (res.statusCode == 200) return true;
      } catch (_) {}
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    return false;
  }

  Future<List<String>> run(List<String> texts) async {
    try {
      final req = await _http.postUrl(url);
      final body = utf8.encode(jsonEncode({'textos': texts}));
      req.headers.contentType = ContentType.json;
      req.contentLength = body.length;
      req.add(body);
      final res = await req.close().timeout(const Duration(minutes: 3));
      final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map;
      return [for (final x in j['es'] as List) '$x'];
    } catch (e) {
      stdout.writeln('CENTRAL traductor: $e');
      return const [];
    }
  }
}

class ServerAi implements SurvivalModule {
  ServerAi(this.url);
  final Uri url;
  final _http = HttpClient();
  final _subs = <StreamSubscription<dynamic>>[];
  late ModuleContext _ctx;
  Future<void> _tail = Future.value();

  int translated = 0, written = 0, failed = 0, pending = 0;
  int tokens = 0;
  double seconds = 0;

  @override
  String get id => 'ai';
  @override
  String get name => 'IA de la central';
  @override
  String get description => 'Modelo abierto en el servidor';
  @override
  EnergyCost get energyCost => EnergyCost.high;
  @override
  Future<Availability> checkAvailability() async => const Availability.ok();

  @override
  Future<void> start(ModuleContext ctx) async => _ctx = ctx;

  /// Espera al modelo y dice a los demás que ya pueden pedir.
  Future<bool> open({Duration patience = const Duration(minutes: 4)}) async {
    final sw = Stopwatch()..start();
    while (sw.elapsed < patience) {
      try {
        final req = await _http.getUrl(url.resolve('/health')).timeout(const Duration(seconds: 3));
        final res = await req.close().timeout(const Duration(seconds: 3));
        await res.drain<void>();
        if (res.statusCode == 200) break;
      } catch (_) {}
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    if (sw.elapsed >= patience) return false;
    _subs
      ..add(_ctx.bus.on<AiTranslateRequest>().listen((e) => _queue(() => _translate(e))))
      ..add(_ctx.bus.on<AiTextRequest>().listen((e) => _queue(() => _write(e))));
    _ctx.bus.publish(
      AiState(
        source: id,
        at: _ctx.now(),
        supported: true,
        models: const {AiCatalog.visionModel: AiModelState(status: AiModelStatus.ready)},
        active: const {AiTask.intel: AiCatalog.visionModel},
      ),
    );
    return true;
  }

  /// De una en una: con cuatro núcleos, dos a la vez van a la mitad.
  void _queue(Future<void> Function() job) {
    pending++;
    _tail = _tail.then((_) => job()).whenComplete(() => pending--);
  }

  Future<String> _ask(String system, String prompt, int max, {Map<String, Object?>? schema}) async {
    final sw = Stopwatch()..start();
    final req = await _http.postUrl(url.resolve('/v1/chat/completions'));
    req.headers.contentType = ContentType.json;
    req.add(
      utf8.encode(
        jsonEncode({
          'messages': [
            {'role': 'system', 'content': system},
            {'role': 'user', 'content': prompt},
          ],
          'temperature': 0.2,
          'seed': 7,
          'max_tokens': max,
          'cache_prompt': true,
          'chat_template_kwargs': {'enable_thinking': false},
          if (schema != null) 'response_format': {'type': 'json_schema', 'json_schema': {'name': 'r', 'schema': schema}},
        }),
      ),
    );
    final res = await req.close().timeout(const Duration(minutes: 4));
    final text = await res.transform(utf8.decoder).join().timeout(const Duration(minutes: 4));
    if (res.statusCode != 200) throw StateError('${res.statusCode}: $text');
    final j = jsonDecode(text) as Map<String, Object?>;
    tokens += (((j['usage'] as Map?)?['completion_tokens']) as num?)?.toInt() ?? 0;
    seconds += sw.elapsedMilliseconds / 1000;
    return '${(((j['choices']! as List).first as Map)['message'] as Map)['content'] ?? ''}';
  }

  Future<void> _translate(AiTranslateRequest e) async {
    String? text, why;
    try {
      text = await _ask(AiTranslatePrompt.system, AiTranslatePrompt.user(e.text, e.lang), math.min(400, 40 + e.text.length));
      translated++;
    } catch (x) {
      failed++;
      why = '$x';
    }
    _ctx.bus.publish(AiTranslateResult(source: id, at: _ctx.now(), id: e.id, text: text, failed: why));
  }

  Future<void> _write(AiTextRequest e) async {
    var text = '';
    String? why;
    try {
      text = await _ask(e.system, e.prompt, e.maxTokens, schema: e.schema);
      written++;
    } catch (x) {
      failed++;
      why = '$x';
    }
    _ctx.bus.publish(AiTextResult(source: id, at: _ctx.now(), requestId: e.id, text: text, modelId: AiCatalog.visionModel, failed: why));
  }

  @override
  Future<void> stop() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _http.close(force: true);
  }
}
