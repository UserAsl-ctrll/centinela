/// Esri World Imagery Wayback: las versiones históricas (cada pocas semanas
/// desde 2014) del mosaico submétrico de Esri. Sirve para el «antes y ahora»
/// de alta resolución sin comprar imágenes.
///
/// Replica en Dart lo que hace la librería oficial de Esri, wayback-core
/// (Apache-2.0):
///  - la lista de versiones (waybackconfig.json: número, fecha, plantilla de
///    teselas y servicio de metadatos de cada una);
///  - las versiones que cambian en un punto y zoom: se pide el tilemap desde
///    la versión más nueva hacia atrás y se quitan las repetidas (mismo
///    tamaño de tesela y mismos bytes);
///  - los metadatos de un punto en una versión: fecha de captura, proveedor,
///    sensor, resolución y precisión;
///  - la plantilla de teselas WMTS de cada versión.
///
/// Todo responde sin clave ni cuenta.
///
/// Licencia: el contenido de Esri no se usa comercialmente sin un acuerdo con
/// Esri, y World Imagery no está pensado para exportar teselas. Por eso estas
/// imágenes son solo de uso personal o interno: nunca van en exportaciones ni
/// en informes para clientes ([Wayback.isWayback]), y el usuario acepta un
/// aviso la primera vez ([WaybackConsent]).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/imagery.dart';
import '../../../core/imint.dart';
import '../../../core/vhr.dart';
import '../../../modules/watch/net.dart';

class WaybackError implements Exception {
  const WaybackError(this.message);
  final String message;

  @override
  String toString() => message;
}

// ─────────────────────────────────────────────────────────── Versiones ──

/// Una versión del mosaico World Imagery (una entrada de waybackconfig.json).
class WaybackRelease {
  const WaybackRelease({
    required this.number,
    required this.title,
    required this.date,
    required this.tileTemplate,
    required this.metadataUrl,
    this.layer = '',
    this.itemId = '',
  });

  /// Número de versión: la clave del config y el número que va en la URL de
  /// las teselas.
  final int number;

  /// «World Imagery (Wayback 2026-12-17)».
  final String title;

  /// Fecha de publicación del mosaico (no la de la imagen).
  final DateTime date;

  /// Plantilla WMTS con {level}, {row} y {col}.
  final String tileTemplate;

  /// Servicio de metadatos de la versión (MapServer con las capas 0–13).
  final String metadataUrl;

  /// Identificador, por ejemplo WB_2026_R12.
  final String layer;
  final String itemId;

  /// La URL de una tesela (x = columna, y = fila).
  String tileUrl(int z, int x, int y) =>
      tileTemplate.replaceAll('{level}', '$z').replaceAll('{row}', '$y').replaceAll('{col}', '$x');

  /// La misma plantilla con {z}, {x} e {y}, para el mapa de teselas.
  String get xyzTemplate =>
      tileTemplate.replaceAll('{level}', '{z}').replaceAll('{row}', '{y}').replaceAll('{col}', '{x}');

  Map<String, Object?> toJson() => {
    'n': number,
    'title': title,
    'date': date.toUtc().toIso8601String(),
    'tiles': tileTemplate,
    'meta': metadataUrl,
    if (layer.isNotEmpty) 'layer': layer,
    if (itemId.isNotEmpty) 'item': itemId,
  };

  static WaybackRelease? fromJson(Object? j) {
    if (j is! Map) return null;
    final Object? n = j['n'];
    final Object? title = j['title'], tiles = j['tiles'], meta = j['meta'];
    final date = DateTime.tryParse('${j['date']}');
    if (n is! int || title is! String || tiles is! String || meta is! String || date == null) return null;
    return WaybackRelease(
      number: n,
      title: title,
      date: date,
      tileTemplate: tiles,
      metadataUrl: meta,
      layer: '${j['layer'] ?? ''}',
      itemId: '${j['item'] ?? ''}',
    );
  }

  /// Una entrada del config; null si le falta algo, no tiene fecha o sus URL
  /// no son de Esri (arcgis.com).
  static WaybackRelease? fromConfig(String key, Object? v) {
    final n = int.tryParse(key);
    if (n == null || v is! Map) return null;
    final Object? title = v['itemTitle'], url = v['itemURL'], meta = v['metadataLayerUrl'];
    if (title is! String || url is! String || meta is! String) return null;
    if (!url.contains('{level}') || !url.contains('{row}') || !url.contains('{col}')) return null;
    if (!Wayback.trusted(url) || !Wayback.trusted(meta)) return null;
    final date = releaseDate(title);
    if (date == null) return null;
    return WaybackRelease(
      number: n,
      title: title,
      date: date,
      tileTemplate: url,
      metadataUrl: meta.endsWith('/') ? meta.substring(0, meta.length - 1) : meta,
      layer: '${v['layerIdentifier'] ?? ''}',
      itemId: '${v['itemID'] ?? ''}',
    );
  }

