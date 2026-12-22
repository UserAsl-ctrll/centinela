/// «Cómo estaba y cómo está ahora»: lectura y validación de lo que dice una
/// IA (la del móvil o la segunda opinión en la nube) sobre un cambio del
/// vigía por satélite, y la explicación por reglas cuando no hay IA.
///
/// La IA general no es especialista en satélite. Antes de enseñar lo que
/// dice, se le quita:
///  - toda cifra que no esté en lo medido ([SiteChange.measures]);
///  - los recuentos de vehículos y aviones (a 10 m no se pueden contar);
///  - los nombres de unidades militares que no estén en el motivo del sitio;
///  - las afirmaciones de intención (atacar, invadir, preparar una ofensiva);
/// y su confianza nunca supera la de la medida. Lo quitado queda apuntado en
/// [ImintExplanation.problems].
library;

import 'dart:convert';

import 'imint.dart';
import 'watch_ai.dart';

abstract final class ImintExplain {
  /// Quién firma la explicación cuando no hay IA.
  static const rulesBy = 'reglas';

  /// Longitud máxima de cada texto y de cada causa.
  static const maxField = 600;
  static const maxCause = 220;
  static const maxCauses = 4;

  /// La confianza más alta que permite la medida (0–1).
  static ImintConfidence cap(double measured) => measured >= 0.75
      ? ImintConfidence.high
      : (measured >= 0.5 ? ImintConfidence.medium : ImintConfidence.low);

  /// El motivo del sitio tal como puede ir a un modelo: limpio, o vacío si
  /// parece llevar órdenes para un modelo.
  static String safeWhy(ImintSite site) => AiGuard.suspicious(site.why) ? '' : AiGuard.clean(site.why);

  // ─────────────────────────────────────────────────────────── Lectura ──

  /// El primer objeto JSON de la respuesta: quita el razonamiento
  /// (think), los bloques de código y lo que haya alrededor. Null si no hay.
  static Map<String, Object?>? parse(String raw) {
    var t = raw.replaceAll(RegExp(r'<think>[\s\S]*?(?:</think>|$)', caseSensitive: false), ' ');
    t = t.replaceAll(RegExp(r'```(?:json)?', caseSensitive: false), ' ');
    var start = t.indexOf('{');
    while (start >= 0) {
      final end = _closing(t, start);
      if (end < 0) return null;
      final body = t.substring(start, end + 1);
      // Los modelos pequeños dejan a veces una coma antes de cerrar.
      for (final candidate in [body, body.replaceAllMapped(RegExp(r',\s*([}\]])'), (m) => m.group(1)!)]) {
        try {
          final j = jsonDecode(candidate);
          if (j is Map) return j.map((k, v) => MapEntry('$k', v));
        } catch (_) {
          // No era JSON: probar de otra forma o con la siguiente llave.
        }
      }
      start = t.indexOf('{', start + 1);
    }
    return null;
  }

  /// Dónde se cierra la llave que abre en [start] (sin contar las que van
  /// dentro de cadenas). -1 si no se cierra.
  static int _closing(String t, int start) {
    var depth = 0;
    var inString = false;
    var escape = false;
    for (var i = start; i < t.length; i++) {
      final ch = t[i];
      if (inString) {
        if (escape) {
          escape = false;
        } else if (ch == r'\') {
          escape = true;
        } else if (ch == '"') {
          inString = false;
        }
        continue;
      }
      if (ch == '"') {
        inString = true;
      } else if (ch == '{') {
        depth++;
      } else if (ch == '}') {
        depth--;
        if (depth == 0) return i;
      }
    }
    return -1;
  }

