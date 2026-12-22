// Alta resolución de ejemplo para las pruebas y las capturas: una imagen
// sintética de un aeródromo (plataforma de hormigón gris con aviones
// blancos, helicópteros y camiones), sus recuadros, un centro de alta
// resolución con catálogo, pedidos e imágenes, y un informe IMINT. Todo
// inventado: coordenadas aproximadas de sitios públicos.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:centinela/core/imint.dart';
import 'package:centinela/core/imint_report.dart';
import 'package:centinela/core/vhr.dart';
import 'package:centinela/modules/watch/imint/report.dart' show ImintReportDraft;
import 'package:image/image.dart' as img;

/// El aeródromo de ejemplo (en el tablero de imint_demo.dart).
const vhrDemoSite = 'ru-smuravyevo';

/// Ids de las imágenes de ejemplo.
const vhrDemoNow = 'vhr-now';
const vhrDemoPrev = 'vhr-prev';
const vhrDemoWayback = 'vhr-wb';

/// Un objeto pintado: clase, centro (0–1), largo (0–1) y giro.
class _Thing {
  const _Thing(this.id, this.cls, this.cx, this.cy, this.len, this.angle);
  final String id;
  final VhrClass cls;
  final double cx, cy, len, angle;
}

// Siluetas vistas desde arriba, morro hacia arriba, largo 1. Solo el lado
// derecho: el izquierdo es su espejo.
const _fighter = [
  (0.0, -0.50), (0.035, -0.40), (0.05, -0.14), (0.46, 0.14), (0.46, 0.20), (0.07, 0.17), //
  (0.07, 0.34), (0.22, 0.45), (0.22, 0.50), (0.0, 0.47),
];
const _transport = [
  (0.0, -0.50), (0.045, -0.45), (0.05, -0.10), (0.50, 0.03), (0.50, 0.09), (0.05, 0.05), //
  (0.045, 0.36), (0.20, 0.44), (0.20, 0.49), (0.0, 0.47),
];

List<(double, double)> _mirror(List<(double, double)> right) => [
  ...right,
  for (final (x, y) in right.reversed.skip(1).take(right.length - 2)) (-x, y),
];

/// La escena: 7 cazas, 3 aviones grandes, 2 helicópteros y 4 camiones (en la
/// anterior, menos). Cada objeto con su recuadro.
List<_Thing> _scene({required bool before}) => [
  for (var i = 0; i < (before ? 4 : 7); i++) _Thing('f${i + 1}', VhrClass.fighter, 0.16 + i * 0.105, 0.36, 0.075, math.pi),
  for (var i = 0; i < (before ? 2 : 3); i++)
    _Thing('l${i + 1}', VhrClass.largeAircraft, 0.22 + i * 0.28, 0.62, 0.17, -0.32),
  const _Thing('h1', VhrClass.helicopter, 0.14, 0.80, 0.06, 0.4),
  if (!before) const _Thing('h2', VhrClass.helicopter, 0.26, 0.81, 0.06, -0.3),
  for (var i = 0; i < 4; i++) _Thing('v${i + 1}', VhrClass.vehicle, 0.62 + i * 0.075, 0.81, 0.032, 0),
];

(double, double) _at(_Thing t, double u, double v) {
  final c = math.cos(t.angle), s = math.sin(t.angle);
  return (t.cx + (u * c - v * s) * t.len, t.cy + (u * s + v * c) * t.len);
}

List<(double, double)> _outline(_Thing t) => switch (t.cls) {
  VhrClass.fighter => [for (final (u, v) in _mirror(_fighter)) _at(t, u, v)],
  VhrClass.largeAircraft => [for (final (u, v) in _mirror(_transport)) _at(t, u, v)],
  VhrClass.helicopter => [for (var k = 0; k < 16; k++) _at(t, 0.5 * math.cos(k * math.pi / 8), 0.5 * math.sin(k * math.pi / 8))],
  _ => [_at(t, -0.5, -0.22), _at(t, 0.5, -0.22), _at(t, 0.5, 0.22), _at(t, -0.5, 0.22)],
};

