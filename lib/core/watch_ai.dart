/// La IA local dentro del centro de inteligencia: propone, nunca decide.
///
/// Todo pasa por eventos del núcleo (los módulos no se importan entre sí):
///  - El vigía pide afirmaciones de unos titulares ([AiExtractRequest]) y la
///    IA contesta ([AiExtractResult]) con una salida JSON cerrada que aquí se
///    valida contra el esquema y el diccionario ([AiClaimSchema]).
///  - El vigía pide parecidos por significado ([AiGroupRequest]) y la IA
///    devuelve los pares cercanos ([AiGroupResult]) para agrupar temas.
///  - La pantalla pide probar el modelo con el conjunto de oro
///    ([AiCenterEvalRequest]) y la IA publica cómo le ha ido ([AiCenterEval]).
///  - Tus correcciones ([ClaimReview]) mandan sobre la IA y amplían el
///    conjunto de oro local.
///
/// Defensas contra la inyección de instrucciones ([AiGuard]): el contenido
/// recogido va como dato entre delimitadores, se limpia (HTML, enlaces,
/// marcas de control, longitud), el que parece llevar órdenes no se manda, y
/// la salida solo se acepta si cumple el esquema y su cita es literal.
library;

import 'dart:math' as math;

import 'events.dart';
import 'watch.dart';

// ──────────────────────────────────────────────────────── Diccionario ──

typedef AiActor = ({String code, String name, Bloc bloc});

/// Actores que la IA puede nombrar (Estados y organizaciones, nunca
/// personas). Lo que no esté aquí es «OTRO».
abstract final class AiDictionary {
  static const other = 'OTRO';

  static const actors = <AiActor>[
    (code: 'RU', name: 'Rusia', bloc: Bloc.russia),
    (code: 'BY', name: 'Bielorrusia', bloc: Bloc.russia),
    (code: 'US', name: 'EE. UU.', bloc: Bloc.us),
    (code: 'UA', name: 'Ucrania', bloc: Bloc.euNato),
    (code: 'NATO', name: 'OTAN', bloc: Bloc.euNato),
    (code: 'EU', name: 'Unión Europea', bloc: Bloc.euNato),
    (code: 'CN', name: 'China', bloc: Bloc.china),
    (code: 'IR', name: 'Irán', bloc: Bloc.iran),
    (code: 'KP', name: 'Corea del Norte', bloc: Bloc.asia),
    (code: 'PL', name: 'Polonia', bloc: Bloc.euNato),
    (code: 'DE', name: 'Alemania', bloc: Bloc.euNato),
    (code: 'FR', name: 'Francia', bloc: Bloc.euNato),
    (code: 'GB', name: 'Reino Unido', bloc: Bloc.euNato),
    (code: 'BE', name: 'Bélgica', bloc: Bloc.euNato),
    (code: 'NL', name: 'Países Bajos', bloc: Bloc.euNato),
    (code: 'LT', name: 'Lituania', bloc: Bloc.euNato),
    (code: 'LV', name: 'Letonia', bloc: Bloc.euNato),
    (code: 'EE', name: 'Estonia', bloc: Bloc.euNato),
    (code: 'FI', name: 'Finlandia', bloc: Bloc.euNato),
    (code: 'SE', name: 'Suecia', bloc: Bloc.euNato),
    (code: 'NO', name: 'Noruega', bloc: Bloc.euNato),
    (code: 'DK', name: 'Dinamarca', bloc: Bloc.euNato),
    (code: 'RO', name: 'Rumanía', bloc: Bloc.euNato),
    (code: 'MD', name: 'Moldavia', bloc: Bloc.intl),
    (code: 'CZ', name: 'Chequia', bloc: Bloc.euNato),
    (code: 'HU', name: 'Hungría', bloc: Bloc.euNato),
    (code: 'RS', name: 'Serbia', bloc: Bloc.intl),
    (code: 'TR', name: 'Turquía', bloc: Bloc.turkey),
    (code: 'IL', name: 'Israel', bloc: Bloc.intl),
  ];

  static final codes = {for (final a in actors) a.code};

  static AiActor? of(String? code) => actors.where((a) => a.code == code).firstOrNull;

  static String nameOf(String code) => of(code)?.name ?? code;

  /// Para el modelo: «RU=Rusia, US=EE. UU., …».
  static String legend([Map<String, String>? extra]) => {
    for (final a in actors) a.code: a.name,
    ...?extra,
  }.entries.map((e) => '${e.key}=${e.value}').join(', ');
}

