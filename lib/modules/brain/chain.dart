import '../../core/brain.dart';
import '../../core/news.dart';
import '../../core/origins.dart';
import '../../core/situation.dart';
import 'prompts.dart';
import 'seal.dart';
import 'sides.dart';
import 'text.dart';

/// Quien escribe: en el móvil, el motor de modelos; en las pruebas, un
/// servidor o respuestas fijas. Lanza si no puede.
abstract class BrainModel {
  Future<String> ask({required String system, required String prompt, Map<String, Object?>? schema, int maxTokens = 400});

  /// Parecido por significado de cada par de textos (0–1), o null si no hay
  /// modelo de búsqueda.
  Future<double Function(int a, int b)?> alike(List<String> texts) async => null;
}

/// Cuentas de una pasada, para medir (docs/INTELIGENCIA.md).
class ChainStats {
  int asks = 0;
  int badJson = 0;
  int retries = 0;
  int quotes = 0;
  int quotesReal = 0;
  int dropped = 0;
  int injected = 0;
  bool wroteByAi = false;
  final notes = <String>[];
}

typedef Interests = String Function(String side, String about);

/// La cadena: leer → agrupar → comparar → sellar (código) → redactar →
/// criticar. Cada paso es una pregunta corta; si uno falla, sigue con lo que
/// hay, y en último caso con las reglas.
class BrainChain {
  BrainChain(this.model, {this.interests, this.maxNotes = 8, this.maxPairs = 10, this.prose = true, ChainStats? stats, this.cache}) : stats = stats ?? ChainStats();

  final BrainModel model;
  final Interests? interests;
  final int maxNotes;
  final int maxPairs;

  /// ¿Se fía de lo que redacta este modelo? Si no, el texto lo monta el
  /// código con las frases ya selladas.
  final bool prose;
  final ChainStats stats;

  /// Lo ya leído, por id de prueba: una versión nueva solo lee lo nuevo.
  final Map<String, List<SourceClaim>>? cache;

  /// Pregunta con forma obligada: si no vale, un reintento corto y nada más.
  Future<T?> askJson<T>({
    required String system,
    required String prompt,
    required Map<String, Object?> schema,
    required T? Function(Map<String, Object?> j) check,
    int maxTokens = 400,
  }) async {
    for (var i = 0; i < 2; i++) {
      stats.asks++;
      if (i > 0) stats.retries++;
      final raw = await model.ask(
        system: system,
        prompt: i == 0 ? prompt : '$prompt\nCuida que sea un JSON completo y en español.',
        schema: schema,
        maxTokens: maxTokens,
      );
      final j = BrainText.json(raw);
      if (j == null) {
        stats.badJson++;
        continue;
      }
      final v = check(j);
      if (v != null) return v;
    }
    return null;
  }

  // ── 1. Leer ──────────────────────────────────────────────────────────

  Future<List<SourceClaim>> read(SourceNote n, {String? question}) async {
    final key = '${n.id}|${n.text.length}|${question ?? ''}';
    if (cache?[key] case final known?) return known;
    final safe = BrainText.safe(n.text);
    stats.injected += safe.dropped;
    if (safe.text.length < 12) return const [];
    final got = await askJson<List<SourceClaim>>(
      system: BrainPrompts.extractSystem,
      prompt: BrainPrompts.extract(n, safe.text, question: question),
      schema: BrainPrompts.extractSchema,
      maxTokens: 380,
      check: (j) => claims(j, n, safe.text),
    );
    var out = got ?? fallback(n);
    if (got == null && prose && out.single.text.startsWith('«')) out = await _translated(n, out.single);
    if (got != null) cache?[key] = out;
    return out;
  }

  /// Un titular en otro idioma del que no salió nada: al menos, en español.
  Future<List<SourceClaim>> _translated(SourceNote n, SourceClaim c) async {
    final t = BrainText.safe(n.title, max: 240).text;
    final es = await askJson<String>(
      system: BrainPrompts.translateSystem,
      prompt: BrainPrompts.translate(t),
      schema: BrainPrompts.translateSchema,
      maxTokens: 120,
      check: (j) {
        final v = BrainText.neutral(BrainText.field(j['es'], max: 240));
        return v.length < 8 || !BrainText.spanish(v) || BrainText.newNumbers(v, [t]).isNotEmpty ? null : v;
      },
    );
    return es == null ? [c] : [SourceClaim(side: c.side, text: es, note: n, denies: c.denies || RegExp(r'\bniega').hasMatch(NewsDesk.fold(es)))];
  }

