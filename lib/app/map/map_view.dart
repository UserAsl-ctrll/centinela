import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/atlas.dart';
import '../../core/events.dart';
import '../../core/imagery.dart';
import '../screens/guide_screen.dart' show WaypointLook;
import '../ui/tokens.dart';
import 'map_tiles.dart';
import 'street_tile.dart';

/// Cámara: centro en Web Mercator (0–1) y zoom (256·2^zoom píxeles por mundo).
class MapCamera extends ChangeNotifier {
  MapCamera({GeoPoint center = const GeoPoint(50.6, 4.6)}) {
    final (x, y) = WebMercator.norm(center.lat, center.lon);
    _x = x;
    _y = y;
  }

  static const minZoom = 2.0;
  static const maxZoom = 20.5;

  late double _x, _y;
  double _zoom = 7.5;
  Size size = Size.zero;

  double get x => _x;
  double get y => _y;
  double get zoom => _zoom;
  double get worldPx => 256 * pow(2, _zoom).toDouble();
  GeoPoint get center => _geo(_x, _y);

  static GeoPoint _geo(double x, double y) {
    final (lat, lon) = WebMercator.point(x, y);
    return GeoPoint(lat, lon);
  }

  void set(double x, double y, double zoom) {
    _x = x.clamp(0.0, 1.0);
    _y = y.clamp(0.0, 1.0);
    _zoom = zoom.clamp(minZoom, maxZoom);
    notifyListeners();
  }

  void moveTo(GeoPoint p, {double? zoom}) {
    final (x, y) = WebMercator.norm(p.lat, p.lon);
    set(x, y, zoom ?? _zoom);
  }

  /// Que quepa toda la caja, con aire alrededor.
  void fit(GeoBox b) {
    final (x0, y0) = WebMercator.norm(b.north, b.west);
    final (x1, y1) = WebMercator.norm(b.south, b.east);
    final w = max(1e-9, x1 - x0), h = max(1e-9, y1 - y0);
    final s = size.isEmpty ? const Size(360, 600) : size;
    final z = min(log(s.width * .8 / 256 / w), log(s.height * .6 / 256 / h)) / ln2;
    set((x0 + x1) / 2, (y0 + y1) / 2, min(z, 18));
  }

  /// Al descargar, el cuadrado va en la mitad de arriba: abajo está el panel.
  Offset get _frameAt => Offset(size.width / 2, size.height * .36);
  GeoBox frame(double sideM) => GeoBox.around(geo(_frameAt), sideM);

  /// Que el cuadrado quepa entero, sin moverlo de sitio.
  void fitFrame(double sideM, {GeoPoint? center}) {
    final c = center ?? geo(_frameAt);
    final (x, y) = WebMercator.norm(c.lat, c.lon);
    final px = min(size.width * .82, size.height * .46);
    final z = log(sideM / px / WebMercator.metersPerPixel(c.lat, 0)) / -ln2;
    final w = 256 * pow(2, z).toDouble();
    set(x, y + (size.height / 2 - _frameAt.dy) / w, z);
  }

  Offset screen(double mx, double my) => Offset((mx - _x) * worldPx + size.width / 2, (my - _y) * worldPx + size.height / 2);

  Offset at(GeoPoint p) {
    final (x, y) = WebMercator.norm(p.lat, p.lon);
    return screen(x, y);
  }

  (double, double) mercator(Offset s) =>
      ((s.dx - size.width / 2) / worldPx + _x, (s.dy - size.height / 2) / worldPx + _y);

  GeoPoint geo(Offset s) {
    final (x, y) = mercator(s);
    return _geo(x, y);
  }

  GeoBox get view {
    final nw = geo(Offset.zero), se = geo(Offset(size.width, size.height));
    return GeoBox(nw.lon, se.lat, se.lon, nw.lat);
  }

  void zoomAround(Offset focal, double zoom) {
    final (mx, my) = mercator(focal);
    final z = zoom.clamp(minZoom, maxZoom);
    final w = 256 * pow(2, z).toDouble();
    set(mx - (focal.dx - size.width / 2) / w, my - (focal.dy - size.height / 2) / w, z);
  }