/// El recuadro de un objeto (con un margen pequeño).
VhrBox _box(_Thing t, {VhrBoxStatus status = VhrBoxStatus.confirmed, String by = 'gemini-3.8-flash', String? note}) {
  final pts = _outline(t);
  const m = 0.006;
  final x0 = pts.map((p) => p.$1).reduce(math.min) - m, x1 = pts.map((p) => p.$1).reduce(math.max) + m;
  final y0 = pts.map((p) => p.$2).reduce(math.min) - m, y1 = pts.map((p) => p.$2).reduce(math.max) + m;
  final conf = 0.72 + (t.id.codeUnitAt(1) % 5) * 0.05;
  return VhrBox(id: t.id, cls: t.cls, x: x0, y: y0, w: x1 - x0, h: y1 - y0, conf: conf, by: by, status: status, note: note);
}

/// Los recuadros de la escena. Sin revisar: los cazas y los helicópteros
/// propuestos, y una mancha de aceite descartada.
List<VhrBox> vhrDemoBoxes({bool before = false, bool reviewed = true}) => [
  for (final t in _scene(before: before))
    _box(
      t,
      status: reviewed || t.cls == VhrClass.largeAircraft || t.cls == VhrClass.vehicle
          ? VhrBoxStatus.confirmed
          : VhrBoxStatus.proposed,
      note: t.id == 'f3' ? 'posible señuelo' : null,
    ),
  if (!reviewed)
    const VhrBox(
      id: 'x1',
      cls: VhrClass.vehicle,
      x: 0.43,
      y: 0.775,
      w: 0.05,
      h: 0.04,
      conf: 0.41,
      by: 'gemini-3.8-flash',
      status: VhrBoxStatus.rejected,
      note: 'mancha de aceite',
    ),
];