  /// Valida lo leído: en español, con cita real, sin cifras nuevas.
  List<SourceClaim>? claims(Map<String, Object?> j, SourceNote n, String text) {
    final list = j['claims'];
    if (list is! List) return null;
    final out = <SourceClaim>[];
    var spanish = true;
    for (final x in list.take(3)) {
      if (x is! Map) continue;
      final says = BrainText.neutral(BrainText.field(x['says'], max: 220));
      if (says.length < 8 || RegExp(r'^(?:lo )?publica |^el medio ', caseSensitive: false).hasMatch(says)) continue;
      if (!BrainText.spanish(says)) {
        spanish = false;
        continue;
      }
      stats.quotes++;
      final quote = BrainText.quote(x['quote'], text);
      if (quote.isNotEmpty) stats.quotesReal++;
      // Sin cita real no se tira, pero tiene que parecerse al texto. Al
      // modelo que no redacta bien se le exige siempre la cita.
      if (quote.isEmpty && (!prose || !_grounded(says, text))) {
        stats.dropped++;
        continue;
      }
      if (BrainText.newNumbers(says, [text]).isNotEmpty) {
        stats.dropped++;
        continue;
      }
      out.add(SourceClaim(side: _sideOf('${x['who'] ?? ''}', n), text: says, note: n, quote: quote, denies: x['denies'] == true));
    }
    if (out.isEmpty && !spanish) return null;
    final seen = <String>{};
    return out.isEmpty ? null : [for (final c in out) if (seen.add('${c.side}|${NewsDesk.fold(c.text)}')) c];
  }

  static bool _grounded(String says, String text) {
    final a = NewsDesk.words(says), b = NewsDesk.words(text);
    return a.isNotEmpty && a.where(b.contains).length / a.length >= 0.4;
  }

  /// «Hecho»: lo cuenta el medio. Si el medio habla por un Estado, es la voz
  /// de ese Estado.
  static String _sideOf(String who, SourceNote n) {
    final w = NewsDesk.fold(who).trim();
    // Lo que cuenta un organismo es cosa suya, no un hecho sin dueño.
    final own = (n.interested ? n.side : null) ?? (n.kind == EvidenceKind.official || n.kind == EvidenceKind.measurement ? Sides.of(n.outlet) : '');
    final mine = own.isEmpty ? fact : own;
    if (w.isEmpty || w == 'hecho' || w == 'el medio' || w == 'medio' || w == 'null' || w == NewsDesk.fold(n.outlet) || _nobody.hasMatch(w)) return mine;
    final s = Sides.of(who);
    // «El Ministerio de Defensa» de una nota de Rusia es Rusia.
    if (n.side != null && n.interested && !Sides.known(s)) return mine;
    if (_things.hasMatch(NewsDesk.fold(s)) || Sides.person(s)) return mine;
    if (!Sides.mentioned(s, '${n.text} ${n.outlet}')) return mine;
    return n.side == null && Sides.known(s) && s != own && !Sides.spoke(s, n.text) ? mine : s;
  }

  /// «Reportes», «fuentes», «analistas»: nadie en concreto.
  static final _nobody = RegExp(
    r'^un (?:medio|informe|reporte)\b|^el medio\b|^(?:(?:los|las|unos|varios|some|the) )?(?:reports?|reportes|informes|informaciones|noticias|news|medios|media|prensa|press|fuentes|sources|officials|autoridades|funcionarios|analistas|analysts|expertos|experts|criticos)$',
  );

  /// Datos y papeles no «sostienen»: es de quien los publica.
  static final _things = RegExp(r'\b(?:data|datos|record|recorder|registros?|images?|imagenes|documents?|documentos|study|estudio)\b');

  /// La parte de lo que cuenta un medio como hecho.
  static const fact = 'Lo publicado';

  /// Sin modelo: el titular, tal cual, de quien habla.
  static List<SourceClaim> fallback(SourceNote n) {
    final denies = RegExp(r'\b(?:niega|desmient|rechaza|deny|denies|denied|reject|dement|nie |opro|отриц|запереч)', caseSensitive: false).hasMatch(n.title);
    final t = BrainText.spanish(n.title) ? BrainText.neutral(n.title) : '«${n.title}»';
    return [SourceClaim(side: n.side ?? fact, text: t, note: n, denies: denies)];
  }

