import 'package:material_ui/material_ui.dart';

import '../../core/plants.dart';
import '../library/library.dart';
import '../library/plant_photos.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'library_screen.dart';

/// La foto de una especie, pedida una vez y rehecha si el libro de fotos cambia
/// (se descarga o se borra).
class _PhotoLoader extends StatefulWidget {
  const _PhotoLoader({required this.photos, required this.plant, required this.builder});
  final PlantPhotos photos;
  final Plant plant;
  final Widget Function(BuildContext context, PlantPhoto? photo) builder;

  @override
  State<_PhotoLoader> createState() => _PhotoLoaderState();
}

class _PhotoLoaderState extends State<_PhotoLoader> {
  late Future<PlantPhoto?> _photo;
  late bool _installed;

  @override
  void initState() {
    super.initState();
    _load();
    widget.photos.library.addListener(_onLibrary);
  }

  void _load() {
    _installed = widget.photos.installed;
    _photo = widget.photos.photo(widget.plant.photoKey);
  }

  void _onLibrary() {
    if (widget.photos.installed != _installed) setState(_load);
  }

  @override
  void didUpdateWidget(_PhotoLoader old) {
    super.didUpdateWidget(old);
    if (old.plant.photoKey != widget.plant.photoKey) _load();
    if (old.photos.library != widget.photos.library) {
      old.photos.library.removeListener(_onLibrary);
      widget.photos.library.addListener(_onLibrary);
    }
  }

  @override
  void dispose() {
    widget.photos.library.removeListener(_onLibrary);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<PlantPhoto?>(future: _photo, builder: (context, snap) => widget.builder(context, snap.data));
}

/// Miniatura para la lista; sin foto, [fallback] (el icono de siempre).
class PlantThumb extends StatelessWidget {
  const PlantThumb({super.key, required this.photos, required this.plant, required this.fallback, this.size = 44});
  final PlantPhotos? photos;
  final Plant plant;
  final Widget fallback;
  final double size;

  @override
  Widget build(BuildContext context) {
    final photos = this.photos;
    if (photos == null) return fallback;
    return _PhotoLoader(
      photos: photos,
      plant: plant,
      builder: (context, photo) => photo == null
          ? fallback
          : ClipRRect(
              borderRadius: BorderRadius.circular(Ui.rInner),
              child: Image.memory(
                photo.bytes,
                width: size,
                height: size,
                fit: BoxFit.cover,
                cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
                gaplessPlayback: true,
                excludeFromSemantics: true,
              ),
            ),
    );
  }
}

/// Foto grande de la ficha, con su autor y licencia. Si no hay libro de fotos, ofrece
/// descargarlo (una vez, y luego funciona sin conexión).
class PlantPhotoCard extends StatelessWidget {
  const PlantPhotoCard({super.key, required this.photos, required this.plant, this.catalog});
  final PlantPhotos photos;
  final Plant plant;

  /// Para tests; si no, assets/saber/biblioteca.json.
  final Future<List<CatalogBook>>? catalog;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: photos.library,
      builder: (context, _) {
        if (!photos.installed) return _DownloadPhotos(library: photos.library, catalog: catalog);
        return _PhotoLoader(
          photos: photos,
          plant: plant,
          builder: (context, photo) {
            if (photo == null) return const SizedBox.shrink();
            final main = Padding(
              padding: const EdgeInsets.only(bottom: Ui.gap),
              child: Semantics(
                image: true,
                label: 'Foto de ${plant.name}',
                child: GestureDetector(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => _PhotoViewer(photo: photo, title: plant.name),
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(Ui.rCard),
                    child: Stack(
                      children: [
                        AspectRatio(
                          aspectRatio: 4 / 3,
                          child: Image.memory(photo.bytes, fit: BoxFit.cover, gaplessPlayback: true),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            color: const Color(0x99000000),
                            padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
                            child: Text(
                              'Foto: ${photo.credit}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Txt.bodySoft.copyWith(fontSize: 11, color: Colors.white),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [main, _PartPhotos(photos: photos, plant: plant)],
            );
          },
        );
      },
    );
  }
}

/// Fila de fotos de partes (flores, fruto, hojas…) debajo de la foto grande; al tocar una se amplía.
class _PartPhotos extends StatefulWidget {
  const _PartPhotos({required this.photos, required this.plant});
  final PlantPhotos photos;
  final Plant plant;

  @override
  State<_PartPhotos> createState() => _PartPhotosState();
}

class _PartPhotosState extends State<_PartPhotos> {
  late Future<List<PlantPhoto>> _parts = widget.photos.parts(widget.plant.photoKey);

  @override
  void didUpdateWidget(_PartPhotos old) {
    super.didUpdateWidget(old);
    if (old.plant.photoKey != widget.plant.photoKey) _parts = widget.photos.parts(widget.plant.photoKey);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<PlantPhoto>>(
      future: _parts,
      builder: (context, snap) {
        final parts = snap.data ?? const <PlantPhoto>[];
        if (parts.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: Ui.gap),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, part) in parts.indexed) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(child: _PartTile(photo: part, plant: widget.plant)),
              ],
              // Con una o dos, que no se estiren a todo el ancho.
              for (var i = parts.length; i < 3; i++) ...[const SizedBox(width: 10), const Expanded(child: SizedBox())],
            ],
          ),
        );
      },
    );
  }
}