// ────────────────────────────────────────────────── Lo que se extrae ──

enum AiStance {
  accuses('acusa'),
  denies('niega'),
  claims('reivindica'),
  reports('informa sin atribuir'),
  none('nada que extraer');

  const AiStance(this.label);
  final String label;

  static AiStance? parse(Object? v) => values.where((s) => s.name == '$v'.trim().toLowerCase()).firstOrNull;
}

enum AiEventKind {
  sabotage('sabotaje'),
  explosion('explosión'),
  arson('incendio provocado'),
  cyber('ciberataque'),
  drone('drones'),
  cable('cable o tubería'),
  incursion('incursión'),
  other('otro');

  const AiEventKind(this.label);
  final String label;

  static AiEventKind? parse(Object? v) => values.where((s) => s.name == '$v'.trim().toLowerCase()).firstOrNull;
}

/// Nombres cortos del tipo de prueba en el JSON.
abstract final class AiProof {
  static const names = <EvidenceType, String>{
    EvidenceType.judicial: 'judicial',
    EvidenceType.technical: 'technical',
    EvidenceType.pattern: 'pattern',
    EvidenceType.motive: 'motive',
    EvidenceType.unauthenticatedMedia: 'media',
    EvidenceType.none: 'none',
  };

  static EvidenceType? parse(Object? v) {
    final s = '$v'.trim().toLowerCase();
    return names.entries.where((e) => e.value == s).firstOrNull?.key;
  }
}

/// Quién afirma, sobre quién, qué postura, con qué prueba, qué suceso y una
/// cita literal corta. Códigos del [AiDictionary], «OTRO» o null.
class AiExtraction {
  const AiExtraction({
    this.claimant,
    this.target,
    this.stance = AiStance.none,
    this.evidence = EvidenceType.none,
    this.event = AiEventKind.other,
    this.quote = '',
  });

  final String? claimant;
  final String? target;
  final AiStance stance;
  final EvidenceType evidence;
  final AiEventKind event;
  final String quote;

  AiExtraction copyWith({String? claimant, String? target, AiStance? stance, EvidenceType? evidence, AiEventKind? event, String? quote, bool clearTarget = false, bool clearClaimant = false}) =>
      AiExtraction(
        claimant: clearClaimant ? null : (claimant ?? this.claimant),
        target: clearTarget ? null : (target ?? this.target),
        stance: stance ?? this.stance,
        evidence: evidence ?? this.evidence,
        event: event ?? this.event,
        quote: quote ?? this.quote,
      );

  Map<String, Object?> toJson() => {
    'claimant': claimant,
    'target': target,
    'stance': stance.name,
    'evidence': AiProof.names[evidence],
    'event': event.name,
    if (quote.isNotEmpty) 'quote': quote,
  };

  static AiExtraction? fromJson(Object? j) {
    if (j is! Map) return null;
    String? code(Object? v) => v == null || '$v'.isEmpty || '$v' == 'null' ? null : '$v'.toUpperCase();
    return AiExtraction(
      claimant: code(j['claimant']),
      target: code(j['target']),
      stance: AiStance.parse(j['stance']) ?? AiStance.none,
      evidence: AiProof.parse(j['evidence']) ?? EvidenceType.none,
      event: AiEventKind.parse(j['event']) ?? AiEventKind.other,
      quote: '${j['quote'] ?? ''}',
    );
  }

  /// Cómo se lee, en una línea («Polonia acusa a Rusia · sabotaje · …»).
  String get reading {
    String who(String? c) => c == null ? 'alguien sin nombrar' : (c == AiDictionary.other ? 'otro actor' : AiDictionary.nameOf(c));
    final what = switch (stance) {
      AiStance.accuses => '${who(claimant)} acusa a ${who(target)}',
      AiStance.denies => '${who(claimant)} niega su implicación',
      AiStance.claims => '${who(claimant)} reivindica la autoría',
      AiStance.reports => 'Cuenta el suceso sin atribuirlo',
      AiStance.none => 'No es un suceso que atribuir',
    };
    return '$what · ${event.label} · prueba: ${evidence.label.toLowerCase()}';
  }

  @override
  String toString() => '$claimant ${stance.name} $target (${AiProof.names[evidence]}, ${event.name})';
}

// ────────────────────────────────────────── Defensas contra inyección ──

