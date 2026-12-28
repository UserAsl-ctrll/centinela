/// El libro de pronósticos: una sola clase para todos y un solo registro.
///
/// Cada pronóstico congela su pregunta, su plazo, su probabilidad y la regla
/// con la que se sabrá si acertó. Al vencer, la regla lo resuelve sola; lo
/// que no se puede comprobar se anula y se cuenta aparte, nunca como «no
/// pasó». Lo que solo tiene palabras («probable») se apunta sin número: se
/// cuenta cuántas veces pasa, pero no entra en la nota.
library;

import 'dart:math' as math;

import 'events.dart';

/// Un pronóstico con criterio y fecha de resolución, para poder puntuarlo.
class Forecast {
  const Forecast({
    required this.id,
    required this.question,
    required this.criterion,
    required this.refClass,
    required this.createdAt,
    required this.resolveBy,
    required this.history,
    this.outcome,
    this.resolvedAt,
    this.voided = false,
    this.voidReason,
    this.caseId,
    this.hypothesisId,
    this.baseRate,
    this.word,
    this.rule,
    this.known = const [],
    this.emitter = '',
    this.evidence,
  });
  final String id;
  final String question;

  /// Qué cuenta como «sí».
  final String criterion;

  /// Clase de referencia (tipo de suceso × región) para la tasa base.
  final String refClass;
  final DateTime createdAt;
  final DateTime resolveBy;

  /// Probabilidades dadas a lo largo del tiempo. Vacío: solo hay palabras.
  final List<({DateTime at, double p})> history;
  final bool? outcome;
  final DateTime? resolvedAt;

  /// No se pudo comprobar: no se puntúa.
  final bool voided;
  final String? voidReason;
  final String? caseId;
  final String? hypothesisId;

  /// Lo que pasa de normal (para saber si las señales aportan algo).
  final double? baseRate;

  /// El grado en palabras, cuando no hay número («Probable»).
  final String? word;

  /// Cómo se comprueba solo (null: lo resuelve quien lo registró o tú).
  final ResolutionRule? rule;

  /// Lo que ya estaba al abrirlo y por tanto no cuenta como nuevo.
  final List<String> known;

  /// Quién lo hizo: `base`, `situation`, `foresight`, `views`, `cases`…
  final String emitter;

  /// Qué lo resolvió.
  final String? evidence;

  bool get resolved => outcome != null;
  bool get open => !resolved && !voided;

  /// Tiene un número que se puede puntuar.
  bool get calibrated => history.isNotEmpty;

  /// La probabilidad que se puntúa: la media de todas las dadas (como en los
  /// torneos de pronóstico), para no premiar cambiar de opinión a última hora.
  double get p => history.isEmpty ? 0.5 : history.map((h) => h.p).reduce((a, b) => a + b) / history.length;

  double get latest => history.isEmpty ? 0.5 : history.last.p;

  Forecast copyWith({
    List<({DateTime at, double p})>? history,
    bool? outcome,
    DateTime? resolvedAt,
    bool? voided,
    String? voidReason,
    List<String>? known,
    String? evidence,
  }) => Forecast(
    id: id,
    question: question,
    criterion: criterion,
    refClass: refClass,
    createdAt: createdAt,
    resolveBy: resolveBy,
    history: history ?? this.history,
    outcome: outcome ?? this.outcome,
    resolvedAt: resolvedAt ?? this.resolvedAt,
    voided: voided ?? this.voided,
    voidReason: voidReason ?? this.voidReason,
    caseId: caseId,
    hypothesisId: hypothesisId,
    baseRate: baseRate,
    word: word,
    rule: rule,
    known: known ?? this.known,
    emitter: emitter,
    evidence: evidence ?? this.evidence,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'q': question,
    'c': criterion,
    'k': refClass,
    'at': createdAt.toIso8601String(),
    'by': resolveBy.toIso8601String(),
    'h': [
      for (final h in history) [h.at.toIso8601String(), h.p],
    ],
    'o': ?outcome,
    'ra': resolvedAt?.toIso8601String(),
    if (voided) 'v': true,
    'vr': ?voidReason,
    'case': ?caseId,
    'hyp': ?hypothesisId,
    'b': ?baseRate,
    'w': ?word,
    'r': ?rule?.toJson(),
    if (known.isNotEmpty) 'kn': known,
    if (emitter.isNotEmpty) 'e': emitter,
    'ev': ?evidence,
  };