class _PartTile extends StatelessWidget {
  const _PartTile({required this.photo, required this.plant});
  final PlantPhoto photo;
  final Plant plant;

  @override
  Widget build(BuildContext context) {
    final part = photo.part ?? '';
    return Semantics(
      image: true,
      button: true,
      label: 'Foto de ${plant.name}: $part',
      child: GestureDetector(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => _PhotoViewer(photo: photo, title: '${plant.name} · $part'),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(Ui.rInner),
              child: AspectRatio(
                aspectRatio: 1,
                child: Image.memory(
                  photo.bytes,
                  fit: BoxFit.cover,
                  cacheWidth: (160 * MediaQuery.devicePixelRatioOf(context)).round(),
                  gaplessPlayback: true,
                  excludeFromSemantics: true,
                ),
              ),
            ),
            const SizedBox(height: 4),
            ExcludeSemantics(
              child: Text(part.toUpperCase(), style: Txt.mono.copyWith(fontSize: 11, color: Ui.sheetIndex)),
            ),
          ],
        ),
      ),
    );
  }
}

class _DownloadPhotos extends StatelessWidget {
  const _DownloadPhotos({required this.library, this.catalog});
  final BookLibrary library;
  final Future<List<CatalogBook>>? catalog;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<CatalogBook>>(
      future: catalog ?? loadBookCatalog(),
      builder: (context, snap) {
        final book = snap.data?.where((b) => b.id == PlantPhotos.bookId).firstOrNull;
        if (book == null) return const SizedBox.shrink();
        final d = library.download(book.id);
        final running = d?.running ?? false;
        return Padding(
          padding: const EdgeInsets.only(bottom: Ui.gap),
          child: SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const TagPill(icon: Icons.photo_library_outlined, label: 'Fotos', tone: Tone.green),
                const SizedBox(height: 10),
                Text(
                  'Descarga una vez las fotos de todas las especies (${book.mb} MB) y se verán sin conexión, '
                  'aquí y en la lista.',
                  style: Txt.body,
                ),
                if (d?.error case final error?) ...[
                  const SizedBox(height: 8),
                  Text(error, style: Txt.bodySoft.copyWith(color: Tone.red.fg)),
                ],
                const SizedBox(height: 12),
                if (running)
                  LinearProgressIndicator(value: d!.progress, color: Tone.green.fg, backgroundColor: Tone.green.bg)
                else
                  FilledButton.icon(
                    onPressed: () => library.fetch(book),
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: Text(d == null ? 'Descargar fotos' : 'Seguir descarga'),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Foto a pantalla completa, con zoom, y su crédito.
class _PhotoViewer extends StatelessWidget {
  const _PhotoViewer({required this.photo, required this.title});
  final PlantPhoto photo;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(title[0].toUpperCase() + title.substring(1)),
      ),
      body: Column(
        children: [
          Expanded(
            child: InteractiveViewer(
              maxScale: 4,
              child: Center(child: Image.memory(photo.bytes, fit: BoxFit.contain)),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: SelectableText(
                ['Foto: ${photo.credit}', 'Wikimedia Commons', ?photo.url].join(' · '),
                style: Txt.bodySoft.copyWith(fontSize: 12, color: Colors.white70),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