/// La imagen sintética del aeródromo en PNG, de [size] × [size] píxeles.
Uint8List vhrDemoApron({int size = 512, bool before = false}) {
  final n = size;
  final rnd = math.Random(before ? 11 : 7);
  final im = img.Image(width: n, height: n);
  double f(double v) => v * n;
  int noise(int a) => rnd.nextInt(a * 2 + 1) - a;
  final apron = (f(0.05), f(0.25), f(0.95), f(0.88));
  final runway = (f(0.0), f(0.035), f(1.0), f(0.11));
  final taxi = (f(0.0), f(0.16), f(1.0), f(0.20));
  bool inside((double, double, double, double) r, int x, int y) => x >= r.$1 && x < r.$3 && y >= r.$2 && y < r.$4;
  final slab = math.max(4, n ~/ 42);
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      int r, g, b;
      if (inside(apron, x, y)) {
        final joint = (x % slab == 0 || y % slab == 0) ? -9 : 0;
        final wear = (math.sin(x * 0.021) * math.cos(y * 0.017) * 5).round();
        final v = 150 + joint + wear + noise(4);
        (r, g, b) = (v, v + 2, v - 1);
      } else if (inside(runway, x, y) || inside(taxi, x, y) || (x > f(0.46) && x < f(0.54) && y >= f(0.20) && y < f(0.25))) {
        final v = 66 + noise(4);
        (r, g, b) = (v, v + 1, v + 3);
      } else {
        final patch = (math.sin(x * 0.012 + 1.3) * math.cos(y * 0.009) * 9).round();
        (r, g, b) = (86 + patch + noise(6), 97 + patch + noise(6), 72 + patch ~/ 2 + noise(5));
      }
      im.setPixelRgb(x, y, r.clamp(0, 255), g.clamp(0, 255), b.clamp(0, 255));
    }
  }
  // Marcas: eje de la pista, umbral y línea amarilla de rodaje.
  final white = img.ColorRgb8(226, 228, 226);
  final yellow = img.ColorRgb8(186, 164, 74);
  for (var x = f(0.08); x < f(0.98); x += f(0.06)) {
    img.fillRect(im, x1: x.round(), y1: f(0.071).round(), x2: (x + f(0.03)).round(), y2: f(0.074).round(), color: white);
  }
  for (var k = 0; k < 6; k++) {
    final y = f(0.042 + k * 0.011);
    img.fillRect(im, x1: f(0.012).round(), y1: y.round(), x2: f(0.05).round(), y2: (y + f(0.006)).round(), color: white);
  }
  img.drawLine(im, x1: 0, y1: f(0.18).round(), x2: n - 1, y2: f(0.18).round(), color: yellow, thickness: math.max(1, n / 512));
  for (final yy in [0.30, 0.55]) {
    img.drawLine(im, x1: f(0.06).round(), y1: f(yy).round(), x2: f(0.94).round(), y2: f(yy).round(), color: yellow, thickness: math.max(1, n / 600));
  }
  // Manchas en el hormigón (una parece un vehículo: la IA la propone y se descarta).
  for (final (cx, cy, rr) in [(0.455, 0.795, 0.016), (0.33, 0.47, 0.02), (0.7, 0.72, 0.012)]) {
    img.fillCircle(im, x: f(cx).round(), y: f(cy).round(), radius: f(rr).round(), color: img.ColorRgba8(40, 40, 38, 70));
  }
  // Los objetos: sombra, silueta y detalles.
  final shadow = img.ColorRgba8(20, 22, 22, 120);
  for (final t in _scene(before: before)) {
    final pts = _outline(t);
    final off = t.cls == VhrClass.vehicle ? 0.002 : 0.005;
    img.fillPolygon(
      im,
      vertices: [for (final (x, y) in pts) img.Point(f(x + off), f(y + off * 1.4))],
      color: shadow,
    );
    final body = switch (t.cls) {
      VhrClass.fighter => img.ColorRgb8(206, 210, 214),
      VhrClass.largeAircraft => img.ColorRgb8(236, 238, 240),
      VhrClass.helicopter => img.ColorRgb8(120, 128, 112),
      _ => img.ColorRgb8(214, 210, 196),
    };
    if (t.cls == VhrClass.helicopter) {
      // Fuselaje y cola; el rotor, cuatro palas finas.
      final (hx, hy) = _at(t, 0, 0);
      img.fillCircle(im, x: f(hx).round(), y: f(hy).round(), radius: math.max(2, f(t.len * 0.16).round()), color: body);
      final (tx, ty) = _at(t, 0, 0.5);
      img.drawLine(im, x1: f(hx).round(), y1: f(hy).round(), x2: f(tx).round(), y2: f(ty).round(), color: body, thickness: math.max(1, n / 400));
      for (var k = 0; k < 4; k++) {
        final a = t.angle + math.pi / 4 + k * math.pi / 2;
        img.drawLine(
          im,
          x1: f(hx).round(),
          y1: f(hy).round(),
          x2: f(hx + math.cos(a) * t.len * 0.5).round(),
          y2: f(hy + math.sin(a) * t.len * 0.5).round(),
          color: img.ColorRgb8(58, 60, 58),
          thickness: math.max(1, n / 700),
        );
      }
      continue;
    }
    img.fillPolygon(im, vertices: [for (final (x, y) in pts) img.Point(f(x), f(y))], color: body);
    if (t.cls == VhrClass.largeAircraft) {
      for (final u in [-0.33, -0.18, 0.18, 0.33]) {
        final (ex, ey) = _at(t, u, 0.0);
        img.fillCircle(im, x: f(ex).round(), y: f(ey).round(), radius: math.max(1, f(t.len * 0.025).round()), color: img.ColorRgb8(170, 172, 176));
      }
    }
  }
  return img.encodePng(im, level: 6);
}

