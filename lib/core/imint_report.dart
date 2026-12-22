/// Informe IMINT cada 2 días (sección 11 de docs/IMINT.md): las claves de los
/// hechos, la confianza que permiten, las limitaciones y alternativas fijas
/// y la validación del texto que escribe la IA del móvil.
///
/// La IA solo redacta: los números salen del vigía. Antes de enseñar su texto
/// se le quita:
///  - toda cifra que no esté en los hechos ni en los datos que recibió;
///  - los recuentos de aviones, vehículos o barcos que no estén en los hechos:
///    los de una imagen submétrica revisada por un analista y los automáticos
///    a 10 m de aviones grandes (30 m o más) y barcos;
///  - las afirmaciones de intención (atacar, invadir, preparar una ofensiva);
/// y su confianza nunca supera la que permiten los hechos. Lo quitado queda
/// apuntado en [ImintReportText.problems].
library;

import 'imint.dart';
import 'imint_explain.dart';
import 'vhr.dart';

/// El texto del informe ya validado.
class ImintReportText {
  const ImintReportText({
    required this.bluf,
    required this.sections,
    required this.confidence,
    this.alternatives = const [],
    this.limitations = const [],
    this.problems = const [],
  });

  /// Vacío si no quedó nada: quien lo usa pone el de las reglas.
  final String bluf;
  final List<ImintReportSection> sections;
  final ImintConfidence confidence;

  /// Explicaciones alternativas y limitaciones que añadió la IA (validadas;
  /// las fijas las pone siempre el informe).
  final List<String> alternatives;
  final List<String> limitations;

  /// Lo que la validación quitó o corrigió.
  final List<String> problems;
}

abstract final class ImintReports {
  /// Quién firma el informe cuando no hay IA.
  static const rulesBy = 'reglas';

  /// Longitudes máximas.
  static const maxBluf = 700;
  static const maxText = 900;
  static const maxTitle = 80;
  static const maxBullet = 300;
  static const maxBullets = 8;
  static const maxSections = 12;

  /// Alternativas y limitaciones de la IA que se aceptan como mucho.
  static const maxExtras = 4;

  /// Así empieza el problema de una confianza rebajada (no quita frases).
  static const loweredPrefix = 'Confianza rebajada';

  // ──────────────────────────────────────────────────────────── Claves ──

  /// La clave de un sitio en los hechos: su id sin el prefijo del país y con
  /// guiones bajos («ru-kamenka» → «kamenka»). Con [full], el id entero
  /// (para cuando dos sitios darían la misma clave).
  static String siteKey(String siteId, {bool full = false}) {
    var s = _fold(siteId.trim());
    if (!full) s = s.replaceFirst(RegExp(r'^[a-z]{2}-(?=.)'), '');
    s = s.replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
    return s.isEmpty ? 'sitio' : s;
  }

  /// Clase de la alta resolución: «cazas», «aviones_grandes»…
  static String classKey(VhrClass c) => switch (c) {
    VhrClass.fighter => 'cazas',
    VhrClass.largeAircraft => 'aviones_grandes',
    VhrClass.helicopter => 'helicopteros',
    VhrClass.vehicle => 'vehiculos',
    VhrClass.armored => 'blindados',
    VhrClass.ship => 'barcos',
    VhrClass.other => 'otros',
  };

  /// Tipo de cambio medido a 10 m.
  static String kindKey(ChangeKind k) => switch (k) {
    ChangeKind.vehiclesUp => 'material_sube',
    ChangeKind.vehiclesDown => 'material_baja',
    ChangeKind.construction => 'obras',
    ChangeKind.clearing => 'desbroce',
    ChangeKind.ships => 'barcos_puerto',
    ChangeKind.aircraft => 'aviones_cambio',
    ChangeKind.flooding => 'agua',
    ChangeKind.burn => 'quemado',
    ChangeKind.other => 'otro_cambio',
  };

