/// Recuadros de detección sobre imágenes submétricas, en Dart puro: teselas
/// con solape, paso de cada caja a la imagen entera, fusión entre teselas
/// (supresión de no máximos por clase), filtro de tamaños imposibles con la
/// resolución y agrupaciones de aviones en la plataforma.
///
/// Lo usan el servicio que pide los recuadros a la nube (`lib/app/vhr`) y el
/// vigía, para contar grupos en el texto del informe.
library;

import 'dart:math' as math;

import 'vhr.dart';

/// Un trozo de la imagen, en píxeles de la imagen entera (x, y = esquina
/// superior izquierda).
class VhrTile {
  const VhrTile({required this.x, required this.y, required this.w, required this.h});
  final int x, y, w, h;

  @override
  bool operator ==(Object other) => other is VhrTile && other.x == x && other.y == y && other.w == w && other.h == h;

  @override
  int get hashCode => Object.hash(x, y, w, h);

  @override
  String toString() => 'VhrTile($x, $y, $w × $h)';
}

/// Una caja que propone un modelo, ya en coordenadas 0–1 de la imagen
/// entera, antes de fusionar las teselas.
class VhrRawBox {
  const VhrRawBox({
    required this.cls,
    required this.conf,
    required this.x0,
    required this.y0,
    required this.x1,
    required this.y1,
    this.edge = false,
  });
  final VhrClass cls;
  final double conf;

  /// Esquinas superior izquierda (x0, y0) e inferior derecha (x1, y1).
  final double x0, y0, x1, y1;

  /// Toca un borde de la tesela que no es borde de la imagen: el objeto
  /// puede salir cortado (la otra tesela lo ve entero).
  final bool edge;

  double get w => x1 - x0;
  double get h => y1 - y0;
  double get area => w * h;

  VhrBox toBox(String id, {String by = ''}) => VhrBox(id: id, cls: cls, x: x0, y: y0, w: w, h: h, conf: conf, by: by);
}

/// Aviones juntos en la plataforma.
class VhrGroup {
  const VhrGroup({required this.ids, required this.counts, required this.x, required this.y, required this.w, required this.h});

  /// Ids de las cajas del grupo.
  final List<String> ids;
  final Map<VhrClass, int> counts;

  /// Recuadro que envuelve el grupo, en 0–1.
  final double x, y, w, h;

  int get size => ids.length;

  /// «4 aviones juntos: 3 cazas y 1 avión grande».
  String get label {
    final parts = [
      for (final c in VhrClass.values)
        if ((counts[c] ?? 0) > 0) VhrDetect.plural(c, counts[c]!),
    ];
    final what = counts.keys.every(VhrDetect.aircraft.contains) ? (size == 1 ? 'avión' : 'aviones') : 'objetos';
    final list = parts.length <= 1 ? parts.join() : '${parts.sublist(0, parts.length - 1).join(', ')} y ${parts.last}';
    return '$size $what juntos: $list';
  }

  Map<String, Object?> toJson() => {
    'n': size,
    'clases': {for (final e in counts.entries) e.key.name: e.value},
    'caja': [x, y, w, h],
  };
}

abstract final class VhrDetect {
  /// Lado de las teselas: cabe sin reescalar en las tres APIs (Anthropic:
  /// ⌈1024/28⌉² = 1.369 fichas visuales, por debajo de 1.568; OpenAI «high»
  /// hasta 2.048 px; Gemini lo trocea en piezas de 768).
  static const tileSize = 1024;

  /// Solape entre teselas vecinas (fracción del lado).
  static const tileOverlap = 0.15;

  /// Clases de avión (para las agrupaciones).
  static const aircraft = {VhrClass.fighter, VhrClass.largeAircraft, VhrClass.helicopter};

  // ──────────────────────────────────────────────────────────── Teselas ──

  /// Dónde empieza cada tesela a lo largo de un lado de [length] píxeles:
  /// la primera en 0, la última pegada al final y, entre medias, repartidas
  /// con al menos [overlap] de solape.
  static List<int> starts(int length, {int size = tileSize, double overlap = tileOverlap}) {
    if (length <= size) return const [0];
    final stride = math.max(1, (size * (1 - overlap)).floor());
    final n = ((length - size) / stride).ceil() + 1;
    return [for (var i = 0; i < n; i++) ((length - size) * i / (n - 1)).round()];
  }

  /// Las teselas de una imagen de [width] × [height] píxeles, por filas.
  static List<VhrTile> grid(int width, int height, {int size = tileSize, double overlap = tileOverlap}) {
    if (width <= 0 || height <= 0) return const [];
    final xs = starts(width, size: size, overlap: overlap);
    final ys = starts(height, size: size, overlap: overlap);
    return [
      for (final y in ys)
        for (final x in xs) VhrTile(x: x, y: y, w: math.min(size, width - x), h: math.min(size, height - y)),
    ];
  }

