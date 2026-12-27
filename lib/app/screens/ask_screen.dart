import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/ask.dart';
import '../../core/plants.dart';
import '../../core/remedies.dart';
import '../../core/safety.dart';
import '../library/library.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'book_screen.dart';
import 'remedy_card.dart';
import 'safety_cards.dart';

/// Pregunta a la biblioteca: responde con párrafos de las plantas de Saber y de
/// los libros descargados, cada uno con su fuente. Sin conexión y sin inventar.
class AskScreen extends StatefulWidget {
  const AskScreen({
    super.key,
    required this.plants,
    this.library,
    this.dial,
    this.initial,
    this.safety,
    this.remedies,
  });
  final Future<PlantBook> plants;

  /// Para tests; si no, assets/saber/seguridad.json.
  final Future<Safety>? safety;

  /// Para tests; si no, assets/saber/remedios.json.
  final Future<Remedies>? remedies;
  final BookLibrary? library;
  final void Function(String number)? dial;

  /// Pregunta con la que se abre (opcional).
  final String? initial;

  @override
  State<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends State<AskScreen> {
  final _q = TextEditingController();
  Future<AskAnswer>? _answer;
  Safety? _safety;

  /// La tarjeta de urgencia, en cuanto se sabe (antes de buscar en los libros).
  SafetyCheck? _urgent;

  static const examples = [
    '¿Cómo potabilizo agua?',
    '¿Qué setas son mortales?',
    '¿Cómo hago fuego sin mechero?',
    '¿Qué plantas se confunden con el perejil?',
  ];

  @override
  void initState() {
    super.initState();
    if (widget.initial case final q? when q.trim().isNotEmpty) {
      _q.text = q;
      _answer = _run(q.trim());
    }
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _ask() {
    final q = _q.text.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _urgent = null;
      _answer = _run(q);
    });
  }

  Future<AskAnswer> _run(String q) async {
    final books = <AskBook>[];
    final lib = widget.library;
    // Sin las reglas de seguridad no se responde. Y las urgencias no esperan a abrir los libros.
    final safety = _safety = await (widget.safety ?? SafetyAsset.load());
    final early = safety.check(q);
    if (early.urgent && mounted) setState(() => _urgent = early);
    if (lib != null) {
      await lib.load();
      final server = await lib.server();
      for (final b in lib.books) {
        try {
          final zim = await server.book(b.id);
          if (zim == null) continue;
          books.add(ZimAskBook(id: b.id, title: b.title, zim: zim, index: await lib.index(b)));
        } catch (_) {
          // Un libro que no se abre no frena a los demás.
        }
      }
    }
    PlantBook? plants;
    try {
      plants = await widget.plants;
    } catch (_) {}
    Remedies? remedies;
    try {
      remedies = await (widget.remedies ?? RemedyAsset.load());
    } catch (_) {
      // Sin fichas se responde igual, con la seguridad y los libros.
    }
    return Ask.answer(q, plants: plants, books: books, safety: safety, remedies: remedies);
  }

  void _dial(String n) => (widget.dial ?? (n) => launchUrl(Uri(scheme: 'tel', path: n)))(n);

