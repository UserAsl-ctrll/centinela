/// Alta resolución gratuita de los programas de datos abiertos (Umbra,
/// Capella y Satellogic EarthView, todos CC BY 4.0, uso comercial permitido
/// con atribución).
///
/// - search: las escenas del índice semanal (OpenVhrIndex) que tocan el
///   recuadro del sitio, de la más nueva a la más antigua. De EarthView, que
///   va en chips de 384 m, solo los chips de cada pasada más cercanos al
///   centro del sitio.
/// - fetch: lee por rangos HTTP (cog.dart) solo las teselas del recuadro y
///   del overview adecuado para unos 2048 px de lado; de EarthView, el chip
///   entero. El radar se pasa a dB y se estira por percentiles. El JPEG y su
///   ficha (VhrImage en JSON) se guardan en
///   getApplicationSupportDirectory()/vhr/open; el mismo recorte no se vuelve
///   a bajar.
///
/// Como el resto de la alta resolución, solo para sitios del lado ruso o
/// bielorruso.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;

import '../../../core/imint.dart';
import '../../../core/vhr.dart';
import '../../../modules/watch/net.dart';
import 'cog.dart';
import 'open_index.dart';
import 'source.dart';

class OpenVhr extends VhrSource {
  OpenVhr({
    WatchNet? net,
    OpenVhrIndex? index,
    Future<Directory?> Function()? dir,
    this.isolate = true,
    this.target = 2048,
    this.maxBytes = 48 * 1024 * 1024,
    this.chipsPerPass = 4,
    this.quality = 88,
  }) : net = net ?? HttpWatchNet(),
       _dirFn = dir ?? OpenVhrIndex.defaultDir,
       index = index ?? OpenVhrIndex(net: net, dir: dir);

  /// Quién publica los eventos de esta fuente.
  static const source = 'vhr_open';

  static const notAllowed =
      'La alta resolución solo se usa en sitios del lado ruso o bielorruso; este sitio se vigila a 10 m.';

  final WatchNet net;
  final OpenVhrIndex index;
  final Future<Directory?> Function() _dirFn;

  /// Descodificar en otro hilo (las pruebas lo hacen en el mismo).
  final bool isolate;

  /// Lado de la imagen de salida, en píxeles.
  final int target;

  /// Tope de datos por recorte.
  final int maxBytes;

  /// Chips de EarthView por pasada en search (los más cercanos al centro).
  final int chipsPerPass;
  final int quality;

  @override
  String get id => 'open';

  @override
  String get name => 'Datos abiertos (Umbra, Capella, Satellogic)';

  /// Las fuentes abiertas no cobran.
  bool get paid => false;

  /// Solo sitios del lado ruso o bielorruso (regla del contrato de alta
  /// resolución).
  static bool allowed(ImintSite s) => s.side == ImintSide.russia || s.side == ImintSide.belarus;

  static bool _allowedSide(String side) => side == ImintSide.russia.name || side == ImintSide.belarus.name;

  Future<Directory?>? _dir;
  Future<Directory?> get dir => _dir ??= _dirFn();

  /// El sitio de cada candidata devuelta por search (para fetch).
  final _siteOf = <String, ImintSite>{};

  // ───────────────────────────────────────────────────────── Buscar ──

  @override
  Future<List<VhrCandidate>> search(ImintSite site) async {
    if (!allowed(site)) return const [];
    final catalog = await index.load();
    final out = <OpenVhrCandidate>[];
    for (final sc in pick(catalog.forSite(site), site, chipsPerPass: chipsPerPass)) {
      out.add(sc.toCandidate(siteId: site.id));
      _siteOf[sc.id] = site;
    }
    return out;
  }

