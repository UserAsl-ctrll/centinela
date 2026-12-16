import '../../core/blackboard.dart';
import '../../core/events.dart';

/// Una regla convierte un evento (más el contexto de la pizarra) en alerta.
/// Añadir inteligencia = añadir una regla a [defaultRules]. Son funciones
/// puras y se prueban sin móvil.
abstract class Rule {
  /// Tiempo mínimo entre dos alertas con el mismo `ruleId`.
  Duration get cooldown;
  Alert? evaluate(AppEvent trigger, Blackboard board, DateTime now);
}

const _src = 'intel';

/// Caída de presión ≥3 hPa/3 h → empeoramiento; ≥6 → tormenta fuerte.
class StormRule implements Rule {
  @override
  Duration get cooldown => const Duration(hours: 1);

  @override
  Alert? evaluate(AppEvent e, Blackboard board, DateTime now) {
    if (e is! PressureTrend || e.changePer3h > -3) return null;
    final severe = e.changePer3h <= -6;
    final drop = e.changePer3h.abs().toStringAsFixed(1);
    return Alert(
      source: _src,
      at: now,
      ruleId: 'storm',
      level: severe ? AlertLevel.critical : AlertLevel.warning,
      title: severe ? 'Tormenta fuerte probable' : 'El tiempo va a empeorar',
      body:
          'La presión cae $drop hPa cada 3 h (ahora ${e.currentHPa.toStringAsFixed(1)} hPa). '
          'Probable en 6–12 h: planifica refugio y regreso.',
      // Con menos de 1 h de datos, la tendencia es menos fiable.
      confidence: e.windowMinutes >= 60 ? 0.8 : 0.5,
    );
  }
}

/// Autonomía < 2 h → aviso; < 30 min → crítico.
class BatteryRule implements Rule {
  @override
  Duration get cooldown => const Duration(minutes: 30);

  @override
  Alert? evaluate(AppEvent e, Blackboard board, DateTime now) {
    if (e is! BatteryForecast) return null;
    final m = e.minutesToEmpty;
    if (m == null || m >= 120) return null;
    final critical = m < 30;
    final eta = now.add(Duration(minutes: m));
    final hh = eta.hour.toString().padLeft(2, '0');
    final mm = eta.minute.toString().padLeft(2, '0');
    return Alert(
      source: _src,
      at: now,
      ruleId: critical ? 'battery_critical' : 'battery_low',
      level: critical ? AlertLevel.critical : AlertLevel.warning,
      title: critical ? 'Batería casi agotada' : 'Batería baja',
      body:
          'Al ritmo actual (${e.percentPerHour.toStringAsFixed(0)} %/h) te quedas sin batería '
          'hacia las $hh:$mm. Activa el modo ahorro.',
    );
  }
}

/// Un dispositivo se acerca a <15 m → info. ≥3 distintos acercándose en
/// 60 s → aviso de grupo.
class ApproachRule implements Rule {
  ApproachRule({this.nearM = 15, this.groupSize = 3, this.groupWindow = const Duration(seconds: 60)});

  final double nearM;
  final int groupSize;
  final Duration groupWindow;

  @override
  Duration get cooldown => const Duration(minutes: 2);

  @override
  Alert? evaluate(AppEvent e, Blackboard board, DateTime now) {
    if (e is! ProximityDetected || !e.approaching) return null;
    final approachingKeys = {
      e.key,
      for (final p in board.recent<ProximityDetected>(since: groupWindow, now: now))
        if (p.approaching) p.key,
    };
    if (approachingKeys.length >= groupSize) {
      return Alert(
        source: _src,
        at: now,
        ruleId: 'approach_group',
        level: AlertLevel.warning,
        title: 'Grupo acercándose',
        body: '${approachingKeys.length} dispositivos se acercan a la vez.',
        confidence: 0.7,
      );
    }
    if (e.distanceM <= nearM) {
      return Alert(
        source: _src,
        at: now,
        ruleId: 'approach:${e.key}',
        level: AlertLevel.info,
        title: 'Algo se acerca',
        body: 'Un dispositivo${e.label == null ? '' : ' (${e.label})'} está a ~${e.distanceM.round()} m y se acerca.',
        confidence: 0.6,
      );
    }
    return null;
  }
}

/// Alerta recibida de otro móvil del grupo → alerta local, marcada como
/// ajena (`peer…`) para que la malla no la reenvíe en bucle.
class PeerAlertRule implements Rule {
  @override
  Duration get cooldown => const Duration(minutes: 5);

  @override
  Alert? evaluate(AppEvent e, Blackboard board, DateTime now) {
    if (e is! PeerAlert) return null;
    return Alert(
      source: _src,
      at: now,
      ruleId: 'peer:${e.fromName}:${e.title}',
      level: e.level,
      title: '${e.fromName}: ${e.title}',
      body: '${e.body}\n(vía grupo, ${e.hops} ${e.hops == 1 ? 'salto' : 'saltos'})',
      confidence: 0.7,
    );
  }
}

List<Rule> defaultRules() => [StormRule(), BatteryRule(), ApproachRule(), PeerAlertRule()];
