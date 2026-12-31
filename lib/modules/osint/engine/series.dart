import 'dart:convert';
import 'dart:math';

/// Qué es una serie: nombre para personas, país (si lo tiene) y fuente.
class SeriesMeta {
  const SeriesMeta({required this.id, required this.label, required this.feed, this.country});
  final String id;
  final String label;
  final String feed;
  final String? country;

  Map<String, Object?> toJson() => {'l': label, 'f': feed, 'c': ?country};
}

/// Memoria de series diarias: todo lo que Centinela mide (monedas, apagones,
/// temas de la prensa, búsquedas en Wikipedia, recuentos de sucesos…) como
/// un valor por día. Es la materia prima del descubridor de correlaciones:
/// cuantas más series y más días, más relaciones puede ver.
///
/// Días = días desde 1970 (UTC). Cada serie guarda como mucho [keepDays].
class SeriesBook {
  SeriesBook();

  static const keepDays = 400;

  /// Más series que esto: se olvidan las que llevan más tiempo sin datos.
  static const maxSeries = 260;

  final meta = <String, SeriesMeta>{};
  final data = <String, Map<int, double>>{};

  static int dayOf(DateTime t) => t.toUtc().millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
  static DateTime dateOf(int day) => DateTime.fromMillisecondsSinceEpoch(day * Duration.millisecondsPerDay, isUtc: true);

  int get length => data.length;

  /// Apunta un valor. Con [keepMax], si ya había uno ese día, se queda el mayor.
  void put(SeriesMeta m, DateTime day, double value, {bool keepMax = false}) {
    if (!value.isFinite) return;
    meta[m.id] = m;
    final d = data.putIfAbsent(m.id, () => {});
    final k = dayOf(day);
    final had = d[k];
    d[k] = keepMax && had != null ? max(had, value) : value;
  }

  void putAll(SeriesMeta m, Map<DateTime, double> byDay, {bool keepMax = false}) {
    for (final e in byDay.entries) {
      put(m, e.key, e.value, keepMax: keepMax);
    }
  }

  /// Suma las series de otro (la central, que mide sin parar): donde los dos
  /// tienen el día, vale el suyo.
  void addAll(SeriesBook other) {
    meta.addAll(other.meta);
    for (final e in other.data.entries) {
      (data[e.key] ??= {}).addAll(e.value);
    }
  }

  int? lastDay(String id) {
    final d = data[id];
    return d == null || d.isEmpty ? null : d.keys.reduce(max);
  }

  /// Valores de [from] a [to] (incluidos); null = día sin dato.
  List<double?> aligned(String id, int from, int to) {
    final d = data[id] ?? const {};
    return [for (var k = from; k <= to; k++) d[k]];
  }

  /// Borra lo viejo y, si hay demasiadas series, las más abandonadas.
  void prune(DateTime now) {
    final cut = dayOf(now) - keepDays;
    for (final d in data.values) {
      d.removeWhere((k, _) => k < cut);
    }
    data.removeWhere((_, d) => d.isEmpty);
    meta.removeWhere((k, _) => !data.containsKey(k));
    if (data.length > maxSeries) {
      final ids = data.keys.toList()..sort((a, b) => lastDay(b)!.compareTo(lastDay(a)!));
      for (final id in ids.skip(maxSeries)) {
        data.remove(id);
        meta.remove(id);
      }
    }
  }

  void clear() {
    data.clear();
    meta.clear();
  }

  String encode() => jsonEncode({
    'v': 1,
    's': {
      for (final id in data.keys)
        id: {
          'm': meta[id]!.toJson(),
          'd': {for (final e in data[id]!.entries) '${e.key}': e.value},
        },
    },
  });

  /// Cualquier error = empezar de cero (no es más que historia).
  static SeriesBook decode(String? raw) {
    final b = SeriesBook();
    if (raw == null || raw.isEmpty) return b;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      for (final e in (j['s'] as Map<String, dynamic>).entries) {
        final m = e.value['m'] as Map<String, dynamic>;
        b.meta[e.key] = SeriesMeta(
          id: e.key,
          label: m['l'] as String,
          feed: m['f'] as String,
          country: m['c'] as String?,
        );
        b.data[e.key] = {
          for (final d in (e.value['d'] as Map<String, dynamic>).entries) int.parse(d.key): (d.value as num).toDouble(),
        };
      }
    } catch (_) {
      return SeriesBook();
    }
    return b;
  }
}