  // ── 2 y 3. Agrupar y comparar ────────────────────────────────────────

  static final _denyWords = RegExp(r'\b(?:no|niega|niegan|rechaza|rechazan|desmiente|desmienten|falso|falsa|ningun|ninguna)\b');

  Future<List<ClaimGroup>> compare(List<SourceClaim> all) async {
    if (all.length < 2) return [for (final c in all) ClaimGroup([c])];
    double Function(int, int)? sim;
    try {
      sim = await model.alike([for (final c in all) c.text]);
    } catch (_) {}
    final bags = [for (final c in all) Origins.bag(c.text)];
    double near(int a, int b) {
      final w = Origins.likeness(bags[a], bags[b]);
      return sim == null ? w : (sim(a, b) * 0.7 + w);
    }

    final parent = [for (var i = 0; i < all.length; i++) i];
    int root(int i) {
      while (parent[i] != i) {
        i = parent[i];
      }
      return i;
    }

    final pairs = <({int a, int b, double s})>[];
    for (var i = 0; i < all.length; i++) {
      for (var j = i + 1; j < all.length; j++) {
        if (all[i].note.id == all[j].note.id && all[i].side == all[j].side) continue;
        final s = near(i, j);
        final opposed = all[i].denies != all[j].denies || _denies(all[i]) != _denies(all[j]);
        // Casi iguales y sin que una niegue: lo mismo, sin gastar modelo.
        if (Origins.likeness(bags[i], bags[j]) >= 0.7 && !opposed && _sameSubject(all[i], all[j])) {
          parent[root(j)] = root(i);
          continue;
        }
        // Entre partes distintas importa más.
        pairs.add((a: i, b: j, s: s + (all[i].side == all[j].side ? 0 : 0.15) + (opposed ? 0.1 : 0)));
      }
    }
    pairs.sort((x, y) => y.s.compareTo(x.s));
    final clashes = <(int, int)>[];
    var asked = 0;
    for (final p in pairs) {
      if (asked >= maxPairs || p.s < (sim == null ? 0.2 : 0.4)) break;
      if (root(p.a) == root(p.b)) continue;
      asked++;
      final rel = await relation(all[p.a], all[p.b]);
      if (rel == 0) parent[root(p.b)] = root(p.a);
      if (rel == 1) clashes.add((p.a, p.b));
    }
    final groups = <int, ClaimGroup>{};
    for (var i = 0; i < all.length; i++) {
      (groups[root(i)] ??= ClaimGroup([])).claims.add(all[i]);
    }
    for (final (a, b) in clashes) {
      final ga = groups[root(a)]!, gb = groups[root(b)]!;
      if (identical(ga, gb)) continue;
      ga.clashes.add(gb);
      gb.clashes.add(ga);
    }
    return groups.values.toList();
  }

  static bool _denies(SourceClaim c) => c.denies || _denyWords.hasMatch(NewsDesk.fold(c.text));

  static bool _sameSubject(SourceClaim a, SourceClaim b) {
    String? who(SourceClaim c) => Sides.subject(c.text) ?? (Sides.known(c.side) ? c.side : null);
    final x = who(a), y = who(b);
    return x == null || y == null || x == y;
  }

  /// 0 lo mismo, 1 chocan, 2 distintas.
  Future<int> relation(SourceClaim a, SourceClaim b) async {
    final rel = await askJson<int>(
      system: BrainPrompts.compareSystem,
      prompt: BrainPrompts.compare(a, b),
      schema: BrainPrompts.compareSchema,
      maxTokens: 24,
      check: (j) {
        final i = BrainPrompts.relations.indexOf('${j['rel']}'.trim().toLowerCase());
        return i < 0 ? null : i;
      },
    );
    // El código manda en lo evidente: si una niega y la otra afirma, «lo
    // mismo» no puede ser; y la misma parte no choca consigo misma.
    if (rel == 0 && _denies(a) != _denies(b)) return a.side == b.side ? 2 : 1;
    // «A disparó primero» y «B disparó primero» se parecen mucho y son lo
    // contrario.
    if (rel == 0 && !_sameSubject(a, b)) return a.side == b.side || a.side == fact || b.side == fact ? 2 : 1;
    if (rel == 1 && a.side == b.side) return 2;
    return rel ?? 2;
  }