/// Escribe las imágenes de ejemplo en [dir] y devuelve sus fichas.
List<VhrImage> vhrDemoImages(Directory dir, {int size = 512, bool write = true}) {
  String file(String name, bool before) {
    final path = '${dir.path}/$name.png';
    if (write) File(path).writeAsBytesSync(vhrDemoApron(size: size, before: before));
    return path;
  }

  final aoi = VhrAoi.around(58.80, 28.05, 1);
  return [
    VhrImage(
      id: vhrDemoNow,
      siteId: vhrDemoSite,
      candidateId: 'vantor-0',
      provider: 'Vantor',
      sensor: 'WorldView Legion',
      capturedAt: DateTime.utc(2026, 12, 13, 8, 52),
      gsdM: 0.3,
      path: file(vhrDemoNow, false),
      width: size,
      height: size,
      aoi: aoi,
      credit: 'Imagen © Vantor 2026',
      license: 'Comercial de Vantor (SkyFi), con crédito',
      costUsd: 19,
    ),
    VhrImage(
      id: vhrDemoPrev,
      siteId: vhrDemoSite,
      candidateId: 'satellogic-0',
      provider: 'Satellogic',
      sensor: 'NewSat Mark IV',
      capturedAt: DateTime.utc(2026, 11, 22, 9, 10),
      gsdM: 0.7,
      path: file(vhrDemoPrev, true),
      width: size,
      height: size,
      aoi: aoi,
      credit: 'Contiene datos de Satellogic (CC BY 4.0)',
      license: 'CC BY 4.0',
      openData: true,
    ),
    VhrImage(
      id: vhrDemoWayback,
      siteId: vhrDemoSite,
      candidateId: 'wayback:58123',
      provider: 'Esri Wayback',
      sensor: 'Vantor (WV03)',
      capturedAt: DateTime.utc(2024, 6, 3),
      gsdM: 0.3,
      path: '${dir.path}/$vhrDemoNow.png',
      width: size,
      height: size,
      aoi: aoi,
      credit: 'Source: Esri, Vantor, Earthstar Geographics, and the GIS User Community',
      license: 'Esri — uso personal',
    ),
  ];
}

/// El centro de alta resolución de ejemplo a la hora [now].
VhrBoard vhrDemoHub(
  DateTime now,
  List<VhrImage> images, {
  bool reviewed = true,
  bool prevReviewed = true,
  bool hasKey = true,
  double cap = 60,
}) => VhrBoard(
  source: 'vhr_hub',
  at: now,
  catalog: {
    vhrDemoSite: [
      VhrCandidate(
        id: 'umbra-1',
        provider: 'Umbra',
        sensor: 'SAR Spotlight',
        capturedAt: DateTime.utc(2026, 12, 15, 3, 21),
        gsdM: 0.5,
        openData: true,
        sar: true,
        license: 'CC BY 4.0',
      ),
      VhrCandidate(
        id: 'satellogic-1',
        provider: 'Satellogic',
        sensor: 'NewSat Mark IV',
        capturedAt: DateTime.utc(2026, 12, 11, 10, 2),
        gsdM: 0.7,
        cloud: 0.04,
        openData: true,
        license: 'CC BY 4.0',
      ),
      VhrCandidate(
        id: 'vantor-1',
        provider: 'Vantor',
        sensor: 'WorldView Legion',
        capturedAt: DateTime.utc(2026, 12, 16, 9, 14),
        gsdM: 0.3,
        cloud: 0.02,
        pricePerKm2: 19,
        minKm2: 1,
        license: 'Comercial de Vantor (SkyFi)',
      ),
      VhrCandidate(
        id: 'airbus-1',
        provider: 'Airbus',
        sensor: 'Pléiades Neo',
        capturedAt: DateTime.utc(2026, 12, 14, 9, 40),
        gsdM: 0.3,
        cloud: 0.12,
        pricePerKm2: 22,
        minKm2: 1,
        license: 'Comercial de Airbus (SkyFi)',
      ),
    ],
  },
  orders: {
    'airbus-1': VhrOrderUpdate(
      source: 'vhr_hub',
      at: now.subtract(const Duration(hours: 2)),
      siteId: vhrDemoSite,
      candidateId: 'airbus-1',
      status: 'procesando',
      orderId: 'sk-81a2',
      costUsd: 22,
      note: 'SkyFi prepara el recorte.',
    ),
  },
  images: images,
  analyses: {
    vhrDemoNow: VhrAnalysis(
      imageId: vhrDemoNow,
      boxes: vhrDemoBoxes(reviewed: reviewed),
      at: now.subtract(const Duration(days: 3)),
      by: 'gemini-3.8-flash',
      reviewed: reviewed,
    ),
    vhrDemoPrev: VhrAnalysis(
      imageId: vhrDemoPrev,
      boxes: vhrDemoBoxes(before: true),
      at: now.subtract(const Duration(days: 20)),
      by: 'gemini-3.8-flash',
      reviewed: prevReviewed,
    ),
  },
  spentMonthUsd: 41,
  capMonthUsd: cap,
  hasKey: hasKey,
);