  double get metersPerPx => WebMercator.metersPerPixel(center.lat, _zoom);
}

/// Lo que se ve en el mapa además de la foto.
class MapContent {
  const MapContent({
    this.points = const [],
    this.zones = const [],
    this.track = const [],
    this.draft = const [],
    this.selected,
    this.me,
    this.accuracyM = 0,
    this.heading,
    this.places = const {},
    this.frameM,
    this.packs = const [],
  });

  final List<Waypoint> points;
  final List<MapZone> zones;
  final List<GeoPoint> track;

  /// La zona que se está dibujando.
  final List<GeoPoint> draft;

  /// El id del sitio o la zona abiertos.
  final String? selected;
  final GeoPoint? me;
  final double accuracyM;
  final double? heading;

  /// Qué sitios de OpenStreetMap se enseñan.
  final Set<WaypointKind> places;

  /// Al descargar: el lado, en metros, del cuadrado que se guardará.
  final double? frameM;

  /// Lo ya guardado, para verlo al descargar.
  final List<GeoBox> packs;
}

/// Lo que hay bajo el dedo: [Waypoint], [MapZone], [NearPlace] o nada.
typedef MapTap = void Function(GeoPoint point, Object? what);

class MapView extends StatefulWidget {
  const MapView({
    super.key,
    required this.camera,
    required this.book,
    required this.images,
    this.streets,
    this.content = const MapContent(),
    this.photo = true,
    this.onTap,
    this.onLongPress,
    this.onMoved,
  });

  final MapCamera camera;
  final AerialBook book;
  final TileImages images;

  /// Null: sin calles ni nombres.
  final StreetTiles? streets;
  final MapContent content;

  /// False: fondo oscuro liso, solo calles (gasta menos y se lee mejor).
  final bool photo;
  final MapTap? onTap;
  final void Function(GeoPoint point)? onLongPress;

  /// El dedo ha movido el mapa.
  final VoidCallback? onMoved;

  @override
  State<MapView> createState() => _MapViewState();
}

class _MapViewState extends State<MapView> {
  final _hits = <(Rect, Object)>[];
  final _paths = _RoadPaths();
  final _text = _TextCache();
  double _startZoom = 0;
  Offset _last = Offset.zero;
  Offset _tapAt = Offset.zero;