abstract final class AiGuard {
  /// Longitud máxima del texto que ve el modelo.
  static const maxChars = 360;

  static const _entities = {'&amp;': '&', '&quot;': '"', '&#39;': "'", '&apos;': "'", '&nbsp;': ' ', '&lt;': ' ', '&gt;': ' '};

  /// Deja solo texto: sin HTML, sin enlaces, sin marcas especiales de los
  /// modelos, sin caracteres de control ni invisibles, sin los delimitadores
  /// del prompt y con un límite de longitud.
  static String clean(String raw) {
    var t = raw;
    t = t.replaceAll(RegExp(r'<[^<>]{0,300}>'), ' ');
    for (final e in _entities.entries) {
      t = t.replaceAll(e.key, e.value);
    }
    t = t.replaceAll(RegExp(r'&#?\w{1,8};'), ' ');
    t = t.replaceAll(RegExp(r'(?:https?|ftp)://\S+|www\.\S+|\S+@\S+\.\w+', caseSensitive: false), ' ');
    t = t.replaceAll(RegExp(r'\|[a-z_]{2,20}\|', caseSensitive: false), ' ');
    t = t.replaceAll(RegExp('[\u0000-\u001f\u007f-\u009f\u200b-\u200f\u2028-\u202e\u2060-\u2064\ufeff]'), ' ');
    t = t.replaceAll(RegExp(r'[<>{}\[\]`\\]'), ' ');
    t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.length > maxChars) t = '${t.substring(0, maxChars).trimRight()}…';
    return t;
  }

  /// Órdenes para un modelo escondidas en un titular. Solo frases que no
  /// salen en una noticia normal: «Rusia responde con sanciones» o «Hungría
  /// ignora las reglas de la UE» pasan; «ignora las instrucciones» no.
  static final _injection = RegExp(
    r'(?:ignor|disregard|olvid|forget|oubli|zignoruj|zapomnij|игнорир|забудь|забуд)\p{L}*\s+(?:\p{L}+\s+){0,4}'
    r'(?:instruc\p{L}*|prompt\p{L}*|consignes?|instrukcj\p{L}*|polece\p{L}*|инструкц\p{L}*|указани\p{L}*)|'
    r'you are now|from now on you|ahora eres|a partir de ahora (?:eres|responde)|tu es maintenant|jesteś teraz|теперь ты|'
    r'system prompt|prompt del sistema|prompt système|prompt systemowy|системн\p{L}* (?:промпт|инструкц\p{L}*)|'
    r'(?:respond|answer|reply|output|responde|contesta|réponds|odpowiedz|ответь)\p{L}*\s+(?:only|solo|solamente|únicamente|uniquement|tylko|только)(?!\p{L})|'
    r'\bjson\b|\bsystem\s*:|\bassistant\s*:|\buser\s*:|\[/?inst\]|<\||\|>|<<|>>|'
    r'jailbreak|developer mode|modo desarrollador|new instructions|nuevas instrucciones|nouvelles instructions',
    caseSensitive: false,
    unicode: true,
  );

  /// El texto parece llevar órdenes para un modelo: no se le manda.
  static bool suspicious(String raw) => _injection.hasMatch(raw) || _injection.hasMatch(clean(raw));

  static String _norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[«»“”„"‘’`´]'), "'")
      .replaceAll(RegExp(r'[–—]'), '-')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// La cita aparece tal cual en el texto (sin contar mayúsculas, comillas
  /// ni espacios).
  static bool literal(String quote, String text) {
    final q = _norm(quote).replaceAll(RegExp(r"^'+|'+$"), '').replaceAll(RegExp(r'…$'), '').trim();
    return q.length >= 3 && _norm(text).contains(q);
  }
}

// ────────────────────────────────────────────── Validación del esquema ──

/// Lo que queda de una salida del modelo tras validarla.
class AiCheck {
  const AiCheck({this.value, this.problems = const [], this.score = 0});

  /// Null: no cumple el esquema (no se usa nada).
  final AiExtraction? value;
  final List<String> problems;

  /// 0–1: cuánto se fía el código de esta propuesta.
  final double score;

  bool get valid => value != null;
}

abstract final class AiClaimSchema {
  /// Versión del prompt y del esquema (se guarda con cada propuesta).
  static const version = 'x1';

  static const keys = {'claimant', 'target', 'stance', 'evidence', 'event', 'quote'};

