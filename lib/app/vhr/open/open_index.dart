/// El índice de escenas abiertas de alta resolución (Umbra, Capella y
/// Satellogic EarthView, todas CC BY 4.0) que tocan los sitios del Vigía.
///
/// Lo genera cada semana tool/open_vhr_index.py en GitHub Actions y lo
/// publica en la Release «indices» del repositorio (open_vhr.json y la misma
/// copia comprimida, open_vhr.json.gz). La app lo baja como mucho una vez
/// por semana y lo guarda en su carpeta privada
/// (getApplicationSupportDirectory()/vhr/open).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:path_provider/path_provider.dart';

import '../../../core/imint.dart';
import '../../../core/vhr.dart';
import '../../../modules/watch/net.dart';

class OpenVhrError implements Exception {
  const OpenVhrError(this.message);
  final String message;

  @override
  String toString() => message;
}

// ──────────────────────────────────────────────────────────── Fuentes ──

/// Los tres programas de datos abiertos, con su licencia y la línea de
/// crédito que hay que enseñar junto a cada imagen.
enum OpenVhrProgram {
  umbra(
    provider: 'Umbra',
    label: 'Umbra Open Data',
    credit: 'Contains Umbra open data, licensed under CC BY 4.0',
    sar: true,
    about: 'Radar (SAR) de 16 cm a 1 m; ve de noche y con nubes.',
  ),
  capella(
    provider: 'Capella Space',
    label: 'Capella Open Data',
    credit: 'Contains Capella Space open data, licensed under CC BY 4.0',
    sar: true,
    about: 'Radar (SAR) de unos 50 cm a 1 m; ve de noche y con nubes.',
  ),
  earthview(
    provider: 'Satellogic',
    label: 'Satellogic EarthView',
    credit: 'Contains Satellogic EarthView open data, licensed under CC BY 4.0',
    sar: false,
    about: 'Óptico en color de 1 m (julio–diciembre de 2022), en chips de 384 × 384 m.',
  );

  const OpenVhrProgram({
    required this.provider,
    required this.label,
    required this.credit,
    required this.sar,
    required this.about,
  });

  final String provider;
  final String label;

  /// Línea de crédito obligatoria (CC BY 4.0 pide atribución).
  final String credit;
  final bool sar;
  final String about;

  static const license = 'CC BY 4.0';
  static const licenseUrl = 'https://creativecommons.org/licenses/by/4.0/';

  static OpenVhrProgram? byName(Object? name) => values.where((p) => p.name == name).firstOrNull;

  /// El programa de un id de candidata («umbra:…», «capella:…», «earthview:…»).
  static OpenVhrProgram? ofId(String id) => byName(id.split(':').first);
}

// ──────────────────────────────────────────────────────────── Escenas ──

/// Un sitio que toca una escena.
class OpenVhrSiteRef {
  const OpenVhrSiteRef({required this.id, required this.km, this.inBox = false, this.side = ''});
  final String id;

  /// Distancia del centro del sitio a la escena (0 si cae dentro).
  final double km;

  /// true si la escena toca el recuadro del sitio.
  final bool inBox;

  /// russia, belarus o nato.
  final String side;

  Map<String, Object?> toJson() => {'id': id, 'km': km, if (inBox) 'inBox': true, if (side.isNotEmpty) 'side': side};

  static OpenVhrSiteRef? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String) return null;
    return OpenVhrSiteRef(
      id: j['id'] as String,
      km: (j['km'] as num?)?.toDouble() ?? 0,
      inBox: j['inBox'] == true,
      side: '${j['side'] ?? ''}',
    );
  }
}

/// Una escena del índice.
class OpenVhrScene {
  const OpenVhrScene({
    required this.id,
    required this.program,
    required this.capturedAt,
    required this.gsdM,
    required this.bbox,
    required this.asset,
    required this.item,
    required this.license,
    required this.credit,
    this.sensor = '',
    this.footprint = const [],
    this.thumb,
    this.sites = const [],
    this.epsg,
  });

  /// «umbra:…», «capella:…» o «earthview:…».
  final String id;
  final OpenVhrProgram program;
  final DateTime capturedAt;
  final double gsdM;

  /// Recuadro (sur, oeste, norte, este).
  final VhrAoi bbox;

  /// Contorno: pares (lat, lon).
  final List<(double, double)> footprint;

