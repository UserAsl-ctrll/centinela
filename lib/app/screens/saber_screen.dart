import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/plants.dart';
import '../../core/remedies.dart';
import '../../core/safety.dart';
import '../library/library.dart';
import '../library/plant_photos.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'plant_photo.dart';
import 'plant_screen.dart';
import 'remedy_card.dart';
import 'safety_cards.dart';

/// Las plantas silvestres de España y de Bélgica: qué se come, qué es tóxico y con qué se
/// confunde, con lo que hay que hacer si alguien se intoxica.
class SaberScreen extends StatefulWidget {
  const SaberScreen({super.key, this.book, this.dial, this.library, this.safety});

  /// De los libros descargados salen las fotos de las plantas; sin ella, no hay fotos.
  final BookLibrary? library;

  /// Para tests y capturas; si no, se lee de assets/saber/plantas.json, venenosas.json y reconocer.json.
  final Future<PlantBook>? book;

  /// Para los tests; por defecto abre el marcador del teléfono.
  final void Function(String number)? dial;

  /// Para tests; si no, assets/saber/seguridad.json.
  final Future<Safety>? safety;

  static Future<void> open(BuildContext context, {BookLibrary? library}) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        backgroundColor: Ui.bg,
        appBar: AppBar(title: const Text('Plantas'), backgroundColor: Ui.bg),
        body: SaberScreen(library: library),
      ),
    ),
  );

  static PlantBook? _ready;
  static Future<PlantBook>? _loading;

  /// La base se lee una vez (≈2,7 MB de JSON, fuera del hilo de la interfaz); luego sale al instante.
  static Future<PlantBook> load() {
    if (_ready case final book?) return SynchronousFuture(book);
    return _loading ??= Future.wait([
      rootBundle.loadString('assets/saber/plantas.json'),
      rootBundle.loadString('assets/saber/venenosas.json'),
      rootBundle.loadString('assets/saber/reconocer.json'),
      rootBundle
          .load('assets/saber/belgica.json.gz')
          .then((b) => utf8.decode(gzip.decode(b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes)))),
    ]).then((s) => compute(_parseAll, s)).then((book) => _ready = book);
  }

  static PlantBook _parseAll(List<String> s) => 
      PlantBook.fromAssets(plants: s[0], poisons: s[1], keys: s[2], belgium: s[3]);

  /// Para tests y capturas: la base ya leída, sin pasar por el isolate.
  static void preload(PlantBook book) => _ready = book;

  /// Centro Antivenenos de Bélgica, 24 h y gratis.
  static const toxicology = '070245245';

  @override
  State<SaberScreen> createState() => _SaberScreenState();
}

class _SaberScreenState extends State<SaberScreen> {
  late final Future<PlantBook> _book = widget.book ?? SaberScreen.load();
  late final PlantPhotos? _photos = switch (widget.library) {
    final library? => PlantPhotos.of(library),
    null => null,
  };
  final _query = TextEditingController();
  var _filter = PlantFilter.all;
  late final Future<Safety> _safetyFuture = widget.safety ?? SafetyAsset.load();
  Safety? _safety;
  late final Future<Remedies> _remediesFuture = RemedyAsset.load();
  Remedies? _remedies;