  void _tap(Offset at) {
    final onTap = widget.onTap;
    if (onTap == null) return;
    final p = widget.camera.geo(at);
    Object? what;
    var near = double.infinity;
    for (final (r, o) in _hits) {
      if (!r.inflate(8).contains(at)) continue;
      final d = (r.center - at).distance;
      if (d < near) {
        near = d;
        what = o;
      }
    }
    // Las zonas, la más pequeña que contenga el punto.
    if (what == null) {
      final inside = [
        for (final z in widget.content.zones)
          if (Areas.contains(z.ring, p)) z,
      ]..sort((a, b) => Areas.m2(a.ring).compareTo(Areas.m2(b.ring)));
      what = inside.firstOrNull;
    }
    onTap(p, what);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final c = widget.camera..size = box.biggest;
      return GestureDetector(
        key: const Key('mapa'),
        behavior: HitTestBehavior.opaque,
        onScaleStart: (d) {
          _startZoom = c.zoom;
          _last = d.localFocalPoint;
        },
        onScaleUpdate: (d) {
          widget.onMoved?.call();
          if (d.scale != 1) c.zoomAround(_last, _startZoom + log(d.scale) / ln2);
          final delta = d.localFocalPoint - _last;
          _last = d.localFocalPoint;
          c.set(c.x - delta.dx / c.worldPx, c.y - delta.dy / c.worldPx, c.zoom);
        },
        onTapUp: (d) => _tap(d.localPosition),
        onDoubleTapDown: (d) => _tapAt = d.localPosition,
        onDoubleTap: () => c.zoomAround(_tapAt, c.zoom + 1),
        onLongPressStart: widget.onLongPress == null ? null : (d) => widget.onLongPress!(c.geo(d.localPosition)),
        // Dos capas: la brújula mueve la flecha varias veces por segundo y no hay
        // por qué volver a pintar la foto y las calles cada vez.
        child: Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(
              child: CustomPaint(
                painter: _GroundPainter(
                  camera: c,
                  book: widget.book,
                  images: widget.images,
                  streets: widget.streets,
                  photo: widget.photo,
                  paths: _paths,
                  dpr: MediaQuery.devicePixelRatioOf(context),
                ),
              ),
            ),
            RepaintBoundary(
              child: CustomPaint(
                painter: _MarksPainter(
                  camera: c,
                  streets: widget.streets,
                  content: widget.content,
                  hits: _hits,
                  text: _text,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Las teselas de calles a la vista; las que faltan se piden.
Iterable<StreetTile> _streetTiles(MapCamera camera, StreetTiles s) sync* {
  if (camera.zoom < 7) return;
  final z = camera.zoom >= 12.5 ? Streets.zoom : (camera.zoom >= 9.5 ? Streets.farZooms[1] : Streets.farZooms[0]);
  final n = 1 << z;
  final (l, t) = camera.mercator(Offset.zero);
  final (r, b) = camera.mercator(Offset(camera.size.width, camera.size.height));
  for (var y = max(0, (t * n).floor()); y <= min(n - 1, (b * n).floor()); y++) {
    for (var x = max(0, (l * n).floor()); x <= min(n - 1, (r * n).floor()); x++) {
      final tile = s.get(z, x, y);
      if (tile == null) {
        s.want(z, x, y);
      } else {
        yield tile;
      }
    }
  }
}

/// El suelo: la foto y las calles.
class _GroundPainter extends CustomPainter {
  _GroundPainter({
    required this.camera,
    required this.book,
    required this.images,
    required this.streets,
    required this.photo,
    required this.paths,
    required this.dpr,
  }) : super(repaint: Listenable.merge([camera, images, streets]));

  final MapCamera camera;
  final AerialBook book;
  final TileImages images;
  final StreetTiles? streets;
  final bool photo;
  final _RoadPaths paths;
  final double dpr;

  static const _ground = Color(0xFF10161D);

  @override
  void paint(Canvas canvas, Size size) {
    images.begin();
    canvas
      ..clipRect(Offset.zero & size)
      ..drawRect(Offset.zero & size, Paint()..color = _ground);
    if (photo) _photo(canvas, size);
    if (streets case final s?) _roads(canvas, size, s);
  }

  @override
  bool shouldRepaint(_GroundPainter old) =>
      old.photo != photo || old.streets != streets || old.images != images || old.book != book || old.dpr != dpr;

  // ───────────────────────────────────────────────────────────── Foto ──

  /// El detalle que pide la pantalla: en las densas, un zoom más.
  int get _level => (camera.zoom + (dpr >= 1.75 ? 1 : 0)).round();

  void _photo(Canvas canvas, Size size) {
    _tiles(canvas, size, EoxCloudless.open, min(_level, EoxCloudless.open.maxZoom));
    if (_level <= AerialSource.minZoom) return;
    final view = camera.view;
    for (final s in book.touching(view)) {
      canvas.save();
      // En una frontera, cada foto hasta la suya: fuera de su región mandan blanco.
      final whole = [
        GeoPoint(view.north, view.west),
        GeoPoint(view.north, view.east),
        GeoPoint(view.south, view.west),
        GeoPoint(view.south, view.east),
      ].every(s.contains);
      if (!whole) canvas.clipPath(_border(s));
      _tiles(canvas, size, s.tiles, s.zoomFor(_level));
      canvas.restore();
    }
  }

  /// El borde, recortado a la pantalla: de cerca, el de un país entero mide
  /// millones de píxeles y pintarlo así atasca el móvil.
  Path _border(AerialSource s) {
    final path = Path()..fillType = PathFillType.evenOdd;
    final area = (Offset.zero & camera.size).inflate(50);
    for (final r in s.rings) {
      final ring = cropRing([for (var i = 0; i < r.length; i += 2) camera.at(GeoPoint(r[i + 1], r[i]))], area);
      if (ring.length > 2) path.addPolygon(ring, true);
    }
    return path;
  }

  void _tiles(Canvas canvas, Size size, TileSource src, int z) {
    final n = 1 << z;
    final (l, t) = camera.mercator(Offset.zero);
    final (r, b) = camera.mercator(Offset(size.width, size.height));
    final x0 = max(0, (l * n).floor()), x1 = min(n - 1, (r * n).floor());
    final y0 = max(0, (t * n).floor()), y1 = min(n - 1, (b * n).floor());
    if ((x1 - x0 + 1) * (y1 - y0 + 1) > 160) return;
    final side = camera.worldPx / n;
    final paint = Paint()..filterQuality = FilterQuality.medium;
    // Del centro hacia fuera: lo que se mira llega antes.
    final cells = [
      for (var y = y0; y <= y1; y++)
        for (var x = x0; x <= x1; x++) (x, y),
    ];
    final cx = camera.x * n - .5, cy = camera.y * n - .5;
    double far((int, int) c) => (c.$1 - cx) * (c.$1 - cx) + (c.$2 - cy) * (c.$2 - cy);
    cells.sort((a, b) => far(a).compareTo(far(b)));
    for (final (x, y) in cells) {
      final o = camera.screen(x / n, y / n);
      final dst = Rect.fromLTWH(o.dx - .25, o.dy - .25, side + .5, side + .5);
      final img = images.get(src, z, x, y);
      if (img != null) {
        canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), dst, paint);
        continue;
      }
      images.want(src, z, x, y);
      // Mientras llega, la de menos zoom que la cubre, ampliada.
      for (var d = 1; d <= 5 && z - d >= 0; d++) {
        final up = images.get(src, z - d, x >> d, y >> d);
        if (up == null) continue;
        final part = up.width / (1 << d);
        final sx = (x - ((x >> d) << d)) * part, sy = (y - ((y >> d) << d)) * part;
        canvas.drawImageRect(up, Rect.fromLTWH(sx, sy, part, part), dst, paint);
        break;
      }
    }
  }

  // ─────────────────────────────────────────────────── Calles y nombres ──

  void _roads(Canvas canvas, Size size, StreetTiles s) {
    final zoom = camera.zoom;
    final tiles = _streetTiles(camera, s).toList();
    final grow = ((zoom - 11) / 6).clamp(.4, 1.6);
    void draw(RoadClass c, Color color, double width) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color;
      for (final t in tiles) {
        final path = paths.get(t, c);
        if (path == null) continue;
        final side = camera.worldPx / (1 << t.z);
        final o = camera.screen(t.x / (1 << t.z), t.y / (1 << t.z));
        final k = side / StreetTile.extent;
        canvas
          ..save()
          ..clipRect(Rect.fromLTWH(o.dx, o.dy, side, side))
          ..translate(o.dx, o.dy)
          ..scale(k)
          ..drawPath(path, paint..strokeWidth = width * grow / k)
          ..restore();
      }
    }

    // Sobre la foto, finas y translúcidas: que se vea el suelo.
    final soft = photo ? .55 : 1.0;
    if (zoom >= 14.5) draw(RoadClass.path, Color.fromRGBO(255, 214, 153, .7 * soft), 1.1);
    if (zoom >= 13) draw(RoadClass.street, Color.fromRGBO(255, 255, 255, .8 * soft), 1.8);
    draw(RoadClass.main, Color.fromRGBO(255, 224, 130, soft), 3);
  }

}

/// Lo que va encima: nombres, sitios, zonas, marcas y dónde está la persona.
class _MarksPainter extends CustomPainter {
  _MarksPainter({required this.camera, required this.streets, required this.content, required this.hits, required this.text})
    : super(repaint: Listenable.merge([camera, streets]));

  final MapCamera camera;
  final StreetTiles? streets;
  final MapContent content;
  final List<(Rect, Object)> hits;
  final _TextCache text;

  @override
  void paint(Canvas canvas, Size size) {
    hits.clear();
    canvas.clipRect(Offset.zero & size);
    _packs(canvas);
    _zones(canvas);
    _track(canvas);
    _draft(canvas);
    final taken = <Rect>[];
    _points(canvas, size, taken);
    if (streets case final s?) _labels(canvas, size, s, taken);
    _me(canvas);
    if (content.frameM case final m?) _frame(canvas, size, m);
  }

  @override
  bool shouldRepaint(_MarksPainter old) => old.content != content || old.streets != streets;

  void _labels(Canvas canvas, Size size, StreetTiles s, List<Rect> taken) {
    final zoom = camera.zoom;
    final tiles = _streetTiles(camera, s).toList();
    final screen = (Offset.zero & size).inflate(20);
    if (zoom >= 14.5 && content.places.isNotEmpty) {
      var shown = 0;
      for (final t in tiles) {
        for (final p in t.places) {
          if (!content.places.contains(p.kind)) continue;
          final o = camera.at(p.point);
          final r = Rect.fromCircle(center: o, radius: 11);
          if (!screen.contains(o) || taken.any(r.overlaps)) continue;
          if (++shown > 90) break;
          taken.add(r);
          _badge(canvas, o, p.kind, 10);
          hits.add((r, p));
          if (zoom >= 16.5) {
            final tp = text.get(p.name, 11, FontWeight.w600);
            final at = Rect.fromLTWH(o.dx - tp.width / 2, o.dy + 12, tp.width, tp.height);
            if (!taken.any(at.overlaps)) {
              taken.add(at);
              tp.paint(canvas, at.topLeft);
            }
          }
        }
      }
    }
    for (final t in tiles) {
      final n = 1 << t.z;
      for (final w in t.towns) {
        if (zoom < w.minZoom || zoom > w.minZoom + 7) continue;
        final o = camera.screen((t.x + w.x) / n, (t.y + w.y) / n);
        if (!screen.contains(o)) continue;
        final tp = text.get(w.text, w.minZoom < 11 ? 15 : 13, FontWeight.w700);
        final r = Rect.fromCenter(center: o, width: tp.width, height: tp.height);
        if (taken.any(r.inflate(4).overlaps)) continue;
        taken.add(r);
        tp.paint(canvas, r.topLeft);
      }
    }
    if (zoom < 15) return;
    final said = <String, Offset>{};
    for (final t in tiles) {
      final side = camera.worldPx / (1 << t.z);
      final o0 = camera.screen(t.x / (1 << t.z), t.y / (1 << t.z));
      for (final w in t.names) {
        final o = o0 + Offset(w.x * side, w.y * side);
        if (!screen.contains(o)) continue;
        if (said[w.text] case final before? when (before - o).distance < 220) continue;
        // Si no cabe ni por asomo, ni medirlo: en una ciudad hay miles.
        if (w.text.length * 4.5 > w.length * side * 1.15) continue;
        final tp = text.get(w.text, w.big ? 12.5 : 11.5, FontWeight.w500);
        if (tp.width > w.length * side * 1.15) continue;
        final c = cos(w.angle).abs(), sn = sin(w.angle).abs();
        final r = Rect.fromCenter(center: o, width: tp.width * c + tp.height * sn, height: tp.width * sn + tp.height * c);
        if (taken.any(r.overlaps)) continue;
        taken.add(r);
        said[w.text] = o;
        canvas
          ..save()
          ..translate(o.dx, o.dy)
          ..rotate(w.angle);
        tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
        canvas.restore();
      }
    }
  }

  // ──────────────────────────────────────────────── Lo de la persona ──

  Path _ring(List<GeoPoint> ring, {bool close = true}) {
    final path = Path();
    for (final (i, p) in ring.indexed) {
      final o = camera.at(p);
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    if (close) path.close();
    return path;
  }

  void _zones(Canvas canvas) {
    for (final z in content.zones) {
      if (z.ring.length < 3) continue;
      final color = WaypointLook.of(z.kind).$2;
      final on = z.id == content.selected;
      final path = _ring(z.ring);
      canvas
        ..drawPath(path, Paint()..color = color.withValues(alpha: on ? .42 : .3))
        ..drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = on ? 4 : 2.5
            ..color = color,
        );
    }
  }

  void _draft(Canvas canvas) {
    final d = content.draft;
    if (d.isEmpty) return;
    const color = Ui.lime;
    final path = _ring(d, close: d.length > 2);
    if (d.length > 2) canvas.drawPath(path, Paint()..color = color.withValues(alpha: .28));
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = color,
    );
    if (d.length > 23) return; // un círculo: sin esquinas
    for (final p in d) {
      canvas
        ..drawCircle(camera.at(p), 7, Paint()..color = const Color(0xFF111111))
        ..drawCircle(camera.at(p), 5, Paint()..color = color);
    }
  }

  void _track(Canvas canvas) {
    if (content.track.length < 2) return;
    final path = _ring(content.track, close: false);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas
      ..drawPath(
        path,
        p
          ..strokeWidth = 6
          ..color = const Color(0xCCFFFFFF),
      )
      ..drawPath(
        path,
        p
          ..strokeWidth = 3
          ..color = Ui.connector,
      );
  }

  void _points(Canvas canvas, Size size, List<Rect> taken) {
    final screen = (Offset.zero & size).inflate(40);
    // El abierto, el último: encima de los demás.
    final list = [...content.points]
      ..sort((a, b) => (a.id == content.selected ? 1 : 0) - (b.id == content.selected ? 1 : 0));
    for (final w in list) {
      final o = camera.at(w.point);
      if (!screen.contains(o)) continue;
      final radius = w.id == content.selected ? 21.0 : 17.0;
      _badge(canvas, o, w.kind, radius);
      final r = Rect.fromCircle(center: o, radius: radius);
      hits.add((r, w));
      taken.add(r);
      if (camera.zoom >= 13) _caption(canvas, o + Offset(0, radius + 3), w.name, taken);
    }
    for (final z in content.zones) {
      if (z.ring.length < 3 || camera.zoom < 11) continue;
      final o = camera.at(Areas.center(z.ring));
      if (!screen.contains(o)) continue;
      final r = Rect.fromCircle(center: o, radius: 13);
      if (taken.any(r.overlaps)) continue;
      _badge(canvas, o, z.kind, 13);
      hits.add((r, z));
      taken.add(r);
      _caption(canvas, o + const Offset(0, 16), z.name, taken);
    }
  }

  void _caption(Canvas canvas, Offset top, String name, List<Rect> taken) {
    final tp = text.get(name, 12.5, FontWeight.w700);
    final r = Rect.fromLTWH(top.dx - tp.width / 2, top.dy, tp.width, tp.height);
    if (taken.any(r.overlaps)) return;
    taken.add(r);
    tp.paint(canvas, r.topLeft);
  }

  void _badge(Canvas canvas, Offset o, WaypointKind kind, double radius) {
    final (icon, bg, fg, _) = WaypointLook.of(kind);
    canvas
      ..drawCircle(o + const Offset(0, 1.5), radius + 1, Paint()..color = const Color(0x66000000))
      ..drawCircle(o, radius, Paint()..color = Colors.white)
      ..drawCircle(o, radius - 2, Paint()..color = bg);
    final tp = text.icon(icon, radius * 1.1, fg);
    tp.paint(canvas, o - Offset(tp.width / 2, tp.height / 2));
  }

  void _me(Canvas canvas) {
    final me = content.me;
    if (me == null) return;
    const blue = Color(0xFF1E7BF0);
    final o = camera.at(me);
    final r = content.accuracyM / camera.metersPerPx;
    if (r > 14 && r < 2000) canvas.drawCircle(o, r, Paint()..color = blue.withValues(alpha: .16));
    if (content.heading case final h?) {
      canvas
        ..save()
        ..translate(o.dx, o.dy)
        ..rotate(h * pi / 180)
        ..drawPath(
          Path()
            ..moveTo(0, -30)
            ..lineTo(12, -9)
            ..lineTo(-12, -9)
            ..close(),
          Paint()..color = blue.withValues(alpha: .85),
        )
        ..restore();
    }
    canvas
      ..drawCircle(o, 11, Paint()..color = Colors.white)
      ..drawCircle(o, 8, Paint()..color = blue);
  }

  // ────────────────────────────────────────────────────── Al descargar ──

  void _packs(Canvas canvas) {
    for (final b in content.packs) {
      final r = Rect.fromPoints(camera.at(GeoPoint(b.north, b.west)), camera.at(GeoPoint(b.south, b.east)));
      canvas
        ..drawRect(r, Paint()..color = const Color(0x2222A851))
        ..drawRect(
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = const Color(0xFF22A851),
        );
    }
  }

  void _frame(Canvas canvas, Size size, double sideM) {
    final b = camera.frame(sideM);
    final r = Rect.fromPoints(camera.at(GeoPoint(b.north, b.west)), camera.at(GeoPoint(b.south, b.east)));
    canvas
      ..drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(Offset.zero & size)
          ..addRect(r),
        Paint()..color = const Color(0x88000000),
      )
      ..drawRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = Ui.lime,
      );
  }
}

