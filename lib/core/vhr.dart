/// Alta resolución (VHR): imágenes submétricas que compra el usuario con su
/// propia cuenta de un marketplace (SkyFi), recuadros de detección que un
/// analista revisa, zonas activas e informe periódico para el cliente.
///
/// Reglas que este contrato fija:
///  - Nada se compra sin que el usuario lo pida o lo autorice con un tope
///    mensual que él pone (la compra automática viene apagada).
///  - La alta resolución solo se usa en sitios del lado ruso o bielorruso.
///    Los de la OTAN y los que el usuario añade se vigilan solo a 10 m.
///  - Cada imagen lleva su proveedor, su fecha y hora UTC, su resolución, su
///    licencia y la línea de crédito que hay que enseñar.
///  - Las detecciones son propuestas: cuentan en un informe para el cliente
///    solo cuando un analista las ha revisado.
library;

import 'dart:math' as math;

import 'events.dart';
import 'imint.dart';

// ─────────────────────────────────────────────────────────── Catálogo ──

/// Una imagen de archivo que se podría comprar.
class VhrCandidate {
  const VhrCandidate({
    required this.id,
    required this.provider,
    required this.capturedAt,
    required this.gsdM,
    this.sensor = '',
    this.cloud,
    this.offNadir,
    this.pricePerKm2,
    this.minKm2,
    this.openData = false,
    this.sar = false,
    this.thumbnail,
    this.footprint = const [],
    this.license = '',
  });

  /// Id del archivo en el marketplace.
  final String id;

  /// «Vantor», «Airbus», «Planet», «Satellogic», «Umbra»…
  final String provider;
  final String sensor;
  final DateTime capturedAt;

  /// Resolución en metros por píxel (0,3 = 30 cm).
  final double gsdM;

  /// Nubosidad 0–1, si la da el catálogo.
  final double? cloud;
  final double? offNadir;

  /// Precio en USD por km² y área mínima de compra.
  final double? pricePerKm2;
  final double? minKm2;

  /// Datos abiertos (gratis, normalmente CC BY 4.0).
  final bool openData;

  /// Radar (sirve de noche y con nubes).
  final bool sar;

  /// Miniatura gratuita del catálogo (URL), si la hay.
  final String? thumbnail;

  /// Contorno de la imagen: pares (lat, lon).
  final List<(double, double)> footprint;
  final String license;

  /// Precio estimado para un área (aplica el mínimo).
  double? priceFor(double km2) {
    final p = pricePerKm2;
    if (p == null) return null;
    final area = (minKm2 != null && km2 < minKm2!) ? minKm2! : km2;
    return p * area;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'provider': provider,
    'sensor': sensor,
    'at': capturedAt.toUtc().toIso8601String(),
    'gsd': gsdM,
    'cloud': ?cloud,
    'offNadir': ?offNadir,
    'price': ?pricePerKm2,
    'min': ?minKm2,
    if (openData) 'open': true,
    if (sar) 'sar': true,
    'thumb': ?thumbnail,
    if (footprint.isNotEmpty) 'fp': [for (final (a, b) in footprint) [a, b]],
    if (license.isNotEmpty) 'license': license,
  };

  static VhrCandidate? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse('${j['at']}');
    final gsd = (j['gsd'] as num?)?.toDouble();
    if (j['id'] is! String || at == null || gsd == null) return null;
    return VhrCandidate(
      id: j['id'] as String,
      provider: '${j['provider'] ?? ''}',
      sensor: '${j['sensor'] ?? ''}',
      capturedAt: at,
      gsdM: gsd,
      cloud: (j['cloud'] as num?)?.toDouble(),
      offNadir: (j['offNadir'] as num?)?.toDouble(),
      pricePerKm2: (j['price'] as num?)?.toDouble(),
      minKm2: (j['min'] as num?)?.toDouble(),
      openData: j['open'] == true,
      sar: j['sar'] == true,
      thumbnail: j['thumb'] as String?,
      footprint: [
        for (final p in (j['fp'] as List? ?? const []))
          if (p is List && p.length == 2 && p[0] is num && p[1] is num)
            ((p[0] as num).toDouble(), (p[1] as num).toDouble()),
      ],
      license: '${j['license'] ?? ''}',
    );
  }
}

/// El recuadro que se compra (normalmente 1–4 km² del sitio).
class VhrAoi {
  const VhrAoi({required this.south, required this.west, required this.north, required this.east});
  final double south, west, north, east;

