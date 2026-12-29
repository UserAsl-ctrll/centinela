import '../../core/atlas.dart';
import '../../core/blackboard.dart';
import '../../core/daylight.dart';
import '../../core/events.dart';
import '../../core/family_plan.dart';
import '../../core/geo.dart';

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
      why: ['La presión que mide tu propio móvil (${e.windowMinutes} min de datos).'],
      originKeys: const {'barometro'},
      topic: 'natural',
      reach: 2,
      // Una tormenta fuerte que te pilla fuera no espera a que lo confirme nadie.
      bypass: severe,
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
      why: const ['El ritmo de descarga de tu móvil.'],
      bypass: critical,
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
      body: [
        '${e.body}\n(vía grupo, ${e.hops} ${e.hops == 1 ? 'salto' : 'saltos'})',
        if (e.sos && e.title == 'SOS') ...FamilyPlanRule.planLines(board, e.fromName, e.point),
      ].join('\n'),
      confidence: 0.7,
      why: ['Lo manda ${e.fromName} desde su móvil.'],
      // Un SOS (o su cancelación) y lo crítico de los tuyos: siempre y ya.
      bypass: e.sos || e.level == AlertLevel.critical,
    );
  }
}

/// Cruza GPS + campamento + batería: avisa si volver andando costaría más
/// de lo que dura la batería. Ejemplo de cooperación: ningún módulo solo lo sabe.
class ReturnRule implements Rule {
  @override
  Duration get cooldown => const Duration(minutes: 20);

  /// Por debajo de esto no hay "vuelta" que planificar.
  static const minDistanceM = 300.0;

  @override
  Alert? evaluate(AppEvent e, Blackboard board, DateTime now) {
    if (e is! LocationFix && e is! BatteryForecast) return null;
    final fix = board.latest<LocationFix>();
    final battery = board.latest<BatteryForecast>()?.minutesToEmpty;
    final camp = board.latest<WaypointsChanged>()?.waypoints.where((w) => w.kind == WaypointKind.camp).firstOrNull;
    if (fix == null || battery == null || camp == null) return null;
    if (now.difference(fix.at) > const Duration(minutes: 10)) return null;
    final dist = Geo.distanceM(fix.point, camp.point);
    if (dist < minDistanceM) return null;
    final walk = Geo.walkMinutes(dist);
    final ratio = walk / battery;
    if (ratio < 0.5) return null;
    final critical = ratio >= 0.8;
    final km = (dist / 1000).toStringAsFixed(1).replaceAll('.', ',');
    String hm(int m) => m >= 60 ? '${m ~/ 60} h ${m % 60} min' : '$m min';
    return Alert(
      source: _src,
      at: now,
      ruleId: critical ? 'return_critical' : 'return_warning',
      level: critical ? AlertLevel.critical : AlertLevel.warning,
      title: critical ? 'Vuelve ya a ${camp.name}' : 'Piensa en volver a ${camp.name}',
      body:
          'Estás a $km km (≈ ${hm(walk)} andando, rumbo ${Geo.compass(Geo.bearingDeg(fix.point, camp.point))}). '
          'La batería dura ≈ ${hm(battery)}.',
      confidence: fix.accuracyM <= 30 ? 0.8 : 0.5,
      why: const ['Tu posición, el campamento marcado y lo que dura tu batería.'],
      bypass: true,
    );
  }
}

/// Entras en una zona que marcaste como peligro. Solo al cruzar el borde, no
/// mientras sigues dentro.
class DangerZoneRule implements Rule {
  final _inside = <String>{};

  @override
  Duration get cooldown => const Duration(minutes: 10);

  @override
  Alert? evaluate(AppEvent e, Blackboard board, DateTime now) {
    if (e is! LocationFix || e.accuracyM > 100) return null;
    MapZone? entered;
    for (final z in board.latest<ZonesChanged>()?.zones ?? const <MapZone>[]) {
      if (z.kind != WaypointKind.danger) continue;
      if (!Areas.contains(z.ring, e.point)) {
        _inside.remove(z.id);
      } else if (_inside.add(z.id)) {
        entered ??= z;
      }
    }
    if (entered == null) return null;
    return Alert(
      source: _src,
      at: now,
      ruleId: 'zona:${entered.id}',
      level: AlertLevel.warning,
      title: 'Has entrado en «${entered.name}»',
      body: entered.note.isEmpty ? 'Es una zona que marcaste como peligro en tu mapa.' : entered.note,
      confidence: e.accuracyM <= 30 ? 0.9 : 0.6,
      why: const ['Tu posición y la zona de peligro que dibujaste.'],
      bypass: true,
    );
  }
}