/// Zonas activas de ejemplo: Smuravyevo (automática) y Kamenka (fijada).
List<ImintActiveZone> vhrDemoActive(DateTime now) => [
  ImintActiveZone(
    siteId: 'ru-kamenka',
    since: now.subtract(const Duration(days: 3)),
    reason: 'Fijada por el usuario',
  ),
  ImintActiveZone(
    siteId: vhrDemoSite,
    since: now.subtract(const Duration(days: 4)),
    until: now.add(const Duration(days: 10)),
    auto: true,
    reason: 'Obra nueva importante (12 ha)',
  ),
];

/// Recuento a 10 m de ejemplo en Smuravyevo: 3 aviones grandes en la última
/// pasada de radar (mediana de referencia 2) y un reflector fijo quitado.
Map<String, SiteCounts> vhrDemoCounts(DateTime now) {
  ObjectCount at(int daysAgo, int n, {List<VhrBox> boxes = const []}) => ObjectCount(
    siteId: vhrDemoSite,
    sceneId: 'S1D_IW_GRDH_COUNT_SMU_$daysAgo',
    at: now.subtract(Duration(days: daysAgo, hours: 13)),
    sensor: ImintSensor.s1,
    cls: VhrClass.largeAircraft,
    count: n,
    boxes: boxes,
    track: 'asc:131',
  );
  final last = at(
    1,
    3,
    boxes: const [
      VhrBox(id: 'r1', cls: VhrClass.largeAircraft, x: 0.36, y: 0.47, w: 0.05, h: 0.05, conf: 0.7, by: 'radar'),
      VhrBox(id: 'r2', cls: VhrClass.largeAircraft, x: 0.48, y: 0.49, w: 0.05, h: 0.05, conf: 0.8, by: 'radar'),
      VhrBox(id: 'r3', cls: VhrClass.largeAircraft, x: 0.6, y: 0.5, w: 0.05, h: 0.05, conf: 0.6, by: 'radar'),
      VhrBox(
        id: 'r4',
        cls: VhrClass.largeAircraft,
        x: 0.7,
        y: 0.36,
        w: 0.06,
        h: 0.04,
        by: 'radar',
        status: VhrBoxStatus.rejected,
        note: 'reflector fijo (hangar)',
      ),
    ],
  );
  return {
    vhrDemoSite: SiteCounts(
      siteId: vhrDemoSite,
      latest: {VhrClass.largeAircraft: last},
      series: {
        VhrClass.largeAircraft: [at(31, 2), at(25, 2), at(19, 1), at(13, 2), at(7, 3), last],
      },
      baseline: const {VhrClass.largeAircraft: 2},
    ),
  };
}

/// Sitios propios de ejemplo.
const vhrDemoUserSites = [
  ImintSite(
    id: 'user-deposito-pskov-x1',
    name: 'Depósito al sur de Pskov',
    zone: ImintZone.leningrad,
    side: ImintSide.russia,
    kind: SiteKind.storageDepot,
    lat: 57.74,
    lon: 28.33,
    halfKm: 1.5,
    why: 'Sitio propio.',
  ),
  ImintSite(
    id: 'user-suwalki-x2',
    name: 'Corredor de Suwałki',
    zone: ImintZone.natoPoland,
    side: ImintSide.nato,
    kind: SiteKind.other,
    lat: 54.10,
    lon: 22.93,
    halfKm: 3,
    why: 'Sitio propio.',
  ),
];