  /// La fecha AAAA-MM-DD del título («World Imagery (Wayback 2014-02-20)»).
  static DateTime? releaseDate(String title) {
    final m = RegExp(r'(\d{4})-(\d{2})-(\d{2})').firstMatch(title);
    if (m == null) return null;
    final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
    if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
    return DateTime.utc(y, mo, d);
  }
}

// ────────────────────────────────────────────────────────── Metadatos ──

/// Lo que dice Esri de la imagen que se ve en un punto en una versión.
class WaybackMeta {
  const WaybackMeta({this.capturedAt, this.provider = '', this.source = '', this.resolutionM, this.accuracyM});

  /// Fecha de captura (SRC_DATE2).
  final DateTime? capturedAt;

  /// Proveedor (NICE_DESC): «Vantor», «Airbus»…
  final String provider;

  /// Fuente o sensor (SRC_DESC): «WV03», «Pleiades»…
  final String source;

  /// Resolución de la imagen de origen en metros (SAMP_RES).
  final double? resolutionM;

  /// Precisión de la posición en metros (SRC_ACC).
  final double? accuracyM;

  /// «Vantor (WV03)».
  String get sourceLabel {
    if (provider.isEmpty) return source.isEmpty ? 'fuente desconocida' : source;
    return source.isEmpty || source == provider ? provider : '$provider ($source)';
  }

  Map<String, Object?> toJson() => {
    'at': ?capturedAt?.toUtc().toIso8601String(),
    if (provider.isNotEmpty) 'provider': provider,
    if (source.isNotEmpty) 'source': source,
    'res': ?resolutionM,
    'acc': ?accuracyM,
  };

  static WaybackMeta? fromJson(Object? j) {
    if (j is! Map) return null;
    return WaybackMeta(
      capturedAt: DateTime.tryParse('${j['at'] ?? ''}'),
      provider: '${j['provider'] ?? ''}',
      source: '${j['source'] ?? ''}',
      resolutionM: (j['res'] as num?)?.toDouble(),
      accuracyM: (j['acc'] as num?)?.toDouble(),
    );
  }

  /// La respuesta de la consulta (query) del servicio de metadatos; null si
  /// el punto no cae en ninguna imagen.
  static WaybackMeta? fromQuery(Object? j) {
    if (j is! Map) throw const WaybackError('Metadatos de Wayback ilegibles.');
    final Object? err = j['error'];
    if (err != null) {
      final msg = err is Map && err['message'] != null ? ': ${err['message']}' : '';
      throw WaybackError('El servicio de metadatos de Esri dio un error$msg');
    }
    final Object? f = j['features'];
    if (f is! List || f.isEmpty) return null;
    final Object? first = f.first;
    final Object? a = first is Map ? first['attributes'] : null;
    if (a is! Map) return null;
    return WaybackMeta(
      capturedAt: _epoch(a['SRC_DATE2']) ?? _yyyymmdd(a['SRC_DATE']),
      provider: _text(a['NICE_DESC']),
      source: _text(a['SRC_DESC']),
      resolutionM: _positive(a['SAMP_RES']),
      accuracyM: _positive(a['SRC_ACC']),
    );
  }

  static DateTime? _epoch(Object? v) {
    final ms = v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    if (ms == null || ms <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  }

  static DateTime? _yyyymmdd(Object? v) {
    final n = v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    if (n == null || n < 19000101) return null;
    final y = n ~/ 10000, m = n ~/ 100 % 100, d = n % 100;
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    return DateTime.utc(y, m, d);
  }

  static String _text(Object? v) => v == null ? '' : '$v'.trim();

  static double? _positive(Object? v) => v is num && v > 0 ? v.toDouble() : null;
}

/// Una versión con cambio en el sitio y lo que dice su metadato.
class WaybackVersion {
  const WaybackVersion({required this.release, this.meta});
  final WaybackRelease release;
  final WaybackMeta? meta;

