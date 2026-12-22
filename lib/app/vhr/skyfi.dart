/// Cliente de la API de SkyFi (marketplace de imágenes de satélite) con la
/// clave del usuario, y la fuente de pago del centro de alta resolución.
///
/// SkyFi es opcional y de pago: sin clave no se usa, y el centro solo pide
/// una imagen de pago con un VhrBuy (la confirmación en pantalla) y dentro
/// del tope mensual que pone el usuario.
///
/// Especificación: https://app.skyfi.com/platform-api/openapi.json
/// (comprobada el 22-12-2026). La clave va en la cabecera `X-Skyfi-Api-Key`
/// y solo a app.skyfi.com: los enlaces firmados de descarga se piden sin ella.
///
/// Lo que se usa:
///  - `POST /archives` (búsqueda; AOI en WKT) y `GET /archives?page=`
///    (páginas, con el `nextPage` de la respuesta);
///  - `GET /archives/{archive_id}` (detalle y precio al día);
///  - `POST /order-archive/validate` (precio exacto en centavos sin pedir) y
///    `POST /order-archive` (pedido, con `deliveryDriver` «NONE»: sin cubo S3
///    ni GS, se baja por la API);
///  - `GET /orders/{order_id}` (estado e historial) y `GET /orders` (lista);
///  - `GET /orders/{order_id}/{deliverable_type}` con `view-ready`, `cog` o
///    `image` (redirige al enlace firmado).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';

import '../../core/imint.dart';
import '../../core/vhr.dart';
import '../keys/user_keys.dart';
import 'geotiff.dart';
import 'vhr_service.dart';

/// Respuesta HTTP: estado, cuerpo (texto) y la cabecera Location si redirige.
typedef SkyfiReply = ({int status, String body, String? location});

/// El transporte HTTP. Se inyecta en las pruebas.
abstract class SkyfiHttp {
  /// Una petición con cuerpo JSON opcional. No sigue redirecciones.
  Future<SkyfiReply> send(String method, Uri url, Map<String, String> headers, [String? body]);

  /// Un GET que guarda el cuerpo en [to] si la respuesta es 200 (en otro caso
  /// no escribe nada y devuelve el estado, el cuerpo y la redirección).
  Future<SkyfiReply> fetch(
    Uri url,
    Map<String, String> headers,
    File to, {
    bool follow = false,
    int maxBytes = SkyfiClient.maxDownloadBytes,
  });
}

/// Un error de SkyFi, ya explicado en español (sin la clave).
class SkyfiException implements Exception {
  const SkyfiException(this.status, this.message);

  /// Estado HTTP (0 si no llegó a haber respuesta).
  final int status;
  final String message;

  @override
  String toString() => message;
}

/// La búsqueda en el archivo (GetArchivesRequest).
class SkyfiSearch {
  const SkyfiSearch({
    required this.aoi,
    this.from,
    this.to,
    this.maxCloudPercent,
    this.maxOffNadir,
    this.resolutions,
    this.productTypes,
    this.providers,
    this.openData,
    this.pageSize = 100,
  });

  /// Polígono WKT (convexo, menos de 500 vértices).
  final String aoi;
  final DateTime? from;
  final DateTime? to;
  final double? maxCloudPercent;
  final double? maxOffNadir;

  /// Categorías de SkyFi («VERY HIGH», «CM 30», «SPOT»…).
  final List<String>? resolutions;

  /// «DAY», «MULTISPECTRAL», «SAR»…
  final List<String>? productTypes;
  final List<String>? providers;

  /// true: solo datos abiertos; null: todo.
  final bool? openData;
  final int pageSize;

  SkyfiSearch copyWith({DateTime? from, bool? openData}) => SkyfiSearch(
    aoi: aoi,
    from: from ?? this.from,
    to: to,
    maxCloudPercent: maxCloudPercent,
    maxOffNadir: maxOffNadir,
    resolutions: resolutions,
    productTypes: productTypes,
    providers: providers,
    openData: openData ?? this.openData,
    pageSize: pageSize,
  );

  Map<String, Object?> toJson() => {
    'aoi': aoi,
    'fromDate': ?SkyfiClient.date(from),
    'toDate': ?SkyfiClient.date(to),
    'maxCloudCoveragePercent': ?maxCloudPercent,
    'maxOffNadirAngle': ?maxOffNadir,
    'resolutions': ?resolutions,
    'productTypes': ?productTypes,
    'providers': ?providers,
    'openData': ?openData,
    'pageSize': pageSize,
  };
}