  /// El GeoTIFF que se lee por rangos (GEC de Umbra, GEO de Capella, VISUAL
  /// de EarthView).
  final String asset;

  /// El JSON de la escena (Item STAC).
  final String item;
  final String license;
  final String credit;
  final String sensor;
  final String? thumb;
  final List<OpenVhrSiteRef> sites;
  final int? epsg;

  bool get sar => program.sar;

  /// La pasada (para agrupar los chips de EarthView): fecha, hora y satélite.
  String get pass {
    final rest = id.substring(id.indexOf(':') + 1);
    if (program != OpenVhrProgram.earthview) return rest;
    final m = RegExp(r'^(\d{8}_\d{6}_[A-Za-z0-9]+)_').firstMatch(rest);
    return m?.group(1) ?? rest;
  }

  OpenVhrSiteRef? siteRef(String siteId) => sites.where((s) => s.id == siteId).firstOrNull;

  /// true si la escena toca el recuadro.
  bool touches(VhrAoi a) => !(bbox.west > a.east || bbox.east < a.west || bbox.south > a.north || bbox.north < a.south);

  /// Distancia aproximada (km) del centro de la escena a un punto.
  double kmTo(double lat, double lon) {
    final clat = (bbox.south + bbox.north) / 2, clon = (bbox.west + bbox.east) / 2;
    final dx = (clon - lon) * 111.32 * math.cos(lat * math.pi / 180), dy = (clat - lat) * 110.574;
    return math.sqrt(dx * dx + dy * dy);
  }

  OpenVhrCandidate toCandidate({String? siteId}) => OpenVhrCandidate(
    id: id,
    provider: program.provider,
    sensor: sensor,
    capturedAt: capturedAt,
    gsdM: gsdM,
    sar: sar,
    thumbnail: thumb,
    footprint: footprint,
    license: license,
    credit: credit,
    program: program,
    asset: asset,
    item: item,
    siteId: siteId,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'source': program.name,
    'provider': program.provider,
    'sensor': sensor,
    'sar': sar,
    'at': capturedAt.toUtc().toIso8601String(),
    'gsd': gsdM,
    'bbox': [bbox.west, bbox.south, bbox.east, bbox.north],
    'fp': [for (final (a, b) in footprint) [a, b]],
    'asset': asset,
    'item': item,
    'thumb': ?thumb,
    'license': license,
    'credit': credit,
    'epsg': ?epsg,
    'sites': [for (final s in sites) s.toJson()],
  };

  /// Una escena del índice; null si le falta algo o sus URL no son de los
  /// buckets de datos abiertos.
  static OpenVhrScene? fromJson(Object? j) {
    if (j is! Map) return null;
    final program = OpenVhrProgram.byName(j['source']);
    final at = DateTime.tryParse('${j['at']}');
    final Object? id = j['id'], asset = j['asset'], b = j['bbox'];
    if (program == null || at == null || id is! String || asset is! String || b is! List || b.length != 4) return null;
    if (!id.startsWith('${program.name}:') || !OpenVhrIndex.trusted(asset)) return null;
    if (b.any((v) => v is! num)) return null;
    final item = '${j['item'] ?? ''}';
    final Object? thumb = j['thumb'], credit = j['credit'], license = j['license'];
    return OpenVhrScene(
      id: id,
      program: program,
      capturedAt: at.toUtc(),
      gsdM: (j['gsd'] as num?)?.toDouble() ?? 1,
      bbox: VhrAoi(
        west: (b[0] as num).toDouble(),
        south: (b[1] as num).toDouble(),
        east: (b[2] as num).toDouble(),
        north: (b[3] as num).toDouble(),
      ),
      footprint: [
        for (final p in (j['fp'] as List? ?? const []))
          if (p is List && p.length >= 2 && p[0] is num && p[1] is num) ((p[0] as num).toDouble(), (p[1] as num).toDouble()),
      ],
      asset: asset,
      item: OpenVhrIndex.trusted(item) ? item : '',
      thumb: thumb is String && OpenVhrIndex.trusted(thumb) ? thumb : null,
      license: license is String && license.trim().isNotEmpty ? license : OpenVhrProgram.license,
      credit: credit is String && credit.trim().isNotEmpty ? credit : program.credit,
      sensor: '${j['sensor'] ?? ''}',
      sites: [for (final s in (j['sites'] as List? ?? const [])) ?OpenVhrSiteRef.fromJson(s)],
      epsg: (j['epsg'] as num?)?.toInt(),
    );
  }
}