  static Forecast? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse('${j['at']}');
    final by = DateTime.tryParse('${j['by']}');
    if (at == null || by == null || j['id'] is! String) return null;
    return Forecast(
      id: j['id'] as String,
      question: '${j['q'] ?? ''}',
      criterion: '${j['c'] ?? ''}',
      refClass: '${j['k'] ?? 'general'}',
      createdAt: at,
      resolveBy: by,
      history: [
        for (final h in (j['h'] as List? ?? const []))
          if (h is List && h.length == 2 && DateTime.tryParse('${h[0]}') != null && h[1] is num)
            (at: DateTime.parse('${h[0]}'), p: (h[1] as num).toDouble()),
      ],
      outcome: j['o'] as bool?,
      resolvedAt: DateTime.tryParse('${j['ra']}'),
      voided: j['v'] == true,
      voidReason: j['vr'] as String?,
      caseId: j['case'] as String?,
      hypothesisId: j['hyp'] as String?,
      baseRate: (j['b'] as num?)?.toDouble(),
      word: j['w'] as String?,
      rule: ResolutionRule.fromJson(j['r']),
      known: [for (final x in (j['kn'] as List? ?? const [])) '$x'],
      emitter: '${j['e'] ?? ''}',
      evidence: j['ev'] as String?,
    );
  }
}

enum ResolutionKind {
  /// Un terremoto de magnitud [ResolutionRule.min] o más.
  quake,

  /// Un nivel de clima espacial de NOAA (letra G, R o S).
  swpc,

  /// Un aviso que no estaba al abrir la pregunta (EASA, embajadas).
  newItem,

  /// Un incidente confirmado del flanco este.
  east,

  /// Lo resuelve otra parte de la app (un caso, el historial de actos).
  other,

  /// Lo tiene que decir una persona.
  manual,
}

/// Cómo comprueba la app, sola, si algo pasó.
class ResolutionRule {
  const ResolutionRule({
    required this.kind,
    this.feed = '',
    this.min = 0,
    this.scale = '',
    this.dim = '',
    this.suffix = '',
    this.memoryDays = 1,
  });
  final ResolutionKind kind;

  /// La fuente que hay que estar leyendo para poder decir «no pasó».
  final String feed;
  final double min;
  final String scale;
  final String dim;
  final String suffix;

  /// Cuántos días hacia atrás enseña la fuente: si un día no hay red, lo de
  /// ayer aún se ve mañana.
  final int memoryDays;

  bool get automatic => kind != ResolutionKind.manual && kind != ResolutionKind.other;

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    if (feed.isNotEmpty) 'feed': feed,
    if (min != 0) 'min': min,
    if (scale.isNotEmpty) 'scale': scale,
    if (dim.isNotEmpty) 'dim': dim,
    if (suffix.isNotEmpty) 'suffix': suffix,
    if (memoryDays != 1) 'memory': memoryDays,
  };

  static ResolutionRule? fromJson(Object? j) {
    if (j is! Map) return null;
    final kind = ResolutionKind.values.where((k) => k.name == j['kind']).firstOrNull;
    if (kind == null) return null;
    return ResolutionRule(
      kind: kind,
      feed: '${j['feed'] ?? ''}',
      min: (j['min'] as num?)?.toDouble() ?? 0,
      scale: '${j['scale'] ?? ''}',
      dim: '${j['dim'] ?? ''}',
      suffix: '${j['suffix'] ?? ''}',
      memoryDays: (j['memory'] as num?)?.toInt() ?? 1,
    );
  }
}

/// Otra parte registra (o resuelve) un pronóstico: el registro es común.
class RegisterForecast extends AppEvent {
  const RegisterForecast({
    required super.source,
    required super.at,
    required this.id,
    required this.question,
    required this.criterion,
    required this.refClass,
    required this.probability,
    required this.resolveBy,
    this.outcome,
    this.voided = false,
    this.voidReason,
    this.baseRate,
    this.word,
    this.rule,
    this.known = const [],
    this.emitter = '',
    this.full,
  });

