import 'engine/home_sources.dart';

/// Cuánto habla la prensa mundial de conflicto en un país (GDELT), frente a
/// lo normal. Sirve para leer hechos frente a palabras: muchos actos y poca
/// prensa es lo que precede a las sorpresas; mucha prensa y ningún acto, ruido.
abstract final class Press {
  static const _terms = '(war OR attack OR military OR troops OR evacuation OR missile OR strike)';

  static Uri uri(String englishName) => Uri.parse(
    'https://api.gdeltproject.org/api/v2/doc/doc?query='
    '${Uri.encodeQueryComponent('"$englishName" $_terms')}&mode=TimelineVol&timespan=30d&format=json',
  );

  /// Media de los 3 últimos días completos entre la mediana de los anteriores.
  /// Null si hay menos de 14 días o la prensa nunca habla del país.
  static double? ratio(Object? json, DateTime now) {
    final daily = HomeSources.parseDaily(json);
    final today = DateTime.utc(now.year, now.month, now.day);
    final days = daily.keys.where((d) => d.isBefore(today)).toList()..sort();
    if (days.length < 14) return null;
    final recent = [for (final d in days.sublist(days.length - 3)) daily[d]!];
    final base = [for (final d in days.sublist(0, days.length - 3)) daily[d]!]..sort();
    final med = base[base.length ~/ 2];
    if (med <= 0) return null;
    return recent.reduce((a, b) => a + b) / recent.length / med;
  }
}
