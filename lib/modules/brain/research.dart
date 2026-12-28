import 'dart:async';
import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import '../../core/brain.dart';
import '../../core/news.dart';
import '../../core/origins.dart';
import '../../core/sanctions.dart';
import '../../core/situation.dart';
import '../../core/strategic_filter.dart';
import 'chain.dart';
import 'net.dart';
import 'prompts.dart';
import 'seal.dart';
import 'sides.dart';
import 'text.dart';

typedef Query = ({String lang, String q});

/// Topes del día: búsquedas, páginas y datos.
class SearchBudget {
  SearchBudget({this.maxQueries = 30, this.maxPages = 60, this.maxBytes = 20 << 20});
  final int maxQueries;
  final int maxPages;
  int maxBytes;

  String day = '';
  int queries = 0;
  int pages = 0;
  int bytes = 0;

  void roll(DateTime now) {
    final d = now.toLocal().toIso8601String().substring(0, 10);
    if (d == day) return;
    day = d;
    queries = pages = bytes = 0;
  }

  bool get canSearch => queries < maxQueries && bytes < maxBytes;
  bool get canRead => pages < maxPages && bytes < maxBytes;

  Map<String, Object?> toJson() => {'day': day, 'q': queries, 'p': pages, 'b': bytes};
  void load(Object? j) {
    if (j is! Map) return;
    day = '${j['day'] ?? ''}';
    queries = (j['q'] as num?)?.toInt() ?? 0;
    pages = (j['p'] as num?)?.toInt() ?? 0;
    bytes = (j['b'] as num?)?.toInt() ?? 0;
  }
}

/// Lee páginas públicas: respeta robots.txt, saca solo el texto y con tope.
class PageReader {
  PageReader(this.net, this.budget);
  final BrainNet net;
  final SearchBudget budget;
  final _robots = <String, Robots?>{};

  /// Null si el sitio pide que no, si no se puede o si no hay texto.
  Future<String?> read(String url, {int max = 1600}) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !budget.canRead || uri.scheme != 'https' || EuSanctions.isBlocked(uri)) return null;
    if (!await _allowed(uri)) return null;
    budget.pages++;
    try {
      final r = await net.get(uri, accept: 'text/html');
      budget.bytes += r.bytes;
      if (r.url.host != uri.host && !await _allowed(r.url)) return null;
      final t = textOf(r.text, max: max);
      return t.length < 80 ? null : t;
    } on BrainNetError {
      return null;
    }
  }

  Future<bool> _allowed(Uri uri) async {
    if (!_robots.containsKey(uri.host)) {
      try {
        final r = await net.get(uri.replace(path: '/robots.txt', query: null, fragment: null), maxBytes: 400000);
        budget.bytes += r.bytes;
        _robots[uri.host] = Robots.parse(r.text);
      } on BrainNetError catch (e) {
        // Sin robots.txt se puede; si el sitio falla o lo prohíbe, no.
        _robots[uri.host] = (e.status == 404 || e.status == 410) ? Robots(const []) : null;
      }
    }
    return _robots[uri.host]?.allows(uri) ?? false;
  }

  /// El cuerpo del artículo, sin menús ni avisos ni texto escondido.
  static String textOf(String html, {int max = 1600}) {
    final doc = html_parser.parse(html);
    for (final e in doc.querySelectorAll('script,style,noscript,nav,header,footer,aside,form,figure,iframe,template,[hidden],[aria-hidden="true"]')) {
      e.remove();
    }
    bool visible(Element e) {
      for (Element? x = e; x != null; x = x.parent) {
        final s = (x.attributes['style'] ?? '').replaceAll(' ', '').toLowerCase();
        if (s.contains('display:none') || s.contains('visibility:hidden') || s.contains('font-size:0') || s.contains('opacity:0')) return false;
      }
      return true;
    }

    final root = doc.querySelector('article') ?? doc.querySelector('main') ?? doc.body;
    final out = StringBuffer();
    for (final p in root?.querySelectorAll('p') ?? const <Element>[]) {
      final t = p.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (t.length < 40 || !visible(p)) continue;
      final s = BrainText.safe(t, max: max).text;
      if (s.isEmpty) continue;
      if (out.length + s.length > max) {
        if (out.isEmpty) out.write(s);
        break;
      }
      if (out.isNotEmpty) out.write(' ');
      out.write(s);
    }
    return out.toString();
  }
}