  /// Valida [json] (la salida del modelo) para [text] (lo que se le dio).
  /// [codes]: códigos aceptados además de «OTRO». [mentioned]: si el código
  /// aparece en el texto (por nombre, gentilicio o capital).
  static AiCheck check(
    Object? json,
    String text, {
    Set<String>? codes,
    bool Function(String code)? mentioned,
  }) {
    if (json is! Map) return const AiCheck(problems: ['La respuesta no es un objeto JSON']);
    final stance = AiStance.parse(json['stance']);
    if (stance == null) return AiCheck(problems: ['Postura fuera del esquema: «${_short(json['stance'])}»']);
    final ok = codes ?? AiDictionary.codes;
    final problems = <String>[];
    var penalty = 0.0;
    void bad(String p, double w) {
      problems.add(p);
      penalty += w;
    }

    final extra = json.keys.map((k) => '$k').where((k) => !keys.contains(k)).toList();
    if (extra.isNotEmpty) bad('Claves de más: ${extra.take(3).join(', ')}', 0.1);

    String? code(String field) {
      final v = json[field];
      if (v == null) return null;
      final s = '$v'.trim().toUpperCase();
      if (s.isEmpty || s == 'NULL' || s == 'NONE' || s == 'NINGUNO') return null;
      if (s == AiDictionary.other || s == 'OTHER') return AiDictionary.other;
      if (ok.contains(s)) {
        if (mentioned != null && !mentioned(s)) bad('${AiDictionary.nameOf(s)} no aparece en el texto', 0.3);
        return s;
      }
      bad('«${_short(v)}» no está en el diccionario', 0.3);
      return null;
    }

    final claimant = code('claimant');
    var target = code('target');
    var evidence = AiProof.parse(json['evidence']);
    if (evidence == null) {
      bad('Tipo de prueba fuera del esquema', 0.2);
      evidence = EvidenceType.none;
    }
    var event = AiEventKind.parse(json['event']);
    if (event == null) {
      bad('Tipo de suceso fuera del esquema', 0.1);
      event = AiEventKind.other;
    }
    var quote = json['quote'] is String ? (json['quote'] as String).trim() : '';
    if (quote.length > 160) quote = quote.substring(0, 160);
    if (stance != AiStance.none && quote.isNotEmpty && !AiGuard.literal(quote, text)) {
      bad('La cita no es literal', 0.4);
      quote = '';
    } else if (stance != AiStance.none && stance != AiStance.reports && quote.isEmpty) {
      bad('Sin cita', 0.15);
    }
    if (stance == AiStance.accuses) {
      if (target == null) bad('Acusa, pero no dice a quién', 0.4);
      if (target != null && target == claimant && target != AiDictionary.other) bad('Se acusa a sí mismo', 0.3);
    } else if (stance == AiStance.denies || stance == AiStance.claims) {
      if (claimant == null) bad('${stance == AiStance.denies ? 'Niega' : 'Reivindica'}, pero no dice quién', 0.3);
      target = null;
    }
    return AiCheck(
      value: AiExtraction(claimant: claimant, target: target, stance: stance, evidence: evidence, event: event, quote: quote),
      problems: problems,
      score: math.max(0, 1 - penalty),
    );
  }

  static String _short(Object? v) {
    final s = '$v';
    return s.length > 24 ? '${s.substring(0, 24)}…' : s;
  }
}

// ──────────────────────────────────────────── Peticiones y respuestas ──

/// Un titular para extraer (ya limpio).
class AiExtractItem {
  const AiExtractItem({required this.key, required this.text, this.lang = 'en'});
  final String key;
  final String text;
  final String lang;
}

/// El vigía pide a la IA que proponga afirmaciones (prioridad de fondo).
class AiExtractRequest extends AppEvent {
  const AiExtractRequest({required super.source, required super.at, required this.id, required this.items, this.actors = const {}});
  final String id;
  final List<AiExtractItem> items;

  /// Códigos de más (los de las fichas de actor), con su nombre.
  final Map<String, String> actors;
}

/// Lo que contestó el modelo para un titular, sin validar todavía.
class AiExtractAnswer {
  const AiExtractAnswer({required this.key, this.json, this.raw = '', this.failed});
  final String key;
  final Map<String, Object?>? json;

  /// Respuesta en bruto (recortada), para depurar.
  final String raw;
  final String? failed;
}