  /// La escala (≤ 1) a la que hay que bajar la imagen para que no pase de
  /// [maxTiles] teselas.
  static double scaleFor(int width, int height, {int maxTiles = 100, int size = tileSize, double overlap = tileOverlap}) {
    var s = 1.0;
    while (s > 0.05 && grid((width * s).round(), (height * s).round(), size: size, overlap: overlap).length > maxTiles) {
      s *= 0.9;
    }
    return s;
  }

  /// Una caja en píxeles de la [tile] (esquinas) pasada a 0–1 de la imagen
  /// entera de [width] × [height] píxeles. Null si no tiene área.
  static VhrRawBox? fromTile({
    required VhrClass cls,
    required double conf,
    required double x0,
    required double y0,
    required double x1,
    required double y1,
    required VhrTile tile,
    required int width,
    required int height,
  }) {
    if (x1 <= x0 || y1 <= y0 || width <= 0 || height <= 0) return null;
    // Margen para decir que toca un borde interior: 1 % del lado de la tesela.
    final mx = math.max(2.0, tile.w * 0.01), my = math.max(2.0, tile.h * 0.01);
    final edge =
        (x0 <= mx && tile.x > 0) ||
        (y0 <= my && tile.y > 0) ||
        (x1 >= tile.w - mx && tile.x + tile.w < width) ||
        (y1 >= tile.h - my && tile.y + tile.h < height);
    double nx(double v) => ((tile.x + v) / width).clamp(0.0, 1.0);
    double ny(double v) => ((tile.y + v) / height).clamp(0.0, 1.0);
    return VhrRawBox(cls: cls, conf: conf.clamp(0.0, 1.0), x0: nx(x0), y0: ny(y0), x1: nx(x1), y1: ny(y1), edge: edge);
  }

  // ──────────────────────────────────────────────────────────── Fusión ──

  static double _inter(VhrRawBox a, VhrRawBox b) {
    final w = math.min(a.x1, b.x1) - math.max(a.x0, b.x0);
    final h = math.min(a.y1, b.y1) - math.max(a.y0, b.y0);
    return w <= 0 || h <= 0 ? 0 : w * h;
  }

  /// Intersección sobre unión.
  static double iou(VhrRawBox a, VhrRawBox b) {
    final i = _inter(a, b);
    final u = a.area + b.area - i;
    return u <= 0 ? 0 : i / u;
  }

  /// Intersección sobre la más pequeña: alta cuando una caja es el trozo
  /// cortado de la otra en el borde de una tesela.
  static double ios(VhrRawBox a, VhrRawBox b) {
    final m = math.min(a.area, b.area);
    return m <= 0 ? 0 : _inter(a, b) / m;
  }

  /// Supresión de no máximos por clase: de las cajas de la misma clase que
  /// se pisan (IoU ≥ [iouMin] o una dentro de la otra, IoS ≥ [iosMin]) se
  /// queda la de más confianza; las que tocan un borde interior de su
  /// tesela pierden frente a las enteras.
  static List<VhrRawBox> nms(Iterable<VhrRawBox> boxes, {double iouMin = 0.5, double iosMin = 0.7}) {
    double rank(VhrRawBox b) => b.conf - (b.edge ? 0.25 : 0);
    final sorted = boxes.toList()..sort((a, b) => rank(b).compareTo(rank(a)));
    final kept = <VhrRawBox>[];
    for (final b in sorted) {
      final dup = kept.any((k) => k.cls == b.cls && (iou(k, b) >= iouMin || ios(k, b) >= iosMin));
      if (!dup) kept.add(b);
    }
    return kept;
  }

  // ─────────────────────────────────────────────────────────── Tamaños ──

  /// Largo típico de cada clase en metros (el lado mayor del objeto).
  static ({double min, double max}) nominal(VhrClass c) => switch (c) {
    VhrClass.fighter => (min: 15.0, max: 25.0),
    VhrClass.largeAircraft => (min: 30.0, max: 80.0),
    VhrClass.helicopter => (min: 10.0, max: 40.0),
    VhrClass.vehicle => (min: 4.0, max: 12.0),
    VhrClass.armored => (min: 5.0, max: 12.0),
    VhrClass.ship => (min: 10.0, max: 350.0),
    VhrClass.other => (min: 2.0, max: 300.0),
  };

  /// Lo que se acepta del lado mayor de la caja: el típico con margen (la
  /// caja no es exacta y un avión girado ocupa más que su largo).
  static ({double min, double max}) accepted(VhrClass c) {
    final n = nominal(c);
    return (min: n.min * 0.6, max: n.max * 1.5);
  }