  /// Un pronóstico entero, tal como estaba guardado (para traerlo al libro
  /// común sin perder su fecha ni su historia).
  RegisterForecast.whole(Forecast f, {required super.source, required super.at})
    : id = f.id,
      question = f.question,
      criterion = f.criterion,
      refClass = f.refClass,
      probability = f.calibrated ? f.latest : null,
      resolveBy = f.resolveBy,
      outcome = f.outcome,
      voided = f.voided,
      voidReason = f.voidReason,
      baseRate = f.baseRate,
      word = f.word,
      rule = f.rule,
      known = f.known,
      emitter = f.emitter,
      full = f;

  final String id;
  final String question;
  final String criterion;
  final String refClass;

  /// Null: solo hay palabras («sin calibrar»).
  final double? probability;
  final DateTime resolveBy;

  /// Si se da, lo resuelve.
  final bool? outcome;

  /// true: se anula (no se puede comprobar).
  final bool voided;
  final String? voidReason;
  final double? baseRate;
  final String? word;
  final ResolutionRule? rule;
  final List<String> known;
  final String emitter;
  final Forecast? full;
}

/// Orden: una persona dice si algo pasó (preguntas que la app no puede
/// comprobar sola). Con [happened] null, se anula.
class ResolveForecast extends AppEvent {
  const ResolveForecast({required super.source, required super.at, required this.id, required this.happened});
  final String id;
  final bool? happened;
}

/// Un tramo de la curva de calibración.
class CalibrationBin {
  const CalibrationBin({required this.low, required this.high, required this.n, required this.meanP, required this.frequency, required this.enough});
  final double low;
  final double high;
  final int n;
  final double meanP;

  /// Cuántas veces pasó de verdad.
  final double frequency;

  /// Hay muestras suficientes para fiarse del tramo.
  final bool enough;
}

abstract final class Scoring {
  /// Muestras mínimas por clase de referencia y por tramo de calibración.
  static const minN = 5;

  static List<Forecast> scorable(Iterable<Forecast> f) => [
    for (final x in f)
      if (x.resolved && !x.voided && x.calibrated) x,
  ];

  static double _o(Forecast f) => f.outcome! ? 1 : 0;

  /// Puntuación de Brier: media de (p − resultado)². 0 es perfecto.
  static double? brier(Iterable<Forecast> f) {
    final s = scorable(f);
    if (s.isEmpty) return null;
    return s.map((x) => math.pow(x.p - _o(x), 2).toDouble()).reduce((a, b) => a + b) / s.length;
  }

  /// Tasa base de una clase, sin contar [except] (deja-uno-fuera).
  static double? baseRate(Iterable<Forecast> f, {String? refClass, Forecast? except}) {
    final s = [
      for (final x in scorable(f))
        if (x.id != except?.id && (refClass == null || x.refClass == refClass)) x,
    ];
    if (s.isEmpty) return null;
    return s.where((x) => x.outcome!).length / s.length;
  }

  /// Brier Skill Score frente a la tasa base ingenua: para cada pronóstico,
  /// la referencia es la tasa base de su clase (con ≥[minN] casos; si no, la
  /// global; si no, 50 %). > 0 = aporta algo; ≤ 0 = no mejora a decir
  /// siempre la tasa base.
  static double? brierSkill(Iterable<Forecast> f) {
    final s = scorable(f);
    final b = brier(s);
    if (b == null) return null;
    var ref = 0.0;
    for (final x in s) {
      final inClass = s.where((y) => y.refClass == x.refClass && y.id != x.id).length;
      final r = (inClass >= minN ? baseRate(s, refClass: x.refClass, except: x) : baseRate(s, except: x)) ?? 0.5;
      ref += math.pow(r - _o(x), 2).toDouble();
    }
    ref /= s.length;
    if (ref == 0) return null;
    return 1 - b / ref;
  }

  /// Puntuación logarítmica media (más alta es mejor; 0 es perfecto).
  static double? logScore(Iterable<Forecast> f) {
    final s = scorable(f);
    if (s.isEmpty) return null;
    double ln(Forecast x) {
      final p = x.p.clamp(0.01, 0.99).toDouble();
      return math.log(x.outcome! ? p : 1 - p);
    }

    return s.map(ln).reduce((a, b) => a + b) / s.length;
  }

