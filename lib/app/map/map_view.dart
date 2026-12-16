import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/geo.dart';
import '../ui/tokens.dart';
import 'world_map.dart';

/// Carga única del mapa base empaquetado en la app.
abstract final class WorldMapAsset {
  static const path = 'assets/map/world.cwm';
  static Future<WorldMap>? _future;
  static Future<WorldMap> load([AssetBundle? bundle]) =>
      _future ??= (bundle ?? rootBundle).load(path).then((b) => WorldMap.parse(Uint8List.sublistView(b)));

  /// Para tests y capturas: mapa ya cargado, disponible en el primer frame.
  static void preload(WorldMap map) => _future = SynchronousFuture(map);
}

/// Colores del mapa (en la misma línea clara que el resto de la app).
abstract final class MapColors {
  static const ocean = Color(0xFFDCE7EB);
  static const land = Color(0xFFF8F7F3);
  static const river = Color(0xFFA8CADB);
  static const border = Color(0xFFC9C2B6);
  static const track = Ui.connector;
  static const me = Color(0xFF1E7BF0);
}

/// Cámara: centro en Mercator (0..1) y zoom (256·2^zoom píxeles por mundo).
class MapController extends ChangeNotifier {
  static const minZoom = 0.5;
  static const maxZoom = 18.0;

  double _x = 0.5, _y = 0.42, _zoom = 1.6; // vista inicial: el mundo
  double get x => _x;
  double get y => _y;
  double get zoom => _zoom;
  double get worldPx => 256 * pow(2, _zoom).toDouble();

  /// Seguir la posición del GPS hasta que el usuario mueva el mapa.
  bool following = false;

  void set(double x, double y, double zoom) {
    _x = x.clamp(0.0, 1.0);
    _y = y.clamp(0.0, 1.0);
    _zoom = zoom.clamp(minZoom, maxZoom);
    notifyListeners();
  }

  void moveTo(GeoPoint p, {double? zoom}) {
    final (x, y) = Geo.toMercator(p);
    set(x, y, zoom ?? _zoom);
  }

  Offset toScreen(double mx, double my, Size size) =>
      Offset((mx - _x) * worldPx + size.width / 2, (my - _y) * worldPx + size.height / 2);

  Offset geoToScreen(GeoPoint p, Size size) {
    final (x, y) = Geo.toMercator(p);
    return toScreen(x, y, size);
  }

  (double, double) toMercator(Offset s, Size size) =>
      ((s.dx - size.width / 2) / worldPx + _x, (s.dy - size.height / 2) / worldPx + _y);

  /// Zoom manteniendo fijo el punto de la pantalla [focal].
  void zoomAround(Offset focal, Size size, double newZoom) {
    final (mx, my) = toMercator(focal, size);
    final z = newZoom.clamp(minZoom, maxZoom);
    final w = 256 * pow(2, z).toDouble();
    set(mx - (focal.dx - size.width / 2) / w, my - (focal.dy - size.height / 2) / w, z);
  }

  /// Metros que mide [px] píxeles en el centro de la vista.
  double metersFor(double px) => px / worldPx * Geo.metersPerUnit(Geo.fromMercator(_x, _y).lat);
}

/// Mapa base + camino. Lo que va encima (posición, puntos) lo pone quien lo usa
/// con [MapController.geoToScreen], para que sean widgets pulsables normales.
class WorldMapView extends StatefulWidget {
  const WorldMapView({super.key, required this.map, required this.controller, this.track = const []});
  final WorldMap map;
  final MapController controller;
  final List<GeoPoint> track;

  @override
  State<WorldMapView> createState() => _WorldMapViewState();
}

class _WorldMapViewState extends State<WorldMapView> {
  final _cache = _PathCache();
  final _labels = _LabelCache();
  double _startZoom = 0;
  Offset _lastFocal = Offset.zero;
  Offset? _doubleTapAt;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onScaleStart: (d) {
            _startZoom = c.zoom;
            _lastFocal = d.localFocalPoint;
          },
          onScaleUpdate: (d) {
            c.following = false;
            final z = _startZoom + log(d.scale) / ln2;
            c.zoomAround(_lastFocal, size, z);
            final delta = d.localFocalPoint - _lastFocal;
            c.set(c.x - delta.dx / c.worldPx, c.y - delta.dy / c.worldPx, c.zoom);
            _lastFocal = d.localFocalPoint;
          },
          onDoubleTapDown: (d) => _doubleTapAt = d.localPosition,
          onDoubleTap: () => c.zoomAround(_doubleTapAt ?? size.center(Offset.zero), size, c.zoom + 1),
          child: RepaintBoundary(
            child: CustomPaint(size: size, painter: _MapPainter(widget.map, c, widget.track, _cache, _labels)),
          ),
        );
      },
    );
  }
}

class _MapPainter extends CustomPainter {
  _MapPainter(this.map, this.cam, this.track, this.cache, this.labels) : super(repaint: cam);
  final WorldMap map;
  final MapController cam;
  final List<GeoPoint> track;
  final _PathCache cache;
  final _LabelCache labels;

  static const _layers = [
    (MapKind.land, MapColors.land, null),
    (MapKind.lake, MapColors.ocean, null),
    (MapKind.river, MapColors.river, 1.0),
    (MapKind.border, MapColors.border, 1.0),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = MapColors.ocean);
    final (left, top) = cam.toMercator(Offset.zero, size);
    final (right, bottom) = cam.toMercator(Offset(size.width, size.height), size);

