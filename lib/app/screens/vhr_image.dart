import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/vhr.dart';
import '../map/tile_map.dart';
import '../ui/tokens.dart';
import 'vhr_shared.dart';

// El visor de una imagen submétrica: la foto a pantalla completa con zoom,
// recuadros blancos finos con una etiqueta pequeña por clase, recuentos,
// revisión del analista (confirmar, cambiar de clase, descartar, dibujar) y
// comparación con la imagen anterior del mismo sitio. Lee el VhrBoard de la
// pizarra y publica VhrReviewed y VhrDetectRequest.

/// Colores del visor: oscuro siempre, como una mesa de fotointerpretación.
abstract final class VhrLook {
  static const bg = Color(0xFF0A0B0D);
  static const panel = Color(0xFF131518);
  static const raised = Color(0xFF1B1E22);
  static const line = Color(0xFF2A2D33);
  static const ink = Color(0xFFF2F1EE);
  static const soft = Color(0xFFA2A6AD);
  static const faint = Color(0xFF6E737B);
  static const selected = Color(0xFFFFC53D);
  static const rejected = Color(0xFFFF7A7D);
  static const good = Color(0xFF5CD08A);
  static const warn = Color(0xFFF2AE3D);

  static TextStyle text(double size, {Color color = ink, FontWeight weight = FontWeight.w400, double? height}) =>
      TextStyle(fontFamily: Ui.font, fontSize: size, color: color, fontWeight: weight, height: height);
}

// ──────────────────────────────────────────────────────── Imagen y recuadros ──

/// La foto guardada en el móvil (o un fondo oscuro si no se puede leer).
class VhrPicture extends StatelessWidget {
  const VhrPicture({super.key, required this.image, this.cacheWidth});
  final VhrImage image;

  /// Para miniaturas: se decodifica a este ancho y no a tamaño completo.
  final int? cacheWidth;

  @override
  Widget build(BuildContext context) => Image.file(
    File(image.path),
    fit: BoxFit.fill,
    gaplessPlayback: true,
    filterQuality: FilterQuality.medium,
    cacheWidth: cacheWidth,
    errorBuilder: (_, _, _) => ColoredBox(
      color: VhrLook.raised,
      child: Center(child: Icon(image.sar ? Icons.radar_rounded : Icons.image_outlined, color: VhrLook.faint)),
    ),
  );
}

/// Una imagen con sus recuadros encima (miniaturas, comparación, informe).
class VhrBoxesView extends StatelessWidget {
  const VhrBoxesView({super.key, required this.image, this.analysis, this.labels = true, this.cacheWidth});
  final VhrImage image;
  final VhrAnalysis? analysis;
  final bool labels;
  final int? cacheWidth;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      VhrPicture(image: image, cacheWidth: cacheWidth),
      if (analysis case final a?)
        IgnorePointer(
          child: CustomPaint(painter: VhrBoxesPainter(boxes: a.boxes, labels: labels)),
        ),
    ],
  );
}

/// Pinta los recuadros en coordenadas 0–1: blancos y finos (un píxel de
/// pantalla aunque se acerque la imagen), con un halo oscuro para que se lean
/// sobre hormigón claro, y una etiqueta pequeña con el color discreto de la
/// clase. Los descartados, a trazos rojos; el elegido, en ámbar.
class VhrBoxesPainter extends CustomPainter {
  VhrBoxesPainter({required this.boxes, this.selected, this.controller, this.labels = true, this.draft})
    : super(repaint: controller);
  final List<VhrBox> boxes;
  final String? selected;
  final TransformationController? controller;
  final bool labels;

  /// El recuadro que se está dibujando (0–1).
  final Rect? draft;

  static void dashed(Canvas canvas, Rect r, Paint p, double dash) {
    void line(Offset a, Offset b) {
      final len = (b - a).distance;
      if (len <= 0) return;
      final dir = (b - a) / len;
      for (var d = 0.0; d < len; d += dash * 2) {
        canvas.drawLine(a + dir * d, a + dir * math.min(d + dash, len), p);
      }
    }

    line(r.topLeft, r.topRight);
    line(r.topRight, r.bottomRight);
    line(r.bottomRight, r.bottomLeft);
    line(r.bottomLeft, r.topLeft);
  }

