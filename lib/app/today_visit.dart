import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/alert_prefs.dart';
import '../core/blackboard.dart';
import '../core/situation.dart';
import '../core/today.dart';

/// Qué había en «Hoy» la última vez que miraste, para poder decir qué ha
/// cambiado. Se compara con la visita anterior, no con hace un segundo: la
/// referencia solo se mueve si llevas un rato sin abrir la app.
abstract final class TodayVisit {
  static const _key = 'hoy.visita.v2';

  /// Fuera menos de esto, sigue siendo la misma visita.
  static const sameVisit = Duration(minutes: 30);

  static TodaySeen? _base;
  static TodaySeen? _latest;
  static bool _loaded = false;

  /// Con qué se compara ahora; null si es la primera vez.
  static TodaySeen? get base => _base;

  /// Lee la visita anterior (una vez por arranque).
  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw != null) _base = _latest = TodaySeen.fromJson(jsonDecode(raw));
    } catch (_) {
      // Sin almacenamiento: no se puede comparar, y no se dice nada.
    }
  }

  /// Apunta lo que hay ahora en pantalla (al salir de «Hoy» o de la app).
  static Future<void> leave(SituationBoard? board, DateTime now) async {
    if (!_loaded) return;
    final seen = _latest = TodaySeen.of(board, now, before: _latest);
    try {
      await (await SharedPreferences.getInstance()).setString(_key, jsonEncode(seen.toJson()));
    } catch (_) {
      // Queda en memoria hasta que se cierre la app.
    }
  }

  /// Al volver: si has estado fuera un rato, se compara con cuando te fuiste.
  static void back(DateTime now) {
    final l = _latest;
    if (l != null && now.difference(l.at) >= sameVisit) _base = l;
  }

  /// Para las pruebas.
  static void reset([TodaySeen? base]) {
    _base = _latest = base;
    _loaded = base != null;
  }
}

/// Lo que hay hoy en la pizarra, ya pensado, para la portada y «Todo lo de hoy».
TodayModel todayModel(Blackboard board, DateTime now) => TodayModel.of(
  board: board.latest<SituationBoard>(),
  deliveries: board.recent<AlertDelivery>(),
  prefs: board.latest<AlertPrefs>(),
  coverage: board.latest<CoverageBoard>()?.layers,
  seen: TodayVisit.base,
  now: now,
);
