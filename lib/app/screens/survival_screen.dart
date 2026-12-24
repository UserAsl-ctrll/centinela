import 'package:material_ui/material_ui.dart';

import '../../core/module_host.dart';
import '../../core/search.dart';
import '../features.dart';
import '../library/library.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'ask_screen.dart';
import 'dashboard_screen.dart';
import 'guide_screen.dart';
import 'library_screen.dart';
import 'prepare_screen.dart';
import 'remedy_card.dart';
import 'saber_screen.dart';
import 'safety_cards.dart';
import 'situation_widgets.dart';

/// Pestaña «Supervivencia»: preguntar, prepararse y saber hacer, sin conexión.
/// Aquí es donde la persona habla con la inteligencia. Cada cosa, en su
/// pantalla y a un toque.
class SurvivalScreen extends StatefulWidget {
  const SurvivalScreen({
    super.key,
    required this.host,
    required this.library,
    required this.onSearch,
    this.now = DateTime.now,
    this.radar = Features.radar,
    this.group = Features.group,
  });
  final ModuleHost host;
  final BookLibrary library;

  /// Abre el buscador, ya filtrado a lo que se sabe hacer.
  final void Function({SearchSection? section}) onSearch;
  final DateTime Function() now;
  final bool radar;
  final bool group;

  @override
  State<SurvivalScreen> createState() => _SurvivalScreenState();
}

class _SurvivalScreenState extends State<SurvivalScreen> {
  static const _examples = ['¿Cómo potabilizo agua?', '¿Cómo hago fuego sin mechero?', '¿Cómo curo una herida?'];

  final _question = TextEditingController();

  @override
  void dispose() {
    _question.dispose();
    super.dispose();
  }

  void _ask([String? q]) {
    final text = (q ?? _question.text).trim();
    FocusScope.of(context).unfocus();
    _question.clear();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AskScreen(
          plants: SaberScreen.load(),
          library: widget.library,
          initial: text.isEmpty ? null : text,
          safety: SafetyAsset.load(),
          remedies: RemedyAsset.load(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Semantics(header: true, child: Text('Supervivencia', style: Txt.headline)),
        ),
        const SizedBox(height: 14),
        SurfaceCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Pregunta lo que necesites', style: Txt.title.copyWith(fontSize: 18)),
              const SizedBox(height: 4),
              Text('Contesta con los libros y las fichas de tu móvil, y dice de dónde lo saca.', style: Txt.body),
              const SizedBox(height: 12),
              TextField(
                key: const Key('supervivencia-pregunta'),
                controller: _question,
                style: Txt.body.copyWith(fontSize: 15),
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _ask(),
                decoration: InputDecoration(
                  hintText: '¿Cómo…?',
                  filled: true,
                  fillColor: Ui.track,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(Ui.rInner), borderSide: BorderSide.none),
                  suffixIcon: IconButton(tooltip: 'Preguntar', icon: const Icon(Icons.arrow_upward_rounded), onPressed: _ask),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [for (final e in _examples) ActionChip(label: Text(e), onPressed: () => _ask(e))],
              ),
            ],
          ),
        ),
        const BlockTitle('Prepararte'),
        _links([
          LinkRow(
            icon: Icons.checklist_rounded,
            title: 'Qué preparar esta semana',
            detail: 'Tres tareas como mucho, según tu casa y lo que pasa.',
            onTap: () => PrepareScreen.open(context, widget.host, now: widget.now),
          ),
          LinkRow(
            icon: Icons.space_dashboard_outlined,
            title: 'Aquí y ahora',
            detail: 'A quién llamar donde estás, batería, luz y presión.',
            onTap: () => openPanel(context, widget.host, now: widget.now, radar: widget.radar, group: widget.group),
          ),
          LinkRow(
            icon: Icons.explore_outlined,
            title: 'Brújula y camino de vuelta',
            detail: 'Guarda un sitio y te lleva, sin cobertura.',
            onTap: () => GuideScreen.open(context, board: widget.host.blackboard, bus: widget.host.bus, now: widget.now),
          ),
        ]),
        const BlockTitle('Saber hacer'),
        _LibraryCard(library: widget.library),
        const SizedBox(height: 8),
        _links([
          LinkRow(
            icon: Icons.eco_outlined,
            title: 'Plantas silvestres',
            detail: 'Fichas, cuáles son tóxicas, con cuáles se confunden y qué hacer si alguien se intoxica.',
            onTap: () => SaberScreen.open(context, library: widget.library),
          ),
          LinkRow(
            icon: Icons.search_rounded,
            title: 'Buscar plantas, remedios y libros',
            onTap: () => widget.onSearch(section: SearchSection.saber),
          ),
        ]),
      ],
    ),
  );

  static Widget _links(List<Widget> rows) => SurfaceCard(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: Column(children: rows),
  );
}

/// La biblioteca: cuántos libros hay y si se está descargando alguno.
class _LibraryCard extends StatelessWidget {
  const _LibraryCard({required this.library});
  final BookLibrary library;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: library,
    builder: (context, _) {
      final n = library.books.length;
      final downloading = library.downloads.where((d) => d.running).firstOrNull;
      return SurfaceCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LinkRow(
              icon: Icons.menu_book_rounded,
              title: n == 0 ? 'Biblioteca' : 'Biblioteca ($n ${n == 1 ? 'libro' : 'libros'})',
              detail: n == 0
                  ? 'Medicina, agua, cultivo y supervivencia: descarga los libros con wifi y léelos sin conexión.'
                  : library.books.take(4).map((b) => b.title).join(', '),
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute<void>(builder: (_) => LibraryScreen(library: library))),
            ),
            if (downloading != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: downloading.progress,
                  minHeight: 6,
                  backgroundColor: Ui.track,
                  color: Ui.accent,
                ),
              ),
              const SizedBox(height: 6),
              Text('Descargando ${downloading.book.title}…', style: Txt.bodySoft),
              const SizedBox(height: 10),
            ],
          ],
        ),
      );
    },
  );
}
