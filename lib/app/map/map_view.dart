import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/geo.dart';
import '../../core/imagery.dart';
import '../../core/terrain.dart';
import '../ui/tokens.dart';
import 'mgrs_grid.dart';
import 'osm_tiles.dart';
import 'raster_layer.dart';
import 'relief.dart';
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

/// Colores del mapa: los de la paleta vigente (clara u oscura), ver tokens.dart.
abstract final class MapColors {
  static MapPalette get _m => Ui.palette.map;
  static Color get ocean => _m.ocean;
  static Color get land => _m.land;
  static Color get river => _m.river;
  static Color get border => _m.border;
  static Color get road => _m.road;
  static Color get roadCasing => _m.roadCasing;
  static Color get minor => _m.minor;
  static Color get minorCasing => _m.minorCasing;
  static Color get dirtTrack => _m.dirtTrack;
  static Color get footpath => _m.footpath;
  static Color get cliff => _m.cliff;
  static Color get peak => _m.peak;
  static Color get water => _m.water;
  static Color get halo => _m.halo;
  static Color get trackHalo => _m.trackHalo;
  static Color get forest => _m.forest;
  static Color get scrub => _m.scrub;
  static Color get grass => _m.grass;
  static Color get bare => _m.bare;
  static Color get crop => _m.crop;
  static Color get wetland => _m.wetland;
  static Color get urban => _m.urban;
  static Color get building => _m.building;
  static Color get contour => _m.contour;
  static Color get contourMajor => _m.contourMajor;
  // Iguales en las dos paletas.
  static const track = Ui.connector;
  static const me = Color(0xFF1E7BF0);
}

/// Cómo se pinta un tipo de capa. [width] en píxeles a zoom 15; null = relleno.
class _Style {
  _Style(this.kind, this.color, [this.width, this.scaled = false]);
  final int kind;
  final Color color;
  final double? width;

  /// Más fina al alejarse (caminos), o fija (ríos y fronteras del mapa base).
  final bool scaled;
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
  const WorldMapView({
    super.key,
    required this.map,
    required this.controller,
    this.packs = const [],
    this.track = const [],
    this.onLongPress,
    this.raster,
    this.osm,
    this.grid = false,
  });
  final WorldMap map;

  /// Mapa mundial de OpenStreetMap, encima del mapa base y debajo de los
  /// paquetes (que añaden curvas de nivel y relieve).
  final OsmTiles? osm;

  /// Capa en imagen encima del mapa propio (satélite, topográfico). Donde aún
  /// no hay tesela se ve el mapa propio debajo.
  final RasterTiles? raster;

  /// Cuadrícula militar (UTM/MGRS) encima de todo.
  final bool grid;

  /// Pulsación larga: el punto exacto bajo el dedo.
  final void Function(GeoPoint point)? onLongPress;

  /// Paquetes de zona: se pintan encima del mapa base donde los haya.
  final List<WorldMap> packs;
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

  // Relieve sombreado por paquete y tema: se pide una vez y se repinta al llegar.
  final _asked = <(ElevationGrid, bool)>{};

