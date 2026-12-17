import 'blackboard.dart';
import 'events.dart';
import 'geo.dart';
import 'sun.dart';

/// Cuánta luz queda y a qué hora hay que salir para volver con luz al
/// campamento (o al coche). Lo usan la regla de inteligencia y el Panel.
///
/// La hora límite es el fin del crepúsculo civil (sol a −6°): hasta entonces
/// se ve el suelo sin linterna. Que te pille la noche lejos es de las causas
/// más habituales de rescate en montaña.
class DaylightPlan {
  const DaylightPlan({
    required this.now,
    required this.here,
    required this.today,
    required this.tomorrow,
    this.target,
    this.distanceM,
    this.walkMinutes,
  });

  final DateTime now;
  final GeoPoint here;
  final SunTimes today;
  final SunTimes tomorrow;

  /// Adónde volver (campamento; si no hay, el coche). Null si no hay ninguno o
  /// ya estás a menos de [nearM].
  final Waypoint? target;
  final double? distanceM;
  final int? walkMinutes;

  /// Más cerca de esto, ya has llegado.
  static const nearM = 300.0;

  /// Una posición más vieja que esto no sirve para calcular la vuelta.
  static const maxFixAge = Duration(hours: 6);

  /// Null sin posición GPS reciente.
  static DaylightPlan? read(Blackboard board, DateTime now) {
    final fix = board.latest<LocationFix>();
    if (fix == null || now.difference(fix.at) > maxFixAge) return null;
    final points = board.latest<WaypointsChanged>()?.waypoints ?? const <Waypoint>[];
    final target =
        points.where((w) => w.kind == WaypointKind.camp).firstOrNull ??
        points.where((w) => w.kind == WaypointKind.vehicle).firstOrNull;
    final dist = target == null ? null : Geo.distanceM(fix.point, target.point);
    final far = dist != null && dist >= nearM;
    return DaylightPlan(
      now: now,
      here: fix.point,
      today: SunTimes.on(fix.point, now),
      tomorrow: SunTimes.on(fix.point, now.add(const Duration(days: 1))),
      target: far ? target : null,
      distanceM: far ? dist : null,
      walkMinutes: far ? Geo.walkMinutes(dist) : null,
    );
  }

  bool get isLight => today.isLight(now);

  /// Hasta cuándo se ve sin linterna hoy (null con sol de medianoche o de noche).
  DateTime? get darkAt {
    final d = today.dusk;
    return d != null && isLight && d.isAfter(now) ? d : null;
  }

  /// Luz que queda (null si no aplica).
  Duration? get lightLeft => darkAt?.difference(now);

  /// Hora límite para salir hacia [target] y llegar con luz.
  DateTime? get leaveBy {
    final d = darkAt, w = walkMinutes;
    return d == null || w == null ? null : d.subtract(Duration(minutes: w));
  }

  /// Llegada estimada a [target] si sales ahora.
  DateTime? get arrival => walkMinutes == null ? null : now.add(Duration(minutes: walkMinutes!));

  /// Cuándo vuelve a haber luz (alba de hoy si aún no ha llegado, si no la de mañana).
  DateTime? get nextLight {
    final d = today.dawn;
    if (d != null && now.isBefore(d)) return d;
    return tomorrow.dawn;
  }

  /// Fracción de la luz del día que queda (0–1), para una barra.
  double get fractionLeft {
    final dawn = today.dawn, dusk = darkAt;
    if (dawn == null || dusk == null) return isLight ? 1 : 0;
    final total = dusk.difference(dawn).inSeconds;
    return total <= 0 ? 0 : (dusk.difference(now).inSeconds / total).clamp(0, 1).toDouble();
  }
}