  /// La fecha de captura si se sabe; si no, la del mosaico.
  DateTime get date => meta?.capturedAt ?? release.date;
  bool get hasCaptureDate => meta?.capturedAt != null;

  Map<String, Object?> toJson() => {'release': release.toJson(), 'meta': ?meta?.toJson()};

  static WaybackVersion? fromJson(Object? j) {
    if (j is! Map) return null;
    final r = WaybackRelease.fromJson(j['release']);
    if (r == null) return null;
    return WaybackVersion(release: r, meta: WaybackMeta.fromJson(j['meta']));
  }
}

/// Las versiones con cambio en el centro de un sitio, de la más nueva a la
/// más antigua, y cuándo se consultaron.
class WaybackHistory {
  const WaybackHistory({required this.siteId, required this.at, required this.zoom, required this.versions});
  final String siteId;
  final DateTime at;
  final int zoom;
  final List<WaybackVersion> versions;

  Map<String, Object?> toJson() => {
    'site': siteId,
    'at': at.toUtc().toIso8601String(),
    'z': zoom,
    'versions': [for (final v in versions) v.toJson()],
  };

  static WaybackHistory? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse('${j['at']}');
    final Object? z = j['z'];
    if (j['site'] is! String || at == null || z is! int) return null;
    return WaybackHistory(
      siteId: j['site'] as String,
      at: at,
      zoom: z,
      versions: [for (final v in (j['versions'] as List? ?? const [])) ?WaybackVersion.fromJson(v)],
    );
  }
}

// ──────────────────────────────────────────────────────────── Recorte ──

/// El recorte en píxeles globales de un zoom (teselas de 256) y las teselas
/// que lo cubren.
class WaybackWindow {
  const WaybackWindow({required this.z, required this.left, required this.top, required this.width, required this.height});

  /// El recuadro tal cual a [z].
  factory WaybackWindow.of(VhrAoi aoi, int z) {
    final size = tile * math.pow(2, z).toDouble();
    final (ax, ay) = WebMercator.norm(aoi.north, aoi.west);
    final (bx, by) = WebMercator.norm(aoi.south, aoi.east);
    final left = (ax * size).round(), top = (ay * size).round();
    final right = (bx * size).round(), bottom = (by * size).round();
    return WaybackWindow(z: z, left: left, top: top, width: math.max(1, right - left), height: math.max(1, bottom - top));
  }

  /// El recorte que cabe en [maxTiles] teselas: primero el zoom pedido
  /// (17–18); si no cabe, un zoom menos (hasta 17); si aún no cabe, el
  /// recuadro se encoge alrededor de su centro.
  static WaybackWindow fit(VhrAoi aoi, int zoom, {int maxTiles = 64}) {
    var z = zoom < Wayback.minZoom ? Wayback.minZoom : (zoom > Wayback.maxZoom ? Wayback.maxZoom : zoom);
    var w = WaybackWindow.of(aoi, z);
    while (w.tileCount > maxTiles && z > Wayback.minZoom) {
      z--;
      w = WaybackWindow.of(aoi, z);
    }
    if (w.tileCount <= maxTiles) return w;
    // Un lado de n - 1 teselas cae como mucho en n, caiga donde caiga.
    final side = math.max(1, math.sqrt(maxTiles).floor() - 1) * tile;
    final nw = math.min(w.width, side), nh = math.min(w.height, side);
    return WaybackWindow(
      z: z,
      left: w.left + (w.width - nw) ~/ 2,
      top: w.top + (w.height - nh) ~/ 2,
      width: nw,
      height: nh,
    );
  }

  static const tile = 256;

  final int z;

  /// Esquina noroeste en píxeles globales del zoom.
  final int left;
  final int top;
  final int width;
  final int height;

  int get right => left + width;
  int get bottom => top + height;
  int get x0 => left ~/ tile;
  int get y0 => top ~/ tile;
  int get x1 => (right - 1) ~/ tile;
  int get y1 => (bottom - 1) ~/ tile;
  int get cols => x1 - x0 + 1;
  int get rows => y1 - y0 + 1;
  int get tileCount => cols * rows;

  /// Teselas (columna, fila), de noroeste a sureste.
  List<(int, int)> get tiles => [
    for (var y = y0; y <= y1; y++)
      for (var x = x0; x <= x1; x++) (x, y),
  ];