  // ── 4. Sellar y montar las versiones (código) ────────────────────────

  static Finding finding(ClaimGroup g, {bool attributed = false}) {
    final h = g.head;
    final named = h.side != fact && attributed;
    return Seal.of(g, text: named ? said(h) : BrainText.dot(BrainText.upperFirst(h.text)));
  }

  static ({List<Finding> agreed, List<Finding> disputed}) split(List<ClaimGroup> groups) {
    final agreed = <Finding>[], disputed = <Finding>[];
    for (final g in groups) {
      final f = finding(g, attributed: true);
      (f.standing == ClaimStanding.proven || (f.standing == ClaimStanding.partly && g.clashes.isEmpty) ? agreed : disputed).add(f);
    }
    int by(Finding a, Finding b) => a.standing.index.compareTo(b.standing.index);
    return (agreed: (agreed..sort(by)).take(5).toList(), disputed: (disputed..sort(by)).take(6).toList());
  }

  /// Lo que dice cada parte, con lo que gana y lo que se calla. Mismo trato
  /// para todas: mismo tope de frases y mismo orden de cálculo.
  List<SideVersion> versions(List<ClaimGroup> groups, String about) {
    final bySide = <String, List<(ClaimGroup, SourceClaim)>>{};
    for (final g in groups) {
      for (final c in g.claims) {
        if (c.side == fact) continue;
        (bySide[c.side] ??= []).add((g, c));
      }
    }
    final sides = bySide.keys.toList()..sort((a, b) => bySide[b]!.length.compareTo(bySide[a]!.length));
    // Quien no es un Estado ni una institución y solo sale una vez no es una
    // parte: es alguien citado de pasada. Tampoco lo es el medio que lo publica.
    bool party(String s) =>
        Sides.known(s) ||
        Sides.institution(s) ||
        (bySide[s]!.length >= 2 && !Sides.person(s) && !bySide[s]!.any((x) => NewsDesk.fold(x.$2.note.outlet).contains(NewsDesk.fold(s))));
    return [
      for (final s in sides.where(party).take(5))
        SideVersion(
          side: s,
          says: [
            for (final (_, c) in _distinct(bySide[s]!).take(2)) BrainText.dot(BrainText.upperFirst(c.text)),
          ].join(' '),
          interest: Sides.institution(s) ? '' : (interests?.call(s, about) ?? ''),
          omits: _omits(s, groups),
          claims: [
            for (final (g, c) in _distinct(bySide[s]!).take(3))
              Seal.of(g, text: BrainText.dot(BrainText.upperFirst(c.text))),
          ],
        ),
    ];
  }

  static List<(ClaimGroup, SourceClaim)> _distinct(List<(ClaimGroup, SourceClaim)> l) {
    final seen = <ClaimGroup>{};
    return [for (final x in l) if (seen.add(x.$1)) x];
  }

  /// Algo probado que otros cuentan y esta parte, en lo
  /// leído, ni menciona ni discute. Solo para Estados y alianzas.
  static String _omits(String side, List<ClaimGroup> groups) {
    if (!Sides.known(side)) return '';
    final mine = [for (final g in groups) if (g.sides.contains(side)) g];
    for (final g in groups) {
      if (g.sides.contains(side) || mine.any((m) => m.clashes.contains(g))) continue;
      if (Seal.judge(g).$1 == ClaimStanding.proven && !g.claims.every((c) => c.denies)) {
        return 'En lo leído no menciona esto: ${BrainText.dot(BrainText.lowerFirst(g.head.text))}';
      }
    }
    return '';
  }

  // ── 5. Redactar, y 6. criticar ───────────────────────────────────────

  static List<String> noteLines(List<ClaimGroup> groups) => [
    for (final (i, g) in _ordered(groups).take(10).indexed)
      '${i + 1}. [${Seal.judge(g).$1.label}] ${g.head.side == fact ? '' : '${g.sides.where((s) => s != fact).join(' y ')}: '}${BrainText.dot(g.head.text)}',
  ];

  static List<ClaimGroup> _ordered(List<ClaimGroup> g) =>
      [...g]..sort((a, b) => Seal.judge(a).$1.index.compareTo(Seal.judge(b).$1.index));