/// Una imagen del archivo (Archive o ArchiveResponse).
class SkyfiArchive {
  const SkyfiArchive({
    required this.archiveId,
    required this.provider,
    required this.capturedAt,
    this.identifier = '',
    this.constellation = '',
    this.productType = '',
    this.resolution = '',
    this.platformResolutionCm = 0,
    this.gsd = 0,
    this.cloudPercent,
    this.offNadir,
    this.footprint = '',
    this.minSqKm = 0,
    this.maxSqKm = 0,
    this.pricePerKm2 = 0,
    this.priceFullScene = 0,
    this.fullSceneOnly = false,
    this.openData = false,
    this.totalAreaKm2 = 0,
    this.deliveryHours = 12,
    this.thumbnails = const {},
    this.overlapRatio,
  });

  final String archiveId;
  final String identifier;

  /// Valor de ApiProvider («VANTOR», «SATELLOGIC», «UMBRA»…).
  final String provider;
  final String constellation;
  final String productType;
  final String resolution;
  final double platformResolutionCm;
  final double gsd;
  final DateTime capturedAt;
  final double? cloudPercent;
  final double? offNadir;

  /// Contorno en WKT.
  final String footprint;
  final double minSqKm;
  final double maxSqKm;

  /// USD por km² y por la escena entera.
  final double pricePerKm2;
  final double priceFullScene;
  final bool fullSceneOnly;
  final bool openData;
  final double totalAreaKm2;
  final double deliveryHours;

  /// Miniaturas por tamaño («200x200» → URL).
  final Map<String, String> thumbnails;
  final double? overlapRatio;

  bool get sar => productType == 'SAR';

  /// Metros por píxel. La especificación no da la unidad de «gsd»: se toma en
  /// metros salvo que, comparado con la resolución nominal (en cm), salga
  /// claramente en centímetros.
  double get gsdM {
    final nominal = platformResolutionCm / 100;
    if (gsd > 0) {
      if (nominal > 0 && gsd / nominal > 20) return gsd / 100;
      return gsd;
    }
    return nominal;
  }

  /// La miniatura más grande.
  String? get thumbnail {
    String? best;
    var size = -1;
    for (final MapEntry(:key, :value) in thumbnails.entries) {
      final n = int.tryParse(RegExp(r'\d+').firstMatch(key)?.group(0) ?? '') ?? 0;
      if (n > size) {
        size = n;
        best = value;
      }
    }
    return best;
  }

  static SkyfiArchive? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['archiveId'];
    final at = DateTime.tryParse('${j['captureTimestamp']}');
    if (id is! String || id.isEmpty || at == null) return null;
    double num0(String k) => (j[k] as num?)?.toDouble() ?? 0;
    final thumbs = j['thumbnailUrls'];
    return SkyfiArchive(
      archiveId: id,
      identifier: '${j['identifier'] ?? ''}',
      provider: '${j['provider'] ?? ''}',
      constellation: '${j['constellation'] ?? ''}',
      productType: '${j['productType'] ?? ''}',
      resolution: '${j['resolution'] ?? ''}',
      platformResolutionCm: num0('platformResolution'),
      gsd: num0('gsd'),
      capturedAt: at.toUtc(),
      cloudPercent: (j['cloudCoveragePercent'] as num?)?.toDouble(),
      offNadir: (j['offNadirAngle'] as num?)?.toDouble(),
      footprint: '${j['footprint'] ?? ''}',
      minSqKm: num0('minSqKm'),
      maxSqKm: num0('maxSqKm'),
      pricePerKm2: num0('priceForOneSquareKm'),
      priceFullScene: num0('priceFullScene'),
      fullSceneOnly: j['fullSceneOnly'] == true,
      openData: j['openData'] == true,
      totalAreaKm2: num0('totalAreaSquareKm'),
      deliveryHours: (j['deliveryTimeHours'] as num?)?.toDouble() ?? 12,
      thumbnails: thumbs is Map
          ? {
              for (final MapEntry(:key, :value) in thumbs.entries)
                if (value is String && value.isNotEmpty) '$key': value,
            }
          : const {},
      overlapRatio: (j['overlapRatio'] as num?)?.toDouble(),
    );
  }

  /// La candidata que se enseña al usuario.
  VhrCandidate toCandidate() {
    final label = SkyfiClient.providerLabel(provider);
    final perKm2 = openData
        ? 0.0
        : (fullSceneOnly && totalAreaKm2 > 0 ? priceFullScene / totalAreaKm2 : pricePerKm2);
    final min = fullSceneOnly && totalAreaKm2 > 0 ? totalAreaKm2 : minSqKm;
    return VhrCandidate(
      id: archiveId,
      provider: label,
      sensor: constellation.isNotEmpty ? constellation : productType,
      capturedAt: capturedAt,
      gsdM: double.parse(gsdM.toStringAsFixed(3)),
      cloud: sar || cloudPercent == null ? null : (cloudPercent! / 100).clamp(0.0, 1.0),
      offNadir: offNadir,
      pricePerKm2: perKm2,
      minKm2: min > 0 ? min : null,
      openData: openData,
      sar: sar,
      thumbnail: thumbnail,
      footprint: SkyfiClient.parseWkt(footprint),
      license: SkyfiClient.licenseFor(label, openData: openData),
    );
  }
}

