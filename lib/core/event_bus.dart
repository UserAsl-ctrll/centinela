import 'dart:async';

import 'events.dart';

/// Bus de eventos tipado en memoria. Único canal entre módulos.
class EventBus {
  final _controller = StreamController<AppEvent>.broadcast();

  void publish(AppEvent event) {
    if (!_controller.isClosed) _controller.add(event);
  }

  /// Todos los eventos.
  Stream<AppEvent> get all => _controller.stream;

  /// Solo los eventos del tipo [T].
  Stream<T> on<T extends AppEvent>() => _controller.stream.where((e) => e is T).cast<T>();

  Future<void> dispose() => _controller.close();
}