  /// Por qué la caja no puede ser de su clase con esta resolución ([gsdM]
  /// metros por píxel de una imagen de [width] × [height]); null si vale o
  /// si no se sabe la resolución.
  static String? sizeProblem(VhrRawBox b, {required int width, required int height, required double gsdM}) {
    if (gsdM <= 0 || width <= 0 || height <= 0) return null;
    final wm = b.w * width * gsdM, hm = b.h * height * gsdM;
    final long = math.max(wm, hm);
    final r = accepted(b.cls);
    if (long < r.min) return '${b.cls.label} de ${_m(long)} m: demasiado pequeño';
    if (long > r.max) return '${b.cls.label} de ${_m(long)} m: demasiado grande';
    return null;
  }

  static String _m(double v) => v >= 10 ? '${v.round()}' : v.toStringAsFixed(1).replaceAll('.', ',');

  /// Clase de un avión sin más detalle por su tamaño: caza si mide menos de
  /// 28 m, si no avión grande. Sin resolución, «otro».
  static VhrClass aircraftBySize(double longM) =>
      longM <= 0 ? VhrClass.other : (longM < 28 ? VhrClass.fighter : VhrClass.largeAircraft);

  // ─────────────────────────────────────────────────────── Agrupaciones ──

  /// «3 cazas», «1 avión grande».
  static String plural(VhrClass c, int n) {
    if (n == 1) return '1 ${c.label.toLowerCase()}';
    final p = switch (c) {
      VhrClass.fighter => 'cazas',
      VhrClass.largeAircraft => 'aviones grandes',
      VhrClass.helicopter => 'helicópteros',
      VhrClass.vehicle => 'vehículos',
      VhrClass.armored => 'blindados',
      VhrClass.ship => 'barcos',
      VhrClass.other => 'otros',
    };
    return '$n $p';
  }

  /// Grupos de aviones juntos en la plataforma: dos aviones van en el mismo
  /// grupo si sus centros están a menos de 2,5 veces el largo del mayor (y
  /// como poco a 30 m, si se sabe la resolución). Sin las cajas descartadas.
  /// Solo los grupos de [minSize] o más, de mayor a menor.
  static List<VhrGroup> groups(
    Iterable<VhrBox> boxes, {
    required int width,
    required int height,
    double gsdM = 0,
    Set<VhrClass> classes = aircraft,
    int minSize = 2,
  }) {
    final bs = [
      for (final b in boxes)
        if (b.status != VhrBoxStatus.rejected && classes.contains(b.cls)) b,
    ];
    if (bs.isEmpty || width <= 0 || height <= 0) return const [];
    final parent = List<int>.generate(bs.length, (i) => i);
    int find(int i) {
      while (parent[i] != i) {
        parent[i] = parent[parent[i]];
        i = parent[i];
      }
      return i;
    }

    double long(VhrBox b) => math.max(b.w * width, b.h * height);
    final minPx = gsdM > 0 ? 30 / gsdM : 0.0;
    for (var i = 0; i < bs.length; i++) {
      for (var j = i + 1; j < bs.length; j++) {
        final a = bs[i], b = bs[j];
        final dx = (a.x + a.w / 2 - b.x - b.w / 2) * width;
        final dy = (a.y + a.h / 2 - b.y - b.h / 2) * height;
        final link = math.max(minPx, 2.5 * math.max(long(a), long(b)));
        if (dx * dx + dy * dy <= link * link) parent[find(i)] = find(j);
      }
    }
    final byRoot = <int, List<VhrBox>>{};
    for (var i = 0; i < bs.length; i++) {
      byRoot.putIfAbsent(find(i), () => []).add(bs[i]);
    }
    final out = [
      for (final g in byRoot.values)
        if (g.length >= minSize) _group(g),
    ]..sort((a, b) => b.size.compareTo(a.size));
    return out;
  }

  /// Los grupos de aviones de un análisis.
  static List<VhrGroup> groupsOf(VhrAnalysis a, VhrImage image, {int minSize = 2}) =>
      groups(a.boxes, width: image.width, height: image.height, gsdM: image.gsdM, minSize: minSize);

  static VhrGroup _group(List<VhrBox> g) {
    final counts = <VhrClass, int>{};
    var x0 = 1.0, y0 = 1.0, x1 = 0.0, y1 = 0.0;
    for (final b in g) {
      counts[b.cls] = (counts[b.cls] ?? 0) + 1;
      x0 = math.min(x0, b.x);
      y0 = math.min(y0, b.y);
      x1 = math.max(x1, b.x + b.w);
      y1 = math.max(y1, b.y + b.h);
    }
    return VhrGroup(ids: [for (final b in g) b.id], counts: counts, x: x0, y: y0, w: x1 - x0, h: y1 - y0);
  }
}
