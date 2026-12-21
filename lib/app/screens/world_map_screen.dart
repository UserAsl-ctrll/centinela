import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/imagery.dart';
import '../../modules/watch/net.dart';
import '../keys/keys_screen.dart';
import '../keys/user_keys.dart';
import '../map/tile_cache.dart';
import '../map/tile_map.dart';
import '../ui/tokens.dart';
import 'satellite_sheet.dart';
import 'world_home.dart' show openSource;

/// Un lugar encontrado.
class Place {
  const Place({required this.name, required this.lat, required this.lon, this.detail = ''});
  final String name;
  final double lat;
  final double lon;
  final String detail;
}

/// Buscar lugares: primero las capitales que ya conoce la app (sin red);
/// si no está, Nominatim de OpenStreetMap (solo al pulsar buscar, una
/// petición, con su política de uso).
class PlaceSearch {
  PlaceSearch({WatchNet? net}) : net = net ?? HttpWatchNet(timeout: const Duration(seconds: 15));
  final WatchNet net;

  static const attribution = 'Búsqueda: © OpenStreetMap (Nominatim)';

  static String _fold(String s) => s
      .toLowerCase()
      .replaceAll(RegExp('[áàä]'), 'a')
      .replaceAll(RegExp('[éèë]'), 'e')
      .replaceAll(RegExp('[íìï]'), 'i')
      .replaceAll(RegExp('[óòö]'), 'o')
      .replaceAll(RegExp('[úùü]'), 'u')
      .trim();

  /// Las capitales conocidas que encajan (por ciudad o código de país).
  static List<Place> local(String q) {
    final f = _fold(q);
    if (f.isEmpty) return const [];
    return [
      for (final MapEntry(key: cc, value: (city, lat, lon)) in Capitals.all.entries)
        if (_fold(city).contains(f) || cc.toLowerCase() == f) Place(name: city, lat: lat, lon: lon, detail: cc),
    ];
  }

  static Uri uri(String q) => Uri.https('nominatim.openstreetmap.org', '/search', {
    'q': q,
    'format': 'jsonv2',
    'limit': '6',
    'accept-language': 'es',
  });

  static List<Place> parse(Object? json) => [
    if (json is List)
      for (final r in json)
        if (r is Map) ?_place(r),
  ];

  static Place? _place(Map r) {
    final lat = double.tryParse('${r['lat']}');
    final lon = double.tryParse('${r['lon']}');
    if (lat == null || lon == null) return null;
    final display = '${r['display_name'] ?? ''}';
    final name = '${r['name'] ?? ''}';
    return Place(name: name.isEmpty ? display.split(',').first : name, lat: lat, lon: lon, detail: display);
  }

  Future<List<Place>> search(String q) async {
    final near = local(q);
    if (near.isNotEmpty) return near;
    try {
      return parse(await net.json(uri(q)));
    } on WatchNetError {
      return const [];
    }
  }
}

/// «Ver el mundo»: el planeta entero en el mosaico sin nubes de Sentinel-2
/// (10 m), con lo que vigila Centinela encima. Pulsación larga en cualquier
/// sitio: qué ha cambiado allí.
class WorldMapScreen extends StatefulWidget {
  const WorldMapScreen({
    super.key,
    this.lat = 50.85,
    this.lon = 4.35,
    this.zoom = 4,
    required this.now,
    this.markers = const [],
    this.here,
    this.search,
    this.keys,
    this.cache,
  });
  final double lat;
  final double lon;
  final double zoom;
  final DateTime now;

  /// Lo que se pinta encima (sucesos, países del tablero, incidentes).
  final List<MapMarker> markers;

  /// Dónde estás (si el GPS lo sabe).
  final (double, double)? here;
  final PlaceSearch? search;

  /// Claves del usuario (para las capas de más detalle).
  final UserKeys? keys;
  final TileCache? cache;

  static Future<void> open(
    BuildContext context, {
    double lat = 50.85,
    double lon = 4.35,
    double zoom = 4,
    required DateTime now,
    List<MapMarker> markers = const [],
    (double, double)? here,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => WorldMapScreen(lat: lat, lon: lon, zoom: zoom, now: now, markers: markers, here: here),
    ),
  );

  @override
  State<WorldMapScreen> createState() => _WorldMapScreenState();
}

class _WorldMapScreenState extends State<WorldMapScreen> {
  final _map = TileMapController();
  final _q = TextEditingController();
  late final PlaceSearch _search = widget.search ?? PlaceSearch();
  List<Place> _results = const [];
  bool _searching = false;
  late double _lat = widget.lat;
  late double _lon = widget.lon;
  late double _zoom = widget.zoom;
  late final UserKeys _keys = widget.keys ?? UserKeys();
  late final TileCache _cache = widget.cache ?? TileCache.shared;

  static const _prefBase = 'map.base';
  Basemap _basemap = Basemaps.all.first;
  TileSource _base = EoxCloudless.current;

  @override
  void initState() {
    super.initState();
    _cache.changed.addListener(_onHealth);
    unawaited(_restoreBase());
  }