/// Una candidata de datos abiertos: lo de VhrCandidate más el crédito, el
/// GeoTIFF y el JSON de la escena.
class OpenVhrCandidate extends VhrCandidate {
  const OpenVhrCandidate({
    required super.id,
    required super.provider,
    required super.capturedAt,
    required super.gsdM,
    required this.credit,
    required this.program,
    required this.asset,
    required this.item,
    super.sensor,
    super.sar,
    super.thumbnail,
    super.footprint,
    super.license,
    this.siteId,
  }) : super(openData: true);

  /// Línea de crédito obligatoria.
  final String credit;
  final OpenVhrProgram program;
  final String asset;
  final String item;

  /// El sitio para el que se buscó.
  final String? siteId;

  @override
  Map<String, Object?> toJson() => {
    ...super.toJson(),
    'credit': credit,
    'program': program.name,
    'asset': asset,
    'item': item,
    'site': ?siteId,
  };

  static OpenVhrCandidate? fromJson(Object? j) {
    final c = VhrCandidate.fromJson(j);
    if (c == null || j is! Map) return null;
    final program = OpenVhrProgram.byName(j['program']) ?? OpenVhrProgram.ofId(c.id);
    final Object? asset = j['asset'];
    if (program == null || asset is! String || !OpenVhrIndex.trusted(asset)) return null;
    return OpenVhrCandidate(
      id: c.id,
      provider: c.provider,
      capturedAt: c.capturedAt,
      gsdM: c.gsdM,
      credit: '${j['credit'] ?? program.credit}',
      program: program,
      asset: asset,
      item: '${j['item'] ?? ''}',
      sensor: c.sensor,
      sar: c.sar,
      thumbnail: c.thumbnail,
      footprint: c.footprint,
      license: c.license.isEmpty ? OpenVhrProgram.license : c.license,
      siteId: j['site'] as String?,
    );
  }
}

/// El índice ya leído.
class OpenVhrCatalog {
  const OpenVhrCatalog({required this.generated, required this.scenes, this.radiusKm = 25});

  /// Cuándo lo generó la CI.
  final DateTime generated;
  final double radiusKm;

  /// De la más nueva a la más antigua.
  final List<OpenVhrScene> scenes;

  OpenVhrScene? byId(String id) => scenes.where((s) => s.id == id).firstOrNull;

  /// Las escenas a menos de [radiusKm] del sitio (según el índice).
  List<OpenVhrScene> near(String siteId) => [
    for (final s in scenes)
      if (s.siteRef(siteId) != null) s,
  ];

  /// Las escenas que tocan el recuadro del sitio (las que sirven para él).
  List<OpenVhrScene> forSite(ImintSite site) {
    final (s, w, n, e) = site.box;
    final box = VhrAoi(south: s, west: w, north: n, east: e);
    return [
      for (final sc in scenes)
        if (sc.siteRef(site.id)?.inBox ?? sc.touches(box)) sc,
    ];
  }

  static OpenVhrCatalog parse(Object? j) {
    if (j is! Map || j['version'] != 1 || j['scenes'] is! List) {
      throw const OpenVhrError('El índice de datos abiertos no tiene el formato esperado.');
    }
    final scenes = [for (final s in j['scenes'] as List) ?OpenVhrScene.fromJson(s)]
      ..sort((a, b) => b.capturedAt.compareTo(a.capturedAt));
    return OpenVhrCatalog(
      generated: DateTime.tryParse('${j['generated']}') ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      radiusKm: (j['radiusKm'] as num?)?.toDouble() ?? 25,
      scenes: scenes,
    );
  }

  static OpenVhrCatalog parseText(String text) => parse(jsonDecode(text));
}

// ──────────────────────────────────────────────────────────── Cliente ──

/// Baja el índice de la Release «indices» como mucho una vez por semana y lo
/// guarda en la carpeta privada. Sin red, vale el guardado aunque sea viejo.
class OpenVhrIndex {
  OpenVhrIndex({WatchNet? net, Future<Directory?> Function()? dir, DateTime Function()? clock, this.isolate = true})
    : net = net ?? HttpWatchNet(),
      _dirFn = dir ?? defaultDir,
      _now = clock ?? DateTime.now;

  static const url = 'https://github.com/UserAsl-ctrll/centinela/releases/download/indices/open_vhr.json';