  static Object? _pick(Map<String, Object?> j, List<String> keys) {
    for (final k in keys) {
      if (j.containsKey(k)) return j[k];
    }
    return null;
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

  // ──────────────────────────────────────────────────────── Validación ──

  /// Lee y valida la respuesta [raw] de una IA. [context] son textos que
  /// el modelo recibió y cuyas cifras puede repetir (las etiquetas con las
  /// fechas). Null si la respuesta no trae el JSON pedido.
  static ImintExplanation? validate(
    String raw, {
    required ImintSite site,
    required SiteChange change,
    required String by,
    bool cloud = false,
    List<String> context = const [],
  }) {
    final j = parse(raw);
    if (j == null) return null;
    final rawBefore = _pick(j, const ['antes', 'before']);
    final rawNow = _pick(j, const ['ahora', 'now', 'despues', 'después', 'after']);
    final rawChange = _pick(j, const ['cambio', 'change']);
    if (rawBefore == null && rawNow == null && rawChange == null) return null;

    final check = _Check(site, change, context);
    final problems = <String>[];
    String field(Object? v, {bool intent = true}) => check.filter(_tidy(v, maxField), problems, intent: intent);

    var before = field(rawBefore);
    var now = field(rawNow);
    var what = field(rawChange);
    // En «lo que no se puede saber» es normal nombrar la intención.
    var cannotTell = field(_pick(j, const ['no_se_puede_saber', 'noSePuedeSaber', 'cannotTell', 'cannot_tell']), intent: false);

    final rawCauses = _pick(j, const ['causas', 'causes']);
    final causeList = switch (rawCauses) {
      final List<Object?> l => l,
      final String s => s.split(RegExp(r'[;\n]')),
      _ => const <Object?>[],
    };
    var causes = [
      for (final c in causeList)
        if (check.filter(_tidy(c, maxCause), problems, intent: true) case final s when s.isNotEmpty) s,
    ].take(maxCauses).toList();

    final top = cap(change.confidence);
    var confidence = _confidence(_pick(j, const ['confianza', 'confidence'])) ?? ImintConfidence.low;
    if (confidence.index > top.index) {
      problems.add('Confianza rebajada de ${confidence.label} a ${top.label}: la medida no da para más.');
      confidence = top;
    }

    // Lo que quedó vacío se completa con las reglas (y se dice).
    final r = rules(site, change);
    String orRules(String v, String rule, String name) {
      if (v.isNotEmpty) return v;
      problems.add('«$name» quedó vacío: se usa el texto de las reglas.');
      return rule;
    }

    before = orRules(before, r.before, 'antes');
    now = orRules(now, r.now, 'ahora');
    what = orRules(what, r.change, 'cambio');
    cannotTell = orRules(cannotTell, r.cannotTell, 'no se puede saber');
    if (causes.isEmpty) {
      problems.add('«causas» quedó vacío: se usan las de las reglas.');
      causes = r.causes;
    }
    return ImintExplanation(
      before: before,
      now: now,
      change: what,
      causes: causes,
      cannotTell: cannotTell,
      confidence: confidence,
      by: by,
      cloud: cloud,
      problems: problems.toSet().toList(),
    );
  }

  // ────────────────────────────────────────────────────────── Reglas ──

  /// La explicación determinista, sin IA: desde [SiteChange.summary],
  /// [ChangeKind.meaning] y lo que se sabe del sensor. Siempre la hay.
  static ImintExplanation rules(ImintSite site, SiteChange change, {String? beforeLabel, String? afterLabel}) {
    final where = ImintGrid.where(change.cells);
    final (before, now, causes) = switch (change.kind) {
      ChangeKind.vehiclesUp => (
        'Señal de metal normal $where: la zona estaba como de costumbre.',
        'Más reflectores fuertes $where: algo metálico se ha acumulado.',
        [
          'Vehículos o material aparcados (militares o civiles).',
          'Contenedores, maquinaria o materiales de obra.',
          'Estructuras metálicas nuevas (naves, vallas, andamios).',
        ],
      ),
      ChangeKind.vehiclesDown => (
        'Mucha señal de metal $where.',
        'La señal del metal ha bajado $where: algo se ha vaciado o se ha ido.',
        [
          'Los vehículos o el material se han llevado a otro sitio.',
          'Fin de unas maniobras o de una obra.',
          'Nieve, agua o hielo que tapan la señal.',
        ],
      ),
      ChangeKind.construction => (
        'Suelo sin construir o con vegetación $where.',
        'Suelo construido o removido $where.',
        [
          'Edificios, almacenes o explanadas nuevos.',
          'Obras civiles (carreteras, naves agrícolas o industriales).',
          'Movimiento de tierras.',
        ],
      ),
      ChangeKind.clearing => (
        'Vegetación $where.',
        'La vegetación ha desaparecido $where de forma duradera.',
        [
          'Tala o desbroce para una explanada o un camino.',
          'Corta forestal ordinaria.',
          'Labores agrícolas o cosecha.',
        ],
      ),
      ChangeKind.ships => (
        'Objetos brillantes en el agua del puerto, en su número habitual.',
        'Cambia el número de objetos brillantes en el agua $where.',
        [
          'Llegan o se van barcos.',
          'Cambios en los amarres o en las grúas.',
          'Hielo o mar agitado que cambian la señal.',
        ],
      ),
      ChangeKind.aircraft => (
        'Aviones grandes (30 m o más) en las plataformas, en su número habitual.',
        'Cambia el número de aviones grandes contados en las plataformas $where.',
        [
          'Llegan o se van aviones (rotación, maniobras, traslado a otra base).',
          'Aviones en hangares o refugios cubiertos, que no se ven.',
          'Vehículos o material grandes aparcados en la plataforma, que dan el mismo eco.',
        ],
      ),
      ChangeKind.flooding => (
        'Tierra seca $where.',
        'Agua $where donde antes no la había.',
        [
          'Inundación por lluvia o deshielo.',
          'Embalse, balsa o zanja nueva con agua.',
          'Suelo encharcado.',
        ],
      ),
      ChangeKind.burn => (
        'Vegetación sin quemar $where.',
        'Señal de zona quemada $where.',
        [
          'Incendio forestal o de pastos.',
          'Quema agrícola o controlada.',
          'Incendio en instalaciones.',
        ],
      ),
      ChangeKind.other => (
        'El recuadro estaba estable $where.',
        'Algo ha cambiado de forma duradera $where.',
        [
          'Obras o cambio de uso del suelo.',
          'Efectos del tiempo (nieve, agua, heladas) que no se han filtrado del todo.',
        ],
      ),
    };
    final sensor = change.sensor == ImintSensor.s1
        ? ' El radar no distingue vehículos de contenedores ni de otras estructuras de metal.'
        : ' El óptico solo ve con cielo despejado y luz; la nieve y las sombras confunden.';
    return ImintExplanation(
      before: beforeLabel == null ? before : 'Antes ($beforeLabel): $before',
      now: afterLabel == null ? now : 'Ahora ($afterLabel): $now',
      change: [change.summary.trim(), change.kind.meaning].where((s) => s.isNotEmpty).join(' '),
      causes: causes,
      cannotTell:
          'A 10 m por píxel no se ven vehículos sueltos, ni cuántos hay ni de qué tipo, ni qué unidad está, ni nada '
          'bajo techo o bajo los árboles, ni la intención.$sensor',
      confidence: cap(change.confidence),
      by: rulesBy,
    );
  }
}

/// Las comprobaciones de cada frase de la IA para un cambio concreto.
class _Check {
  _Check(ImintSite site, SiteChange change, List<String> context) : _whyWords = _words(ImintExplain.safeWhy(site)) {
    void add(num v) {
      for (final x in {v.toDouble(), v.toDouble().abs()}) {
        _allowed
          ..add(x)
          ..add(_round(x, 0))
          ..add(_round(x, 1))
          ..add(_round(x, 2));
        if (x <= 1) {
          _allowed
            ..add(_round(x * 100, 0))
            ..add(_round(x * 100, 1));
        }
      }
    }

    change.measures.values.forEach(add);
    for (final t in [site.name, ...context]) {
      for (final m in _number.allMatches(t)) {
        if (_value(m.group(0)!) case final v?) add(v);
      }
    }
    for (final d in [change.since, change.at, change.beforeAt, change.afterAt]) {
      if (d != null) _allowed.add(d.year.toDouble());
    }
  }