  /// Lo que cubre de verdad (puede ser menos que lo pedido).
  VhrAoi get aoi {
    final size = tile * math.pow(2, z).toDouble();
    final (n, w) = WebMercator.point(left / size, top / size);
    final (s, e) = WebMercator.point(right / size, bottom / size);
    return VhrAoi(south: s, west: w, north: n, east: e);
  }

  /// Metros por píxel en el centro.
  double get metersPerPixel {
    final a = aoi;
    return WebMercator.metersPerPixel((a.north + a.south) / 2, z.toDouble());
  }

  String get key => '$z-$left-$top-$width-$height';
}

// ────────────────────────────────────────────────────────────── Aviso ──

/// El aviso de uso personal, aceptado una vez y guardado.
abstract final class WaybackConsent {
  static const key = 'vhr.wayback.aviso';

  static Future<bool> accepted() async => (await SharedPreferences.getInstance()).getBool(key) ?? false;

  static Future<void> accept() async {
    await (await SharedPreferences.getInstance()).setBool(key, true);
  }
}

// ──────────────────────────────────────────────────────────── Cliente ──

/// Cliente de Wayback con caché en la carpeta privada de la app
/// (getApplicationSupportDirectory()/vhr/wayback).
///
/// - La lista de versiones y el historial de cada sitio se consultan como
///   mucho una vez por semana ([refreshEvery]).
/// - Los recortes se guardan como JPEG con su ficha (VhrImage en JSON) al
///   lado; el mismo recorte no se vuelve a bajar.
/// - Sin carpeta (pruebas), todo queda en memoria y no se recorta.
class Wayback {
  Wayback({
    WatchNet? net,
    Future<Directory?> Function()? dir,
    DateTime Function()? clock,
    this.zoom = minZoom,
    this.maxTiles = 64,
    this.isolate = true,
    this.sizeOnly = false,
  }) : net = net ?? HttpWatchNet(),
       _dirFn = dir ?? _defaultDir,
       _now = clock ?? DateTime.now;

  /// Quién publica las peticiones de recuadros.
  static const source = 'vhr_wayback';

  /// Config con todas las versiones (lo mismo que usa wayback-core).
  static const configUrl = 'https://s3-us-west-2.amazonaws.com/config.maptiles.arcgis.com/waybackconfig.json';

  /// MapServer de Wayback: aquí está el tilemap de cada versión.
  static const serviceUrl = 'https://wayback.maptiles.arcgis.com/arcgis/rest/services/World_Imagery/MapServer';

  /// Atribución oficial de World Imagery (copyrightText del servicio).
  static const credit = 'Source: Esri, Vantor, Earthstar Geographics, and the GIS User Community';
  static const provider = 'Esri Wayback';
  static const license = 'Esri — uso personal';

  static const honest = 'Las fechas de Wayback son las del mosaico de Esri; pueden pasar meses entre imágenes.';

  static const notice =
      'Wayback es el archivo de versiones del mosaico World Imagery de Esri: imágenes de Vantor, Airbus y otros, '
      'a unos 30–50 cm. Es gratis para uso personal o interno, pero no se puede usar comercialmente sin un acuerdo '
      'con Esri ni exportar sus teselas.\n\n'
      'Por eso en Centinela estas imágenes nunca van en exportaciones ni en informes para clientes: son para que '
      'tú veas el antes y el ahora.';

  static const notAllowed =
      'La alta resolución solo se usa en sitios del lado ruso o bielorruso; este sitio se vigila a 10 m.';

  static const refreshEvery = Duration(days: 7);
  static const minZoom = 17;
  static const maxZoom = 18;

  final WatchNet net;
  final Future<Directory?> Function() _dirFn;
  final DateTime Function() _now;

  /// Zoom del historial y de los metadatos (17: unos 0,6 m por píxel a 58° N).
  final int zoom;

  /// Tope de teselas por recorte.
  final int maxTiles;

  /// Montar el recorte en otro hilo (las pruebas lo hacen en el mismo).
  final bool isolate;

  /// Quitar repetidas solo por el tamaño de la tesela (gasta menos datos y
  /// puede quitar alguna versión que sí cambió).
  final bool sizeOnly;

  /// Solo sitios del lado ruso o bielorruso (regla del contrato de alta
  /// resolución).
  static bool allowed(ImintSite s) => s.side == ImintSide.russia || s.side == ImintSide.belarus;

  /// Las imágenes de Wayback son de uso personal: nunca a clientes.
  static bool isWayback(VhrImage i) => i.candidateId.startsWith('wayback:');