  static final _attributes = RegExp(
    r'\bsegun\b|\bversion(?:es)?\b|no esta probado|sin probar|no hay prueba|no se ha probado|no se sabe|se desconoce|\bfalta\b|'
    r'\b(?:dice|dicen|dijo|dijeron|afirm|sostien|sostuv|asegur|acus|nieg|nega|nego|atribuy|consider|aleg|insist|rechaz|presenta|presento|'
    r'defiend|defend|apunta|cree\b|creen\b|describ|calific|explic|denunci|pide|piden|pidio|exig|declar|senal|concluy|anunci|advier|'
    r'advirt|inform|report|reconoc|admit|indic|documentos)',
  );

  /// Echar la culpa a alguien sin decir quién lo dice.
  static final _blames = RegExp(
    r'\b(?:es|son|fue|fueron) (?:la |el |los |las )?(?:responsable|culpable|autor)|\besta(?:n|ba|ban)? detras|\bcondenad',
  );
  static final _negates = RegExp(r'\b(?:no|ni|niega|niegan|nego|negaron|rechaza|rechazan|rechazo|desmiente|desmintio|sin|falso|falsa|descarta|descarto)\b');

  /// Frases que no pueden quedarse: juzgan, traen cifras nuevas, no están en
  /// español o dan por hecho lo que no está probado.
  /// [future]: es un camino posible, que por fuerza dice algo nuevo.
  static String? fault(String s, List<ClaimGroup> groups, List<String> given, {bool future = false}) {
    if (BrainText.judging(s).isNotEmpty) return 'usa palabras que toman partido';
    if (BrainText.newNumbers(s, given).isNotEmpty) return 'da una cifra que no está en las fuentes';
    if (!BrainText.spanish(s)) return 'no está en español';
    final f = NewsDesk.fold(s);
    final w = NewsDesk.words(s);
    // Cada frase tiene que salir de las notas: sus palabras están en ellas.
    final known = {for (final x in given) ...NewsDesk.words(x)};
    final near = w.where((x) => known.contains(x) || (x.length > 5 && known.any((k) => k.length > 5 && k.substring(0, 5) == x.substring(0, 5)))).length;
    if (!future && w.length >= 3 && near / w.length < 0.55) return 'da datos que no están en las fuentes';
    final twisted = _twists(f, groups);
    if (twisted != null) return twisted;
    if (_attributes.hasMatch(f)) return null;
    if (_blames.hasMatch(f) && !groups.any((g) => Seal.judge(g).$1 == ClaimStanding.proven && g.claims.any((c) => _covers(c, w) >= 0.6))) {
      return 'da por culpable a alguien sin decir quién lo dice';
    }
    ClaimGroup? best;
    var top = 0.0;
    for (final g in groups) {
      for (final c in g.claims) {
        final v = _covers(c, w);
        if (v > top) {
          top = v;
          best = g;
        }
      }
    }
    if (best != null && top >= 0.6) {
      final st = Seal.judge(best).$1;
      if (st == ClaimStanding.unproven || st == ClaimStanding.contradicted) return 'da por hecho algo sin probar';
      if (st == ClaimStanding.partly && best.clashes.isNotEmpty) return 'da por hecho algo discutido';
    }
    return null;
  }

  static double _covers(SourceClaim c, Set<String> words) {
    final cw = NewsDesk.words(c.text);
    return cw.length < 3 ? 0 : cw.where(words.contains).length / cw.length;
  }

  /// «Rusia dice que fue su misil», cuando lo que dice es que no lo fue: si
  /// una parte solo niega algo, la frase que habla por ella tiene que negar.
  static String? _twists(String folded, List<ClaimGroup> groups) {
    for (final part in folded.split(RegExp(r'[;,]| mientras | pero | y (?=[a-z]+ (?:dice|afirma|sostiene|niega|asegura))|(?<=[a-z]{3})\. '))) {
      final m = RegExp(r'^\W*(?:el gobierno de |las autoridades de )?(.{3,30}?) (?:dice|afirma|sostiene|asegura|reconoce|admite)n? que ').firstMatch(part.trim());
      if (m == null) continue;
      final side = Sides.of(m.group(1)!);
      final mine = [for (final g in groups) for (final c in g.claims) if (c.side == side) c];
      if (mine.isEmpty) {
        if (Sides.known(side)) return 'da a alguien una afirmación que no se ha leído';
        continue;
      }
      final words = NewsDesk.words(part);
      final best = mine.reduce((a, b) => _covers(b, words) > _covers(a, words) ? b : a);
      if (best.denies && !_negates.hasMatch(part)) return 'da la vuelta a lo que dijo una parte';
    }
    return null;
  }

