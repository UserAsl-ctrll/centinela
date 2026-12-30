import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/plants.dart' show fold;
import '../../core/saber/manuals.dart';
import '../library/downloads.dart';
import '../library/saber.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'book_screen.dart';
import 'situation_widgets.dart';
import 'skill_screens.dart';

/// La estantería: los manuales enteros que van dentro de la app.
class ManualsScreen extends StatelessWidget {
  const ManualsScreen({super.key, required this.catalog});
  final ManualCatalog catalog;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          SkillHeader(
            title: 'Manuales',
            note:
                '${catalog.cards.length} manuales libres, enteros y sin conexión. Traducidos por máquina con control de cifras; '
                'el original va al lado.',
          ),
          for (final t in {for (final c in catalog.cards) c.topic}) ...[
            BlockTitle(t),
            SurfaceCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Column(
                children: [
                  for (final c in catalog.cards)
                    if (c.topic == t)
                      LinkRow(
                        icon: Icons.menu_book_rounded,
                        title: c.title,
                        detail: '${c.about}\n${c.ref} · ${c.pages} páginas',
                        onTap: () => ManualScreen.open(context, c.id),
                      ),
                ],
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

/// Un manual por dentro: texto en español por páginas, con el original y el
/// PDF para ver los dibujos.
class ManualScreen extends StatefulWidget {
  const ManualScreen({super.key, required this.id, this.page, this.pdf = 0, this.passage, this.manual, this.catalog, this.shelf});
  final String id;

  /// Página o pasaje por el que se abre.
  final int? page, passage;
  final int pdf;

  /// Para tests; si no, los de la app.
  final Future<Manual>? manual;
  final Future<ManualCatalog>? catalog;
  final OfflineShelf? shelf;

  static void open(BuildContext context, String id, {int? page, int pdf = 0, int? passage}) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => ManualScreen(id: id, page: page, pdf: pdf, passage: passage)));

  @override
  State<ManualScreen> createState() => _ManualScreenState();
}

class _ManualScreenState extends State<ManualScreen> {
  late final _data = (widget.manual ?? SaberAssets.manual(widget.id), widget.catalog ?? SaberAssets.catalog()).wait;
  late final OfflineShelf _shelf = widget.shelf ?? OfflineShelf.shared;
  static const _center = ValueKey('inicio');

  int? _start;
  var _original = false;
  final _find = TextEditingController();