/// Que no te pille la noche: cruza GPS + campamento (o coche) + la hora a la
/// que deja de verse (calculada en el móvil) y dice **a qué hora salir**.
///
/// - Aviso 45 min antes de la hora límite: "Sal antes de las 17:30".
/// - Crítico si ya no llegas con luz: "Llegarías hacia las 19:05, de noche".
/// - Sin campamento marcado: una hora antes de la puesta, cuánta luz queda.
class DarknessRule implements Rule {
  @override
  Duration get cooldown => const Duration(minutes: 40);

  /// Margen para avisar antes de la hora límite de salida.
  static const warnAhead = Duration(minutes: 45);

  /// Sin destino, se avisa esto antes de la puesta.
  static const infoAhead = Duration(hours: 1);

  @override
  Alert? evaluate(AppEvent e, Blackboard board, DateTime now) {
    if (e is! LocationFix) return null;
    final plan = DaylightPlan.read(board, now);
    if (plan == null) return null;
    final dark = plan.darkAt;
    if (dark == null) return _atNight(plan, e, now);
    final sunset = plan.today.sunset;
    final light = sunset == null || sunset.isBefore(now)
        ? 'Ya se ha puesto el sol y a las ${_hhmm(dark)} no se verá sin linterna'
        : 'Anochece a las ${_hhmm(sunset)} y a las ${_hhmm(dark)} ya no se ve';
    final target = plan.target, leaveBy = plan.leaveBy;
    if (target != null && leaveBy != null) {
      final km = (plan.distanceM! / 1000).toStringAsFixed(1).replaceAll('.', ',');
      final dir = Geo.compass(Geo.bearingDeg(plan.here, target.point));
      final walk = 'Volver son ≈ ${_hm(plan.walkMinutes!)} ($km km al $dir)';
      if (!now.isBefore(leaveBy)) {
        return Alert(
          source: _src,
          at: now,
          ruleId: 'dark_critical',
          level: AlertLevel.critical,
          title: 'No llegas con luz a ${target.name}',
          body:
              '$light. $walk: llegarías hacia las ${_hhmm(plan.arrival!)}, de noche. '
              'Saca el frontal y abrígate ahora; si no conoces el camino, para en un sitio seguro mientras haya luz.',
          confidence: e.accuracyM <= 50 ? 0.8 : 0.6,
          why: _whyDark,
          bypass: true,
        );
      }
      if (!now.isBefore(leaveBy.subtract(warnAhead))) {
        return Alert(
          source: _src,
          at: now,
          ruleId: 'dark_warning',
          level: AlertLevel.warning,
          title: 'Sal antes de las ${_hhmm(leaveBy)} hacia ${target.name}',
          body: '$light. $walk.',
          confidence: e.accuracyM <= 50 ? 0.8 : 0.6,
          why: _whyDark,
          bypass: true,
        );
      }
      return null;
    }
    // Sin sitio al que volver (o ya estás en él): solo si te alejaste o no hay nada marcado.
    final hasPoints = board.latest<WaypointsChanged>()?.waypoints.isNotEmpty ?? false;
    if (hasPoints || sunset == null || now.isBefore(sunset.subtract(infoAhead)) || now.isAfter(sunset)) return null;
    return Alert(
      source: _src,
      at: now,
      ruleId: 'dark_info',
      level: AlertLevel.info,
      title: 'Anochece a las ${_hhmm(sunset)}',
      body:
          'Queda ≈ ${_hm(dark.difference(now).inMinutes)} de luz para andar. '
          'Guarda dónde está el campamento o el coche (Supervivencia, Brújula) y te diré a qué hora salir para volver con luz.',
    );
  }

  /// Ya es de noche y estás lejos de tu sitio: antes la regla callaba justo
  /// cuando más falta hacía.
  Alert? _atNight(DaylightPlan plan, LocationFix e, DateTime now) {
    final target = plan.target, walk = plan.walkMinutes;
    if (plan.isLight || target == null || walk == null) return null;
    final km = (plan.distanceM! / 1000).toStringAsFixed(1).replaceAll('.', ',');
    final dir = Geo.compass(Geo.bearingDeg(plan.here, target.point));
    final dawn = plan.nextLight;
    return Alert(
      source: _src,
      at: now,
      ruleId: 'dark_night',
      level: AlertLevel.warning,
      title: 'Es de noche y estás a $km km de ${target.name}',
      body:
          'Volver son ≈ ${_hm(walk)} ($km km al $dir), a oscuras. '
          'Usa el frontal y ve despacio; si no conoces el camino, abrígate y espera en un sitio seguro'
          '${dawn == null ? '' : ' hasta que haya luz (hacia las ${_hhmm(dawn)})'}.',
      confidence: e.accuracyM <= 50 ? 0.8 : 0.6,
      why: _whyDark,
      bypass: true,
    );
  }

