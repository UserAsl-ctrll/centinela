import 'dart:math';

import '../../core/countries.dart';
import '../../core/events.dart';
import 'foresight.dart';

/// Índice de inestabilidad por país (0–100). Idea de los paneles de
/// inteligencia abiertos (World Monitor mezcla prensa, actividad militar,
/// disturbios y un riesgo de fondo); la fórmula es nuestra y está a la vista:
///
///  - Riesgo de fondo: aviso de no viajar vigente (25) o nivel 3 reciente (12).
///  - Actos de las últimas 3 semanas, por su peso y su gravedad: evacuación 25,
///    cielo cerrado o vaciándose 15, actividad aérea militar 15, apagón 15,
///    barcos que evitan la zona 10, moneda que se hunde 10, desastre grave 10.
///  - Apuestas: 5. Prensa sobre conflicto por encima de lo normal: hasta 10.
///  - Señales cruzadas con hipótesis probable o más: 10.
///
/// Lo crónico (más de 6 meses) cuenta la mitad. Tope: 100.
abstract final class Risk {
  static const _act = {
    SignalKind.evacuation: 25.0,
    SignalKind.airspace: 15.0,
    SignalKind.militaryAir: 15.0,
    SignalKind.blackout: 15.0,
    SignalKind.shipping: 10.0,
    SignalKind.currency: 10.0,
    SignalKind.disaster: 10.0,
    SignalKind.forecast: 5.0,
  };

  static double _level(WorldLevel l) => switch (l) {
    WorldLevel.low => 0.5,
    WorldLevel.elevated => 0.8,
    WorldLevel.high => 1.0,
    WorldLevel.critical => 1.2,
  };

  static List<CountryRisk> evaluate(
    List<WorldItem> items,
    List<WorldHypothesisSet> sets,
    DateTime now, {
    Map<String, double> press = const {},
    Map<String, double> dayAgo = const {},
  }) {
    final parts = <String, List<RiskPart>>{};
    final seen = <String, Set<SignalKind>>{};
    void add(String cc, RiskPart p) => parts.putIfAbsent(cc, () => []).add(p);

    for (final i in items) {
      final cc = i.country;
      if (cc == null) continue;
      final age = now.difference(i.at);
      final standing = i.feed == 'state' || i.feed == 'easa';
      if (!standing && age > Foresight.window) continue;
      final chronic = age > Foresight.chronicAge ? 0.5 : 1.0;
      if (i.feed == 'state' && !i.id.endsWith(':od')) {
        final pts = (i.level.index >= WorldLevel.elevated.index ? 25.0 : 12.0) * chronic;
        add(cc, RiskPart(label: 'Aviso de viaje de EE. UU.', points: pts, itemId: i.id));
        continue;
      }
      final k = Foresight.kindOf(i);
      final w = _act[k];
      if (k == null || w == null) continue;
      // Cada tipo cuenta una vez por país (el peor).
      if (!seen.putIfAbsent(cc, () => {}).add(k)) {
        final list = parts[cc]!;
        final idx = list.indexWhere((p) => p.label == k.label);
        final pts = w * _level(i.level) * chronic;
        if (idx >= 0 && list[idx].points < pts) list[idx] = RiskPart(label: k.label, points: pts, itemId: i.id);
        continue;
      }
      add(cc, RiskPart(label: k.label, points: w * _level(i.level) * chronic, itemId: i.id));
    }
    for (final e in press.entries) {
      if (!parts.containsKey(e.key)) continue;
      final pts = min(max(e.value - 1, 0.0) * 5, 10.0);
      if (pts > 0) {
        add(e.key, RiskPart(label: 'Prensa sobre conflicto ×${e.value.toStringAsFixed(1).replaceAll('.', ',')}', points: pts));
      }
    }
    for (final s in sets) {
      if (s.top.id != 'routine' && s.top.likelihood.index >= Likelihood.likely.index) {
        add(s.country, RiskPart(label: 'Señales cruzadas: ${s.top.likelihood.label.toLowerCase()}', points: 10));
      }
    }
    final out = [
      for (final e in parts.entries)
        () {
          final score = min(100.0, e.value.fold<double>(0, (a, p) => a + p.points));
          final before = dayAgo[e.key];
          return CountryRisk(
            code: e.key,
            name: Countries.byCode(e.key)?.name ?? e.key,
            score: score,
            parts: [...e.value]..sort((a, b) => b.points.compareTo(a.points)),
            delta: before == null ? null : score - before,
          );
        }(),
    ]..sort((a, b) => b.score.compareTo(a.score));
    return out;
  }
}