  /// Solo URL https de arcgis.com.
  static bool trusted(String url) => RegExp(r'^https://([a-z0-9-]+\.)*arcgis\.com/').hasMatch(url);

  static Future<Directory?> _defaultDir() async {
    try {
      final d = Directory('${(await getApplicationSupportDirectory()).path}/vhr/wayback');
      await d.create(recursive: true);
      return d;
    } catch (_) {
      return null; // sin disco (pruebas): solo memoria
    }
  }

  Future<Directory?>? _dir;
  Future<Directory?> get dir => _dir ??= _dirFn();

  // ───────────────────────────────────────────────────── Almacén ──

  final _mem = <String, Object?>{};
  Future<void> _queue = Future<void>.value();

  Future<Object?> _read(String name) async {
    if (_mem.containsKey(name)) return _mem[name];
    final d = await dir;
    if (d == null) return null;
    try {
      final f = File('${d.path}/$name');
      if (!await f.exists()) return null;
      final j = jsonDecode(await f.readAsString());
      _mem[name] = j;
      return j;
    } on Exception {
      return null;
    }
  }

  Future<Map<String, Object?>> _readMap(String name) async {
    final j = await _read(name);
    return j is Map ? {for (final e in j.entries) '${e.key}': e.value} : <String, Object?>{};
  }