  @override
  void initState() {
    super.initState();
    _safetyFuture.then((s) {
      if (mounted) setState(() => _safety = s);
    }, onError: (_) {});
    _remediesFuture.then((r) {
      if (mounted) setState(() => _remedies = r);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _dial(String n) => (widget.dial ?? (n) => launchUrl(Uri(scheme: 'tel', path: n)))(n);

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: FutureBuilder<PlantBook>(
        future: _book,
        builder: (context, snap) {
          final book = snap.data;
          final found = book?.search(_query.text, filter: _filter) ?? const <Plant>[];
          return CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                sliver: SliverList.list(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(child: Text('Plantas y setas', style: Txt.headline.copyWith(fontSize: 26))),
                          if (book != null) Text('${book.plants.length} plantas', style: Txt.bodySoft),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    _PoisonCard(dial: _dial),
                    const SizedBox(height: Ui.gap),
                    _SearchField(controller: _query, onChanged: () => setState(() {})),
                    const SizedBox(height: Ui.gap),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: PillToggle<PlantFilter>(
                        options: [
                          for (final f in PlantFilter.values)
                            (f, book == null ? f.label : '${f.label} ${book.count(f)}'),
                        ],
                        value: _filter,
                        onChanged: (f) => setState(() => _filter = f),
                      ),
                    ),
                    const SizedBox(height: Ui.gap),
                    if (snap.hasError)
                      Text('No se pudo leer la base de plantas: ${snap.error}', style: Txt.bodySoft)
                    else if (book == null)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (found.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text('Nada con "${_query.text}".', style: Txt.bodySoft, textAlign: TextAlign.center),
                      ),
                  ],
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                sliver: SliverList.separated(
                  itemCount: found.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, i) => _PlantTile(
                    plant: found[i],
                    photos: _photos,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => PlantScreen(
                          plant: found[i],
                          dial: _dial,
                          photos: _photos,
                          safety: _safety,
                          remedies: _remedies,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                sliver: SliverToBoxAdapter(child: Text(book?.source ?? '', style: Txt.bodySoft.copyWith(fontSize: 12))),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Qué hacer si alguien se intoxica: lo primero que se ve.
class _PoisonCard extends StatelessWidget {
  const _PoisonCard({required this.dial});
  final void Function(String) dial;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CardHeader(
            tag: TagPill(icon: Icons.emergency_outlined, label: 'Si alguien se intoxica', tone: Tone.red),
            trailing: '24 h',
          ),
          const SizedBox(height: 12),
          Text(
            'Llama al 112 si le cuesta respirar, se desmaya o convulsiona. Para consultar, el Centro '
            'Antivenenos belga, gratis. No provoques el vómito y guarda un trozo de la planta.',
            style: Txt.body,
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () => dial('112'),
                style: FilledButton.styleFrom(backgroundColor: Tone.red.fg, foregroundColor: Colors.white),
                icon: const Icon(Icons.call_rounded, size: 18),
                label: const Text('112'),
              ),
              OutlinedButton.icon(
                onPressed: () => dial(SaberScreen.toxicology),
                icon: const Icon(Icons.call_outlined, size: 18),
                label: const Text('Antivenenos 070 245 245'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text('No comas nada que no hayas identificado con seguridad, y ninguna seta silvestre.', style: Txt.bodySoft),
        ],
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.onChanged});
  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
      decoration: BoxDecoration(color: Ui.card, borderRadius: BorderRadius.circular(99), boxShadow: Ui.shadow),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 20, color: Ui.inkSoft),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: (_) => onChanged(),
              style: Txt.body,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Nombre, uso o parte: "ortiga", "ensalada"…',
                hintStyle: Txt.body.copyWith(color: Ui.inkFaint),
                border: InputBorder.none,
                isDense: true,
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            IconButton(
              tooltip: 'Borrar',
              onPressed: () {
                controller.clear();
                onChanged();
              },
              icon: Icon(Icons.close_rounded, size: 18, color: Ui.inkSoft),
            ),
        ],
      ),
    );
  }
}

/// Icono y tono de una planta según lo que dice su ficha: primero el peligro.
(IconData, Tone) plantLook(Plant p) => switch (p) {
  Plant(danger: 2) => (Icons.dangerous_outlined, Tone.red),
  Plant(toxic: true) => (Icons.warning_amber_rounded, Tone.amber),
  Plant(edible: true) => (Icons.restaurant_rounded, Tone.green),
  Plant(medicinal: true) => (Icons.healing_outlined, Tone.blue),
  _ => (Icons.eco_outlined, Tone.neutral),
};

class _PlantTile extends StatelessWidget {
  const _PlantTile({required this.plant, required this.onTap, this.photos});
  final Plant plant;
  final PlantPhotos? photos;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (icon, tone) = plantLook(plant);
    return SurfaceCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PlantThumb(
            photos: photos,
            plant: plant,
            size: 52,
            fallback: IconSquare(icon: icon, color: tone.bg, iconColor: tone.fg, size: 40),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_capital(plant.name), style: Txt.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(
                  plant.shortScientific,
                  style: Txt.bodySoft.copyWith(fontStyle: FontStyle.italic),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 8),
                PlantBadges(plant: plant),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Lo que la ficha dice de ella, en pocas palabras.
class PlantBadges extends StatelessWidget {
  const PlantBadges({super.key, required this.plant});
  final Plant plant;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 12,
      runSpacing: 6,
      children: [
        if (plant.danger == 2)
          const TagPill(icon: Icons.dangerous_outlined, label: 'Muy tóxica', tone: Tone.red)
        else if (plant.toxic)
          const TagPill(icon: Icons.warning_amber_rounded, label: 'Tóxica', tone: Tone.amber),
        if (plant.edible) const TagPill(icon: Icons.restaurant_rounded, label: 'Se come', tone: Tone.green),
        if (plant.medicinal) const TagPill(icon: Icons.healing_outlined, label: 'Medicinal', tone: Tone.blue),
        if (plant.group != 'planta') TagPill(icon: Icons.eco_outlined, label: plant.group, tone: Tone.neutral),
      ],
    );
  }
}

String _capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
