/// El mapa de la persona: qué foto aérea hay en cada sitio y qué teselas hacen
/// falta para guardar una zona. Puro: se prueba solo.
library;

import 'dart:convert';
import 'dart:math';

import 'geo.dart';
import 'imagery.dart';

/// Caja en grados.
class GeoBox {
  const GeoBox(this.west, this.south, this.east, this.north);
  final double west, south, east, north;

  /// Cuadrado de [sideM] metros de lado con [center] en medio.
  factory GeoBox.around(GeoPoint center, double sideM) {
    final dLat = sideM / 2 / 111320;
    final dLon = dLat / max(0.05, cos(center.lat * pi / 180));
    return GeoBox(center.lon - dLon, center.lat - dLat, center.lon + dLon, center.lat + dLat);
  }

  GeoPoint get center => GeoPoint((south + north) / 2, (west + east) / 2);
  double get widthM => Geo.distanceM(GeoPoint(center.lat, west), GeoPoint(center.lat, east));

  bool contains(GeoPoint p) => p.lon >= west && p.lon <= east && p.lat >= south && p.lat <= north;
  bool overlaps(GeoBox o) => west <= o.east && east >= o.west && south <= o.north && north >= o.south;

  List<double> toJson() => [west, south, east, north];
  static GeoBox fromJson(Object? j) {
    final b = (j! as List).cast<num>();
    return GeoBox(b[0].toDouble(), b[1].toDouble(), b[2].toDouble(), b[3].toDouble());
  }
}

/// Una foto aérea oficial y dónde la hay.
class AerialSource {
  AerialSource({
    required this.id,
    required this.place,
    required this.cm,
    required this.px,
    required this.maxZoom,
    required this.template,
    required this.credit,
    required this.licence,
    required this.rings,
    this.backup,
  }) : box = _boxOf(rings);

  final String id;
  final String place;

  /// Centímetros de suelo por píxel de la foto original.
  final int cm;

  /// Lado de la tesela en píxeles (256 o 512).
  final int px;
  final int maxZoom;
  final String template;
  final String credit;
  final String licence;

  /// La foto de otro organismo, por si este servidor no contesta.
  final TileSource? backup;

  /// Bordes: longitud y latitud alternadas.
  final List<List<double>> rings;
  final GeoBox box;

  late final TileSource tiles = TileSource(
    id: id,
    label: place,
    template: template,
    attribution: '$credit, $licence',
    maxZoom: maxZoom,
    fallback: backup,
    cacheFor: const Duration(days: 365),
    keepStale: true,
  );

  /// De quién es la foto, contando la de reserva.
  String get credits => backup == null ? credit : '$credit o ${backup!.label}';

  /// Con menos zoom que este basta el fondo de satélite, y no se cargan los
  /// servidores oficiales con vistas de medio país.
  static const minZoom = 12;

  /// El zoom de tesela que da el [level] de detalle (el de una tesela de 256).
  int zoomFor(int level) => (px == 512 ? level - 1 : level).clamp(0, maxZoom);

  bool contains(GeoPoint p) => box.contains(p) && rings.any((r) => insideRing(r, p));

  /// Si algo de la caja cae dentro: una esquina, el centro, o un borde suyo.
  bool touches(GeoBox b) {
    if (!box.overlaps(b)) return false;
    final some = [
      b.center,
      GeoPoint(b.south, b.west),
      GeoPoint(b.south, b.east),
      GeoPoint(b.north, b.west),
      GeoPoint(b.north, b.east),
    ];
    if (some.any(contains)) return true;
    for (final r in rings) {
      for (var i = 0; i < r.length; i += 2) {
        if (b.contains(GeoPoint(r[i + 1], r[i]))) return true;
      }
    }
    return false;
  }

  static GeoBox _boxOf(List<List<double>> rings) {
    var w = 180.0, s = 90.0, e = -180.0, n = -90.0;
    for (final r in rings) {
      for (var i = 0; i < r.length; i += 2) {
        w = min(w, r[i]);
        e = max(e, r[i]);
        s = min(s, r[i + 1]);
        n = max(n, r[i + 1]);
      }
    }
    return GeoBox(w, s, e, n);
  }