  /// Zona: «leningrad», «nato_baltic»…
  static String zoneKey(ImintZone z) => z.name.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]!.toLowerCase()}');

  // ─────────────────────────────────────────────────── Textos fijos ──

  /// La limitación fija de los recuentos automáticos a 10 m.
  static const countLimitation = 'A 10 m solo se cuentan aviones de 30 m o más y barcos; los cazas no se ven.';

  /// Lo que el informe no puede decir, siempre al final.
  static const limitations = [
    'A 10 m por píxel (Sentinel-1 y Sentinel-2) se ven parques que se llenan o se vacían, obras y desbroces, pero no '
        'vehículos sueltos, ni su tipo, ni cuántos hay. Solo las imágenes submétricas (30–70 cm) permiten contar '
        'vehículos, y aquí solo cuentan las que ha revisado un analista.',
    countLimitation,
    'La intención no se ve desde el satélite: una concentración puede ser defensa, maniobras, rotación o preparación, '
        'y la imagen no lo distingue.',
    'Señuelos (hinchables, de madera o pintados) y exhibiciones hechas a propósito pueden parecer material real: lo '
        'que se ve puede estar puesto para que se vea.',
    'Nubes, nieve, poca luz en invierno y la órbita del radar cambian lo que se mide; cada pasada es un instante y '
        'entre dos puede haber movimientos que no se ven.',
  ];

  /// Explicaciones distintas que hay que descartar siempre.
  static const alternatives = [
    'Señuelos: material falso o fuera de servicio que se deja a la vista para engañar.',
    'Exhibición: enseñar material a propósito (para disuadir o para la prensa) no es lo mismo que desplegarlo.',
    'Rotación o maniobras: unidades que llegan y se van en el ciclo normal de instrucción.',
  ];

  /// La explicación distinta propia de cada tipo de cambio.
  static String alternativeFor(ChangeKind k) => switch (k) {
    ChangeKind.vehiclesUp => 'Más metal medido a 10 m puede ser material civil, contenedores o maquinaria de obra.',
    ChangeKind.vehiclesDown => 'Un vaciado puede ser el fin de unas maniobras, o nieve y agua que tapan la señal del metal.',
    ChangeKind.construction => 'Las obras pueden ser civiles (naves, carreteras) o de mantenimiento.',
    ChangeKind.clearing => 'Un desbroce puede ser una corta forestal o labores agrícolas.',
    ChangeKind.ships => 'Los barcos cambian con las rotaciones, el mantenimiento y el hielo.',
    ChangeKind.aircraft =>
      'Los aviones grandes van y vienen con las rotaciones y el mantenimiento; los que están en hangares no se ven, y '
          'un vehículo grande en la plataforma puede dar el mismo eco.',
    ChangeKind.flooding => 'El agua puede ser lluvia, deshielo o una balsa nueva.',
    ChangeKind.burn => 'Lo quemado puede ser una quema agrícola o un incendio forestal.',
    ChangeKind.other => 'Un cambio sin clasificar puede ser un efecto del tiempo que no se ha filtrado del todo.',
  };

  /// Atribución de las imágenes gratuitas a 10 m.
  static String sentinelCredit(int year) =>
      'Contiene datos modificados de Copernicus Sentinel $year (Sentinel-1 y Sentinel-2), procesados con Microsoft '
      'Planetary Computer.';

  // ─────────────────────────────────────────────────────── Confianza ──

  /// La confianza más alta que permiten los hechos:
  ///  - baja si más de la mitad de los sitios no tiene datos recientes;
  ///  - sin cambios vigentes, media (a 10 m no se descarta lo pequeño);
  ///  - con cambios, la de la medida más firme (alta desde 75 %);
  ///  - recuentos revisados de alta resolución: al menos media;
  ///  - con más de un cuarto de los sitios sin datos, nunca alta.
  static ImintConfidence cap(Map<String, num> facts) {
    final sites = facts['sitios.vigilados'] ?? 0;
    final blind = facts['sitios.sin_datos'] ?? 0;
    if (sites <= 0 || blind * 2 > sites) return ImintConfidence.low;
    var c = (facts['cambios.vigentes'] ?? 0) <= 0
        ? ImintConfidence.medium
        : ImintExplain.cap((facts['cambios.confianza_max'] ?? 0) / 100);
    if ((facts['alta.revisadas'] ?? 0) > 0 && c == ImintConfidence.low) c = ImintConfidence.medium;
    if (blind * 4 > sites && c == ImintConfidence.high) c = ImintConfidence.medium;
    return c;
  }

  // ──────────────────────────────────────────────────────── Validación ──

  /// Lee y valida la respuesta [raw] de la IA: un JSON con «bluf»,
  /// «secciones» (título, texto, sitios y puntos), «confianza»,
  /// «alternativas» y «limitaciones» (el formato de ImintReportPrompt).
  /// [context] son los datos que recibió (sus cifras se pueden repetir);
  /// [sites], los sitios del informe, para atar cada sección a los suyos.
  /// Null si la respuesta no trae el JSON pedido.
  static ImintReportText? validate(
    String raw, {
    required Map<String, num> facts,
    required ImintConfidence cap,
    List<String> context = const [],
    Iterable<ImintSite> sites = const [],
  }) {
    final j = ImintExplain.parse(raw);
    if (j == null) return null;
    final rawBluf = _pick(j, const ['bluf', 'BLUF', 'resumen', 'summary']);
    final rawSections = _pick(j, const ['secciones', 'sections', 'zonas']);
    if (rawBluf == null && rawSections == null) return null;

    final check = _Check(facts, context);
    final problems = <String>[];
    String clean(Object? v, int max) => check.filter(_tidy(v, max), problems);

    final index = <String, String>{};
    for (final s in sites) {
      for (final alias in [s.id, siteKey(s.id), siteKey(s.id, full: true), s.name]) {
        final k = _fold(alias).trim();
        if (k.isNotEmpty) index.putIfAbsent(k, () => s.id);
      }
    }

    final bluf = clean(rawBluf, maxBluf);
    final sections = <ImintReportSection>[];
    for (final s in _sectionList(rawSections)) {
      if (sections.length >= maxSections) break;
      final rawTitle = _tidy(_pick(s, const ['titulo', 'título', 'title', 'zona', 'zone']), maxTitle);
      var title = check.filter(rawTitle, problems);
      final text = clean(_pick(s, const ['texto', 'text', 'resumen', 'contenido']), maxText);
      final bullets = [
        for (final b in _list(_pick(s, const ['puntos', 'bullets', 'viñetas', 'vinetas', 'detalles'])))
          if (clean(b, maxBullet) case final t when t.isNotEmpty) t,
      ].take(maxBullets).toList();
      if (text.isEmpty && bullets.isEmpty) {
        if (rawTitle.isNotEmpty) problems.add('Sección «$rawTitle» vacía tras la validación: se quita.');
        continue;
      }
      if (title.isEmpty) title = 'Otros';
      final ids = <String>{
        for (final x in _list(_pick(s, const ['sitios', 'sites']))) ?index[_fold('$x').trim()],
      };
      if (ids.isEmpty) {
        // Sin lista de sitios: los que nombra la sección.
        final body = _fold([title, text, ...bullets].join(' '));
        for (final site in sites) {
          final name = site.name.trim();
          if (name.length >= 3 && body.contains(_fold(name))) ids.add(site.id);
        }
      }
      sections.add(ImintReportSection(title: title, text: text, siteIds: ids.toList(), bullets: bullets));
    }

    List<String> extras(List<String> keys) {
      final seen = <String>{};
      return [
        for (final x in _list(_pick(j, keys)))
          if (clean(x, maxBullet) case final t when t.isNotEmpty && seen.add(_fold(t))) t,
      ].take(maxExtras).toList();
    }

    final alternatives = extras(const ['alternativas', 'alternatives', 'otras_explicaciones']);
    final limitations = extras(const ['limitaciones', 'limitations', 'limites']);

    var confidence = _confidence(_pick(j, const ['confianza', 'confidence'])) ?? ImintConfidence.low;
    if (confidence.index > cap.index) {
      problems.add('$loweredPrefix de ${confidence.label} a ${cap.label}: los hechos no dan para más.');
      confidence = cap;
    }
    return ImintReportText(
      bluf: bluf,
      sections: sections,
      confidence: confidence,
      alternatives: alternatives,
      limitations: limitations,
      problems: problems.toSet().toList(),
    );
  }

  // ─────────────────────────────────────────────────────────── Lectura ──

  static Object? _pick(Map<String, Object?> j, List<String> keys) {
    for (final k in keys) {
      if (j.containsKey(k)) return j[k];
    }
    return null;
  }

  static List<Object?> _list(Object? v) => switch (v) {
    null => const [],
    final List<Object?> l => l,
    final String s => s.split(RegExp(r'\n|;|\s+-\s+|•')),
    _ => [v],
  };

  /// Las secciones como mapas: una lista de objetos o un objeto por zona.
  static List<Map<String, Object?>> _sectionList(Object? v) {
    Map<String, Object?> asMap(Map<Object?, Object?> m) => {for (final e in m.entries) '${e.key}': e.value};
    return switch (v) {
      final List<Object?> l => <Map<String, Object?>>[
        for (final x in l)
          if (x is Map) asMap(x) else if (x is String && x.trim().isNotEmpty) <String, Object?>{'texto': x},
      ],
      final Map<Object?, Object?> m => <Map<String, Object?>>[
        for (final e in m.entries)
          if (e.value is Map)
            <String, Object?>{'titulo': '${e.key}', ...asMap(e.value as Map)}
          else
            <String, Object?>{'titulo': '${e.key}', 'texto': e.value},
      ],
      _ => const [],
    };
  }

  /// Texto plano, sin marcas, enlaces ni caracteres de control, y recortado.
  static String _tidy(Object? v, int max) {
    var t = switch (v) {
      null => '',
      final String s => s,
      final List<Object?> l => l.where((x) => x != null).join('. '),
      _ => '$v',
    };
    t = t.replaceAll(RegExp(r'<[^<>]{0,300}>'), ' ');
    t = t.replaceAll(RegExp(r'(?:https?|ftp)://\S+|www\.\S+', caseSensitive: false), ' ');
    t = t.replaceAll(RegExp(r'[*#`]+'), '');
    t = t.replaceAll(RegExp('[\u0000-\u001f\u007f-\u009f\u200b-\u200f\u2028-\u202e\u2060-\u2064\ufeff]'), ' ');
    t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.length > max) t = '${t.substring(0, max).trimRight()}…';
    return t;
  }

  static ImintConfidence? _confidence(Object? v) {
    final s = '${v ?? ''}'.toLowerCase().trim();
    if (s.startsWith('alt') || s.startsWith('high')) return ImintConfidence.high;
    if (s.startsWith('med') || s.startsWith('moder')) return ImintConfidence.medium;
    if (s.startsWith('baj') || s.startsWith('low')) return ImintConfidence.low;
    return null;
  }

  static String _fold(String s) {
    const from = 'áàäâéèëêíìïîóòöôúùüûñç';
    const to = 'aaaaeeeeiiiioooouuuunc';
    final b = StringBuffer();
    for (final ch in s.toLowerCase().split('')) {
      final i = from.indexOf(ch);
      b.write(i < 0 ? ch : to[i]);
    }
    return b.toString();
  }
}

