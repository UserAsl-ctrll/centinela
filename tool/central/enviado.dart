// Qué noticias se han publicado ya y cuándo, para poder dar solo las novedades.
import 'dart:convert';
import 'dart:io';

class SentLog {
  SentLog(this.file, this._first, this._times);
  final File file;

  /// Id de la noticia → la primera vez que se publicó.
  final Map<String, int> _first;

  /// Cuándo se ha publicado.
  final List<int> _times;

  /// Las novedades cubren hasta aquí: quien no abre la app en más tiempo baja
  /// el paquete entero.
  static const reach = Duration(hours: 3);

  static Future<SentLog> load(File f) async {
    try {
      final j = jsonDecode(await f.readAsString()) as Map;
      return SentLog(f, (j['ids'] as Map).cast<String, int>(), (j['veces'] as List).cast<int>().toList());
    } catch (_) {
      return SentLog(f, {}, []);
    }
  }

  /// Desde cuándo valen las novedades: la publicación más vieja de las últimas
  /// horas. Null: aún no hay ninguna.
  DateTime? since(DateTime now) {
    final cut = now.subtract(reach).millisecondsSinceEpoch;
    final t = _times.where((t) => t >= cut).firstOrNull;
    return t == null ? null : DateTime.fromMillisecondsSinceEpoch(t, isUtc: true);
  }

  /// El paquete, sin las noticias ni las traducciones que ya se publicaron.
  Map<String, Object?> only(Map<String, Object?> all, DateTime since) {
    final t = since.millisecondsSinceEpoch;
    final w = all['watch'];
    if (w is! Map) return all;
    return {
      ...all,
      'watch': {
        ...w,
        'obs': [
          for (final o in w['obs'] as List)
            if ((_first[(o as Map)['id']] ?? t + 1) > t) o,
        ],
        'es': [
          for (final e in w['es'] as List)
            if (DateTime.tryParse('${(e as Map)['at']}')?.isAfter(since) ?? true) e,
        ],
      },
    };
  }

  void note(Map<String, Object?> all, DateTime made) {
    final t = made.millisecondsSinceEpoch;
    final w = all['watch'];
    if (w is Map) {
      final live = {for (final o in w['obs'] as List) '${(o as Map)['id']}'};
      _first.removeWhere((k, _) => !live.contains(k));
      for (final id in live) {
        _first.putIfAbsent(id, () => t);
      }
    }
    _times
      ..add(t)
      ..removeWhere((x) => t - x > const Duration(days: 1).inMilliseconds);
  }

  Future<void> save() => file.writeAsString(jsonEncode({'ids': _first, 'veces': _times}), flush: true);
}
