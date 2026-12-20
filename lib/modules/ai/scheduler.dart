import 'dart:async';
import 'dart:collection';

/// Qué corre antes cuando varios trabajos quieren la IA a la vez. El móvil
/// solo tiene un procesador para esto: nada se rechaza por "ocupado"; se
/// pone en la cola por orden de importancia.
enum AiPriority {
  /// Lo que la persona está esperando con el dedo en la pantalla (vector de
  /// la pregunta: milisegundos).
  interactive,

  /// Una respuesta pedida (segundos).
  answer,

  /// El resumen del vigía.
  brief,

  /// Preparar la biblioteca por detrás, en tandas pequeñas.
  background,
}

/// Ejecuta un trabajo cada vez, siempre el de más prioridad de los que
/// esperan (y, a igualdad, el más antiguo). El trabajo de fondo va en
/// tandas cortas: entre tanda y tanda se cuela lo urgente.
class AiScheduler {
  final _queues = {for (final p in AiPriority.values) p: Queue<_Job<dynamic>>()};
  bool _running = false;

  /// Trabajos esperando o corriendo.
  int get pending => _queues.values.fold(0, (s, q) => s + q.length) + (_running ? 1 : 0);

  bool get idle => pending == 0;

  /// Encola [job]. Con [key], un trabajo aún sin empezar con la misma clave
  /// se cancela (gana la búsqueda más reciente) y su futuro falla con
  /// [AiSuperseded].
  Future<T> run<T>(AiPriority priority, Future<T> Function() job, {String? key}) {
    if (key != null) {
      for (final q in _queues.values) {
        q.removeWhere((j) {
          if (j.key != key) return false;
          j.completer.completeError(const AiSuperseded());
          return true;
        });
      }
    }
    final j = _Job<T>(job, key);
    _queues[priority]!.add(j);
    if (!_running) unawaited(_drain());
    return j.completer.future;
  }

  /// Hay algo más urgente que [than] esperando.
  bool hasWaiting(AiPriority than) => AiPriority.values.take(than.index).any((p) => _queues[p]!.isNotEmpty);

  Future<void> _drain() async {
    _running = true;
    try {
      while (true) {
        final q = AiPriority.values.map((p) => _queues[p]!).where((q) => q.isNotEmpty).firstOrNull;
        if (q == null) break;
        await q.removeFirst().go();
      }
    } finally {
      _running = false;
    }
  }
}

class AiSuperseded implements Exception {
  const AiSuperseded();
  @override
  String toString() => 'Sustituida por otra más reciente';
}

class _Job<T> {
  _Job(this.job, this.key);
  final Future<T> Function() job;
  final String? key;
  final completer = Completer<T>();

  Future<void> go() async {
    try {
      completer.complete(await job());
    } catch (e, s) {
      completer.completeError(e, s);
    }
  }
}