  Future<void> _write(String name, Object? json) async {
    _mem[name] = json;
    final d = await dir;
    if (d == null) return;
    final f = File('${d.path}/$name');
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(json), flush: true);
    await tmp.rename(f.path);
  }

  /// Leer, cambiar y escribir un archivo sin pisar otra escritura a la vez.
  Future<void> _update(String name, void Function(Map<String, Object?> map) change) {
    final next = _queue.then((_) async {
      final m = await _readMap(name);
      change(m);
      await _write(name, m);
    });
    _queue = next.catchError((Object _) {});
    return next;
  }

  // ─────────────────────────────────────────────────── Versiones ──

  List<WaybackRelease>? _releases;
  DateTime? _releasesAt;

  /// Las versiones válidas del config, de la más nueva a la más antigua.
  static List<WaybackRelease> parseConfig(Object? j) {
    if (j is! Map) return const [];
    final out = [for (final e in j.entries) ?WaybackRelease.fromConfig('${e.key}', e.value)];
    out.sort((a, b) {
      final c = b.date.compareTo(a.date);
      return c != 0 ? c : b.number.compareTo(a.number);
    });
    return out;
  }

  /// Todas las versiones (el config se baja como mucho una vez por semana;
  /// sin red, vale el guardado aunque sea viejo).
  Future<List<WaybackRelease>> releases() async {
    final now = _now();
    final mem = _releases, memAt = _releasesAt;
    if (mem != null && memAt != null && now.difference(memAt) < refreshEvery) return mem;
    final disk = await _read('config.json');
    final at = disk is Map ? DateTime.tryParse('${disk['at']}') : null;
    final data = disk is Map ? disk['data'] : null;
    if (at != null && now.difference(at) < refreshEvery) {
      final r = parseConfig(data);
      if (r.isNotEmpty) {
        _releasesAt = at;
        return _releases = r;
      }
    }
    try {
      final j = await net.json(Uri.parse(configUrl));
      final r = parseConfig(j);
      if (r.isEmpty) throw const WaybackError('La lista de versiones de Wayback llegó vacía.');
      await _write('config.json', {'at': now.toUtc().toIso8601String(), 'data': j});
      _releasesAt = now;
      return _releases = r;
    } on Exception {
      final old = parseConfig(data);
      if (old.isNotEmpty) return _releases = old;
      rethrow;
    }
  }

  /// tilemap de una versión en una tesela (fila y columna).
  static Uri tilemapUri(int release, int z, int row, int col) => Uri.parse('$serviceUrl/tilemap/$release/$z/$row/$col');

  static int? _first(Object? v) {
    if (v is! List || v.isEmpty) return null;
    final x = v.first;
    return x is num ? x.toInt() : int.tryParse('$x');
  }

  /// Las versiones con cambio local en un punto y zoom, de la más nueva a la
  /// más antigua (getWaybackItemsWithLocalChanges de wayback-core).
  Future<List<WaybackRelease>> withLocalChanges(double lat, double lon, {int? zoom}) async {
    final z = zoom ?? this.zoom;
    final all = await releases();
    if (all.isEmpty) return const [];
    final (col, row) = WebMercator.tile(lat, lon, z);
    final byNumber = {for (final r in all) r.number: r};
    final index = {for (var i = 0; i < all.length; i++) all[i].number: i};
    final found = <_Candidate>[];
    int? next = all.first.number;
    var guard = 0;
    while (next != null && guard++ <= all.length) {
      final j = await net.json(tilemapUri(next, z, row, col));
      if (j is! Map) throw const WaybackError('Respuesta del tilemap de Wayback ilegible.');
      // data[0]: hay cambio local; select[0]: la versión que lo trajo;
      // size[0]: bytes de la tesela de esa versión.
      if ((_first(j['data']) ?? 0) == 0) break;
      final selected = _first(j['select']) ?? next;
      final r = byNumber[selected];
      if (r != null && !found.any((c) => c.release.number == selected)) {
        found.add(_Candidate(r, _first(j['size']) ?? 0));
      }
      final i = index[selected];
      next = i == null || i + 1 >= all.length ? null : all[i + 1].number;
    }
    final kept = await _dedupe(found, z, col, row);
    kept.sort((a, b) {
      final c = b.date.compareTo(a.date);
      return c != 0 ? c : b.number.compareTo(a.number);
    });
    return kept;
  }

  /// Quita las versiones repetidas: seguidas con el mismo tamaño de tesela y
  /// los mismos bytes (se queda la más antigua de cada grupo). Hasta el zoom
  /// 11 no se quita nada, como en wayback-core.
  Future<List<WaybackRelease>> _dedupe(List<_Candidate> found, int z, int col, int row) async {
    if (found.length <= 1 || z <= 11) return [for (final c in found) c.release];
    final groups = <List<_Candidate>>[];
    for (final c in found) {
      if (groups.isEmpty || groups.last.last.size != c.size) {
        groups.add([c]);
      } else {
        groups.last.add(c);
      }
    }
    final out = <WaybackRelease>[];
    for (final g in groups) {
      if (g.length == 1) {
        out.add(g.first.release);
      } else {
        out.addAll(await _dedupeGroup([for (final c in g) c.release], z, col, row));
      }
    }
    return out;
  }

  /// Un grupo del mismo tamaño (de la más nueva a la más antigua): si la
  /// primera y la última son iguales, todas lo son; si no, se comparan una a
  /// una desde la más antigua.
  Future<List<WaybackRelease>> _dedupeGroup(List<WaybackRelease> g, int z, int col, int row) async {
    final oldest = g.last;
    if (sizeOnly) return [oldest];
    final data = <int, Uint8List>{
      g.first.number: await _tileBytes(g.first, z, col, row),
      oldest.number: await _tileBytes(oldest, z, col, row),
    };
    if (_same(data[g.first.number]!, data[oldest.number]!)) return [oldest];
    for (final r in g) {
      data[r.number] ??= await _tileBytes(r, z, col, row);
    }
    final kept = <WaybackRelease>[];
    for (final r in g.reversed) {
      if (kept.isEmpty || !_same(data[kept.last.number]!, data[r.number]!)) kept.add(r);
    }
    return kept;
  }

  /// Bytes de una tesela; vacío si falla (como en wayback-core).
  Future<Uint8List> _tileBytes(WaybackRelease r, int z, int x, int y) async {
    try {
      return await net.bytes(Uri.parse(r.tileUrl(z, x, y)), accept: 'image/*');
    } on Exception {
      return Uint8List(0);
    }
  }

  static bool _same(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  // ─────────────────────────────────────────────────── Metadatos ──

  /// Capa del servicio de metadatos para un zoom: 0 es el 23 y 13 el 10.
  static int metadataLayer(int zoom) {
    final id = 23 - zoom;
    return id < 0 ? 0 : (id > 13 ? 13 : id);
  }

  static Uri metadataUri(WaybackRelease r, double lat, double lon, int zoom) =>
      Uri.parse('${r.metadataUrl}/${metadataLayer(zoom)}/query').replace(
        queryParameters: {
          'f': 'json',
          'where': '1=1',
          'geometry': '${lon.toStringAsFixed(6)},${lat.toStringAsFixed(6)}',
          'geometryType': 'esriGeometryPoint',
          'inSR': '4326',
          'spatialRel': 'esriSpatialRelIntersects',
          'outFields': 'SRC_DATE2,SRC_DATE,NICE_DESC,SRC_DESC,SAMP_RES,SRC_ACC',
          'returnGeometry': 'false',
        },
      );

  /// Fecha de captura, proveedor, sensor, resolución y precisión de la
  /// imagen que se ve en un punto en una versión.
  Future<WaybackMeta?> metadata(WaybackRelease r, double lat, double lon, {int? zoom}) async =>
      WaybackMeta.fromQuery(await net.json(metadataUri(r, lat, lon, zoom ?? this.zoom)));

  // ─────────────────────────────────────────────────── Historial ──

  /// El historial guardado de un sitio (sin red).
  Future<WaybackHistory?> cachedHistory(String siteId) async =>
      WaybackHistory.fromJson((await _readMap('history.json'))[siteId]);

  /// Las versiones con cambio local en el centro del sitio, cada una con su
  /// fecha real de captura, fuente y resolución. Como mucho una consulta por
  /// sitio a la semana; sin red, vale lo guardado.
  Future<WaybackHistory> historyFor(ImintSite site) async {
    if (!allowed(site)) throw const WaybackError(notAllowed);
    final old = await cachedHistory(site.id);
    final now = _now();
    if (old != null && old.zoom == zoom && now.difference(old.at) < refreshEvery) return old;
    try {
      final rels = await withLocalChanges(site.lat, site.lon);
      // Los metadatos de una versión en un punto no cambian: se reutilizan.
      final known = <int, WaybackMeta>{
        for (final v in old?.versions ?? const <WaybackVersion>[])
          if (v.meta case final m?) v.release.number: m,
      };
      final metas = List<WaybackMeta?>.filled(rels.length, null);
      for (var i = 0; i < rels.length; i += 4) {
        await Future.wait([
          for (var k = i; k < math.min(i + 4, rels.length); k++)
            _metaFor(rels[k], site, known).then((m) => metas[k] = m),
        ]);
      }
      final h = WaybackHistory(
        siteId: site.id,
        at: now,
        zoom: zoom,
        versions: [for (var i = 0; i < rels.length; i++) WaybackVersion(release: rels[i], meta: metas[i])],
      );
      await _update('history.json', (m) => m[site.id] = h.toJson());
      return h;
    } on Exception {
      if (old != null) return old;
      rethrow;
    }
  }

  Future<WaybackMeta?> _metaFor(WaybackRelease r, ImintSite site, Map<int, WaybackMeta> known) async {
    final k = known[r.number];
    if (k != null) return k;
    try {
      return await metadata(r, site.lat, site.lon);
    } on Exception {
      return null; // sin metadatos: se enseña la fecha del mosaico
    }
  }

  // ──────────────────────────────────────────────────── Recortes ──

  /// Id estable de un recorte.
  static String imageId(String siteId, int release, WaybackWindow w) =>
      'wayback-$siteId-$release-z${w.z}-${sha1.convert(utf8.encode(w.key)).toString().substring(0, 8)}';

  /// El recorte ya guardado, si lo hay (sin red).
  Future<VhrImage?> cachedCrop(ImintSite site, WaybackRelease release, VhrAoi aoi, {int zoom = maxZoom}) async {
    final d = await dir;
    if (d == null) return null;
    final id = imageId(site.id, release.number, WaybackWindow.fit(aoi, zoom, maxTiles: maxTiles));
    return _cachedImage(File('${d.path}/$id.jpg'), File('${d.path}/$id.json'));
  }

  Future<VhrImage?> _cachedImage(File jpg, File card) async {
    try {
      if (!await jpg.exists() || !await card.exists()) return null;
      return VhrImage.fromJson(jsonDecode(await card.readAsString()));
    } on Exception {
      return null;
    }
  }

  /// Monta y recorta las teselas del recuadro (zoom 17–18, como mucho
  /// [maxTiles] teselas) de una versión y lo guarda como JPEG en la carpeta
  /// privada. La imagen sale lista para pedir recuadros (VhrDetectRequest).
  ///
  /// [meta] es el metadato de la versión si ya se tiene; si no, se consulta
  /// en el centro del recorte.
  Future<VhrImage> crop(ImintSite site, WaybackRelease release, VhrAoi aoi, {int zoom = maxZoom, WaybackMeta? meta}) async {
    if (!allowed(site)) throw const WaybackError(notAllowed);
    final w = WaybackWindow.fit(aoi, zoom, maxTiles: maxTiles);
    final d = await dir;
    if (d == null) throw const WaybackError('No hay carpeta privada donde guardar el recorte.');
    final id = imageId(site.id, release.number, w);
    final jpg = File('${d.path}/$id.jpg');
    final card = File('${d.path}/$id.json');
    final cached = await _cachedImage(jpg, card);
    if (cached != null) return cached;

    final box = w.aoi;
    var m = meta;
    if (m == null) {
      try {
        m = await metadata(release, (box.north + box.south) / 2, (box.west + box.east) / 2, zoom: w.z);
      } on Exception {
        m = null; // sin metadatos: fecha del mosaico
      }
    }

    final tiles = w.tiles;
    final data = List<Uint8List?>.filled(tiles.length, null);
    var next = 0;
    Future<void> worker() async {
      while (next < tiles.length) {
        final i = next++;
        final (x, y) = tiles[i];
        try {
          data[i] = await net.bytes(Uri.parse(release.tileUrl(w.z, x, y)), accept: 'image/*');
        } on Exception {
          data[i] = null;
        }
      }
    }

    await Future.wait([for (var k = 0; k < 6; k++) worker()]);
    final missing = data.where((b) => b == null || b.isEmpty).length;
    if (missing * 2 > tiles.length) {
      throw WaybackError('No se pudieron bajar las teselas de Wayback ($missing de ${tiles.length}).');
    }
    final parts = [for (var i = 0; i < tiles.length; i++) (tiles[i].$1, tiles[i].$2, data[i])];
    final bytes = isolate ? await _composeElsewhere(w, parts) : composeJpeg(w, parts);
    await jpg.writeAsBytes(bytes, flush: true);

    final from = m == null || m.provider.isEmpty ? 'desconocida' : m.provider;
    final dated = m?.capturedAt != null;
    final res = m?.resolutionM;
    final image = VhrImage(
      id: id,
      siteId: site.id,
      candidateId: 'wayback:${release.number}',
      provider: dated ? '$provider (fuente: $from)' : '$provider (fuente: $from; fecha del mosaico, no de la imagen)',
      sensor: m?.source ?? '',
      capturedAt: m?.capturedAt ?? release.date,
      // La del metadato, salvo que el recorte sea más grueso (zoom 17 a
      // estas latitudes: unos 0,6 m por píxel).
      gsdM: res == null ? w.metersPerPixel : math.max(res, w.metersPerPixel),
      path: jpg.path,
      width: w.width,
      height: w.height,
      aoi: box,
      credit: credit,
      license: license,
    );
    await card.writeAsString(jsonEncode(image.toJson()), flush: true);
    return image;
  }

  static Future<Uint8List> _composeElsewhere(WaybackWindow w, List<(int, int, Uint8List?)> parts) =>
      Isolate.run(() => composeJpeg(w, parts));

  /// Pega las teselas en un mosaico, lo recorta a la ventana y lo codifica
  /// en JPEG. Las teselas que faltan quedan en gris oscuro.
  static Uint8List composeJpeg(WaybackWindow w, List<(int, int, Uint8List?)> parts, {int quality = 88}) {
    const t = WaybackWindow.tile;
    final mosaic = img.Image(width: w.cols * t, height: w.rows * t);
    img.fill(mosaic, color: img.ColorRgb8(28, 28, 28));
    for (final (x, y, b) in parts) {
      if (b == null || b.isEmpty) continue;
      img.Image? tile;
      try {
        tile = img.decodeImage(b);
      } catch (_) {
        tile = null; // tesela ilegible: se queda el gris
      }
      if (tile == null) continue;
      img.compositeImage(
        mosaic,
        tile,
        dstX: (x - w.x0) * t,
        dstY: (y - w.y0) * t,
        dstW: t,
        dstH: t,
        blend: img.BlendMode.direct,
      );
    }
    final out = img.copyCrop(mosaic, x: w.left - w.x0 * t, y: w.top - w.y0 * t, width: w.width, height: w.height);
    return img.encodeJpg(out, quality: quality);
  }

  // ─────────────────────────────────────────────────── Recuadros ──

  /// El análisis guardado de un recorte.
  Future<VhrAnalysis?> analysisFor(String imageId) async =>
      VhrAnalysis.fromJson((await _readMap('analyses.json'))[imageId]);

  Future<void> saveAnalysis(VhrAnalysis a) => _update('analyses.json', (m) => m[a.imageId] = a.toJson());
}

class _Candidate {
  const _Candidate(this.release, this.size);
  final WaybackRelease release;
  final int size;
}
