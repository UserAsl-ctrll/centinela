import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import 'event_bus.dart';
import 'events.dart';

/// "Pizarra": estado compartido del mundo, construido a partir del bus.
///
/// Guarda el último evento de cada tipo y un historial acotado. Los módulos
/// la consultan (solo lectura) para cruzar información sin acoplarse.
class Blackboard extends ChangeNotifier {
  Blackboard(EventBus bus, {this.historySize = 500}) {
    _sub = bus.all.listen(_record);
  }

  final int historySize;
  late final StreamSubscription<AppEvent> _sub;
  final _latest = <Type, AppEvent>{};
  final _history = ListQueue<AppEvent>();

  void _record(AppEvent e) {
    _latest[e.runtimeType] = e;
    _history.addFirst(e);
    while (_history.length > historySize) {
      _history.removeLast();
    }
    notifyListeners();
  }

  /// Último evento del tipo [T], o null.
  T? latest<T extends AppEvent>() => _latest[T] as T?;

  /// Eventos del tipo [T] más recientes que [since], del más nuevo al más viejo.
  List<T> recent<T extends AppEvent>({Duration? since, DateTime? now}) {
    final cutoff = since == null ? null : (now ?? DateTime.now()).subtract(since);
    return _history.whereType<T>().where((e) => cutoff == null || e.at.isAfter(cutoff)).toList(growable: false);
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