  double get areaKm2 {
    const kmPerDeg = 111.32;
    final c = math.cos((south + north) / 2 * math.pi / 180);
    return (north - south) * kmPerDeg * (east - west) * kmPerDeg * c;
  }

  Map<String, Object?> toJson() => {'s': south, 'w': west, 'n': north, 'e': east};

  static VhrAoi? fromJson(Object? j) {
    if (j is! Map) return null;
    double? d(String k) => (j[k] as num?)?.toDouble();
    final s = d('s'), w = d('w'), n = d('n'), e = d('e');
    if (s == null || w == null || n == null || e == null) return null;
    return VhrAoi(south: s, west: w, north: n, east: e);
  }

  /// Recuadro centrado de [km] × [km].
  static VhrAoi around(double lat, double lon, double km) {
    const kmPerDeg = 111.32;
    final c = math.cos(lat * math.pi / 180);
    final dLat = km / 2 / kmPerDeg;
    final dLon = km / 2 / (kmPerDeg * (c < 0.05 ? 0.05 : c));
    return VhrAoi(south: lat - dLat, west: lon - dLon, north: lat + dLat, east: lon + dLon);
  }
}

// ──────────────────────────────────────────────────────────── Imágenes ──

/// Una imagen comprada (o abierta), ya recortada y guardada en el móvil.
class VhrImage {
  const VhrImage({
    required this.id,
    required this.siteId,
    required this.candidateId,
    required this.provider,
    required this.capturedAt,
    required this.gsdM,
    required this.path,
    required this.width,
    required this.height,
    required this.aoi,
    required this.credit,
    this.sensor = '',
    this.license = '',
    this.costUsd = 0,
    this.openData = false,
    this.sar = false,
  });
  final String id;
  final String siteId;
  final String candidateId;
  final String provider;
  final String sensor;
  final DateTime capturedAt;
  final double gsdM;

  /// PNG o JPEG local del recorte (en la carpeta privada de la app).
  final String path;
  final int width;
  final int height;

  /// Qué cubre el recorte.
  final VhrAoi aoi;

  /// Línea obligatoria, por ejemplo «Imagen © Vantor 2026».
  final String credit;
  final String license;
  final double costUsd;
  final bool openData;
  final bool sar;

  Map<String, Object?> toJson() => {
    'id': id,
    'site': siteId,
    'cand': candidateId,
    'provider': provider,
    'sensor': sensor,
    'at': capturedAt.toUtc().toIso8601String(),
    'gsd': gsdM,
    'path': path,
    'w': width,
    'h': height,
    'aoi': aoi.toJson(),
    'credit': credit,
    'license': license,
    'cost': costUsd,
    if (openData) 'open': true,
    if (sar) 'sar': true,
  };

  static VhrImage? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse('${j['at']}');
    final aoi = VhrAoi.fromJson(j['aoi']);
    if (j['id'] is! String || j['site'] is! String || j['path'] is! String || at == null || aoi == null) return null;
    return VhrImage(
      id: j['id'] as String,
      siteId: j['site'] as String,
      candidateId: '${j['cand'] ?? ''}',
      provider: '${j['provider'] ?? ''}',
      sensor: '${j['sensor'] ?? ''}',
      capturedAt: at,
      gsdM: (j['gsd'] as num?)?.toDouble() ?? 0,
      path: j['path'] as String,
      width: (j['w'] as num?)?.toInt() ?? 0,
      height: (j['h'] as num?)?.toInt() ?? 0,
      aoi: aoi,
      credit: '${j['credit'] ?? ''}',
      license: '${j['license'] ?? ''}',
      costUsd: (j['cost'] as num?)?.toDouble() ?? 0,
      openData: j['open'] == true,
      sar: j['sar'] == true,
    );
  }
}

// ─────────────────────────────────────────────────────────── Detección ──

enum VhrClass {
  fighter('Caza'),
  largeAircraft('Avión grande'),
  helicopter('Helicóptero'),
  vehicle('Vehículo'),
  armored('Blindado'),
  ship('Barco'),
  other('Otro');

  const VhrClass(this.label);
  final String label;
}

enum VhrBoxStatus {
  proposed('Propuesto'),
  confirmed('Confirmado'),
  rejected('Descartado');

  const VhrBoxStatus(this.label);
  final String label;
}

