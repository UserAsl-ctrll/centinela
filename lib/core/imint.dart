/// Vigía por satélite (IMINT abierta): sitios que se vigilan solos, medidas
/// de cada pasada, cambios detectados y su explicación.
///
/// Con imágenes gratis (Sentinel-1 radar y Sentinel-2 óptico, 10 m por
/// píxel) no se ven tanques sueltos ni tropas. Sí se ve:
///  - radar: el metal devuelve mucha señal; un parque de vehículos que se
///    llena o se vacía, barcos en un puerto, obras grandes (día, noche y con
///    nubes, cada ~6 días);
///  - óptico: desbroces, caminos y pistas nuevos, edificios, inundaciones,
///    zonas quemadas (solo con cielo despejado y luz).
///
/// Todo se mide por celdas: el recuadro de cada sitio se parte en
/// [ImintGrid.n] × [ImintGrid.n] celdas y de cada pasada se guarda un
/// número por celda. Así la serie de cada sitio ocupa poco, se compara
/// siempre con la misma geometría (en radar, la misma órbita) y el cambio se
/// puede señalar en el mapa.
///
/// Este archivo es el contrato común: tipos y eventos. Los algoritmos están
/// en `imint_detect.dart`; la descarga y la medida, en el módulo del vigía;
/// la explicación con IA, en el módulo de IA.
library;

import 'dart:math' as math;

import 'events.dart';
import 'vhr.dart';

// ─────────────────────────────────────────────────────────────── Sitios ──

/// Las zonas de la frontera con Rusia (las dos orillas) y la de Ucrania.
enum ImintZone {
  kola('Kola y Murmansk'),
  karelia('Carelia'),
  leningrad('Leningrado y Pskov'),
  kaliningrad('Kaliningrado'),
  belarus('Bielorrusia'),
  ukraineBorder('Frontera Rusia–Ucrania'),
  natoNorth('Noruega y Finlandia'),
  natoBaltic('Estonia, Letonia y Lituania'),
  natoPoland('Polonia');

  const ImintZone(this.label);
  final String label;
}

/// De qué lado está el sitio.
enum ImintSide {
  russia('Rusia'),
  belarus('Bielorrusia'),
  nato('OTAN'),
  ukraine('Ucrania');

  const ImintSide(this.label);
  final String label;
}

enum SiteKind {
  base('Base o cuartel'),
  trainingGround('Campo de maniobras'),
  storageDepot('Depósito de material'),
  airfield('Aeródromo'),
  navalBase('Base naval'),
  port('Puerto'),
  railHub('Nudo ferroviario'),
  borderWorks('Obras de frontera'),
  newCompound('Instalación nueva'),
  other('Otro');

  const SiteKind(this.label);
  final String label;
}

/// Qué se le mira a cada sitio.
enum ImintSignal {
  vehicles('Vehículos (radar)'),
  construction('Obras y edificios'),
  clearing('Desbroce y caminos'),
  ships('Barcos'),
  aircraft('Aviones grandes'),
  flooding('Inundación'),
  fire('Fuego y quemado');

  const ImintSignal(this.label);
  final String label;
}

/// Un lugar que se vigila: público, con el motivo y de dónde se sabe.
class ImintSite {
  const ImintSite({
    required this.id,
    required this.name,
    required this.zone,
    required this.side,
    required this.kind,
    required this.lat,
    required this.lon,
    this.halfKm = 2.5,
    this.why = '',
    this.sources = const [],
    this.signals = const {ImintSignal.vehicles, ImintSignal.construction},
    this.priority = 2,
  });

  final String id;
  final String name;
  final ImintZone zone;
  final ImintSide side;
  final SiteKind kind;

  /// Centro del recuadro que se mide.
  final double lat;
  final double lon;

  /// Medio lado del recuadro, en km (2,5 → 5 × 5 km).
  final double halfKm;

  /// Por qué se vigila (una frase).
  final String why;

  /// Enlaces públicos que lo respaldan.
  final List<String> sources;
  final Set<ImintSignal> signals;

  /// 1 = clave, 2 = normal, 3 = de fondo.
  final int priority;