  /// Las escenas que se ofrecen para un sitio: todas las de radar y, de
  /// EarthView, los [chipsPerPass] chips de cada pasada más cercanos al
  /// centro. De la más nueva a la más antigua.
  static List<OpenVhrScene> pick(List<OpenVhrScene> scenes, ImintSite site, {int chipsPerPass = 4}) {
    final byPass = <String, List<OpenVhrScene>>{};
    final out = <OpenVhrScene>[];
    for (final sc in scenes) {
      if (sc.program == OpenVhrProgram.earthview) {
        byPass.putIfAbsent(sc.pass, () => []).add(sc);
      } else {
        out.add(sc);
      }
    }
    for (final chips in byPass.values) {
      chips.sort((a, b) => a.kmTo(site.lat, site.lon).compareTo(b.kmTo(site.lat, site.lon)));
      out.addAll(chips.take(chipsPerPass));
    }
    out.sort((a, b) {
      final c = b.capturedAt.compareTo(a.capturedAt);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
    return out;
  }

  // ───────────────────────────────────────────────────────── Recortar ──

  /// Id estable de un recorte.
  static String imageId(String siteId, String sceneId, VhrAoi? aoi) {
    final key = aoi == null
        ? '$sceneId|entera'
        : '$sceneId|${aoi.south.toStringAsFixed(5)},${aoi.west.toStringAsFixed(5)},'
              '${aoi.north.toStringAsFixed(5)},${aoi.east.toStringAsFixed(5)}';
    return 'open-$siteId-${sha1.convert(utf8.encode(key)).toString().substring(0, 12)}';
  }

  @override
  Future<VhrImage> fetch(VhrCandidate candidate, VhrAoi aoi) async {
    final scene = await _sceneOf(candidate);
    final site = _siteOf[candidate.id];
    final candSite = candidate is OpenVhrCandidate ? candidate.siteId : null;
    final siteId = site?.id ?? candSite ?? _nearestSite(scene)?.id ?? '';
    if (site != null) {
      if (!allowed(site)) throw const OpenVhrError(notAllowed);
    } else {
      final side = scene.siteRef(siteId)?.side ?? '';
      if (side.isNotEmpty && !_allowedSide(side)) throw const OpenVhrError(notAllowed);
    }

    final whole = scene.program == OpenVhrProgram.earthview;
    final d = await dir;
    if (d == null) throw const OpenVhrError('No hay carpeta privada donde guardar el recorte.');
    final id = imageId(siteId, scene.id, whole ? null : aoi);
    final jpg = File('${d.path}/$id.jpg');
    final card = File('${d.path}/$id.json');
    final cached = await _cachedImage(jpg, card);
    if (cached != null) return cached;

    final chunks = await _read(scene, whole ? null : aoi);
    final win = chunks.window;
    final sar = scene.sar;
    final q = quality;
    // Una vez bajado, el recorte se pinta en otro hilo.
    final (bytes, coverage) = isolate ? await _renderElsewhere(chunks, sar, q) : render(chunks, sar: sar, quality: q);
    if (coverage <= 0) throw OpenVhrError('${scene.program.label}: el recuadro no tiene datos en esta escena.');
    await jpg.writeAsBytes(bytes, flush: true);

    final image = VhrImage(
      id: id,
      siteId: siteId,
      candidateId: scene.id,
      provider: scene.program.provider,
      sensor: scene.sensor,
      capturedAt: scene.capturedAt,
      gsdM: math.max(scene.gsdM, win.metersPerPixel),
      path: jpg.path,
      width: win.outWidth,
      height: win.outHeight,
      aoi: win.aoi,
      credit: scene.credit,
      license: scene.license,
      openData: true,
      sar: sar,
    );
    await card.writeAsString(jsonEncode(image.toJson()), flush: true);
    return image;
  }

  /// Abre el GeoTIFF y baja las teselas del recuadro (o la imagen entera si
  /// aoi es null).
  Future<CogChunks> _read(OpenVhrScene scene, VhrAoi? aoi) async {
    try {
      final tiff = await GeoTiff.open(net, Uri.parse(scene.asset));
      final win = aoi == null ? tiff.whole(target: target) : tiff.window(aoi, target: target);
      return await tiff.fetch(win, maxBytes: maxBytes);
    } on CogError catch (e) {
      throw OpenVhrError('${scene.program.label}: $e');
    } on WatchNetError catch (e) {
      throw OpenVhrError('${scene.program.label}: no se pudo leer la imagen ($e).');
    }
  }

  static Future<(Uint8List, double)> _renderElsewhere(CogChunks chunks, bool sar, int quality) =>
      Isolate.run(() => render(chunks, sar: sar, quality: quality));

  /// Descodifica y pinta: JPEG y fracción del recorte con dato.
  static (Uint8List, double) render(CogChunks chunks, {required bool sar, int quality = 88}) {
    final raster = chunks.decode();
    final im = raster.toImage(sar: sar, high: sar ? 99 : 98);
    return (img.encodeJpg(im, quality: quality), raster.coverage);
  }

  Future<OpenVhrScene> _sceneOf(VhrCandidate c) async {
    if (c is OpenVhrCandidate) {
      if (!OpenVhrIndex.trusted(c.asset)) throw const OpenVhrError('URL de imagen no permitida.');
      final catalog = await index.cached();
      final known = catalog?.byId(c.id);
      if (known != null) return known;
      return OpenVhrScene(
        id: c.id,
        program: c.program,
        capturedAt: c.capturedAt,
        gsdM: c.gsdM,
        bbox: _bboxOf(c.footprint),
        footprint: c.footprint,
        asset: c.asset,
        item: c.item,
        license: c.license.isEmpty ? OpenVhrProgram.license : c.license,
        credit: c.credit,
        sensor: c.sensor,
        thumb: c.thumbnail,
      );
    }
    final scene = (await index.load()).byId(c.id);
    if (scene == null) throw OpenVhrError('La escena ${c.id} no está en el índice de datos abiertos.');
    return scene;
  }

  static VhrAoi _bboxOf(List<(double, double)> fp) {
    if (fp.isEmpty) return const VhrAoi(south: 0, west: 0, north: 0, east: 0);
    var s = 90.0, w = 180.0, n = -90.0, e = -180.0;
    for (final (lat, lon) in fp) {
      s = math.min(s, lat);
      n = math.max(n, lat);
      w = math.min(w, lon);
      e = math.max(e, lon);
    }
    return VhrAoi(south: s, west: w, north: n, east: e);
  }

  /// El sitio del índice más cercano al centro del recuadro.
  static OpenVhrSiteRef? _nearestSite(OpenVhrScene scene) {
    if (scene.sites.isEmpty) return null;
    final inBox = scene.sites.where((s) => s.inBox).toList();
    final list = inBox.isNotEmpty ? inBox : scene.sites;
    return list.reduce((a, b) => a.km <= b.km ? a : b);
  }

  Future<VhrImage?> _cachedImage(File jpg, File card) async {
    try {
      if (!await jpg.exists() || !await card.exists()) return null;
      return VhrImage.fromJson(jsonDecode(await card.readAsString()));
    } on Exception {
      return null;
    }
  }

  /// Los recortes guardados de un sitio (sin red).
  Future<List<VhrImage>> cachedImages(String siteId) async {
    final d = await dir;
    if (d == null) return const [];
    final out = <VhrImage>[];
    try {
      await for (final f in d.list()) {
        if (f is! File || !f.path.endsWith('.json') || !f.uri.pathSegments.last.startsWith('open-$siteId-')) continue;
        try {
          final i = VhrImage.fromJson(jsonDecode(await f.readAsString()));
          if (i != null && i.siteId == siteId && await File(i.path).exists()) out.add(i);
        } on Exception {
          continue;
        }
      }
    } on FileSystemException {
      return const [];
    }
    out.sort((a, b) => b.capturedAt.compareTo(a.capturedAt));
    return out;
  }
}