/// Un recuadro sobre la imagen, en coordenadas 0–1 (x, y = esquina
/// superior izquierda).
class VhrBox {
  const VhrBox({
    required this.id,
    required this.cls,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    this.conf = 0,
    this.by = '',
    this.status = VhrBoxStatus.proposed,
    this.note,
  });
  final String id;
  final VhrClass cls;
  final double x, y, w, h;
  final double conf;

  /// Quién lo propuso («gemini-…», «analista»…).
  final String by;
  final VhrBoxStatus status;

  /// Nota del analista (por ejemplo, «posible señuelo»).
  final String? note;

  VhrBox copyWith({VhrClass? cls, VhrBoxStatus? status, String? note}) => VhrBox(
    id: id,
    cls: cls ?? this.cls,
    x: x,
    y: y,
    w: w,
    h: h,
    conf: conf,
    by: by,
    status: status ?? this.status,
    note: note ?? this.note,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'cls': cls.name,
    'x': x,
    'y': y,
    'w': w,
    'h': h,
    'conf': conf,
    'by': by,
    'st': status.name,
    'note': ?note,
  };

  static VhrBox? fromJson(Object? j) {
    if (j is! Map) return null;
    final cls = VhrClass.values.where((c) => c.name == j['cls']).firstOrNull;
    final st = VhrBoxStatus.values.where((s) => s.name == j['st']).firstOrNull ?? VhrBoxStatus.proposed;
    double? d(String k) => (j[k] as num?)?.toDouble();
    final x = d('x'), y = d('y'), w = d('w'), h = d('h');
    if (j['id'] is! String || cls == null || x == null || y == null || w == null || h == null) return null;
    return VhrBox(
      id: j['id'] as String,
      cls: cls,
      x: x,
      y: y,
      w: w,
      h: h,
      conf: d('conf') ?? 0,
      by: '${j['by'] ?? ''}',
      status: st,
      note: j['note'] as String?,
    );
  }
}

/// Los recuadros de una imagen y si un analista los revisó.
class VhrAnalysis {
  const VhrAnalysis({
    required this.imageId,
    required this.boxes,
    required this.at,
    this.by = '',
    this.reviewed = false,
    this.note,
  });
  final String imageId;
  final List<VhrBox> boxes;
  final DateTime at;
  final String by;

  /// true cuando el analista lo dio por bueno.
  final bool reviewed;
  final String? note;

  /// Recuentos por clase (sin los descartados).
  Map<VhrClass, int> get counts {
    final out = <VhrClass, int>{};
    for (final b in boxes) {
      if (b.status == VhrBoxStatus.rejected) continue;
      out[b.cls] = (out[b.cls] ?? 0) + 1;
    }
    return out;
  }

  Map<String, Object?> toJson() => {
    'image': imageId,
    'boxes': [for (final b in boxes) b.toJson()],
    'at': at.toUtc().toIso8601String(),
    'by': by,
    if (reviewed) 'reviewed': true,
    'note': ?note,
  };

  static VhrAnalysis? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse('${j['at']}');
    if (j['image'] is! String || at == null) return null;
    return VhrAnalysis(
      imageId: j['image'] as String,
      boxes: [for (final b in (j['boxes'] as List? ?? const [])) ?VhrBox.fromJson(b)],
      at: at,
      by: '${j['by'] ?? ''}',
      reviewed: j['reviewed'] == true,
      note: j['note'] as String?,
    );
  }
}

// ─────────────────────────────────────────────────────── Zonas activas ──

/// Un sitio en seguimiento activo: más vueltas, búsqueda de alta resolución
/// y sitio fijo en cada informe.
class ImintActiveZone {
  const ImintActiveZone({required this.siteId, required this.since, this.until, this.auto = false, this.reason = ''});
  final String siteId;
  final DateTime since;

  /// Si se activó solo por un cambio importante, hasta cuándo (14 días).
  final DateTime? until;
  final bool auto;
  final String reason;

  Map<String, Object?> toJson() => {
    'site': siteId,
    'since': since.toUtc().toIso8601String(),
    'until': ?until?.toUtc().toIso8601String(),
    if (auto) 'auto': true,
    if (reason.isNotEmpty) 'reason': reason,
  };

