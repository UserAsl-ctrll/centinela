/// Máscaras de cada sitio para contar objetos grandes a 10 m: dónde puede
/// haber aviones (plataformas, calles de rodaje y pistas de un aeródromo) y
/// dónde barcos (el agua de un puerto).
///
/// - De OpenStreetMap, con una consulta a Overpass por sitio que se guarda en
///   el almacén y se refresca una vez al año: `aeroway=apron|taxiway|runway`
///   en los aeródromos; `natural=water`, la costa (`natural=coastline`, con
///   la tierra a la izquierda del sentido de la línea) y `landuse=harbour`
///   (la zona del puerto: sus teselas van primero) en los puertos.
/// - Si Overpass falla o no trae agua, en los puertos: la clase agua (6) del
///   SCL de Sentinel-2 o el radar muy oscuro (umbral de Otsu), de la primera
///   pasada que se cuente. Se vuelve a probar Overpass al cabo de un día.
/// - Todo se rasteriza a la rejilla de píxeles del recuadro del sitio al zoom
///   del recuento (14; 13 por encima de 65° N, donde un píxel de zoom 14 ya
///   mide menos de 4 m).
///
/// Uso de Overpass: una consulta por sitio y año (unas 40 en total), muy por
/// debajo de lo que pide la instancia pública (unas 10.000 consultas y 1 GB
/// al día), con un User-Agent propio y sin reintentos seguidos.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../../core/imagery.dart';
import '../../../core/imint.dart';
import '../net.dart';
import 'tiles.dart';

/// Qué se enmascara.
enum MaskKind {
  airfield('plataformas, calles de rodaje y pistas'),
  water('agua del puerto');

  const MaskKind(this.label);
  final String label;
}

/// De dónde sale una máscara.
abstract final class MaskSource {
  static const osm = 'osm';
  static const scl = 'scl';
  static const radar = 'radar';
}

/// Una máscara binaria sobre la rejilla de píxeles del recuadro de un sitio.
class SiteMask {
  SiteMask({
    required this.siteId,
    required this.kind,
    required this.source,
    required this.at,
    required this.grid,
    required this.bits,
    this.focus,
    this.ways = 0,
  });

  /// Máscara vacía (Overpass respondió sin nada que enmascarar).
  factory SiteMask.empty(String siteId, MaskKind kind, TileWindow grid, DateTime at, {String source = MaskSource.osm}) =>
      SiteMask(siteId: siteId, kind: kind, source: source, at: at, grid: grid, bits: Uint8List(grid.width * grid.height));

  final String siteId;
  final MaskKind kind;

  /// [MaskSource.osm], [MaskSource.scl] o [MaskSource.radar].
  final String source;

  /// Cuándo se hizo.
  final DateTime at;

  /// La rejilla: el recuadro del sitio al zoom del recuento.
  final TileWindow grid;

  /// 1 = dentro de la máscara (fila 0 = norte).
  final Uint8List bits;

  /// Zona del puerto (landuse=harbour): sus teselas van primero. Opcional.
  final Uint8List? focus;

  /// Elementos de OpenStreetMap que la forman (0 si no sale de OSM).
  final int ways;

  int get width => grid.width;
  int get height => grid.height;

  /// Píxeles dentro.
  int get pixels {
    var n = 0;
    for (final b in bits) {
      if (b != 0) n++;
    }
    return n;
  }

  bool get isEmpty => pixels == 0;

  /// ¿Vale para esta rejilla (el recuadro y el zoom no han cambiado)?
  bool fits(TileWindow g) =>
      g.z == grid.z && g.left == grid.left && g.top == grid.top && g.width == grid.width && g.height == grid.height;

