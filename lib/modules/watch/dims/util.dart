import 'dart:convert';

/// Utilidades pequeñas de las dimensiones.
abstract final class DimUtil {
  static String hour(DateTime t) =>
      '${t.year}${_2(t.month)}${_2(t.day)}${_2(t.hour)}';

  static String day(DateTime t) => '${t.year}-${_2(t.month)}-${_2(t.day)}';

  static String _2(int n) => n.toString().padLeft(2, '0');

  static double? toNum(Object? v) => switch (v) {
    final num n => n.toDouble(),
    final String s => double.tryParse(s.trim()),
    _ => null,
  };

  /// Polymarket guarda algunas listas como texto JSON ("[\"0.2\",\"0.8\"]").
  static List<Object?> list(Object? v) {
    if (v is List) return v;
    if (v is String && v.trim().startsWith('[')) {
      try {
        final d = jsonDecode(v);
        if (d is List) return d;
      } catch (_) {}
    }
    return const [];
  }

  static Map<String, Object?> map(Object? v) => v is Map ? {for (final e in v.entries) '${e.key}': e.value} : const {};

  static String str(Object? v) => v == null ? '' : '$v'.trim();
}
