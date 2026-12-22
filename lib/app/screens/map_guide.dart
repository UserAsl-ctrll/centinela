import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/coords.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../../core/geo.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'map_screen.dart' show WaypointLook, fmtDistance;

/// Hacia dónde guía el mapa: el punto elegido con «Ir aquí» o, si no hay
/// ninguno, el campamento.
Waypoint? navTarget(Blackboard b) {
  final ws = b.latest<WaypointsChanged>()?.waypoints ?? const <Waypoint>[];
  final id = b.latest<NavTargetChanged>()?.waypointId;
  return ws.where((w) => w.id == id).firstOrNull ?? ws.where((w) => w.kind == WaypointKind.camp).firstOrNull;
}

/// La brújula, solo si la lectura es reciente (publica al menos cada segundo).
HeadingChanged? freshHeading(Blackboard b, DateTime now) {
  final h = b.latest<HeadingChanged>();
  return h != null && now.difference(h.at) < const Duration(seconds: 3) ? h : null;
}

/// Distancia a la que se da por llegado: el error del GPS, con un mínimo.
double arrivedWithinM(LocationFix f) => max(15, f.accuracyM);

/// Las tres formas de dar una posición, cada una con su botón de copiar.
class CoordsBlock extends StatelessWidget {
  const CoordsBlock({super.key, required this.point});
  final GeoPoint point;

  @override
  Widget build(BuildContext context) {
    Widget row(String label, String value) => Row(
      children: [
        SizedBox(width: 64, child: Text(label, style: Txt.bodySoft.copyWith(fontSize: 12))),
        Expanded(
          child: Text(value, style: Txt.label.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
        ),
        IconButton(
          tooltip: 'Copiar $label',
          visualDensity: VisualDensity.compact,
          icon: Icon(Icons.copy_rounded, size: 17, color: Ui.inkSoft),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: value));
            ScaffoldMessenger.maybeOf(context)
                ?.showSnackBar(SnackBar(content: Text('Copiado: $value'), duration: const Duration(seconds: 2)));
          },
        ),
      ],
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
      decoration: BoxDecoration(color: Ui.bg, borderRadius: BorderRadius.circular(Ui.rInner)),
      child: Column(
        children: [
          row('Grados', Coords.decimal(point)),
          row('GMS', Coords.dms(point)),
          row('UTM', Coords.utmText(point)),
        ],
      ),
    );
  }
}

/// Pantalla de guiado: una flecha grande que apunta al destino usando la
/// brújula del móvil, la distancia y cuánto queda andando. Sin destino, es
/// una brújula.
class GuideScreen extends StatelessWidget {
  const GuideScreen({super.key, required this.board, required this.bus, required this.now, this.onBack});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;
  final VoidCallback? onBack;