/// Una página de resultados (GetArchivesResponse).
class SkyfiPage {
  const SkyfiPage({required this.archives, this.nextPage});
  final List<SkyfiArchive> archives;
  final String? nextPage;

  static SkyfiPage fromJson(Object? j) {
    if (j is! Map) return const SkyfiPage(archives: []);
    final next = j['nextPage'] ?? j['next_page'];
    return SkyfiPage(
      archives: [for (final a in (j['archives'] as List? ?? const [])) ?SkyfiArchive.fromJson(a)],
      nextPage: next is String && next.isNotEmpty ? next : null,
    );
  }
}

/// El pedido de una imagen de archivo (ArchiveOrderRequest).
class SkyfiOrderRequest {
  const SkyfiOrderRequest({required this.aoi, required this.archiveId, this.label = 'Centinela', this.metadata});

  /// Polígono WKT de lo que se compra.
  final String aoi;
  final String archiveId;
  final String label;
  final Map<String, Object?>? metadata;

  Map<String, Object?> toJson() => {
    'aoi': aoi,
    'archiveId': archiveId,
    // Sin cubo propio (S3, GS, Azure): el producto se baja por la API.
    'deliveryDriver': 'NONE',
    'label': label,
    'orderLabel': label,
    'metadata': ?metadata,
  };
}

/// La validación de un pedido (OrderValidationResponse).
class SkyfiValidation {
  const SkyfiValidation({required this.estimatedCostCents, required this.provider, required this.aoiSqkm});
  final int estimatedCostCents;
  final String provider;
  final double aoiSqkm;

  double get usd => estimatedCostCents / 100;

  static SkyfiValidation? fromJson(Object? j) {
    if (j is! Map || j['estimatedCostCents'] is! num) return null;
    return SkyfiValidation(
      estimatedCostCents: (j['estimatedCostCents'] as num).round(),
      provider: '${j['provider'] ?? ''}',
      aoiSqkm: (j['aoiSqkm'] as num?)?.toDouble() ?? 0,
    );
  }
}

/// Un paso del historial de un pedido (DeliveryEventInfo).
typedef SkyfiEvent = ({String status, DateTime? at, String? message});

/// Un pedido de archivo (ArchiveOrderResponse o ArchiveOrderInfoResponse).
class SkyfiOrder {
  const SkyfiOrder({
    required this.id,
    required this.status,
    this.orderId = '',
    this.itemId = '',
    this.archiveId = '',
    this.orderCostCents,
    this.aoiSqkm = 0,
    this.createdAt,
    this.events = const [],
    this.downloads = const {},
  });

  final String id;
  final String orderId;
  final String itemId;
  final String archiveId;

  /// Valor de DeliveryStatus («CREATED», «PROVIDER_PENDING»…).
  final String status;

  /// Lo que cobra SkyFi, en centavos de USD.
  final int? orderCostCents;
  final double aoiSqkm;
  final DateTime? createdAt;
  final List<SkyfiEvent> events;

  /// Enlaces de descarga que trae la respuesta (image, payload, cog,
  /// view-ready), si los hay.
  final Map<String, String> downloads;

  /// El id con el que se consulta el pedido.
  String get key => orderId.isNotEmpty ? orderId : id;

  static const failures = {'PAYMENT_FAILED', 'PLATFORM_FAILED', 'PROVIDER_FAILED', 'PROCESSING_FAILED', 'DELIVERY_FAILED'};

  /// Estados con el producto ya hecho (con «NONE» no hay cubo al que entregar:
  /// se intenta bajar en cuanto está procesado).
  static const deliverable = {'PROCESSING_COMPLETE', 'DELIVERY_PENDING', 'DELIVERY_COMPLETED'};

  bool get failed => failures.contains(status);
  bool get done => deliverable.contains(status);

  /// El último mensaje del historial, si lo hay.
  String? get lastMessage {
    for (final e in events.reversed) {
      final m = e.message?.trim();
      if (m != null && m.isNotEmpty) return m;
    }
    return null;
  }