  void _open(AskPassage p) {
    final lib = widget.library;
    final book = p.book == null ? null : lib?.installed(p.book!);
    if (lib == null || book == null) return;
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => BookScreen(library: lib, book: book, path: p.path)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Ui.bg,
      appBar: AppBar(title: const Text('Pregunta a la biblioteca'), backgroundColor: Ui.bg),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          TextField(
            controller: _q,
            autofocus: widget.initial == null,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _ask(),
            style: Txt.body,
            decoration: InputDecoration(
              hintText: '¿Qué quieres saber?',
              filled: true,
              fillColor: Ui.card,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
              suffixIcon: IconButton(tooltip: 'Preguntar', onPressed: _ask, icon: const Icon(Icons.search_rounded)),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Responde con lo que hay en el móvil: las fichas de plantas y los libros que hayas descargado. '
            'Muestra los párrafos tal cual, con su fuente; no inventa.',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
          const SizedBox(height: Ui.gap),
          if (_answer == null)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final e in examples)
                  ActionChip(
                    label: Text(e),
                    onPressed: () {
                      _q.text = e;
                      _ask();
                    },
                  ),
              ],
            )
          else
            FutureBuilder<AskAnswer>(
              future: _answer,
              builder: (context, snap) {
                final a = snap.data;
                if (snap.hasError) return Text('No se pudo buscar: ${snap.error}', style: Txt.bodySoft);
                if (a == null) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_urgent case final u?) SafetyPanel(check: u, dial: _dial),
                      const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                    ],
                  );
                }
                return _AnswerView(
                  answer: a,
                  dial: _dial,
                  open: _open,
                  hasBooks: widget.library?.books.isNotEmpty ?? false,
                  remedyNotice: _safety?.remedyNotice,
                  notice: _safety?.notice,
                );
              },
            ),
        ],
      ),
    );
  }
}

class _AnswerView extends StatelessWidget {
  const _AnswerView({
    required this.answer,
    required this.dial,
    required this.open,
    required this.hasBooks,
    this.remedyNotice,
    this.notice,
  });
  final AskAnswer answer;
  final void Function(String) dial;
  final void Function(AskPassage) open;
  final bool hasBooks;
  final String? remedyNotice;

  /// "Centinela es una biblioteca de consulta: no diagnostica ni receta…"
  final String? notice;

  @override
  Widget build(BuildContext context) {
    final a = answer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SafetyPanel(check: a.safety, dial: dial, remedyNotice: remedyNotice),
        if (a.remedies.isNotEmpty || a.remediesNote != null) ...[
          const Padding(padding: EdgeInsets.fromLTRB(4, 4, 4, 10), child: Caption('Fichas con evidencia')),
          for (final (i, r) in a.remedies.indexed) ...[
            RemedyCard(remedy: r, open: i == 0, index: i + 1),
            const SizedBox(height: Ui.gap),
          ],
          if (a.remediesNote case final note?)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, Ui.gap),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.child_care_outlined, size: 16, color: Tone.amber.fg),
                  const SizedBox(width: 6),
                  Expanded(child: Text(note, style: Txt.bodySoft.copyWith(fontSize: 12))),
                ],
              ),
            ),
          if (a.hits.isNotEmpty)
            const Padding(padding: EdgeInsets.fromLTRB(4, 4, 4, 10), child: Caption('En la biblioteca')),
        ],
        for (final w in a.warnings) ...[
          SurfaceCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.dangerous_outlined, color: Tone.red.fg),
                const SizedBox(width: 10),
                Expanded(child: Text(w, style: Txt.body)),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (a.empty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              a.terms.isEmpty
                  ? 'Escribe la pregunta con alguna palabra concreta: "agua", "fuego", "seta"…'
                  : hasBooks
                  ? 'La biblioteca no dice nada de "${a.terms.join(' ')}".'
                  : 'Las plantas no dicen nada de "${a.terms.join(' ')}". Descarga libros en Supervivencia, Biblioteca, '
                        'para poder preguntar sobre agua, fuego, primeros auxilios…',
              style: Txt.bodySoft,
              textAlign: TextAlign.center,
            ),
          )
        else
          for (final h in a.hits) ...[
            SurfaceCard(
              onTap: h.passage.book == null ? null : () => open(h.passage),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(h.passage.text, style: Txt.prose),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(
                        h.passage.book == null ? Icons.eco_outlined : Icons.menu_book_rounded,
                        size: 16,
                        color: Ui.inkSoft,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${h.passage.source} · ${h.passage.title}',
                          style: Txt.bodySoft.copyWith(fontSize: 12),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (h.passage.book != null) Icon(Icons.chevron_right_rounded, size: 18, color: Ui.inkSoft),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
        if (notice != null && (!a.safety.isEmpty || a.safety.remedy))
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
            child: Text(notice!, style: Txt.bodySoft.copyWith(fontSize: 12)),
          ),
      ],
    );
  }
}