/// Busca en sitios gratuitos que lo permiten: GDELT, Wikipedia, Europe PMC
/// (salud) y los titulares ya leídos. Con clave propia, también Brave.
class Researcher {
  Researcher({
    required this.net,
    SearchBudget? budget,
    this.keys,
    this.limit = const Duration(seconds: 100),
    this.gdeltGap = const Duration(seconds: 6),
    DateTime Function()? clock,
  }) : budget = budget ?? SearchBudget(),
       _now = clock ?? DateTime.now {
    reader = PageReader(net, this.budget);
  }

  final BrainNet net;
  final SearchBudget budget;
  final Future<Map<String, String>> Function()? keys;

  /// Tope de toda la búsqueda, sin contar lo que escribe la IA.
  final Duration limit;

  /// GDELT pide como mucho una consulta cada cinco segundos.
  final Duration gdeltGap;
  final DateTime Function() _now;
  late final PageReader reader;
  DateTime? _gdeltFree;
  String? _braveKey;

  // ── Planear ──────────────────────────────────────────────────────────

  Future<List<Query>> plan(String question, BrainChain? chain) async {
    final byRule = rulePlan(question);
    if (chain == null) return byRule;
    try {
      final q = await chain.askJson<List<Query>>(
        system: BrainPrompts.planSystem,
        prompt: BrainPrompts.plan(BrainText.safe(question, max: 300).text),
        schema: BrainPrompts.planSchema,
        maxTokens: 160,
        check: (j) => checkPlan(j, question),
      );
      if (q != null && q.length >= 2) return q;
    } catch (_) {}
    return byRule;
  }

