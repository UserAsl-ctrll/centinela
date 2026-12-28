import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/imagery.dart';
import '../ui/tokens.dart';
import 'photo_tiles.dart';

/// Una foto de satélite de un sitio. Los servicios la dan a trozos cuadrados:
/// aquí se juntan los que caben en el hueco. No es un mapa: no se arrastra ni
/// lleva nombres; para verla de cerca, [SatPhotoScreen].
class SatPhoto extends StatelessWidget {
  const SatPhoto({
    super.key,
    required this.base,
    required this.lat,
    required this.lon,
    this.zoom = 13,
    this.overlay,
    this.showCredit = true,
    this.pin = false,
  });

  final TileSource base;
  final double lat;
  final double lon;
  final double zoom;

  /// Una pasada concreta, encima del mosaico sin nubes.
  final TileSource? overlay;
  final bool showCredit;

  /// Señala el centro: el sitio del que se habla.
  final bool pin;

  List<Widget> _pieces(TileSource src, Size size) {
    final floor = zoom.floor();
    final z = floor < 0 ? 0 : (floor > src.maxZoom ? src.maxZoom : floor);
    final n = 1 << z;
    final side = 256 * math.pow(2, zoom - z).toDouble();
    final (nx, ny) = WebMercator.norm(lat, lon);
    final cx = nx * n, cy = ny * n;
    final x0 = (cx - size.width / 2 / side).floor(), x1 = (cx + size.width / 2 / side).floor();
    final y0 = math.max(0, (cy - size.height / 2 / side).floor());
    final y1 = math.min(n - 1, (cy + size.height / 2 / side).floor());
    return [
      for (var ty = y0; ty <= y1; ty++)
        for (var tx = x0; tx <= x1; tx++)
          Positioned(
            key: ValueKey('${src.id}/$z/$tx/$ty'),
            left: size.width / 2 + (tx - cx) * side,
            top: size.height / 2 + (ty - cy) * side,
            width: side + 0.5,
            height: side + 0.5,
            child: _Piece(src: src, z: z, x: ((tx % n) + n) % n, y: ty),
          ),
    ];
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = Size(box.maxWidth, box.maxHeight.isFinite ? box.maxHeight : 300);
      return SizedBox.fromSize(
        size: size,
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            const Positioned.fill(child: ColoredBox(color: Color(0xFF0B1A2A))),
            ..._pieces(base, size),
            if (overlay case final o?) ..._pieces(o, size),
            if (pin)
              Positioned(
                left: size.width / 2 - 14,
                top: size.height / 2 - 28,
                child: const Icon(Icons.location_on, color: Color(0xFFFF5252), size: 28),
              ),
            if (showCredit)
              Positioned(
                left: 4,
                right: 4,
                bottom: 2,
                child: Text(
                  [base.attribution, ?overlay?.attribution].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 8, color: Colors.white70, shadows: [Shadow(blurRadius: 2)]),
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// La misma foto a pantalla completa, para acercarla con los dedos.
class SatPhotoScreen extends StatelessWidget {
  const SatPhotoScreen({super.key, required this.title, required this.photo});
  final String title;
  final SatPhoto photo;

  static Future<void> open(BuildContext context, {required String title, required SatPhoto photo}) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => SatPhotoScreen(title: title, photo: photo)));

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: Text(title), backgroundColor: Ui.bg),
    body: InteractiveViewer(maxScale: 5, child: photo),
  );
}

class _Piece extends StatelessWidget {
  const _Piece({required this.src, required this.z, required this.x, required this.y});
  final TileSource src;
  final int z;
  final int x;
  final int y;

  @override
  Widget build(BuildContext context) => Image(
    image: TileImage(src, z, x, y),
    fit: BoxFit.fill,
    gaplessPlayback: true,
    filterQuality: FilterQuality.medium,
    errorBuilder: (_, _, _) => switch (src.fallback) {
      final fb? => _Piece(src: fb, z: z, x: x, y: y),
      _ => src.transparent ? const SizedBox.shrink() : const ColoredBox(color: Color(0xFF13263A)),
    },
  );
}

/// Antes y después con un deslizador.
class BeforeAfter extends StatefulWidget {
  const BeforeAfter({super.key, required this.before, required this.after, this.beforeLabel = 'Antes', this.afterLabel = 'Después'});
  final Widget before;
  final Widget after;
  final String beforeLabel;
  final String afterLabel;

  @override
  State<BeforeAfter> createState() => _BeforeAfterState();
}

class _BeforeAfterState extends State<BeforeAfter> {
  double _split = 0.5;

  static double _unit(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = box.maxWidth;
      return GestureDetector(
        onHorizontalDragUpdate: (d) => setState(() => _split = _unit(_split + d.delta.dx / w)),
        onTapDown: (d) => setState(() => _split = _unit(d.localPosition.dx / w)),
        child: Stack(
          children: [
            Positioned.fill(child: widget.after),
            // El «antes» ocupa todo y se recorta hasta el deslizador. (Con Align y widthFactor
            // no se recortaba: dentro de Positioned.fill las restricciones son fijas y el
            // «antes» tapaba siempre el «después».)
            Positioned.fill(
              child: ClipRect(clipper: _LeftOf(_split), child: widget.before),
            ),
            Positioned(
              left: w * _split - 1,
              top: 0,
              bottom: 0,
              child: Container(width: 2, color: Colors.white),
            ),
            Positioned(left: 6, top: 6, child: _Tag(widget.beforeLabel)),
            Positioned(right: 6, top: 6, child: _Tag(widget.afterLabel)),
          ],
        ),
      );
    },
  );
}

/// La parte izquierda, hasta [split] (0–1) del ancho.
class _LeftOf extends CustomClipper<Rect> {
  _LeftOf(this.split);
  final double split;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * split, size.height);

  @override
  bool shouldReclip(_LeftOf old) => old.split != split;
}

class _Tag extends StatelessWidget {
  const _Tag(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
    child: Text(text, style: Txt.caption.copyWith(fontSize: 10, color: Colors.white)),
  );
}