  static bool insideRing(List<double> r, GeoPoint p) {
    var inside = false;
    for (var i = 0, j = r.length - 2; i < r.length; j = i, i += 2) {
      final yi = r[i + 1], yj = r[j + 1];
      if ((yi > p.lat) != (yj > p.lat) && p.lon < (r[j] - r[i]) * (p.lat - yi) / (yj - yi) + r[i]) inside = !inside;
    }
    return inside;
  }
}

class AerialBook {
  const AerialBook(this.sources);
  final List<AerialSource> sources;

  static AerialBook parse(String text) => AerialBook([
    for (final j in ((jsonDecode(text) as Map<String, dynamic>)['fuentes'] as List).cast<Map<String, dynamic>>())
      AerialSource(
        id: j['id'] as String,
        place: j['sitio'] as String,
        cm: j['cm'] as int,
        px: j['px'] as int,
        maxZoom: j['zoom'] as int,
        template: j['url'] as String,
        credit: j['credito'] as String,
        licence: j['licencia'] as String,
        rings: [
          for (final r in j['bordes'] as List) [for (final v in r as List) (v as num).toDouble()],
        ],
        backup: switch (j['reserva']) {
          final Map<String, dynamic> r => TileSource(
            id: '${j['id']}-r',
            label: r['credito'] as String,
            template: r['url'] as String,
            attribution: '${r['credito']}, ${r['licencia']}',
            maxZoom: j['zoom'] as int,
            cacheFor: const Duration(days: 365),
            keepStale: true,
          ),
          _ => null,
        },
      ),
  ]);

  AerialSource? at(GeoPoint p) => sources.where((s) => s.contains(p)).firstOrNull;
  List<AerialSource> touching(GeoBox b) => [
    for (final s in sources)
      if (s.touches(b)) s,
  ];
  AerialSource? byId(String id) => sources.where((s) => s.id == id).firstOrNull;
}

/// Calles, nombres y sitios: teselas de OpenStreetMap que sirve OpenFreeMap.
/// Sus condiciones (19-12-2026) dejan guardarlas: hasta 3.000 teselas y 50 MB
/// por descarga, cuatro a la vez y diciendo qué app es.
abstract final class Streets {
  static const id = 'calles';
  static const tileJson = 'https://tiles.openfreemap.org/planet';
  static const zoom = 14;

  /// Para los nombres de los pueblos, de más lejos.
  static const farZooms = [8, 11];
  static const maxTiles = 3000;
  static const maxBytes = 50 << 20;
  static const parallel = 4;
  static const credit = '© OpenStreetMap, OpenFreeMap';

  static TileSource source(String template) => TileSource(
    id: id,
    label: 'Calles',
    template: template,
    attribution: credit,
    cacheFor: const Duration(days: 90),
    keepStale: true,
  );

  /// La plantilla de la versión del planeta que se sirve hoy (cambia cada semana).
  static String? templateOf(String json) {
    try {
      final t = ((jsonDecode(json) as Map)['tiles'] as List).first as String;
      return Uri.parse(t).host == 'tiles.openfreemap.org' ? t : null;
    } on Object {
      return null;
    }
  }
}

/// Una tesela por bajar.
typedef TileJob = ({TileSource src, int z, int x, int y});

/// Cuánto detalle se guarda.
enum MapDetail {
  max(19, 'Máximo', 'Se distinguen coches, árboles y tejados.'),
  high(18, 'Alto', 'Se distinguen casas y caminos. Pesa la cuarta parte.');

  const MapDetail(this.level, this.label, this.note);
  final int level;
  final String label;
  final String note;
}

/// Lo que hay que bajar para tener una zona entera en el móvil.
class MapPlan {
  MapPlan._(this.box, this.detail, this.jobs, this.aerial, this.bytes);

  final GeoBox box;
  final MapDetail detail;
  final List<TileJob> jobs;
  final List<AerialSource> aerial;