  static SkyfiOrder? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = '${j['id'] ?? ''}';
    final orderId = '${j['orderId'] ?? ''}';
    if (id.isEmpty && orderId.isEmpty) return null;
    String? s(String k) => j[k] is String && (j[k] as String).isNotEmpty ? j[k] as String : null;
    return SkyfiOrder(
      id: id,
      orderId: orderId,
      itemId: '${j['itemId'] ?? ''}',
      archiveId: '${j['archiveId'] ?? ''}',
      status: '${j['status'] ?? ''}',
      orderCostCents: (j['orderCost'] as num?)?.round(),
      aoiSqkm: (j['aoiSqkm'] as num?)?.toDouble() ?? 0,
      createdAt: DateTime.tryParse('${j['createdAt'] ?? ''}')?.toUtc(),
      events: [
        for (final e in (j['events'] as List? ?? const []))
          if (e is Map)
            (
              status: '${e['status'] ?? ''}',
              at: DateTime.tryParse('${e['timestamp'] ?? ''}')?.toUtc(),
              message: e['message'] is String ? e['message'] as String : null,
            ),
      ],
      downloads: {
        'image': ?s('downloadImageUrl'),
        'payload': ?s('downloadPayloadUrl'),
        'cog': ?s('downloadCogUrl'),
        'view-ready': ?s('downloadViewReadyCogUrl'),
      },
    );
  }
}

/// El cliente. Nunca escribe la clave en un mensaje ni en un registro.
class SkyfiClient {
  SkyfiClient({required this.key, SkyfiHttp? http, Uri? base, Future<void> Function(Duration)? sleep})
    : http = http ?? const IoSkyfiHttp(),
      base = base ?? defaultBase,
      _sleep = sleep ?? Future<void>.delayed;

  static final defaultBase = Uri.parse('https://app.skyfi.com/platform-api');

  /// Lo que se baja primero: el COG de 8 bits en color (ligero y listo para
  /// enseñar), luego el COG completo y por último la imagen.
  static const deliverables = ['view-ready', 'cog', 'image'];

  /// Tope de bytes de una descarga.
  static const maxDownloadBytes = 1500 * 1024 * 1024;

  final String key;
  final SkyfiHttp http;
  final Uri base;
  final Future<void> Function(Duration) _sleep;

  Map<String, String> get _headers => {'X-Skyfi-Api-Key': key, 'accept': 'application/json'};

  Uri _url(String path, [Map<String, String>? query]) =>
      base.replace(path: '${base.path}$path', queryParameters: query);

  /// Petición JSON con reintento ante el límite de 5 por segundo (429).
  Future<Object?> _call(String method, Uri url, [Object? body]) async {
    final headers = {..._headers, if (body != null) 'content-type': 'application/json'};
    final text = body == null ? null : jsonEncode(body);
    for (var attempt = 0; ; attempt++) {
      final SkyfiReply r;
      try {
        r = await http.send(method, url, headers, text).timeout(const Duration(seconds: 60));
      } on TimeoutException {
        throw const SkyfiException(0, 'SkyFi tardó demasiado en contestar.');
      } on SkyfiException {
        rethrow;
      } catch (e) {
        throw SkyfiException(0, 'No se pudo hablar con SkyFi: ${scrub('$e', key)}');
      }
      if (r.status == 429 && attempt < 3) {
        await _sleep(Duration(milliseconds: 300 * (1 << attempt)));
        continue;
      }
      if (r.status < 200 || r.status >= 300) throw error(r.status, r.body, key);
      if (r.body.trim().isEmpty) return null;
      try {
        return jsonDecode(r.body);
      } catch (_) {
        throw const SkyfiException(0, 'SkyFi devolvió algo que no es JSON.');
      }
    }
  }

  /// Busca en el archivo, con hasta [maxPages] páginas.
  Future<List<SkyfiArchive>> search(SkyfiSearch q, {int maxPages = 3}) async {
    var page = SkyfiPage.fromJson(await _call('POST', _url('/archives'), q.toJson()));
    final out = [...page.archives];
    for (var i = 1; i < maxPages; i++) {
      final next = nextPageUrl(page.nextPage);
      if (next == null) break;
      // Las páginas comparten el límite de 5 por segundo: una detrás de otra.
      page = SkyfiPage.fromJson(await _call('GET', next));
      out.addAll(page.archives);
    }
    return out;
  }

  /// La URL de la página siguiente: la especificación da un código para
  /// `GET /archives?page=`; si llega una URL entera, solo se sigue en SkyFi.
  Uri? nextPageUrl(String? next) {
    if (next == null || next.isEmpty) return null;
    if (next.startsWith('http://') || next.startsWith('https://')) {
      final u = Uri.tryParse(next);
      return u != null && u.host == base.host && u.scheme == 'https' ? u : null;
    }
    if (next.startsWith('/')) {
      final u = Uri.tryParse(next);
      if (u == null) return null;
      final path = u.path.startsWith(base.path) ? u.path : '${base.path}${u.path}';
      return base.replace(path: path, query: u.hasQuery ? u.query : null);
    }
    return _url('/archives', {'page': next});
  }

  /// El detalle de una imagen del archivo, con su precio al día.
  Future<SkyfiArchive> archive(String id) async {
    final a = SkyfiArchive.fromJson(await _call('GET', _url('/archives/${Uri.encodeComponent(id)}')));
    if (a == null) throw const SkyfiException(0, 'SkyFi no devolvió los datos de la imagen.');
    return a;
  }

