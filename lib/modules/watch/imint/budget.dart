/// Tope diario de datos del vigía por satélite.
///
/// Todo lo que se baja para medir (catálogo, nubes en el centro, teselas,
/// imágenes) pasa por la red que devuelve [ImintBudget.wrap], que cuenta los
/// bytes de cada día en el almacén del vigía. Al llegar al tope (25 MB al día
/// por defecto) no se pide nada más hasta el día siguiente y se dice por qué.
library;

import 'dart:typed_data';

import '../net.dart';
import '../store.dart';

/// Se ha llegado al tope de datos del día.
class ImintBudgetExceeded extends WatchNetError {
  const ImintBudgetExceeded(super.message);
}

class ImintBudget {
  ImintBudget(this.store, {this.cap = defaultCap, DateTime Function()? clock}) : clock = clock ?? DateTime.now;

  /// 25 MB al día.
  static const defaultCap = 25 * 1024 * 1024;

  /// Dónde se guarda en el almacén (aparte del estado del vigía por satélite).
  static const key = 'imint-budget';

  /// Días que se recuerdan (para enseñar el gasto de la semana).
  static const keepDays = 7;

  final WatchStore store;

  /// Bytes por día.
  final int cap;
  final DateTime Function() clock;

  static String day(DateTime t) =>
      '${t.year.toString().padLeft(4, '0')}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

  /// Bytes de cada día guardados (AAAA-MM-DD → bytes).
  Map<String, int> get days {
    final j = store.part(key);
    final d = j is Map ? j['days'] : null;
    return {
      if (d is Map)
        for (final e in d.entries)
          if (e.value is num) '${e.key}': (e.value as num).toInt(),
    };
  }

  /// Bytes gastados hoy (o el día de [at]).
  int used([DateTime? at]) => days[day(at ?? clock())] ?? 0;

  /// Bytes que quedan hoy.
  int get left {
    final l = cap - used();
    return l < 0 ? 0 : l;
  }

  bool get exhausted => used() >= cap;

  /// El aviso para el estado del vigía, o null si aún queda.
  String? get note => exhausted ? message : null;

  String get message =>
      'Tope diario de datos del vigía por satélite alcanzado (${mb(cap)} MB): se para hasta mañana.';

  static String mb(int bytes) {
    final v = bytes / (1024 * 1024);
    return v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1).replaceAll('.', ',');
  }

  /// Apunta [bytes] al día de hoy y olvida los días viejos.
  void spend(int bytes) {
    final today = day(clock());
    final d = days;
    d[today] = (d[today] ?? 0) + bytes;
    final keys = d.keys.toList()..sort();
    for (final k in keys.take(keys.length > keepDays ? keys.length - keepDays : 0)) {
      d.remove(k);
    }
    store.setPart(key, {'cap': cap, 'days': d});
  }

  /// Lanza [ImintBudgetExceeded] si ya no queda nada hoy.
  void check() {
    if (exhausted) throw ImintBudgetExceeded(message);
  }

  /// La red que cuenta: antes de cada petición mira si queda; después suma.
  WatchNet wrap(WatchNet net) => _BudgetNet(net, this);
}

class _BudgetNet extends WatchNet {
  _BudgetNet(this.inner, this.budget);
  final WatchNet inner;
  final ImintBudget budget;

  @override
  Future<Uint8List> bytes(Uri uri, {String accept = '*/*', Map<String, String> headers = const {}}) async {
    budget.check();
    final b = await inner.bytes(uri, accept: accept, headers: headers);
    budget.spend(b.length);
    return b;
  }

  @override
  Future<Uint8List> post(Uri uri, {required List<int> body, Map<String, String> headers = const {}}) async {
    budget.check();
    final b = await inner.post(uri, body: body, headers: headers);
    budget.spend(b.length + body.length);
    return b;
  }
}