  /// De dos a cuatro búsquedas cortas; como mucho una por idioma, y las que
  /// no guarden ningún nombre propio de la pregunta fuera.
  static List<Query>? checkPlan(Map<String, Object?> j, String question) {
    final list = j['queries'];
    if (list is! List) return null;
    final seen = <String>{};
    final out = <Query>[];
    for (final x in list) {
      if (x is! Map) continue;
      final lang = '${x['lang']}'.toLowerCase();
      final q = BrainText.field(x['q'], max: 80).replaceAll(RegExp(r'[^\p{L}\p{N}\s.\-]', unicode: true), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
      if (!BrainPrompts.langs.contains(lang) || q.length < 4 || q.split(' ').length > 8) continue;
      if (seen.add(lang)) out.add((lang: lang, q: q));
      if (out.length == 4) break;
    }
    return out.isEmpty ? null : out;
  }

  static const _question = {
    'que', 'quien', 'quienes', 'como', 'cuando', 'donde', 'cual', 'cuales', 'porque', 'por', 'es', 'son', 'fue', 'esta', //
    'estan', 'hay', 'puede', 'pueden', 'cierto', 'verdad', 'sobre', 'paso', 'pasa', 'pasado', 'ha', 'han', 'realmente', 'hizo', 'hacer', 'sabe', 'dice', 'the', 'who', 'what',
  };

  /// Sin modelo: las palabras que cuentan, en español, y tal cual en inglés
  /// (los nombres propios suelen valer).
  static List<Query> rulePlan(String question) {
    final words = [
      for (final w in question.replaceAll(RegExp(r'[^\p{L}\p{N}\s\-]', unicode: true), ' ').split(RegExp(r'\s+')))
        if (w.length > 2 && !_question.contains(NewsDesk.fold(w)) && NewsDesk.words(w).isNotEmpty) w,
    ];
    final names = [for (final w in words) if (w[0] != w[0].toLowerCase()) w];
    final es = words.take(6).join(' ');
    final en = (names.length >= 2 ? names : words).take(4).join(' ');
    return [if (es.isNotEmpty) (lang: 'es', q: es), if (en.isNotEmpty) (lang: 'en', q: en)];
  }

  /// Los mismos nombres en otros idiomas, según Wikidata (dominio público).
  Future<List<Query>> withNames(List<Query> q) async {
    if (q.length >= 3 || !budget.canSearch) return q;
    final base = q.where((x) => x.lang == 'en').firstOrNull ?? q.firstOrNull;
    if (base == null) return q;
    try {
      final s = await _json(Uri.https('www.wikidata.org', '/w/api.php', {
        'action': 'wbsearchentities', 'search': base.q, 'language': 'es', 'uselang': 'es', 'limit': '1', 'format': 'json', //
      }));
      final id = ((s is Map ? s['search'] : null) as List?)?.firstOrNull;
      if (id is! Map) return q;
      final e = await _json(Uri.https('www.wikidata.org', '/w/api.php', {
        'action': 'wbgetentities', 'ids': '${id['id']}', 'props': 'labels', 'languages': 'en|ru|uk|de|fr', 'format': 'json', //
      }));
      final labels = ((e is Map ? e['entities'] : null) as Map?)?['${id['id']}'];
      final l = labels is Map ? labels['labels'] : null;
      final have = {for (final x in q) x.lang};
      return [
        ...q,
        if (l is Map)
          for (final lang in ['ru', 'fr', 'de'])
            if (!have.contains(lang) && l[lang] is Map) (lang: lang, q: '${(l[lang] as Map)['value']}'),
      ].take(4).toList();
    } catch (_) {
      return q;
    }
  }

  // ── Buscar ───────────────────────────────────────────────────────────

  Future<Object?> _json(Uri u, {Map<String, String> headers = const {}}) async {
    final r = await net.get(u, accept: 'application/json', headers: headers);
    budget.bytes += r.bytes;
    return jsonDecode(r.text);
  }

  static const _gdeltLang = {'es': 'spanish', 'fr': 'french', 'de': 'german', 'ru': 'russian', 'uk': 'ukrainian', 'pl': 'polish', 'nl': 'dutch', 'zh': 'chinese', 'ar': 'arabic'};

  Future<List<SourceNote>> gdelt(Query q) async {
    final now = _now();
    if (_gdeltFree != null && now.isBefore(_gdeltFree!)) {
      final wait = _gdeltFree!.difference(now);
      if (wait > const Duration(seconds: 15)) return const []; // castigado: otra vez será
      await Future<void>.delayed(wait);
    }
    _gdeltFree = _now().add(gdeltGap);
    final words = [for (final w in q.q.split(' ')) if (w.length >= 3) w].take(5).join(' ');
    if (words.isEmpty) return const [];
    final lang = _gdeltLang[q.lang];
    final query = Uri.encodeComponent('$words${lang == null ? '' : ' sourcelang:$lang'}');
    try {
      final j = await _json(Uri.parse(
        'https://api.gdeltproject.org/api/v2/doc/doc?query=$query&mode=artlist&format=json&maxrecords=8&timespan=3months&sort=hybridrel',
      ));
      final arts = j is Map ? j['articles'] : null;
      return [
        if (arts is List)
          for (final a in arts)
            if (a is Map && a['url'] is String && !EuSanctions.isBlockedUrl('${a['url']}'))
              _note(title: '${a['title'] ?? ''}', url: '${a['url']}', outlet: '${a['domain'] ?? ''}', lang: q.lang, at: _seen(a['seendate'])),
      ];
    } on BrainNetError catch (e) {
      if (e.status == 429) _gdeltFree = _now().add(const Duration(minutes: 10));
      rethrow;
    }
  }

  static DateTime? _seen(Object? s) {
    final m = RegExp(r'^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})').firstMatch('${s ?? ''}');
    return m == null ? null : DateTime.utc(_part(m, 1), _part(m, 2), _part(m, 3), _part(m, 4), _part(m, 5));
  }

  static int _part(RegExpMatch m, int i) => int.parse(m.group(i)!);

  Future<List<SourceNote>> wikipedia(Query q) async {
    final host = '${q.lang}.wikipedia.org';
    final j = await _json(Uri.https(host, '/w/api.php', {
      'action': 'query', 'generator': 'search', 'gsrsearch': q.q, 'gsrlimit': '2', 'gsrnamespace': '0', //
      'prop': 'extracts|info', 'inprop': 'url', 'exintro': '1', 'explaintext': '1', 'exlimit': '2', 'exchars': '1200', 'format': 'json',
    }));
    final pages = ((j is Map ? j['query'] : null) as Map?)?['pages'];
    return [
      if (pages is Map)
        for (final p in pages.values)
          if (p is Map && '${p['extract'] ?? ''}'.length > 80)
            SourceNote(
              id: 'wiki:${q.lang}:${p['pageid']}',
              title: '${p['title']}',
              body: BrainText.safe('${p['extract']}', max: 900).text,
              kind: EvidenceKind.press,
              origin: 'wikipedia',
              outlet: 'Wikipedia (${q.lang})',
              url: '${p['fullurl'] ?? 'https://$host/?curid=${p['pageid']}'}',
              lang: q.lang,
              at: DateTime.tryParse('${p['touched']}') ?? _now(),
            ),
    ];
  }

  static final _health = RegExp(r'virus|brote|gripe|epidemi|pandemi|vacun|enfermedad|infecc|contagi|bacteri|outbreak|disease|influenza|h5n1|covid|mpox|sarampion|colera|ebola');

  Future<List<SourceNote>> europePmc(Query q) async {
    final j = await _json(Uri.https('www.ebi.ac.uk', '/europepmc/webservices/rest/search', {
      'query': q.q, 'format': 'json', 'pageSize': '3', 'resultType': 'core', 'sort': 'P_PDATE_D desc', //
    }));
    final list = ((j is Map ? j['resultList'] : null) as Map?)?['result'];
    return [
      if (list is List)
        for (final a in list)
          if (a is Map && a['title'] is String)
            SourceNote(
              id: 'pmc:${a['id']}',
              title: BrainText.safe('${a['title']}', max: 240).text,
              body: BrainText.safe('${a['abstractText'] ?? ''}'.replaceAll(RegExp('<[^>]+>'), ' '), max: 900).text,
              kind: EvidenceKind.press,
              origin: 'ciencia:${a['id']}',
              outlet: 'Europe PMC',
              url: 'https://europepmc.org/article/${a['source']}/${a['id']}',
              lang: 'en',
              at: DateTime.tryParse('${a['firstPublicationDate']}') ?? _now(),
            ),
    ];
  }

  Future<List<SourceNote>> brave(Query q, String key) async {
    final j = await _json(
      Uri.https('api.search.brave.com', '/res/v1/web/search', {'q': q.q, 'count': '6', 'search_lang': q.lang == 'zh' ? 'zh-hans' : q.lang}),
      headers: {'X-Subscription-Token': key},
    );
    final list = ((j is Map ? j['web'] : null) as Map?)?['results'];
    return [
      if (list is List)
        for (final a in list)
          if (a is Map && a['url'] is String && !EuSanctions.isBlockedUrl('${a['url']}'))
            _note(
              title: '${a['title'] ?? ''}',
              url: '${a['url']}',
              outlet: Uri.tryParse('${a['url']}')?.host ?? '',
              lang: q.lang,
              body: BrainText.safe('${a['description'] ?? ''}', max: 300).text,
              at: DateTime.tryParse('${a['page_age']}'),
            ),
    ];
  }

  SourceNote _note({required String title, required String url, required String outlet, required String lang, String body = '', DateTime? at}) {
    final t = BrainText.safe(title.replaceAll(RegExp(r'\s+([,.:;?!])'), r'$1'), max: 240).text;
    final state = Origins.stateOf(outlet, url);
    return SourceNote(
      id: 'web:${NewsDesk.fold(url).hashCode.toUnsigned(32).toRadixString(16)}',
      title: t,
      body: body,
      kind: EvidenceKind.press,
      origin: state == null ? 'web:$outlet' : 'estado:$state',
      outlet: outlet,
      url: url,
      lang: lang,
      side: Sides.ofCode(state),
      interested: Origins.interested(outlet, url, StrategicFilter.places(t).states),
      at: at ?? _now(),
    );
  }

  /// Lo que ya tiene Centinela sobre [question].
  static List<SourceNote> own(String question, NewsBoard? news, SituationBoard? board, {int max = 6}) {
    final q = Origins.bag(question);
    if (q.isEmpty) return const [];
    final scored = <(double, SourceNote)>[];
    double hit(String t) {
      final b = Origins.bag(t);
      return q.where(b.contains).length / q.length;
    }

    for (final s in [...?board?.situations, ...?board?.weak]) {
      for (final e in s.evidence) {
        final h = hit('${e.title} ${s.title}');
        if (h < 0.5) continue;
        scored.add((
          h,
          SourceNote(
            id: e.id,
            title: e.title,
            kind: e.kind,
            origin: e.origin,
            outlet: e.outlet,
            at: e.at,
            url: e.url,
            lang: e.lang,
            side: Sides.ofCode(Origins.stateOf(e.outlet, e.url)),
            interested: e.interested,
          ),
        ));
      }
    }
    for (final st in news?.stories ?? const <NewsStory>[]) {
      final keys = Origins.of([
        for (final r in st.refs) (id: r.id, title: r.title, summary: r.summary, outlet: r.outlet, url: r.url, lang: r.lang, bloc: r.bloc),
      ]);
      for (final r in st.refs) {
        final h = hit('${r.titleEs ?? r.title} ${r.title} ${r.summary}');
        if (h < 0.5) continue;
        final state = Origins.stateOf(r.outlet, r.url);
        scored.add((
          h,
          SourceNote(
            id: r.id,
            title: r.title,
            body: r.summary,
            kind: EvidenceKind.press,
            origin: keys[r.id] ?? r.outlet,
            outlet: r.outlet,
            at: r.at,
            url: r.url,
            lang: r.lang,
            side: Sides.ofCode(state),
            interested: Origins.interested(r.outlet, r.url, StrategicFilter.places(r.title).states),
          ),
        ));
      }
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    final seen = <String>{};
    return [for (final (_, n) in scored) if (seen.add(n.id)) n].take(max).toList();
  }

  /// Todas las búsquedas, en orden y sin pasarse del tiempo. Un buscador que
  /// falla no para a los demás.
  Future<({List<SourceNote> notes, List<String> queries, List<String> failed})> gather(
    String question,
    List<Query> plan, {
    NewsBoard? news,
    SituationBoard? board,
  }) async {
    budget.roll(_now());
    final until = _now().add(limit);
    final notes = own(question, news, board);
    final did = <String>[if (news != null || board != null) 'Titulares ya leídos: $question'], failed = <String>[];
    try {
      _braveKey = (await keys?.call().timeout(const Duration(seconds: 3)))?['brave'];
    } catch (_) {}
    Future<void> run(String name, Query q, Future<List<SourceNote>> Function() f) async {
      if (!budget.canSearch || _now().isAfter(until)) return;
      budget.queries++;
      did.add('$name (${q.lang}): ${q.q}');
      try {
        notes.addAll(await f().timeout(until.difference(_now()) + const Duration(seconds: 1)));
      } catch (e) {
        failed.add('$name no respondió');
      }
    }

    for (final q in plan) {
      await run('Wikipedia', q, () => wikipedia(q));
      if (_braveKey case final k? when k.isNotEmpty) await run('Brave', q, () => brave(q, k));
      await run('GDELT', q, () => gdelt(q));
    }
    if (_health.hasMatch(NewsDesk.fold(question))) {
      final en = plan.where((q) => q.lang == 'en').firstOrNull;
      if (en != null) await run('Europe PMC', en, () => europePmc(en));
    }
    final seen = <String>{};
    final relevant = _relevant(question, plan, [for (final n in notes) if (n.title.length > 8 && seen.add(n.id)) n]);
    // Se abren las que solo traen titular: una por sitio, seis como mucho.
    final hosts = <String>{};
    final out = <SourceNote>[];
    var opened = 0;
    for (final n in relevant.take(12)) {
      final host = Uri.tryParse(n.url ?? '')?.host ?? '';
      if (n.body.length < 200 && opened < 6 && host.isNotEmpty && _now().isBefore(until) && hosts.add(host)) {
        opened++;
        final t = await reader.read(n.url!);
        if (t != null) {
          out.add(withBody(n, t));
          continue;
        }
      }
      out.add(n);
    }
    return (notes: out, queries: did, failed: failed.toSet().toList());
  }

  static List<SourceNote> _relevant(String question, List<Query> plan, List<SourceNote> notes) {
    final bags = [Origins.bag(question), for (final q in plan) Origins.bag(q.q)];
    double score(SourceNote n) {
      final b = Origins.bag(n.text);
      return bags.map((q) => q.isEmpty ? 0.0 : q.where(b.contains).length / q.length).fold(0, (a, c) => a > c ? a : c);
    }

    final s = [for (final n in notes) (score(n), n)]..sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final (v, n) in s) if (v >= 0.34) n];
  }

