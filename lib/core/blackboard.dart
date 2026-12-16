import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import 'event_bus.dart';
import 'events.dart';

/// "Pizarra": estado compartido del mundo, construido a partir del bus.
///
/// Guarda el último evento de cada tipo y un historial acotado POR TIPO, para
/// que un evento muy frecuente (p. ej. el radar) no expulse a los raros
/// (alertas, mensajes). Los módulos la consultan (solo lectura) para cruzar
/// información sin acoplarse.
class Blackboard extends ChangeNotifier {
  Blackboard(EventBus bus, {this.historyPerType = 300}) {
    _sub = bus.all.listen(_record);
  }

  final int historyPerType;
  late final StreamSubscription<AppEvent> _sub;
  final _latest = <Type, AppEvent>{};
  final _history = <Type, ListQueue<AppEvent>>{};

  void _record(AppEvent e) {
    _latest[e.runtimeType] = e;
    final q = _history.putIfAbsent(e.runtimeType, ListQueue.new);
    if (!e.keepHistory) q.clear();
    q.addFirst(e);
    while (q.length > historyPerType) {
      q.removeLast();
    }
    notifyListeners();
  }

  /// Último evento del tipo [T], o null.
  T? latest<T extends AppEvent>() => _latest[T] as T?;

  /// Eventos del tipo [T] más recientes que [since], del más nuevo al más viejo.
  List<T> recent<T extends AppEvent>({Duration? since, DateTime? now}) {
    final cutoff = since == null ? null : (now ?? DateTime.now()).subtract(since);
    final q = _history[T];
    if (q == null) return const [];
    return q.whereType<T>().where((e) => cutoff == null || e.at.isAfter(cutoff)).toList(growable: false);
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
