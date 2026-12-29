import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/module_host.dart';
import '../../core/remedies.dart';
import '../../core/saber/ailments.dart';
import '../../core/saber/garden.dart';
import '../../core/saber/guides.dart';
import '../../core/saber/manuals.dart';
import '../../core/saber/videos.dart';
import '../../core/search.dart';
import '../features.dart';
import '../library/library.dart';
import '../library/saber.dart';
import '../map/map_card.dart';
import '../offline_kit.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'ailment_screens.dart';
import 'chat_screen.dart';
import 'dashboard_screen.dart';
import 'downloads_screen.dart';
import 'garden_screen.dart';
import 'guide_screen.dart';
import 'library_screen.dart';
import 'manual_screen.dart';
import 'photo_screen.dart';
import 'prepare_screen.dart';
import 'remedy_card.dart';
import 'saber_screen.dart';
import 'situation_widgets.dart';
import 'skill_screens.dart';
import 'video_screens.dart';

/// Lo que va dentro de la app para saber hacer: guías, manuales, vídeos y huerto.
typedef SkillShelf = ({
  GuideBook guides,
  ManualCatalog manuals,
  List<SkillVideo> videos,
  GardenBook garden,
  AilmentBook ailments,
  Remedies remedies,
});

Future<SkillShelf> loadSkillShelf() async {
  final (g, m, v, h, a, r) = await (
    SaberAssets.guides(),
    SaberAssets.catalog(),
    SaberAssets.videos(),
    SaberAssets.garden(),
    SaberAssets.ailments(),
    RemedyAsset.load(),
  ).wait;
  return (guides: g, manuals: m, videos: v, garden: h, ailments: a, remedies: r);
}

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
    this.shelf,
    this.kit,
  });
  final OfflineKit? kit;

  /// Para tests; si no, lo que va en la app.
  final Future<SkillShelf>? shelf;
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
  static const _examples = ['¿Dónde hay agua cerca?', '¿Cómo curo la gripe con plantas?', '¿Qué pasa hoy?'];

  late final Future<SkillShelf> _shelf = widget.shelf ?? loadSkillShelf();

  late final _kit = widget.kit ?? OfflineKit(board: widget.host.blackboard, bus: widget.host.bus, library: widget.library, now: widget.now);

  final _question = TextEditingController();

  @override
  void initState() {
    super.initState();
    // El buscador de la documentación, listo para la primera pregunta.
    if (widget.shelf == null) unawaited(ChatSources.load().then((_) {}, onError: (Object _) {}));
  }

  @override
  void dispose() {
    _question.dispose();
    if (widget.kit == null) _kit.dispose();
    super.dispose();
  }

  void _ask([String? q]) {
    final text = (q ?? _question.text).trim();
    FocusScope.of(context).unfocus();
    _question.clear();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatScreen(
          board: widget.host.blackboard,
          bus: widget.host.bus,
          library: widget.library,
          initial: text.isEmpty ? null : text,
          now: widget.now,
        ),
      ),
    );
  }

  void _photo(PhotoAsk a) => unawaited(
    PhotoScreen.open(context, a, board: widget.host.blackboard, bus: widget.host.bus, library: widget.library, now: widget.now),
  );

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
              Text('Contesta con las guías del móvil y con lo que sabe de hoy y de tu zona. Dice de dónde lo saca.', style: Txt.body),
              const SizedBox(height: 12),
              TextField(
                key: const Key('supervivencia-pregunta'),
                controller: _question,
                style: Txt.body.copyWith(fontSize: 15),
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _ask(),
                decoration: InputDecoration(
                  hintText: '¿Cómo…? ¿Dónde…? ¿Qué pasa…?',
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
              const SizedBox(height: 12),
              Text('O enséñamelo', style: Txt.label.copyWith(fontSize: 15)),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final (i, a) in PhotoAsk.values.indexed) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(child: _PhotoButton(ask: a, onTap: () => _photo(a))),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: Ui.gap),
        KitCard(
          kit: _kit,
          onOpen: () => DownloadsScreen.open(context, board: widget.host.blackboard, bus: widget.host.bus, now: widget.now),
        ),
        const BlockTitle('Tu mapa'),
        MapCard(board: widget.host.blackboard, bus: widget.host.bus, now: widget.now),
        FutureBuilder<SkillShelf>(
          future: _shelf,
          builder: (context, snap) => switch (snap.data) {
            final d? => _Skills(shelf: d, now: widget.now),
            null => const SizedBox.shrink(),
          },
        ),
        const BlockTitle('Plantas y libros'),
        _links([
          LinkRow(
            icon: Icons.eco_outlined,
            title: 'Plantas silvestres',
            detail: 'Reconocerlas, cuáles son tóxicas, con cuáles se confunden y qué hacer si alguien se intoxica.',
            onTap: () => SaberScreen.open(context, library: widget.library),
          ),
          LinkRow(
            icon: Icons.search_rounded,
            title: 'Buscar plantas, remedios y libros',
            onTap: () => widget.onSearch(section: SearchSection.saber),
          ),
        ]),
        const SizedBox(height: 8),
        _LibraryCard(library: widget.library),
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
      ],
    ),
  );

  static Widget _links(List<Widget> rows) => SurfaceCard(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: Column(children: rows),
  );
}