  /// Lo que pesará, más o menos, con pesos medidos en el centro de Namur (el
  /// 29-12-2026): el campo pesa algo menos.
  final int bytes;

  /// Más no se baja de una vez: son servicios públicos y gratuitos.
  static const maxJobs = 40000;
  bool get tooBig => jobs.length >= maxJobs;

  factory MapPlan(AerialBook book, GeoBox box, MapDetail detail, {TileSource? streets}) {
    final jobs = <TileJob>[];
    var bytes = 0;
    void add(TileSource src, int z, int each, [bool Function(GeoBox)? keep]) {
      final (x0, y0) = WebMercator.tile(box.north, box.west, z);
      final (x1, y1) = WebMercator.tile(box.south, box.east, z);
      for (var y = y0; y <= y1; y++) {
        for (var x = x0; x <= x1; x++) {
          if (jobs.length >= maxJobs) return;
          if (keep != null && !keep(tileBox(z, x, y))) continue;
          jobs.add((src: src, z: z, x: x, y: y));
          bytes += each;
        }
      }
    }

    // Primero lo que da idea de todo: si se corta, ya sirve.
    for (final z in const [6, 9, 11, 12, 13, 14]) {
      add(EoxCloudless.open, z, 12000);
    }
    if (streets != null) {
      for (final z in [...Streets.farZooms, Streets.zoom]) {
        add(streets, z, 90000);
      }
    }
    final aerial = book.touching(box);
    for (var level = AerialSource.minZoom + 1; level <= detail.level; level++) {
      for (final s in aerial) {
        final z = s.zoomFor(level);
        if (level > AerialSource.minZoom + 1 && z == s.zoomFor(level - 1)) continue; // ya no hay más detalle
        // Una fuente que cubre toda la caja no necesita mirar tesela a tesela.
        add(s.tiles, z, s.px == 512 ? 80000 : 23000, aerial.length == 1 ? null : s.touches);
      }
    }
    return MapPlan._(box, detail, jobs, aerial, bytes);
  }

  static GeoBox tileBox(int z, int x, int y) {
    final n = 1 << z;
    final (north, west) = WebMercator.point(x / n, y / n);
    final (south, east) = WebMercator.point((x + 1) / n, (y + 1) / n);
    return GeoBox(west, south, east, north);
  }
}

/// Cuentas sobre las zonas que dibuja la persona.
abstract final class Areas {
  static bool contains(List<GeoPoint> ring, GeoPoint p) =>
      ring.length > 2 && AerialSource.insideRing([for (final q in ring) ...[q.lon, q.lat]], p);

  static GeoPoint center(List<GeoPoint> ring) {
    var lat = 0.0, lon = 0.0;
    for (final p in ring) {
      lat += p.lat;
      lon += p.lon;
    }
    return GeoPoint(lat / ring.length, lon / ring.length);
  }

  /// Metros cuadrados (en plano: de sobra para una zona de unos kilómetros).
  static double m2(List<GeoPoint> ring) {
    if (ring.length < 3) return 0;
    final k = cos(center(ring).lat * pi / 180) * 111320;
    var a = 0.0;
    for (var i = 0; i < ring.length; i++) {
      final p = ring[i], q = ring[(i + 1) % ring.length];
      a += (p.lon * q.lat - q.lon * p.lat) * k * 111320;
    }
    return a.abs() / 2;
  }

  static String text(double m2) => switch (m2) {
    < 10000 => '${m2.round()} m²',
    < 1000000 => '${_n(m2 / 10000)} ha',
    _ => '${_n(m2 / 1000000)} km²',
  };

  static String _n(double v) => (v < 10 ? v.toStringAsFixed(1) : v.toStringAsFixed(0)).replaceAll('.', ',');

  /// Círculo de [radiusM] metros como polígono.
  static List<GeoPoint> circle(GeoPoint c, double radiusM) => [
    for (var i = 0; i < 24; i++) Geo.destination(c, radiusM, i * 15),
  ];
}
