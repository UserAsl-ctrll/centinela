import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/imagery.dart';
import '../../modules/watch/net.dart';
import '../keys/keys_screen.dart';
import '../map/tile_map.dart';
import '../ui/tokens.dart';
import 'satellite_sheet.dart';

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
              base: EoxCloudless.current,
              lat: widget.lat,
              lon: widget.lon,
              zoom: widget.zoom,
              maxZoom: 15,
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
                mpp >= 1000 ? '${(mpp / 1000).toStringAsFixed(1)} km/píxel' : '${mpp.round()} m/píxel'
                    '${mpp < 10 ? ' (más allá del detalle del mosaico: 10 m)' : ''}',
                style: Txt.caption.copyWith(fontSize: 10, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