  void _label(Canvas canvas, Size size, Rect r, VhrBox b, double px, bool sel) {
    final tp = TextPainter(
      text: TextSpan(
        text: b.cls.label,
        style: TextStyle(
          fontFamily: Ui.font,
          fontSize: 8.5 * px,
          height: 1.15,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.15 * px,
          color: const Color(0xFFFFFFFF),
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final padH = 3.5 * px, padV = 1.5 * px, bar = 2 * px;
    final w = tp.width + padH * 2 + bar, h = tp.height + padV * 2;
    var top = r.top - h - 1.5 * px;
    if (top < 0) top = r.bottom + 1.5 * px;
    final left = math.max(0.0, math.min(r.left, size.width - w));
    final bg = Rect.fromLTWH(left, top, w, h);
    canvas.drawRRect(RRect.fromRectAndRadius(bg, Radius.circular(2 * px)), Paint()..color = const Color(0xB8000000));
    canvas.drawRect(
      Rect.fromLTWH(left, top + px, bar, h - 2 * px),
      Paint()..color = sel ? VhrLook.selected : vhrClassColor(b.cls),
    );
    tp
      ..paint(canvas, Offset(left + bar + padH, top + padV))
      ..dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = controller?.value.getMaxScaleOnAxis() ?? 1.0;
    final px = 1 / (s <= 0 ? 1 : s);
    final halo = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = px
      ..color = const Color(0x73000000);
    Rect rect(VhrBox b) => Rect.fromLTWH(b.x * size.width, b.y * size.height, b.w * size.width, b.h * size.height);
    // Descartados debajo; el elegido, encima de todo.
    final order = [
      ...boxes.where((b) => b.status == VhrBoxStatus.rejected),
      ...boxes.where((b) => b.status != VhrBoxStatus.rejected && b.id != selected),
      ...boxes.where((b) => b.status != VhrBoxStatus.rejected && b.id == selected),
    ];
    for (final b in order) {
      final r = rect(b);
      final sel = b.id == selected;
      if (b.status == VhrBoxStatus.rejected) {
        dashed(
          canvas,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = px * (sel ? 1.6 : 1)
            ..color = sel ? VhrLook.selected : VhrLook.rejected.withValues(alpha: 0.6),
          3 * px,
        );
        continue;
      }
      final confirmed = b.status == VhrBoxStatus.confirmed;
      canvas.drawRect(r.inflate(px), halo);
      canvas.drawRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = px * (sel ? 1.8 : (confirmed ? 1.25 : 1))
          ..color = sel ? VhrLook.selected : Colors.white.withValues(alpha: confirmed ? 1.0 : 0.85),
      );
      if (labels) _label(canvas, size, r, b, px, sel);
    }
    if (draft case final d?) {
      dashed(
        canvas,
        Rect.fromLTRB(d.left * size.width, d.top * size.height, d.right * size.width, d.bottom * size.height),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4 * px
          ..color = VhrLook.selected,
        4 * px,
      );
    }
  }

  @override
  bool shouldRepaint(VhrBoxesPainter old) =>
      !identical(old.boxes, boxes) || old.selected != selected || old.labels != labels || old.draft != draft;
}

// ─────────────────────────────────────────────────────────── Piezas del visor ──

/// Recuento de una clase: punto de su color, nombre y cifra.
class VhrCountChip extends StatelessWidget {
  const VhrCountChip({super.key, required this.cls, required this.count, this.dark = true});
  final VhrClass cls;
  final int count;
  final bool dark;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(9, 5, 10, 5),
    decoration: BoxDecoration(
      color: dark ? VhrLook.raised : Ui.track,
      borderRadius: BorderRadius.circular(99),
      border: Border.all(color: dark ? VhrLook.line : Ui.line),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: vhrClassColor(cls), shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(cls.label, style: VhrLook.text(12, color: dark ? VhrLook.soft : Ui.inkSoft, weight: FontWeight.w500)),
        const SizedBox(width: 6),
        Text('$count', style: VhrLook.text(12.5, color: dark ? VhrLook.ink : Ui.ink, weight: FontWeight.w700)),
      ],
    ),
  );
}

/// Botón del visor: contorno fino o relleno blanco.
class _DarkButton extends StatelessWidget {
  const _DarkButton({super.key, required this.icon, required this.label, this.onTap, this.on = false, this.filled = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool on;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final bg = filled ? (enabled ? VhrLook.ink : VhrLook.raised) : (on ? VhrLook.selected.withValues(alpha: 0.16) : VhrLook.raised);
    final fg = filled ? (enabled ? VhrLook.bg : VhrLook.faint) : (on ? VhrLook.selected : (enabled ? VhrLook.ink : VhrLook.faint));
    return Material(
      color: bg,
      shape: StadiumBorder(side: BorderSide(color: filled ? Colors.transparent : (on ? VhrLook.selected : VhrLook.line))),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 6),
              Text(label, style: VhrLook.text(13, color: fg, weight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Píldora de estado sobre la imagen.
class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.color, this.icon});
  final String text;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(7, 3, 8, 3),
    decoration: BoxDecoration(color: const Color(0xB3000000), borderRadius: BorderRadius.circular(99)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon case final i?) ...[Icon(i, size: 12, color: color), const SizedBox(width: 4)],
        Text(text, style: VhrLook.text(10.5, color: color, weight: FontWeight.w600)),
      ],
    ),
  );
}

