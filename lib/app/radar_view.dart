import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../core/blackboard.dart';
import '../core/events.dart';

/// Radar de distancia. Honesto: el Bluetooth de un móvil mide distancia
/// aproximada, no dirección. El ángulo de cada punto es fijo por dispositivo
/// solo para poder distinguirlos.
class RadarView extends StatelessWidget {
  const RadarView({super.key, required this.board});
  final Blackboard board;

  static const maxRangeM = 100.0;

  @override
  Widget build(BuildContext context) {
    final latestByKey = <String, ProximityDetected>{};
    for (final p in board.recent<ProximityDetected>(since: const Duration(seconds: 30))) {
      latestByKey.putIfAbsent(p.key, () => p); // recent() va del más nuevo al más viejo
    }
    final contacts = latestByKey.values.toList()..sort((a, b) => a.distanceM.compareTo(b.distanceM));
    final scheme = Theme.of(context).colorScheme;

    return LayoutBuilder(
      builder: (context, box) {
        // El radar ocupa como mucho la mitad de la altura: cabe en vertical y apaisado.
        final side = min(box.maxWidth - 32, box.maxHeight * 0.5);
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox.square(
                dimension: side,
                child: CustomPaint(painter: _RadarPainter(contacts, scheme)),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Anillos: 10 m · 30 m · 100 m. Distancia estimada (±50 %). '
                'La dirección no se puede medir con el Bluetooth del móvil. Rojo = se acerca.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12),
              ),
            ),
            Expanded(
              child: ListView(
                children: [
                  for (final c in contacts)
                    ListTile(
                      dense: true,
                      leading: Icon(
                        c.approaching ? Icons.call_received : Icons.circle_outlined,
                        color: c.approaching ? scheme.error : null,
                      ),
                      title: Text(c.label?.isNotEmpty == true ? c.label! : 'Dispositivo ${c.key}'),
                      trailing: Text('~${c.distanceM.round()} m · ${c.rssi} dBm'),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _RadarPainter extends CustomPainter {
  _RadarPainter(this.contacts, this.scheme);
  final List<ProximityDetected> contacts;
  final ColorScheme scheme;

  /// Escala logarítmica para que 1 m y 100 m quepan.
  double _radius(double meters, double r) => r * (log(meters.clamp(1, RadarView.maxRangeM)) / log(RadarView.maxRangeM));

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..color = scheme.primary.withValues(alpha: 0.4);
    for (final m in [10.0, 30.0, 100.0]) {
      canvas.drawCircle(c, _radius(m, r), ring);
    }
    canvas.drawCircle(c, 4, Paint()..color = scheme.primary);
    for (final p in contacts) {
      final angle = (int.parse(p.key.substring(0, 4), radix: 16) / 0xFFFF) * 2 * pi;
      final d = _radius(p.distanceM, r);
      canvas.drawCircle(
        c + Offset(cos(angle) * d, sin(angle) * d),
        p.approaching ? 7 : 5,
        Paint()..color = p.approaching ? scheme.error : scheme.tertiary,
      );
    }
  }

  @override
  bool shouldRepaint(_RadarPainter old) => true;
}