  /// El precio exacto de un pedido sin hacerlo. null si SkyFi no tiene esta
  /// comprobación (404 o 405); los demás errores son los mismos del pedido.
  Future<SkyfiValidation?> validate(SkyfiOrderRequest r) async {
    try {
      return SkyfiValidation.fromJson(await _call('POST', _url('/order-archive/validate'), r.toJson()));
    } on SkyfiException catch (e) {
      if (e.status == 404 || e.status == 405) return null;
      rethrow;
    }
  }

  /// Hace el pedido (cobra). Solo lo llama el servicio tras confirmar.
  Future<SkyfiOrder> order(SkyfiOrderRequest r) async {
    final o = SkyfiOrder.fromJson(await _call('POST', _url('/order-archive'), r.toJson()));
    if (o == null) throw const SkyfiException(0, 'SkyFi no devolvió el pedido.');
    return o;
  }

  /// Estado e historial de un pedido.
  Future<SkyfiOrder> status(String orderId) async {
    final o = SkyfiOrder.fromJson(await _call('GET', _url('/orders/${Uri.encodeComponent(orderId)}')));
    if (o == null) throw const SkyfiException(0, 'SkyFi no devolvió el estado del pedido.');
    return o;
  }

  /// Los últimos pedidos de archivo de la cuenta.
  Future<List<SkyfiOrder>> orders({int pageSize = 25}) async {
    final j = await _call('GET', _url('/orders', {'orderType': 'ARCHIVE', 'pageNumber': '0', 'pageSize': '$pageSize'}));
    final list = j is Map ? j['orders'] : null;
    return [for (final o in (list is List ? list : const [])) ?SkyfiOrder.fromJson(o)];
  }

  /// Baja el producto de un pedido a [to]. Pide a SkyFi el enlace de cada
  /// tipo de [types] por orden y sigue la redirección al enlace firmado sin la
  /// clave. Devuelve el tipo bajado.
  Future<String> download(String orderId, File to, {List<String> types = deliverables}) async {
    SkyfiException? last;
    for (final t in types) {
      final url = _url('/orders/${Uri.encodeComponent(orderId)}/$t');
      final SkyfiReply r;
      try {
        r = await http.fetch(url, _headers, to, maxBytes: maxDownloadBytes);
      } on SkyfiException {
        rethrow;
      } catch (e) {
        throw SkyfiException(0, 'No se pudo bajar la imagen: ${scrub('$e', key)}');
      }
      if (r.status == 200) return t;
      final loc = r.location;
      if (r.status >= 300 && r.status < 400 && loc != null && loc.isNotEmpty) {
        final target = url.resolve(loc);
        if (target.scheme != 'https') {
          last = const SkyfiException(0, 'SkyFi dio un enlace de descarga sin cifrar: no se usa.');
          continue;
        }
        final SkyfiReply r2;
        try {
          r2 = await http.fetch(
            target,
            target.host == base.host ? _headers : const {},
            to,
            follow: true,
            maxBytes: maxDownloadBytes,
          );
        } on SkyfiException {
          rethrow;
        } catch (e) {
          throw SkyfiException(0, 'No se pudo bajar la imagen: ${scrub('$e', key)}');
        }
        if (r2.status == 200) return t;
        last = SkyfiException(r2.status, 'El enlace de descarga respondió ${r2.status}.');
        continue;
      }
      last = error(r.status, r.body, key);
      if (r.status == 401) break;
    }
    throw last ?? const SkyfiException(0, 'SkyFi no dio ningún enlace de descarga.');
  }

  // ─────────────────────────────────────────────────────────── Ayudas ──

  /// Fecha como la pide SkyFi: «YYYY-MM-DDTHH:MM:SS+00:00» en UTC.
  static String? date(DateTime? t) {
    if (t == null) return null;
    final u = t.toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${u.year.toString().padLeft(4, '0')}-${two(u.month)}-${two(u.day)}T'
        '${two(u.hour)}:${two(u.minute)}:${two(u.second)}+00:00';
  }

  static String _n(double v) => v.toStringAsFixed(6);

  /// El recuadro como polígono WKT (lon lat, en sentido antihorario y cerrado).
  static String wkt(VhrAoi a) {
    final pts = [(a.west, a.south), (a.east, a.south), (a.east, a.north), (a.west, a.north), (a.west, a.south)];
    return 'POLYGON ((${[for (final (x, y) in pts) '${_n(x)} ${_n(y)}'].join(', ')}))';
  }

