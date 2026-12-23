import 'dart:async';

import '../../core/brain_work.dart';
import '../../core/module.dart';
import '../../core/watch_ai.dart';
import 'chain.dart';

/// La IA tiene que parar ahora (batería, calor, ahorro): se sigue luego.
class BrainPaused implements Exception {
  const BrainPaused(this.why);
  final String why;
  @override
  String toString() => why;
}

/// Pide el trabajo al módulo de modelos por el bus, con tope de tiempo.
class BusModel extends BrainModel {
  BusModel(this.ctx, {this.asked = false, this.hold, this.canGroup = _never, this.timeout = const Duration(minutes: 5)});
  final ModuleContext ctx;
  final bool asked;

  /// Se mira antes de cada paso: por qué hay que parar, o null.
  final String? Function()? hold;
  final bool Function() canGroup;
  final Duration timeout;

  static bool _never() => false;
  static var _n = 0;
  static final _sims = <String, double>{};

  @override
  Future<String> ask({required String system, required String prompt, Map<String, Object?>? schema, int maxTokens = 400}) async {
    if (hold?.call() case final why?) throw BrainPaused(why);
    final id = 'brain-${_n++}';
    final wait = ctx.bus.on<AiTextResult>().firstWhere((r) => r.requestId == id).timeout(timeout);
    ctx.bus.publish(
      AiTextRequest(source: 'brain', at: ctx.now(), id: id, system: system, prompt: prompt, schema: schema, maxTokens: maxTokens, asked: asked),
    );
    final r = await wait;
    if (r.failed != null) throw StateError(r.failed!);
    return r.text;
  }

  static String _key(String t) => 'c${t.hashCode.toUnsigned(32).toRadixString(36)}';
  static String _pair(String a, String b) => a.compareTo(b) < 0 ? '$a|$b' : '$b|$a';

  @override
  Future<double Function(int a, int b)?> alike(List<String> texts) async {
    if (!canGroup()) return null;
    if (hold?.call() case final why?) throw BrainPaused(why);
    final id = 'brain-g${_n++}';
    final keys = [for (final t in texts) _key(t)];
    final wait = ctx.bus.on<AiGroupResult>().firstWhere((r) => r.requestId == id).timeout(const Duration(minutes: 2));
    ctx.bus.publish(
      AiGroupRequest(
        source: 'brain',
        at: ctx.now(),
        id: id,
        purpose: 'brain',
        items: [for (final (i, t) in texts.indexed) (key: keys[i], text: t)],
        minSimilarity: 0.3,
        neighbors: 40,
      ),
    );
    final r = await wait;
    if (r.failed != null) return null;
    if (_sims.length > 4000) _sims.clear();
    for (final l in r.links) {
      _sims[_pair(l.a, l.b)] = l.s;
    }
    return (a, b) => _sims[_pair(keys[a], keys[b])] ?? 0;
  }
}
