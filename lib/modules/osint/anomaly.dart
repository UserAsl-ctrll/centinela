import 'dart:math';

import '../../core/events.dart';

/// Detección de anomalías y señales débiles sobre la historia de indicadores.
///
/// Método (determinista, barato y explicable):
///  - Línea base robusta: mediana y desviación absoluta mediana (MAD) de los
///    últimos [window] días, sin las últimas [exclude] horas (así un pico no
///    se esconde a sí mismo).
///  - Puntuación z modificada de Iglewicz y Hoaglin (1993):
///    z = (valor − mediana) / (1,4826 · MAD). Con |z| > 3,5 el valor es atípico.
///  - Cuando un indicador casi no varía (MAD ≈ 0), la escala no baja de la
///    mitad de su [Indicator.minChange]: una unidad de más en un recuento
///    que siempre vale 1 no es una alarma.
///  - Solo cuenta la dirección en que el indicador empeora.
///  - Convergencia: varias señales a la vez en la misma capa se juntan en una
///    hipótesis («algo puede estar pasando»), nunca en un hecho.
abstract final class Anomaly {
  /// Medidas y tiempo mínimos para fiarse de la línea base.
  static const minPoints = 48;
  static const minSpan = Duration(days: 3);

  /// Historia que se mira.
  static const window = Duration(days: 60);

  /// Las últimas horas no entran en la línea base.
  static const exclude = Duration(hours: 6);

  /// Umbral de valor atípico (Iglewicz y Hoaglin).
  static const outlier = 3.5;

  /// Factor que convierte la MAD en una desviación típica para datos normales.
  static const madToSigma = 1.4826;

  static double median(List<double> v) {
    final s = [...v]..sort();
    final n = s.length;
    return n.isOdd ? s[n ~/ 2] : (s[n ~/ 2 - 1] + s[n ~/ 2]) / 2;
  }

  /// Compara [latest] con la línea base del indicador. [history] puede
  /// incluir [latest]: las últimas horas se descartan.
  static WorldBaseline evaluate(Indicator ind, List<IndicatorPoint> history, IndicatorPoint latest) {
    final cut = latest.at.subtract(exclude);
    final base = [
      for (final p in history)
        if (p.at.isBefore(cut)) p,
    ];
    final values = [for (final p in base) p.value];
    final span = base.isEmpty ? Duration.zero : cut.difference(base.map((p) => p.at).reduce((a, b) => a.isBefore(b) ? a : b));
    if (values.length < minPoints || span < minSpan) {
      return WorldBaseline(
        indicatorId: ind.id,
        name: ind.name,
        unit: ind.unit,
        points: values.length,
        needed: minPoints,
        latest: latest.value,
      );
    }
    final med = median(values);
    final mad = median([for (final v in values) (v - med).abs()]);
    final scale = max(madToSigma * mad, ind.minChange / 2);
    return WorldBaseline(
      indicatorId: ind.id,
      name: ind.name,
      unit: ind.unit,
      points: values.length,
      needed: minPoints,
      latest: latest.value,
      median: med,
      low: med - 2 * scale,
      high: med + 2 * scale,
      score: (latest.value - med) / scale,
    );
  }

  /// Nivel del indicio según la puntuación, solo si empeora. Un indicio solo
  /// no pasa de alto: crítico exige hechos.
  static WorldLevel? levelOf(Indicator ind, double score) {
    final worse = ind.higherIsWorse ? score : -score;
    if (worse >= 8) return WorldLevel.high;
    if (worse >= 5) return WorldLevel.elevated;
    if (worse >= outlier) return WorldLevel.low;
    return null;
  }

  /// El indicio como suceso de la lista (null si está dentro de lo normal).
  static WorldItem? signal(Indicator ind, WorldBaseline b, DateTime now) {
    final score = b.score;
    final med = b.median;
    final latest = b.latest;
    if (score == null || med == null || latest == null) return null;
    final level = levelOf(ind, score);
    if (level == null) return null;
    final unit = ind.unit == '×' ? '' : ' ${ind.unit}';
    return WorldItem(
      id: 'signal:${ind.id}',
      feed: 'centinela',
      hazard: WorldHazard.signal,
      level: level,
      title: '${ind.name}: ${fmt(latest)}$unit',
      detail:
          'Lo habitual es ${fmt(med)}$unit (entre ${fmt(max(b.low!, 0))} y ${fmt(b.high!)}). '
          'Puntuación ${fmt(score.abs())}; por encima de ${fmt(outlier)} se considera fuera de lo normal. '
          'Es un indicio, no un hecho: mira qué dicen las fuentes.',
      at: now,
      layer: ind.layer,
      claim: Claim.signal,
      verification: Verification.provisional,
    );
  }

  /// Señales débiles que coinciden: dos o más indicios de nivel medio, o tres
  /// de cualquier nivel, en la misma capa a la vez.
  static List<WorldItem> convergence(List<WorldItem> signals, DateTime now) {
    final byLayer = <IntelLayer, List<WorldItem>>{};
    for (final s in signals) {
      if (s.claim == Claim.signal) byLayer.putIfAbsent(s.layer, () => []).add(s);
    }
    final out = <WorldItem>[];
    for (final e in byLayer.entries) {
      final medium = e.value.where((s) => s.level.index >= WorldLevel.elevated.index).length;
      if (medium < 2 && e.value.length < 3) continue;
      final top = e.value.map((s) => s.level.index).reduce(max);
      out.add(
        WorldItem(
          id: 'signal:convergence:${e.key.name}',
          feed: 'centinela',
          hazard: WorldHazard.signal,
          level: WorldLevel.values[min(top + 1, WorldLevel.high.index)],
          title: 'Varias señales a la vez · ${e.key.label}',
          detail:
              '${e.value.length} indicadores fuera de lo normal al mismo tiempo: '
              '${e.value.map((s) => s.title).join('; ')}. '
              'Juntas pueden apuntar a algo en marcha, o ser casualidad: es una hipótesis.',
          at: now,
          layer: e.key,
          claim: Claim.hypothesis,
          verification: Verification.provisional,
        ),
      );
    }
    return out;
  }

  /// 14 → "14"; 2.25 → "2,3".
  static String fmt(double v) =>
      (v - v.roundToDouble()).abs() < 0.05 ? v.round().toString() : v.toStringAsFixed(1).replaceAll('.', ',');
}
