import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/ai.dart';
import '../../core/ask.dart';
import '../../core/blackboard.dart';
import '../../core/brain.dart';
import '../../core/event_bus.dart';
import '../../core/plants.dart';
import '../../core/remedies.dart';
import '../../core/saber/ailments.dart';
import '../../core/saber/chat.dart';
import '../../core/saber/docs.dart';
import '../../core/prep.dart';
import '../../core/saber/grounding.dart';
import '../../core/saber/guides.dart';
import '../../core/saber/here.dart';
import '../../core/safety.dart';
import '../../core/search.dart';
import '../../core/today.dart';
import '../library/library.dart';
import '../library/saber.dart';
import '../map/map_screen.dart';
import '../map/near_answer.dart';
import '../today_visit.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'ailment_screens.dart';
import 'book_screen.dart';
import 'manual_screen.dart';
import 'plant_screen.dart';
import 'remedy_card.dart';
import 'saber_screen.dart';
import 'safety_cards.dart';
import 'situation_widgets.dart';
import 'situation_screen.dart';
import 'skill_screens.dart';

/// Lo que lee la conversación. En las pruebas se le da hecho.
class ChatSources {
  ChatSources({required this.index, required this.guides, required this.safety, this.remedies, this.plants, Future<DocsIndex>? full})
    : full = full ?? Future.value(index);

  /// Solo las guías: está al momento y contesta casi todo.
  final DocsIndex index;

  /// Guías, manuales y plantas: la primera vez tarda unos segundos.
  final Future<DocsIndex> full;
  final GuideBook guides;
  final Safety safety;
  final Remedies? remedies;
  final PlantBook? plants;

  static Future<ChatSources>? _loading;

  /// Se prepara una vez, al abrir Supervivencia, para que la primera pregunta
  /// no espere.
  static Future<ChatSources> load() => _loading ??= _load().onError((Object e, StackTrace s) {
    _loading = null; // se reintenta en la próxima pregunta
    Error.throwWithStackTrace(e, s);
  });

  static Future<ChatSources> _load() async {
    final safety = await SafetyAsset.load();
    final (plants, remedies, guides, ailments) = await (
      SaberScreen.load(),
      RemedyAsset.load(),
      SaberAssets.guides(),
      SaberAssets.ailments(),
    ).wait;
    return ChatSources(
      index: DocsIndex.build(guides: guides, ailments: ailments),
      full: SaberAssets.index(plants: plants, safety: safety),
      guides: guides,
      safety: safety,
      remedies: remedies,
      plants: plants,
    );
  }
}

/// Hablar con la documentación: se pregunta con palabras de andar por casa y
/// contesta con lo que está escrito en las guías y los manuales. Nada más.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.board,
    required this.bus,
    this.library,
    this.initial,
    this.sources,
    this.safety,
    this.dial,
    this.now = DateTime.now,
  });
  final Blackboard board;
  final EventBus bus;
  final BookLibrary? library;
  final String? initial;
  final Future<ChatSources>? sources;

  /// Para tests; las urgencias no esperan a lo demás.
  final Future<Safety>? safety;
  final void Function(String number)? dial;
  final DateTime Function() now;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _Turn {
  _Turn(this.question);
  final String question;
  SafetyCheck safety = SafetyCheck.none;
  List<Remedy> remedies = const [];
  String? remediesNote;
  SkillAnswer? answer;
  List<AskHit> books = const [];
  String? failed;

  /// Si pregunta por aquí y ahora, lo que sabe el móvil.
  HereAnswer? here;

  /// Lo que escribe la IA: pedido, y ya comprobado.
  bool writing = false;
  Grounded? written;
}

class _ChatScreenState extends State<ChatScreen> {
  static const _examples = [
    '¿Qué pasa hoy?',
    '¿Dónde hay agua cerca?',
    '¿Qué me falta por preparar?',
    '¿Cómo hago fuego con lluvia?',
    '¿Cómo limpio una herida?',
    '¿Cómo potabilizo agua?',
    '¿Qué siembro para tener comida en invierno?',
    '¿Cómo hago una trampa para peces?',
  ];

  final _q = TextEditingController();
  final _scroll = ScrollController();
  final _turns = <_Turn>[];
  late final Future<ChatSources> _sources = widget.sources ?? ChatSources.load();
  StreamSubscription<AiAnswer>? _sub;
  GuideBook? _guides;
  Remedies? _remedies;

