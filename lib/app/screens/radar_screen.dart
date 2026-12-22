import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/events.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';

/// Radar de distancia. Honesto: el Bluetooth de un móvil mide distancia
/// aproximada, no dirección. El ángulo de cada punto es fijo por dispositivo
/// solo para poder distinguirlos.
class RadarScreen extends StatelessWidget {
  const RadarScreen({super.key, required this.board, this.onBack});
  final Blackboard board;

  /// Con valor, la pantalla va encima de las pestañas y muestra «Volver».
  final VoidCallback? onBack;

  static const maxRangeM = 100.0;

  /// Se abre desde la tarjeta «Cerca» del Panel y se repinta con cada lectura.
  static Future<void> open(BuildContext context, Blackboard board) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (ctx) => Scaffold(
        body: ListenableBuilder(
          listenable: board,
          builder: (ctx, _) => RadarScreen(board: board, onBack: () => Navigator.of(ctx).maybePop()),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final latestByKey = <String, ProximityDetected>{};
    for (final p in board.recent<ProximityDetected>(since: const Duration(seconds: 30))) {
      latestByKey.putIfAbsent(p.key, () => p); // recent() va del más nuevo al más viejo
    }
    final contacts = latestByKey.values.toList()..sort((a, b) => a.distanceM.compareTo(b.distanceM));
    final approaching = contacts.where((c) => c.approaching).length;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, onBack == null ? Ui.navClearance : 32),
        children: [
          if (onBack case final back?) ...[
            Row(children: [RoundOutlineButton(icon: Icons.arrow_back_rounded, tooltip: 'Volver', onPressed: back)]),
            const SizedBox(height: 14),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(child: Text('Radar', style: Txt.headline)),
                Text('${contacts.length} al alcance', style: Txt.bodySoft),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SurfaceCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  children: [
                    TagPill(
                      icon: Icons.radar_rounded,
                      label: approaching == 0
                          ? 'Sin movimiento'
                          : approaching == 1
                          ? '1 se acerca'
                          : '$approaching se acercan',
                      tone: approaching > 0 ? Tone.red : Tone.green,
                    ),
                    const Spacer(),
                    Flexible(
                      child: Text(
                        'últimos 30 s',
                        overflow: TextOverflow.ellipsis,
                        style: Txt.bodySoft.copyWith(fontSize: 12),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                LayoutBuilder(
                  builder: (context, box) {
                    final side = min(box.maxWidth, 320.0);
                    return SizedBox.square(
                      dimension: side,
                      child: CustomPaint(painter: _RadarPainter(contacts)),
                    );
                  },
                ),
                const SizedBox(height: 8),
                Text(
                  'Anillos a 10, 30 y 100 m. Distancia estimada (±50 %). '
                  'El Bluetooth del móvil no mide la dirección.',
                  textAlign: TextAlign.center,
                  style: Txt.bodySoft.copyWith(fontSize: 12),
                ),
              ],
            ),
          ),
          if (contacts.isNotEmpty) ...[
            const SizedBox(height: Ui.gap),
            SurfaceCard(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Column(
                children: [
                  for (var i = 0; i < contacts.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: Ui.line),
                    _ContactRow(contacts[i]),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ContactRow extends StatelessWidget {
  const _ContactRow(this.c);
  final ProximityDetected c;

  @override
  Widget build(BuildContext context) {
    final tone = c.approaching ? Tone.red : Tone.neutral;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          IconSquare(
            icon: c.approaching ? Icons.call_received_rounded : Icons.bluetooth_rounded,
            color: tone.bg,
            iconColor: tone.fg,
            size: 34,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.label?.isNotEmpty == true ? c.label! : 'Dispositivo ${c.key}',
                  style: Txt.label.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                Text(c.approaching ? 'Se acerca · ${c.rssi} dBm' : '${c.rssi} dBm', style: Txt.bodySoft),
              ],
            ),
          ),
          Text('~${c.distanceM.round()} m', style: Txt.title.copyWith(fontSize: 18)),
        ],
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  _RadarPainter(this.contacts);
  final List<ProximityDetected> contacts;

  /// Escala logarítmica para que 1 m y 100 m quepan.
  double _radius(double meters, double r) =>
      r * (log(meters.clamp(1, RadarScreen.maxRangeM)) / log(RadarScreen.maxRangeM));

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 4;

    // Fondo: disco suave y punteado interior.
    canvas.drawCircle(c, r, Paint()..color = Color.lerp(Ui.card, Ui.bg, 0.6)!);
    final dot = Paint()..color = Ui.outline;
    for (var y = c.dy - r; y < c.dy + r; y += 14) {
      for (var x = c.dx - r; x < c.dx + r; x += 14) {
        if ((Offset(x, y) - c).distance < r - 6) canvas.drawCircle(Offset(x, y), 0.8, dot);
      }
    }

    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = Ui.outline;
    for (final m in [10.0, 30.0, 100.0]) {
      final rr = _radius(m, r);
      canvas.drawCircle(c, rr, ring);
      final tp = TextPainter(
        text: TextSpan(text: '${m.round()} m', style: Txt.caption.copyWith(fontSize: 10, letterSpacing: 0)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, c + Offset(-tp.width / 2, -rr - tp.height - 1));
    }

    // Tú, en el centro.
    canvas.drawCircle(c, 14, Paint()..color = Ui.lime.withValues(alpha: 0.55));
    canvas.drawCircle(c, 6, Paint()..color = Ui.ink);

    for (final p in contacts) {
      final angle = (int.parse(p.key.substring(0, 4), radix: 16) / 0xFFFF) * 2 * pi;
      final d = _radius(p.distanceM, r);
      final at = c + Offset(cos(angle) * d, sin(angle) * d);
      final color = p.approaching ? Tone.red.fg : Ui.ink;
      if (p.approaching) canvas.drawCircle(at, 13, Paint()..color = Tone.red.fg.withValues(alpha: 0.18));
      canvas.drawCircle(at, 7.5, Paint()..color = Ui.card); // anillo de separación
      canvas.drawCircle(at, 5.5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_RadarPainter old) => true;
}