  @override
  void initState() {
    super.initState();
    unawaited(_shelf.load());
  }

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  void _go(int i) {
    Navigator.of(context).pop();
    setState(() => _start = i);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    body: SafeArea(
      child: FutureBuilder(
        future: _data,
        builder: (context, snap) {
          if (snap.hasError) return const Center(child: Text('No se pudo abrir este manual.'));
          final d = snap.data;
          if (d == null) return const Center(child: CircularProgressIndicator());
          final (m, c) = d;
          final start = (_start ??= widget.passage ?? (widget.page == null ? 0 : m.indexOfPage(widget.page!, pdf: widget.pdf))).clamp(
            0,
            m.passages.length - 1,
          );
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                child: Row(
                  children: [
                    RoundOutlineButton(
                      icon: Icons.arrow_back_rounded,
                      tooltip: 'Volver',
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(m.title, style: Txt.title.copyWith(fontSize: 17), maxLines: 2, overflow: TextOverflow.ellipsis),
                          Text(m.ref, style: Txt.bodySoft.copyWith(fontSize: 12)),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Buscar e índice',
                      icon: const Icon(Icons.manage_search_rounded),
                      onPressed: () => _index(m),
                    ),
                    IconButton(
                      tooltip: _original ? 'Ocultar el original' : 'Ver el original en inglés',
                      icon: Icon(Icons.translate_rounded, color: _original ? Ui.accent : null),
                      onPressed: () => setState(() => _original = !_original),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: CustomScrollView(
                  key: ValueKey(start),
                  center: _center,
                  slivers: [
                    SliverList.builder(
                      itemCount: start,
                      itemBuilder: (context, i) => _passage(m, c, start - 1 - i),
                    ),
                    SliverList.builder(
                      key: _center,
                      itemCount: m.passages.length - start,
                      itemBuilder: (context, i) => _passage(m, c, start + i),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    ),
  );

  Widget _passage(Manual m, ManualCatalog c, int i) {
    final p = m.passages[i];
    final before = i == 0 ? null : m.passages[i - 1];
    final head = p.heading.isNotEmpty && p.heading != before?.heading;
    final page = before == null || p.page != before.page || p.pdf != before.pdf;
    final note = p.note == null ? null : c.notes[p.note];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (page) _PageLine(manual: m, passage: p, shelf: _shelf),
          if (head) ...[
            const SizedBox(height: 6),
            Text(p.heading, style: Txt.title.copyWith(fontSize: 19)),
            const SizedBox(height: 8),
          ],
          if (note != null) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Tone.red.bg, borderRadius: BorderRadius.circular(Ui.rInner)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.do_not_disturb_on_outlined, size: 18, color: Tone.red.fg),
                      const SizedBox(width: 8),
                      Expanded(child: Text('Hoy no se hace así', style: Txt.label.copyWith(fontSize: 14))),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(note.text, style: Txt.body),
                  const SizedBox(height: 4),
                  Text(note.source, style: Txt.bodySoft.copyWith(fontSize: 12)),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          SelectableText(p.text, style: Txt.prose.copyWith(fontSize: 16, height: 1.6, color: note == null ? null : Ui.inkSoft)),
          if (!p.translated)
            Text('En inglés: al traducir no cuadraban las cifras.', style: Txt.bodySoft.copyWith(fontSize: 12))
          else if (_original) ...[
            const SizedBox(height: 8),
            Text(p.en, style: Txt.bodySoft.copyWith(fontStyle: FontStyle.italic)),
          ],
        ],
      ),
    );
  }

  Future<void> _index(Manual m) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => StatefulBuilder(
      builder: (context, set) {
        final q = fold(_find.text.trim());
        final rows = <(int, String, String)>[];
        if (q.length < 3) {
          var last = '';
          for (final (i, p) in m.passages.indexed) {
            if (p.heading.isNotEmpty && p.heading != last) rows.add((i, p.heading, 'pág. ${p.page}'));
            if (p.heading.isNotEmpty) last = p.heading;
          }
        } else {
          for (final (i, p) in m.passages.indexed) {
            final t = fold(p.text);
            final at = t.indexOf(q);
            if (at >= 0 && rows.length < 80) {
              final a = (at - 40).clamp(0, p.text.length), b = (at + 90).clamp(0, p.text.length);
              rows.add((i, '…${p.text.substring(a, b).trim()}…', 'pág. ${p.page}'));
            }
          }
        }
        return SizedBox(
          height: MediaQuery.sizeOf(context).height * .8,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  controller: _find,
                  onChanged: (_) => set(() {}),
                  decoration: InputDecoration(
                    hintText: 'Buscar en este manual',
                    filled: true,
                    fillColor: Ui.track,
                    prefixIcon: const Icon(Icons.search_rounded),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(Ui.rInner), borderSide: BorderSide.none),
                  ),
                ),
              ),
              Expanded(
                child: rows.isEmpty
                    ? Center(child: Text(q.length < 3 ? 'Este manual no trae índice.' : 'No sale en este manual.', style: Txt.bodySoft))
                    : ListView.builder(
                        itemCount: rows.length,
                        itemBuilder: (context, i) => ListTile(
                          title: Text(rows[i].$2, style: Txt.body),
                          trailing: Text(rows[i].$3, style: Txt.bodySoft),
                          onTap: () => _go(rows[i].$1),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// Separador de página, con el PDF original (para los dibujos).
class _PageLine extends StatelessWidget {
  const _PageLine({required this.manual, required this.passage, required this.shelf});
  final Manual manual;
  final ManualPassage passage;
  final OfflineShelf shelf;

  OfflineItem get _item =>
      OfflineItem(
    name: '${manual.id}-${passage.pdf}.pdf',
    title: 'Dibujos: ${manual.title}',
    url: manual.pdfUrl(passage.pdf),
  );

  Future<void> _tap(BuildContext context) async {
    final f = shelf.file(_item.name);
    if (f != null) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => PdfScreen.file(title: manual.title, file: f.path, page: passage.page)),
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Descargar el original'),
        content: const Text('Es el PDF escaneado, con los dibujos. Puede pesar de 5 a 60 MB: mejor con wifi. Después se abre sin conexión.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Ahora no')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Descargar')),
        ],
      ),
    );
    if (ok ?? false) unawaited(shelf.fetch(_item, anyNetwork: true));
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 4),
    child: Row(
      children: [
        Text('PÁG. ${passage.page}', style: Txt.mono),
        const SizedBox(width: 10),
        Expanded(child: Divider(color: Ui.outline)),
        ListenableBuilder(
          listenable: shelf,
          builder: (context, _) {
            final p = shelf.progress(_item.name);
            return TextButton(
              onPressed: () => unawaited(_tap(context)),
              child: Text(
                (p?.running ?? false)
                    ? 'Bajando ${((p!.value ?? 0) * 100).round()} %'
                    : shelf.file(_item.name) != null
                    ? 'Ver dibujos'
                    : 'Dibujos (PDF)',
                style: Txt.label.copyWith(fontSize: 12, color: Ui.inkSoft),
              ),
            );
          },
        ),
      ],
    ),
  );
}