  final _allowed = <double>{};
  final Set<String> _whyWords;

  static double _round(double x, int digits) => double.parse(x.toStringAsFixed(digits));

  static final _sentence = RegExp(r'(?<=[.!?;])\s+');

  static final _number = RegExp(r'(?<![\p{L}\d])\d+(?:[.,]\d+)*', unicode: true);

  /// Fechas: sus números no son cifras medidas.
  static const _months = 'enero|febrero|marzo|abril|mayo|junio|julio|agosto|septiembre|setiembre|octubre|noviembre|diciembre';
  static final _date = RegExp(
    r'\d{1,2}/\d{1,2}/\d{2,4}|\d{4}-\d{2}-\d{2}(?:T[\d:.]+Z?)?|'
    '\\d{1,2}\\s+de\\s+(?:$_months)(?:\\s+(?:de\\s+)?\\d{4})?|(?:$_months)\\s+(?:de\\s+)?\\d{4}',
    caseSensitive: false,
  );

  /// Un número (con decimales o miles) y algo que se cuenta.
  static final _count = RegExp(
    r'(?<![\p{L}\d])(?:\d+(?:[.,]\d+)*|dos|tres|cuatro|cinco|seis|siete|ocho|nueve|diez|once|doce|quince|veinte|'
    r'treinta|cuarenta|cincuenta|sesenta|setenta|ochenta|noventa|cien|ciento|cientos|doscientos|trescientos|'
    r'quinientos|mil|miles|decenas|docenas|docena|centenares|centenar|millares|millar|veintena|'
    r'two|three|four|five|six|seven|eight|nine|ten|twenty|fifty|dozens|hundreds|thousands)'
    r'\s+(?:de\s+|of\s+)?(?:\p{L}+\s+)?'
    r'(?:veh[ií]culos?|tanques?|carros\s+de\s+combate|blindados?|camiones?|aviones?|aeronaves?|helic[oó]pteros?|'
    r'cazas|bombarderos?|drones|lanzadores?|lanzaderas?|obuses|piezas\s+de\s+artiller[ií]a|soldados|tropas|efectivos|'
    r'vehicles?|tanks?|trucks?|aircraft|planes|jets|helicopters?|troops|soldiers)(?!\p{L})',
    caseSensitive: false,
    unicode: true,
  );