/// La parte de un polígono que cae en [area] (Sutherland y Hodgman).
@visibleForTesting
List<Offset> cropRing(List<Offset> ring, Rect area) {
  var out = ring;
  List<Offset> cut(List<Offset> p, double Function(Offset) d) {
    final r = <Offset>[];
    for (var i = 0; i < p.length; i++) {
      final a = p[i], b = p[(i + 1) % p.length];
      final da = d(a), db = d(b);
      if (da >= 0) r.add(a);
      if ((da >= 0) != (db >= 0)) r.add(Offset.lerp(a, b, da / (da - db))!);
    }
    return r;
  }

  for (final d in <double Function(Offset)>[
    (o) => o.dx - area.left,
    (o) => area.right - o.dx,
    (o) => o.dy - area.top,
    (o) => area.bottom - o.dy,
  ]) {
    out = cut(out, d);
    if (out.isEmpty) break;
  }
  return out;
}

/// Las líneas de cada tesela, construidas una vez.
class _RoadPaths {
  final _of = Expando<Map<RoadClass, Path?>>();

  Path? get(StreetTile t, RoadClass c) {
    final m = _of[t] ??= {};
    return m.putIfAbsent(c, () {
      final lines = t.roads[c];
      if (lines == null) return null;
      final path = Path();
      for (final l in lines) {
        path.moveTo(l[0].toDouble(), l[1].toDouble());
        for (var i = 2; i < l.length; i += 2) {
          path.lineTo(l[i].toDouble(), l[i + 1].toDouble());
        }
      }
      return path;
    });
  }
}