  /// (sur, oeste, norte, este) en grados.
  (double, double, double, double) get box {
    const kmPerDegLat = 111.32;
    final dLat = halfKm / kmPerDegLat;
    final cos = math.cos(lat * math.pi / 180);
    final dLon = halfKm / (kmPerDegLat * (cos < 0.05 ? 0.05 : cos));
    return (lat - dLat, lon - dLon, lat + dLat, lon + dLon);
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'zone': zone.name,
    'side': side.name,
    'kind': kind.name,
    'lat': lat,
    'lon': lon,
    'halfKm': halfKm,
    'why': why,
    'sources': sources,
    'signals': [for (final s in signals) s.name],
    'priority': priority,
  };

  static ImintSite? fromJson(Object? j) {
    if (j is! Map) return null;
    T? pick<T extends Enum>(List<T> values, Object? v) => values.where((e) => e.name == '$v').firstOrNull;
    final zone = pick(ImintZone.values, j['zone']);
    final side = pick(ImintSide.values, j['side']);
    final kind = pick(SiteKind.values, j['kind']) ?? SiteKind.other;
    final lat = (j['lat'] as num?)?.toDouble();
    final lon = (j['lon'] as num?)?.toDouble();
    if (j['id'] is! String || j['name'] is! String || zone == null || side == null || lat == null || lon == null) {
      return null;
    }
    final sig = j['signals'];
    return ImintSite(
      id: j['id'] as String,
      name: j['name'] as String,
      zone: zone,
      side: side,
      kind: kind,
      lat: lat,
      lon: lon,
      halfKm: (j['halfKm'] as num?)?.toDouble() ?? 2.5,
      why: '${j['why'] ?? ''}',
      sources: [for (final s in (j['sources'] as List? ?? const [])) '$s'],
      signals: sig is List
          ? {for (final s in sig) ?pick(ImintSignal.values, s)}
          : const {ImintSignal.vehicles, ImintSignal.construction},
      priority: (j['priority'] as num?)?.toInt() ?? 2,
    );
  }
}

// ───────────────────────────────────────────────────────────── Medidas ──

abstract final class ImintGrid {
  /// Celdas por lado (8 × 8 = 64; en un recuadro de 5 km, ~600 m cada una).
  static const n = 8;
  static const cells = n * n;

  /// Índice de celda (fila 0 = norte, columna 0 = oeste).
  static int index(int row, int col) => row * n + col;
  static (int, int) rowCol(int i) => (i ~/ n, i % n);

  /// «al noreste», «en el centro»… para explicar dónde.
  static String where(Iterable<int> cells) {
    final list = cells.toList();
    if (list.isEmpty) return 'en el recuadro';
    var r = 0.0, c = 0.0;
    for (final i in list) {
      final (a, b) = rowCol(i);
      r += a;
      c += b;
    }
    r /= list.length;
    c /= list.length;
    const third = n / 3;
    final ns = r < third ? 'norte' : (r >= 2 * third ? 'sur' : '');
    final ew = c < third ? 'oeste' : (c >= 2 * third ? 'este' : '');
    if (ns.isEmpty && ew.isEmpty) return 'en el centro';
    if (ns.isEmpty) return 'al $ew';
    if (ew.isEmpty) return 'al $ns';
    // «noroeste», «noreste», «suroeste», «sureste» (no «norteoeste»).
    return 'al ${ns == 'norte' ? 'nor' : 'sur'}$ew';
  }
}

enum ImintSensor {
  s1('Radar Sentinel-1'),
  s2('Óptico Sentinel-2');

  const ImintSensor(this.label);
  final String label;
}

/// Lo medido en una pasada sobre un sitio: un número por celda.
///
/// Radar ([ImintSensor.s1]): [main] = media de VV en dB relativos (amplitud
/// del GRD, no calibrada: solo se compara dentro de la misma órbita),
/// [bright] = fracción de píxeles muy brillantes (metal), [aux] = media de VH.
///
/// Óptico ([ImintSensor.s2]): [main] = NDVI medio, [bright] = fracción de
/// suelo desnudo o construido, [aux] = textura (contraste entre píxeles
/// vecinos, sube con vehículos aparcados y obras).
///
/// Una celda es null si no hay datos (fuera de la pasada, nube, nieve).
class SceneMeasure {
  const SceneMeasure({
    required this.siteId,
    required this.sceneId,
    required this.at,
    required this.sensor,
    required this.main,
    this.bright = const [],
    this.aux = const [],
    this.track,
    this.valid = 1,
    this.cloud = 0,
    this.snow = 0,
  });

  final String siteId;
  final String sceneId;
  final DateTime at;
  final ImintSensor sensor;