/// La ficha en dos columnas.
class VhrFichaGrid extends StatelessWidget {
  const VhrFichaGrid({super.key, required this.rows, this.dark = true});
  final List<(String, String)> rows;
  final bool dark;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = (box.maxWidth - 14) / 2;
      return Wrap(
        spacing: 14,
        runSpacing: 9,
        children: [
          for (final (k, v) in rows)
            SizedBox(
              width: w,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    k.toUpperCase(),
                    style: VhrLook.text(9, color: dark ? VhrLook.faint : Ui.inkFaint, weight: FontWeight.w600).copyWith(
                      letterSpacing: 0.8,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(v, style: VhrLook.text(12, color: dark ? VhrLook.ink : Ui.ink, height: 1.3)),
                ],
              ),
            ),
        ],
      );
    },
  );
}

// ────────────────────────────────────────────────────────────────── Visor ──

/// El visor de una imagen submétrica, con revisión.
class VhrImageScreen extends StatefulWidget {
  const VhrImageScreen({
    super.key,
    required this.board,
    required this.bus,
    required this.now,
    required this.image,
    this.siteName,
    this.analysis,
  });
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  /// La imagen (si el centro la tiene, manda la del VhrBoard).
  final VhrImage image;
  final String? siteName;

  /// Análisis de partida si el centro aún no tiene ninguno.
  final VhrAnalysis? analysis;

  /// Cuánto se esperan los recuadros propuestos.
  static const wait = Duration(minutes: 5);

  static Future<void> open(
    BuildContext context, {
    required Blackboard board,
    required EventBus bus,
    required DateTime Function() now,
    required VhrImage image,
    String? siteName,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => VhrImageScreen(board: board, bus: bus, now: now, image: image, siteName: siteName),
    ),
  );

  @override
  State<VhrImageScreen> createState() => _VhrImageScreenState();
}

class _VhrImageScreenState extends State<VhrImageScreen> {
  final _tc = TransformationController();
  VhrAnalysis? _draft;
  bool _dirty = false;
  String? _selected;
  bool _show = true;
  bool _adding = false;
  Offset? _start;
  Rect? _drawing;
  bool _waiting = false;
  String? _failed;
  Timer? _timer;
  StreamSubscription<VhrDetectResult>? _sub;
  VhrClass _lastClass = VhrClass.fighter;
  int _added = 0;

  VhrBoard? get _hub => widget.board.latest<VhrBoard>();
  VhrImage get _image => _hub?.images.where((i) => i.id == widget.image.id).firstOrNull ?? widget.image;
  VhrAnalysis? get _stored => _hub?.analyses[widget.image.id];

  @override
  void initState() {
    super.initState();
    _draft = _stored ?? widget.analysis;
    if (_draft?.boxes.firstOrNull case final b?) _lastClass = b.cls;
    widget.board.addListener(_onBoard);
    _sub = widget.bus.on<VhrDetectResult>().listen(_onResult);
  }

  @override
  void dispose() {
    widget.board.removeListener(_onBoard);
    _sub?.cancel();
    _timer?.cancel();
    _tc.dispose();
    super.dispose();
  }

  static bool _same(VhrAnalysis a, VhrAnalysis? b) =>
      b != null && a.at == b.at && a.reviewed == b.reviewed && a.boxes.length == b.boxes.length;

  void _onBoard() {
    if (!mounted) return;
    final a = _stored;
    if (a == null || _dirty || _same(a, _draft)) {
      setState(() {});
      return;
    }
    setState(() => _draft = a);
  }

  static double _iou(VhrBox a, VhrBox b) {
    final w = math.min(a.x + a.w, b.x + b.w) - math.max(a.x, b.x);
    final h = math.min(a.y + a.h, b.y + b.h) - math.max(a.y, b.y);
    if (w <= 0 || h <= 0) return 0;
    final i = w * h;
    return i / (a.w * a.h + b.w * b.h - i);
  }