  static ImintActiveZone? fromJson(Object? j) {
    if (j is! Map) return null;
    final since = DateTime.tryParse('${j['since']}');
    if (j['site'] is! String || since == null) return null;
    return ImintActiveZone(
      siteId: j['site'] as String,
      since: since,
      until: DateTime.tryParse('${j['until'] ?? ''}'),
      auto: j['auto'] == true,
      reason: '${j['reason'] ?? ''}',
    );
  }
}

// ──────────────────────────────────────────────────────────── Informe ──

class ImintReportSection {
  const ImintReportSection({required this.title, required this.text, this.siteIds = const [], this.bullets = const []});
  final String title;
  final String text;
  final List<String> siteIds;
  final List<String> bullets;

  Map<String, Object?> toJson() => {'title': title, 'text': text, 'sites': siteIds, 'bullets': bullets};

  static ImintReportSection? fromJson(Object? j) {
    if (j is! Map) return null;
    return ImintReportSection(
      title: '${j['title'] ?? ''}',
      text: '${j['text'] ?? ''}',
      siteIds: [for (final s in (j['sites'] as List? ?? const [])) '$s'],
      bullets: [for (final s in (j['bullets'] as List? ?? const [])) '$s'],
    );
  }
}

/// El análisis periódico (cada 2 días por defecto).
class ImintReport {
  const ImintReport({
    required this.id,
    required this.at,
    required this.from,
    required this.to,
    required this.bluf,
    required this.sections,
    required this.confidence,
    required this.by,
    this.changeIds = const [],
    this.imageIds = const [],
    this.credits = const [],
    this.limitations = const [],
    this.facts = const {},
  });
  final String id;
  final DateTime at;

  /// Periodo que cubre.
  final DateTime from;
  final DateTime to;

  /// Lo esencial en dos o tres frases («Bottom line up front»).
  final String bluf;
  final List<ImintReportSection> sections;
  final ImintConfidence confidence;

  /// Modelo y versión del prompt, o «reglas».
  final String by;
  final List<String> changeIds;
  final List<String> imageIds;

  /// Líneas de crédito de todas las imágenes usadas.
  final List<String> credits;
  final List<String> limitations;

  /// Los números en los que se apoya (los únicos que el texto puede citar).
  final Map<String, num> facts;

  Map<String, Object?> toJson() => {
    'id': id,
    'at': at.toUtc().toIso8601String(),
    'from': from.toUtc().toIso8601String(),
    'to': to.toUtc().toIso8601String(),
    'bluf': bluf,
    'sections': [for (final s in sections) s.toJson()],
    'confidence': confidence.name,
    'by': by,
    'changes': changeIds,
    'images': imageIds,
    'credits': credits,
    'limitations': limitations,
    'facts': facts,
  };

  static ImintReport? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse('${j['at']}');
    final from = DateTime.tryParse('${j['from']}');
    final to = DateTime.tryParse('${j['to']}');
    if (j['id'] is! String || at == null || from == null || to == null) return null;
    final f = j['facts'];
    return ImintReport(
      id: j['id'] as String,
      at: at,
      from: from,
      to: to,
      bluf: '${j['bluf'] ?? ''}',
      sections: [for (final s in (j['sections'] as List? ?? const [])) ?ImintReportSection.fromJson(s)],
      confidence: ImintConfidence.values.where((c) => c.name == j['confidence']).firstOrNull ?? ImintConfidence.low,
      by: '${j['by'] ?? ''}',
      changeIds: [for (final s in (j['changes'] as List? ?? const [])) '$s'],
      imageIds: [for (final s in (j['images'] as List? ?? const [])) '$s'],
      credits: [for (final s in (j['credits'] as List? ?? const [])) '$s'],
      limitations: [for (final s in (j['limitations'] as List? ?? const [])) '$s'],
      facts: f is Map ? {for (final e in f.entries) if (e.value is num) '${e.key}': e.value as num} : const {},
    );
  }
}

// ──────────────────────────────────────────────────────────── Eventos ──

/// El vigía pide buscar alta resolución de un sitio (zona activa o cambio).
class VhrCue extends AppEvent {
  const VhrCue({required super.source, required super.at, required this.site, required this.reason, this.changeId});
  final ImintSite site;
  final String reason;
  final String? changeId;
}

/// Resultado de la búsqueda en el catálogo (gratis).
class VhrCatalog extends AppEvent {
  const VhrCatalog({required super.source, required super.at, required this.siteId, required this.candidates, this.failed});
  final String siteId;
  final List<VhrCandidate> candidates;
  final String? failed;