  /// Radar: «asc:88» o «desc:131» (solo se compara con la misma).
  /// Óptico: null.
  final String? track;

  /// Fracción del recuadro con datos útiles (0–1).
  final double valid;

  /// Óptico: fracción con nube o sombra de nube, y con nieve.
  final double cloud;
  final double snow;

  final List<double?> main;
  final List<double?> bright;
  final List<double?> aux;

  /// La serie con la que se compara esta medida.
  String get seriesKey => sensor == ImintSensor.s1 ? 's1:${track ?? '?'}' : 's2';

  static List<double?> _list(Object? j) => [
    for (final v in (j as List? ?? const [])) v is num ? v.toDouble() : null,
  ];

  static List<double?> _round(List<double?> v, int digits) => [
    for (final x in v) x == null ? null : double.parse(x.toStringAsFixed(digits)),
  ];

  Map<String, Object?> toJson() => {
    'site': siteId,
    'scene': sceneId,
    'at': at.toUtc().toIso8601String(),
    'sensor': sensor.name,
    'track': ?track,
    'valid': double.parse(valid.toStringAsFixed(3)),
    if (cloud > 0) 'cloud': double.parse(cloud.toStringAsFixed(3)),
    if (snow > 0) 'snow': double.parse(snow.toStringAsFixed(3)),
    'main': _round(main, 3),
    if (bright.isNotEmpty) 'bright': _round(bright, 4),
    if (aux.isNotEmpty) 'aux': _round(aux, 3),
  };

  static SceneMeasure? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse('${j['at']}');
    final sensor = ImintSensor.values.where((s) => s.name == j['sensor']).firstOrNull;
    if (j['site'] is! String || j['scene'] is! String || at == null || sensor == null) return null;
    return SceneMeasure(
      siteId: j['site'] as String,
      sceneId: j['scene'] as String,
      at: at,
      sensor: sensor,
      track: j['track'] as String?,
      valid: (j['valid'] as num?)?.toDouble() ?? 1,
      cloud: (j['cloud'] as num?)?.toDouble() ?? 0,
      snow: (j['snow'] as num?)?.toDouble() ?? 0,
      main: _list(j['main']),
      bright: _list(j['bright']),
      aux: _list(j['aux']),
    );
  }
}

// ───────────────────────────────────────────────────────────── Cambios ──

enum ChangeKind {
  vehiclesUp('Más vehículos o material', 'Sube la señal de radar del metal: algo se llena (vehículos, contenedores, obra).'),
  vehiclesDown('Menos vehículos o material', 'Baja la señal del metal: algo se vacía o se ha ido.'),
  construction('Obras o edificios nuevos', 'Aparece suelo construido o removido donde antes no había.'),
  clearing('Desbroce o camino nuevo', 'Desaparece la vegetación de forma duradera (tala, explanada, camino).'),
  ships('Cambio de barcos', 'Cambia el número de objetos brillantes en el agua del puerto.'),
  aircraft(
    'Cambio de aviones grandes',
    'Cambia de forma duradera el número de aviones grandes (30 m o más) contados a 10 m en las plataformas.',
  ),
  flooding('Agua o inundación', 'Aparece agua donde no la había.'),
  burn('Quemado', 'Señal de incendio o zona quemada.'),
  other('Cambio sin clasificar', 'Algo cambió de forma duradera, sin una causa clara.');

  const ChangeKind(this.label, this.meaning);
  final String label;
  final String meaning;
}

enum ChangeLevel {
  info('Para saber'),
  watch('Vigilar'),
  warning('Importante');

  const ChangeLevel(this.label);
  final String label;
}

/// Un cambio detectado en un sitio, con todo lo medido que lo sostiene.
class SiteChange {
  const SiteChange({
    required this.id,
    required this.siteId,
    required this.kind,
    required this.level,
    required this.sensor,
    required this.since,
    required this.at,
    required this.cells,
    required this.confidence,
    required this.summary,
    this.track,
    this.areaHa = 0,
    this.magnitude = 0,
    this.beforeScene,
    this.afterScene,
    this.beforeAt,
    this.afterAt,
    this.measures = const {},
  });

  /// Estable: el mismo cambio en vueltas sucesivas conserva su id.
  final String id;
  final String siteId;
  final ChangeKind kind;
  final ChangeLevel level;
  final ImintSensor sensor;
  final String? track;

  /// Primera pasada en la que se vio y la última que lo confirma.
  final DateTime since;
  final DateTime at;