    for (final (kind, color, stroke) in _layers) {
      final set = map.tilesetFor(kind, cam.zoom);
      if (set == null) continue;
      final paint = Paint()
        ..color = color
        ..isAntiAlias = true;
      for (final t in _visible(set, left, top, right, bottom)) {
        final path = cache.get(set, t, kind);
        if (path == null) continue;
        final n = set.tilesPerSide;
        final scale = cam.worldPx / n / set.extent;
        canvas
          ..save()
          ..translate(
            (t.x / n - cam.x) * cam.worldPx + size.width / 2,
            (t.y / n - cam.y) * cam.worldPx + size.height / 2,
          )
          ..scale(scale);
        if (stroke != null) {
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke / scale;
        }
        canvas
          ..drawPath(path, paint)
          ..restore();
      }
    }

    _paintTrack(canvas, size);
    _paintLabels(canvas, size, left, top, right, bottom);
  }

  Iterable<MapTile> _visible(MapTileset set, double left, double top, double right, double bottom) sync* {
    final n = set.tilesPerSide;
    final x0 = (left * n).floor().clamp(0, n - 1), x1 = (right * n).floor().clamp(0, n - 1);
    final y0 = (top * n).floor().clamp(0, n - 1), y1 = (bottom * n).floor().clamp(0, n - 1);
    for (var y = y0; y <= y1; y++) {
      for (var x = x0; x <= x1; x++) {
        final t = set.tile(x, y);
        if (t != null) yield t;
      }
    }
  }

  void _paintTrack(Canvas canvas, Size size) {
    if (track.length < 2) return;
    final path = Path();
    Offset? last;
    for (final p in track) {
      final s = cam.geoToScreen(p, size);
      if (last == null) {
        path.moveTo(s.dx, s.dy);
      } else if ((s - last).distanceSquared < 2.25) {
        continue; // menos de 1,5 px: no aporta nada
      } else {
        path.lineTo(s.dx, s.dy);
      }
      last = s;
    }
    final end = cam.geoToScreen(track.last, size);
    path.lineTo(end.dx, end.dy);
    canvas
      ..drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = Colors.white,
      )
      ..drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = MapColors.track,
      );
    final start = cam.geoToScreen(track.first, size);
    canvas
      ..drawCircle(start, 5, Paint()..color = Colors.white)
      ..drawCircle(
        start,
        5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = MapColors.track,
      );
  }

  void _paintLabels(Canvas canvas, Size size, double left, double top, double right, double bottom) {
    final set = map.tilesetFor(MapKind.place, cam.zoom);
    if (set == null) return;
    final n = set.tilesPerSide;
    final candidates = <(MapPlace, Offset)>[];
    for (final t in _visible(set, left, top, right, bottom)) {
      for (final p in t.places) {
        if (p.minZoom > cam.zoom + 1.2) continue;
        final s = cam.toScreen((t.x + p.x / set.extent) / n, (t.y + p.y / set.extent) / n, size);
        if (s.dx < -40 || s.dy < -20 || s.dx > size.width + 40 || s.dy > size.height + 20) continue;
        candidates.add((p, s));
      }
    }
    candidates.sort((a, b) => a.$1.minZoom.compareTo(b.$1.minZoom));
    final taken = <Rect>[];
    final dot = Paint()..color = Ui.inkSoft;
    var drawn = 0;
    for (final (p, s) in candidates) {
      final tp = labels.get(p.name);
      final rect = Rect.fromLTWH(s.dx + 6, s.dy - tp.height / 2, tp.width, tp.height).inflate(3);
      if (taken.any(rect.overlaps)) continue;
      taken.add(rect);
      canvas.drawCircle(s, 2.5, dot);
      tp.paint(canvas, Offset(s.dx + 6, s.dy - tp.height / 2));
      if (++drawn >= 60) break;
    }
  }

  @override
  bool shouldRepaint(_MapPainter old) => old.track != track || old.map != map;
}

/// Paths por tesela y tipo, construidos una vez y reutilizados (LRU).
class _PathCache {
  static const capacity = 400;
  final _paths = <String, Path?>{};

  Path? get(MapTileset set, MapTile t, int kind) {
    final key = '${identityHashCode(set)}:${t.x}:${t.y}:$kind';
    if (_paths.containsKey(key)) {
      final p = _paths.remove(key);
      return _paths[key] = p; // al final = usado hace poco
    }
    final parts = t.parts[kind];
    Path? path;
    if (parts != null && parts.isNotEmpty) {
      final polygon = MapKind.polygons.contains(kind);
      path = Path()..fillType = PathFillType.evenOdd;
      for (final pts in parts) {
        path.moveTo(pts[0].toDouble(), pts[1].toDouble());
        for (var i = 2; i < pts.length; i += 2) {
          path.lineTo(pts[i].toDouble(), pts[i + 1].toDouble());
        }
        if (polygon) path.close();
      }
    }
    _paths[key] = path;
    if (_paths.length > capacity) _paths.remove(_paths.keys.first);
    return path;
  }
}

class _LabelCache {
  static const capacity = 300;
  final _items = <String, TextPainter>{};

  TextPainter get(String name) {
    final hit = _items.remove(name);
    if (hit != null) return _items[name] = hit;
    final tp = TextPainter(
      text: TextSpan(
        text: name,
        style: Txt.label.copyWith(
          fontSize: 11,
          color: Ui.inkSoft,
          shadows: const [Shadow(color: Colors.white, blurRadius: 3)],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    _items[name] = tp;
    if (_items.length > capacity) _items.remove(_items.keys.first);
    return tp;
  }
}
