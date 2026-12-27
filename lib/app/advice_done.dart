import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/brain.dart';

/// Los consejos que la persona ya ha marcado como hechos, para todas las
/// pantallas. Se guardan en el móvil y se olvidan al mes: un consejo que
/// vuelve entonces, vuelve por algo.
abstract final class AdviceDone {
  static const _key = 'consejos.hechos.v1';
  static const keep = Duration(days: 30);

  /// Id del consejo → cuándo se marcó.
  static final marks = ValueNotifier<Map<String, DateTime>>(const {});
  static bool _loaded = false;

  /// ¿Sigue hecho? Lo urgente vuelve antes: si mañana lo pide otra vez, sale.
  static bool isDone(Advice a, DateTime now) {
    final at = marks.value[a.id];
    if (at == null) return false;
    return now.difference(at) <
        switch (a.urgency) {
          AdviceUrgency.now => const Duration(hours: 12),
          AdviceUrgency.today => const Duration(hours: 24),
          AdviceUrgency.week => const Duration(days: 7),
          AdviceUrgency.calm => keep,
        };
  }

  static Future<void> load(DateTime now) async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      final j = raw == null ? null : jsonDecode(raw);
      if (j is! Map) return;
      marks.value = {
        for (final e in j.entries)
          if (e.value case final int ms)
            if (now.difference(DateTime.fromMillisecondsSinceEpoch(ms)) < keep)
              '${e.key}': DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
        ...marks.value,
      };
    } catch (_) {
      // Sin almacenamiento: nada marcado.
    }
  }

  static Future<void> mark(Advice a, DateTime now, {required bool done}) async {
    marks.value = done ? {...marks.value, a.id: now.toUtc()} : ({...marks.value}..remove(a.id));
    try {
      await (await SharedPreferences.getInstance()).setString(
        _key,
        jsonEncode({for (final e in marks.value.entries) e.key: e.value.millisecondsSinceEpoch}),
      );
    } catch (_) {
      // Queda en memoria hasta que se cierre la app.
    }
  }

  /// Para las pruebas.
  static void reset() {
    _loaded = false;
    marks.value = const {};
  }
}