  /// La misma copia comprimida (unas 10 veces menos datos).
  static const gzUrl = '$url.gz';
  static const refreshEvery = Duration(days: 7);

  static const _file = 'open_vhr.json';
  static const _stamp = 'open_vhr.at';

  final WatchNet net;
  final Future<Directory?> Function() _dirFn;
  final DateTime Function() _now;

  /// Leer el JSON en otro hilo (las pruebas lo hacen en el mismo).
  final bool isolate;

  /// Solo los GeoTIFF y JSON de los tres buckets públicos.
  static bool trusted(String url) => RegExp(
    r'^https://(umbra-open-data-catalog|capella-open-data|satellogic-earthview)\.s3(\.[a-z0-9-]+)?\.amazonaws\.com/',
  ).hasMatch(url);

  /// getApplicationSupportDirectory()/vhr/open (null sin disco: pruebas).
  static Future<Directory?> defaultDir() async {
    try {
      final d = Directory('${(await getApplicationSupportDirectory()).path}/vhr/open');
      await d.create(recursive: true);
      return d;
    } catch (_) {
      return null;
    }
  }

  Future<Directory?>? _dir;
  Future<Directory?> get dir => _dir ??= _dirFn();

  OpenVhrCatalog? _mem;
  DateTime? _memAt;
  Future<OpenVhrCatalog>? _loading;

  /// Cuándo se bajó el índice guardado.
  DateTime? get fetchedAt => _memAt;

  /// El índice (de memoria, del disco si es de esta semana, o de la red).
  Future<OpenVhrCatalog> load({bool force = false}) {
    final running = _loading;
    if (running != null) return running;
    final f = _load(force).whenComplete(() => _loading = null);
    return _loading = f;
  }

  Future<OpenVhrCatalog> _load(bool force) async {
    final now = _now();
    final mem = _mem, memAt = _memAt;
    if (!force && mem != null && memAt != null && now.difference(memAt) < refreshEvery) return mem;
    final (diskText, diskAt) = await _readDisk();
    if (!force && diskText != null && diskAt != null && now.difference(diskAt) < refreshEvery) {
      try {
        final c = await _parse(diskText);
        _mem = c;
        _memAt = diskAt;
        return c;
      } on Object {
        // Guardado ilegible: se vuelve a bajar.
      }
    }
    try {
      final text = await _download();
      final c = await _parse(text);
      await _writeDisk(text, now);
      _mem = c;
      _memAt = now;
      return c;
    } on Object {
      if (mem != null) return mem;
      if (diskText != null) {
        final c = await _parse(diskText);
        _mem = c;
        _memAt = diskAt ?? now;
        return c;
      }
      rethrow;
    }
  }

  /// El guardado, sin red (null si no hay).
  Future<OpenVhrCatalog?> cached() async {
    final mem = _mem;
    if (mem != null) return mem;
    final (text, at) = await _readDisk();
    if (text == null) return null;
    try {
      final c = await _parse(text);
      _mem = c;
      _memAt = at;
      return c;
    } on Object {
      return null;
    }
  }

  Future<String> _download() async {
    try {
      final gz = await net.bytes(Uri.parse(gzUrl), accept: 'application/octet-stream');
      return utf8.decode(gzip.decode(gz));
    } on Object {
      final b = await net.bytes(Uri.parse(url), accept: 'application/json');
      return utf8.decode(b);
    }
  }

  Future<OpenVhrCatalog> _parse(String text) =>
      isolate ? Isolate.run(() => OpenVhrCatalog.parseText(text)) : Future.value(OpenVhrCatalog.parseText(text));

  Future<(String?, DateTime?)> _readDisk() async {
    final d = await dir;
    if (d == null) return (null, null);
    try {
      final f = File('${d.path}/$_file');
      if (!await f.exists()) return (null, null);
      final s = File('${d.path}/$_stamp');
      final at = await s.exists() ? DateTime.tryParse((await s.readAsString()).trim()) : null;
      return (await f.readAsString(), at);
    } on Exception {
      return (null, null);
    }
  }

  Future<void> _writeDisk(String text, DateTime at) async {
    final d = await dir;
    if (d == null) return;
    final f = File('${d.path}/$_file');
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(text, flush: true);
    await tmp.rename(f.path);
    await File('${d.path}/$_stamp').writeAsString(at.toUtc().toIso8601String(), flush: true);
  }
}