  /// Un polígono GeoJSON (Polygon, o Feature con uno) en WKT; null si no lo es.
  static String? wktFromGeoJson(Object? g) {
    if (g is Map && g['type'] == 'Feature') return wktFromGeoJson(g['geometry']);
    if (g is! Map || g['type'] != 'Polygon') return null;
    final rings = g['coordinates'];
    if (rings is! List || rings.isEmpty || rings.first is! List) return null;
    final ring = [
      for (final p in rings.first as List)
        if (p is List && p.length >= 2 && p[0] is num && p[1] is num) ((p[0] as num).toDouble(), (p[1] as num).toDouble()),
    ];
    if (ring.length < 3) return null;
    if (ring.first != ring.last) ring.add(ring.first);
    return 'POLYGON ((${[for (final (x, y) in ring) '${_n(x)} ${_n(y)}'].join(', ')}))';
  }

  /// El primer anillo de un POLYGON o MULTIPOLYGON en WKT, como pares (lat, lon).
  static List<(double, double)> parseWkt(String wkt) {
    final start = wkt.indexOf('((');
    if (start < 0) return const [];
    var i = start;
    while (i < wkt.length && wkt[i] == '(') {
      i++;
    }
    final end = wkt.indexOf(')', i);
    if (end < 0) return const [];
    final out = <(double, double)>[];
    for (final pair in wkt.substring(i, end).split(',')) {
      final nums = pair.trim().split(RegExp(r'\s+'));
      if (nums.length < 2) continue;
      final x = double.tryParse(nums[0]), y = double.tryParse(nums[1]);
      if (x == null || y == null) continue;
      out.add((y, x));
    }
    return out;
  }

  /// Nombre del proveedor para enseñar y para el crédito.
  static String providerLabel(String p) => switch (p) {
    'VANTOR' => 'Vantor',
    'SATELLOGIC' => 'Satellogic',
    'UMBRA' => 'Umbra',
    'PLANET' => 'Planet',
    'BLACKSKY' => 'BlackSky',
    'ICEYE_US' => 'ICEYE',
    'SIIS' => 'SI Imaging Services',
    'GEOSAT' => 'Geosat',
    'NSL' => 'Near Space Labs',
    'URBAN_SKY' => 'Urban Sky',
    'VEXCEL' => 'Vexcel',
    'IMPRO' => 'Impro',
    'SATVU' => 'SatVu',
    'CONSTELLR' => 'constellr',
    'SENTINEL1_CREODIAS' => 'Copernicus Sentinel-1',
    'SENTINEL2' || 'SENTINEL2_CREODIAS' => 'Copernicus Sentinel-2',
    '' => 'SkyFi',
    _ => p.length > 1 ? '${p[0]}${p.substring(1).toLowerCase().replaceAll('_', ' ')}' : p,
  };

  /// La licencia: CC BY 4.0 en los datos abiertos; la del pedido en el resto.
  static String licenseFor(String provider, {required bool openData}) {
    if (openData) return provider.startsWith('Copernicus') ? 'Licencia libre de Copernicus' : 'CC BY 4.0';
    return 'Comercial ($provider vía SkyFi): la del pedido, para uso del comprador';
  }

  /// La línea de crédito que hay que enseñar con la imagen.
  static String creditFor(VhrCandidate c) {
    if (c.openData) {
      return c.provider.startsWith('Copernicus')
          ? 'Contiene datos de Copernicus Sentinel ${c.capturedAt.year}'
          : '${c.provider}, CC BY 4.0';
    }
    return 'Imagen © ${c.provider} ${c.capturedAt.toUtc().year}';
  }

  /// Quita la clave de un texto y lo acorta.
  static String scrub(String s, String key) {
    final t = key.isEmpty ? s : s.replaceAll(key, '•••');
    return t.length > 200 ? '${t.substring(0, 200)}…' : t;
  }

  /// El error de SkyFi en español («detail» de BadRequestResponse o de
  /// HTTPValidationError).
  static SkyfiException error(int status, String body, String key) {
    var detail = '';
    try {
      final j = jsonDecode(body);
      final d = j is Map ? j['detail'] : null;
      if (d is String) {
        detail = d;
      } else if (d is List) {
        detail = [for (final e in d) if (e is Map && e['msg'] != null) '${e['msg']}'].join('; ');
      }
    } catch (_) {
      detail = body.trim();
    }
    detail = scrub(detail, key);
    final why = detail.isEmpty ? '' : ': $detail';
    final msg = switch (status) {
      401 => 'SkyFi no acepta la clave (401). Revísala en «Fuentes y claves».',
      402 => 'SkyFi no puede cobrar el pedido (402)$why. Revisa el método de pago de tu cuenta.',
      403 => 'SkyFi no lo permite (403)$why. Para Vantor hay que aceptar antes su licencia (EULA) en la web de SkyFi.',
      404 => 'No está en SkyFi (404)$why.',
      422 => 'SkyFi rechaza la petición (422)$why.',
      429 => 'Demasiadas peticiones a SkyFi (429): se reintentará más tarde.',
      >= 500 => 'SkyFi no responde ahora ($status).',
      _ => 'SkyFi respondió $status$why.',
    };
    return SkyfiException(status, msg);
  }
}