/// Las comprobaciones de cada frase del informe frente a sus hechos.
class _Check {
  _Check(Map<String, num> facts, List<String> context) {
    for (final v in facts.values) {
      _add(v.toDouble());
    }
    for (final t in context) {
      for (final m in _number.allMatches(t)) {
        if (_value(m.group(0)!) case final v?) _add(v);
      }
    }
    // Los recuentos que se pueden citar: solo los de los hechos, que salen
    // de análisis revisados («kamenka.cazas», «kamenka.cazas_delta»).
    for (final e in facts.entries) {
      final last = e.key.split('.').last;
      for (final c in VhrClass.values) {
        final k = ImintReports.classKey(c);
        if (last == k || last == '${k}_delta') (_counts[c] ??= <double>{}).add(e.value.toDouble().abs());
      }
    }
  }

  final _allowed = <double>{};
  final _counts = <VhrClass, Set<double>>{};

  void _add(double v) {
    for (final x in {v, v.abs()}) {
      _allowed
        ..add(x)
        ..add(_round(x, 0))
        ..add(_round(x, 1))
        ..add(_round(x, 2));
      if (x >= 20) _allowed.add(((x / 10).round() * 10).toDouble());
      if (x <= 1) {
        _allowed
          ..add(_round(x * 100, 0))
          ..add(_round(x * 100, 1));
      }
    }
  }