  List<ReliefImage> _reliefFor() {
    final dark = Ui.palette.brightness == Brightness.dark;
    final out = <ReliefImage>[];
    for (final m in widget.packs) {
      final g = m.terrain;
      if (g == null) continue;
      final img = ReliefImage.cached(g, dark: dark);
      if (img != null) {
        out.add(img);
      } else if (_asked.add((g, dark))) {
        ReliefImage.obtain(g, dark: dark).then((_) {
          if (mounted) setState(() {});
        });
      }
    }
    return out;
  }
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
          onLongPressStart: widget.onLongPress == null
              ? null
              : (d) {
                  final (mx, my) = c.toMercator(d.localPosition, size);
                  widget.onLongPress!(Geo.fromMercator(mx, my));
                },
          child: RepaintBoundary(
            child: CustomPaint(
              size: size,
              painter: _MapPainter(
                [
                  if (widget.osm case final o?) ...[
                    [widget.map],
                    [o.map, ...widget.packs],
                  ] else
                    [widget.map, ...widget.packs],
                ],
                c,
                widget.track,
                _cache,
                _labels,
                _reliefFor(),
                raster: widget.raster,
                osm: widget.osm,
                grid: widget.grid,
                pixelRatio: MediaQuery.devicePixelRatioOf(context),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MapPainter extends CustomPainter {
  _MapPainter(
    this.groups,
    this.cam,
    this.track,
    this.cache,
    this.labels,
    this.relief, {
    this.raster,
    this.osm,
    this.grid = false,
    this.pixelRatio = 1,
  }) : palette = Ui.palette,
       maps = [for (final g in groups) ...g],
       super(repaint: Listenable.merge([cam, raster, osm]));
  final Palette palette;
  final RasterTiles? raster;
  final OsmTiles? osm;
  final bool grid;
  final double pixelRatio;

  /// La foto aérea lleva los nombres del mapa propio encima (claros, con sombra
  /// oscura); el topográfico ya trae los suyos.
  bool get _satellite => raster != null && raster!.source.id == Ign.satellite.id;
  final List<ReliefImage> relief;

  /// Se pintan uno tras otro, cada uno con todas sus capas: el de arriba tapa
  /// entero al de abajo donde tiene tesela (el mundial sobre el básico).
  final List<List<WorldMap>> groups;
  final List<WorldMap> maps;
  final MapController cam;
  final List<GeoPoint> track;
  final _PathCache cache;
  final _LabelCache labels;

  // De abajo arriba. Las carreteras van en dos pasadas: borde y relleno.
  static List<_Style> get _layers => [
    _Style(MapKind.land, MapColors.land),
    // Lo que cubre el suelo: de más a menos extenso, para que lo pequeño quede encima.
    _Style(MapKind.crop, MapColors.crop),
    _Style(MapKind.grass, MapColors.grass),
    _Style(MapKind.scrub, MapColors.scrub),
    _Style(MapKind.forest, MapColors.forest),
    _Style(MapKind.bare, MapColors.bare),
    _Style(MapKind.wetland, MapColors.wetland),
    _Style(MapKind.urban, MapColors.urban),
    _Style(MapKind.lake, MapColors.ocean),
    // Zonas militares: rayado rojo suave y borde, como en los mapas oficiales.
    _Style(MapKind.military, const Color(0x26D32F2F)),
    _Style(MapKind.military, const Color(0xB3D32F2F), 1.4),
    // El relieve, fino y fijo: se lee la forma del terreno sin tapar los caminos.
    _Style(MapKind.contour, MapColors.contour, 0.7),
    _Style(MapKind.contourMajor, MapColors.contourMajor, 1.2),
    _Style(MapKind.river, MapColors.river, 1.0),
    _Style(MapKind.stream, MapColors.river, 1.3, true),
    _Style(MapKind.building, MapColors.building),
    _Style(MapKind.border, MapColors.border, 1.0),
    _Style(MapKind.cliff, MapColors.cliff, 1.5, true),
    _Style(MapKind.rail, MapColors.cliff, 1.2),
    _Style(MapKind.track, MapColors.dirtTrack, 1.7, true),
    _Style(MapKind.path, MapColors.footpath, 1.6, true),
    _Style(MapKind.minor, MapColors.minorCasing, 4.2, true),
    _Style(MapKind.road, MapColors.roadCasing, 6.5, true),
    _Style(MapKind.minor, MapColors.minor, 2.8, true),
    _Style(MapKind.road, MapColors.road, 4.5, true),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    // Los textos cacheados llevan el color de la paleta (clara sobre la foto aérea).
    labels.palette = _satellite ? Palette.dark : palette;
    canvas.drawRect(Offset.zero & size, Paint()..color = MapColors.ocean);
    final (left, top) = cam.toMercator(Offset.zero, size);
    final (right, bottom) = cam.toMercator(Offset(size.width, size.height), size);

    // Caminos más finos al alejarse: a zoom 11 un 45 %, a zoom 15 o más, completos.
    final shrink = ((cam.zoom - 9) / 6).clamp(0.45, 1.0);
    // El IGN solo cubre España: fuera, el mapa mundial debajo; dentro, sobra.
    final nw = Geo.fromMercator(left.clamp(0.0, 1.0), top.clamp(0.0, 1.0));
    final se = Geo.fromMercator(right.clamp(0.0, 1.0), bottom.clamp(0.0, 1.0));
    final rasterHere = raster != null && Ign.touches(nw.lon, se.lat, se.lon, nw.lat);
    final osmMap = osm?.map;
    // De lejos basta el mapa del mundo de la app: las teselas mundiales de
    // poco zoom pesan cientos de KB. Y el topográfico ya cubre el mundo hasta
    // el zoom 8 (mapas provinciales y del mundo del IGN).
    final skipOsm =
        cam.zoom < 5 ||
        (raster != null && (Ign.coversAll(nw.lon, se.lat, se.lon, nw.lat) || (!_satellite && cam.zoom < 8)));
    final groups = osmMap != null && skipOsm
        ? [
            [
              for (final g in this.groups)
                for (final m in g)
                  if (m != osmMap) m,
            ],
          ]
        : this.groups;
    final maps = [for (final g in groups) ...g];
    for (final group in groups) {
      final last = identical(group, groups.last);
      for (final style in _layers) {
        if (last && style.kind == MapKind.lake && cam.zoom >= 8) _paintRelief(canvas, size);
        _paintStyle(canvas, size, group, style, shrink, left, top, right, bottom);
      }
    }

    if (raster case final r? when rasterHere) paintRaster(canvas, size, cam, r, pixelRatio: pixelRatio);
    _paintTrack(canvas, size);
    if (raster == null || _satellite || !rasterHere) _paintLabels(canvas, size, maps, left, top, right, bottom);
    if (grid) MgrsGrid.paint(canvas, size, cam, onImage: _satellite);
  }

  void _paintStyle(
    Canvas canvas,
    Size size,
    List<WorldMap> group,
    _Style style,
    double shrink,
    double left,
    double top,
    double right,
    double bottom,
  ) {
    final paint = Paint()
      ..color = style.color
      ..isAntiAlias = true;
    if (style.width != null) {
      paint
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
    }
    for (final map in group) {
      final first = map.tilesetFor(style.kind, cam.zoom);
      if (first == null) continue;
      for (final (set, t) in _visible(map, first, left, top, right, bottom)) {
        final path = cache.get(set, t, style.kind);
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
        final w = style.width;
        if (w != null) paint.strokeWidth = (style.scaled ? w * shrink : w) / scale;
        canvas
          ..drawPath(path, paint)
          ..restore();
      }
    }
  }

  void _paintRelief(Canvas canvas, Size size) {
    final paint = Paint()..filterQuality = FilterQuality.medium;
    for (final r in relief) {
      final g = r.grid;
      final (x0, y0) = Geo.toMercator(GeoPoint(g.north, g.west));
      final (x1, y1) = Geo.toMercator(GeoPoint(g.south, g.east));
      final dst = Rect.fromPoints(cam.toScreen(x0, y0, size), cam.toScreen(x1, y1, size));
      if (!dst.overlaps(Offset.zero & size)) continue;
      final img = r.image;
      canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), dst, paint);
    }
  }

  /// Las teselas a la vista; donde aún no ha llegado una, la de menos zoom que
  /// la cubre (una sola vez aunque cubra varias).
  Iterable<(MapTileset, MapTile)> _visible(
    WorldMap map,
    MapTileset set,
    double left,
    double top,
    double right,
    double bottom,
  ) sync* {
    final n = set.tilesPerSide;
    final x0 = (left * n).floor().clamp(0, n - 1), x1 = (right * n).floor().clamp(0, n - 1);
    final y0 = (top * n).floor().clamp(0, n - 1), y1 = (bottom * n).floor().clamp(0, n - 1);
    Set<MapTile>? stand;
    for (var y = y0; y <= y1; y++) {
      for (var x = x0; x <= x1; x++) {
        final t = set.tile(x, y);
        if (t != null) {
          yield (set, t);
        } else if (map.standIn(set, x, y) case (final s, final p) when (stand ??= {}).add(p)) {
          yield (s, p);
        }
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
          ..color = MapColors.trackHalo,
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
      ..drawCircle(start, 5, Paint()..color = MapColors.trackHalo)
      ..drawCircle(
        start,
        5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = MapColors.track,
      );
  }

  void _paintLabels(
    Canvas canvas,
    Size size,
    List<WorldMap> maps,
    double left,
    double top,
    double right,
    double bottom,
  ) {
    final candidates = <(MapPlace, Offset)>[];
    for (final map in maps) {
      for (final kind in MapKind.points) {
        final first = map.tilesetFor(kind, cam.zoom);
        if (first == null) continue;
        for (final (set, t) in _visible(map, first, left, top, right, bottom)) {
          final n = set.tilesPerSide;
          for (final p in t.places) {
            if (p.kind != kind) continue;
            // Las ciudades se adelantan un poco; los puntos de monte, a su zoom.
            if (p.minZoom > cam.zoom + (kind == MapKind.place ? 1.2 : 0)) continue;
            final s = cam.toScreen((t.x + p.x / set.extent) / n, (t.y + p.y / set.extent) / n, size);
            if (s.dx < -40 || s.dy < -20 || s.dx > size.width + 40 || s.dy > size.height + 20) continue;
            candidates.add((p, s));
          }
        }
      }
    }
    // Primero lo que se busca (pueblos, agua, refugios, cumbres); las cotas de las curvas, al final.
    int rank(MapPlace p) => p.kind == MapKind.contourLabel ? 1 : 0;
    candidates.sort((a, b) {
      final r = rank(a.$1).compareTo(rank(b.$1));
      return r != 0 ? r : a.$1.minZoom.compareTo(b.$1.minZoom);
    });
    final taken = <Rect>[];
    var drawn = 0, heights = 0;
    for (final (p, s) in candidates) {
      final tp = labels.get(p.name, p.kind);
      if (p.kind == MapKind.contourLabel) {
        // La cota va centrada sobre la curva, sin marca.
        final rect = Rect.fromCenter(center: s, width: tp.width, height: tp.height).inflate(6);
        if (taken.any(rect.overlaps)) continue;
        taken.add(rect);
        tp.paint(canvas, s - Offset(tp.width / 2, tp.height / 2));
        if (++heights >= 24) break;
        continue;
      }
      final rect = Rect.fromLTWH(s.dx - 5, s.dy - tp.height / 2, tp.width + 13, tp.height).inflate(2);
      if (taken.any(rect.overlaps)) continue;
      taken.add(rect);
      _marker(canvas, s, p.kind);
      tp.paint(canvas, Offset(s.dx + 8, s.dy - tp.height / 2));
      if (++drawn >= 50) break;
    }
  }

  static void _marker(Canvas canvas, Offset s, int kind) {
    final halo = Paint()..color = MapColors.halo;
    switch (kind) {
      case MapKind.peak:
        final tri = Path()
          ..moveTo(s.dx, s.dy - 5)
          ..lineTo(s.dx + 5, s.dy + 4)
          ..lineTo(s.dx - 5, s.dy + 4)
          ..close();
        canvas.drawPath(tri, Paint()..color = MapColors.peak);
      case MapKind.water:
        canvas
          ..drawCircle(s, 5, halo)
          ..drawCircle(s, 3.6, Paint()..color = MapColors.water);
      case MapKind.shelter:
        final r = Rect.fromCenter(center: s, width: 9, height: 9);
        canvas
          ..drawRect(r.inflate(1.5), halo)
          ..drawRect(r, Paint()..color = Ui.ink);
      case MapKind.hospital || MapKind.health || MapKind.pharmacy:
        // Cruz blanca sobre cuadrado: rojo, sanidad; verde, farmacia. El hospital, mayor.
        final half = kind == MapKind.hospital ? 6.5 : 5.0;
        final color = kind == MapKind.pharmacy ? Tone.green.fg : Tone.red.fg;
        final r = RRect.fromRectAndRadius(Rect.fromCenter(center: s, width: half * 2, height: half * 2), const Radius.circular(3));
        final arm = half * 0.55, w = half * 0.22;
        final white = Paint()..color = const Color(0xFFFFFFFF);
        canvas
          ..drawRRect(r.inflate(1.5), halo)
          ..drawRRect(r, Paint()..color = color)
          ..drawRect(Rect.fromLTRB(s.dx - arm, s.dy - w, s.dx + arm, s.dy + w), white)
          ..drawRect(Rect.fromLTRB(s.dx - w, s.dy - arm, s.dx + w, s.dy + arm), white);
      case MapKind.police || MapKind.fire:
        canvas
          ..drawCircle(s, 6, halo)
          ..drawCircle(s, 4.6, Paint()..color = kind == MapKind.police ? Tone.blue.fg : Tone.amber.fg);
      default:
        canvas.drawCircle(s, 2.5, Paint()..color = Ui.inkSoft);
    }
  }

  @override
  bool shouldRepaint(_MapPainter old) =>
      old.track != track ||
      old.palette != palette ||
      old.raster != raster ||
      old.osm != osm ||
      old.grid != grid ||
      !listEquals(old.maps, maps) ||
      !listEquals(old.relief, relief);
}

/// Paths por tesela y tipo, construidos una vez y reutilizados (LRU).
class _PathCache {
  static const capacity = 1500; // ~25 capas × las teselas de dos o tres pantallas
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
      path = Path()..fillType = set.nonZero ? PathFillType.nonZero : PathFillType.evenOdd;
      for (final pts in parts) {
        path.moveTo(pts[0].toDouble(), pts[1].toDouble());
        for (var i = 2; i < pts.length; i += 2) {
          path.lineTo(pts[i].toDouble(), pts[i + 1].toDouble());
        }
        if (polygon) path.close();
      }
      // Los senderos, discontinuos (como en los mapas de montaña). Se trocean
      // una sola vez, en unidades de tesela; a zoom 15–16 salen trazos de ~6 px.
      if (kind == MapKind.path) {
        // Las del mapa mundial se ven a su zoom o más cerca: trazos de ~5 px.
        final u = set.nonZero ? set.extent / 256 : set.extent / 4096 * 3.6;
        path = _dashed(path, u * 5, u * 3);
      }
    }
    _paths[key] = path;
    if (_paths.length > capacity) _paths.remove(_paths.keys.first);
    return path;
  }
}

Path _dashed(Path source, double on, double off) {
  final out = Path();
  for (final m in source.computeMetrics()) {
    for (var d = 0.0; d < m.length; d += on + off) {
      out.addPath(m.extractPath(d, min(d + on, m.length)), Offset.zero);
    }
  }
  return out;
}

class _LabelCache {
  static const capacity = 300;
  final _items = <String, TextPainter>{};
  Palette? _palette;

  set palette(Palette p) {
    if (identical(p, _palette)) return;
    _palette = p;
    _items.clear();
  }

  static Color _color(int kind) => switch (kind) {
    MapKind.peak => MapColors.peak,
    MapKind.water => MapColors.water,
    MapKind.shelter => Ui.ink,
    MapKind.hospital || MapKind.health => Tone.red.fg,
    MapKind.pharmacy => Tone.green.fg,
    MapKind.police => Tone.blue.fg,
    MapKind.fire => Tone.amber.fg,
    MapKind.contourLabel => MapColors.contourMajor,
    _ => Ui.inkSoft,
  };

  TextPainter get(String name, int kind) {
    final key = '$kind:$name';
    final hit = _items.remove(key);
    if (hit != null) return _items[key] = hit;
    final tp = TextPainter(
      text: TextSpan(
        text: name,
        style: Txt.label.copyWith(
          fontSize: kind == MapKind.contourLabel ? 9.5 : 11,
          color: _color(kind),
          fontWeight: kind == MapKind.place ? null : FontWeight.w500,
          shadows: [Shadow(color: MapColors.halo, blurRadius: 3)],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    _items[key] = tp;
    if (_items.length > capacity) _items.remove(_items.keys.first);
    return tp;
  }
}