  void _onResult(VhrDetectResult r) {
    if (r.imageId != widget.image.id || !mounted) return;
    _timer?.cancel();
    final a = r.analysis;
    setState(() {
      _waiting = false;
      if (a == null) {
        _failed = r.failed ?? 'El detector no devolvió recuadros.';
        return;
      }
      _failed = null;
      final d = _draft;
      if (d == null || (!_dirty && !d.reviewed)) {
        _draft = a;
        return;
      }
      // Ya revisado o con cambios: solo se suman los que no pisan otro.
      final add = [
        for (final b in a.boxes)
          if (d.boxes.every((o) => _iou(o, b) < 0.4)) b,
      ];
      if (add.isEmpty) {
        _failed = 'Sin recuadros nuevos.';
        return;
      }
      _draft = VhrAnalysis(imageId: d.imageId, boxes: [...d.boxes, ...add], at: d.at, by: d.by, note: d.note);
      _dirty = true;
    });
  }

  VhrAnalysis _base() => _draft ?? VhrAnalysis(imageId: widget.image.id, boxes: const [], at: widget.now(), by: 'analista');

  void _put(List<VhrBox> boxes) {
    final d = _base();
    _draft = VhrAnalysis(imageId: d.imageId, boxes: boxes, at: d.at, by: d.by, note: d.note);
    _dirty = true;
  }

  void _replace(VhrBox b) => setState(() {
    final d = _base();
    _put([for (final o in d.boxes) o.id == b.id ? b : o]);
    _lastClass = b.cls;
  });

