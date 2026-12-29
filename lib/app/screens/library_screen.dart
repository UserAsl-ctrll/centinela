import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/depot.dart' show WaitFor;
import '../library/library.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'book_screen.dart';
import 'share_books_screen.dart';

/// Elige un .zim del móvil y devuelve su ruta (null = cancelado).
typedef PickZim = Future<String?> Function();

Future<String?> pickZimFile() async => (await FilePicker.pickFile(dialogTitle: 'Elige un libro (.zim)'))?.path;

/// Abre un libro instalado (por defecto, el lector con navegador integrado).
typedef OpenBook = void Function(BuildContext context, InstalledBook book);

void openBookReader(BuildContext context, InstalledBook book) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => BookScreen(library: BookLibraryScope.of(context), book: book),
  ),
);

/// Para que el lector encuentre la biblioteca sin pasarla por cada pantalla.
class BookLibraryScope extends InheritedNotifier<BookLibrary> {
  const BookLibraryScope({super.key, required BookLibrary library, required super.child}) : super(notifier: library);
  static BookLibrary of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BookLibraryScope>()!.notifier!;
}

/// Catálogo de la app (assets/saber/biblioteca.json), leído una vez.
Future<List<CatalogBook>> loadBookCatalog() =>
    _catalog ??= rootBundle.loadString('assets/saber/biblioteca.json').then(CatalogBook.parse);
Future<List<CatalogBook>>? _catalog;

/// Icono y tono de cada tema.
(IconData, Tone) topicLook(String topic) => switch (topic) {
  'Medicina' => (Icons.medical_services_outlined, Tone.red),
  'Agua y comida' => (Icons.water_drop_outlined, Tone.blue),
  'Cultivo' => (Icons.grass_rounded, Tone.green),
  'Supervivencia' => (Icons.terrain_rounded, Tone.amber),
  'Plantas' => (Icons.eco_outlined, Tone.green),
  _ => (Icons.menu_book_outlined, Tone.neutral),
};

/// La biblioteca: libros en el móvil y los que se pueden descargar, por temas.
class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key, required this.library, this.catalog, this.pick = pickZimFile, this.open});
  final BookLibrary library;
  final Future<List<CatalogBook>>? catalog;
  final PickZim pick;
  final OpenBook? open;

  @override
  Widget build(BuildContext context) {
    return BookLibraryScope(
      library: library,
      child: Scaffold(
        backgroundColor: Ui.bg,
        body: SafeArea(
          child: FutureBuilder<List<CatalogBook>>(
            future: catalog ?? loadBookCatalog(),
            builder: (context, snap) =>
                ListenableBuilder(listenable: library, builder: (context, _) => _body(context, snap.data ?? const [])),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, List<CatalogBook> catalog) {
    final books = library.books;
    final known = {for (final b in catalog) b.id};
    final own = books.where((b) => !known.contains(b.id)).toList();
    final total = books.fold<int>(0, (s, b) => s + b.bytes);
    final topics = <String>{for (final b in catalog) b.topic};
    void openBook(BuildContext ctx, InstalledBook b) => (open ?? openBookReader)(ctx, b);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Row(
          children: [
            RoundOutlineButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Volver',
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: () => _import(context),
              icon: const Icon(Icons.file_open_outlined, size: 18),
              label: const Text('Importar .zim'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Biblioteca', style: Txt.headline),
              const SizedBox(height: 4),
              Text(
                books.isEmpty
                    ? 'Descarga ahora, con internet, lo que quieras tener a mano. Después se lee sin conexión.'
                    : '${books.length} ${books.length == 1 ? 'libro' : 'libros'} en el móvil · ${fmtSize(total)}. '
                          'Se leen sin conexión.',
                style: Txt.bodySoft,
              ),
            ],
          ),
        ),
        for (final topic in topics) ...[
          const SizedBox(height: 22),
          Caption(topic),
          const SizedBox(height: 10),
          for (final b in catalog.where((b) => b.topic == topic)) ...[
            _BookTile(library: library, book: b, onOpen: openBook),
            const SizedBox(height: 10),
          ],
        ],
        if (own.isNotEmpty) ...[
          const SizedBox(height: 22),
          const Caption('Tus archivos'),
          const SizedBox(height: 10),
          for (final b in own) ...[
            _InstalledTile(library: library, book: b, onOpen: openBook),
            const SizedBox(height: 10),
          ],
        ],
        const SizedBox(height: 22),
        const Caption('Sin internet'),
        const SizedBox(height: 10),
        SurfaceCard(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => ShareBooksScreen(library: library)),
          ),
          child: Row(
            children: [
              Icon(Icons.swap_horiz_rounded, color: Tone.blue.fg),
              const SizedBox(width: 12),
              Expanded(
                child: Text('Pasar libros a otro móvil del grupo, por wifi y sin internet', style: Txt.body),
              ),
              Icon(Icons.chevron_right_rounded, color: Ui.inkSoft),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            'Libros del catálogo libre de Kiwix (library.kiwix.org) y un manual propio de Centinela. '
            'Un .zim también se puede pasar de un móvil a otro e importarlo aquí.',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
        ),
      ],
    );
  }

  Future<void> _import(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final path = await pick();
      if (path == null) return;
      final b = await library.import(path);
      messenger.showSnackBar(SnackBar(content: Text('Añadido: ${b.title}')));
    } on FormatException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('No se pudo importar: $e')));
    }
  }
}

