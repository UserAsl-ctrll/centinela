import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../../core/geo.dart';
import '../../core/geo_files.dart';
import '../../core/coords.dart';
import '../../core/sun.dart';
import '../../core/terrain.dart';
import '../../core/watch_voices.dart';
import '../map/map_view.dart';
import '../map/offline_areas.dart';
import '../map/osm_tiles.dart';
import '../map/raster_layer.dart';
import '../map/signals.dart';
import '../map/tile_cache.dart';
import '../map/packs.dart';
import '../map/world_map.dart';
import '../ui/components.dart';
import 'map_guide.dart';
import 'map_layers.dart';
import 'packs_sheet.dart';
import '../ui/tokens.dart';
import 'people_sheet.dart';
import 'satellite_sheet.dart';
import 'world_screen.dart' show fmtAgo, hazardIcon, levelName, toneOf;

/// Aspecto de cada tipo de punto marcado.
abstract final class WaypointLook {
  static Map<WaypointKind, (IconData, Color, Color, String)> get _looks => {
    WaypointKind.camp: (Icons.home_rounded, Ui.ink, Ui.onInk, 'Campamento'),
    WaypointKind.water: (Icons.water_drop_rounded, Ui.cobalt, Colors.white, 'Agua'),
    WaypointKind.vehicle: (Icons.directions_car_rounded, Ui.lime, Ui.onAccent, 'Vehículo'),
    WaypointKind.shelter: (Icons.night_shelter_rounded, Color(0xFF22A851), Colors.white, 'Refugio'),
    WaypointKind.danger: (Icons.warning_rounded, Color(0xFFE5484D), Colors.white, 'Peligro'),
    WaypointKind.other: (Icons.place_rounded, Ui.magenta, Colors.white, 'Punto'),
  };
  static (IconData, Color, Color, String) of(WaypointKind k) => _looks[k]!;
}

/// Distancia legible: "350 m", "2,4 km".
String fmtDistance(double m) => m < 1000
    ? '${m.round()} m'
    : m < 10000
    ? '${fmt1(m / 1000)} km'
    : '${(m / 1000).round()} km';

/// Guarda un archivo donde elija la persona; false si cancela.
typedef SaveBytes = Future<bool> Function(String fileName, Uint8List bytes, String mimeType);

Future<bool> saveWithDialog(String fileName, Uint8List bytes, String mimeType) async =>
    await FilePicker.saveFile(fileName: fileName, bytes: bytes, mimeType: mimeType, dialogTitle: 'Guardar puntos') !=
    null;

Future<Uint8List?> pickPointsFile() async {
  final f = await FilePicker.pickFile(dialogTitle: 'Elige un archivo GPX, KML, KMZ o GeoJSON');
  return f?.readAsBytes();
}

