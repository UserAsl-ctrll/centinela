import '../../core/events.dart';
import '../../core/forecast.dart';
import '../../core/watch_east.dart';

/// Comprueba si lo preguntado ha pasado, con lo que las fuentes enseñan.
abstract final class Resolver {
  static final _mag = [
    RegExp(r'\bM\s?(\d+(?:[.,]\d+)?)'),
    RegExp(r'[Mm]agnitude?\s(\d+(?:[.,]\d+)?)'),
  ];

  /// La magnitud que dice un suceso, venga de USGS («Terremoto M7,1») o de
  /// GDACS («Magnitude 7.1M»).
  static double? magnitude(WorldItem i) {
    if (i.hazard != WorldHazard.earthquake && i.hazard != WorldHazard.tsunami) return null;
    for (final r in _mag) {
      final m = r.firstMatch('${i.title} ${i.detail}')?[1];
      if (m != null) return double.tryParse(m.replaceAll(',', '.'));
    }
    return null;
  }

  static final _level = RegExp(r'\b([GRS])(\d)\b');

  /// EASA cambia la revisión del mismo boletín: `czib-2020-01r2` es el
  /// `2020-01` de siempre, no uno nuevo.
  static String plainId(String id) => id.toLowerCase().replaceFirst('czib-', '').replaceFirst(RegExp(r'[-_]?r\d+$'), '');

  /// Lo que ya se ve al abrir la pregunta y no debe contar como nuevo.
  static List<String> known(ResolutionRule rule, WorldSnapshot w) => rule.kind != ResolutionKind.newItem
      ? const []
      : [
          for (final i in w.items)
            if (i.feed == rule.feed && i.id.endsWith(rule.suffix)) plainId(i.id),
        ];

  /// Qué demuestra que sí ha pasado (null: de momento, nada).
  static String? happened(Forecast f, WorldSnapshot w) {
    final r = f.rule;
    if (r == null) return null;
    bool inTime(DateTime t) => t.isAfter(f.createdAt) && !t.isAfter(f.resolveBy);
    for (final i in w.items) {
      final yes = switch (r.kind) {
        ResolutionKind.quake => inTime(i.at) && (magnitude(i) ?? 0) >= r.min,
        ResolutionKind.swpc =>
          i.feed == 'swpc' && i.id == 'swpc:${r.scale}' && inTime(i.at) && _scale(i, r.scale) >= r.min,
        ResolutionKind.newItem =>
          i.feed == r.feed && i.id.endsWith(r.suffix) && inTime(i.at) && !f.known.contains(plainId(i.id)),
        _ => false,
      };
      if (yes) return [i.title, ?i.place, ?i.url].join(' · ');
    }
    return null;
  }

  static double _scale(WorldItem i, String letter) {
    for (final m in _level.allMatches(i.title)) {
      if (m[1] == letter) return double.parse(m[2]!);
    }
    return 0;
  }

  static String? happenedEast(Forecast f, EastFlankBoard b) {
    final r = f.rule;
    if (r == null || r.kind != ResolutionKind.east) return null;
    for (final i in b.incidents) {
      if (i.dim.name != r.dim || !i.confirmed) continue;
      if (!i.at.isAfter(f.createdAt) || i.at.isAfter(f.resolveBy)) continue;
      return [i.title, i.source, ?i.url].join(' · ');
    }
    return null;
  }

  static int dayOf(DateTime t) => t.toUtc().millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

  /// Parte del plazo que se ha podido mirar: [days] son los días en que la
  /// fuente respondió, y cada uno deja ver también los [memoryDays] − 1
  /// anteriores.
  static double coverage(Forecast f, Set<int> days, int memoryDays) {
    final a = dayOf(f.createdAt), b = dayOf(f.resolveBy);
    var seen = 0;
    for (var d = a; d <= b; d++) {
      if ([for (var k = 0; k < memoryDays; k++) d + k].any(days.contains)) seen++;
    }
    return seen / (b - a + 1);
  }
}