  static double _round(double x, int digits) => double.parse(x.toStringAsFixed(digits));

  static final _sentence = RegExp(r'(?<=[.!?;])\s+');

  static final _number = RegExp(r'(?<![\p{L}\d])\d+(?:[.,]\d+)*', unicode: true);

  /// Fechas y horas: sus números no son cifras medidas.
  static const _months = 'enero|febrero|marzo|abril|mayo|junio|julio|agosto|septiembre|setiembre|octubre|noviembre|diciembre';
  static final _date = RegExp(
    r'\d{1,2}/\d{1,2}/\d{2,4}|\d{1,2}-\d{1,2}-\d{4}|\d{4}-\d{2}-\d{2}(?:T[\d:.]+Z?)?|\d{1,2}:\d{2}(?::\d{2})?|'
    '\\d{1,2}\\s+de\\s+(?:$_months)(?:\\s+(?:de\\s+)?\\d{4})?|(?:$_months)\\s+(?:de\\s+)?\\d{4}',
    caseSensitive: false,
  );

  /// Un número (o una palabra que cuenta) y algo que se cuenta.
  static final _count = RegExp(
    r'(?<![\p{L}\d])(?<n>\d+(?:[.,]\d+)*|dos|tres|cuatro|cinco|seis|siete|ocho|nueve|diez|once|doce|trece|catorce|'
    r'quince|veinte|treinta|cuarenta|cincuenta|sesenta|setenta|ochenta|noventa|cien|ciento|cientos|doscientos|'
    r'trescientos|quinientos|mil|miles|decenas|docenas|docena|centenares|centenar|millares|millar|veintena|'
    r'two|three|four|five|six|seven|eight|nine|ten|twenty|fifty|dozens|hundreds|thousands)'
    r'\s+(?:de\s+|of\s+)?(?:\p{L}+\s+)?'
    r'(?<what>veh[ií]culos?|tanques?|carros\s+de\s+combate|blindados?|camiones?|aviones?|aeronaves?|'
    r'cazabombarderos?|cazas?|bombarderos?|helic[oó]pteros?|barcos?|buques?|nav[ií]os?|embarcaciones?|submarinos?|'
    r'drones|lanzadores?|lanzaderas?|obuses|piezas\s+de\s+artiller[ií]a|soldados|tropas|efectivos|'
    r'vehicles?|tanks?|trucks?|aircraft|planes|jets|fighters?|bombers?|helicopters?|ships?|vessels?|boats?|'
    r'troops|soldiers)(?!\p{L})',
    caseSensitive: false,
    unicode: true,
  );