  // ── El resumen montado por el código ─────────────────────────────────

  static final _speaks = RegExp(
    r'^(?:niega|niegan|acusa|acusan|dice|dicen|afirma|afirman|rechaza|rechazan|pide|piden|invoca|descarta|descartan|asegura|sostiene|'
    r'exige|exigen|concluye|concluyo|reconoce|admite|considera|denuncia|califica|advierte|propone|insta|cree|responsabiliza|atribuye)\b',
  );

  /// «Rusia sostiene que…», sin repetir el nombre ni el verbo.
  static String said(SourceClaim c) {
    var t = c.text.replaceAll(RegExp(r'[.\s]+$'), '');
    if (c.side == fact) return '${BrainText.upperFirst(t)}.';
    final who = BrainText.upperFirst(Sides.withArticle(c.side));
    if (t.startsWith('«')) return '$who: $t.';
    // El nombre de quien habla, delante, sobra: ya se dice.
    final office = RegExp(
      r'^(?:el |la |los |las )?(?:gobierno|ministerio|presidencia|oficiales|funcionarios|autoridades|delegación|ejército)\b[^,.]{0,32}? (?=(?:niega|acusa|dice|afirma|rechaza|pide|descarta|asegura|sostiene|exige|reconoce|admite|atribuye|considera|denuncia)n?\b)',
      caseSensitive: false,
    ).firstMatch(t);
    if (office != null && Sides.known(c.side)) t = t.substring(office.end);
    // «Rusia dice que…» dentro de lo que dice Rusia.
    if (RegExp(r'^(?:dice|afirma|asegura|sostiene)n? que ', caseSensitive: false).firstMatch(t) case final m?) t = t.substring(m.end);
    final name = RegExp('^(?:el gobierno de |las autoridades de |el |la )?${RegExp.escape(c.side)}\\s+', caseSensitive: false).firstMatch(t);
    if (name != null) t = t.substring(name.end);
    final plural = RegExp(r'^(?:Las|Los|Autoridades|Inspectores|Investigadores)\b| y ').hasMatch(who);
    final f = NewsDesk.fold(t);
    if (name != null || _speaks.hasMatch(f)) {
      if (_speaks.hasMatch(f)) {
        final verb = t.split(' ').first.toLowerCase();
        final one = !plural && verb.length > 4 && RegExp(r'(?:an|en)$').hasMatch(verb) ? verb.substring(0, verb.length - 1) : verb;
        if (!plural || verb.endsWith('n')) return '$who $one${t.substring(verb.length)}.';
      }
      return '$who sostiene que ${_lower(t, c.note.text)}.';
    }
    if (Sides.subject(t) == c.side && RegExp(r'^\W*(?:\S+ ){1,6}?(?:dice|dicen|afirma|afirman|niega|niegan|acusa|asegura|sostiene|rechaza|considera|denuncia|reconoce|reconocen|admite|pide)\b').hasMatch(f)) {
      return '${BrainText.upperFirst(t)}.';
    }
    return Sides.known(c.side) && !plural ? '$who sostiene que ${_lower(t, c.note.text)}.' : 'Según ${Sides.withArticle(c.side)}, ${_lower(t, c.note.text)}.';
  }

  /// Minúscula al enlazar, salvo nombres propios y siglas.
  static String _lower(String t, String source) {
    if (t.isEmpty) return t;
    final w = t.split(RegExp(r'[\s,]+'));
    final first = w.first;
    if (first.length > 1 && first == first.toUpperCase()) return t;
    if (w.length > 1 && w[1].isNotEmpty && w[1][0] != w[1][0].toLowerCase() && !BrainText.article(first)) return t;
    if (Sides.subject(first) != null && !BrainText.article(first)) return t;
    if (RegExp('[a-zñáéíóú,] ${RegExp.escape(first)}(?![a-zñáéíóú])').hasMatch(source)) return t;
    return t[0].toLowerCase() + t.substring(1);
  }