/// El transporte real con dart:io.
class IoSkyfiHttp implements SkyfiHttp {
  const IoSkyfiHttp();

  static const _utf8 = Utf8Decoder(allowMalformed: true);

  @override
  Future<SkyfiReply> send(String method, Uri url, Map<String, String> headers, [String? body]) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.openUrl(method, url);
      req.followRedirects = false;
      headers.forEach(req.headers.set);
      if (body != null) req.add(utf8.encode(body));
      final res = await req.close();
      final text = await res.transform(_utf8).join();
      return (status: res.statusCode, body: text, location: res.headers.value(HttpHeaders.locationHeader));
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<SkyfiReply> fetch(
    Uri url,
    Map<String, String> headers,
    File to, {
    bool follow = false,
    int maxBytes = SkyfiClient.maxDownloadBytes,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.getUrl(url);
      req.followRedirects = follow;
      req.maxRedirects = 5;
      headers.forEach(req.headers.set);
      final res = await req.close();
      if (res.statusCode != 200) {
        final text = await res.transform(_utf8).join();
        return (
          status: res.statusCode,
          body: text.length > 2000 ? text.substring(0, 2000) : text,
          location: res.headers.value(HttpHeaders.locationHeader),
        );
      }
      final sink = to.openWrite();
      var n = 0;
      try {
        await for (final chunk in res.timeout(const Duration(minutes: 2))) {
          n += chunk.length;
          if (n > maxBytes) throw const SkyfiException(0, 'La descarga pasa del tope de tamaño: se corta.');
          sink.add(chunk);
        }
      } finally {
        await sink.close();
      }
      return (status: 200, body: '', location: null);
    } finally {
      client.close(force: true);
    }
  }
}

// ─────────────────────────────────────────────────────────── Fuente ──

/// SkyFi como fuente del centro de alta resolución: solo activa con la
/// clave del usuario. Busca en el archivo alrededor del sitio, da el precio
/// exacto, hace el pedido (solo cuando el centro se lo pide tras un VhrBuy),
/// lo sigue, lo baja y lo recorta al recuadro con el lector de GeoTIFF.
class SkyfiSource extends VhrOrderSource {
  SkyfiSource({
    UserKeys? keys,
    this.http,
    this.base,
    Future<Directory?> Function()? dir,
    DateTime Function()? clock,
    Future<void> Function(Duration)? sleep,
    this.isolate = true,
    this.maxGsdM = 1.2,
    this.maxCloud = 0.4,
    this.searchKm = 1.0,
    this.lookBack = const Duration(days: 365),
  }) : keys = keys ?? UserKeys(),
       _dirFn = dir ?? VhrService.defaultDir,
       _now = clock ?? DateTime.now,
       _sleep = sleep ?? Future<void>.delayed;

  final UserKeys keys;

  /// Transporte y dirección de la API (las pruebas ponen los suyos).
  final SkyfiHttp? http;
  final Uri? base;
  final Future<Directory?> Function() _dirFn;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _sleep;

  /// Recortar en otro hilo (las pruebas lo hacen en el mismo).
  final bool isolate;

  /// Solo alta resolución: como mucho estos metros por píxel.
  final double maxGsdM;

  /// Ópticas con más nubes que esto (0–1) no se enseñan.
  final double maxCloud;

  /// Lado del recuadro de búsqueda alrededor del centro del sitio, en km.
  final double searchKm;

  /// Hasta cuándo atrás se busca.
  final Duration lookBack;

  @override
  String get id => 'skyfi';

  @override
  String get name => 'SkyFi';

  Future<String> _key() async => (await keys.get(UserKeySpecs.skyfi))?.trim() ?? '';

  @override
  Future<bool> ready() async => (await _key()).isNotEmpty;

  Future<SkyfiClient> _client() async {
    final k = await _key();
    if (k.isEmpty) throw const SkyfiException(401, 'Falta la clave de SkyFi (Fuentes y claves).');
    return SkyfiClient(key: k, http: http, base: base, sleep: _sleep);
  }

  /// Si una imagen del archivo vale para el catálogo.
  bool keep(SkyfiArchive a) {
    final g = a.gsdM;
    if (g <= 0 || g > maxGsdM) return false;
    final cl = a.cloudPercent;
    return a.sar || cl == null || cl / 100 <= maxCloud;
  }

  @override
  Future<List<VhrCandidate>> search(ImintSite site) async {
    if (!await ready()) return const [];
    final now = _now();
    final found = await (await _client()).search(
      SkyfiSearch(aoi: SkyfiClient.wkt(VhrAoi.around(site.lat, site.lon, searchKm)), from: now.subtract(lookBack), to: now),
      maxPages: 2,
    );
    return [
      for (final a in found)
        if (keep(a)) a.toCandidate(),
    ];
  }