  static const _words = {
    'dos': 2, 'tres': 3, 'cuatro': 4, 'cinco': 5, 'seis': 6, 'siete': 7, 'ocho': 8, 'nueve': 9, 'diez': 10,
    'once': 11, 'doce': 12, 'trece': 13, 'catorce': 14, 'quince': 15, 'veinte': 20, 'treinta': 30, 'cuarenta': 40,
    'cincuenta': 50, 'sesenta': 60, 'setenta': 70, 'ochenta': 80, 'noventa': 90, 'cien': 100, 'two': 2,
    'three': 3, 'four': 4, 'five': 5, 'six': 6, 'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10, 'twenty': 20,
    'fifty': 50,
  };

  /// Las clases que puede ser lo contado (vacío: no se cuenta nunca).
  static Set<VhrClass> _classesOf(String noun) {
    final w = ImintReports._fold(noun);
    if (w.startsWith('cazab') || w.startsWith('bombardero') || w.startsWith('bomber')) {
      return const {VhrClass.fighter, VhrClass.largeAircraft};
    }
    if (w.startsWith('caza') || w.startsWith('fighter') || w == 'jets') return const {VhrClass.fighter};
    if (w.startsWith('avion') || w.startsWith('aeronave') || w == 'aircraft' || w == 'planes') {
      return const {VhrClass.fighter, VhrClass.largeAircraft};
    }
    if (w.startsWith('helic')) return const {VhrClass.helicopter};
    if (w.startsWith('tanque') || w.startsWith('carros') || w.startsWith('blindado') || w.startsWith('tank')) {
      return const {VhrClass.armored};
    }
    if (w.startsWith('vehic') || w.startsWith('camion') || w.startsWith('truck')) {
      return const {VhrClass.vehicle, VhrClass.armored};
    }
    if (w.startsWith('barco') ||
        w.startsWith('buque') ||
        w.startsWith('navio') ||
        w.startsWith('embarcac') ||
        w.startsWith('submarin') ||
        w.startsWith('ship') ||
        w.startsWith('vessel') ||
        w.startsWith('boat')) {
      return const {VhrClass.ship};
    }
    return const {}; // tropas, lanzadores, drones…: no salen en los recuentos
  }