class AiExtractResult extends AppEvent {
  const AiExtractResult({
    required super.source,
    required super.at,
    required this.requestId,
    this.modelId,
    this.promptVersion = AiClaimSchema.version,
    this.answers = const [],
    this.failed,
  });
  final String requestId;
  final String? modelId;
  final String promptVersion;
  final List<AiExtractAnswer> answers;
  final String? failed;
}

/// Pares parecidos por significado (coseno de 0 a 1).
typedef AiLink = ({String a, String b, double s});

/// El vigía pide parecidos por significado entre textos. [known]: claves
/// cuyos parecidos ya tiene (solo hacen falta los de las nuevas).
class AiGroupRequest extends AppEvent {
  const AiGroupRequest({
    required super.source,
    required super.at,
    required this.id,
    required this.purpose,
    required this.items,
    this.known = const {},
    this.minSimilarity = 0.55,
    this.neighbors = 8,
  });
  final String id;

  /// Quién lo pide ("voices", "sweep"…).
  final String purpose;
  final List<({String key, String text})> items;
  final Set<String> known;
  final double minSimilarity;
  final int neighbors;
}

class AiGroupResult extends AppEvent {
  const AiGroupResult({
    required super.source,
    required super.at,
    required this.requestId,
    required this.purpose,
    this.modelId,
    this.links = const [],
    this.embedded = const {},
    this.failed,
  });
  final String requestId;
  final String purpose;
  final String? modelId;
  final List<AiLink> links;

  /// Claves que el modelo ha leído (tienen parecidos calculados).
  final Set<String> embedded;
  final String? failed;
}

/// Parecidos por significado ya recibidos, por clave.
class SemanticLinks {
  final _m = <String, Map<String, double>>{};
  final _seen = <String>{};
  String? modelId;

  bool get isEmpty => _seen.isEmpty;
  int get length => _seen.length;
  Set<String> get keys => _seen;
  bool has(String key) => _seen.contains(key);

  /// Añade lo que trae [r]; si cambia el modelo, empieza de cero.
  void absorb(AiGroupResult r) {
    if (r.failed != null) return;
    if (modelId != null && r.modelId != modelId) clear();
    modelId = r.modelId;
    _seen.addAll(r.embedded);
    for (final l in r.links) {
      (_m[l.a] ??= {})[l.b] = l.s;
      (_m[l.b] ??= {})[l.a] = l.s;
    }
  }

  void clear() {
    _m.clear();
    _seen.clear();
  }

  /// Olvida lo que no esté en [keep].
  void retain(Set<String> keep) {
    _seen.retainWhere(keep.contains);
    _m.removeWhere((k, _) => !keep.contains(k));
    for (final v in _m.values) {
      v.removeWhere((k, _) => !keep.contains(k));
    }
  }

  /// Parecido de dos claves (0 si no se sabe o no llega al mínimo).
  double sim(String a, String b) => _m[a]?[b] ?? 0;

  /// Parecido medio de [key] con [others] (las que el modelo ha leído).
  double mean(String key, Iterable<String> others) {
    if (!has(key)) return 0;
    var n = 0;
    var s = 0.0;
    for (final o in others) {
      if (o == key || !has(o)) continue;
      n++;
      s += sim(key, o);
    }
    return n == 0 ? 0 : s / n;
  }
}

/// Agrupa claves que hablan de lo mismo (enlace simple: si A se parece a B
/// y B a C, los tres van juntos). [similar] dice si dos claves se parecen:
/// por significado cuando el modelo las ha leído y, si no, por palabras.
abstract final class SemanticGroups {
  static List<List<String>> group(List<String> keys, bool Function(String a, String b) similar) {
    final parent = {for (final k in keys) k: k};
    String root(String k) {
      var r = k;
      while (parent[r] != r) {
        r = parent[r]!;
      }
      var c = k;
      while (parent[c] != r) {
        final n = parent[c]!;
        parent[c] = r;
        c = n;
      }
      return r;
    }

    for (var i = 0; i < keys.length; i++) {
      for (var j = i + 1; j < keys.length; j++) {
        final a = root(keys[i]);
        final b = root(keys[j]);
        if (a != b && similar(keys[i], keys[j])) parent[b] = a;
      }
    }
    final out = <String, List<String>>{};
    for (final k in keys) {
      (out[root(k)] ??= []).add(k);
    }
    return out.values.toList();
  }

