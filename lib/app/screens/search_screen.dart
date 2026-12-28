import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/ai.dart';
import '../../core/ask.dart';
import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../../core/plants.dart';
import '../../core/remedies.dart';
import '../../core/saber/ailments.dart';
import '../../core/saber/guides.dart';
import '../../core/safety.dart';
import '../../core/search.dart';
import '../../core/tension.dart';
import '../../core/warning.dart';
import '../library/library.dart';
import '../library/plant_photos.dart';
import '../library/saber.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'ailment_screens.dart';
import 'book_screen.dart';
import 'brain_card.dart';
import 'plant_screen.dart';
import 'remedy_card.dart';
import 'safety_cards.dart';
import 'saber_screen.dart';
import 'skill_screens.dart';
import 'world_home.dart' show openSource;

/// Buscar en todo Centinela: Saber (plantas, remedios, libros), el vigía
/// (avisos y titulares), la tensión social y la historia. Por palabras
/// siempre; por significado si está el modelo de búsqueda; y, si está el de
/// inteligencia, una respuesta que cita lo encontrado.
class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.board,
    required this.bus,
    required this.now,
    this.library,
    this.initial,
    this.section,
    this.plants,
    this.remedies,
    this.safety,
    this.dial,
  });
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;
  final BookLibrary? library;
  final String? initial;

  /// Con qué filtro se abre (desde Saber, solo Saber).
  final SearchSection? section;

  /// Para tests; si no, los assets de Saber.
  final Future<PlantBook>? plants;
  final Future<Remedies>? remedies;
  final Future<Safety>? safety;
  final void Function(String number)? dial;

  static Future<void> open(
    BuildContext context, {
    required Blackboard board,
    required EventBus bus,
    required DateTime Function() now,
    BookLibrary? library,
    String? initial,
    SearchSection? section,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SearchScreen(board: board, bus: bus, now: now, library: library, initial: initial, section: section),
    ),
  );

  /// Al arrancar la app: plantas y remedios a la IA, para que prepare la
  /// biblioteca por significado por detrás (sin abrir el buscador).
  static Future<void> publishCorpus(EventBus bus, DateTime Function() now) async {
    try {
      final plants = await SaberScreen.load();
      final remedies = await RemedyAsset.load();
      Safety? safety;
      try {
        safety = await SafetyAsset.load();
      } catch (_) {}
      bus.publish(
        SearchCorpus(
          source: 'ui',
          at: now(),
          name: 'saber',
          docs: [
            ...Search.plants(plants, safety: safety),
            ...Search.remedies(remedies),
            ...Search.guides(await SaberAssets.guides()),
            ...Search.ailments(await SaberAssets.ailments()),
          ],
        ),
      );
    } catch (_) {
      // Sin fichas no hay nada que preparar; el buscador por palabras sigue.
    }
  }

  static const examples = ['Me arde la garganta', 'Agua potable sin hervir', 'Gas lacrimógeno', 'Setas venenosas'];

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _q = TextEditingController();
  Timer? _debounce;
  StreamSubscription<AiSearchResult>? _semSub;
  StreamSubscription<AiAnswer>? _ansSub;
  StreamSubscription<SearchIndexState>? _idxSub;
  bool _warmedIntel = false;

  PlantBook? _plants;
  Remedies? _remedies;
  Safety? _safety;
  GuideBook? _guides;
  AilmentBook? _ailments;
  List<SearchDoc> _corpus = const [];
  List<AskBook>? _books;

  String _query = '';
  late SearchSection? _section = widget.section;
  List<SearchHit> _lexical = const [];
  List<SearchDoc> _bookDocs = const [];
  List<String> _semantic = const [];
  late SearchIndexState? _index = widget.board.latest<SearchIndexState>();
  String? _semFailed;
  AiAnswer? _answer;
  SafetyCheck _check = SafetyCheck.none;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _semSub = widget.bus.on<AiSearchResult>().listen((r) {
      if (!mounted || r.query != _query) return;
      setState(() {
        _semFailed = r.failed;
        if (r.failed == null) _semantic = r.ids;
      });
    });
    _idxSub = widget.bus.on<SearchIndexState>().listen((s) {
      if (mounted) setState(() => _index = s);
    });
    // Que el modelo de búsqueda se cargue ya: la primera pregunta no espera.
    if (_hasSearchModel) widget.bus.publish(AiWarmUp(source: 'ui', at: widget.now(), task: AiTask.search));
    _ansSub = widget.bus.on<AiAnswer>().listen((a) {
      if (mounted && a.query == _query) setState(() => _answer = a);
    });
    unawaited(_load());
  }

  Future<void> _load() async {
    Future<T?> safe<T>(Future<T> f) async {
      try {
        return await f;
      } catch (_) {
        return null;
      }
    }

    final r = await Future.wait<Object?>([
      safe(widget.plants ?? SaberScreen.load()),
      safe(widget.remedies ?? RemedyAsset.load()),
      safe(widget.safety ?? SafetyAsset.load()),
      // En las pruebas las plantas vienen dadas y las guías no hacen falta.
      widget.plants == null ? safe(SaberAssets.guides()) : Future.value(),
      widget.plants == null ? safe(SaberAssets.ailments()) : Future.value(),
    ]);
    if (!mounted) return;
    _plants = r[0] as PlantBook?;
    _remedies = r[1] as Remedies?;
    _safety = r[2] as Safety?;
    _guides = r[3] as GuideBook?;
    _ailments = r[4] as AilmentBook?;
    _rebuildCorpus();
    setState(() => _loading = false);
    if (widget.initial case final q? when q.trim().isNotEmpty) {
      _q.text = q;
      _run(q.trim());
    }
  }

  /// Lo del vigía cambia con cada vuelta: se lee al buscar.
  void _rebuildCorpus() {
    final b = widget.board;
    _corpus = Search.unique([
      if (_plants case final p?) ...Search.plants(p, safety: _safety),
      if (_remedies case final r?) ...Search.remedies(r),
      if (_guides case final g?) ...Search.guides(g),
      if (_ailments case final a?) ...Search.ailments(a),
      if (b.latest<WorldSnapshot>() case final w?) ...Search.world(w),
      if (b.latest<TensionReport>() case final t?) ...Search.tension(t),
      if (b.latest<WarningBoard>() case final w?) ...Search.warnings(w),
      ...Search.history(),
    ]);
  }

  bool get _hasSearchModel => widget.board.latest<AiState>()?.active[AiTask.search] != null;
  bool get _hasIntelModel => widget.board.latest<AiState>()?.active[AiTask.intel] != null;

  void _changed(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _run(text.trim()));
  }

  void _run(String q) {
    if (q == _query) return;
    _rebuildCorpus();
    setState(() {
      _query = q;
      _lexical = q.isEmpty ? const [] : Search.lexical(_corpus, q, limit: 60);
      _bookDocs = const [];
      _semantic = const [];
      _semFailed = null;
      _answer = null;
      _check = q.isEmpty ? SafetyCheck.none : (_safety?.check(q) ?? SafetyCheck.none);
    });
    if (q.isEmpty) return;
    unawaited(_searchBooks(q));
    // La biblioteca ya la tiene la IA (se prepara sola): solo va la pregunta.
    if (_hasSearchModel) widget.bus.publish(AiSearchRequest(source: 'ui', at: widget.now(), query: q, docs: const []));
    // Quien busca suele acabar preguntando: el modelo de texto, cargándose ya.
    if (_hasIntelModel && !_warmedIntel) {
      _warmedIntel = true;
      widget.bus.publish(AiWarmUp(source: 'ui', at: widget.now(), task: AiTask.intel));
    }
  }

  /// Los libros ZIM no se indexan enteros (son enormes): se buscan por
  /// palabras al preguntar, como en "Pregunta a la biblioteca".
  Future<void> _searchBooks(String q) async {
    final lib = widget.library;
    if (lib == null) return;
    try {
      if (_books == null) {
        await lib.load();
        final server = await lib.server();
        final out = <AskBook>[];
        for (final b in lib.books) {
          try {
            final zim = await server.book(b.id);
            if (zim == null) continue;
            out.add(ZimAskBook(id: b.id, title: b.title, zim: zim, index: await lib.index(b)));
          } catch (_) {}
        }
        _books = out;
      }
      if (_books!.isEmpty) return;
      final a = await Ask.answer(q, books: _books!);
      if (!mounted || q != _query) return;
      final docs = [for (final h in a.hits) Search.passage(h.passage)];
      setState(() => _bookDocs = docs);
      if (_hasSearchModel && docs.isNotEmpty) {
        widget.bus.publish(AiSearchRequest(source: 'ui', at: widget.now(), query: q, docs: docs));
      }
    } catch (_) {
      // Un libro dañado no deja sin resultados.
    }
  }

  List<SearchHit> get _hits {
    final books = [for (final (i, d) in _bookDocs.indexed) SearchHit(d, 0, lexical: _lexical.length + i)];
    final lex = [..._lexical, ...books];
    final docs = [..._corpus, ..._bookDocs];
    final all = _semantic.isEmpty ? lex : Search.fuse(docs, lex, _semantic, limit: 60);
    return all;
  }

  void _ask(List<SearchHit> hits) {
    if (!_hasIntelModel) {
      unawaited(BrainSheet.show(context, widget.board, widget.bus, widget.now));
      return;
    }
    setState(() => _answer = AiAnswer(source: 'ui', at: widget.now(), query: _query, working: true));
    widget.bus.publish(
      AiAnswerRequest(source: 'ui', at: widget.now(), query: _query, docs: [for (final h in hits.take(6)) h.doc]),
    );
  }

  void _dial(String n) => (widget.dial ?? (n) => launchUrl(Uri(scheme: 'tel', path: n)))(n);

  void _open(SearchDoc d) {
    final nav = Navigator.of(context);
    switch (d.kind) {
      case SearchKind.plant:
        final p = _plants?.plants.where((p) => p.scientific == d.ref).firstOrNull;
        if (p == null) return;
        unawaited(
          nav.push(
            MaterialPageRoute<void>(
              builder: (_) => PlantScreen(
                plant: p,
                dial: _dial,
                photos: widget.library == null ? null : PlantPhotos.of(widget.library!),
                safety: _safety,
                remedies: _remedies,
              ),
            ),
          ),
        );
      case SearchKind.remedy:
        final r = _remedies?.remedies.where((r) => r.id == d.ref).firstOrNull;
        if (r == null) return;
        unawaited(
          showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            backgroundColor: Ui.bg,
            builder: (_) => SafeArea(
              child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: RemedyCard(remedy: r, open: true)),
            ),
          ),
        );
      case SearchKind.guide:
        final b = _guides;
        if (b?[d.ref ?? ''] case final g?) SkillGuideScreen.open(context, g, b!);
      case SearchKind.ailment:
        final (b, g) = (_ailments, _guides);
        if (b?[d.ref ?? ''] case final a? when g != null) AilmentScreen.open(context, a, remedies: _remedies, guides: g);
      case SearchKind.book:
        final parts = d.ref?.split('|');
        final lib = widget.library;
        final book = parts == null || lib == null ? null : lib.installed(parts.first);
        if (lib == null || book == null) return;
        unawaited(
          nav.push(MaterialPageRoute<void>(builder: (_) => BookScreen(library: lib, book: book, path: parts![1]))),
        );
      default:
        if (d.url case final u?) unawaited(openSource(u));
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    unawaited(_semSub?.cancel());
    unawaited(_ansSub?.cancel());
    unawaited(_idxSub?.cancel());
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hits = _hits;
    final shown = _section == null ? hits : hits.where((h) => h.doc.section == _section).toList();
    final counts = <SearchSection, int>{};
    for (final h in hits) {
      counts[h.doc.section] = (counts[h.doc.section] ?? 0) + 1;
    }
    return Scaffold(
      backgroundColor: Ui.bg,
      appBar: AppBar(title: const Text('Buscar en Centinela'), backgroundColor: Ui.bg),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          TextField(
            key: const Key('search-field'),
            controller: _q,
            autofocus: widget.initial == null,
            textInputAction: TextInputAction.search,
            onChanged: _changed,
            onSubmitted: (t) => _run(t.trim()),
            style: Txt.body,
            decoration: InputDecoration(
              hintText: 'Plantas, remedios, libros, avisos…',
              prefixIcon: const Icon(Icons.search_rounded),
              filled: true,
              fillColor: Ui.card,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
              suffixIcon: _q.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Borrar',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        _q.clear();
                        _run('');
                      },
                    ),
            ),
          ),
          const SizedBox(height: 8),
          _ModeLine(semantic: _hasSearchModel, index: _index, failed: _semFailed, onSetup: () => BrainSheet.show(context, widget.board, widget.bus, widget.now)),
          const SizedBox(height: Ui.gap),
          if (_loading)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (_query.isEmpty)
            _Start(
              topics: Correlate.topics(
                world: widget.board.latest<WorldSnapshot>(),
                tension: widget.board.latest<TensionReport>(),
              ),
              onQuery: (q) {
                _q.text = q;
                _run(q);
              },
            )
          else ...[
            SafetyPanel(check: _check, dial: _dial, remedyNotice: _safety?.remedyNotice),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _chip('Todo (${hits.length})', _section == null, () => setState(() => _section = null)),
                  for (final s in SearchSection.values)
                    if ((counts[s] ?? 0) > 0) _chip('${s.label} (${counts[s]})', _section == s, () => setState(() => _section = s)),
                ],
              ),
            ),
            const SizedBox(height: Ui.gap),
            if (hits.isNotEmpty) ...[
              _AnswerBox(answer: _answer, hasModel: _hasIntelModel, onAsk: () => _ask(shown), onOpen: _open),
              const SizedBox(height: Ui.gap),
            ],
            if (shown.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Nada en Centinela sobre «$_query».'
                  '${_hasSearchModel ? '' : ' Con la inteligencia activa también encontraría frases parecidas.'}',
                  style: Txt.bodySoft,
                  textAlign: TextAlign.center,
                ),
              )
            else
              for (final h in shown.take(40)) ...[_HitCard(hit: h, onTap: () => _open(h.doc)), const SizedBox(height: 10)],
          ],
        ],
      ),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: ChoiceChip(label: Text(label), selected: selected, onSelected: (_) => onTap()),
  );
}