  /// Primero lo probado; después una frase por parte, de la misma forma.
  static String compose(List<ClaimGroup> groups, String title) {
    final done = <ClaimGroup>{};
    final out = <String>[];
    final proven = [for (final g in groups) if (Seal.judge(g).$1 == ClaimStanding.proven) g];
    for (final g in proven.take(2)) {
      done.add(g);
      final h = g.head;
      out.add(out.isEmpty ? 'Probado: ${BrainText.dot(_lower(h.text, h.note.text))}' : BrainText.dot(BrainText.upperFirst(h.text)));
    }
    if (proven.isEmpty) out.add('Aún no hay nada probado del todo.');
    final sides = <String>{};
    final rest = [
      for (final g in _ordered(groups))
        if (!done.contains(g))
          for (final c in g.claims)
            if (c.side != fact) c,
    ];
    void add(Iterable<SourceClaim> from, int max) {
      var n = 0;
      for (final c in from) {
        if (n >= max || sides.length >= 5) return;
        if (sides.add(c.side)) {
          out.add(said(c));
          n++;
        }
      }
    }

    // Una acusación formal o un organismo; luego, una frase por cada parte
    // enfrentada; si queda sitio, lo demás.
    add(rest.where((c) => !c.note.interested && Seal.weight(c) >= 2), proven.isEmpty ? 1 : 0);
    add(rest.where((c) => c.note.interested), 4);
    add(rest, sides.length < 3 ? 1 : 0);
    if (sides.isEmpty) {
      for (final g in _ordered(groups).where((g) => !done.contains(g)).take(2)) {
        out.add('Según la prensa, ${BrainText.dot(BrainText.lowerFirst(g.head.text))}');
      }
    }
    return out.join(' ');
  }

  /// Números de las frases que el modelo no encuentra apoyadas.
  Future<Set<int>> critic(List<String> notes, List<String> sentences) async {
    if (sentences.isEmpty) return const {};
    final bad = await askJson<Set<int>>(
      system: BrainPrompts.criticSystem,
      prompt: BrainPrompts.critic(notes, sentences),
      schema: BrainPrompts.criticSchema,
      maxTokens: 40,
      check: (j) => j['bad'] is List
          ? {for (final x in j['bad']! as List) if (x is int && x >= 1 && x <= sentences.length) x - 1}
          : null,
    );
    // Si le parecen mal todas, no está criticando: no se le hace caso.
    return bad == null || (sentences.length > 1 && bad.length == sentences.length) ? const {} : bad;
  }