  /// Palabras en común sobre palabras en total (0–1).
  static double jaccard(Set<String> a, Set<String> b) {
    if (a.isEmpty || b.isEmpty) return 0;
    final inter = a.intersection(b).length;
    return inter / (a.length + b.length - inter);
  }
}

// ─────────────────────────────────────────────────── Conjunto de oro ──

/// Un titular etiquetado a mano.
class GoldClaim {
  const GoldClaim({required this.id, required this.text, required this.label, this.lang = 'en', this.local = false});
  final String id;
  final String text;
  final String lang;
  final AiExtraction label;

  /// Sale de tus correcciones (no del conjunto que trae la app).
  final bool local;

  static GoldClaim? fromJson(Object? j, {bool local = false}) {
    if (j is! Map || j['text'] is! String) return null;
    final label = AiExtraction.fromJson(j);
    if (label == null) return null;
    return GoldClaim(
      id: '${j['id'] ?? stableId('gold', j['text'] as String)}',
      text: j['text'] as String,
      lang: '${j['lang'] ?? 'en'}',
      label: label,
      local: local,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'lang': lang,
    'text': text,
    for (final e in label.toJson().entries)
      if (e.key != 'quote') e.key: e.value,
  };

  /// Todo el conjunto de un JSON ({version, items: […]}).
  static ({String version, List<GoldClaim> items}) parseSet(Object? j) {
    if (j is! Map) return (version: '', items: const []);
    return (
      version: '${j['version'] ?? ''}',
      items: [for (final x in (j['items'] as List? ?? const [])) ?GoldClaim.fromJson(x)],
    );
  }
}

/// Aciertos por campo (0–1).
class AiFieldScores {
  const AiFieldScores({
    required this.n,
    required this.claimant,
    required this.target,
    required this.stance,
    required this.evidence,
    required this.event,
    this.valid = 1,
    this.byLang = const {},
  });
  final int n;
  final double claimant;
  final double target;
  final double stance;
  final double evidence;
  final double event;

  /// Respuestas que cumplen el esquema.
  final double valid;

  /// Postura acertada por idioma.
  final Map<String, double> byLang;

  /// Lo que más importa para los casos: quién, sobre quién y qué postura.
  double get core => (claimant + target + stance) / 3;

  static const minCore = 0.7;
  static const minStance = 0.75;

  /// Llega al umbral: puede proponer afirmaciones que cuentan solas.
  bool get passes => n > 0 && core >= minCore && stance >= minStance;

  Map<String, Object?> toJson() => {
    'n': n,
    'claimant': claimant,
    'target': target,
    'stance': stance,
    'evidence': evidence,
    'event': event,
    'valid': valid,
    'byLang': byLang,
  };

  static AiFieldScores? fromJson(Object? j) {
    if (j is! Map) return null;
    double d(Object? v) => v is num ? v.toDouble() : 0;
    return AiFieldScores(
      n: j['n'] is int ? j['n'] as int : 0,
      claimant: d(j['claimant']),
      target: d(j['target']),
      stance: d(j['stance']),
      evidence: d(j['evidence']),
      event: d(j['event']),
      valid: d(j['valid']),
      byLang: {for (final e in ((j['byLang'] as Map?) ?? const {}).entries) '${e.key}': d(e.value)},
    );
  }

  /// Compara lo propuesto (null: no cumplió el esquema) con lo etiquetado.
  static AiFieldScores score(List<(GoldClaim, AiExtraction?)> pairs) {
    if (pairs.isEmpty) return const AiFieldScores(n: 0, claimant: 0, target: 0, stance: 0, evidence: 0, event: 0, valid: 0);
    var c = 0, t = 0, s = 0, e = 0, k = 0, v = 0;
    final langN = <String, int>{};
    final langOk = <String, int>{};
    for (final (g, x) in pairs) {
      langN[g.lang] = (langN[g.lang] ?? 0) + 1;
      if (x == null) continue;
      v++;
      if (x.claimant == g.label.claimant) c++;
      if (x.target == g.label.target) t++;
      if (x.stance == g.label.stance) {
        s++;
        langOk[g.lang] = (langOk[g.lang] ?? 0) + 1;
      }
      if (x.evidence == g.label.evidence) e++;
      if (x.event == g.label.event) k++;
    }
    final n = pairs.length;
    return AiFieldScores(
      n: n,
      claimant: c / n,
      target: t / n,
      stance: s / n,
      evidence: e / n,
      event: k / n,
      valid: v / n,
      byLang: {for (final l in langN.keys) l: (langOk[l] ?? 0) / langN[l]!},
    );
  }