  bool get _hasAi => widget.board.latest<AiState>()?.active[AiTask.intel] != null;

  @override
  void initState() {
    super.initState();
    _sub = widget.bus.on<AiAnswer>().listen(_onAi);
    if (_hasAi) widget.bus.publish(AiWarmUp(source: 'ui', at: widget.now(), task: AiTask.intel));
    if (widget.initial case final q? when q.trim().isNotEmpty) unawaited(_ask(q.trim()));
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    _q.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send() {
    final q = _q.text.trim();
    if (q.isEmpty) return;
    _q.clear();
    unawaited(_ask(q));
  }

  Future<void> _ask(String q) async {
    final before = _turns.lastOrNull?.question;
    final t = _Turn(q);
    setState(() => _turns.add(t));
    _toEnd();
    try {
      // Primero, si hay una vida en juego. Sin esperar a nada más.
      final safety = await (widget.safety ?? (widget.sources == null ? SafetyAsset.load() : _sources.then((s) => s.safety)));
      t.safety = safety.check(q);
      if (mounted) setState(() {});
      final about = t.safety.alarms.isEmpty ? HereAsk.of(q) : null;
      if (about != null) return await _here(t, about);
      final s = await _sources;
      _guides = s.guides;
      _remedies = s.remedies;
      // Si una guía contesta de lleno, sale ya; lo demás se añade después.
      final alarm = t.safety.alarms.isNotEmpty;
      SkillAnswer calm(SkillAnswer a) => alarm ? a.during(urgent: t.safety.urgent) : a;
      final quick = calm(SkillAnswer.of(s.index, q, before: before));
      if (quick.lead != null && quick.hits.first.coverage >= .6) {
        t.answer = quick;
        if (mounted) setState(() {});
      }
      final a = t.answer = calm(SkillAnswer.of(await s.full, q, before: before));
      final found = t.safety.urgent ? null : s.remedies?.findFor(q);
      t
        // La ficha de la dolencia ya trae sus plantas: solo las que se nombran.
        ..remedies = [
          for (final r in found?.shown ?? const <Remedy>[])
            if (a.lead?.ailment == null || Remedies.named(r, q)) r,
        ]
        ..remediesNote = a.lead?.ailment == null ? found?.note : null;
      if (_hasAi && a.wantsAi && !alarm) {
        t.writing = true;
        widget.bus.publish(
          AiAnswerRequest(source: 'ui', at: widget.now(), query: q, docs: a.docs, strict: true, before: before),
        );
      }
      if (mounted) setState(() {});
      _toEnd();
      if (!t.safety.urgent) t.books = await _inBooks(q);
      if (mounted && t.books.isNotEmpty) setState(() {});
    } on Object {
      t.failed = 'No se pudo abrir la documentación. Cierra la app y vuelve a entrar.';
      if (mounted) setState(() {});
    }
  }

  /// Lo de aquí y ahora: se contesta con datos, al momento. La IA, si está,
  /// contesta además justo a lo preguntado, y se comprueba igual.
  Future<void> _here(_Turn t, HereAsk ask) async {
    final now = widget.now();
    final h = switch (ask.topic) {
      HereTopic.battery => Here.battery(widget.board),
      HereTopic.light => Here.light(widget.board, now),
      HereTopic.place => Here.place(widget.board, now),
      HereTopic.prepare => Here.prepare(widget.board, now, await PrepStore.load()),
      HereTopic.day => Here.day(
        widget.board,
        Glance.of(todayModel(widget.board, now), digest: widget.board.latest<DayDigest>(), threats: widget.board.latest<ThreatBoard>()),
      ),
      HereTopic.near => await nearAnswer(widget.board, ask.kind!),
    };
    if (!mounted) return;
    t.here = h;
    if (_hasAi && h.docs.isNotEmpty) {
      t.writing = true;
      widget.bus.publish(AiAnswerRequest(source: 'ui', at: now, query: t.question, docs: h.docs, strict: true));
    }
    setState(() {});
    _toEnd();
  }

  void _openHere(HereLine l) {
    if (l.situationId case final id?) {
      unawaited(SituationScreen.open(context, id, board: widget.board, bus: widget.bus, now: widget.now));
    } else if (l.point case final p?) {
      unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => MapScreen(board: widget.board, bus: widget.bus, now: widget.now, start: (p, 17))),
        ),
      );
    }
  }

  void _onAi(AiAnswer e) {
    final t = _turns.where((t) => t.writing && t.question == e.query).lastOrNull;
    if (t == null || e.working || e.queued || !mounted) return;
    setState(() {
      t
        ..writing = false
        ..written = e.failed != null
            ? null
            : t.here != null
            ? SkillAnswer.verifyWith(e.text, [for (final d in t.here!.docs) '${d.title}. ${d.text}'])
            : t.answer?.verify(e.text);
    });
  }

  /// Los libros descargados (Kiwix), solo los párrafos tal cual.
  Future<List<AskHit>> _inBooks(String q) async {
    final lib = widget.library;
    if (lib == null) return const [];
    await lib.load();
    if (lib.books.isEmpty) return const [];
    final server = await lib.server();
    final books = <AskBook>[];
    for (final b in lib.books) {
      try {
        final zim = await server.book(b.id);
        if (zim != null) books.add(ZimAskBook(id: b.id, title: b.title, zim: zim, index: await lib.index(b)));
      } on Object {
        // Un libro que no se abre no frena a los demás.
      }
    }
    return (await Ask.answer(q, books: books)).hits.take(3).toList();
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    // La pregunta queda arriba y la respuesta se lee de seguido.
    if (_scroll.hasClients && _turns.length > 1) {
      unawaited(
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        ),
      );
    }
  });

  void _dial(String n) => (widget.dial ?? (n) => unawaited(launchUrl(Uri(scheme: 'tel', path: n))))(n);

  void _open(Doc d) {
    switch (d.kind) {
      case DocKind.guide:
        SkillGuideScreen.open(context, d.guide!, _guides!);
      case DocKind.ailment:
        AilmentScreen.open(context, d.ailment!, remedies: _remedies, guides: _guides!);
      case DocKind.manual:
        ManualScreen.open(context, d.manual!.id, passage: d.passage);
      case DocKind.plant:
        unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PlantScreen(plant: d.plant!))));
    }
  }

  void _openBook(AskPassage p) {
    final lib = widget.library;
    final book = p.book == null ? null : lib?.installed(p.book!);
    if (lib == null || book == null) return;
    unawaited(
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => BookScreen(library: lib, book: book, path: p.path))),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: const Text('Pregunta'), backgroundColor: Ui.bg),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: [
                if (_turns.isEmpty) ...[
                  Text('Pregunta lo que necesites.', style: Txt.title.copyWith(fontSize: 18)),
                  const SizedBox(height: 6),
                  Text(
                    'Contesta con las guías, los manuales y las plantas que van en la app, y con lo que sabe de hoy y de '
                    'tu zona. Si no lo sabe, te lo dice.',
                    style: Txt.body.copyWith(color: Ui.inkSoft),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [for (final e in _examples) ActionChip(label: Text(e), onPressed: () => unawaited(_ask(e)))],
                  ),
                ],
                for (final t in _turns) ..._turn(t),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            child: TextField(
              key: const Key('conversacion'),
              controller: _q,
              autofocus: widget.initial == null,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _send(),
              style: Txt.body.copyWith(fontSize: 16),
              decoration: InputDecoration(
                hintText: _turns.isEmpty ? '¿Cómo…?' : 'Sigue preguntando',
                filled: true,
                fillColor: Ui.card,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(Ui.rCard), borderSide: BorderSide.none),
                suffixIcon: IconButton(tooltip: 'Preguntar', onPressed: _send, icon: const Icon(Icons.arrow_upward_rounded)),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  List<Widget> _turn(_Turn t) => [
    Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.only(left: 48, top: 8, bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        decoration: BoxDecoration(color: Ui.ink, borderRadius: BorderRadius.circular(Ui.rCard)),
        child: Text(t.question, style: Txt.body.copyWith(color: Ui.onInk, fontSize: 15)),
      ),
    ),
    if (!t.safety.isEmpty) SafetyPanel(check: t.safety, dial: _dial),
    if (t.failed case final f?)
      Text(f, style: Txt.body)
    else if (t.here case final h?) ...[
      if (t.writing) _waiting('La IA del móvil está contestando.'),
      if (t.written case final w?) ...[
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final l in w.lines) Text(l.text, style: Txt.body.copyWith(fontSize: 16, height: 1.45)),
              const SizedBox(height: 8),
              Text('Contestado por la IA del móvil con lo de abajo.', style: Txt.bodySoft.copyWith(fontSize: 12)),
            ],
          ),
        ),
        const SizedBox(height: 10),
      ],
      _HereCard(answer: h, onOpen: _openHere),
    ]
    else if (t.answer case final a?)
      ..._answer(t, a)
    else
      const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
    const SizedBox(height: 12),
  ];

  Widget _waiting(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
    child: Row(
      children: [
        const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: Txt.bodySoft)),
      ],
    ),
  );

  List<Widget> _answer(_Turn t, SkillAnswer a) {
    final lead = a.lead;
    return [
      if (t.writing) _waiting('La IA del móvil lo está resumiendo. Ya puedes leer lo escrito.'),
      if (t.written case final w?) ...[_Written(written: w, docs: a.evidence, open: _open), const SizedBox(height: 10)],
      // La guía antes que las hierbas: una herida se lava, no se unta.
      if (lead?.guide case final g?) ...[_GuideAnswer(guide: g, open: () => _open(lead!)), const SizedBox(height: 10)],
      if (lead?.ailment case final d?) ...[
        _AilmentAnswer(ailment: d, remedies: _remedies, who: Remedies.patientOf(t.question), open: () => _open(lead!)),
        const SizedBox(height: 10),
      ],
      for (final (i, r) in t.remedies.take(2).indexed) ...[
        RemedyCard(remedy: r, open: i == 0 && lead == null, index: i + 1),
        const SizedBox(height: 10),
      ],
      if (t.remediesNote case final n?)
        Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 10), child: Text(n, style: Txt.bodySoft)),
      if (a.empty && t.safety.isEmpty && t.remedies.isEmpty && t.books.isEmpty)
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('No está en la documentación', style: Txt.title.copyWith(fontSize: 18)),
              const SizedBox(height: 6),
              Text(
                'No me lo invento. Prueba con otras palabras, o descarga más libros en la biblioteca.',
                style: Txt.body,
              ),
            ],
          ),
        ),
      if (!a.empty && a.rest.isNotEmpty) ...[
        if (lead != null) const Padding(padding: EdgeInsets.fromLTRB(4, 6, 4, 8), child: Caption('También lo cuentan')),
        for (final d in a.rest) ...[
          _Passage(doc: d, long: lead == null, open: () => _open(d)),
          const SizedBox(height: 8),
        ],
      ],
      if (t.books.isNotEmpty) ...[
        const Padding(padding: EdgeInsets.fromLTRB(4, 6, 4, 8), child: Caption('En tus libros descargados')),
        for (final h in t.books) ...[
          SurfaceCard(
            padding: const EdgeInsets.all(16),
            onTap: () => _openBook(h.passage),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(h.passage.text, style: Txt.body.copyWith(fontSize: 15), maxLines: 8, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 8),
                _From(icon: Icons.menu_book_rounded, text: '${h.passage.source} · ${h.passage.title}'),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    ];
  }
}