  SkyfiOrderRequest _request(VhrCandidate c, VhrAoi aoi) => SkyfiOrderRequest(aoi: SkyfiClient.wkt(aoi), archiveId: c.id);

  @override
  Future<double?> quote(VhrCandidate candidate, VhrAoi aoi) async =>
      (await (await _client()).validate(_request(candidate, aoi)))?.usd;

  @override
  Future<VhrOrderTicket> order(VhrCandidate candidate, VhrAoi aoi) async =>
      ticket(await (await _client()).order(_request(candidate, aoi)));

  @override
  Future<VhrOrderTicket> check(String orderId) async => ticket(await (await _client()).status(orderId));

  /// El pedido de SkyFi en el idioma del centro.
  static VhrOrderTicket ticket(SkyfiOrder o) {
    final cents = o.orderCostCents;
    return VhrOrderTicket(
      orderId: o.key,
      status: statusOf(o.status),
      costUsd: cents == null ? null : cents / 100,
      note: o.lastMessage,
      done: o.done,
      failed: o.failed,
    );
  }

  /// DeliveryStatus de SkyFi a los estados del contrato.
  static String statusOf(String s) {
    if (SkyfiOrder.failures.contains(s)) return VhrService.failed;
    if (s.isEmpty || s == 'CREATED' || s == 'STARTED') return VhrService.ordered;
    return VhrService.processing;
  }

  static String _safe(String s) {
    final t = s.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return t.length > 60 ? t.substring(0, 60) : t;
  }

  /// Id estable del recorte de una imagen en un recuadro.
  static String imageId(VhrCandidate c, VhrAoi aoi) =>
      'skyfi-${_safe(c.id)}-${sha1.convert(utf8.encode(jsonEncode(aoi.toJson()))).toString().substring(0, 8)}';

  @override
  Future<VhrImage> collect(VhrOrderTicket ticket, VhrCandidate candidate, VhrAoi aoi) async {
    final client = await _client();
    final d = await _dirFn();
    if (d == null) throw const SkyfiException(0, 'No hay carpeta privada donde guardar la imagen.');
    final tmp = Directory('${d.path}/tmp');
    final images = Directory('${d.path}/images');
    await tmp.create(recursive: true);
    await images.create(recursive: true);
    final tif = File('${tmp.path}/skyfi-${_safe(ticket.orderId)}.tif');
    final id = imageId(candidate, aoi);
    final jpg = File('${images.path}/$id.jpg');
    try {
      await client.download(ticket.orderId, tif);
      final r = isolate
          ? await GeoTiff.cropFile(tif.path, aoi, jpg.path)
          : GeoTiff.cropFileSync(tif.path, aoi, jpg.path);
      return VhrImage(
        id: id,
        siteId: '',
        candidateId: 'skyfi:${candidate.id}',
        provider: candidate.provider,
        sensor: candidate.sensor,
        capturedAt: candidate.capturedAt,
        gsdM: math.max(candidate.gsdM, r.metersPerPixel),
        path: jpg.path,
        width: r.width,
        height: r.height,
        aoi: aoi,
        credit: SkyfiClient.creditFor(candidate),
        license: candidate.license,
        costUsd: ticket.costUsd ?? 0.0,
        openData: candidate.openData,
        sar: candidate.sar,
      );
    } finally {
      // El original no se guarda (se puede volver a bajar desde SkyFi).
      try {
        if (await tif.exists()) await tif.delete();
      } on FileSystemException {
        // Se borrará con la carpeta temporal.
      }
    }
  }

  /// Solo datos abiertos (gratis): pide, espera y baja. Las imágenes de pago
  /// van siempre por el centro, con VhrBuy y tope.
  @override
  Future<VhrImage> fetch(VhrCandidate candidate, VhrAoi aoi) async {
    if (!candidate.openData) {
      throw const SkyfiException(0, 'Las imágenes de pago de SkyFi solo se piden desde el centro, con confirmación y tope.');
    }
    final price = await quote(candidate, aoi);
    if (price != null && price > 0.005) throw SkyfiException(0, 'SkyFi pide ${VhrService.money(price)}: no se pide.');
    var t = await order(candidate, aoi);
    for (var i = 0; !t.done; i++) {
      if (t.failed) throw SkyfiException(0, t.note ?? 'El pedido falló en SkyFi.');
      if (i >= 90) throw const SkyfiException(0, 'SkyFi tarda demasiado: el pedido sigue en tu cuenta.');
      await _sleep(const Duration(seconds: 20));
      t = await check(t.orderId);
    }
    return collect(t, candidate, aoi);
  }
}