  void _onHealth() {
    if (mounted) setState(() {});
  }

  Future<void> _restoreBase() async {
    String? id;
    try {
      id = (await SharedPreferences.getInstance()).getString(_prefBase);
    } catch (_) {}
    if (id != null && id != Basemaps.eox) await _useBase(Basemaps.byId(id), save: false);
  }

  /// Cambia la capa base; si le falta la clave, lo dice y se queda en EOX.
  Future<bool> _useBase(Basemap b, {bool save = true}) async {
    final key = b.keyId == null ? null : await _keys.get(b.keyId!);
    final src = b.source(key);
    if (!mounted) return false;
    if (src == null) return false;
    setState(() {
      _basemap = b;
      _base = src;
    });
    if (save) unawaited(_saveBase(b.id));
    return true;
  }

  static Future<void> _saveBase(String id) async {
    try {
      await (await SharedPreferences.getInstance()).setString(_prefBase, id);
    } catch (_) {}
  }

  Future<void> _layers() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Ui.bg,
    builder: (ctx) => _LayersSheet(
      current: _basemap.id,
      keys: _keys,
      cache: _cache,
      onPick: (b) async {
        final ok = await _useBase(b);
        if (!ctx.mounted) return;
        if (ok) {
          Navigator.of(ctx).pop();
        } else {
          Navigator.of(ctx).pop();
          if (!mounted) return;
          await KeysScreen.open(context);
          if (mounted) await _useBase(b);
        }
      },
    ),
  );

  Future<void> _find(String q) async {
    if (q.trim().isEmpty) return;
    setState(() => _searching = true);
    final r = await _search.search(q.trim());
    if (!mounted) return;
    setState(() {
      _searching = false;
      _results = r;
    });
    if (r.length == 1) _go(r.first);
  }

  void _go(Place p) {
    _map.moveTo(p.lat, p.lon, zoom: 11);
    setState(() => _results = const []);
    FocusScope.of(context).unfocus();
  }

  void _inspect(double lat, double lon, {String name = 'Este punto'}) => unawaited(
    SatelliteSheet.show(context, name: name, lat: lat, lon: lon, event: widget.now, now: widget.now),
  );

  @override
  void dispose() {
    _cache.changed.removeListener(_onHealth);
    _map.dispose();
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mpp = WebMercator.metersPerPixel(_lat, _zoom);
    return Scaffold(
      backgroundColor: Ui.bg,
      appBar: AppBar(
        title: const Text('Ver el mundo'),
        backgroundColor: Ui.bg,
        actions: [
          IconButton(
            tooltip: 'Capas del mapa',
            icon: const Icon(Icons.layers_rounded),
            onPressed: _layers,
          ),
          IconButton(
            tooltip: 'Fuentes y claves',
            icon: const Icon(Icons.key_rounded),
            onPressed: () => KeysScreen.open(context),
          ),
        ],
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: TileMap(
              key: const Key('world-map'),
              base: _base,
              cache: _cache,
              lat: widget.lat,
              lon: widget.lon,
              zoom: widget.zoom,
              maxZoom: _base.maxZoom + 1.0,
              controller: _map,
              markers: widget.markers,
              pin: widget.here,
              onLongPress: (lat, lon) => _inspect(lat, lon),
              onMoved: (lat, lon, z) => setState(() {
                _lat = lat;
                _lon = lon;
                _zoom = z;
              }),
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            top: 8,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Material(
                  color: Ui.card,
                  borderRadius: BorderRadius.circular(14),
                  child: TextField(
                    key: const Key('map-search'),
                    controller: _q,
                    textInputAction: TextInputAction.search,
                    onSubmitted: _find,
                    style: Txt.body,
                    decoration: InputDecoration(
                      hintText: 'Buscar un lugar (ciudad, país, dirección)…',
                      border: InputBorder.none,
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _searching
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                            )
                          : null,
                    ),
                  ),
                ),
                if (_results.isNotEmpty)
                  Material(
                    color: Ui.card,
                    borderRadius: BorderRadius.circular(14),
                    child: Column(
                      children: [
                        for (final p in _results.take(6))
                          ListTile(
                            dense: true,
                            title: Text(p.name, style: Txt.body),
                            subtitle: p.detail.isEmpty
                                ? null
                                : Text(p.detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.caption),
                            onTap: () => _go(p),
                          ),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(PlaceSearch.attribution, style: Txt.caption.copyWith(fontSize: 9)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (_cache.issue(_base) case final issue?)
            Positioned(
              left: 12,
              right: 12,
              top: 70,
              child: Material(
                color: Ui.card,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                  child: Row(
                    children: [
                      Icon(Icons.warning_amber_rounded, color: Tone.amber.fg, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          issue == ImageryIssue.badKey
                              ? '${_basemap.label} rechaza la clave: revísala en «Fuentes y claves».'
                              : '${_basemap.label}: ${issue.message}',
                          style: Txt.body.copyWith(fontSize: 12),
                        ),
                      ),
                      TextButton(
                        onPressed: () => _useBase(Basemaps.all.first),
                        child: const Text('Volver a EOX'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Positioned(
            right: 12,
            bottom: 36,
            child: Column(
              children: [
                if (widget.here case (final la, final lo))
                  FloatingActionButton.small(
                    heroTag: 'here',
                    tooltip: 'Mi ubicación',
                    onPressed: () => _map.moveTo(la, lo, zoom: 13),
                    child: const Icon(Icons.my_location_rounded),
                  ),
                const SizedBox(height: 8),
                FloatingActionButton.small(
                  heroTag: 'inspect',
                  tooltip: 'Qué ha cambiado aquí',
                  onPressed: () => _inspect(_lat, _lon, name: 'El centro del mapa'),
                  child: const Icon(Icons.satellite_alt_rounded),
                ),
              ],
            ),
          ),
          Positioned(
            left: 12,
            bottom: 36,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
              child: Text(
                mpp >= 1000
                    ? '${(mpp / 1000).toStringAsFixed(1)} km/píxel'
                    : '${mpp < 10 ? mpp.toStringAsFixed(1) : mpp.round()} m/píxel'
                          '${mpp < 10 && _basemap.id == Basemaps.eox ? ' (más allá del detalle del mosaico: 10 m)' : ''}',
                style: Txt.caption.copyWith(fontSize: 10, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Elegir la capa base: EOX sin clave o una de más detalle con tu clave,
/// con sus condiciones a la vista. Y la caché del mapa.
class _LayersSheet extends StatefulWidget {
  const _LayersSheet({required this.current, required this.keys, required this.cache, required this.onPick});
  final String current;
  final UserKeys keys;
  final TileCache cache;
  final Future<void> Function(Basemap b) onPick;

  @override
  State<_LayersSheet> createState() => _LayersSheetState();
}

class _LayersSheetState extends State<_LayersSheet> {
  late Future<Set<String>> _have = _loadHave();
  late Future<int> _size = widget.cache.size();

  Future<Set<String>> _loadHave() async => {
    for (final b in Basemaps.all)
      if (b.keyId case final k?)
        if ((await widget.keys.get(k))?.isNotEmpty ?? false) b.id,
  };

  String _mb(int bytes) => '${(bytes / (1 << 20)).toStringAsFixed(bytes < (10 << 20) ? 1 : 0)} MB';

  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.75,
    builder: (context, scroll) => FutureBuilder<Set<String>>(
      future: _have,
      builder: (context, snap) {
        final have = snap.data ?? const <String>{};
        return ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          children: [
            Text('Capas del mapa', style: Txt.headline.copyWith(fontSize: 20)),
            const SizedBox(height: 6),
            Text(
              'La de EOX va sin cuenta. Las demás dan más detalle con tu clave gratuita, que se guarda cifrada en el '
              'móvil y solo va a su servicio.',
              style: Txt.bodySoft.copyWith(fontSize: 12),
            ),
            for (final b in Basemaps.all) ...[
              const SizedBox(height: 12),
              Container(
                decoration: BoxDecoration(
                  color: Ui.card,
                  borderRadius: BorderRadius.circular(12),
                  border: b.id == widget.current ? Border.all(color: Tone.blue.fg, width: 2) : null,
                ),
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(b.label, style: Txt.body.copyWith(fontWeight: FontWeight.w600))),
                        if (b.id == widget.current)
                          Icon(Icons.check_circle_rounded, color: Tone.blue.fg, size: 20)
                        else if (!b.needsKey || have.contains(b.id))
                          TextButton(key: Key('base-${b.id}'), onPressed: () => widget.onPick(b), child: const Text('Usar'))
                        else
                          TextButton(
                            key: Key('base-${b.id}'),
                            onPressed: () => widget.onPick(b),
                            child: const Text('Añadir clave'),
                          ),
                      ],
                    ),
                    Text(b.detail, style: Txt.bodySoft.copyWith(fontSize: 12)),
                    const SizedBox(height: 4),
                    Text(b.terms, style: Txt.caption.copyWith(fontSize: 11)),
                    if (b.signup case final url? when !have.contains(b.id))
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          style: TextButton.styleFrom(padding: EdgeInsets.zero),
                          onPressed: () => openSource(url),
                          child: const Text('Crear la cuenta gratuita'),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 20),
            Text('CACHÉ DEL MAPA', style: Txt.caption),
            const SizedBox(height: 6),
            FutureBuilder<int>(
              future: _size,
              builder: (context, s) => Row(
                children: [
                  Expanded(
                    child: Text(
                      s.data == null
                          ? 'Calculando…'
                          : '${_mb(s.data!)} de ${_mb(widget.cache.maxBytes)}. Lo visto se puede volver a ver sin '
                                'red (el mosaico de EOX y las escenas de Sentinel); las capas con clave, solo 12 horas.',
                      style: Txt.bodySoft.copyWith(fontSize: 12),
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      await widget.cache.clear();
                      if (mounted) setState(() => _size = widget.cache.size());
                    },
                    child: const Text('Vaciar'),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );

  @override
  void didUpdateWidget(_LayersSheet old) {
    super.didUpdateWidget(old);
    if (old.current != widget.current) _have = _loadHave();
  }
}