/// Lo de aquí y ahora: datos del móvil, no de un manual.
class _HereCard extends StatelessWidget {
  const _HereCard({required this.answer, required this.onOpen});
  final HereAnswer answer;
  final void Function(HereLine) onOpen;

  @override
  Widget build(BuildContext context) => SurfaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(answer.title, style: Txt.title.copyWith(fontSize: 19)),
        const SizedBox(height: 6),
        for (final l in answer.lines)
          InkWell(
            onTap: l.point == null && l.situationId == null ? null : () => onOpen(l),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  Icon(
                    l.alert
                        ? Icons.warning_amber_rounded
                        : l.point != null
                        ? Icons.place_outlined
                        : Icons.arrow_right_rounded,
                    size: 19,
                    color: l.alert ? Tone.amber.fg : Ui.inkSoft,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l.text, style: Txt.body.copyWith(fontSize: 15)),
                        if (l.detail case final d?) Text(d, style: Txt.bodySoft),
                      ],
                    ),
                  ),
                  if (l.point != null || l.situationId != null) Icon(Icons.chevron_right_rounded, color: Ui.inkSoft),
                ],
              ),
            ),
          ),
        if ((answer.note ?? '').isNotEmpty) ...[const SizedBox(height: 6), Text(answer.note!, style: Txt.bodySoft)],
      ],
    ),
  );
}