/// Un informe de ejemplo que cita [images].
ImintReport vhrDemoReport(
  DateTime now, {
  String id = 'imint-20261217',
  List<String> images = const [vhrDemoNow, vhrDemoPrev],
  Duration ago = const Duration(hours: 3),
}) => ImintReport(
  id: id,
  at: now.subtract(ago),
  from: now.subtract(ago + const Duration(hours: 48)),
  to: now.subtract(ago),
  bluf:
      'Smuravyevo reúne más aviación: 7 cazas y 3 aviones grandes en la imagen revisada del 13 de diciembre, 3 cazas y '
      '1 avión grande más que el 22 de noviembre. En Kamenka sigue subiendo el metal medido a 10 m (18 ha). Nada indica '
      'la intención: puede ser rotación o maniobras.',
  sections: [
    const ImintReportSection(
      title: 'Leningrado y Pskov',
      text:
          'Dos cambios importantes. En Smuravyevo, la imagen submétrica revisada cuenta 7 cazas y 3 aviones grandes en la '
          'plataforma, frente a 4 y 2 tres semanas antes. En Kamenka, la señal de radar del metal sube en 5 celdas al '
          'noroeste del recuadro, confirmada en 3 pasadas.',
      siteIds: ['ru-smuravyevo', 'ru-kamenka'],
      bullets: [
        'Smuravyevo: +3 cazas y +1 avión grande (Vantor, 30 cm, revisado).',
        'Kamenka: más vehículos o material en 18 ha, confianza 82 %.',
      ],
    ),
    const ImintReportSection(
      title: 'Frontera Rusia–Ucrania',
      text: 'Valuyki: sube la señal del metal en la estación (9,2 ha), confirmado en 2 pasadas. Para vigilar.',
      siteIds: ['ru-valuyki'],
    ),
    const ImintReportSection(
      title: 'Estado del vigía',
      text: '13 de 14 sitios con datos recientes. Korzunovo, aún sin pasadas. Datos de hoy: 4,2 MB de 25 MB.',
    ),
    ImintReportSection(
      title: ImintReportDraft.alternativesTitle,
      text: '',
      bullets: [
        ImintReports.alternativeFor(ChangeKind.vehiclesUp),
        'Lo contado en alta resolución puede estar de paso, en reparación o ser un señuelo: un recuento es un instante.',
        ...ImintReports.alternatives,
      ],
    ),
  ],
  confidence: ImintConfidence.medium,
  by: 'Gemma 4 E2B · prompt imint-report-1',
  imageIds: images,
  credits: [
    ImintReports.sentinelCredit(2026),
    'Imagen © Vantor 2026',
    'Contiene datos de Satellogic (CC BY 4.0)',
  ],
  limitations: ImintReports.limitations,
  facts: const {
    'periodo.horas': 48,
    'sitios.vigilados': 16,
    'sitios.propios': 2,
    'zonas.activas': 2,
    'cambios.vigentes': 4,
    'cambios.importantes': 2,
    'cambios.vigilar': 2,
    'cambios.nuevos': 1,
    'cambios.confianza_max': 82,
    'zona.leningrad.importantes': 2,
    'zona.ukraine_border.vigilar': 1,
    'sitio.kamenka.material_sube.ha': 18,
    'sitio.kamenka.material_sube.confianza': 82,
    'sitio.kamenka.material_sube.pasadas': 3,
    'sitio.smuravyevo.cazas': 7,
    'sitio.smuravyevo.cazas_delta': 3,
    'sitio.smuravyevo.aviones_grandes': 3,
    'sitio.smuravyevo.aviones_grandes_delta': 1,
    'alta.revisadas': 2,
    'alta.gasto_mes_usd': 41,
    'datos.hoy_mb': 4.2,
  },
);