class _ModeLine extends StatelessWidget {
  const _ModeLine({required this.semantic, required this.index, required this.failed, required this.onSetup});
  final bool semantic;
  final SearchIndexState? index;
  final String? failed;
  final VoidCallback onSetup;

  @override
  Widget build(BuildContext context) {
    final i = index;
    final String text;
    if (!semantic) {
      text = 'Busca por palabras. Activa la inteligencia para que entienda frases y sinónimos.';
    } else if (failed case final f?) {
      text = f;
    } else if (i?.paused case final p?) {
      text = '$p Mientras, por palabras y con lo ya preparado.';
    } else if (i != null && !i.ready && i.total > 0) {
      text = 'Preparando la biblioteca por detrás: ${i.indexed} de ${i.total}. Ya puedes buscar.';
    } else {
      final speed = i?.msPerDoc == null ? '' : ' · ${(i!.backend ?? 'cpu').toUpperCase()} ${i.msPerDoc} ms/ficha';
      text = 'Por palabras y por significado, sin conexión${i == null ? '' : ' · ${i.total} fichas'}$speed.';
    }
    return InkWell(
      onTap: semantic ? null : onSetup,
      child: Row(
        children: [
          Icon(semantic ? Icons.auto_awesome_rounded : Icons.text_fields_rounded, size: 14, color: Ui.inkSoft),
          const SizedBox(width: 6),
          Expanded(child: Text(text, style: Txt.bodySoft.copyWith(fontSize: 12))),
        ],
      ),
    );
  }
}