  /// Celdas afectadas (índices de [ImintGrid]).
  final List<int> cells;
  final double areaHa;

  /// Fuerza del cambio (estadístico t o desviaciones robustas).
  final double magnitude;

  /// 0–1: cuánto se sostiene (pasadas que lo confirman, celdas vecinas…).
  final double confidence;

  /// Frase determinista en español, sin IA.
  final String summary;

  /// Escenas de antes y después para enseñarlo (ids del catálogo).
  final String? beforeScene;
  final String? afterScene;
  final DateTime? beforeAt;
  final DateTime? afterAt;

  /// Los números en los que se apoya (los únicos que la IA puede citar).
  final Map<String, num> measures;

  Map<String, Object?> toJson() => {
    'id': id,
    'site': siteId,
    'kind': kind.name,
    'level': level.name,
    'sensor': sensor.name,
    'track': ?track,
    'since': since.toUtc().toIso8601String(),
    'at': at.toUtc().toIso8601String(),
    'cells': cells,
    'areaHa': areaHa,
    'magnitude': magnitude,
    'confidence': confidence,
    'summary': summary,
    'before': ?beforeScene,
    'after': ?afterScene,
    'beforeAt': ?beforeAt?.toUtc().toIso8601String(),
    'afterAt': ?afterAt?.toUtc().toIso8601String(),
    'measures': measures,
  };

  static SiteChange? fromJson(Object? j) {
    if (j is! Map) return null;
    T? pick<T extends Enum>(List<T> values, Object? v) => values.where((e) => e.name == '$v').firstOrNull;
    final kind = pick(ChangeKind.values, j['kind']);
    final level = pick(ChangeLevel.values, j['level']);
    final sensor = pick(ImintSensor.values, j['sensor']);
    final since = DateTime.tryParse('${j['since']}');
    final at = DateTime.tryParse('${j['at']}');
    if (j['id'] is! String || j['site'] is! String || kind == null || level == null || sensor == null) return null;
    if (since == null || at == null) return null;
    final m = j['measures'];
    return SiteChange(
      id: j['id'] as String,
      siteId: j['site'] as String,
      kind: kind,
      level: level,
      sensor: sensor,
      track: j['track'] as String?,
      since: since,
      at: at,
      cells: [for (final c in (j['cells'] as List? ?? const [])) if (c is num) c.toInt()],
      areaHa: (j['areaHa'] as num?)?.toDouble() ?? 0,
      magnitude: (j['magnitude'] as num?)?.toDouble() ?? 0,
      confidence: (j['confidence'] as num?)?.toDouble() ?? 0,
      summary: '${j['summary'] ?? ''}',
      beforeScene: j['before'] as String?,
      afterScene: j['after'] as String?,
      beforeAt: DateTime.tryParse('${j['beforeAt'] ?? ''}'),
      afterAt: DateTime.tryParse('${j['afterAt'] ?? ''}'),
      measures: m is Map ? {for (final e in m.entries) if (e.value is num) '${e.key}': e.value as num} : const {},
    );
  }
}

/// Cómo está cada sitio ahora.
class SiteStatus {
  const SiteStatus({
    required this.siteId,
    this.lastS1,
    this.lastS2,
    this.scenes = 0,
    this.note,
  });
  final String siteId;

  /// Última pasada medida de cada sensor.
  final DateTime? lastS1;
  final DateTime? lastS2;

  /// Pasadas guardadas en su serie.
  final int scenes;

  /// Problema de la última vuelta (sin pasada, nubes, servidor…), si lo hubo.
  final String? note;
}

// ─────────────────────────────────────────────────── Recuentos a 10 m ──

/// Un recuento automático de objetos grandes en una pasada a 10 m: aviones
/// de 30 m o más en las plataformas de un aeródromo ([VhrClass.largeAircraft])
/// o barcos en el agua de un puerto ([VhrClass.ship]). Los cazas (unos 20 m,
/// 2 píxeles) no se cuentan: a 10 m no se ven.
///
/// [boxes] van en coordenadas 0–1 del recuadro del sitio (ImintSite.box; x
/// hacia el este e y hacia el sur, esquina superior izquierda). Llevan
/// también los reflectores fijos (grúas, muelles, hangares) con estado
/// «descartado» y su nota: no cuentan en [count], pero se pueden enseñar.
class ObjectCount {
  const ObjectCount({
    required this.siteId,
    required this.sceneId,
    required this.at,
    required this.sensor,
    required this.cls,
    required this.count,
    this.boxes = const [],
    this.track,
    this.valid = 1,
    this.joinedScene,
  });