  static final _intent = RegExp(
    r'(?<!\p{L})(?:atac(?:ar|ará|arán|aría|arían|an|a|ando|arlo|arla)|ataques?|invad\p{L}*|invasi[oó]n|ofensivas?|'
    r'agresi[oó]n|asaltos?|incursi[oó]n|'
    r'prepar\p{L}*\s+(?:\p{L}+\s+){0,3}?(?:ataques?|ofensivas?|invasi[oó]n|asaltos?|guerra|incursi[oó]n|'
    r'operaci[oó]n\s+militar|despliegue)|'
    r'preparativos|intenci[oó]n\s+de|planea\p{L}*|se\s+dispone\p{L}*\s+a|inminente|'
    r'attack\p{L}*|invasion|offensive|preparing\s+(?:for|to|an?)|intend\p{L}*\s+to|imminent)(?!\p{L})',
    caseSensitive: false,
    unicode: true,
  );

  /// «No se puede saber si…»: nombrar la intención para decir que no se ve.
  static final _negated = RegExp(
    r'(?<!\p{L})(?:no|ni)\s+(?:se\s+)?(?:puede|pueden|podemos|permite|permiten|indica|indican|demuestra|demuestran|'
    r'prueba|prueban|sabe|saben|sabemos|ve|ven|es\s+posible|hay\s+forma)(?!\p{L})|'
    r'imposible\s+(?:saber|decir|determinar)|sin\s+poder\s+saber|cannot\s+(?:tell|know|say)|not\s+possible',
    caseSensitive: false,
    unicode: true,
  );
  static final _hedge = RegExp(r'descartar|excluir|rule\s+out', caseSensitive: false);

  static double? _value(String s) {
    if (RegExp(r'^\d{1,3}(?:\.\d{3})+$').hasMatch(s)) return double.tryParse(s.replaceAll('.', ''));
    return double.tryParse(s.replaceAll(',', '.'));
  }

  static String _quote(String s) => s.length > 90 ? '${s.substring(0, 90).trimRight()}…' : s;

  /// Por qué hay que quitar la frase [s]; null si vale.
  String? problem(String s) {
    for (final m in _count.allMatches(s)) {
      final n = m.namedGroup('n')!;
      final v = _value(n) ?? _words[ImintReports._fold(n)]?.toDouble();
      final ok =
          v != null && _classesOf(m.namedGroup('what')!).any((c) => _counts[c]?.any((x) => (x - v).abs() < 1e-6) ?? false);
      if (!ok) return 'Recuento que no sale de una imagen revisada por el analista: «${_quote(m.group(0)!)}».';
    }
    if (_intent.hasMatch(s) && (!_negated.hasMatch(s) || _hedge.hasMatch(s))) {
      return 'Afirmación de intención (no se ve desde el satélite): «${_quote(s)}».';
    }
    final plain = s.replaceAll(_date, ' ');
    for (final m in _number.allMatches(plain)) {
      final t = m.group(0)!;
      final v = _value(t);
      if (v == null) continue;
      if (!t.contains(RegExp('[.,]')) && v <= 10) continue; // 10 m, Sentinel-1, 2 días
      if (_allowed.any((a) => (a - v).abs() < 1e-6)) continue;
      return 'Cifra que no está en los hechos: $t.';
    }
    return null;
  }

  /// [text] sin las frases que no pasan; lo quitado va a [problems].
  String filter(String text, List<String> problems) {
    if (text.isEmpty) return text;
    final kept = <String>[];
    for (final s in text.split(_sentence)) {
      final p = problem(s);
      if (p == null) {
        kept.add(s);
      } else {
        problems.add(p);
      }
    }
    return kept.join(' ').trim();
  }
}