/// Sin pregunta: lo que Centinela vigila ahora y qué leer sobre ello.
class _Start extends StatelessWidget {
  const _Start({required this.topics, required this.onQuery});
  final List<SearchTopic> topics;
  final void Function(String) onQuery;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (topics.isNotEmpty) ...[
        const Padding(padding: EdgeInsets.fromLTRB(4, 4, 4, 10), child: Caption('Relacionado con lo que vigila Centinela')),
        for (final t in topics) ...[
          SurfaceCard(
            onTap: () => onQuery(t.query),
            child: Row(
              children: [
                Icon(Icons.link_rounded, color: Tone.amber.fg),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Qué saber: ${t.label}', style: Txt.title),
                      const SizedBox(height: 4),
                      Text(t.why, style: Txt.bodySoft.copyWith(fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: Ui.inkSoft),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        const SizedBox(height: 6),
      ],
      const Padding(padding: EdgeInsets.fromLTRB(4, 4, 4, 10), child: Caption('Prueba')),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [for (final e in SearchScreen.examples) ActionChip(label: Text(e), onPressed: () => onQuery(e))],
      ),
    ],
  );
}

class _AnswerBox extends StatelessWidget {
  const _AnswerBox({required this.answer, required this.hasModel, required this.onAsk, required this.onOpen});
  final AiAnswer? answer;
  final bool hasModel;
  final VoidCallback onAsk;
  final void Function(SearchDoc) onOpen;

  @override
  Widget build(BuildContext context) {
    final a = answer;
    if (a == null || (a.failed == null && a.text.isEmpty && !a.working)) {
      return Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: onAsk,
          icon: const Icon(Icons.auto_awesome_rounded, size: 18),
          label: Text(hasModel ? 'Que la IA conteste con esto' : 'Activar la inteligencia para que conteste'),
        ),
      );
    }
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, size: 16, color: Tone.violet.fg),
              const SizedBox(width: 6),
              Expanded(child: Text('Respuesta de la IA local', style: Txt.caption)),
              if (a.working) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ),
          const SizedBox(height: 10),
          if (a.failed case final f?)
            Text(f, style: Txt.bodySoft)
          else
            Text(
              a.text.isNotEmpty
                  ? a.text
                  : a.queued
                  ? 'En cola: la IA termina otra cosa y sigue contigo…'
                  : 'Leyendo los fragmentos…',
              style: Txt.prose,
            ),
          if (a.unverified.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Sin verificar (no están en los fragmentos): ${a.unverified.join(', ')}',
              style: Txt.bodySoft.copyWith(fontSize: 12, color: Tone.amber.fg),
            ),
          ],
          if (a.docs.isNotEmpty && !a.working) ...[
            const SizedBox(height: 10),
            Text('Fragmentos que leyó:', style: Txt.bodySoft.copyWith(fontSize: 12)),
            for (final (i, d) in a.docs.indexed)
              InkWell(
                onTap: () => onOpen(d),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(
                    '[E${i + 1}] ${d.kind.label} · ${d.title}',
                    style: Txt.bodySoft.copyWith(fontSize: 12, decoration: TextDecoration.underline),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            const SizedBox(height: 6),
            Text(
              'Puede equivocarse: comprueba en las fichas. No sustituye a un médico ni al 112.',
              style: Txt.bodySoft.copyWith(fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }
}

class _HitCard extends StatelessWidget {
  const _HitCard({required this.hit, required this.onTap});
  final SearchHit hit;
  final VoidCallback onTap;

  static IconData icon(SearchKind k) => switch (k) {
    SearchKind.plant => Icons.eco_outlined,
    SearchKind.remedy => Icons.healing_outlined,
    SearchKind.book || SearchKind.manual => Icons.menu_book_rounded,
    SearchKind.ailment => Icons.spa_outlined,
    SearchKind.guide => Icons.format_list_numbered_rounded,
    SearchKind.alert => Icons.warning_amber_rounded,
    SearchKind.headline => Icons.article_outlined,
    SearchKind.tension => Icons.groups_outlined,
    SearchKind.post => Icons.campaign_outlined,
    SearchKind.precedent => Icons.history_edu_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final d = hit.doc;
    final tone = d.danger >= 2
        ? Tone.red
        : d.danger == 1
        ? Tone.amber
        : Tone.neutral;
    return SurfaceCard(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconSquare(icon: icon(d.kind), color: tone.bg, iconColor: tone.fg),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(d.title, style: Txt.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                Text(d.text, style: Txt.bodySoft.copyWith(fontSize: 13), maxLines: 3, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 6),
                Text(
                  [
                    '${d.section.label} · ${d.kind.label}',
                    if (d.danger >= 2) 'muy tóxica' else if (d.danger == 1) 'tóxica',
                    if (hit.onlyMeaning) 'por significado',
                  ].join(' · '),
                  style: Txt.caption,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
