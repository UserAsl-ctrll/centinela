import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/module.dart';
import '../../core/module_host.dart';
import '../ui/appearance.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';

/// Lienzo de módulos: qué hay activo y cómo fluyen los eventos entre ellos.
class ModulesScreen extends StatelessWidget {
  const ModulesScreen({super.key, required this.host, this.onBack});
  final ModuleHost host;

  /// Con valor, la pantalla va encima de las pestañas y muestra «Volver».
  final VoidCallback? onBack;

  /// Ajustes: el tema y qué módulos trabajan. Se abre desde la cabecera del Panel.
  static Future<void> open(BuildContext context, ModuleHost host) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (ctx) => Scaffold(
        body: ModulesScreen(host: host, onBack: () => Navigator.of(ctx).maybePop()),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return DottedBackground(
      child: SafeArea(
        bottom: false,
        child: ValueListenableBuilder(
          valueListenable: host.status,
          builder: (context, status, _) => ListView(
            padding: EdgeInsets.fromLTRB(16, 8, 16, onBack == null ? Ui.navClearance : 32),
            children: [
              if (onBack case final back?) ...[
                Row(children: [RoundOutlineButton(icon: Icons.arrow_back_rounded, tooltip: 'Volver', onPressed: back)]),
                const SizedBox(height: 14),
              ],
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Ajustes', style: Txt.headline),
                    const SizedBox(height: 4),
                    Text(
                      'El tema y los módulos. Cada módulo trabaja solo; se ayudan enviándose señales (líneas rojas).',
                      style: Txt.bodySoft,
                    ),
                    if (_hasAppearance(context)) ...[
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Icon(Icons.dark_mode_outlined, size: 18, color: Ui.inkSoft),
                          const SizedBox(width: 8),
                          Expanded(child: Text('Tema', style: Txt.label)),
                          const AppearanceToggle(),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 20),
              LayoutBuilder(
                builder: (context, box) => _FlowCanvas(
                  width: box.maxWidth,
                  modules: host.modules,
                  status: status,
                  onOpen: (m) => _details(context, m, status[m.id]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// En tests que montan la pantalla sin AppearanceScope no se muestra el selector.
  static bool _hasAppearance(BuildContext context) => AppearanceScope.maybeOf(context) != null;

  void _details(BuildContext context, SurvivalModule m, ModuleStatus? s) {
    final look = ModuleLook.of(m.id);
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconSquare(icon: look.icon, color: look.color, iconColor: look.iconColor, size: 44),
                const SizedBox(width: 12),
                Expanded(child: Text(m.name, style: Txt.title)),
                _StatusTag(s),
              ],
            ),
            const SizedBox(height: 14),
            Text(m.description, style: Txt.body.copyWith(fontSize: 15)),
            const SizedBox(height: 10),
            Text('Consumo: ${_cost(m.energyCost)}', style: Txt.bodySoft),
            if (s?.message != null) ...[
              const SizedBox(height: 10),
              Text(s!.message!, style: Txt.bodySoft.copyWith(color: Ui.ink)),
            ],
          ],
        ),
      ),
    );
  }

  static String _cost(EnergyCost c) => switch (c) {
    EnergyCost.low => 'bajo',
    EnergyCost.medium => 'medio',
    EnergyCost.high => 'alto',
  };
}

/// Aspecto de cada módulo en el lienzo. Un módulo nuevo sin entrada aquí
/// sale igual, con aspecto neutro y colocado al final.
class ModuleLook {
  const ModuleLook(this.icon, this.color, this.iconColor, {this.col, this.row});
  final IconData icon;
  final Color color;
  final Color iconColor;
  final int? col;
  final double? row;

  // Columna izquierda: sensores que alimentan a Inteligencia de lado a lado.
  // Columna derecha: navegación arriba, Inteligencia y lo que sale de ella.
  static Map<String, ModuleLook> get _known => {
    'compass': ModuleLook(Icons.explore_outlined, Color(0xFF8E6CEF), Colors.white, col: 0, row: 0),
    'navigation': ModuleLook(Icons.map_outlined, Color(0xFFF5A524), Ui.onAccent, col: 1, row: 0),
    'environment': ModuleLook(Icons.cloud_outlined, Ui.cobalt, Colors.white, col: 0, row: 1),
    'energy': ModuleLook(Icons.battery_charging_full_rounded, Ui.lime, Ui.onAccent, col: 0, row: 2),
    'intel': ModuleLook(Icons.psychology_outlined, Ui.magenta, Colors.white, col: 1, row: 2),
    'radar_ble': ModuleLook(Icons.radar_rounded, Color(0xFFE5484D), Colors.white, col: 0, row: 3),
    'mesh': ModuleLook(Icons.hub_outlined, Color(0xFF5BD96B), Ui.onAccent, col: 1, row: 4),
    'background': ModuleLook(Icons.notifications_active_outlined, Ui.ink, Ui.onInk, col: 0, row: 5),
    // Vigía mundial: sus avisos salen por notificación y, si son rojos, por la malla.
    'osint': ModuleLook(Icons.public_rounded, Color(0xFF1E9BF0), Colors.white, col: 1, row: 5),
  };

  static ModuleLook of(String id) => _known[id] ?? ModuleLook(Icons.extension_outlined, Ui.track, Ui.ink);

  /// Flujo de eventos (de → a). Solo se pintan las de módulos presentes.
  static const edges = [
    ('environment', 'intel'),
    ('energy', 'intel'),
    ('radar_ble', 'intel'),
    ('navigation', 'intel'),
    ('navigation', 'compass'),
    ('intel', 'mesh'),
    ('intel', 'background'),
    ('mesh', 'background'),
    ('osint', 'mesh'),
    ('osint', 'background'),
  ];
}

class _FlowCanvas extends StatelessWidget {
  const _FlowCanvas({required this.width, required this.modules, required this.status, required this.onOpen});
  final double width;
  final List<SurvivalModule> modules;
  final Map<String, ModuleStatus> status;
  final ValueChanged<SurvivalModule> onOpen;

  static const nodeH = 132.0;
  static const rowGap = 34.0;
  static const colGap = 40.0;

  @override
  Widget build(BuildContext context) {
    final nodeW = (width - colGap) / 2;
    final rects = <String, Rect>{};
    var extraRow = 1 + ModuleLook._known.values.map((l) => l.row ?? 0).fold<double>(0, max);
    var extraCol = 0;
    for (final m in modules) {
      final look = ModuleLook.of(m.id);
      final (col, row) = look.col != null ? (look.col!, look.row!) : (extraCol, extraRow);
      if (look.col == null) {
        extraCol = 1 - extraCol;
        if (extraCol == 0) extraRow++;
      }
      rects[m.id] = Rect.fromLTWH(col * (nodeW + colGap), row * (nodeH + rowGap), nodeW, nodeH);
    }
    final height = rects.values.fold<double>(0, (h, r) => max(h, r.bottom)) + 8;
    final edges = [
      for (final (a, b) in ModuleLook.edges)
        if (rects[a] != null && rects[b] != null) (rects[a]!, rects[b]!),
    ];

    return SizedBox(
      height: height,
      child: Stack(
        children: [
          Positioned.fill(child: CustomPaint(painter: _EdgePainter(edges))),
          for (final m in modules)
            Positioned.fromRect(
              rect: rects[m.id]!,
              child: _ModuleNode(module: m, status: status[m.id], onTap: () => onOpen(m)),
            ),
        ],
      ),
    );
  }
}

class _ModuleNode extends StatelessWidget {
  const _ModuleNode({required this.module, required this.status, required this.onTap});
  final SurvivalModule module;
  final ModuleStatus? status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = ModuleLook.of(module.id);
    final problem = status?.state == ModuleState.unavailable || status?.state == ModuleState.error;
    return Material(
      color: Ui.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: Ui.outline, width: 1.2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconSquare(icon: look.icon, color: look.color, iconColor: look.iconColor, size: 34),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Align(alignment: Alignment.topRight, child: _StatusTag(status)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(module.name, style: Txt.label.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
              const SizedBox(height: 3),
              Expanded(
                child: Text(
                  problem && status?.message != null ? status!.message! : module.description,
                  style: Txt.bodySoft.copyWith(fontSize: 12, height: 1.3),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusTag extends StatelessWidget {
  const _StatusTag(this.status);
  final ModuleStatus? status;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, icon, label) = switch (status?.state) {
      ModuleState.running => (Ui.lime, Ui.onAccent, Icons.check_box_rounded, 'Activo'),
      ModuleState.unavailable => (Ui.track, Ui.inkSoft, Icons.block_rounded, 'No disp.'),
      ModuleState.error => (Tone.red.bg, Tone.red.fg, Icons.error_rounded, 'Error'),
      _ => (Ui.track, Ui.inkSoft, Icons.hourglass_empty_rounded, 'Arranca'),
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 4, 8, 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Txt.label.copyWith(fontSize: 11, color: fg, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// Conectores rojos con extremos redondos, como en un lienzo de flujo.
class _EdgePainter extends CustomPainter {
  _EdgePainter(this.edges);
  final List<(Rect, Rect)> edges;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Ui.connector;
    final cap = Paint()..color = Ui.card;
    final capRing = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Ui.connector;

    for (final (a, b) in edges) {
      final (from, to, horizontal) = _anchors(a, b);
      final Offset c1, c2;
      if (horizontal) {
        final d = (to.dx - from.dx) / 2;
        c1 = from + Offset(d, 0);
        c2 = to - Offset(d, 0);
      } else {
        final d = max(28.0, (to.dy - from.dy).abs() / 2);
        c1 = from + Offset(0, d);
        c2 = to - Offset(0, d);
      }
      canvas.drawPath(
        Path()
          ..moveTo(from.dx, from.dy)
          ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, to.dx, to.dy),
        line,
      );
      for (final p in [from, to]) {
        canvas
          ..drawCircle(p, 5, cap)
          ..drawCircle(p, 5, capRing);
      }
    }
  }

  /// Columnas distintas y como mucho una fila de diferencia → de lado a lado;
  /// si no → de abajo (origen) a arriba (destino).
  static (Offset, Offset, bool) _anchors(Rect a, Rect b) {
    final otherColumn = (a.left - b.left).abs() > 1;
    final nearRows = (a.center.dy - b.center.dy).abs() <= a.height + _FlowCanvas.rowGap + 1;
    if (otherColumn && nearRows) {
      return a.left < b.left ? (a.centerRight, b.centerLeft, true) : (a.centerLeft, b.centerRight, true);
    }
    return (a.bottomCenter, b.topCenter, false);
  }

  @override
  bool shouldRepaint(_EdgePainter old) => true;
}