  static Future<void> open(BuildContext context, Blackboard board, EventBus bus, DateTime Function() now) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (ctx) => Scaffold(
            body: ListenableBuilder(
              listenable: board,
              builder: (ctx, _) =>
                  GuideScreen(board: board, bus: bus, now: now, onBack: () => Navigator.of(ctx).maybePop()),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final target = navTarget(board);
    final fix = board.latest<LocationFix>();
    final h = freshHeading(board, now());
    final compassOk = h != null && !h.needsCalibration;

    final double? distance;
    final double? bearing;
    if (target != null && fix != null) {
      distance = Geo.distanceM(fix.point, target.point);
      bearing = Geo.bearingDeg(fix.point, target.point);
    } else {
      distance = null;
      bearing = null;
    }
    final arrived = distance != null && distance <= arrivedWithinM(fix!);
    // Con brújula, la flecha es relativa al móvil (arriba = de frente).
    // Sin ella, apunta con el norte arriba y hay que orientarse con otra cosa.
    final turn = bearing != null && compassOk ? Geo.turnDeg(h.deg, bearing) : null;
    final aligned = turn != null && turn.abs() <= 10;

    final String title;
    final String subtitle;
    if (target == null) {
      title = 'Brújula';
      subtitle = 'Marca un punto en el mapa y pulsa «Ir aquí» para que te guíe.';
    } else if (fix == null) {
      title = target.name;
      subtitle = 'Esperando al GPS para calcular la dirección…';
    } else if (arrived) {
      title = target.name;
      subtitle = 'Has llegado (a menos de ${fmtDistance(arrivedWithinM(fix))}).';
    } else {
      title = target.name;
      subtitle =
          'Rumbo ${bearing!.round()}° (${Geo.compass(bearing)}) · ≈ ${fmtDuration(Geo.walkMinutes(distance!))} andando';
    }

    final (icon, bg, fg, _) = target == null
        ? (Icons.explore_rounded, Ui.ink, Ui.onInk, '')
        : WaypointLook.of(target.kind);

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (onBack case final back?) ...[
            Row(
              children: [RoundOutlineButton(icon: Icons.arrow_back_rounded, tooltip: 'Volver', onPressed: back)],
            ),
            const SizedBox(height: 14),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                IconSquare(icon: icon, color: bg, iconColor: fg, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: Txt.headline, maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(subtitle, style: Txt.bodySoft),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SurfaceCard(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
            child: Column(
              children: [
                SizedBox(
                  width: 260,
                  height: 260,
                  child: CustomPaint(
                    painter: _DialPainter(
                      // La rosa gira para que su N señale el norte real.
                      northDeg: compassOk ? -h.deg : 0,
                      arrowDeg: arrived ? null : (turn ?? bearing),
                      aligned: aligned,
                      ink: Ui.ink,
                      faint: Ui.inkFaint,
                      line: Ui.line,
                      north: Tone.red.fg,
                      good: Ui.lime,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                if (distance != null && !arrived)
                  BigNumber(value: fmtDistance(distance).split(' ').first, unit: fmtDistance(distance).split(' ').last)
                else if (arrived)
                  Icon(Icons.flag_rounded, size: 48, color: Tone.green.fg),
                const SizedBox(height: 10),
                _hint(h, turn, arrived, bearing),
              ],
            ),
          ),
          if (target != null) ...[const SizedBox(height: 12), CoordsBlock(point: target.point)],
          if (fix != null) ...[
            const SizedBox(height: 12),
            Text(
              'Tú: ${Coords.utmText(fix.point)} · ±${fix.accuracyM.round()} m'
              '${fix.altitudeM == null ? '' : ' · ${fix.altitudeM!.round()} m de altitud'}',
              style: Txt.bodySoft.copyWith(fontSize: 12),
              textAlign: TextAlign.center,
            ),
          ],
          if (target != null && target.kind != WaypointKind.camp) ...[
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () {
                bus.publish(NavTargetChanged(source: 'ui', at: now()));
                onBack?.call();
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: Ui.ink,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: const Text('Dejar de guiar'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _hint(HeadingChanged? h, double? turn, bool arrived, double? bearing) {
    final (Tone, IconData, String) hint;
    if (arrived) {
      hint = (Tone.green, Icons.check_rounded, 'Estás en el punto');
    } else if (h == null) {
      hint = (
        Tone.amber,
        Icons.explore_off_outlined,
        bearing == null ? 'Sin brújula en este móvil' : 'Sin brújula: la flecha va con el norte arriba',
      );
    } else if (h.needsCalibration) {
      hint = (Tone.amber, Icons.screen_rotation_rounded, 'Brújula imprecisa: mueve el móvil en un 8');
    } else if (turn == null) {
      hint = (Tone.neutral, Icons.explore_outlined, 'Miras al ${Geo.compass(h.deg)} (${h.deg.round()}°)');
    } else {
      final t = turn.round();
      hint = t.abs() <= 10
          ? (Tone.green, Icons.straight_rounded, 'De frente: sigue recto')
          : t.abs() >= 160
          ? (Tone.amber, Icons.u_turn_left_rounded, 'Date la vuelta')
          : t > 0
          ? (Tone.neutral, Icons.turn_right_rounded, 'Gira $t° a la derecha')
          : (Tone.neutral, Icons.turn_left_rounded, 'Gira ${-t}° a la izquierda');
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
      decoration: BoxDecoration(color: hint.$1.bg, borderRadius: BorderRadius.circular(10)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(hint.$2, size: 18, color: hint.$1.fg),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              hint.$3,
              style: Txt.label.copyWith(fontSize: 14, color: hint.$1.fg, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// Esfera de brújula: rosa con el norte en rojo y una flecha gorda al destino.
class _DialPainter extends CustomPainter {
  _DialPainter({
    required this.northDeg,
    required this.arrowDeg,
    required this.aligned,
    required this.ink,
    required this.faint,
    required this.line,
    required this.north,
    required this.good,
  });
  final double northDeg;
  final double? arrowDeg;
  final bool aligned;
  final Color ink, faint, line, north, good;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 4;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = line,
    );
    // Marcas cada 10°, más largas cada 30°, y las letras cardinales.
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(northDeg * pi / 180);
    for (var d = 0; d < 360; d += 10) {
      final long = d % 30 == 0;
      final a = d * pi / 180;
      final p1 = Offset(sin(a), -cos(a)) * r;
      final p2 = Offset(sin(a), -cos(a)) * (r - (long ? 14 : 7));
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = d == 0 ? north : faint
          ..strokeWidth = long ? 2 : 1,
      );
    }
    for (final (d, label) in const [(0, 'N'), (90, 'E'), (180, 'S'), (270, 'O')]) {
      final a = d * pi / 180;
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: Txt.label.copyWith(fontSize: 15, fontWeight: FontWeight.w700, color: d == 0 ? north : ink),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final at = Offset(sin(a), -cos(a)) * (r - 30);
      canvas.save();
      canvas.translate(at.dx, at.dy);
      canvas.rotate(-northDeg * pi / 180); // las letras, siempre derechas
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
    }
    canvas.restore();

    final arrow = arrowDeg;
    if (arrow == null) return;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(arrow * pi / 180);
    final len = r - 48;
    final path = Path()
      ..moveTo(0, -len)
      ..lineTo(len * 0.42, len * 0.55)
      ..lineTo(0, len * 0.28)
      ..lineTo(-len * 0.42, len * 0.55)
      ..close();
    canvas.drawPath(path, Paint()..color = aligned ? good : ink);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.northDeg != northDeg || old.arrowDeg != arrowDeg || old.aligned != aligned || old.ink != ink;
}

/// Botón de brújula del mapa: la aguja roja señala el norte según el móvil.
class CompassButton extends StatelessWidget {
  const CompassButton({super.key, required this.heading, required this.onTap});
  final HeadingChanged? heading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final h = heading;
    return Tooltip(
      message: 'Brújula',
      child: Material(
        color: Ui.card,
        shape: const CircleBorder(),
        elevation: 3,
        shadowColor: const Color(0x33000000),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox.square(
            dimension: 48,
            child: h == null
                ? Icon(Icons.explore_outlined, size: 22, color: Ui.ink)
                : Transform.rotate(
                    angle: -h.deg * pi / 180,
                    child: CustomPaint(
                      painter: _NeedlePainter(north: Tone.red.fg, south: Ui.inkFaint),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _NeedlePainter extends CustomPainter {
  _NeedlePainter({required this.north, required this.south});
  final Color north, south;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    const l = 15.0, w = 5.0;
    canvas.drawPath(
      Path()
        ..moveTo(c.dx, c.dy - l)
        ..lineTo(c.dx + w, c.dy)
        ..lineTo(c.dx - w, c.dy)
        ..close(),
      Paint()..color = north,
    );
    canvas.drawPath(
      Path()
        ..moveTo(c.dx, c.dy + l)
        ..lineTo(c.dx + w, c.dy)
        ..lineTo(c.dx - w, c.dy)
        ..close(),
      Paint()..color = south,
    );
  }

  @override
  bool shouldRepaint(_NeedlePainter old) => old.north != north || old.south != south;
}

/// Línea discontinua del punto donde estás al destino, en línea recta.
class GuideLine extends StatelessWidget {
  const GuideLine({super.key, required this.from, required this.to});
  final Offset from;
  final Offset to;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomPaint(size: Size.infinite, painter: _LinePainter(from, to, Ui.ink)),
  );
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.from, this.to, this.color);
  final Offset from, to;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final d = to - from;
    final len = d.distance;
    if (len < 30) return;
    final u = d / len;
    final halo = Paint()
      ..color = Ui.card
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    final ink = Paint()
      ..color = color
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    // Empieza fuera del círculo de tu posición y acaba antes del marcador.
    for (var s = 14.0; s < len - 20; s += 14) {
      final a = from + u * s, b = from + u * min(s + 7, len - 20);
      canvas
        ..drawLine(a, b, halo)
        ..drawLine(a, b, ink);
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.from != from || old.to != to || old.color != color;
}

/// Mis puntos: lista por cercanía, ir a cualquiera, y escribir coordenadas
/// que te den (un aviso de rescate, un mensaje, un mapa de papel).
Future<void> showPointsSheet(
  BuildContext context, {
  required List<Waypoint> waypoints,
  required LocationFix? fix,
  required String? targetId,
  required void Function(Waypoint w) onGo,
  required void Function(Waypoint w) onShow,
  required void Function(GeoPoint p) onCoords,
}) {
  final input = TextEditingController();
  String? error;
  final sorted = [...waypoints];
  if (fix != null) {
    sorted.sort((a, b) => Geo.distanceM(fix.point, a.point).compareTo(Geo.distanceM(fix.point, b.point)));
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheet) => Padding(
        padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(ctx).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
          child: ListView(
            shrinkWrap: true,
            children: [
              Text('Mis puntos', style: Txt.title),
              const SizedBox(height: 4),
              Text('Para marcar cualquier sitio, mantén el dedo sobre el mapa.', style: Txt.bodySoft),
              const SizedBox(height: 16),
              Caption('Ir a unas coordenadas'),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                      decoration: BoxDecoration(color: Ui.bg, borderRadius: BorderRadius.circular(Ui.rInner)),
                      child: TextField(
                        controller: input,
                        style: Txt.body,
                        decoration: InputDecoration(
                          hintText: '36.8123, -2.1234  ·  30S 578189 4074409',
                          hintStyle: Txt.body.copyWith(color: Ui.inkFaint, fontSize: 13),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () {
                      final p = Coords.parse(input.text);
                      if (p == null) {
                        setSheet(
                          () =>
                              error = 'No entiendo esas coordenadas. Prueba «36.81, -2.12» o UTM «30S 578189 4074409».',
                        );
                        return;
                      }
                      Navigator.pop(ctx);
                      onCoords(p);
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: Ui.ink,
                      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 18),
                    ),
                    child: const Text('Buscar'),
                  ),
                ],
              ),
              if (error case final e?) ...[
                const SizedBox(height: 6),
                Text(e, style: Txt.bodySoft.copyWith(color: Tone.red.fg, fontSize: 12)),
              ],
              const SizedBox(height: 18),
              if (sorted.isEmpty)
                Text('Aún no has marcado ningún punto.', style: Txt.bodySoft)
              else
                for (final w in sorted)
                  _PointRow(
                    w: w,
                    fix: fix,
                    target: w.id == targetId,
                    onGo: () {
                      Navigator.pop(ctx);
                      onGo(w);
                    },
                    onShow: () {
                      Navigator.pop(ctx);
                      onShow(w);
                    },
                  ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _PointRow extends StatelessWidget {
  const _PointRow({required this.w, required this.fix, required this.target, required this.onGo, required this.onShow});
  final Waypoint w;
  final LocationFix? fix;
  final bool target;
  final VoidCallback onGo;
  final VoidCallback onShow;

  @override
  Widget build(BuildContext context) {
    final (icon, bg, fg, label) = WaypointLook.of(w.kind);
    final f = fix;
    final where = f == null
        ? label
        : '${fmtDistance(Geo.distanceM(f.point, w.point))} al ${Geo.compass(Geo.bearingDeg(f.point, w.point))}';
    return InkWell(
      onTap: onShow,
      borderRadius: BorderRadius.circular(Ui.rInner),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            IconSquare(icon: icon, color: bg, iconColor: fg, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(w.name, style: Txt.label.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
                  Text(where, style: Txt.bodySoft),
                ],
              ),
            ),
            target
                ? TagPill(icon: Icons.navigation_rounded, label: 'Guiando', tone: Tone.green)
                : TextButton(
                    onPressed: onGo,
                    style: TextButton.styleFrom(foregroundColor: Ui.ink),
                    child: const Text('Ir aquí'),
                  ),
          ],
        ),
      ),
    );
  }
}