  /// El análisis entero de una situación. Null si no hay nada que leer.
  Future<SituationAnalysis?> analyse({
    required Situation situation,
    required List<SourceNote> notes,
    required SituationAnalysis plain,
    required String home,
    required DateTime at,
    List<SituationEvidence> found = const [],
  }) async {
    final picked = pick(notes, maxNotes);
    if (picked.isEmpty) return null;
    final claims = <SourceClaim>[];
    for (final n in picked) {
      claims.addAll(await read(n));
    }
    if (claims.isEmpty) return null;
    final groups = await compare(claims);
    final lines = noteLines(groups);
    final given = [for (final n in picked) n.text, situation.title, ...lines, ...situation.impact, ...situation.raises, ...situation.lowers];

    final w = !prose
        ? null
        : await askJson<({String what, String matters, List<String> next})>(
      system: BrainPrompts.writeSystem,
      prompt: BrainPrompts.write(
        title: BrainText.safe(situation.title, max: 160).text,
        notes: lines,
        home: home,
        impact: situation.impact.take(2).toList(),
        paths: [...situation.raises.take(2), ...situation.lowers.take(2)],
      ),
      schema: BrainPrompts.writeSchema,
      maxTokens: 480,
      check: (j) {
        final what = BrainText.neutral(BrainText.field(j['what'], max: 700));
        if (what.length < 30 || !BrainText.spanish(what)) return null;
        return (
          what: what,
          matters: BrainText.neutral(BrainText.field(j['matters'], max: 260)),
          next: [
            for (final x in (j['next'] is List ? j['next']! as List : const <Object?>[]).take(3))
              if (BrainText.field(x, max: 200) case final t when t.length >= 10) BrainText.dot(BrainText.neutral(t)),
          ],
        );
      },
    );

    final unverified = <String>[];
    var what = compose(groups, situation.title), matters = plain.matters, next = plain.next;
    if (w != null) {
      final kept = <String>[];
      for (final s in BrainText.sentences(w.what).take(5)) {
        final why = fault(s, groups, given);
        if (why == null) {
          kept.add(s);
        } else {
          stats.dropped++;
          stats.notes.add('$why: $s');
          if (why.startsWith('da ')) unverified.add('$s ($why)');
        }
      }
      final bad = await critic(lines, kept);
      for (final i in bad) {
        unverified.add('${kept[i]} (no se encontró en las fuentes)');
        stats.dropped++;
        stats.notes.add('crítica: ${kept[i]}');
      }
      final good = [for (final (i, s) in kept.indexed) if (!bad.contains(i)) s];
      // Vale si no se deja a ninguna parte: o salen todas las que discuten o
      // se usa el resumen del código, que las trata igual.
      final text = good.take(5).join(' ');
      final must = {
        for (final g in groups)
          if (Seal.judge(g).$1 != ClaimStanding.proven)
            for (final c in g.claims) if (Sides.known(c.side) && c.note.interested) c.side,
      };
      final missing = [for (final x in must) if (!Sides.voiced(x, text)) x];
      if (good.length >= 2 && missing.isEmpty) {
        what = text;
        stats.wroteByAi = true;
      } else {
        stats.notes.add('se usa el resumen del código (faltan: ${missing.join(', ')})');
      }
      bool ok(String s) => s.isNotEmpty && fault(s, groups, given) == null;
      if (situation.impact.isNotEmpty && ok(w.matters)) matters = BrainText.dot(w.matters);
      final paths = [for (final s in w.next) if (fault(s, groups, given, future: true) == null && !_certain.hasMatch(NewsDesk.fold(s))) s];
      // Primero lo que dicen las reglas (qué haría subir o bajar esto); de la
      // IA, solo lo concreto.
      next = [...plain.next, for (final p in paths) if (!_filler.hasMatch(NewsDesk.fold(p))) p].take(3).toList();
    }
    final parts = split(groups);
    final vs = versions(groups, '${situation.title} ${situation.summary}');
    return SituationAnalysis(
      source: 'brain',
      at: at,
      situationId: situation.id,
      situationVersion: situation.version,
      what: what,
      agreed: parts.agreed,
      disputed: parts.disputed,
      versions: vs,
      matters: matters,
      next: next,
      advice: plain.advice,
      gaps: {
        ...plain.gaps,
        if (vs.length < 2) 'Solo se ha podido leer la versión de ${vs.isEmpty ? 'la prensa' : 'una parte'}.',
      }.toList(),
      evidence: found,
      unverified: unverified,
      byAi: true,
    );
  }

  /// «Que se realicen investigaciones»: vale para todo y no dice nada.
  static final _filler = RegExp(
    r'^que (?:se |haya |las? |los |el )?.{0,40}?(?:discut|analic|analiz|evalu|declaracion|comunicado|mas detalles|nuevos detalles|mas informacion|investigacion|informes|implicaciones|mas estudios|respuesta oficial|mas pruebas)',
  );

  /// Un «va a pasar» no es un camino posible, es una predicción.
  static final _certain = RegExp(r'\b(?:seguro que|sin duda|inevitable|inevitablemente|va a ocurrir|ocurrira|estallara)\b');

  /// Las fuentes que se leen: que estén todas las partes, luego lo que más
  /// prueba, luego lo más nuevo.
  static List<SourceNote> pick(List<SourceNote> all, int max) {
    int rank(SourceNote n) => switch (n.kind) {
      EvidenceKind.official => 0,
      EvidenceKind.measurement => 0,
      EvidenceKind.costly => 1,
      EvidenceKind.press => 2,
      _ => 3,
    };
    final sorted = [...all]
      ..sort((a, b) {
        final r = rank(a).compareTo(rank(b));
        return r != 0 ? r : b.at.compareTo(a.at);
      });
    final out = <SourceNote>[], seen = <String>{};
    for (final n in sorted) {
      if (out.length < max && seen.add(n.side ?? n.origin)) out.add(n);
    }
    for (final n in sorted) {
      if (out.length >= max) break;
      if (!out.contains(n) && !out.any((o) => Origins.likeness(Origins.bag(o.title), Origins.bag(n.title)) >= Origins.copyOver)) out.add(n);
    }
    return out;
  }
}