/// El resumen de la IA, con cada frase atada a lo que leyó.
class _Written extends StatelessWidget {
  const _Written({required this.written, required this.docs, required this.open});
  final Grounded written;
  final List<Doc> docs;
  final void Function(Doc) open;

  @override
  Widget build(BuildContext context) {
    final used = <int>{for (final l in written.lines) ...l.refs}.toList()..sort();
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final l in written.lines)
            PointRow(l.text, color: Ui.accent, style: Txt.body.copyWith(fontSize: 16, height: 1.45)),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final i in used) SoftChip(icon: Icons.menu_book_rounded, label: docs[i].title, onTap: () => open(docs[i])),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            written.dropped.isEmpty
                ? 'Resumido por la IA del móvil. Cada frase está en lo que cita.'
                : 'Resumido por la IA del móvil. Se han quitado ${written.dropped.length} '
                      '${written.dropped.length == 1 ? 'frase que no estaba' : 'frases que no estaban'} en lo que cita.',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// La guía que contesta, con sus pasos a la vista.
class _GuideAnswer extends StatelessWidget {
  const _GuideAnswer({required this.guide, required this.open});
  final Guide guide;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) => SurfaceCard(
    onTap: open,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(guide.title, style: Txt.title.copyWith(fontSize: 19)),
        const SizedBox(height: 10),
        if (guide.avoid.isNotEmpty) ...[
          PointRow(guide.avoid.first, icon: Icons.warning_amber_rounded, iconSize: 17, color: Tone.red.fg),
          const SizedBox(height: 4),
        ],
        for (final (i, s) in guide.steps.indexed) PointRow(s, number: i + 1),
        const SizedBox(height: 4),
        const _From(icon: Icons.arrow_forward_rounded, text: 'Abrir la guía: material, trucos y de qué manual sale'),
      ],
    ),
  );
}