  final String siteId;
  final String sceneId;
  final DateTime at;
  final ImintSensor sensor;

  /// [VhrClass.largeAircraft] o [VhrClass.ship].
  final VhrClass cls;

  /// Objetos contados (sin los reflectores fijos).
  final int count;
  final List<VhrBox> boxes;

  /// Radar: «asc:88»… (los reflectores fijos se buscan en la misma órbita).
  final String? track;

  /// Fracción de la máscara (plataformas o agua) con datos en esta pasada.
  final double valid;

  /// Radar y óptico del mismo día juntos: la escena óptica.
  final String? joinedScene;

  /// La serie de reflectores fijos: cada órbita de radar aparte, el óptico en una.
  String get seriesKey => sensor == ImintSensor.s1 ? 's1:${track ?? '?'}' : 's2';

  /// Los recuadros que cuentan (sin los reflectores fijos).
  List<VhrBox> get counted => [
    for (final b in boxes)
      if (b.status != VhrBoxStatus.rejected) b,
  ];

  /// Reflectores fijos quitados.
  int get fixed => boxes.length - counted.length;

  ObjectCount copyWith({int? count, List<VhrBox>? boxes, String? joinedScene}) => ObjectCount(
    siteId: siteId,
    sceneId: sceneId,
    at: at,
    sensor: sensor,
    cls: cls,
    count: count ?? this.count,
    boxes: boxes ?? this.boxes,
    track: track,
    valid: valid,
    joinedScene: joinedScene ?? this.joinedScene,
  );

  Map<String, Object?> toJson() => {
    'site': siteId,
    'scene': sceneId,
    'at': at.toUtc().toIso8601String(),
    'sensor': sensor.name,
    'cls': cls.name,
    'count': count,
    'boxes': [for (final b in boxes) b.toJson()],
    'track': ?track,
    'valid': double.parse(valid.toStringAsFixed(3)),
    'joined': ?joinedScene,
  };

  static ObjectCount? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse('${j['at']}');
    final sensor = ImintSensor.values.where((s) => s.name == j['sensor']).firstOrNull;
    final cls = VhrClass.values.where((c) => c.name == j['cls']).firstOrNull;
    if (j['site'] is! String || j['scene'] is! String || at == null || sensor == null || cls == null) return null;
    final boxes = [for (final b in (j['boxes'] as List? ?? const [])) ?VhrBox.fromJson(b)];
    return ObjectCount(
      siteId: j['site'] as String,
      sceneId: j['scene'] as String,
      at: at,
      sensor: sensor,
      cls: cls,
      count: (j['count'] as num?)?.toInt() ?? boxes.where((b) => b.status != VhrBoxStatus.rejected).length,
      boxes: boxes,
      track: j['track'] as String?,
      valid: (j['valid'] as num?)?.toDouble() ?? 1,
      joinedScene: j['joined'] as String?,
    );
  }
}

/// Los recuentos a 10 m de un sitio, para la pantalla y el informe.
class SiteCounts {
  const SiteCounts({
    required this.siteId,
    this.latest = const {},
    this.series = const {},
    this.baseline = const {},
    this.note,
  });
  final String siteId;

  /// El último recuento de cada clase, con sus recuadros (radar y óptico del
  /// mismo día, juntos).
  final Map<VhrClass, ObjectCount> latest;

  /// Serie corta para el gráfico, de la más antigua a la más nueva (sin
  /// recuadros).
  final Map<VhrClass, List<ObjectCount>> series;

  /// Mediana de la línea base de cada clase, si ya la hay.
  final Map<VhrClass, double> baseline;

  /// Por qué no se cuenta (sin máscara, sin pasadas…), si es el caso.
  final String? note;
}

/// El tablero del vigía por satélite.
class ImintBoard extends AppEvent {
  const ImintBoard({
    required super.source,
    required super.at,
    required this.sites,
    required this.status,
    required this.changes,
    this.explanations = const {},
    this.usedToday = 0,
    this.budgetToday = 0,
    this.note,
    this.active = const [],
    this.lastReport,
    this.counts = const {},
  });

  /// Todos los sitios vigilados: los del catálogo y los que añadió el usuario
  /// (estos con id que empieza por «user-»).
  final List<ImintSite> sites;
  final Map<String, SiteStatus> status;