/// Mapa sin conexión: mundo cuantizado + GPS + puntos + camino de vuelta.
class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    required this.board,
    required this.bus,
    required this.packs,
    this.pick,
    this.download,
    this.pickPoints,
    this.savePoints,
    this.areas,
    this.tiles,
    this.now = DateTime.now,
  });
  final DateTime Function() now;
  final Blackboard board;
  final EventBus bus;
  final PackLibrary packs;

  /// Para tests: sustituyen al selector de archivos y a la descarga reales.
  final PickBytes? pick;
  final DownloadBytes? download;

  /// Zonas descargadas y caché de teselas (las pruebas ponen las suyas).
  final OfflineAreas? areas;
  final TileCache? tiles;

  /// Para tests: importar y exportar puntos (GPX/KML) sin el diálogo real.
  final PickBytes? pickPoints;
  final SaveBytes? savePoints;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> with WidgetsBindingObserver {
  final _cam = MapController();
  final _map = WorldMapAsset.load();
  GeoPoint? _lastCentered;
  bool _centeredOnce = false;
  bool _wantsCompass = false;

  late final OfflineAreas _areas = widget.areas ?? OfflineAreas.shared;
  MapBase _base = MapBase.topo;
  bool _grid = false;
  bool _signalsOn = true;
  RasterTiles? _raster;

  // Señales del vigía en el mapa: se recalculan solo si cambia lo que llega.
  (WorldSnapshot?, VoicesBoard?)? _signalsFrom;
  List<MapSignal> _signals = const [];

  List<MapSignal> _signalsNow() {
    if (!_signalsOn) return const [];
    final from = (widget.board.latest<WorldSnapshot>(), widget.board.latest<VoicesBoard>());
    if (_signalsFrom case (final w, final v) when identical(w, from.$1) && identical(v, from.$2)) return _signals;
    _signalsFrom = from;
    return _signals = MapSignals.collect(world: from.$1, voices: from.$2, now: widget.now());
  }
  late final OsmTiles _osm = OsmTiles(areas: _areas, cache: widget.tiles);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _compass(true);
    widget.packs.addListener(_packsChanged);
    widget.packs.load();
    _areas.addListener(_packsChanged);
    _areas.load();
    // Sin GPS todavía: España, no el mundo entero.
    _cam.moveTo(const GeoPoint(40.0, -3.7), zoom: 5.6);
    _raster = RasterTiles(_base.source!, areas: _areas, cache: widget.tiles);
    OsmTiles.resolve(widget.tiles ?? TileCache.shared);
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    try {
      final p = await SharedPreferences.getInstance();
      final base = MapBase.values.where((b) => b.name == p.getString('map.base')).firstOrNull;
      final grid = p.getBool('map.grid');
      final signals = p.getBool('map.signals');
      if (!mounted) return;
      if (base != null) _setBase(base);
      if (grid != null) setState(() => _grid = grid);
      if (signals != null) setState(() => _signalsOn = signals);
    } on Object {
      // Sin preferencias (pruebas): lo de por defecto.
    }
  }

  void _savePref(void Function(SharedPreferences p) write) =>
      SharedPreferences.getInstance().then(write, onError: (Object _) {});

  void _setBase(MapBase b) {
    if (_raster != null && _raster!.source == b.source) return;
    final old = _raster;
    final src = b.source;
    setState(() {
      _base = b;
      _raster = src == null ? null : RasterTiles(src, areas: _areas, cache: widget.tiles);
    });
    // Tras el frame: el pintor viejo aún la tiene.
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  /// Lo que se ve en pantalla, en grados: oeste, sur, este, norte.
  (double, double, double, double) _visibleBox() {
    final size = _size(context);
    final (l, t) = _cam.toMercator(Offset.zero, size);
    final (r, b) = _cam.toMercator(Offset(size.width, size.height), size);
    final nw = Geo.fromMercator(l.clamp(0.0, 1.0), t.clamp(0.0, 1.0));
    final se = Geo.fromMercator(r.clamp(0.0, 1.0), b.clamp(0.0, 1.0));
    return (nw.lon, se.lat, se.lon, nw.lat);
  }

  void _layersSheet(LocationFix? fix) => showLayersSheet(
    context,
    base: _base,
    grid: _grid,
    areas: _areas,
    onBase: (b) {
      _setBase(b);
      _savePref((p) => p.setString('map.base', b.name));
    },
    onGrid: (v) {
      setState(() => _grid = v);
      _savePref((p) => p.setBool('map.grid', v));
    },
    signals: _signalsOn,
    signalCount: MapSignals.collect(
      world: widget.board.latest<WorldSnapshot>(),
      voices: widget.board.latest<VoicesBoard>(),
      now: widget.now(),
    ).length,
    onSignals: (v) {
      setState(() => _signalsOn = v);
      _savePref((p) => p.setBool('map.signals', v));
    },
    onDownload: _downloadSheet,
    onPacks: () => _packsSheet(fix),
    onShowArea: (a) {
      _cam.following = false;
      final size = _size(context);
      // El zoom al que cabe la zona entera.
      final (x0, y0) = Geo.toMercator(GeoPoint(a.north, a.west));
      final (x1, y1) = Geo.toMercator(GeoPoint(a.south, a.east));
      final z = log(min(size.width / ((x1 - x0) * 256), size.height / ((y1 - y0) * 256))) / ln2;
      _cam.set((x0 + x1) / 2, (y0 + y1) / 2, z.clamp(6.0, 16.0));
    },
  );

  void _downloadSheet() {
    final (w, s, e, n) = _visibleBox();
    showDownloadSheet(
      context,
      areas: _areas,
      west: w,
      south: s,
      east: e,
      north: n,
      suggestedName: 'Zona ${_areas.areas.length + 1}',
    );
  }

  /// Sin mapa guardado aquí: se ofrece descargarlo.
  bool get _offerDownload {
    if (_cam.zoom < 10 || _areas.job != null) return false;
    final c = Geo.fromMercator(_cam.x, _cam.y);
    return !_areas.areas.any((a) => a.contains(c.lat, c.lon));
  }

  String get _attribution => [
    if (_base == MapBase.topo) 'MTN © IGN',
    if (_base == MapBase.satellite) 'PNOA © IGN',
    '© OpenStreetMap',
    'Natural Earth',
    if (widget.packs.packs.isNotEmpty) 'Copernicus',
  ].join(' · ');

  void _packsChanged() => setState(() {});

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Con la pantalla apagada o la app en segundo plano la brújula no sirve.
    _compass(state == AppLifecycleState.resumed);
  }

  /// Pide o suelta la brújula, sin pedirla dos veces.
  void _compass(bool on) {
    if (on == _wantsCompass) return;
    _wantsCompass = on;
    widget.bus.publish(CompassWanted(source: 'ui', at: widget.now(), on: on));
  }

  @override
  void dispose() {
    _compass(false);
    widget.packs.removeListener(_packsChanged);
    _areas.removeListener(_packsChanged);
    _raster?.dispose();
    _osm.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _cam.dispose();
    super.dispose();
  }

  void _followFix(LocationFix? fix) {
    if (fix == null || fix.point == _lastCentered) return;
    if (!_centeredOnce || _cam.following) {
      _lastCentered = fix.point;
      final first = !_centeredOnce;
      _centeredOnce = true;
      _cam.following = true;
      // Fuera del frame de construcción: mover la cámara repinta el mapa.
      WidgetsBinding.instance.addPostFrameCallback((_) => _cam.moveTo(fix.point, zoom: first ? 14 : null));
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.board;
    final fix = b.latest<LocationFix>();
    final track = b.latest<TrackChanged>();
    final waypoints = b.latest<WaypointsChanged>()?.waypoints ?? const <Waypoint>[];
    // La brújula publica al menos cada segundo: una lectura vieja ya no vale.
    final heading = freshHeading(b, widget.now());
    final target = navTarget(b);
    final terrain = _terrain;
    final signals = _signalsNow();
    // Mi gente: la última posición de cada uno en las últimas 24 h.
    final people = PeopleSheet.latestPositions(
      b.recent<PeerPosition>().where((p) => widget.now().difference(p.at) < const Duration(hours: 24)),
    ).values.toList();
    _followFix(fix);

    return FutureBuilder<WorldMap>(
      future: _map,
      builder: (context, snap) {
        final map = snap.data;
        if (map == null) {
          return Center(
            child: snap.hasError
                ? Text('No se pudo abrir el mapa: ${snap.error}', style: Txt.bodySoft)
                : CircularProgressIndicator(color: Ui.ink),
          );
        }
        return Stack(
          children: [
            Positioned.fill(
              child: WorldMapView(
                map: map,
                controller: _cam,
                packs: widget.packs.maps,
                track: track?.points ?? const [],
                onLongPress: (p) => _markSheet(fix, at: p),
                raster: _raster,
                osm: _osm,
                grid: _grid,
              ),
            ),
            Positioned.fill(
              child: LayoutBuilder(
                builder: (context, box) => ListenableBuilder(
                  listenable: _cam,
                  builder: (context, _) => Stack(
                    clipBehavior: Clip.none,
                    children: [
                      if (fix != null && target != null)
                        GuideLine(
                          from: _cam.geoToScreen(fix.point, box.biggest),
                          to: _cam.geoToScreen(target.point, box.biggest),
                        ),
                      for (final s in _onScreen(signals, box.biggest))
                        _SignalMarker(s: s, at: _cam.geoToScreen(s.point, box.biggest), onTap: () => _signalSheet(s, fix)),
                      if (fix != null) _MeMarker(fix: fix, heading: heading, cam: _cam, size: box.biggest),
                      for (final w in waypoints)
                        _WaypointMarker(
                          w: w,
                          at: _cam.geoToScreen(w.point, box.biggest),
                          onTap: () => _waypointSheet(w, fix),
                        ),
                      for (final p in people)
                        _PeerMarker(
                          p: p,
                          at: _cam.geoToScreen(p.point, box.biggest),
                          onTap: () => _peerSheet(p, fix),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: GestureDetector(
                    onTap: () => GuideScreen.open(context, widget.board, widget.bus, widget.now, terrain: _terrain),
                    child: _InfoCard(
                      fix: fix,
                      heading: heading,
                      target: target,
                      profile: fix == null || target == null ? null : terrain.profile(fix.point, target.point),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 16,
              bottom: Ui.navClearance + 4,
              child: Column(
                children: [
                  CompassButton(
                    heading: heading,
                    onTap: () => GuideScreen.open(context, widget.board, widget.bus, widget.now, terrain: _terrain),
                  ),
                  const SizedBox(height: 8),
                  _MapButton(icon: Icons.layers_outlined, tooltip: 'Capas', onTap: () => _layersSheet(fix)),
                  const SizedBox(height: 8),
                  _MapButton(
                    icon: Icons.format_list_bulleted_rounded,
                    tooltip: 'Mis puntos',
                    onTap: () => showPointsSheet(
                      context,
                      waypoints: waypoints,
                      fix: fix,
                      targetId: target?.id,
                      onGo: _goTo,
                      onShow: (w) => _waypointSheet(w, fix),
                      onCoords: (p) {
                        _cam.following = false;
                        _cam.moveTo(p, zoom: max(_cam.zoom, 14));
                        _markSheet(fix, at: p);
                      },
                      onExport: _export,
                      onImport: _import,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _MapButton(
                    icon: Icons.add_rounded,
                    tooltip: 'Acercar',
                    onTap: () => _cam.zoomAround(_center(context), _size(context), _cam.zoom + 1),
                  ),
                  const SizedBox(height: 8),
                  _MapButton(
                    icon: Icons.remove_rounded,
                    tooltip: 'Alejar',
                    onTap: () => _cam.zoomAround(_center(context), _size(context), _cam.zoom - 1),
                  ),
                  const SizedBox(height: 16),
                  _MapButton(
                    icon: Icons.my_location_rounded,
                    tooltip: 'Centrar en mí',
                    onTap: fix == null
                        ? null
                        : () {
                            _cam.following = true;
                            _cam.moveTo(fix.point, zoom: _cam.zoom < 12 ? 15 : null);
                          },
                  ),
                  const SizedBox(height: 8),
                  _MapButton(
                    icon: Icons.add_location_alt_rounded,
                    tooltip: 'Marcar punto',
                    dark: true,
                    onTap: () => _markSheet(fix),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 16,
              bottom: Ui.navClearance + 4,
              child: ListenableBuilder(
                listenable: _cam,
                builder: (context, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_offerDownload) ...[
                      SoftChip(
                        icon: Icons.download_for_offline_outlined,
                        label: 'Descargar esta zona',
                        onTap: _downloadSheet,
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (track != null && track.points.length > 1)
                      SoftChip(
                        icon: Icons.route_rounded,
                        iconColor: MapColors.track,
                        label: 'Camino ${fmtDistance(track.lengthM)}',
                        onTap: _trackSheet,
                      ),
                    const SizedBox(height: 8),
                    _ScaleBar(cam: _cam),
                    const SizedBox(height: 2),
                    Text(
                      'Mapa: $_attribution',
                      style: Txt.caption.copyWith(fontSize: 9, letterSpacing: 0),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Size _size(BuildContext context) => (context.findRenderObject() as RenderBox?)?.size ?? MediaQuery.sizeOf(context);
  Offset _center(BuildContext context) => _size(context).center(Offset.zero);

  void _packsSheet(LocationFix? fix) => showPacksSheet(
    context,
    library: widget.packs,
    here: fix?.point,
    onShow: (info) {
      _cam.following = false;
      // Si estás dentro de la zona, a tu posición; si no, al centro de la zona.
      _cam.moveTo(fix != null && info.covers(fix.point) ? fix.point : info.center, zoom: 13);
    },
    pick: widget.pick ?? pickPackFile,
    download: widget.download ?? downloadPack,
  );

  void _say(String text) =>
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));

  /// Puntos y camino a GPX o KML, para abrirlos en OsmAnd, Organic Maps, ATAK…
  Future<void> _export(String format) async {
    final b = widget.board;
    final points = b.latest<WaypointsChanged>()?.waypoints ?? const <Waypoint>[];
    final track = b.latest<TrackChanged>()?.points ?? const <GeoPoint>[];
    final text = format == 'kml'
        ? GeoFiles.kml(points, track: track)
        : GeoFiles.gpx(points, track: track, now: widget.now());
    final t = widget.now();
    final name =
        'centinela_${t.year}${t.month.toString().padLeft(2, '0')}${t.day.toString().padLeft(2, '0')}.$format';
    final mime = format == 'kml' ? 'application/vnd.google-earth.kml+xml' : 'application/gpx+xml';
    try {
      final saved = await (widget.savePoints ?? saveWithDialog)(name, Uint8List.fromList(utf8.encode(text)), mime);
      if (saved && mounted) _say('Guardado $name: ${points.length} puntos${track.length > 1 ? ' y el camino' : ''}.');
    } on Object {
      if (mounted) _say('No se pudo guardar el archivo.');
    }
  }

  /// Puntos de un GPX, KML, KMZ o GeoJSON de otra app (o de otro Centinela).
  Future<void> _import() async {
    final Uint8List? bytes;
    try {
      bytes = await (widget.pickPoints ?? pickPointsFile)();
    } on Object {
      if (mounted) _say('No se pudo abrir el archivo.');
      return;
    }
    if (bytes == null) return;
    var data = bytes;
    // KMZ = un KML dentro de un zip.
    if (bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
      try {
        final kml = ZipDecoder().decodeBytes(bytes).files.where((f) => f.name.toLowerCase().endsWith('.kml')).first;
        data = kml.content;
      } on Object {
        if (mounted) _say('El KMZ no trae ningún KML dentro.');
        return;
      }
    }
    final List<({String name, GeoPoint point, WaypointKind kind})> found;
    try {
      found = GeoFiles.readPoints(utf8.decode(data, allowMalformed: true));
    } on FormatException catch (e) {
      if (mounted) _say(e.message);
      return;
    }
    const most = 500;
    for (final p in found.take(most)) {
      widget.bus.publish(MarkWaypoint(source: 'ui', at: widget.now(), kind: p.kind, name: p.name, point: p.point));
    }
    if (!mounted) return;
    _say(
      found.isEmpty
          ? 'El archivo no tiene puntos (las rutas y caminos no se importan).'
          : 'Importados ${min(found.length, most)} puntos${found.length > most ? ' (de ${found.length})' : ''}.',
    );
  }

  /// Las alturas de los paquetes instalados (vacío si no traen).
  Terrain get _terrain => Terrain([for (final m in widget.packs.maps) ?m.terrain]);

  /// Guía hacia [w] (el mapa, la tarjeta de arriba y la pantalla de brújula).
  /// Las señales que caen en pantalla, como mucho 80 (lo más grave primero).
  Iterable<MapSignal> _onScreen(List<MapSignal> all, Size size) sync* {
    var n = 0;
    for (final s in all) {
      final o = _cam.geoToScreen(s.point, size);
      if (o.dx < -20 || o.dy < -20 || o.dx > size.width + 20 || o.dy > size.height + 20) continue;
      yield s;
      if (++n >= 80) return;
    }
  }

  /// Antes y después por satélite (Sentinel-2) en este punto. Con [event], desde
  /// ese día; sin él, lo último frente a unos meses antes.
  void _changeHere(String name, GeoPoint p, {DateTime? event}) =>
      SatelliteSheet.show(context, name: name, lat: p.lat, lon: p.lon, event: event ?? widget.now(), now: widget.now());

  void _signalSheet(MapSignal s, LocationFix? fix) {
    final tone = toneOf(s.level);
    final d = fix == null ? null : Geo.distanceM(fix.point, s.point);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconSquare(icon: hazardIcon(s.hazard), color: tone.bg, iconColor: tone.fg, size: 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.title, style: Txt.title, maxLines: 3, overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 2),
                        Text(
                          '${s.source} · ${fmtAgo(s.at, widget.now())} · nivel ${levelName(s.level).toLowerCase()}',
                          style: Txt.bodySoft.copyWith(fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (s.written case final w?) ...[
                const SizedBox(height: 12),
                Text(
                  'Sitio sacado del texto («$w»), no de la fuente. Sin comprobar: puede ser un error o un engaño.',
                  style: Txt.bodySoft.copyWith(fontSize: 12.5, color: Tone.amber.fg),
                ),
              ],
              if (s.detail.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(s.detail, style: Txt.body, maxLines: 5, overflow: TextOverflow.ellipsis),
              ],
              const SizedBox(height: 12),
              Text(
                d == null
                    ? 'Sin posición GPS todavía.'
                    : '${fmtDistance(d)} en línea recta, rumbo ${Geo.compass(Geo.bearingDeg(fix!.point, s.point))}.',
                style: Txt.body,
              ),
              const SizedBox(height: 10),
              CoordsBlock(point: s.point),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _changeHere(s.title, s.point, event: s.at);
                    },
                    icon: const Icon(Icons.satellite_alt_rounded, size: 18),
                    label: const Text('¿Ha cambiado aquí?'),
                    style: FilledButton.styleFrom(backgroundColor: Ui.ink),
                  ),
                  OutlinedButton(
                    onPressed: () {
                      widget.bus.publish(
                        MarkWaypoint(
                          source: 'ui',
                          at: widget.now(),
                          kind: WaypointKind.danger,
                          name: s.title.length > 32 ? '${s.title.substring(0, 31)}…' : s.title,
                          point: s.point,
                        ),
                      );
                      Navigator.pop(ctx);
                    },
                    style: OutlinedButton.styleFrom(foregroundColor: Ui.ink),
                    child: const Text('Marcar'),
                  ),
                  if (s.url case final u?)
                    TextButton(
                      onPressed: () => launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication),
                      style: TextButton.styleFrom(foregroundColor: Ui.ink),
                      child: const Text('Ver la fuente'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _goTo(Waypoint w) => widget.bus.publish(NavTargetChanged(source: 'ui', at: widget.now(), waypointId: w.id));

  /// Marcar un sitio: [at] (pulsación larga o coordenadas escritas), o donde
  /// estás; sin GPS, el centro del mapa.
  void _markSheet(LocationFix? fix, {GeoPoint? at}) {
    final here = at == null && fix != null;
    final (cx, cy) = (_cam.x, _cam.y);
    final point = at ?? fix?.point ?? Geo.fromMercator(cx, cy);
    final name = TextEditingController();
    var kind = here ? WaypointKind.camp : WaypointKind.other;
    final d = fix == null || here ? null : Geo.distanceM(fix.point, point);
    final profile = fix == null || here ? null : _terrain.profile(fix.point, point);
    final altitude = _terrain.at(point);

    void mark(BuildContext ctx, {required bool go}) {
      final id = Waypoint.newId(widget.now());
      widget.bus.publish(MarkWaypoint(source: 'ui', at: widget.now(), kind: kind, name: name.text, point: point, id: id));
      if (go) widget.bus.publish(NavTargetChanged(source: 'ui', at: widget.now(), waypointId: id));
      Navigator.pop(ctx);
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(ctx).bottom),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  here
                      ? 'Marcar donde estás'
                      : at == null
                      ? 'Marcar el centro del mapa'
                      : 'Marcar este sitio',
                  style: Txt.title,
                ),
                const SizedBox(height: 4),
                Text(
                  d == null
                      ? 'Se guarda en el móvil. Funciona sin cobertura.'
                            '${altitude == null ? '' : ' Altitud: ${altitude.round()} m.'}'
                      : '${fmtDistance(d)} en línea recta al ${Geo.compass(Geo.bearingDeg(fix!.point, point))} '
                            '(${Geo.bearingDeg(fix.point, point).round()}°) · '
                            '≈ ${fmtDuration(profile?.walkMinutes ?? Geo.walkMinutes(d))} andando.',
                  style: Txt.bodySoft,
                ),
                if (profile != null) ...[
                  const SizedBox(height: 12),
                  TerrainSummary(profile: profile),
                ],
                const SizedBox(height: 12),
                CoordsBlock(point: point),
                if (!here)
                  TextButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _changeHere('Punto del mapa', point);
                    },
                    icon: const Icon(Icons.satellite_alt_rounded, size: 18),
                    label: const Text('¿Ha cambiado aquí?'),
                    style: TextButton.styleFrom(foregroundColor: Ui.ink, padding: EdgeInsets.zero),
                  ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final k in WaypointKind.values)
                      _KindChip(kind: k, selected: k == kind, onTap: () => setSheet(() => kind = k)),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  decoration: BoxDecoration(color: Ui.bg, borderRadius: BorderRadius.circular(Ui.rInner)),
                  child: TextField(
                    controller: name,
                    maxLength: 32,
                    style: Txt.body,
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: 'Nombre (opcional)',
                      hintStyle: Txt.body.copyWith(color: Ui.inkFaint),
                    ),
                  ),
                ),
                if (kind == WaypointKind.camp) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Solo hay un campamento: es tu punto de vuelta. Centinela te avisa si la batería no alcanza para volver.',
                    style: Txt.bodySoft.copyWith(fontSize: 12),
                  ),
                ],
                const SizedBox(height: 20),
                Row(
                  children: [
                    if (!here) ...[
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => mark(ctx, go: false),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Ui.ink,
                            padding: const EdgeInsets.symmetric(vertical: 16),
                          ),
                          child: const Text('Marcar'),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: FilledButton(
                        onPressed: () => mark(ctx, go: !here),
                        style: FilledButton.styleFrom(
                          backgroundColor: Ui.ink,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                        child: Text(here ? 'Marcar aquí' : 'Marcar e ir'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _peerSheet(PeerPosition p, LocationFix? fix) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                InitialsAvatar(name: p.fromName, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.fromName, style: Txt.title),
                      Text(
                        '${p.sos ? 'SOS · ' : ''}posición ${PeopleSheet.ago(p.at, widget.now())} · '
                        '±${p.accuracyM.round()} m · ${p.hops} ${p.hops == 1 ? 'salto' : 'saltos'}',
                        style: Txt.bodySoft,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              fix == null
                  ? 'Sin tu posición GPS no se puede calcular la distancia.'
                  : '${fmtDistance(Geo.distanceM(fix.point, p.point))} en línea recta, rumbo '
                        '${Geo.compass(Geo.bearingDeg(fix.point, p.point))} · unos '
                        '${Geo.walkMinutes(Geo.distanceM(fix.point, p.point))} min andando.',
              style: Txt.body,
            ),
            const SizedBox(height: 6),
            Text('${p.point}', style: Txt.bodySoft),
          ],
        ),
      ),
    );
  }

  void _waypointSheet(Waypoint w, LocationFix? fix) {
    final (icon, bg, fg, label) = WaypointLook.of(w.kind);
    final d = fix == null ? null : Geo.distanceM(fix.point, w.point);
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconSquare(icon: icon, color: bg, iconColor: fg, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(w.name, style: Txt.title),
                      Text('$label · marcado a las ${fmtClock(w.at)}', style: Txt.bodySoft),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              d == null
                  ? 'Sin posición GPS todavía.'
                  : '${fmtDistance(d)} en línea recta, rumbo ${Geo.compass(Geo.bearingDeg(fix!.point, w.point))} '
                        '(${Geo.bearingDeg(fix.point, w.point).round()}°). ≈ ${fmtDuration(Geo.walkMinutes(d))} andando.',
              style: Txt.body.copyWith(fontSize: 15),
            ),
            const SizedBox(height: 12),
            CoordsBlock(point: w.point),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _changeHere(w.name, w.point);
              },
              icon: const Icon(Icons.satellite_alt_rounded, size: 18),
              label: const Text('¿Ha cambiado aquí?'),
              style: TextButton.styleFrom(foregroundColor: Ui.ink, padding: EdgeInsets.zero),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton(
                  onPressed: () {
                    widget.bus.publish(RemoveWaypoint(source: 'ui', at: widget.now(), id: w.id));
                    Navigator.pop(ctx);
                  },
                  style: TextButton.styleFrom(foregroundColor: Tone.red.fg),
                  child: const Text('Borrar'),
                ),
                const Spacer(),
                OutlinedButton(
                  onPressed: () {
                    _cam.following = false;
                    _cam.moveTo(w.point);
                    Navigator.pop(ctx);
                  },
                  style: OutlinedButton.styleFrom(foregroundColor: Ui.ink),
                  child: const Text('Ver'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () {
                    _goTo(w);
                    Navigator.pop(ctx);
                    GuideScreen.open(context, widget.board, widget.bus, widget.now, terrain: _terrain);
                  },
                  style: FilledButton.styleFrom(backgroundColor: Ui.ink),
                  child: const Text('Ir aquí'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _trackSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Camino recorrido', style: Txt.title),
            const SizedBox(height: 8),
            Text(
              'La línea roja es por donde has pasado: síguela para volver. '
              'Se graba también con la pantalla apagada (Android, con el servicio activo).',
              style: Txt.bodySoft.copyWith(fontSize: 14),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () {
                  widget.bus.publish(ClearTrack(source: 'ui', at: widget.now()));
                  Navigator.pop(ctx);
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: Tone.red.fg,
                  side: BorderSide(color: Tone.red.bg, width: 2),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: const Text('Empezar un camino nuevo'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.fix, required this.heading, required this.target, this.profile});
  final LocationFix? fix;
  final HeadingChanged? heading;
  final Waypoint? target;

  /// Con relieve, el tiempo tiene en cuenta las cuestas.
  final Profile? profile;

  @override
  Widget build(BuildContext context) {
    final camp = target;
    final f = fix;
    final h = heading;
    final Widget body;
    if (f == null) {
      body = _row(
        IconSquare(icon: Icons.satellite_alt_rounded, color: Ui.track, iconColor: Ui.inkSoft, size: 40),
        'Buscando GPS…',
        'Al aire libre tarda menos de un minuto. No necesita cobertura.',
      );
    } else if (camp != null) {
      final d = Geo.distanceM(f.point, camp.point);
      final brg = Geo.bearingDeg(f.point, camp.point);
      // Con brújula la flecha es relativa al móvil: arriba = sigue recto.
      // Sin ella apunta con el norte arriba, como el mapa.
      final turn = h == null || h.needsCalibration ? null : Geo.turnDeg(h.deg, brg);
      final aligned = turn != null && turn.abs() <= 10;
      body = _row(
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: aligned ? Ui.lime : Ui.ink, borderRadius: BorderRadius.circular(12)),
          child: Transform.rotate(
            angle: (turn ?? brg) * pi / 180,
            child: Icon(Icons.navigation_rounded, size: 22, color: aligned ? Ui.onAccent : Ui.onInk),
          ),
        ),
        camp.kind == WaypointKind.camp ? 'Vuelta a ${camp.name}' : 'Hacia ${camp.name}',
        '${fmtDistance(d)} · ${Geo.compass(brg)} · ≈ ${fmtDuration(profile?.walkMinutes ?? Geo.walkMinutes(d))} andando'
            '${profile == null || profile!.ascentM < 20 ? '' : ' · ↑${profile!.ascentM.round()} m'}',
        hint: h == null ? null : _turnHint(h, turn),
      );
    } else {
      body = _row(
        IconSquare(icon: Icons.gps_fixed_rounded, color: Tone.blue.bg, iconColor: Tone.blue.fg, size: 40),
        f.source == 'pdr' ? 'Sin GPS: a pasos y brújula' : 'Tu posición',
        '${Coords.decimal(f.point)} · UTM ${Coords.utmText(f.point)} · ±${f.accuracyM.round()} m',
        hint: h == null
            ? _sunHint(f)
            : h.needsCalibration
            ? _calibrate
            : (Tone.neutral, Icons.explore_outlined, 'Miras al ${Geo.compass(h.deg)} (${h.deg.round()}°)'),
      );
    }
    return SurfaceCard(padding: const EdgeInsets.all(12), child: body);
  }

  static const _calibrate = (Tone.amber, Icons.screen_rotation_rounded, 'Brújula imprecisa: mueve el móvil en un 8');

  /// Sin brújula y de día: dónde está el sol, para orientarse con él.
  static (Tone, IconData, String)? _sunHint(LocationFix f) {
    final sun = SunPosition.at(f.point, f.at);
    if (sun.elevationDeg < 3) return null;
    return (
      Tone.amber,
      Icons.wb_sunny_outlined,
      'Sin brújula: el sol está al ${Geo.compass(sun.azimuthDeg)} (${sun.azimuthDeg.round()}°)',
    );
  }

  /// Qué hacer para encarar el campamento.
  static (Tone, IconData, String) _turnHint(HeadingChanged h, double? turn) {
    if (h.needsCalibration || turn == null) return _calibrate;
    final t = turn.round();
    if (t.abs() <= 10) return (Tone.green, Icons.straight_rounded, 'De frente: sigue recto');
    if (t.abs() >= 160) return (Tone.amber, Icons.u_turn_left_rounded, 'Date la vuelta');
    return t > 0
        ? (Tone.neutral, Icons.turn_right_rounded, 'Gira $t° a la derecha')
        : (Tone.neutral, Icons.turn_left_rounded, 'Gira ${-t}° a la izquierda');
  }

  Widget _row(Widget lead, String title, String sub, {(Tone, IconData, String)? hint}) => Row(
    children: [
      lead,
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Txt.label.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(sub, style: Txt.bodySoft, maxLines: 2, overflow: TextOverflow.ellipsis),
            if (hint != null) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.fromLTRB(6, 3, 8, 3),
                decoration: BoxDecoration(color: hint.$1.bg, borderRadius: BorderRadius.circular(8)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(hint.$2, size: 14, color: hint.$1.fg),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        hint.$3,
                        style: Txt.label.copyWith(fontSize: 12, color: hint.$1.fg, fontWeight: FontWeight.w600),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    ],
  );
}

class _MeMarker extends StatelessWidget {
  const _MeMarker({required this.fix, required this.heading, required this.cam, required this.size});
  final LocationFix fix;
  final HeadingChanged? heading;
  final MapController cam;
  final Size size;

  static const _beam = 56.0;

  @override
  Widget build(BuildContext context) {
    final at = cam.geoToScreen(fix.point, size);
    final halo = (fix.accuracyM / cam.metersFor(1)).clamp(10.0, 400.0);
    final r = max(halo, _beam);
    final h = heading;
    return Positioned(
      left: at.dx - r,
      top: at.dy - r,
      width: r * 2,
      height: r * 2,
      child: IgnorePointer(
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: halo * 2,
              height: halo * 2,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: MapColors.me.withValues(alpha: 0.14),
                border: Border.all(color: MapColors.me.withValues(alpha: 0.3)),
              ),
            ),
            // Haz hacia donde miras (el mapa tiene el norte arriba).
            if (h != null)
              Transform.rotate(
                angle: h.deg * pi / 180,
                child: CustomPaint(
                  size: const Size.square(_beam * 2),
                  painter: _BeamPainter(wide: h.needsCalibration),
                ),
              ),
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: MapColors.me,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 3),
                boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 6)],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Abanico que sale del punto hacia arriba; más ancho si la brújula duda.
class _BeamPainter extends CustomPainter {
  const _BeamPainter({required this.wide});
  final bool wide;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final half = (wide ? 50 : 28) * pi / 180;
    final rect = Rect.fromCircle(center: c, radius: r);
    final paint = Paint()
      ..shader = RadialGradient(colors: [MapColors.me.withValues(alpha: 0.55), MapColors.me.withValues(alpha: 0)])
          .createShader(rect);
    canvas.drawPath(
      Path()
        ..moveTo(c.dx, c.dy)
        ..arcTo(rect, -pi / 2 - half, half * 2, false)
        ..close(),
      paint,
    );
  }

  @override
  bool shouldRepaint(_BeamPainter old) => old.wide != wide;
}

/// Un miembro del grupo en el mapa (rojo si es un SOS).
class _PeerMarker extends StatelessWidget {
  const _PeerMarker({required this.p, required this.at, required this.onTap});
  final PeerPosition p;
  final Offset at;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = p.sos ? Tone.red.fg : Tone.violet.fg;
    return Positioned(
      left: at.dx - 18,
      top: at.dy - 18,
      child: GestureDetector(
        onTap: onTap,
        child: Tooltip(
          message: p.fromName,
          child: Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2.5),
              boxShadow: Ui.shadow,
            ),
            child: p.sos
                ? const Icon(Icons.sos_rounded, size: 18, color: Colors.white)
                : Text(
                    p.fromName.characters.first.toUpperCase(),
                    style: Txt.label.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Un aviso del vigía: círculo del color de su gravedad. Si el sitio sale del
/// texto (sin comprobar), hueco: borde de color sobre blanco.
class _SignalMarker extends StatelessWidget {
  const _SignalMarker({required this.s, required this.at, required this.onTap});
  final MapSignal s;
  final Offset at;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = toneOf(s.level);
    const size = 26.0;
    return Positioned(
      left: at.dx - size / 2,
      top: at.dy - size / 2,
      child: GestureDetector(
        onTap: onTap,
        child: Tooltip(
          message: s.title,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: s.fromText ? Colors.white : tone.fg,
              shape: BoxShape.circle,
              border: Border.all(color: s.fromText ? tone.fg : Colors.white, width: 2.2),
              boxShadow: Ui.shadow,
            ),
            child: Icon(hazardIcon(s.hazard), size: 14, color: s.fromText ? tone.fg : Colors.white),
          ),
        ),
      ),
    );
  }
}

class _WaypointMarker extends StatelessWidget {
  const _WaypointMarker({required this.w, required this.at, required this.onTap});
  final Waypoint w;
  final Offset at;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (icon, bg, fg, _) = WaypointLook.of(w.kind);
    return Positioned(
      left: at.dx - 18,
      top: at.dy - 40,
      child: GestureDetector(
        onTap: onTap,
        child: Tooltip(
          message: w.name,
          child: Column(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white, width: 2.5),
                  boxShadow: Ui.shadow,
                ),
                child: Icon(icon, size: 19, color: fg),
              ),
              Container(width: 2.5, height: 6, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}

class _KindChip extends StatelessWidget {
  const _KindChip({required this.kind, required this.selected, required this.onTap});
  final WaypointKind kind;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (icon, bg, fg, label) = WaypointLook.of(kind);
    return Material(
      color: selected ? Ui.ink : Ui.bg,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconSquare(icon: icon, color: bg, iconColor: fg, size: 26),
              const SizedBox(width: 8),
              Text(label, style: Txt.label.copyWith(color: selected ? Ui.onInk : Ui.ink)),
            ],
          ),
        ),
      ),
    );
  }
}

class _MapButton extends StatelessWidget {
  const _MapButton({required this.icon, required this.tooltip, required this.onTap, this.dark = false});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      style: IconButton.styleFrom(
        backgroundColor: dark ? Ui.ink : Ui.card,
        foregroundColor: dark ? Ui.onInk : Ui.ink,
        disabledBackgroundColor: Ui.card.withValues(alpha: 0.7),
        fixedSize: const Size.square(48),
        elevation: 3,
        shadowColor: const Color(0x33000000),
      ),
      icon: Icon(icon, size: 22),
    );
  }
}

/// Barra de escala con una longitud redonda (1, 2 o 5 × 10ⁿ).
class _ScaleBar extends StatelessWidget {
  const _ScaleBar({required this.cam});
  final MapController cam;

  @override
  Widget build(BuildContext context) {
    final maxM = cam.metersFor(90);
    final pow10 = [for (var p = 1.0; p < 1e8; p *= 10) p];
    var meters = 1.0;
    for (final p in pow10) {
      for (final m in [1, 2, 5]) {
        if (p * m <= maxM) meters = p * m;
      }
    }
    final px = meters / cam.metersFor(1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(fmtDistance(meters), style: Txt.caption.copyWith(color: Ui.inkSoft, letterSpacing: 0)),
        const SizedBox(height: 2),
        Container(
          width: px,
          height: 6,
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: Ui.inkSoft, width: 1.5),
              right: BorderSide(color: Ui.inkSoft, width: 1.5),
              bottom: BorderSide(color: Ui.inkSoft, width: 1.5),
            ),
          ),
        ),
      ],
    );
  }
}
