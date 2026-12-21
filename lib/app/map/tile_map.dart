import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/imagery.dart';
import '../ui/tokens.dart';
import 'tile_cache.dart';

/// Una marca sobre el mapa (sucesos, países del tablero, incidentes).
class MapMarker {
  const MapMarker({required this.lat, required this.lon, required this.label, this.color, this.onTap});
  final double lat;
  final double lon;
  final String label;
  final Color? color;
  final VoidCallback? onTap;
}

/// Para mover el mapa desde fuera (buscador, "mi ubicación").
class TileMapController extends ChangeNotifier {
  double? _lat;
  double? _lon;
  double? _zoom;

  void moveTo(double lat, double lon, {double? zoom}) {
    _lat = lat;
    _lon = lon;
    _zoom = zoom;
    notifyListeners();
  }
}

/// Mapa de teselas XYZ propio (sin dependencias): arrastrar, pellizcar,
/// doble toque para acercar, pulsación larga para elegir un punto.
class TileMap extends StatefulWidget {
  const TileMap({
    super.key,
    required this.base,
    required this.lat,
    required this.lon,
    this.zoom = 4,
    this.overlay,
    this.overlayOpacity = 1,
    this.markers = const [],
    this.interactive = true,
    this.minZoom = 2,
    this.maxZoom = 16,
    this.onLongPress,
    this.onMoved,
    this.controller,
    this.showAttribution = true,
    this.pin,
    this.cache,
  });

  final TileSource base;
  final double lat;
  final double lon;
  final double zoom;

  /// Capa encima (una escena reciente…).
  final TileSource? overlay;
  final double overlayOpacity;
  final List<MapMarker> markers;
  final bool interactive;
  final double minZoom;
  final double maxZoom;
  final void Function(double lat, double lon)? onLongPress;
  final void Function(double lat, double lon, double zoom)? onMoved;
  final TileMapController? controller;
  final bool showAttribution;

  /// Un punto fijo destacado (el lugar del suceso).
  final (double, double)? pin;

  /// Dónde se guardan las teselas (por defecto, [TileCache.shared]).
  final TileCache? cache;

  @override
  State<TileMap> createState() => _TileMapState();
}

class _TileMapState extends State<TileMap> {
  /// Centro en Web Mercator normalizado (0–1).
  late double _x;
  late double _y;
  late double _zoom = widget.zoom;

  double _startZoom = 0;
  Offset _lastFocal = Offset.zero;
  Size _size = Size.zero;

  @override
  void initState() {
    super.initState();
    _center(widget.lat, widget.lon);
    widget.controller?.addListener(_onController);
  }