  /// Una unidad militar con nombre: con número («76.ª División») o con
  /// apellido en mayúsculas («Ejército de Tanques de la Guardia»).
  static final _unit = RegExp(
    r'(?:(?<![\d\p{L}])(?<n>\d{1,3})(?:\.?\s?(?:º|ª|°|er|era|o|a)|st|nd|rd|th)?\s+)?'
    r'(?<pre>(?:\p{Lu}[\p{L}\-]*\s+){0,3})'
    r'(?<t>[Ee]j[eé]rcito|[Dd]ivisi[oó]n|[Bb]rigada|[Rr]egimiento|[Bb]atall[oó]n|[Ff]lota|'
    r'[Aa]rmy|[Dd]ivision|[Bb]rigade|[Rr]egiment|[Bb]attalion|[Ff]leet)(?!\p{L})'
    r'(?<rest>(?:\s+(?:(?:del|de|las|la|los|el|y|of|the)(?!\p{L})|\p{Lu}[\p{L}\-]*))*)',
    unicode: true,
  );

  /// Formaciones con nombre propio sin número.
  static final _named = RegExp(
    r'(?<!\p{L})(?:Wagner|VDV|Spetsnaz|Rosgvardi\p{L}*|Africa\s+Corps|Cuerpo\s+de\s+[ÁA]frica|GRU)(?!\p{L})',
    unicode: true,
  );

  /// Países y bloques: «el Ejército de Rusia» no es el nombre de una unidad.
  static const _places = {
    'rusia', 'ruso', 'rusa', 'rusos', 'rusas', 'bielorrusia', 'bielorruso', 'bielorrusa', 'ucrania', 'ucraniano',
    'ucraniana', 'otan', 'nato', 'russia', 'russian', 'belarus', 'belarusian', 'ukraine', 'ukrainian', 'polonia',
    'finlandia', 'lituania', 'letonia', 'estonia', 'noruega', 'tierra', 'aire',
  };