  Future<void> _edit(VhrBox b, {bool isNew = false}) async {
    setState(() => _selected = b.id);
    final out = await showModalBottomSheet<VhrBox>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _BoxSheet(box: b, isNew: isNew),
    );
    if (!mounted) return;
    setState(() => _selected = null);
    if (out != null) _replace(out);
  }

  Future<void> _addBox(Rect r) async {
    final b = VhrBox(
      id: 'analista-${widget.now().microsecondsSinceEpoch}-${_added++}',
      cls: _lastClass,
      x: r.left,
      y: r.top,
      w: r.width,
      h: r.height,
      conf: 1,
      by: 'analista',
      status: VhrBoxStatus.confirmed,
    );
    setState(() => _put([..._base().boxes, b]));
    await _edit(b, isNew: true);
  }

  void _propose() {
    widget.bus.publish(VhrDetectRequest(source: 'ui', at: widget.now(), image: _image));
    _timer?.cancel();
    _timer = Timer(VhrImageScreen.wait, () {
      if (mounted && _waiting) {
        setState(() {
          _waiting = false;
          _failed = 'Sin respuesta del detector.';
        });
      }
    });
    setState(() {
      _waiting = true;
      _failed = null;
    });
  }

  /// Lo revisado: los propuestos que quedan cuentan como confirmados.
  void _review() {
    final d = _base();
    final a = VhrAnalysis(
      imageId: d.imageId,
      boxes: [
        for (final b in d.boxes) b.status == VhrBoxStatus.proposed ? b.copyWith(status: VhrBoxStatus.confirmed) : b,
      ],
      at: widget.now(),
      by: d.by.isEmpty ? 'analista' : d.by,
      reviewed: true,
      note: d.note,
    );
    widget.bus.publish(VhrReviewed(source: 'ui', at: widget.now(), analysis: a));
    setState(() {
      _draft = a;
      _dirty = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Revisado: ya cuenta en los informes.')),
    );
  }

  /// Guarda sin dar por revisado (al salir con cambios).
  void _saveDraft() {
    final d = _base();
    widget.bus.publish(
      VhrReviewed(
        source: 'ui',
        at: widget.now(),
        analysis: VhrAnalysis(imageId: d.imageId, boxes: d.boxes, at: widget.now(), by: d.by, note: d.note),
      ),
    );
    _dirty = false;
  }

  Future<void> _leave() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Cambios sin revisar'),
        content: const Text('Has cambiado recuadros. Sin «Marcar como revisado» no cuentan para el cliente.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, 'descartar'), child: const Text('Descartar')),
          TextButton(onPressed: () => Navigator.pop(c, 'guardar'), child: const Text('Guardar sin revisar')),
          FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Seguir')),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'guardar') _saveDraft();
    setState(() => _dirty = false);
    Navigator.of(context).pop();
  }

  void _compare(VhrImage before) => VhrCompareScreen.open(
    context,
    board: widget.board,
    before: before,
    after: _image,
    siteName: widget.siteName,
    afterAnalysis: _draft,
  );

  // ───────────────────────────────────────────────────────── Interfaz ──

  Widget _stage(VhrImage im, VhrAnalysis? a) => LayoutBuilder(
    builder: (context, box) {
      final aspect = im.width > 0 && im.height > 0 ? im.width / im.height : 1.0;
      final sw = box.maxWidth, sh = box.maxHeight;
      var w = sw, h = sw / aspect;
      if (h > sh) {
        h = sh;
        w = sh * aspect;
      }
      final ox = (sw - w) / 2, oy = (sh - h) / 2;
      Offset norm(Offset local) {
        final p = _tc.toScene(local);
        return Offset(((p.dx - ox) / w).clamp(0.0, 1.0), ((p.dy - oy) / h).clamp(0.0, 1.0));
      }

      final boxes = a?.boxes ?? const <VhrBox>[];
      // Los pequeños, encima: se pueden tocar aunque estén dentro de otro.
      final hits = [...boxes]..sort((p, q) => (q.w * q.h).compareTo(p.w * p.h));
      final personal = vhrPersonalOnly(im);
      return Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              transformationController: _tc,
              minScale: 1,
              maxScale: 12,
              panEnabled: !_adding,
              scaleEnabled: !_adding,
              child: SizedBox(
                width: sw,
                height: sh,
                child: Stack(
                  children: [
                    Positioned(
                      left: ox,
                      top: oy,
                      width: w,
                      height: h,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          VhrPicture(image: im),
                          if (_show || _drawing != null)
                            IgnorePointer(
                              child: CustomPaint(
                                painter: VhrBoxesPainter(
                                  boxes: _show ? boxes : const [],
                                  selected: _selected,
                                  controller: _tc,
                                  draft: _drawing,
                                ),
                              ),
                            ),
                          if (_show && !_adding)
                            for (final b in hits)
                              Positioned(
                                key: ValueKey('vhr-box:${b.id}'),
                                left: b.x * w - 4,
                                top: b.y * h - 4,
                                width: b.w * w + 8,
                                height: b.h * h + 8,
                                child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: () => _edit(b)),
                              ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_adding)
            Positioned.fill(
              child: GestureDetector(
                key: const ValueKey('vhr-draw'),
                behavior: HitTestBehavior.opaque,
                onPanStart: (d) => setState(() {
                  final p = norm(d.localPosition);
                  _start = p;
                  _drawing = Rect.fromPoints(p, p);
                }),
                onPanUpdate: (d) {
                  final s = _start;
                  if (s == null) return;
                  setState(() => _drawing = Rect.fromPoints(s, norm(d.localPosition)));
                },
                onPanEnd: (_) {
                  final r = _drawing;
                  setState(() {
                    _drawing = null;
                    _start = null;
                  });
                  // Uno cada vez: al soltar, se elige la clase y se vuelve a tocar recuadros.
                  if (r != null && r.width * w >= 6 && r.height * h >= 6) {
                    setState(() => _adding = false);
                    unawaited(_addBox(r));
                  }
                },
              ),
            ),
          Positioned(
            left: ox + 10,
            right: ox + 10,
            bottom: oy + 7,
            child: IgnorePointer(
              child: Text(
                vhrCredit(im),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: VhrLook.text(9.5, color: const Color(0xF2FFFFFF)).copyWith(
                  shadows: const [Shadow(blurRadius: 3, color: Color(0xE6000000))],
                ),
              ),
            ),
          ),
          Positioned(
            left: ox + 10,
            top: oy + 10,
            child: IgnorePointer(
              child: Wrap(
                spacing: 6,
                children: [
                  if (a?.reviewed ?? false)
                    const _Tag(text: 'Revisado', color: VhrLook.good, icon: Icons.check_rounded)
                  else
                    _Tag(text: a == null ? 'Sin recuadros' : 'Sin revisar', color: VhrLook.warn),
                  if (personal) const _Tag(text: 'Uso personal', color: VhrLook.soft, icon: Icons.lock_outline_rounded),
                ],
              ),
            ),
          ),
          if (_adding)
            Positioned(
              right: ox + 10,
              top: oy + 10,
              child: const IgnorePointer(
                child: _Tag(text: 'Arrastra para dibujar', color: VhrLook.selected, icon: Icons.gesture_rounded),
              ),
            ),
        ],
      );
    },
  );

  Widget _panel(VhrImage im, VhrAnalysis? a, VhrImage? prev) {
    final counts = vhrCounts(a);
    final total = counts.values.fold(0, (s, n) => s + n);
    final rejected = a?.boxes.where((b) => b.status == VhrBoxStatus.rejected).length ?? 0;
    final proposed = a?.boxes.where((b) => b.status == VhrBoxStatus.proposed).length ?? 0;
    final reviewed = (a?.reviewed ?? false) && !_dirty;
    final state = a == null
        ? 'Sin recuadros todavía.'
        : reviewed
        ? 'Revisado por el analista: cuenta en los informes.'
        : [
            if (_dirty) 'Cambios sin guardar',
            if (proposed > 0) '$proposed sin confirmar',
            if (rejected > 0) '$rejected descartados',
          ].join(' · ').ifEmpty('Sin revisar: aún no cuenta para el cliente.');
    return Container(
      color: VhrLook.panel,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_waiting) ...[
            const LinearProgressIndicator(minHeight: 2, color: VhrLook.ink, backgroundColor: VhrLook.line),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              Expanded(
                child: Text(
                  total == 0 ? 'OBJETOS' : 'OBJETOS · $total',
                  style: VhrLook.text(10.5, color: VhrLook.soft, weight: FontWeight.w600).copyWith(letterSpacing: 0.9),
                ),
              ),
              InkWell(
                key: const ValueKey('vhr-show'),
                borderRadius: BorderRadius.circular(99),
                onTap: () => setState(() => _show = !_show),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _show ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                        size: 16,
                        color: _show ? VhrLook.ink : VhrLook.faint,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _show ? 'Recuadros' : 'Recuadros ocultos',
                        style: VhrLook.text(12, color: _show ? VhrLook.ink : VhrLook.faint, weight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (counts.isEmpty)
            Text(
              _waiting ? 'Pidiendo recuadros a la IA…' : 'Ningún objeto marcado.',
              style: VhrLook.text(12.5, color: VhrLook.soft),
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final c in VhrClass.values)
                  if (counts[c] case final n? when n > 0) VhrCountChip(cls: c, count: n),
              ],
            ),
          if (_failed case final f?) ...[
            const SizedBox(height: 6),
            Text(f, style: VhrLook.text(12, color: VhrLook.rejected)),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _DarkButton(
                key: const ValueKey('vhr-propose'),
                icon: Icons.auto_awesome_outlined,
                label: _waiting ? 'Esperando…' : 'Proponer recuadros',
                onTap: _waiting ? null : _propose,
              ),
              _DarkButton(
                key: const ValueKey('vhr-add'),
                icon: Icons.add_box_outlined,
                label: _adding ? 'Dibujando' : 'Añadir recuadro',
                on: _adding,
                onTap: () => setState(() {
                  _adding = !_adding;
                  _drawing = null;
                  _start = null;
                }),
              ),
              if (prev != null)
                _DarkButton(
                  key: const ValueKey('vhr-compare'),
                  icon: Icons.compare_rounded,
                  label: 'Comparar',
                  onTap: () => _compare(prev),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  state,
                  style: VhrLook.text(12, color: reviewed ? VhrLook.good : VhrLook.soft, height: 1.3),
                ),
              ),
              const SizedBox(width: 10),
              _DarkButton(
                key: const ValueKey('vhr-review'),
                icon: Icons.verified_outlined,
                label: reviewed ? 'Revisado' : 'Marcar como revisado',
                filled: true,
                onTap: reviewed || (a == null && !_dirty) ? null : _review,
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1, color: VhrLook.line),
          const SizedBox(height: 12),
          VhrFichaGrid(rows: vhrFicha(im)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final im = _image;
    final a = _draft;
    final prev = vhrPrevious(_hub?.images ?? const [], im);
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_leave());
      },
      child: Scaffold(
        backgroundColor: VhrLook.bg,
        appBar: AppBar(
          backgroundColor: VhrLook.bg,
          foregroundColor: VhrLook.ink,
          surfaceTintColor: Colors.transparent,
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.siteName ?? im.provider,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: VhrLook.text(16, weight: FontWeight.w600),
              ),
              Text(
                '${im.provider} · ${vhrGsd(im.gsdM)} · ${vhrStamp(im.capturedAt)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: VhrLook.text(11, color: VhrLook.soft),
              ),
            ],
          ),
        ),
        body: LayoutBuilder(
          builder: (context, box) => Column(
            children: [
              Expanded(child: ClipRect(child: _stage(im, a))),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: box.maxHeight * 0.5),
                child: SingleChildScrollView(child: _panel(im, a, prev)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// Confirmar, cambiar de clase o descartar un recuadro, con nota opcional.
class _BoxSheet extends StatefulWidget {
  const _BoxSheet({required this.box, required this.isNew});
  final VhrBox box;
  final bool isNew;

  @override
  State<_BoxSheet> createState() => _BoxSheetState();
}

class _BoxSheetState extends State<_BoxSheet> {
  late VhrClass _cls = widget.box.cls;
  late final _note = TextEditingController(text: widget.box.note ?? '');

  static const quick = ['posible señuelo', 'en reparación', 'tapado en parte'];

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  VhrBox _out(VhrBoxStatus status) {
    final b = widget.box;
    final n = _note.text.trim();
    return VhrBox(
      id: b.id,
      cls: _cls,
      x: b.x,
      y: b.y,
      w: b.w,
      h: b.h,
      conf: b.conf,
      by: b.by,
      status: status,
      note: n.isEmpty ? null : n,
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.box;
    final who = b.by.isEmpty || b.by == 'analista'
        ? 'Marcado por el analista'
        : 'Propuesto por ${b.by}${b.conf > 0 ? ' · ${(b.conf * 100).round()}\u00A0%' : ''}';
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.isNew ? 'Recuadro nuevo' : 'Revisar recuadro', style: Txt.title.copyWith(fontSize: 19)),
            const SizedBox(height: 3),
            Text('$who · ${b.status.label.toLowerCase()}', style: Txt.bodySoft.copyWith(fontSize: 12)),
            const SizedBox(height: 16),
            Text('CLASE', style: Txt.caption),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final c in VhrClass.values)
                  ChoiceChip(
                    key: ValueKey('vhr-cls:${c.name}'),
                    label: Text(c.label),
                    selected: _cls == c,
                    showCheckmark: false,
                    avatar: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: vhrClassColor(c), shape: BoxShape.circle),
                    ),
                    onSelected: (_) => setState(() => _cls = c),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text('NOTA (OPCIONAL)', style: Txt.caption),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('vhr-note'),
              controller: _note,
              maxLength: 80,
              decoration: InputDecoration(
                hintText: 'Por ejemplo, posible señuelo',
                filled: true,
                fillColor: Ui.track,
                counterText: '',
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: [
                for (final q in quick)
                  ActionChip(
                    label: Text(q),
                    onPressed: () => setState(() {
                      _note.text = q;
                      _note.selection = TextSelection.collapsed(offset: q.length);
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                if (b.status != VhrBoxStatus.rejected) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('vhr-box-reject'),
                      onPressed: () => Navigator.pop(context, _out(VhrBoxStatus.rejected)),
                      icon: Icon(Icons.block_rounded, size: 18, color: Tone.red.fg),
                      label: const Text('Descartar'),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('vhr-box-confirm'),
                    onPressed: () => Navigator.pop(context, _out(VhrBoxStatus.confirmed)),
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: Text(b.status == VhrBoxStatus.rejected ? 'Recuperar' : 'Confirmar'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────── Comparación ──

/// La imagen con la anterior del mismo sitio: deslizador si cubren el mismo
/// recuadro y, si no, lado a lado; con los recuentos y la diferencia.
class VhrCompareScreen extends StatelessWidget {
  const VhrCompareScreen({
    super.key,
    required this.board,
    required this.before,
    required this.after,
    this.siteName,
    this.afterAnalysis,
  });
  final Blackboard board;
  final VhrImage before;
  final VhrImage after;
  final String? siteName;

  /// El análisis del «ahora» tal como está en el visor (con cambios sin guardar).
  final VhrAnalysis? afterAnalysis;

  static Future<void> open(
    BuildContext context, {
    required Blackboard board,
    required VhrImage before,
    required VhrImage after,
    String? siteName,
    VhrAnalysis? afterAnalysis,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => VhrCompareScreen(
        board: board,
        before: before,
        after: after,
        siteName: siteName,
        afterAnalysis: afterAnalysis,
      ),
    ),
  );

  Widget _counts(VhrAnalysis? a0, VhrAnalysis? a1) {
    final c0 = vhrCounts(a0), c1 = vhrCounts(a1);
    final classes = [
      for (final c in VhrClass.values)
        if (c0.containsKey(c) || c1.containsKey(c)) c,
    ];
    TextStyle head() => VhrLook.text(10, color: VhrLook.faint, weight: FontWeight.w600).copyWith(letterSpacing: 0.8);
    Widget row(Widget first, String b, String a, String d, {bool strong = false, Color? dc}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(flex: 5, child: first),
          Expanded(
            flex: 2,
            child: Text(b, textAlign: TextAlign.right, style: VhrLook.text(13, color: VhrLook.soft)),
          ),
          Expanded(
            flex: 2,
            child: Text(
              a,
              textAlign: TextAlign.right,
              style: VhrLook.text(13, weight: strong ? FontWeight.w700 : FontWeight.w500),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              d,
              textAlign: TextAlign.right,
              style: VhrLook.text(13, color: dc ?? VhrLook.ink, weight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    Color tone(int d) => d > 0 ? VhrLook.warn : (d < 0 ? const Color(0xFF7DB3E3) : VhrLook.soft);
    final t0 = c0.values.fold(0, (s, n) => s + n), t1 = c1.values.fold(0, (s, n) => s + n);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      decoration: BoxDecoration(
        color: VhrLook.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: VhrLook.line),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(flex: 5, child: Text('CLASE', style: head())),
                Expanded(flex: 2, child: Text('ANTES', textAlign: TextAlign.right, style: head())),
                Expanded(flex: 2, child: Text('AHORA', textAlign: TextAlign.right, style: head())),
                Expanded(flex: 3, child: Text('DIFERENCIA', textAlign: TextAlign.right, style: head())),
              ],
            ),
          ),
          const Divider(height: 1, color: VhrLook.line),
          if (classes.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text('Sin objetos marcados en ninguna de las dos.', style: VhrLook.text(12.5, color: VhrLook.soft)),
            ),
          for (final c in classes)
            row(
              Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(color: vhrClassColor(c), shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 7),
                  Flexible(child: Text(c.label, style: VhrLook.text(13))),
                ],
              ),
              '${c0[c] ?? 0}',
              '${c1[c] ?? 0}',
              vhrDelta((c1[c] ?? 0) - (c0[c] ?? 0)),
              dc: tone((c1[c] ?? 0) - (c0[c] ?? 0)),
            ),
          if (classes.length > 1) ...[
            const Divider(height: 1, color: VhrLook.line),
            row(
              Text('Total', style: VhrLook.text(13, weight: FontWeight.w600)),
              '$t0',
              '$t1',
              vhrDelta(t1 - t0),
              strong: true,
              dc: tone(t1 - t0),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: board,
    builder: (context, _) {
      final hub = board.latest<VhrBoard>();
      final a0 = hub?.analyses[before.id];
      final a1 = afterAnalysis ?? hub?.analyses[after.id];
      final same = vhrSameAoi(before.aoi, after.aoi);
      final days = after.capturedAt.difference(before.capturedAt).inDays;
      final aspect = after.width > 0 && after.height > 0 ? after.width / after.height : 1.0;
      String state(String side, VhrAnalysis? a) =>
          '$side: ${a == null ? 'sin recuadros' : (a.reviewed ? 'revisado' : 'sin revisar')}';
      Widget side(String label, VhrImage im, VhrAnalysis? a) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: VhrLook.text(11, color: VhrLook.soft, weight: FontWeight.w600)),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: AspectRatio(
              aspectRatio: im.width > 0 && im.height > 0 ? im.width / im.height : 1,
              child: VhrBoxesView(image: im, analysis: a),
            ),
          ),
        ],
      );
      return Scaffold(
        backgroundColor: VhrLook.bg,
        appBar: AppBar(
          backgroundColor: VhrLook.bg,
          foregroundColor: VhrLook.ink,
          surfaceTintColor: Colors.transparent,
          title: Text(siteName == null ? 'Antes y ahora' : 'Antes y ahora · $siteName', style: VhrLook.text(16, weight: FontWeight.w600)),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            Text(
              '${vhrDay(before.capturedAt)} → ${vhrDay(after.capturedAt)} · ${days == 1 ? '1 día' : '$days días'}',
              style: VhrLook.text(13, color: VhrLook.soft),
            ),
            const SizedBox(height: 12),
            if (same) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AspectRatio(
                  aspectRatio: aspect,
                  child: BeforeAfter(
                    key: const ValueKey('vhr-slider'),
                    before: VhrBoxesView(image: before, analysis: a0),
                    after: VhrBoxesView(image: after, analysis: a1),
                    beforeLabel: 'Antes · ${vhrDayShort(before.capturedAt)}',
                    afterLabel: 'Ahora · ${vhrDayShort(after.capturedAt)}',
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text('Mismo recuadro: desliza para comparar.', style: VhrLook.text(11, color: VhrLook.faint)),
            ] else ...[
              Row(
                key: const ValueKey('vhr-side-by-side'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: side('Antes · ${vhrDayShort(before.capturedAt)}', before, a0)),
                  const SizedBox(width: 8),
                  Expanded(child: side('Ahora · ${vhrDayShort(after.capturedAt)}', after, a1)),
                ],
              ),
              const SizedBox(height: 6),
              Text('Recuadros distintos: lado a lado.', style: VhrLook.text(11, color: VhrLook.faint)),
            ],
            const SizedBox(height: 16),
            _counts(a0, a1),
            const SizedBox(height: 10),
            Text(
              '${state('Antes', a0)} · ${state('Ahora', a1)}. Solo lo revisado cuenta para el cliente; un recuento es '
              'un instante y puede incluir señuelos.',
              style: VhrLook.text(11.5, color: VhrLook.soft, height: 1.35),
            ),
            const SizedBox(height: 14),
            Text(
              'Antes: ${before.provider} · ${vhrGsd(before.gsdM)} · ${vhrCredit(before)}',
              style: VhrLook.text(10.5, color: VhrLook.faint),
            ),
            Text(
              'Ahora: ${after.provider} · ${vhrGsd(after.gsdM)} · ${vhrCredit(after)}',
              style: VhrLook.text(10.5, color: VhrLook.faint),
            ),
          ],
        ),
      );
    },
  );
}