  @override
  void didUpdateWidget(TileMap old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller?.removeListener(_onController);
      widget.controller?.addListener(_onController);
    }
    if (old.lat != widget.lat || old.lon != widget.lon) _center(widget.lat, widget.lon);
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_onController);
    super.dispose();
  }

  void _onController() {
    final c = widget.controller!;
    if (c._lat == null || c._lon == null) return;
    setState(() {
      _center(c._lat!, c._lon!);
      if (c._zoom case final z?) _zoom = _bound(z);
    });
    _moved();
  }

  void _center(double lat, double lon) {
    final (x, y) = WebMercator.norm(lat, lon);
    _x = x;
    _y = y;
  }

  double _bound(double z) => z < widget.minZoom ? widget.minZoom : (z > widget.maxZoom ? widget.maxZoom : z);

  double get _world => 256 * math.pow(2, _zoom).toDouble();

  void _moved() {
    final (lat, lon) = WebMercator.point(_x, _y);
    widget.onMoved?.call(lat, lon, _zoom);
  }

  (double, double) _toNorm(Offset local) =>
      (_x + (local.dx - _size.width / 2) / _world, _y + (local.dy - _size.height / 2) / _world);

  Offset _toScreen(double lat, double lon) {
    final (x, y) = WebMercator.norm(lat, lon);
    return Offset(_size.width / 2 + (x - _x) * _world, _size.height / 2 + (y - _y) * _world);
  }

  void _clampCenter() {
    _y = _y < 0 ? 0 : (_y > 1 ? 1 : _y);
    _x = _x - _x.floorToDouble();
  }

  void _zoomAround(Offset focal, double z) {
    final (fx, fy) = _toNorm(focal);
    _zoom = _bound(z);
    _x = fx - (focal.dx - _size.width / 2) / _world;
    _y = fy - (focal.dy - _size.height / 2) / _world;
    _clampCenter();
  }

  /// Las teselas visibles de [src]. Con [back] > 0, las de [back] zooms
  /// menos y solo las ya guardadas: hacen de fondo mientras llegan las
  /// nuevas, para que al acercar no se vea negro.
  List<Widget> _tiles(TileSource src, {double opacity = 1, int back = 0}) {
    final floor = _zoom.floor() - back;
    final z = floor < 0 ? 0 : (floor > src.maxZoom ? src.maxZoom : floor);
    if (back > 0 && z >= (_zoom.floor() > src.maxZoom ? src.maxZoom : _zoom.floor())) return const [];
    final n = 1 << z;
    final tile = 256 * math.pow(2, _zoom - z).toDouble();
    final cx = _x * n, cy = _y * n;
    final x0 = (cx - _size.width / 2 / tile).floor(), x1 = (cx + _size.width / 2 / tile).floor();
    final y0 = math.max(0, (cy - _size.height / 2 / tile).floor()), y1 = math.min(n - 1, (cy + _size.height / 2 / tile).floor());
    final out = <Widget>[];
    for (var ty = y0; ty <= y1; ty++) {
      for (var tx = x0; tx <= x1; tx++) {
        final wx = ((tx % n) + n) % n;
        final left = _size.width / 2 + (tx - cx) * tile;
        final top = _size.height / 2 + (ty - cy) * tile;
        out.add(
          Positioned(
            key: ValueKey('${back > 0 ? 'b' : 't'}:${src.id}/$z/$tx/$ty'),
            left: left,
            top: top,
            width: tile + 0.5,
            height: tile + 0.5,
            child: Opacity(
              opacity: opacity,
              child: _TileImage(src: src, z: z, x: wx, y: ty, offlineOnly: back > 0, cache: widget.cache),
            ),
          ),
        );
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _size = Size(box.maxWidth, box.maxHeight.isFinite ? box.maxHeight : 300);
      final stack = Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          const Positioned.fill(child: ColoredBox(color: Color(0xFF0B1A2A))),
          ..._tiles(widget.base, back: 1),
          ..._tiles(widget.base),
          if (widget.overlay case final o?) ..._tiles(o, opacity: widget.overlayOpacity),
          for (final m in widget.markers)
            if (_toScreen(m.lat, m.lon) case final p
                when p.dx > -20 && p.dy > -20 && p.dx < _size.width + 20 && p.dy < _size.height + 20)
              Positioned(
                left: p.dx - 9,
                top: p.dy - 9,
                child: Tooltip(
                  message: m.label,
                  child: GestureDetector(
                    onTap: m.onTap,
                    child: Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: (m.color ?? Tone.red.fg).withValues(alpha: 0.85),
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                    ),
                  ),
                ),
              ),
          if (widget.pin case (final la, final lo))
            if (_toScreen(la, lo) case final p)
              Positioned(
                left: p.dx - 14,
                top: p.dy - 28,
                child: const Icon(Icons.location_on, color: Color(0xFFFF5252), size: 28),
              ),
          if (widget.showAttribution)
            Positioned(
              left: 4,
              right: 4,
              bottom: 2,
              child: Text(
                [widget.base.attribution, ?widget.overlay?.attribution].join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 8, color: Colors.white70, shadows: [Shadow(blurRadius: 2)]),
              ),
            ),
        ],
      );
      if (!widget.interactive) return SizedBox(width: _size.width, height: _size.height, child: stack);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onScaleStart: (d) {
          _startZoom = _zoom;
          _lastFocal = d.localFocalPoint;
        },
        onScaleUpdate: (d) => setState(() {
          final delta = d.localFocalPoint - _lastFocal;
          _lastFocal = d.localFocalPoint;
          _x -= delta.dx / _world;
          _y -= delta.dy / _world;
          _clampCenter();
          if (d.scale != 1) _zoomAround(d.localFocalPoint, _startZoom + math.log(d.scale) / math.ln2);
        }),
        onScaleEnd: (_) => _moved(),
        onDoubleTapDown: (d) => _lastFocal = d.localPosition,
        onDoubleTap: () {
          setState(() => _zoomAround(_lastFocal, _zoom + 1));
          _moved();
        },
        onLongPressStart: widget.onLongPress == null
            ? null
            : (d) {
                final (nx, ny) = _toNorm(d.localPosition);
                final (lat, lon) = WebMercator.point(nx - nx.floorToDouble(), ny);
                widget.onLongPress!(lat, lon);
              },
        child: SizedBox(width: _size.width, height: _size.height, child: stack),
      );
    },
  );
}

class _TileImage extends StatelessWidget {
  const _TileImage({required this.src, required this.z, required this.x, required this.y, this.offlineOnly = false, this.cache});
  final TileSource src;
  final int z;
  final int x;
  final int y;
  final bool offlineOnly;
  final TileCache? cache;

  @override
  Widget build(BuildContext context) => Image(
    image: TileImage(src, z, x, y, offlineOnly: offlineOnly, cache: cache),
    fit: BoxFit.fill,
    gaplessPlayback: true,
    filterQuality: FilterQuality.medium,
    errorBuilder: (_, _, _) => switch (src.fallback) {
      final fb? when !offlineOnly => _TileImage(src: fb, z: z, x: x, y: y, cache: cache),
      _ => src.transparent || offlineOnly ? const SizedBox.shrink() : const ColoredBox(color: Color(0xFF13263A)),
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