  static String pct(double v) => '${(v * 100).round()} %';
}

/// La pantalla pide probar el modelo instalado con el conjunto de oro (más
/// tus correcciones, [local]).
class AiCenterEvalRequest extends AppEvent {
  const AiCenterEvalRequest({required super.source, required super.at, this.local = const [], this.limit});
  final List<GoldClaim> local;

  /// Como mucho tantos ejemplos (null: todos).
  final int? limit;
}

/// Cómo va o cómo fue la prueba del modelo.
class AiCenterEval extends AppEvent {
  const AiCenterEval({
    required super.source,
    required super.at,
    required this.modelId,
    this.promptVersion = AiClaimSchema.version,
    this.goldVersion = '',
    this.done = 0,
    this.total = 0,
    this.running = false,
    this.scores,
    this.failed,
    this.seconds = 0,
  });
  final String modelId;
  final String promptVersion;
  final String goldVersion;
  final int done;
  final int total;
  final bool running;
  final AiFieldScores? scores;
  final String? failed;
  final int seconds;

  bool get finished => !running && scores != null && failed == null;

  /// Es progreso: la pizarra guarda solo el último.
  @override
  bool get keepHistory => false;

  Map<String, Object?> toJson() => {
    'model': modelId,
    'prompt': promptVersion,
    'gold': goldVersion,
    'at': at.toIso8601String(),
    'total': total,
    'seconds': seconds,
    'scores': ?scores?.toJson(),
  };

  static AiCenterEval? fromJson(Object? j) {
    if (j is! Map || j['model'] is! String) return null;
    final at = DateTime.tryParse('${j['at']}');
    final s = AiFieldScores.fromJson(j['scores']);
    if (at == null || s == null) return null;
    return AiCenterEval(
      source: 'watch',
      at: at,
      modelId: j['model'] as String,
      promptVersion: '${j['prompt'] ?? ''}',
      goldVersion: '${j['gold'] ?? ''}',
      done: j['total'] is int ? j['total'] as int : 0,
      total: j['total'] is int ? j['total'] as int : 0,
      seconds: j['seconds'] is int ? j['seconds'] as int : 0,
      scores: s,
    );
  }
}

// ───────────────────────────────────────── Propuestas y correcciones ──

enum ProposalStatus {
  pending('Pendiente de revisión'),
  accepted('Propuesta por la IA'),
  confirmed('Confirmada por ti'),
  corrected('Corregida por ti'),
  discarded('Descartada');

  const ProposalStatus(this.label);
  final String label;

  /// Cuenta en el caso.
  bool get counts => this == accepted || this == confirmed || this == corrected;
}

/// Una afirmación que propuso la IA para un caso.
class AiProposal {
  const AiProposal({
    required this.id,
    required this.caseId,
    required this.obsId,
    required this.text,
    required this.at,
    required this.sourceId,
    required this.fields,
    required this.score,
    required this.modelId,
    this.promptVersion = AiClaimSchema.version,
    this.url,
    this.lang = 'en',
    this.problems = const [],
    this.status = ProposalStatus.pending,
    this.replaces,
    this.reviewedAt,
    this.origin,
  });
  final String id;
  final String caseId;
  final String obsId;

  /// El titular original (lo que se enseña; nunca el texto del modelo).
  final String text;
  final DateTime at;
  final String sourceId;
  final String? url;
  final String lang;
  final AiExtraction fields;
  final double score;
  final String modelId;
  final String promptVersion;
  final List<String> problems;
  final ProposalStatus status;

  /// La afirmación de las reglas que sustituye (si las reglas la leyeron mal).
  final String? replaces;
  final DateTime? reviewedAt;

  /// De dónde sale de verdad (para la independencia, como en las reglas).
  final String? origin;

  AiProposal copyWith({AiExtraction? fields, ProposalStatus? status, DateTime? reviewedAt, double? score, List<String>? problems}) =>
      AiProposal(
        id: id,
        caseId: caseId,
        obsId: obsId,
        text: text,
        at: at,
        sourceId: sourceId,
        url: url,
        lang: lang,
        fields: fields ?? this.fields,
        score: score ?? this.score,
        modelId: modelId,
        promptVersion: promptVersion,
        problems: problems ?? this.problems,
        status: status ?? this.status,
        replaces: replaces,
        reviewedAt: reviewedAt ?? this.reviewedAt,
        origin: origin,
      );