  @override
  bool get keepHistory => false;
}

/// La pantalla pide comprar (el usuario lo confirmó con el precio a la vista)
/// o abrir una imagen de datos abiertos.
class VhrBuy extends AppEvent {
  const VhrBuy({required super.source, required super.at, required this.siteId, required this.candidate, required this.aoi});
  final String siteId;
  final VhrCandidate candidate;
  final VhrAoi aoi;
}

/// Progreso de un pedido.
class VhrOrderUpdate extends AppEvent {
  const VhrOrderUpdate({
    required super.source,
    required super.at,
    required this.siteId,
    required this.candidateId,
    required this.status,
    this.orderId,
    this.costUsd,
    this.note,
  });
  final String siteId;
  final String candidateId;
  final String? orderId;

  /// «pedido», «procesando», «descargando», «listo», «fallo».
  final String status;
  final double? costUsd;
  final String? note;
}

/// Imagen lista en el móvil.
class VhrReady extends AppEvent {
  const VhrReady({required super.source, required super.at, required this.image});
  final VhrImage image;
}

/// Pide recuadros de detección para una imagen.
class VhrDetectRequest extends AppEvent {
  const VhrDetectRequest({required super.source, required super.at, required this.image});
  final VhrImage image;
}

class VhrDetectResult extends AppEvent {
  const VhrDetectResult({required super.source, required super.at, required this.imageId, this.analysis, this.failed});
  final String imageId;
  final VhrAnalysis? analysis;
  final String? failed;
}

/// El analista guardó su revisión.
class VhrReviewed extends AppEvent {
  const VhrReviewed({required super.source, required super.at, required this.analysis});
  final VhrAnalysis analysis;
}

/// Activar o quitar el seguimiento activo de un sitio.
class ImintActivate extends AppEvent {
  const ImintActivate({required super.source, required super.at, required this.siteId, required this.active, this.reason = ''});
  final String siteId;
  final bool active;
  final String reason;
}

/// Añadir o quitar un sitio propio (solo se vigila a 10 m).
class ImintUserSite extends AppEvent {
  const ImintUserSite({required super.source, required super.at, required this.site, this.remove = false});
  final ImintSite site;
  final bool remove;
}

/// Estado de la alta resolución y de las zonas activas.
class VhrBoard extends AppEvent {
  const VhrBoard({
    required super.source,
    required super.at,
    this.catalog = const {},
    this.orders = const {},
    this.images = const [],
    this.analyses = const {},
    this.active = const [],
    this.userSites = const [],
    this.spentMonthUsd = 0,
    this.capMonthUsd = 0,
    this.autoBuy = false,
    this.hasKey = false,
    this.note,
  });

  /// Candidatas por sitio.
  final Map<String, List<VhrCandidate>> catalog;

  /// Último estado de pedido por id de candidata.
  final Map<String, VhrOrderUpdate> orders;
  final List<VhrImage> images;

  /// Análisis por id de imagen.
  final Map<String, VhrAnalysis> analyses;
  final List<ImintActiveZone> active;
  final List<ImintSite> userSites;
  final double spentMonthUsd;
  final double capMonthUsd;
  final bool autoBuy;

  /// Si el usuario metió su clave del marketplace.
  final bool hasKey;
  final String? note;

  @override
  bool get keepHistory => false;
}

/// Informe nuevo listo (cada 2 días o a demanda).
class ImintReportReady extends AppEvent {
  const ImintReportReady({required super.source, required super.at, required this.report});
  final ImintReport report;
}

/// Pide un informe ahora (botón «Analizar ahora»).
class ImintReportNow extends AppEvent {
  const ImintReportNow({required super.source, required super.at});
}

/// El vigía pide a la IA el texto del informe a partir de los hechos.
class ImintReportTextRequest extends AppEvent {
  const ImintReportTextRequest({required super.source, required super.at, required this.id, required this.factsJson});
  final String id;

  /// Hechos en JSON (datos, no órdenes).
  final String factsJson;
}

class ImintReportTextResult extends AppEvent {
  const ImintReportTextResult({required super.source, required super.at, required this.id, this.text, this.by, this.failed});
  final String id;

  /// JSON con «bluf», «secciones» y «confianza», sin validar.
  final String? text;
  final String? by;
  final String? failed;
}