/// Enseñar una foto: qué planta es, si está caducado, qué hay ahí.
class _PhotoButton extends StatelessWidget {
  const _PhotoButton({required this.ask, required this.onTap});
  final PhotoAsk ask;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Ui.track,
    borderRadius: BorderRadius.circular(Ui.rInner),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Ui.rInner),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
        child: Column(
          children: [
            Icon(ask.icon, size: 22, color: Ui.ink),
            const SizedBox(height: 6),
            Text(ask.short, style: Txt.label.copyWith(fontSize: 13), textAlign: TextAlign.center),
          ],
        ),
      ),
    ),
  );
}

/// Los temas, el huerto, los manuales y los vídeos.
class _Skills extends StatelessWidget {
  const _Skills({required this.shelf, required this.now});
  final SkillShelf shelf;
  final DateTime Function() now;

  void _go(BuildContext context, Widget screen) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final (:guides, :manuals, :videos, :garden, :ailments, :remedies) = shelf;
    final half = gardenHalf(now());
    final sow = <Crop>{
      for (final t in [GardenTask.sowInside, GardenTask.sowOutside, GardenTask.plantOut]) ...?garden.now(half)[t],
    };
    final pick = garden.now(half)[GardenTask.harvest] ?? const <Crop>[];
    String names(Iterable<Crop> l) => l.take(4).map((c) => c.name.toLowerCase()).join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const BlockTitle('Medicina sin farmacia'),
        SurfaceCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: LinkRow(
            icon: Icons.spa_outlined,
            title: 'Curar con plantas',
            detail:
                'Gripe, fiebre, dolor de cabeza, heridas: las ${ailments.ailments.length} dolencias más comunes, '
                'con ${remedies.remedies.length} remedios de Europa y del mundo.',
            onTap: () => _go(context, AilmentsScreen(ailments: ailments, remedies: remedies, guides: guides)),
          ),
        ),
        BlockTitle(
          'Cómo se hace',
          trailing: TextButton(
            onPressed: () => _go(context, AllGuidesScreen(book: guides)),
            child: Text('Las ${guides.guides.length} guías'),
          ),
        ),
        LayoutBuilder(
          builder: (context, box) {
            // Con la letra muy grande, una sola columna.
            final two = box.maxWidth / MediaQuery.textScalerOf(context).scale(1) > 280;
            final w = two ? (box.maxWidth - 8) / 2 : box.maxWidth;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in guides.topics)
                  ConstrainedBox(
                    // Dos líneas de alto siempre: la cuadrícula queda recta.
                    constraints: BoxConstraints.tightFor(width: w).copyWith(
                      minHeight: 28 + MediaQuery.textScalerOf(context).scale(36),
                      maxHeight: double.infinity,
                    ),
                    child: SurfaceCard(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                      onTap: () => SkillTopicScreen.open(context, t, guides, videos),
                      child: Row(
                        children: [
                          Icon(skillIcon(t.id), size: 21, color: Ui.ink),
                          const SizedBox(width: 10),
                          Expanded(child: Text(t.title, style: Txt.label.copyWith(fontSize: 14, height: 1.25))),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const BlockTitle('Comida propia'),
        SurfaceCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: LinkRow(
            icon: Icons.calendar_month_outlined,
            title: 'Huerto: qué toca ahora',
            detail: [
              if (sow.isNotEmpty) 'Sembrar o plantar: ${names(sow)}.',
              if (pick.isNotEmpty) 'Recoger: ${names(pick)}.',
              if (sow.isEmpty && pick.isEmpty) 'Esta quincena, nada.',
              'Y cuánta comida sale de tus metros.',
            ].join(' '),
            onTap: () => _go(context, GardenScreen(garden: garden, guides: guides, now: now)),
          ),
        ),
        const BlockTitle('Manuales y vídeos'),
        SurfaceCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: [
              LinkRow(
                icon: Icons.menu_book_rounded,
                title: '${manuals.cards.length} manuales enteros',
                detail: 'Militares, de agricultura, de agua y de conservas, en español. Ya van en el móvil.',
                onTap: () => _go(context, ManualsScreen(catalog: manuals)),
              ),
              LinkRow(
                icon: Icons.play_circle_outline_rounded,
                title: '${videos.length} vídeos',
                detail: 'Pesca, casa, oficios, fuego, frío, conservas. Y los tuyos. Se ven sin conexión.',
                onTap: () => _go(context, VideosScreen(videos: videos, topics: guides.topics)),
              ),
            ],
          ),
        ),
      ],
    );
  }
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