  /// Recuentos a 10 m (aviones grandes y barcos) por id de sitio.
  final Map<String, SiteCounts> counts;

  /// Zonas en seguimiento activo.
  final List<ImintActiveZone> active;

  /// Último informe periódico, si lo hay.
  final ImintReport? lastReport;

  /// Cambios de los últimos 60 días, lo más reciente primero.
  final List<SiteChange> changes;

  /// Explicaciones por id de cambio: la del móvil (o «reglas») y, si se
  /// pidió, la segunda opinión.
  final Map<String, List<ImintExplanation>> explanations;

  /// Datos gastados hoy y tope diario, en bytes.
  final int usedToday;
  final int budgetToday;

  /// Aviso general de la última vuelta (tope de datos, sin conexión…).
  final String? note;

  @override
  bool get keepHistory => false;
}

/// Lo pide la pantalla: explicar un cambio (con la IA del móvil o, si
/// [cloud], con la segunda opinión en la nube). El vigía prepara las
/// imágenes y publica el [ImintExplainRequest].
class ImintAsk extends AppEvent {
  const ImintAsk({required super.source, required super.at, required this.changeId, this.cloud = false});
  final String changeId;
  final bool cloud;
}

// ──────────────────────────────────────────────── Explicación con IA ──

/// Pide a la IA que explique un cambio mirando las dos imágenes. El texto
/// del sitio y las medidas van como datos; la IA solo puede citar números
/// que estén en [SiteChange.measures].
class ImintExplainRequest extends AppEvent {
  const ImintExplainRequest({
    required super.source,
    required super.at,
    required this.id,
    required this.site,
    required this.change,
    required this.before,
    required this.after,
    required this.beforeLabel,
    required this.afterLabel,
    this.cloud = false,
  });
  final String id;
  final ImintSite site;
  final SiteChange change;

  /// PNG del antes y del después (mismo recuadro y tamaño).
  final List<int> before;
  final List<int> after;

  /// «Radar · 2/12/2026», «Óptico · 15/12/2026».
  final String beforeLabel;
  final String afterLabel;

  /// true: segunda opinión con el modelo en la nube del usuario.
  final bool cloud;
}

enum ImintConfidence {
  low('baja'),
  medium('media'),
  high('alta');

  const ImintConfidence(this.label);
  final String label;
}

/// La explicación: lo que había, lo que hay, qué puede ser y qué no se
/// puede saber. [by] dice quién la escribió (modelo y versión, o «reglas»).
class ImintExplanation {
  const ImintExplanation({
    required this.before,
    required this.now,
    required this.change,
    required this.causes,
    required this.cannotTell,
    required this.confidence,
    required this.by,
    this.cloud = false,
    this.problems = const [],
  });
  final String before;
  final String now;
  final String change;
  final List<String> causes;
  final String cannotTell;
  final ImintConfidence confidence;
  final String by;

  /// Segunda opinión en la nube.
  final bool cloud;

  /// Lo que la validación quitó o corrigió (cifras inventadas, recuentos…).
  final List<String> problems;

  Map<String, Object?> toJson() => {
    'before': before,
    'now': now,
    'change': change,
    'causes': causes,
    'cannotTell': cannotTell,
    'confidence': confidence.name,
    'by': by,
    if (cloud) 'cloud': true,
    if (problems.isNotEmpty) 'problems': problems,
  };

  static ImintExplanation? fromJson(Object? j) {
    if (j is! Map) return null;
    final c = ImintConfidence.values.where((e) => e.name == j['confidence']).firstOrNull ?? ImintConfidence.low;
    return ImintExplanation(
      before: '${j['before'] ?? ''}',
      now: '${j['now'] ?? ''}',
      change: '${j['change'] ?? ''}',
      causes: [for (final s in (j['causes'] as List? ?? const [])) '$s'],
      cannotTell: '${j['cannotTell'] ?? ''}',
      confidence: c,
      by: '${j['by'] ?? ''}',
      cloud: j['cloud'] == true,
      problems: [for (final s in (j['problems'] as List? ?? const [])) '$s'],
    );
  }
}

class ImintExplainResult extends AppEvent {
  const ImintExplainResult({
    required super.source,
    required super.at,
    required this.id,
    this.explanation,
    this.failed,
  });
  final String id;
  final ImintExplanation? explanation;
  final String? failed;
}
