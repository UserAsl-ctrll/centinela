import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/atlas.dart';
import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../../core/geo.dart';
import '../../core/geo_files.dart';
import '../../modules/brain/device.dart';
import '../screens/guide_screen.dart';
import '../screens/video_screens.dart' show videoSize;
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'map_packs.dart';
import 'map_sheets.dart';
import 'map_tiles.dart';
import 'map_view.dart';
import 'street_tile.dart';

enum _Mode { look, place, area, download }

/// El mapa de la persona: foto aérea oficial, calles y sitios, con sus marcas y
/// sus zonas encima. Lo descargado se ve sin internet.
class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    required this.board,
    required this.bus,
    this.now = DateTime.now,
    this.book,
    this.images,
    this.streets,
    this.packs,
    this.start,
    this.pickFile,
    this.shareFile,
    this.freeMb,
  });
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  /// Para las pruebas y las capturas; si no, lo de la app.
  final AerialBook? book;
  final TileImages? images;
  final StreetTiles? streets;
  final MapPacks? packs;
  final (GeoPoint, double)? start;
  final Future<Uint8List?> Function()? pickFile;
  final Future<void> Function(String name, String text)? shareFile;
  final Future<int> Function()? freeMb;

  static Future<void> open(BuildContext context, {required Blackboard board, required EventBus bus, DateTime Function() now = DateTime.now}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MapScreen(board: board, bus: bus, now: now)));

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  static const _lookKey = 'mapa.vista.v1';
  static const _placeKey = 'mapa.sitio.v1';

  final _camera = MapCamera();
  late final MapPacks _packs = widget.packs ?? MapPacks.shared;
  late final TileImages _images = widget.images ?? TileImages(packs: _packs);
  late final StreetTiles _streets = widget.streets ?? StreetTiles(packs: _packs);
  AerialBook _book = const AerialBook([]);
  MapLook _look = const MapLook();
  _Mode _mode = _Mode.look;
  bool _follow = false;
  bool _placed = false;

  /// Lo abierto: [Waypoint], [MapZone] o [NearPlace].
  Object? _open;

  // Dibujar una zona.
  final _ring = <GeoPoint>[];
  double? _circleM;

  // Descargar.
  double _sideKm = 5;
  MapDetail _detail = MapDetail.max;
  MapPlan? _plan;
  Timer? _planning;
  int _freeMb = 0;

  @override
  void initState() {
    super.initState();
    if (widget.book case final b?) _book = b;
    if (widget.start case (final p, final z)) {
      _camera.moveTo(p, zoom: z);
      _placed = true;
    }
    widget.bus.publish(CompassWanted(source: 'ui', at: widget.now(), on: true));
    _camera.addListener(_moved);
    widget.board.addListener(_onBoard);
    unawaited(_load());
    unawaited(_packs.load());
  }

  @override
  void dispose() {
    widget.bus.publish(CompassWanted(source: 'ui', at: widget.now(), on: false));
    widget.board.removeListener(_onBoard);
    _planning?.cancel();
    _remember?.cancel();
    _noticeEnd?.cancel();
    if (widget.images == null) _images.dispose();
    if (widget.streets == null) _streets.dispose();
    _camera.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (widget.book == null) {
      final b = await AerialAsset.load();
      if (!mounted) return;
      setState(() => _book = b);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() => _look = MapLook.decode(prefs.getString(_lookKey)));
      final last = prefs.getString(_placeKey)?.split(',').map(double.tryParse).toList();
      if (!_placed && last != null && last.length == 3 && !last.contains(null)) {
        _placed = true;
        _camera.moveTo(GeoPoint(last[0]!, last[1]!), zoom: last[2]);
      }
    } on Object {
      // Sin preferencias: lo de fábrica.
    }
    _onBoard();
  }

  LocationFix? get _fix => widget.board.latest<LocationFix>();
  List<Waypoint> get _points => widget.board.latest<WaypointsChanged>()?.waypoints ?? const [];
  List<MapZone> get _zones => widget.board.latest<ZonesChanged>()?.zones ?? const [];

  void _onBoard() {
    if (!mounted) return;
    final f = _fix;
    if (f != null && (!_placed || (_follow && !identical(f, _seen.firstOrNull)))) {
      _camera.moveTo(f.point, zoom: _placed ? null : 16.5);
      _placed = true;
    }
    // Por la pizarra pasan noticias, batería, tiempo…: aquí solo importa esto.
    final b = widget.board;
    final now = <Object?>[
      f,
      b.latest<WaypointsChanged>(),
      b.latest<ZonesChanged>(),
      b.latest<TrackChanged>(),
      b.latest<HeadingChanged>()?.deg.round(),
    ];
    if (listEquals(now, _seen)) return;
    _seen = now;
    setState(() {});
  }

  List<Object?> _seen = const [];

  Timer? _remember;
  void _moved() {
    if (_mode == _Mode.download) _replan();
    if (widget.start != null) return;
    _remember?.cancel();
    _remember = Timer(const Duration(seconds: 1), () async {
      final c = _camera.center;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_placeKey, '${c.lat.toStringAsFixed(4)},${c.lon.toStringAsFixed(4)},${_camera.zoom.toStringAsFixed(1)}');
      } on Object {
        // Se abrirá donde estés.
      }
    });
  }

  /// Un aviso corto, arriba: abajo taparía los botones.
  ({String text, String? label, VoidCallback? action})? _notice;
  Timer? _noticeEnd;

  void _say(String s, {String? label, VoidCallback? action}) {
    _noticeEnd?.cancel();
    _noticeEnd = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _notice = null);
    });
    setState(() => _notice = (text: s, label: label, action: action));
  }

  // ─────────────────────────────────────────────────────────── Marcar ──

  Future<void> _markAt(GeoPoint p, {WaypointKind kind = WaypointKind.home, String name = ''}) async {
    final f = await MarkSheet.open(context, title: '¿Qué hay aquí?', kind: kind, name: name);
    if (f == null || !mounted) return;
    final id = Waypoint.newId(widget.now());
    widget.bus.publish(MarkWaypoint(source: 'ui', at: widget.now(), kind: f.kind, name: f.name, point: p, id: id, note: f.note));
    setState(() {
      _mode = _Mode.look;
      _open = null;
    });
    _say('«${f.name}» guardado.');
  }

  List<GeoPoint> get _draft => switch (_circleM) {
    final r? => Areas.circle(_camera.center, r),
    null => _ring,
  };

  Future<void> _saveArea() async {
    final ring = [..._draft];
    final f = await MarkSheet.open(context, title: '¿Qué es esta zona?', kind: WaypointKind.danger, area: true);
    if (f == null || !mounted) return;
    final zone = MapZone(id: Waypoint.newId(widget.now()), kind: f.kind, name: f.name, ring: ring, at: widget.now(), note: f.note);
    widget.bus.publish(SaveZone(source: 'ui', at: widget.now(), zone: zone));
    _leave();
    _say('Zona «${f.name}» guardada.');
  }

  void _leave() => setState(() {
    _mode = _Mode.look;
    _ring.clear();
    _circleM = null;
    _plan = null;
  });

  Future<void> _edit(Object what) async {
    switch (what) {
      case final Waypoint w:
        final f = await MarkSheet.open(context, title: 'Cambiar', kind: w.kind, name: w.name, note: w.note);
        if (f == null) return;
        widget.bus.publish(MarkWaypoint(source: 'ui', at: widget.now(), kind: f.kind, name: f.name, point: w.point, id: w.id, note: f.note));
      case final MapZone z:
        final f = await MarkSheet.open(context, title: 'Cambiar', kind: z.kind, name: z.name, note: z.note, area: true);
        if (f == null) return;
        widget.bus.publish(
          SaveZone(
            source: 'ui',
            at: widget.now(),
            zone: MapZone(id: z.id, kind: f.kind, name: f.name, ring: z.ring, at: z.at, note: f.note),
          ),
        );
    }
    if (mounted) setState(() => _open = null);
  }

  /// Borrar se puede deshacer: es más rápido que preguntar antes.
  void _remove(Object what) {
    final (AppEvent gone, AppEvent back, String name) = switch (what) {
      final Waypoint w => (
        RemoveWaypoint(source: 'ui', at: widget.now(), id: w.id),
        MarkWaypoint(source: 'ui', at: widget.now(), kind: w.kind, name: w.name, point: w.point, id: w.id, note: w.note),
        w.name,
      ),
      final MapZone z => (
        RemoveZone(source: 'ui', at: widget.now(), id: z.id),
        SaveZone(source: 'ui', at: widget.now(), zone: z),
        z.name,
      ),
      _ => throw ArgumentError.value(what),
    };
    widget.bus.publish(gone);
    setState(() => _open = null);
    _say('«$name» borrado.', label: 'Deshacer', action: () => widget.bus.publish(back));
  }

  /// La brújula guía a sitios guardados: uno de OpenStreetMap se guarda antes.
  Future<void> _guide(Waypoint w) async {
    widget.bus.publish(NavTargetChanged(source: 'ui', at: widget.now(), waypointId: w.id));
    await GuideScreen.open(context, board: widget.board, bus: widget.bus, now: widget.now);
    // La brújula se apaga al salir de allí; aquí también hace falta.
    if (mounted) widget.bus.publish(CompassWanted(source: 'ui', at: widget.now(), on: true));
  }

  void _goToPlace(NearPlace p) {
    final had = _points.where((w) => w.name == p.name && Geo.distanceM(w.point, p.point) < 10).firstOrNull;
    final w = had ?? Waypoint(id: Waypoint.newId(widget.now()), kind: p.kind, name: p.name, point: p.point, at: widget.now());
    if (had == null) {
      widget.bus.publish(MarkWaypoint(source: 'ui', at: widget.now(), kind: w.kind, name: w.name, point: w.point, id: w.id));
    }
    unawaited(_guide(w));
  }

  // ───────────────────────────────────────────────── Compartir y traer ──

  static Future<void> _shareAsFile(String name, String text) async {
    final f = File('${(await getTemporaryDirectory()).path}/$name');
    await f.writeAsString(text);
    await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: 'application/geo+json')]));
  }

  Future<void> _shareAll() async {
    try {
      await (widget.shareFile ?? _shareAsFile)('marcas_centinela.geojson', GeoFiles.geoJson(_points, _zones));
    } on Object {
      if (mounted) _say('No se ha podido enviar.');
    }
  }

  Future<void> _shareOne(Object what) async {
    final text = switch (what) {
      final Waypoint w => GeoFiles.geoJson([w], const []),
      final MapZone z => GeoFiles.geoJson(const [], [z]),
      _ => '',
    };
    try {
      await (widget.shareFile ?? _shareAsFile)('marca_centinela.geojson', text);
    } on Object {
      if (mounted) _say('No se ha podido enviar.');
    }
  }

  Future<void> _import() async {
    try {
      final bytes = await (widget.pickFile ?? pickPointsFile)();
      if (bytes == null) return;
      final text = utf8.decode(bytes, allowMalformed: true);
      final points = GeoFiles.readPoints(text), zones = GeoFiles.readZones(text);
      var n = 0;
      for (final p in points.take(500)) {
        if (_points.any((w) => w.name == p.name && Geo.distanceM(w.point, p.point) < 10)) continue;
        widget.bus.publish(MarkWaypoint(source: 'ui', at: widget.now(), kind: p.kind, name: p.name, point: p.point, note: p.note, id: Waypoint.newId(widget.now())));
        n++;
      }
      for (final z in zones.take(200)) {
        if (_zones.any((o) => o.name == z.name && Geo.distanceM(Areas.center(o.ring), Areas.center(z.ring)) < 10)) continue;
        widget.bus.publish(
          SaveZone(
            source: 'ui',
            at: widget.now(),
            zone: MapZone(
              id: Waypoint.newId(widget.now()),
              kind: z.kind,
              name: z.name.isEmpty ? 'Zona' : z.name,
              ring: z.ring,
              at: widget.now(),
              note: z.note,
            ),
          ),
        );
        n++;
      }
      if (!mounted) return;
      _say(n == 0 ? 'No había marcas nuevas en el archivo.' : 'Añadidas $n marcas.');
      final first = points.firstOrNull?.point ?? (zones.isEmpty ? null : Areas.center(zones.first.ring));
      if (n > 0 && first != null) _camera.moveTo(first, zoom: 15);
    } on FormatException catch (e) {
      if (mounted) _say(e.message);
    } on Object {
      if (mounted) _say('No se ha podido abrir el archivo.');
    }
  }

  // ──────────────────────────────────────────────────────── Descargar ──

  Future<void> _startDownload() async {
    final center = _camera.center;
    setState(() {
      _mode = _Mode.download;
      _open = null;
      _plan = null;
      _follow = false;
    });
    _camera.fitFrame(_sideKm * 1000, center: center);
    final free = await (widget.freeMb ?? () async => (await PlatformDeviceProbe().read()).freeMb)();
    // Sin saber qué versión de las calles se sirve hoy, no se podrían bajar.
    if (StreetTiles.source.template.isEmpty) await StreetTiles.resolve(_streets.cache);
    if (!mounted) return;
    _freeMb = free;
    _replan(now: true);
  }

  void _replan({bool now = false}) {
    _planning?.cancel();
    void go() {
      if (!mounted || _mode != _Mode.download) return;
      final streets = StreetTiles.source;
      final box = _camera.frame(_sideKm * 1000);
      setState(() => _plan = MapPlan(_book, box, _detail, streets: streets.template.isEmpty ? null : streets));
    }

    if (now) return go();
    _planning = Timer(const Duration(milliseconds: 250), go);
  }

  Future<void> _download() async {
    final plan = _plan;
    if (plan == null) return;
    final name = TextEditingController(text: _nameFor(plan.box.center));
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Ponle nombre'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(key: const Key('zona-nombre'), controller: name, maxLength: 30, autofocus: true),
            Text('Son unos ${videoSize(plan.bytes)}. Mejor con wifi. Puedes seguir usando la app; si se corta, sigue donde iba.', style: Txt.bodySoft),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Descargar')),
        ],
      ),
    );
    final title = name.text.trim();
    if (ok != true || !mounted) return;
    _leave();
    unawaited(_packs.download(plan, name: title.isEmpty ? 'Mi zona' : title).then((_) => _finished()));
  }

  void _finished() {
    if (!mounted) return;
    final j = _packs.last;
    if (j == null) return;
    _say(j.problem ?? (j.stopped ? 'Descarga parada. Puedes seguirla desde los mapas guardados.' : 'Mapa «${j.name}» guardado: ya se ve sin internet.'));
    setState(() {});
  }

  String _nameFor(GeoPoint p) {
    Waypoint? near;
    for (final w in _points) {
      if (Geo.distanceM(w.point, p) < 1500 && (near == null || w.kind == WaypointKind.home)) near = w;
    }
    return near?.name ?? 'Mi zona';
  }

  Future<void> _resume(MapPack p) async {
    if (StreetTiles.source.template.isEmpty) await StreetTiles.resolve(_streets.cache);
    if (!mounted) return;
    final s = StreetTiles.source;
    final plan = MapPlan(_book, p.box, p.detail, streets: s.template.isEmpty ? null : s);
    unawaited(_packs.download(plan, name: p.name, resume: p).then((_) => _finished()));
  }

  // ─────────────────────────────────────────────────────────── Hojas ──

  void _sheet(Widget child) =>
      showModalBottomSheet<void>(context: context, isScrollControlled: true, useSafeArea: true, builder: (_) => child);

  void _showPacks() => _sheet(
    PacksSheet(
      packs: _packs,
      onSee: (p) => _camera.fit(p.box),
      onResume: (p) => unawaited(_resume(p)),
      onNew: () => unawaited(_startDownload()),
    ),
  );

  void _showPlaces() => _sheet(
    PlacesSheet(
      points: _points,
      zones: _zones,
      from: _fix?.point ?? _camera.center,
      me: _fix?.point,
      streets: _streets,
      onShare: () => unawaited(_shareAll()),
      onImport: () => unawaited(_import()),
      onOpen: (o) {
        _follow = false;
        switch (o) {
          case final Waypoint w:
            _camera.moveTo(w.point, zoom: 17);
          case final MapZone z:
            _camera.fit(_boxOf(z.ring));
          case final NearPlace p:
            _camera.moveTo(p.point, zoom: 17);
        }
        setState(() => _open = o);
      },
    ),
  );

  static GeoBox _boxOf(List<GeoPoint> ring) {
    var b = GeoBox(ring.first.lon, ring.first.lat, ring.first.lon, ring.first.lat);
    for (final p in ring) {
      b = GeoBox(
        p.lon < b.west ? p.lon : b.west,
        p.lat < b.south ? p.lat : b.south,
        p.lon > b.east ? p.lon : b.east,
        p.lat > b.north ? p.lat : b.north,
      );
    }
    return b;
  }

  void _showLook() => _sheet(
    MapLookSheet(
      look: _look,
      onChanged: (l) {
        setState(() => _look = l);
        SharedPreferences.getInstance().then((p) => p.setString(_lookKey, l.encode())).ignore();
      },
    ),
  );

  void _locate() {
    final f = _fix;
    if (f == null) {
      _say('Aún no sé dónde estás. Enciende la ubicación y espera un momento al aire libre.');
      return;
    }
    setState(() => _follow = true);
    _camera.moveTo(f.point, zoom: _camera.zoom < 15 ? 17 : null);
  }

  void _tap(GeoPoint p, Object? what) {
    switch (_mode) {
      case _Mode.look:
        setState(() => _open = what);
      case _Mode.area when _circleM == null:
        setState(() => _ring.add(p));
      case _:
        break;
    }
  }

  // ─────────────────────────────────────────────────────────── Pintar ──

  @override
  Widget build(BuildContext context) {
    final fix = _fix;
    final heading = freshHeading(widget.board, widget.now());
    final opened = _current();
    return PopScope(
      canPop: _mode == _Mode.look && opened == null,
      onPopInvokedWithResult: (did, _) {
        if (!did) _back();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        resizeToAvoidBottomInset: false,
        body: Stack(
          children: [
            Positioned.fill(
              child: ListenableBuilder(
                // El círculo que se dibuja va con el centro del mapa.
                listenable: _camera,
                builder: (context, _) => MapView(
                  camera: _camera,
                  book: _book,
                  images: _images,
                  streets: _look.streets ? _streets : null,
                  photo: _look.photo,
                  onTap: _tap,
                  onLongPress: _mode == _Mode.look ? (p) => unawaited(_markAt(p)) : null,
                  onMoved: () => _follow = false,
                  content: MapContent(
                    points: _points,
                    zones: _zones,
                    track: widget.board.latest<TrackChanged>()?.points ?? const [],
                    draft: _mode == _Mode.area ? [..._draft] : const [],
                    selected: switch (opened) {
                      final Waypoint w => w.id,
                      final MapZone z => z.id,
                      _ => null,
                    },
                    me: fix?.point,
                    accuracyM: fix?.accuracyM ?? 0,
                    heading: heading?.deg,
                    places: _look.places,
                    frameM: _mode == _Mode.download ? _sideKm * 1000 : null,
                    packs: _mode == _Mode.download ? [for (final p in _packs.packs) p.box] : const [],
                  ),
                ),
              ),
            ),
            if (_mode == _Mode.place)
              const IgnorePointer(
                child: Center(
                  child: Icon(Icons.add_rounded, size: 46, color: Ui.lime, shadows: [Shadow(blurRadius: 6)]),
                ),
              ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Round(icon: Icons.arrow_back_rounded, tooltip: 'Volver', onTap: _back),
                        const SizedBox(width: 10),
                        Expanded(
                        child: Column(
                          children: [_top(), if (_notice case final n?) _noticeCard(n)],
                        ),
                      ),
                        const SizedBox(width: 10),
                        Column(
                          children: [
                            _Round(icon: Icons.layers_outlined, tooltip: 'Qué se ve', onTap: _showLook),
                            const SizedBox(height: 8),
                            _Round(icon: Icons.download_for_offline_outlined, tooltip: 'Mapas en el móvil', onTap: _showPacks),
                            const SizedBox(height: 8),
                            _Round(
                              icon: _follow ? Icons.my_location_rounded : Icons.location_searching_rounded,
                              tooltip: 'Dónde estoy',
                              onTap: _locate,
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        // Con la letra muy grande el panel no cabe entero: se desliza.
                        child: SingleChildScrollView(
                          reverse: true,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _Credits(camera: _camera, book: _book, images: _images, photo: _look.photo, streets: _look.streets),
                              const SizedBox(height: 8),
                              switch (_mode) {
                                _Mode.look => opened == null ? _bar() : _card(opened, fix?.point),
                                _Mode.place => _placePanel(),
                                _Mode.area => _areaPanel(),
                                _Mode.download => _downloadPanel(),
                              },
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Lo abierto, tal como está ahora (puede haber cambiado o no estar ya).
  Object? _current() => switch (_open) {
    final Waypoint w => _points.where((p) => p.id == w.id).firstOrNull,
    final MapZone z => _zones.where((o) => o.id == z.id).firstOrNull,
    final o => o,
  };

  void _back() {
    if (_mode != _Mode.look) return _leave();
    if (_open != null) return setState(() => _open = null);
    unawaited(Navigator.of(context).maybePop());
  }

  Widget _noticeCard(({String text, String? label, VoidCallback? action}) n) => Padding(
    padding: const EdgeInsets.only(top: 2, bottom: 6),
    child: Semantics(
      liveRegion: true,
      child: SurfaceCard(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(n.text, style: Txt.body),
            if (n.label case final l?)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () {
                    n.action?.call();
                    setState(() => _notice = null);
                  },
                  child: Text(l),
                ),
              ),
          ],
        ),
      ),
    ),
  );

  Widget _top() => ListenableBuilder(
    listenable: _packs,
    builder: (context, _) {
      final j = _packs.job;
      if (j == null) return const SizedBox.shrink();
      return ListenableBuilder(
        listenable: j,
        builder: (context, _) => SurfaceCard(
          padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Bajando ${j.name}', style: Txt.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 5),
                    LinearProgressIndicator(value: j.value, minHeight: 6, backgroundColor: Ui.track, color: Tone.green.fg),
                    const SizedBox(height: 4),
                    Text('${(j.value * 100).floor()} % · ${videoSize(j.bytes)}', style: Txt.bodySoft),
                  ],
                ),
              ),
              IconButton(tooltip: 'Parar la descarga', onPressed: j.stop, icon: const Icon(Icons.close_rounded, size: 20)),
            ],
          ),
        ),
      );
    },
  );

  Widget _bar() => Row(
    children: [
      Expanded(
        child: FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: () => setState(() => _mode = _Mode.place),
          icon: const Icon(Icons.add_location_alt_outlined, size: 20),
          label: const Text('Marcar'),
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            backgroundColor: Ui.card,
            foregroundColor: Ui.ink,
          ),
          onPressed: _showPlaces,
          icon: const Icon(Icons.near_me_outlined, size: 20),
          label: const Text('Sitios'),
        ),
      ),
    ],
  );

  Widget _card(Object o, GeoPoint? me) => switch (o) {
    final Waypoint w => MapInfoCard(
      kind: w.kind,
      name: w.name,
      detail: [
        if (w.name != WaypointLook.of(w.kind).$4) WaypointLook.of(w.kind).$4,
        if (me != null) whereFrom(me, w.point),
      ].join('. '),
      note: w.note,
      point: w.point,
      onClose: () => setState(() => _open = null),
      actions: [
        (icon: Icons.navigation_rounded, label: 'Llévame', onTap: () => unawaited(_guide(w))),
        (icon: Icons.edit_outlined, label: 'Cambiar', onTap: () => unawaited(_edit(w))),
        (icon: Icons.ios_share_rounded, label: 'Enviar', onTap: () => unawaited(_shareOne(w))),
        (icon: Icons.delete_outline_rounded, label: 'Borrar', onTap: () => _remove(w)),
      ],
    ),
    final MapZone z => MapInfoCard(
      kind: z.kind,
      name: z.name,
      detail: [
        'Zona de ${Areas.text(Areas.m2(z.ring))}',
        if (me != null) Areas.contains(z.ring, me) ? 'Estás dentro' : whereFrom(me, Areas.center(z.ring)),
      ].join('. '),
      note: z.note,
      onClose: () => setState(() => _open = null),
      actions: [
        (icon: Icons.edit_outlined, label: 'Cambiar', onTap: () => unawaited(_edit(z))),
        (icon: Icons.ios_share_rounded, label: 'Enviar', onTap: () => unawaited(_shareOne(z))),
        (icon: Icons.delete_outline_rounded, label: 'Borrar', onTap: () => _remove(z)),
      ],
    ),
    final NearPlace p => MapInfoCard(
      kind: p.kind,
      name: p.name,
      detail: [if (p.name != p.what) p.what, if (me != null) whereFrom(me, p.point)].join('. '),
      note: '',
      point: p.point,
      onClose: () => setState(() => _open = null),
      actions: [
        (icon: Icons.navigation_rounded, label: 'Llévame', onTap: () => _goToPlace(p)),
        (icon: Icons.bookmark_add_outlined, label: 'Guardar', onTap: () => unawaited(_markAt(p.point, kind: p.kind, name: p.name))),
      ],
    ),
    _ => const SizedBox.shrink(),
  };

  Widget _panel(List<Widget> children) => SurfaceCard(
    padding: const EdgeInsets.all(14),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: children),
  );

  Widget _toggle() => FittedBox(
    fit: BoxFit.scaleDown, // con la letra muy grande
    child: PillToggle<_Mode>(
      options: const [(_Mode.place, 'Un sitio'), (_Mode.area, 'Una zona')],
      value: _mode,
      onChanged: (m) => setState(() {
        _mode = m;
        _ring.clear();
        _circleM = null;
      }),
    ),
  );

  Widget _confirm(String label, VoidCallback? onTap) => SizedBox(
    width: double.infinity,
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      children: [
        TextButton(onPressed: _leave, child: const Text('Cancelar')),
        FilledButton(onPressed: onTap, child: Text(label)),
      ],
    ),
  );

  Widget _placePanel() => _panel([
    _toggle(),
    const SizedBox(height: 10),
    Text('Mueve el mapa hasta que la cruz quede encima.', style: Txt.body),
    if (_fix case final f?)
      TextButton(
        onPressed: () => _camera.moveTo(f.point, zoom: _camera.zoom < 16 ? 18 : null),
        child: const Text('Donde estoy'),
      ),
    _confirm('Aquí', () => unawaited(_markAt(_camera.center))),
  ]);

  Widget _areaPanel() {
    final ring = _draft;
    return _panel([
      _toggle(),
      const SizedBox(height: 10),
      Text(
        switch ((_circleM, ring.length)) {
          (final r?, _) => 'Círculo de ${fmtDistance(r)} alrededor del centro del mapa.',
          (_, 0) => 'Toca el mapa en cada esquina de la zona.',
          (_, 1 || 2) => 'Sigue: hacen falta al menos tres esquinas.',
          _ => 'Zona de ${Areas.text(Areas.m2(ring))}. Toca para añadir más esquinas.',
        },
        style: Txt.body,
      ),
      if (_circleM case final r?)
        Slider(
          min: 0,
          max: 1,
          value: _sliderOf(r),
          label: fmtDistance(r),
          onChanged: (v) => setState(() => _circleM = _radiusOf(v)),
        ),
      Wrap(
        spacing: 8,
        children: [
          if (_ring.isNotEmpty)
            ActionChip(
              avatar: const Icon(Icons.undo_rounded, size: 16),
              label: const Text('Quitar la última'),
              onPressed: () => setState(_ring.removeLast),
            ),
          ActionChip(
            avatar: Icon(_circleM == null ? Icons.circle_outlined : Icons.polyline_outlined, size: 16),
            label: Text(_circleM == null ? 'Hacer un círculo' : 'Dibujarla a mano'),
            onPressed: () => setState(() {
              _ring.clear();
              _circleM = _circleM == null ? (_camera.metersPerPx * 90).clamp(20.0, 20000.0) : null;
            }),
          ),
        ],
      ),
      _confirm('Siguiente', ring.length < 3 ? null : () => unawaited(_saveArea())),
    ]);
  }

  // De 20 m a 20 km: el deslizador va por multiplicaciones, no por sumas.
  static double _radiusOf(double v) {
    var r = 20.0;
    for (var i = 0; i < (v * 60).round(); i++) {
      r *= 1.1220184543;
    }
    return r;
  }

  static double _sliderOf(double r) {
    var v = 0;
    for (var x = 20.0; x < r && v < 60; x *= 1.1220184543) {
      v++;
    }
    return v / 60;
  }

  Widget _downloadPanel() {
    final plan = _plan;
    final free = _freeMb;
    final tight = plan != null && free > 0 && plan.bytes / (1 << 20) > free - 500;
    final aerial = plan?.aerial ?? const <AerialSource>[];
    return _panel([
      Text('Descargar lo del cuadrado', style: Txt.title.copyWith(fontSize: 17)),
      const SizedBox(height: 8),
      Wrap(
        spacing: 6,
        children: [
          for (final km in const [1.0, 2.0, 5.0, 10.0, 20.0])
            ChoiceChip(
              label: Text('${km.round()} km'),
              selected: _sideKm == km,
              showCheckmark: false,
              onSelected: (_) {
                setState(() => _sideKm = km);
                _camera.fitFrame(km * 1000);
                _replan(now: true);
              },
            ),
        ],
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        children: [
          for (final d in MapDetail.values)
            ChoiceChip(
              label: Text('Detalle ${d.label.toLowerCase()}'),
              selected: _detail == d,
              showCheckmark: false,
              onSelected: (_) {
                setState(() => _detail = d);
                _replan(now: true);
              },
            ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        plan == null
            ? 'Calculando…'
            : plan.tooBig
            ? 'Demasiado grande para una sola descarga: elige menos kilómetros o el detalle alto.'
            : [
                'Unos ${videoSize(plan.bytes)}${free > 0 ? ' de ${videoSize(free << 20)} libres' : ''}.',
                if (tight) 'No cabe en el móvil.',
                if (aerial.isEmpty)
                  'Aquí no hay foto aérea oficial abierta: se guarda la de satélite, de 10 metros por píxel, y las calles.'
                else
                  _detail.note,
              ].join(' '),
        style: Txt.body,
      ),
      _confirm('Descargar', plan == null || plan.tooBig || tight || _packs.job != null ? null : () => unawaited(_download())),
    ]);
  }
}

/// Botón redondo sobre el mapa.
class _Round extends StatelessWidget {
  const _Round({required this.icon, required this.tooltip, required this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onTap,
    style: IconButton.styleFrom(backgroundColor: Ui.card, foregroundColor: Ui.ink, minimumSize: const Size.square(46)),
    icon: Icon(icon, size: 21),
  );
}

/// De quién es la foto (lo pide su licencia), la escala, y si aquí no la hay.
class _Credits extends StatelessWidget {
  const _Credits({required this.camera, required this.book, required this.images, required this.photo, required this.streets});
  final MapCamera camera;
  final AerialBook book;
  final TileImages images;
  final bool photo;
  final bool streets;

  static const _steps = [10, 20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000, 50000, 100000, 200000, 500000];

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ListenableBuilder(
      listenable: Listenable.merge([camera, images]),
      builder: (context, _) {
        final near = photo && camera.zoom > AerialSource.minZoom;
        final here = near ? book.touching(camera.view) : const <AerialSource>[];
        final down = [
          for (final s in here)
            if (images.failing.contains(s.id)) s.place,
        ];
        final mpp = camera.metersPerPx;
        final m = _steps.lastWhere((s) => s / mpp <= 110, orElse: () => _steps.first);
        const shadow = [Shadow(blurRadius: 3), Shadow(blurRadius: 5)];
        final style = Txt.body.copyWith(fontSize: 10.5, color: Colors.white, shadows: shadow, height: 1.25);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(color: const Color(0x66000000), borderRadius: BorderRadius.circular(8)),
          child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Text(
                [
                  if (down.isNotEmpty) 'La foto de ${down.join(' y ')} no contesta ahora: se ve lo guardado o el satélite.\n',
                  if (near && here.isEmpty && camera.zoom > 14.5) 'Sin foto aérea abierta aquí: satélite, 10 m por píxel.\n',
                  [
                    for (final s in here) '© ${s.credits}, ${s.cm} cm',
                    if (photo && here.isEmpty) '© EOX, Copernicus Sentinel',
                    if (streets) '© OpenStreetMap',
                  ].join(' · '),
                ].join(),
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(m < 1000 ? '$m m' : '${m ~/ 1000} km', style: style.copyWith(fontSize: 11.5, fontWeight: FontWeight.w600)),
                Container(
                  width: m / mpp,
                  height: 4,
                  margin: const EdgeInsets.only(top: 2, bottom: 2),
                  decoration: BoxDecoration(color: Colors.white, border: Border.all(width: .8)),
                ),
              ],
            ),
          ],
          ),
        );
      },
    ),
  );
}