  /// Curva de calibración en tramos de 10 %.
  static List<CalibrationBin> calibration(Iterable<Forecast> f) {
    final s = scorable(f);
    return [
      for (var i = 0; i < 10; i++)
        () {
          final lo = i / 10, hi = (i + 1) / 10;
          final inBin = s.where((x) => x.p >= lo && (x.p < hi || (i == 9 && x.p <= 1))).toList();
          return CalibrationBin(
            low: lo,
            high: hi,
            n: inBin.length,
            meanP: inBin.isEmpty ? 0 : inBin.map((x) => x.p).reduce((a, b) => a + b) / inBin.length,
            frequency: inBin.isEmpty ? 0 : inBin.where((x) => x.outcome!).length / inBin.length,
            enough: inBin.length >= minN,
          );
        }(),
    ];
  }
}

/// El libro entero, con su nota. Lo publica el módulo de pronósticos.
class ForecastBook extends AppEvent {
  ForecastBook({required super.source, required super.at, required List<Forecast> all}) : all = List.unmodifiable(all);

  /// Del más nuevo al más viejo.
  final List<Forecast> all;

  /// Con menos resueltos que esto no se da nota.
  static const minResolved = 30;

  /// Para decir si las señales mejoran la tasa base.
  static const minAdjusted = 20;

  late final List<Forecast> open = [for (final f in all) if (f.open) f];

  /// Se sabe si pasaron (con o sin número).
  late final List<Forecast> resolved = [for (final f in all) if (f.resolved && !f.voided) f];

  /// No se pudieron comprobar: ni aciertos ni fallos.
  late final List<Forecast> voided = [for (final f in all) if (f.voided) f];

  /// Resueltos que además tenían un número: los que dan la nota.
  late final List<Forecast> scored = Scoring.scorable(all);

  /// Vencidos que esperan tu respuesta.
  List<Forecast> waiting(DateTime now) => [
    for (final f in open)
      if (now.isAfter(f.resolveBy)) f,
  ];

  bool get enough => scored.length >= minResolved;

  /// 0 es perfecto; decir siempre 50 % da 0,25.
  late final double? brier = Scoring.brier(all);

  late final List<Forecast> _adjusted = [
    for (final f in scored)
      if (f.baseRate != null && (f.p - f.baseRate!).abs() > 0.005) f,
  ];

  /// Cuántos resueltos se apartaron de la tasa base.
  int get adjusted => _adjusted.length;

  /// Mejora sobre decir siempre la tasa base: solo cuentan los pronósticos
  /// que se apartaron de ella. Más de 0, las señales aportan; null, pocos.
  late final double? skill = () {
    if (_adjusted.length < minAdjusted) return null;
    double miss(double p, Forecast f) => math.pow(p - (f.outcome! ? 1 : 0), 2).toDouble();
    final ref = _adjusted.map((f) => miss(f.baseRate!, f)).reduce((a, b) => a + b);
    if (ref == 0) return null;
    return 1 - _adjusted.map((f) => miss(f.p, f)).reduce((a, b) => a + b) / ref;
  }();

  late final List<CalibrationBin> calibration = Scoring.calibration(all);

  /// Resueltos de una clase (para «n casos ya comprobados»).
  int scoredOf(String refClass) => scored.where((f) => f.refClass == refClass).length;

  /// El último de una serie (`sit:quake7`, `base:geomag3`…).
  Forecast? latestOf(String series) => all.where((f) => f.id == series || f.id.startsWith('$series@')).firstOrNull;

  /// En una frase, sin adornos.
  String get status {
    final n = scored.length;
    final gone = voided.isEmpty
        ? ''
        : ' ${voided.length} ${voided.length == 1 ? 'se anuló' : 'se anularon'} por no poder comprobarse.';
    if (n == 0) return 'Aún no hay ninguno comprobado: 0 de $minResolved.$gone';
    if (n < minResolved) return 'Aún no hay bastantes: $n de $minResolved.$gone';
    final b = brier!.toStringAsFixed(2).replaceAll('.', ',');
    final s = skill;
    final extra = s == null
        ? 'Todavía no se puede decir si las señales mejoran lo normal ($adjusted de $minAdjusted).'
        : s > 0
        ? 'Las señales mejoran la frecuencia normal un ${(s * 100).round()} %.'
        : 'Las señales no mejoran la frecuencia normal: fíate más de «lo normal».';
    return 'Nota $b con $n comprobados (0 es perfecto). $extra$gone';
  }

  @override
  bool get keepHistory => false;
}
