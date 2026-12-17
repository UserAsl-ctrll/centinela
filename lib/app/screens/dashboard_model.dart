import 'dart:math';

import '../../core/blackboard.dart';
import '../../core/daylight.dart';
import '../../core/events.dart';

/// Datos del Panel ya calculados. Puro (sin widgets): se prueba sin pantalla.
class DashboardModel {
  const DashboardModel({
    required this.pressureHPa,
    required this.pressureChange3h,
    required this.pressureBars,
    required this.battery,
    required this.charging,
    required this.minutesToEmpty,
    required this.nearest,
    required this.nearbyCount,
    required this.groupPeers,
    required this.loraConnected,
    required this.situation,
    required this.alerts,
    this.daylight,
  });

  final double? pressureHPa;
  final double? pressureChange3h;

  /// Media de presión por tramos de 30 min, de la más vieja a la actual.
  final List<double?> pressureBars;
  final int? battery;
  final bool charging;
  final int? minutesToEmpty;

  /// Los 4 dispositivos más cercanos (30 s).
  final List<ProximityDetected> nearest;
  final int nearbyCount;
  final int groupPeers;
  final bool loraConnected;
  final Situation situation;

  /// Alertas propias y del grupo de la última hora, de la más nueva a la más vieja.
  final List<AlertItem> alerts;

  /// Luz que queda y hora de salida para volver con luz (null sin GPS).
  final DaylightPlan? daylight;

  static const nearbyWindow = Duration(seconds: 30);
  static const alertWindow = Duration(hours: 1);
  static const barSlot = Duration(minutes: 30);
  static const barCount = 6;

  factory DashboardModel.read(Blackboard b, DateTime now) {
    final latestByKey = <String, ProximityDetected>{};
    for (final p in b.recent<ProximityDetected>(since: nearbyWindow, now: now)) {
      latestByKey.putIfAbsent(p.key, () => p);
    }
    final near = latestByKey.values.toList()..sort((a, c) => a.distanceM.compareTo(c.distanceM));

    final alerts = [
      for (final a in b.recent<Alert>(since: alertWindow, now: now))
        if (isLocal(a.ruleId))
          AlertItem(a.level, a.title, a.body, a.at, from: null, ruleId: a.ruleId),
      for (final a in b.recent<PeerAlert>(since: alertWindow, now: now))
        AlertItem(a.level, a.title, a.body, a.at, from: a.fromName, ruleId: 'peer:${a.fromName}:${a.title}'),
    ]..sort((x, y) => y.at.compareTo(x.at));

    final trend = b.latest<PressureTrend>();
    final battery = b.latest<BatteryStatus>();
    return DashboardModel(
      pressureHPa: b.latest<PressureSample>()?.hPa ?? trend?.currentHPa,
      pressureChange3h: trend?.changePer3h,
      pressureBars: pressureBuckets(b.recent<PressureTrend>(since: barSlot * barCount, now: now), now),
      battery: battery?.level,
      charging: battery?.charging ?? false,
      minutesToEmpty: b.latest<BatteryForecast>()?.minutesToEmpty,
      nearest: near.take(4).toList(),
      nearbyCount: near.length,
      groupPeers: b.latest<MeshPeers>()?.count ?? 0,
      loraConnected: b.recent<MeshLink>().where((l) => l.transport == 'lora').firstOrNull?.connected ?? false,
      situation: Situation.assess(alerts),
      alerts: alerts,
      daylight: DaylightPlan.read(b, now),
    );
  }

  static List<double?> pressureBuckets(List<PressureTrend> trends, DateTime now) {
    final sums = List<double>.filled(barCount, 0);
    final counts = List<int>.filled(barCount, 0);
    for (final t in trends) {
      final age = now.difference(t.at);
      if (age.isNegative) continue;
      final slot = barCount - 1 - age.inSeconds ~/ barSlot.inSeconds;
      if (slot < 0) continue;
      sums[slot] += t.currentHPa;
      counts[slot]++;
    }
    return [for (var i = 0; i < barCount; i++) counts[i] == 0 ? null : sums[i] / counts[i]];
  }

  /// Los avisos del mundo van en la pestaña Mundo; al Panel (y a la nota de
  /// calma) solo llegan los que pasan cerca de ti.
  static bool isLocal(String ruleId) => !ruleId.startsWith('world:') || ruleId.startsWith('world:near:');

  /// Cercanía 0–1 en escala logarítmica (1 m → 1, 100 m → 0).
  static double closeness(double meters) => 1 - log(meters.clamp(1, 100)) / log(100);
}

class AlertItem {
  const AlertItem(this.level, this.title, this.body, this.at, {required this.from, required this.ruleId});
  final AlertLevel level;
  final String title;
  final String body;
  final DateTime at;

  /// Null = alerta de este móvil; si no, nombre del miembro del grupo.
  final String? from;
  final String ruleId;
}

enum SituationLevel { calm, attentive, danger }

/// Nota de calma 0–10 a partir de las alertas de la última hora.
/// Regla simple y explicable: se parte de 10 y cada alerta distinta resta
/// según su gravedad (las del grupo, la mitad).
class Situation {
  const Situation(this.score, this.level, this.reason);
  final double score;
  final SituationLevel level;
  final String reason;

  // Un aviso basta para pasar a "atento"; uno crítico, a "peligro".
  static const _penalty = {AlertLevel.info: 0.5, AlertLevel.warning: 2.5, AlertLevel.critical: 6.0};

  factory Situation.assess(List<AlertItem> alerts) {
    // Una misma regla que se repite cuenta una vez, con su peor nivel.
    final worst = <String, AlertItem>{};
    for (final a in alerts) {
      final prev = worst[a.ruleId];
      if (prev == null || a.level.index > prev.level.index) worst[a.ruleId] = a;
    }
    var score = 10.0;
    for (final a in worst.values) {
      score -= _penalty[a.level]! * (a.from == null ? 1 : 0.5);
    }
    score = (score.clamp(0, 10) * 10).roundToDouble() / 10;

    final level = score >= 8
        ? SituationLevel.calm
        : score >= 5
        ? SituationLevel.attentive
        : SituationLevel.danger;

    final top = worst.values.toList()
      ..sort((x, y) => y.level.index != x.level.index ? y.level.index - x.level.index : y.at.compareTo(x.at));
    final reason = top.isEmpty
        ? 'Sin alertas en la última hora.'
        : top.first.from == null
        ? top.first.title
        : '${top.first.from}: ${top.first.title}';
    return Situation(score, level, reason);
  }
}