  static SourceNote withBody(SourceNote n, String body) => SourceNote(
    id: n.id,
    title: n.title,
    body: body,
    kind: n.kind,
    origin: n.origin,
    outlet: n.outlet,
    url: n.url,
    lang: n.lang,
    side: n.side,
    interested: n.interested,
    against: n.against,
    at: n.at,
  );

  static SituationEvidence evidence(SourceNote n) => SituationEvidence(
    id: n.id,
    kind: n.kind,
    origin: n.origin,
    outlet: n.outlet,
    title: n.title,
    at: n.at,
    url: n.url,
    lang: n.lang,
    interested: n.interested,
    against: n.against,
  );

  /// Contesta. Sin [chain] enseña lo encontrado, sin redactar.
  Future<ResearchResult> answer(
    ResearchRequest r, {
    BrainChain? chain,
    NewsBoard? news,
    SituationBoard? board,
    void Function(List<String> queries)? onPlan,
  }) async {
    budget.roll(_now());
    ResearchResult out({String answer = '', List<Finding> findings = const [], List<SituationEvidence> ev = const [], List<String> q = const [], String? failed}) =>
        ResearchResult(source: 'brain', at: _now(), id: r.id, question: r.question, answer: answer, findings: findings, evidence: ev, queries: q, failed: failed);
    if (r.question.trim().length < 4) return out(failed: 'Escribe una pregunta un poco más larga.');
    var plan = await this.plan(r.question, chain);
    plan = await withNames(plan);
    onPlan?.call([for (final q in plan) '${q.lang}: ${q.q}']);
    final got = await gather(r.question, plan, news: news, board: board);
    if (got.notes.isEmpty) {
      final capped = !budget.canSearch;
      return out(
        q: got.queries,
        failed: capped
            ? 'Hoy ya se han hecho todas las búsquedas permitidas. Mañana se renuevan.'
            : got.failed.isNotEmpty
            ? 'No se pudo buscar: ${got.failed.join(', ').toLowerCase()}. Mira la conexión y prueba otra vez.'
            : 'No se ha encontrado nada sobre eso en las fuentes que se pueden consultar.',
      );
    }
    final ev = [for (final n in got.notes) evidence(n)];
    if (chain == null) {
      return out(
        q: got.queries,
        ev: ev,
        answer: 'Sin la inteligencia activada no se redacta una respuesta; estas son las fuentes encontradas, para que las leas.',
        findings: [
          for (final n in got.notes.take(5))
            Finding(text: '«${n.title}»', standing: ClaimStanding.unproven, evidence: [n.id], why: n.outlet),
        ],
      );
    }
    final picked = BrainChain.pick(got.notes, 7);
    final claims = <SourceClaim>[];
    for (final n in picked) {
      claims.addAll(await chain.read(n, question: r.question));
    }
    final groups = await chain.compare(claims);
    final lines = BrainChain.noteLines(groups);
    final given = [r.question, ...lines, for (final n in picked) n.text];
    final raw = await chain.askJson<String>(
      system: BrainPrompts.answerSystem,
      prompt: BrainPrompts.answer(BrainText.safe(r.question, max: 300).text, lines),
      schema: BrainPrompts.answerSchema,
      maxTokens: 300,
      check: (j) {
        final a = BrainText.neutral(BrainText.field(j['answer'], max: 700));
        return a.length < 15 || !BrainText.spanish(a) ? null : a;
      },
    );
    final sentences = [
      for (final s in raw == null ? const <String>[] : BrainText.sentences(raw))
        if (BrainChain.fault(s, groups, given) == null) s,
    ];
    final bad = await chain.critic(lines, sentences);
    final parts = BrainChain.split(groups);
    final text = [for (final (i, s) in sentences.indexed) if (!bad.contains(i)) s].join(' ');
    return out(
      q: got.queries,
      ev: ev,
      findings: [...parts.agreed, ...parts.disputed],
      answer: text.isNotEmpty ? text : 'No hay una respuesta clara. Esto es lo que dicen las fuentes, con su sello.',
    );
  }
}