/// La dolencia por la que se pregunta: lo grave, los pasos y qué plantas.
class _AilmentAnswer extends StatelessWidget {
  const _AilmentAnswer({required this.ailment, required this.remedies, required this.who, required this.open});
  final Ailment ailment;
  final Remedies? remedies;
  final Patient who;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final a = ailment;
    final helpers = [
      for (final h in a.helpers)
        if (remedies?[h.remedy] case final r? when Remedies.fits(r, who)) r,
    ];
    return SurfaceCard(
      onTap: open,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(a.name, style: Txt.title.copyWith(fontSize: 19)),
          const SizedBox(height: 10),
          if (a.callNow.isNotEmpty)
            PointRow('112 si: ${a.callNow.join(' ')}', icon: Icons.emergency_rounded, iconSize: 17, color: Tone.red.fg),
          PointRow('Médico si: ${a.doctor.first}', icon: Icons.local_hospital_outlined, iconSize: 17, color: Tone.amber.fg),
          const SizedBox(height: 4),
          for (final (i, s) in a.steps.indexed) PointRow(s, number: i + 1),
          if (helpers.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Plantas que ayudan', style: Txt.label.copyWith(fontSize: 15)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final r in helpers) SoftChip(icon: Icons.spa_outlined, label: r.name, onTap: () => HelperCard.open(context, r)),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Text(a.limit, style: Txt.body),
          const SizedBox(height: 8),
          const _From(icon: Icons.arrow_forward_rounded, text: 'Abrir la ficha: cómo reconocerla, dosis y fuentes'),
        ],
      ),
    );
  }
}

class _Passage extends StatelessWidget {
  const _Passage({required this.doc, required this.long, required this.open});
  final Doc doc;
  final bool long;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final guide = doc.guide;
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      onTap: open,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (doc.title.isNotEmpty) ...[
            Text(doc.title, style: Txt.label.copyWith(fontSize: 15, height: 1.3)),
            const SizedBox(height: 5),
          ],
          Text(
            guide?.when ?? doc.text,
            style: Txt.body.copyWith(fontSize: 15, color: long ? null : Ui.inkSoft),
            maxLines: long ? 14 : 4,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 8),
          _From(icon: guide != null ? skillIcon(guide.topic) : Icons.menu_book_rounded, text: doc.source),
        ],
      ),
    );
  }
}

class _From extends StatelessWidget {
  const _From({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 15, color: Ui.inkSoft),
      const SizedBox(width: 6),
      Expanded(
        child: Text(text, style: Txt.bodySoft.copyWith(fontSize: 12.5), maxLines: 2, overflow: TextOverflow.ellipsis),
      ),
    ],
  );
}