  static const _stop = {'de', 'del', 'la', 'las', 'los', 'el', 'y', 'of', 'the', 'st', 'nd', 'rd', 'th', 'er', 'era', 'o', 'a'};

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
    r'prueba|prueban|sabe|saben|sabemos|es\s+posible|hay\s+forma)(?!\p{L})|imposible\s+(?:saber|decir|determinar)|'
    r'sin\s+poder\s+saber|cannot\s+(?:tell|know|say)|not\s+possible',
    caseSensitive: false,
    unicode: true,
  );
  static final _hedge = RegExp(r'descartar|excluir|rule\s+out', caseSensitive: false);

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

  static Set<String> _words(String s) => {
    for (final w in _fold(s).split(RegExp(r'[^a-z0-9]+')))
      if (w.isNotEmpty && !_stop.contains(w)) w,
  };

  static double? _value(String s) {
    if (RegExp(r'^\d{1,3}(?:\.\d{3})+$').hasMatch(s)) return double.tryParse(s.replaceAll('.', ''));
    return double.tryParse(s.replaceAll(',', '.'));
  }

  static String _quote(String s) => s.length > 90 ? '${s.substring(0, 90).trimRight()}…' : s;

  /// Las unidades con nombre de [s]: (texto, permitida).
  List<(String, bool)> _units(String s) {
    final out = <(String, bool)>[];
    for (final m in _unit.allMatches(s)) {
      final caps = [
        for (final w in '${m.namedGroup('pre')} ${m.namedGroup('rest')}'.split(RegExp(r'\s+')))
          if (w.isNotEmpty && w[0] != w[0].toLowerCase() && !_places.contains(_fold(w))) w,
      ];
      if (m.namedGroup('n') == null && caps.isEmpty) continue; // «una brigada», «el ejército ruso»
      final text = m.group(0)!.trim();
      out.add((text, _whyWords.isNotEmpty && _whyWords.containsAll(_words(text))));
    }
    for (final m in _named.allMatches(s)) {
      out.add((m.group(0)!, _whyWords.isNotEmpty && _whyWords.containsAll(_words(m.group(0)!))));
    }
    return out;
  }

  /// Por qué hay que quitar la frase [s]; null si vale.
  String? problem(String s, {required bool intent}) {
    if (_count.firstMatch(s) case final m?) {
      return 'Recuento de vehículos o aviones (a 10 m no se pueden contar): «${_quote(m.group(0)!)}».';
    }
    var plain = s;
    for (final (u, ok) in _units(s)) {
      if (!ok) return 'Unidad militar que no está en el motivo del sitio: «${_quote(u)}».';
      plain = plain.replaceAll(u, ' ');
    }
    if (intent && _intent.hasMatch(s) && (!_negated.hasMatch(s) || _hedge.hasMatch(s))) {
      return 'Afirmación de intención (no se ve desde el satélite): «${_quote(s)}».';
    }
    plain = plain.replaceAll(_date, ' ');
    for (final m in _number.allMatches(plain)) {
      final t = m.group(0)!;
      final v = _value(t);
      if (v == null) continue;
      if (!t.contains(RegExp('[.,]')) && v <= 10) continue; // 10 m, Sentinel-1, 5 × 5 km
      if (_allowed.any((a) => (a - v).abs() < 1e-6)) continue;
      return 'Cifra que no está en lo medido: $t.';
    }
    return null;
  }

  /// [text] sin las frases que no pasan; lo quitado va a [problems].
  String filter(String text, List<String> problems, {required bool intent}) {
    if (text.isEmpty) return text;
    final kept = <String>[];
    for (final s in text.split(_sentence)) {
      final p = problem(s, intent: intent);
      if (p == null) {
        kept.add(s);
      } else {
        problems.add(p);
      }
    }
    return kept.join(' ').trim();
  }
}