  /// Las teselas (x, y) del zoom de la rejilla con algún píxel de máscara: las
  /// de la zona del puerto primero (las que más tienen) y luego las que más
  /// máscara tienen; como mucho [max].
  List<(int, int)> tiles({int max = 1 << 30}) {
    final score = <(int, int), int>{};
    final inFocus = <(int, int), int>{};
    final f = focus;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final i = y * width + x;
        if (bits[i] == 0) continue;
        final t = grid.tileOf(x, y);
        score[t] = (score[t] ?? 0) + 1;
        if (f != null && f[i] != 0) inFocus[t] = (inFocus[t] ?? 0) + 1;
      }
    }
    final list = score.keys.toList()
      ..sort((a, b) {
        final p = (inFocus[b] ?? 0).compareTo(inFocus[a] ?? 0);
        if (p != 0) return p;
        final c = score[b]!.compareTo(score[a]!);
        if (c != 0) return c;
        final r = a.$2.compareTo(b.$2);
        return r != 0 ? r : a.$1.compareTo(b.$1);
      });
    return list.length > max ? list.sublist(0, max) : list;
  }

  /// El recorte de la rejilla que cubre la máscara dentro de las teselas
  /// [tiles], y la máscara en ese recorte. Null si no queda nada.
  ({TileWindow window, Uint8List mask})? cut(Set<(int, int)> tiles) {
    var x0 = width, y0 = height, x1 = -1, y1 = -1;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (bits[y * width + x] == 0 || !tiles.contains(grid.tileOf(x, y))) continue;
        if (x < x0) x0 = x;
        if (x > x1) x1 = x;
        if (y < y0) y0 = y;
        if (y > y1) y1 = y;
      }
    }
    if (x1 < 0) return null;
    final w = x1 - x0 + 1, h = y1 - y0 + 1;
    final window = TileWindow(z: grid.z, left: grid.left + x0, top: grid.top + y0, width: w, height: h);
    final m = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final gx = x0 + x, gy = y0 + y;
        if (bits[gy * width + gx] != 0 && tiles.contains(grid.tileOf(gx, gy))) m[y * w + x] = 1;
      }
    }
    return (window: window, mask: m);
  }

  /// Las celdas de ImintGrid con máscara (para los cambios sin recuadros).
  List<int> get cells {
    final out = <int>{};
    for (var k = 0; k < ImintGrid.cells; k++) {
      final (x0, y0, x1, y1) = imintCellRect(width, height, k);
      for (var y = y0; y < y1 && !out.contains(k); y++) {
        for (var x = x0; x < x1; x++) {
          if (bits[y * width + x] != 0) {
            out.add(k);
            break;
          }
        }
      }
    }
    return out.toList()..sort();
  }

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'src': source,
    'at': at.toUtc().toIso8601String(),
    'grid': [grid.z, grid.left, grid.top, grid.width, grid.height],
    'bits': MaskCodec.encode(bits),
    'focus': ?_encode(focus),
    if (ways > 0) 'ways': ways,
  };

  static String? _encode(Uint8List? b) => b == null ? null : MaskCodec.encode(b);

  static SiteMask? fromJson(String siteId, Object? j) {
    if (j is! Map) return null;
    final kind = MaskKind.values.where((k) => k.name == j['kind']).firstOrNull;
    final at = DateTime.tryParse('${j['at']}');
    final g = j['grid'];
    if (kind == null || at == null || g is! List || g.length != 5 || g.any((v) => v is! num)) return null;
    final grid = TileWindow(
      z: (g[0] as num).toInt(),
      left: (g[1] as num).toInt(),
      top: (g[2] as num).toInt(),
      width: (g[3] as num).toInt(),
      height: (g[4] as num).toInt(),
    );
    final n = grid.width * grid.height;
    final bits = MaskCodec.decode(j['bits'], n);
    if (bits == null) return null;
    return SiteMask(
      siteId: siteId,
      kind: kind,
      source: '${j['src'] ?? MaskSource.osm}',
      at: at,
      grid: grid,
      bits: bits,
      focus: MaskCodec.decode(j['focus'], n),
      ways: (j['ways'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Máscaras en el almacén: tramos alternos (fuera, dentro, fuera…) en
/// enteros de longitud variable y base64. Una máscara de aeródromo ocupa unos
/// 5–20 KB.
abstract final class MaskCodec {
  static String encode(Uint8List bits) {
    final out = BytesBuilder();
    void varint(int v) {
      var x = v;
      while (x >= 0x80) {
        out.addByte((x & 0x7f) | 0x80);
        x >>= 7;
      }
      out.addByte(x);
    }

    var inside = false;
    var run = 0;
    for (final b in bits) {
      if ((b != 0) == inside) {
        run++;
      } else {
        varint(run);
        inside = !inside;
        run = 1;
      }
    }
    varint(run);
    return base64Encode(out.takeBytes());
  }

  /// Null si no es una máscara de [n] píxeles.
  static Uint8List? decode(Object? s, int n) {
    if (s is! String) return null;
    final Uint8List bytes;
    try {
      bytes = base64Decode(s);
    } on FormatException {
      return null;
    }
    final out = Uint8List(n);
    var i = 0, pos = 0;
    var inside = false;
    while (pos < bytes.length) {
      var v = 0, shift = 0;
      while (true) {
        if (pos >= bytes.length) return null;
        final b = bytes[pos++];
        v |= (b & 0x7f) << shift;
        if (b < 0x80) break;
        shift += 7;
        if (shift > 35) return null;
      }
      if (i + v > n) return null;
      if (inside) out.fillRange(i, i + v, 1);
      i += v;
      inside = !inside;
    }
    return i == n ? out : null;
  }
}

/// Dibujo de geometrías sobre la rejilla (Dart puro).
class MaskRaster {
  MaskRaster(this.grid, this.lat) : bits = Uint8List(grid.width * grid.height);

  final TileWindow grid;

  /// Latitud del sitio (para pasar metros a píxeles).
  final double lat;
  final Uint8List bits;

  int get width => grid.width;
  int get height => grid.height;

  /// Metros por píxel de la rejilla.
  double get mpp => WebMercator.metersPerPixel(lat, grid.z.toDouble());

  /// (lat, lon) → píxel de la rejilla (con decimales; el centro del píxel x
  /// está en x + 0,5).
  (double, double) px(double la, double lo) {
    final size = TileWindow.tileSize * math.pow(2, grid.z).toDouble();
    final (x, y) = WebMercator.norm(la, lo);
    return (x * size - grid.left, y * size - grid.top);
  }

  /// Rellena los anillos (todos juntos, par-impar: los interiores hacen
  /// agujeros). Cada anillo se cierra solo.
  void fill(List<List<(double, double)>> rings, {Uint8List? into}) {
    final out = into ?? bits;
    final xs = <double>[];
    for (var y = 0; y < height; y++) {
      final yc = y + 0.5;
      xs.clear();
      for (final r in rings) {
        if (r.length < 3) continue;
        for (var i = 0; i < r.length; i++) {
          final (ax, ay) = r[i];
          final (bx, by) = r[(i + 1) % r.length];
          if ((ay > yc) == (by > yc)) continue;
          xs.add(ax + (yc - ay) / (by - ay) * (bx - ax));
        }
      }
      if (xs.length < 2) continue;
      xs.sort();
      for (var k = 0; k + 1 < xs.length; k += 2) {
        final from = math.max(0, (xs[k] - 0.5).ceil());
        final to = math.min(width - 1, (xs[k + 1] - 0.5).ceil() - 1);
        for (var x = from; x <= to; x++) {
          out[y * width + x] = 1;
        }
      }
    }
  }

  /// Una línea con anchura: los píxeles a menos de [radius] píxeles de algún
  /// tramo (al menos el que pisa la línea).
  void stroke(List<(double, double)> line, double radius, {Uint8List? into}) {
    final out = into ?? bits;
    final r = math.max(0.5, radius);
    for (var i = 0; i + 1 < line.length; i++) {
      final (ax, ay) = line[i];
      final (bx, by) = line[i + 1];
      final x0 = math.max(0, (math.min(ax, bx) - r).floor());
      final x1 = math.min(width - 1, (math.max(ax, bx) + r).ceil());
      final y0 = math.max(0, (math.min(ay, by) - r).floor());
      final y1 = math.min(height - 1, (math.max(ay, by) + r).ceil());
      if (x0 > x1 || y0 > y1) continue;
      final dx = bx - ax, dy = by - ay;
      final len2 = dx * dx + dy * dy;
      for (var y = y0; y <= y1; y++) {
        for (var x = x0; x <= x1; x++) {
          final px = x + 0.5, py = y + 0.5;
          var t = len2 == 0 ? 0.0 : ((px - ax) * dx + (py - ay) * dy) / len2;
          t = t < 0 ? 0 : (t > 1 ? 1 : t);
          final qx = ax + t * dx - px, qy = ay + t * dy - py;
          if (qx * qx + qy * qy <= r * r) out[y * width + x] = 1;
        }
      }
    }
  }

  /// El mar a partir de las líneas de costa de OpenStreetMap (la tierra queda
  /// a la izquierda del sentido de la línea): las costas hacen de barrera,
  /// cada trozo del recuadro que dejan se cuenta como agua o tierra según los
  /// votos de los puntos a 2 píxeles a cada lado de la línea, y la propia
  /// línea es agua (los barcos amarrados están pegados a ella).
  void sea(List<List<(double, double)>> coasts) {
    final n = width * height;
    final barrier = Uint8List(n);
    final votes = Int32List(n);
    bool inside(int x, int y) => x >= 0 && y >= 0 && x < width && y < height;
    for (final line in coasts) {
      for (var i = 0; i + 1 < line.length; i++) {
        final (ax, ay) = line[i];
        final (bx, by) = line[i + 1];
        final dx = bx - ax, dy = by - ay;
        final len = math.sqrt(dx * dx + dy * dy);
        if (len == 0) continue;
        final steps = (len * 2).ceil();
        for (var s = 0; s <= steps; s++) {
          final x = (ax + dx * s / steps).floor(), y = (ay + dy * s / steps).floor();
          if (inside(x, y)) barrier[y * width + x] = 1;
        }
        // A la derecha del sentido (con y hacia el sur): (−dy, dx).
        final nx = -dy / len, ny = dx / len;
        final k = math.max(1, len.floor());
        for (var s = 0; s < k; s++) {
          final t = (s + 0.5) / k;
          final cx = ax + dx * t, cy = ay + dy * t;
          for (final (sign, vote) in const [(1.0, 1), (-1.0, -1)]) {
            final x = (cx + sign * 2 * nx).floor(), y = (cy + sign * 2 * ny).floor();
            if (inside(x, y)) votes[y * width + x] += vote;
          }
        }
      }
    }
    final label = Int32List(n)..fillRange(0, n, -1);
    final stack = <int>[];
    var next = 0;
    for (var start = 0; start < n; start++) {
      if (barrier[start] != 0 || label[start] >= 0) continue;
      final members = <int>[];
      var sum = 0;
      label[start] = next;
      stack.add(start);
      while (stack.isNotEmpty) {
        final i = stack.removeLast();
        members.add(i);
        sum += votes[i];
        final x = i % width, y = i ~/ width;
        for (final (nx, ny) in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]) {
          if (!inside(nx, ny)) continue;
          final j = ny * width + nx;
          if (barrier[j] != 0 || label[j] >= 0) continue;
          label[j] = next;
          stack.add(j);
        }
      }
      if (sum > 0) {
        for (final i in members) {
          bits[i] = 1;
        }
      }
      next++;
    }
    for (var i = 0; i < n; i++) {
      if (barrier[i] != 0) bits[i] = 1;
    }
  }
}

/// La máscara desde OpenStreetMap (Overpass).
abstract final class OsmMasks {
  static const endpoint = 'https://overpass-api.de/api/interpreter';

  /// Se presenta con un nombre propio (la política de uso de Overpass pide
  /// poder identificar al cliente).
  static const userAgent =
      'Centinela/1.0 (vigia por satelite: mascaras de OSM, una consulta por sitio y ano; '
      'github.com/UserAsl-ctrll/centinela)';

  /// Una máscara de OSM vale un año; si Overpass falla, se reintenta al día.
  static const refresh = Duration(days: 365);
  static const retry = Duration(days: 1);

  /// Anchura por defecto (m) de las pistas y las calles de rodaje dibujadas
  /// como líneas en OSM (las de un aeropuerto grande, OACI letras E y F).
  static const runwayWidth = 45.0;
  static const taxiwayWidth = 23.0;

  /// La consulta Overpass QL del recuadro (sur, oeste, norte, este).
  static String query(MaskKind kind, (double, double, double, double) box) {
    final (s, w, n, e) = box;
    final b = [s, w, n, e].map((v) => v.toStringAsFixed(5)).join(',');
    final body = switch (kind) {
      MaskKind.airfield => 'way["aeroway"~"^(apron|taxiway|runway)\$"]($b);relation["aeroway"="apron"]($b);',
      MaskKind.water =>
        'way["natural"="water"]($b);relation["natural"="water"]($b);way["natural"="coastline"]($b);'
            'way["landuse"="harbour"]($b);relation["landuse"="harbour"]($b);',
    };
    return '[out:json][timeout:60];($body);out geom;';
  }

  static Uri uri(MaskKind kind, (double, double, double, double) box) =>
      Uri.parse(endpoint).replace(queryParameters: {'data': query(kind, box)});

  /// Pide la máscara a Overpass y la rasteriza.
  static Future<SiteMask> fetch(WatchNet net, ImintSite site, MaskKind kind, TileWindow grid, DateTime now) async {
    final j = await net.json(uri(kind, site.box), headers: const {'User-Agent': userAgent});
    if (j is! Map || j['elements'] is! List) throw const WatchNetError('Overpass no devolvió elementos');
    return parse(j, site, kind, grid, now);
  }

  /// La máscara a partir de la respuesta de Overpass (`out geom`).
  static SiteMask parse(Object? json, ImintSite site, MaskKind kind, TileWindow grid, DateTime now) {
    final r = MaskRaster(grid, site.lat);
    final elements = json is Map && json['elements'] is List ? json['elements'] as List : const [];
    final focus = Uint8List(grid.width * grid.height);
    var used = 0, harbour = 0;
    final coasts = <List<(double, double)>>[];
    for (final el in elements) {
      if (el is! Map) continue;
      final tags = el['tags'] is Map ? el['tags'] as Map : const {};
      final type = el['type'];
      List<(double, double)> line(Object? geom) => [
        if (geom is List)
          for (final p in geom)
            if (p is Map && p['lat'] is num && p['lon'] is num)
              r.px((p['lat'] as num).toDouble(), (p['lon'] as num).toDouble()),
      ];
      final List<List<(double, double)>> rings;
      if (type == 'way') {
        final l = line(el['geometry']);
        if (l.length < 2) continue;
        rings = [l];
      } else if (type == 'relation') {
        rings = _rings([
          for (final m in (el['members'] as List? ?? const []))
            if (m is Map && m['type'] == 'way') line(m['geometry']),
        ]);
        if (rings.isEmpty) continue;
      } else {
        continue;
      }
      final closed = type == 'relation' || _closed(rings.first);
      switch (kind) {
        case MaskKind.airfield:
          final a = '${tags['aeroway'] ?? ''}';
          if (a != 'apron' && a != 'taxiway' && a != 'runway') continue;
          if (a == 'apron' || (closed && '${tags['area'] ?? ''}' == 'yes')) {
            r.fill(rings);
          } else {
            final width = _width(tags['width']) ?? (a == 'runway' ? runwayWidth : taxiwayWidth);
            for (final l in rings) {
              r.stroke(l, width / 2 / r.mpp);
            }
          }
          used++;
        case MaskKind.water:
          if (tags['natural'] == 'coastline') {
            coasts.addAll(rings);
            used++;
          } else if (tags['natural'] == 'water') {
            if (!closed) continue;
            r.fill(rings);
            used++;
          } else if (tags['landuse'] == 'harbour' && closed) {
            r.fill(rings, into: focus);
            harbour++;
          }
      }
    }
    if (coasts.isNotEmpty) r.sea(coasts);
    return SiteMask(
      siteId: site.id,
      kind: kind,
      source: MaskSource.osm,
      at: now,
      grid: grid,
      bits: r.bits,
      focus: harbour > 0 ? focus : null,
      ways: used,
    );
  }

  static bool _closed(List<(double, double)> l) =>
      l.length >= 4 && (l.first.$1 - l.last.$1).abs() < 1e-6 && (l.first.$2 - l.last.$2).abs() < 1e-6;

  /// «45», «45 m», «45.5»: metros (entre 5 y 120); null si no se entiende.
  static double? _width(Object? v) {
    final m = RegExp(r'^\s*(\d+(?:[.,]\d+)?)\s*(m)?\s*$').firstMatch('${v ?? ''}');
    final w = m == null ? null : double.tryParse(m.group(1)!.replaceAll(',', '.'));
    return w == null || w < 5 || w > 120 ? null : w;
  }

  /// Une los tramos de un multipolígono en anillos (por los extremos que
  /// coinciden). Los que no se cierran, se cierran solos al rellenar.
  static List<List<(double, double)>> _rings(List<List<(double, double)>> parts) {
    bool same((double, double) a, (double, double) b) => (a.$1 - b.$1).abs() < 1e-6 && (a.$2 - b.$2).abs() < 1e-6;
    final open = [
      for (final p in parts)
        if (p.length >= 2) p,
    ];
    final out = <List<(double, double)>>[];
    while (open.isNotEmpty) {
      var cur = open.removeLast();
      var grown = true;
      while (grown && !(cur.length >= 4 && same(cur.first, cur.last))) {
        grown = false;
        for (var i = 0; i < open.length; i++) {
          final o = open[i];
          if (same(cur.last, o.first)) {
            cur = [...cur, ...o.skip(1)];
          } else if (same(cur.last, o.last)) {
            cur = [...cur, ...o.reversed.skip(1)];
          } else if (same(cur.first, o.last)) {
            cur = [...o, ...cur.skip(1)];
          } else if (same(cur.first, o.first)) {
            cur = [...o.reversed, ...cur.skip(1)];
          } else {
            continue;
          }
          open.removeAt(i);
          grown = true;
          break;
        }
      }
      out.add(cur);
    }
    return out;
  }
}

/// Máscaras de agua sin OpenStreetMap, a partir de una pasada.
abstract final class PassMasks {
  /// Manchas de agua más pequeñas que esto (m²) se quitan; los huecos
  /// cerrados más pequeños que esto (barcos, boyas) se rellenan.
  static const minWaterM2 = 20000.0;
  static const maxHoleM2 = 40000.0;

  /// Fracción mínima del recuadro con datos para hacer la máscara.
  static const minCoverage = 0.6;

  /// El agua según el SCL de Sentinel-2 (clase 6). Null si la pasada no cubre
  /// el recuadro o no hay agua.
  static SiteMask? fromScl(ImintSite site, TileWindow grid, BoxBand scl, DateTime now) {
    if (scl.width != grid.width || scl.height != grid.height || scl.coverage < minCoverage) return null;
    final bits = Uint8List(scl.length);
    for (var i = 0; i < scl.length; i++) {
      if (scl.has(i) && scl.value[i] == PlanetaryComputer.sclWater) bits[i] = 1;
    }
    return _finish(site, grid, bits, MaskSource.scl, now);
  }

  /// El agua según el radar: lo muy oscuro, con el umbral de Otsu sobre los dB
  /// de VV (el agua en calma refleja lejos del satélite). Null si el
  /// histograma no tiene dos clases claras (al menos 6 dB entre sus medias).
  static SiteMask? fromRadar(ImintSite site, TileWindow grid, BoxBand vv, DateTime now) {
    if (vv.width != grid.width || vv.height != grid.height || vv.coverage < minCoverage) return null;
    final hist = List<int>.filled(256, 0);
    var total = 0;
    for (var i = 0; i < vv.length; i++) {
      if (!vv.has(i)) continue;
      hist[vv.value[i]]++;
      total++;
    }
    final db = [for (var g = 0; g < 256; g++) PlanetaryComputer.radarDb(g)];
    var sumAll = 0.0;
    for (var g = 0; g < 256; g++) {
      sumAll += hist[g] * db[g];
    }
    var best = -1.0, cut = -1;
    var w0 = 0, sum0 = 0.0;
    for (var g = 0; g < 255; g++) {
      w0 += hist[g];
      sum0 += hist[g] * db[g];
      final w1 = total - w0;
      if (w0 == 0 || w1 == 0) continue;
      final m0 = sum0 / w0, m1 = (sumAll - sum0) / w1;
      final between = w0 * w1 * (m0 - m1) * (m0 - m1);
      if (between > best) {
        best = between;
        cut = g;
      }
    }
    if (cut < 0) return null;
    var n0 = 0, s0 = 0.0;
    for (var g = 0; g <= cut; g++) {
      n0 += hist[g];
      s0 += hist[g] * db[g];
    }
    final gap = (sumAll - s0) / (total - n0) - s0 / n0;
    if (gap < 6) return null;
    final bits = Uint8List(vv.length);
    for (var i = 0; i < vv.length; i++) {
      if (vv.has(i) && vv.value[i] <= cut) bits[i] = 1;
    }
    return _finish(site, grid, bits, MaskSource.radar, now);
  }

  static SiteMask? _finish(ImintSite site, TileWindow grid, Uint8List bits, String source, DateTime now) {
    final mpp = WebMercator.metersPerPixel(site.lat, grid.z.toDouble());
    final px2 = mpp * mpp;
    final w = grid.width, h = grid.height;
    // Huecos cerrados pequeños (barcos, boyas): agua. Manchas pequeñas: fuera.
    for (final (value, maxM2, touching) in [(0, maxHoleM2, false), (1, minWaterM2, true)]) {
      final seen = Uint8List(bits.length);
      for (var start = 0; start < bits.length; start++) {
        if (seen[start] != 0 || bits[start] != value) continue;
        final members = <int>[start];
        seen[start] = 1;
        var edge = false;
        for (var k = 0; k < members.length; k++) {
          final i = members[k];
          final x = i % w, y = i ~/ w;
          if (x == 0 || y == 0 || x == w - 1 || y == h - 1) edge = true;
          for (final (nx, ny) in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]) {
            if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
            final j = ny * w + nx;
            if (seen[j] != 0 || bits[j] != value) continue;
            seen[j] = 1;
            members.add(j);
          }
        }
        // Los huecos que tocan el borde no se rellenan; las manchas se quitan
        // aunque lo toquen.
        if (members.length * px2 < maxM2 && (touching || !edge)) {
          for (final i in members) {
            bits[i] = 1 - value;
          }
        }
      }
    }
    final mask = SiteMask(siteId: site.id, kind: MaskKind.water, source: source, at: now, grid: grid, bits: bits);
    return mask.isEmpty ? null : mask;
  }
}