/// Un libro del catálogo, con su estado: descargar, en curso, detenido, error o en el móvil.
class _BookTile extends StatelessWidget {
  const _BookTile({required this.library, required this.book, required this.onOpen});
  final BookLibrary library;
  final CatalogBook book;
  final OpenBook onOpen;

  @override
  Widget build(BuildContext context) {
    final (icon, tone) = topicLook(book.topic);
    final installed = library.installed(book.id);
    final d = library.download(book.id);
    return SurfaceCard(
      onTap: installed == null ? null : () => onOpen(context, installed),
      padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconSquare(icon: icon, color: tone.bg, iconColor: tone.fg, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Text(book.title, style: Txt.title)),
                    const SizedBox(width: 8),
                    Text(book.lang.toUpperCase(), style: Txt.caption.copyWith(color: Ui.inkSoft)),
                  ],
                ),
                const SizedBox(height: 4),
                Text(book.about, style: Txt.bodySoft),
                const SizedBox(height: 10),
                if (installed != null)
                  _InstalledActions(library: library, book: installed, onOpen: onOpen)
                else if (d != null && (d.running || d.received > 0 || d.error != null))
                  _Progress(library: library, book: book, d: d)
                else
                  OutlinedButton.icon(
                    onPressed: () => _start(context, library, book),
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: Text('Descargar · ${fmtSize(book.mb << 20)}'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Los libros grandes avisan antes: mejor con wifi y con sitio libre.
Future<void> _start(BuildContext context, BookLibrary library, CatalogBook book) async {
  if (book.mb >= 300) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(book.title),
        content: Text(
          'Ocupa unos ${fmtSize(book.mb << 20)}. Baja con wifi. Si se corta o '
          'cierras la app, sigue solo.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Ahora no')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Descargar')),
        ],
      ),
    );
    if (ok != true) return;
  }
  await library.fetch(book);
}

class _Progress extends StatelessWidget {
  const _Progress({required this.library, required this.book, required this.d});
  final BookLibrary library;
  final CatalogBook book;
  final BookDownload d;

  @override
  Widget build(BuildContext context) {
    final got = d.total == null ? fmtSize(d.received) : '${fmtSize(d.received)} de ${fmtSize(d.total!)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Sin total conocido, la barra solo se mueve mientras descarga: parada, no engaña.
        if (d.running || d.progress != null) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: d.checking ? null : d.progress,
              minHeight: 6,
              backgroundColor: Ui.track,
              color: d.error != null ? Tone.red.fg : Ui.accent,
            ),
          ),
          const SizedBox(height: 8),
        ],
        Text(
          d.checking
              ? 'Comprobando el libro…'
              : d.waiting != null
              ? '${d.waiting} Lleva $got.'
              : d.running
              ? 'Descargando: $got'
              : d.error ?? 'Detenida: $got',
          style: Txt.bodySoft.copyWith(color: d.error != null ? Tone.red.fg : null),
        ),
        const SizedBox(height: 6),
        if (d.running && !d.checking)
          Wrap(
            spacing: 8,
            children: [
              TextButton(onPressed: () => library.cancel(book.id), child: const Text('Detener')),
              if (d.job.wait == WaitFor.wifi)
                TextButton(onPressed: () => library.useMobileData(book.id), child: const Text('Usar datos móviles')),
            ],
          )
        else if (!d.running)
          Wrap(
            spacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () => library.fetch(book),
                icon: const Icon(Icons.download_rounded, size: 18),
                label: Text(d.received > 0 ? 'Reanudar' : 'Reintentar'),
              ),
              if (d.received > 0) TextButton(onPressed: () => library.discard(book.id), child: const Text('Borrar')),
            ],
          ),
      ],
    );
  }
}

/// Un libro importado (no está en el catálogo).
class _InstalledTile extends StatelessWidget {
  const _InstalledTile({required this.library, required this.book, required this.onOpen});
  final BookLibrary library;
  final InstalledBook book;
  final OpenBook onOpen;

  @override
  Widget build(BuildContext context) {
    final (icon, tone) = topicLook('');
    return SurfaceCard(
      onTap: () => onOpen(context, book),
      padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconSquare(icon: icon, color: tone.bg, iconColor: tone.fg, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(book.title, style: Txt.title),
                if (book.description case final d? when d.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(d, style: Txt.bodySoft),
                ],
                const SizedBox(height: 10),
                _InstalledActions(library: library, book: book, onOpen: onOpen),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InstalledActions extends StatelessWidget {
  const _InstalledActions({required this.library, required this.book, required this.onOpen});
  final BookLibrary library;
  final InstalledBook book;
  final OpenBook onOpen;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        FilledButton.icon(
          onPressed: () => onOpen(context, book),
          icon: const Icon(Icons.menu_book_rounded, size: 18),
          label: const Text('Abrir'),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text('En el móvil · ${fmtSize(book.bytes)}', style: Txt.bodySoft)),
        IconButton(
          tooltip: 'Borrar del móvil',
          onPressed: () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text('¿Borrar «${book.title}»?'),
                content: Text('Libera ${fmtSize(book.bytes)}. Para volver a tenerlo hará falta descargarlo.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
                  FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Borrar')),
                ],
              ),
            );
            if (ok ?? false) await library.remove(book);
          },
          icon: Icon(Icons.delete_outline_rounded, color: Ui.inkSoft),
        ),
      ],
    );
  }
}