/// Textos ya medidos: medir es lo caro al mover el mapa.
class _TextCache {
  static const _most = 1500;
  final _items = <Object, TextPainter>{};

  TextPainter get(String s, double size, FontWeight weight) => _get(
    (s, size, weight),
    TextSpan(
      text: s,
      style: Txt.label.copyWith(
        fontSize: size,
        fontWeight: weight,
        color: Colors.white,
        height: 1.15,
        shadows: const [Shadow(blurRadius: 3), Shadow(blurRadius: 5), Shadow(offset: Offset(0, 1), blurRadius: 1)],
      ),
    ),
  );

  TextPainter icon(IconData i, double size, Color color) => _get(
    (i.codePoint, size, color),
    TextSpan(
      text: String.fromCharCode(i.codePoint),
      style: TextStyle(fontFamily: i.fontFamily, package: i.fontPackage, fontSize: size, color: color, height: 1),
    ),
  );

  TextPainter _get(Object key, TextSpan span) {
    final hit = _items.remove(key);
    if (hit != null) return _items[key] = hit;
    final tp = TextPainter(text: span, textDirection: TextDirection.ltr, maxLines: 1, ellipsis: '…')..layout(maxWidth: 190);
    _items[key] = tp;
    if (_items.length > _most) _items.remove(_items.keys.first);
    return tp;
  }
}