  static const _whyDark = ['Tu posición, la distancia a tu sitio y la hora a la que deja de verse.'];

  static String _hhmm(DateTime t) {
    final l = t.toLocal();
    return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  static String _hm(int m) => m >= 60 ? '${m ~/ 60} h ${(m % 60).toString().padLeft(2, '0')} min' : '$m min';
}

List<Rule> defaultRules() => [
  StormRule(),
  BatteryRule(),
  ApproachRule(),
  PeerAlertRule(),
  ReturnRule(),
  DarknessRule(),
  FamilyPlanRule(),
  DangerZoneRule(),
  DrillDueRule(),
];

/// Alguien contesta «necesito ayuda» al pase de lista → aviso urgente con
/// el plan familiar a mano. (Un SOS ya avisa por [PeerAlertRule], que añade
/// el plan al mismo aviso: una notificación, no dos.)
class FamilyPlanRule implements Rule {
  @override
  Duration get cooldown => const Duration(minutes: 10);

  @override
  Alert? evaluate(AppEvent e, Blackboard board, DateTime now) {
    if (e is! MeshRollCallReply || e.ok) return null;
    final plan = planLines(board, e.byName, null);
    return Alert(
      source: _src,
      at: now,
      ruleId: 'plan:${e.byName}',
      level: AlertLevel.critical,
      title: '${e.byName} necesita ayuda',
      body: plan.isEmpty ? 'Ha contestado «Necesito ayuda» a tu pase de lista.' : plan.join(' '),
      bypass: true,
    );
  }

  /// El plan familiar aplicado a este momento: dónde os juntáis y a qué
  /// distancia estás, dónde está quien pide ayuda, cuándo ir y a quién
  /// avisar fuera. Cruza el plan, los puntos marcados, el GPS y la malla.
  static List<String> planLines(Blackboard board, String who, GeoPoint? where) {
    final plan = board.latest<FamilyPlanChanged>()?.plan;
    final here = board.latest<LocationFix>()?.point;
    final whereLine = here != null && where != null ? '$who está ${Geo.relative(here, where)}.' : null;
    if (plan == null || plan.isEmpty) return [?whereLine];
    final meetingPoint = _waypointNamed(board, plan.meeting);
    return [
      ?whereLine,
      if (plan.meeting.trim().isNotEmpty)
        'Plan: encuentro en ${plan.meeting.trim()}'
            '${here != null && meetingPoint != null ? ' (${Geo.relative(here, meetingPoint)}, ${Geo.walkMinutes(Geo.distanceM(here, meetingPoint))} min andando)' : ''}.',
      if (plan.backup.trim().isNotEmpty) 'Si no se puede: ${plan.backup.trim()}.',
      'Cuándo: ${plan.when.text}.',
      if (plan.outsideContact.trim().isNotEmpty) 'Avisa a ${plan.outsideContact.trim()}.',
    ];
  }

  static GeoPoint? _waypointNamed(Blackboard board, String name) {
    final n = name.trim().toLowerCase();
    if (n.isEmpty) return null;
    for (final w in board.latest<WaypointsChanged>()?.waypoints ?? const <Waypoint>[]) {
      if (w.name.trim().toLowerCase() == n) return w.point;
    }
    return null;
  }
}

/// El grupo está junto (varios móviles al alcance) y hace tiempo que no
/// ensayáis el plan → buen momento para un simulacro. Una vez por semana
/// como mucho.
class DrillDueRule implements Rule {
  @override
  Duration get cooldown => const Duration(days: 7);

  @override
  Alert? evaluate(AppEvent e, Blackboard board, DateTime now) {
    if (e is! MeshPeers || e.count < 2) return null;
    final plan = board.latest<FamilyPlanChanged>()?.plan;
    if (plan == null || plan.isEmpty || !plan.drillDue(now)) return null;
    return Alert(
      source: _src,
      at: now,
      ruleId: 'plan:drill',
      level: AlertLevel.info,
      title: 'Estáis juntos: buen momento para un simulacro',
      body: plan.lastDrill == null
          ? 'Aún no habéis ensayado el plan familiar. Tarda dos minutos: Grupo → Plan familiar → Hacer un simulacro.'
          : 'El último fue hace ${now.difference(plan.lastDrill!).inDays} días. Grupo → Plan familiar → Hacer un simulacro.',
    );
  }
}