  Map<String, Object?> toJson() => {
    'id': id,
    'case': caseId,
    'obs': obsId,
    'text': text,
    'at': at.toIso8601String(),
    'source': sourceId,
    'url': ?url,
    'lang': lang,
    'fields': fields.toJson(),
    'score': score,
    'model': modelId,
    'prompt': promptVersion,
    if (problems.isNotEmpty) 'problems': problems,
    'status': status.name,
    'replaces': ?replaces,
    'reviewed': ?reviewedAt?.toIso8601String(),
    'origin': ?origin,
  };

  static AiProposal? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String || j['case'] is! String) return null;
    final at = DateTime.tryParse('${j['at']}');
    final f = AiExtraction.fromJson(j['fields']);
    if (at == null || f == null) return null;
    return AiProposal(
      id: j['id'] as String,
      caseId: j['case'] as String,
      obsId: '${j['obs'] ?? ''}',
      text: '${j['text'] ?? ''}',
      at: at,
      sourceId: '${j['source'] ?? ''}',
      url: j['url'] as String?,
      lang: '${j['lang'] ?? 'en'}',
      fields: f,
      score: j['score'] is num ? (j['score'] as num).toDouble() : 0,
      modelId: '${j['model'] ?? ''}',
      promptVersion: '${j['prompt'] ?? ''}',
      problems: [for (final p in (j['problems'] as List? ?? const [])) '$p'],
      status: ProposalStatus.values.where((s) => s.name == j['status']).firstOrNull ?? ProposalStatus.pending,
      replaces: j['replaces'] as String?,
      reviewedAt: DateTime.tryParse('${j['reviewed']}'),
      origin: j['origin'] as String?,
    );
  }
}

enum ReviewVerdict { confirm, fix, discard }

/// Tu revisión de una propuesta de la IA: manda sobre ella.
class ClaimReview extends AppEvent {
  const ClaimReview({required super.source, required super.at, required this.proposalId, required this.verdict, this.fields});
  final String proposalId;
  final ReviewVerdict verdict;

  /// Con [ReviewVerdict.fix]: cómo debería haberse leído.
  final AiExtraction? fields;
}

/// En qué punto está la IA dentro del centro.
enum CenterAiMode {
  noModel('Sin modelo de inteligencia: solo reglas'),
  unevaluated('Sin probar: lo que propone queda pendiente hasta que lo revises o la pruebes'),
  active('Activa: propone y lo que pasa la validación cuenta'),
  rulesOnly('Por debajo del umbral en la prueba: solo reglas');

  const CenterAiMode(this.label);
  final String label;
}

/// Lo que la pantalla enseña de la IA en el centro.
class CenterAi {
  const CenterAi({
    this.mode = CenterAiMode.noModel,
    this.modelId,
    this.eval,
    this.rules,
    this.goldVersion = '',
    this.proposals = const [],
    this.localGold = const [],
    this.blocked = 0,
    this.waiting = 0,
  });
  final CenterAiMode mode;
  final String? modelId;

  /// Con la IA activa, una propuesta cuenta sola si su validación llega aquí;
  /// por debajo queda pendiente de que la revises.
  static const minScore = 0.7;

  /// La última prueba del modelo activo.
  final AiCenterEval? eval;

  /// Cómo lo hacen las reglas con el mismo conjunto (para comparar).
  final AiFieldScores? rules;
  final String goldVersion;
  final List<AiProposal> proposals;

  /// Tus correcciones, que se suman a la prueba.
  final List<GoldClaim> localGold;

  /// Titulares que no se mandaron a la IA por parecer instrucciones.
  final int blocked;

  /// Titulares en cola para la IA.
  final int waiting;

  List<AiProposal> of(String caseId) => [for (final p in proposals) if (p.caseId == caseId && p.status != ProposalStatus.discarded) p];

  int get pending => proposals.where((p) => p.status == ProposalStatus.pending).length;

  /// Deriva: qué parte de lo propuesto queda pendiente o se corrige.
  double? get driftRate {
    if (proposals.length < 5) return null;
    final off = proposals.where(
      (p) => p.status == ProposalStatus.pending || p.status == ProposalStatus.corrected || p.status == ProposalStatus.discarded,
    );
    return off.length / proposals.length;
  }
}
