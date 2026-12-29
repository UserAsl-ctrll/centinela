import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/atlas.dart';
import '../../core/events.dart';
import '../../core/geo.dart';
import '../../core/imagery.dart';
import '../screens/guide_screen.dart' show CoordsBlock, WaypointLook, fmtDistance;
import '../screens/video_screens.dart' show videoSize;
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'map_packs.dart';
import 'map_tiles.dart';
import 'street_tile.dart';

/// En qué orden se ofrecen: primero lo que más se marca.
const markKinds = [
  WaypointKind.home,
  WaypointKind.friend,
  WaypointKind.meeting,
  WaypointKind.food,
  WaypointKind.water,
  WaypointKind.shelter,
  WaypointKind.health,
  WaypointKind.emergency,
  WaypointKind.supplies,
  WaypointKind.vehicle,
  WaypointKind.danger,
  WaypointKind.camp,
  WaypointKind.other,
];

String whereFrom(GeoPoint? me, GeoPoint p) => me == null
    ? ''
    : 'A ${fmtDistance(Geo.distanceM(me, p))} al ${Geo.compass(Geo.bearingDeg(me, p))}, '
          '${Geo.walkMinutes(Geo.distanceM(me, p))} min andando';

/// Lo que se escribe al guardar un sitio o una zona.
typedef MarkForm = ({WaypointKind kind, String name, String note});

/// Qué es, cómo se llama y qué hay que recordar.
class MarkSheet extends StatefulWidget {
  const MarkSheet({super.key, required this.title, this.kind = WaypointKind.home, this.name = '', this.note = '', this.area = false});
  final String title;
  final WaypointKind kind;
  final String name;
  final String note;

  /// Una zona: no hay «Vehículo» ni «Campamento».
  final bool area;

  static Future<MarkForm?> open(
    BuildContext context, {
    required String title,
    WaypointKind kind = WaypointKind.home,
    String name = '',
    String note = '',
    bool area = false,
  }) => showModalBottomSheet<MarkForm>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => MarkSheet(title: title, kind: kind, name: name, note: note, area: area),
  );

  @override
  State<MarkSheet> createState() => _MarkSheetState();
}

class _MarkSheetState extends State<MarkSheet> {
  late var _kind = widget.kind;
  late final _name = TextEditingController(text: widget.name);
  late final _note = TextEditingController(text: widget.note);

  static const _hints = {
    WaypointKind.friend: 'Casa de Ana',
    WaypointKind.meeting: 'La plaza, junto a la fuente',
    WaypointKind.food: 'Huerto, supermercado…',
    WaypointKind.water: 'Fuente, río, pozo…',
    WaypointKind.supplies: 'Garaje, trastero…',
    WaypointKind.danger: 'Qué hay que evitar',
  };

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  static InputDecoration _field(String hint) => InputDecoration(
    hintText: hint,
    filled: true,
    fillColor: Ui.track,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(Ui.rInner), borderSide: BorderSide.none),
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.title, style: Txt.title),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final k in markKinds)
                if (!widget.area || (k != WaypointKind.vehicle && k != WaypointKind.camp))
                  ChoiceChip(
                    avatar: Icon(WaypointLook.of(k).$1, size: 17, color: _kind == k ? null : WaypointLook.of(k).$2),
                    label: Text(WaypointLook.of(k).$4),
                    selected: _kind == k,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _kind = k),
                  ),
            ],
          ),
          if (widget.area && _kind == WaypointKind.danger) ...[
            const SizedBox(height: 10),
            Text('Si entras en una zona de peligro con el GPS encendido, te avisa.', style: Txt.bodySoft),
          ],
          const SizedBox(height: 14),
          TextField(
            key: const Key('marca-nombre'),
            controller: _name,
            maxLength: 32,
            style: Txt.body,
            textCapitalization: TextCapitalization.sentences,
            decoration: _field(_hints[_kind] ?? 'Nombre').copyWith(counterText: ''),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('marca-nota'),
            controller: _note,
            minLines: 2,
            maxLines: 5,
            maxLength: 500,
            style: Txt.body,
            textCapitalization: TextCapitalization.sentences,
            decoration: _field('Nota: teléfono, llaves, qué hay…').copyWith(counterText: ''),
          ),
          const SizedBox(height: 14),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: () => Navigator.pop(context, (
              kind: _kind,
              name: _name.text.trim().isEmpty ? WaypointLook.of(_kind).$4 : _name.text.trim(),
              note: _note.text.trim(),
            )),
            child: const Text('Guardar'),
          ),
        ],
      ),
    ),
  );
}

/// Lo que se ha tocado: qué es, a cuánto está y qué se puede hacer.
class MapInfoCard extends StatelessWidget {
  const MapInfoCard({
    super.key,
    required this.kind,
    required this.name,
    required this.detail,
    required this.note,
    required this.onClose,
    required this.actions,
    this.point,
  });
  final WaypointKind kind;
  final String name;
  final String detail;
  final String note;
  final VoidCallback onClose;
  final List<({IconData icon, String label, VoidCallback onTap})> actions;

  /// Para enseñar las coordenadas al desplegar.
  final GeoPoint? point;

  @override
  Widget build(BuildContext context) {
    final (icon, bg, fg, _) = WaypointLook.of(kind);
    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconSquare(icon: icon, color: bg, iconColor: fg, size: 38),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: Txt.title.copyWith(fontSize: 17), maxLines: 2, overflow: TextOverflow.ellipsis),
                    if (detail.isNotEmpty) Text(detail, style: Txt.bodySoft),
                  ],
                ),
              ),
              IconButton(tooltip: 'Cerrar', onPressed: onClose, icon: const Icon(Icons.close_rounded, size: 20)),
            ],
          ),
          if (note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 8, 8, 0),
              child: Text(note, style: Txt.body, maxLines: 6, overflow: TextOverflow.ellipsis),
            ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final (i, a) in actions.indexed)
                i == 0
                    ? FilledButton.icon(onPressed: a.onTap, icon: Icon(a.icon, size: 18), label: Text(a.label))
                    : ActionChip(avatar: Icon(a.icon, size: 16), label: Text(a.label), onPressed: a.onTap),
              if (point case final p?)
                ActionChip(
                  avatar: const Icon(Icons.pin_drop_outlined, size: 16),
                  label: const Text('Coordenadas'),
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    builder: (_) => Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 28), child: CoordsBlock(point: p)),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Qué se ve en el mapa.
class MapLook {
  const MapLook({this.photo = true, this.streets = true, this.places = const {WaypointKind.water, WaypointKind.health, WaypointKind.emergency}});
  final bool photo;
  final bool streets;
  final Set<WaypointKind> places;

  /// Los sitios que trae OpenStreetMap y pueden hacer falta.
  static const offered = {
    WaypointKind.water: 'Agua potable',
    WaypointKind.food: 'Comida',
    WaypointKind.health: 'Hospital y farmacia',
    WaypointKind.emergency: 'Policía y bomberos',
    WaypointKind.vehicle: 'Gasolina',
    WaypointKind.shelter: 'Refugio y camping',
    WaypointKind.supplies: 'Ferretería',
  };

  MapLook copyWith({bool? photo, bool? streets, Set<WaypointKind>? places}) =>
      MapLook(photo: photo ?? this.photo, streets: streets ?? this.streets, places: places ?? this.places);

  String encode() => [if (photo) 'foto', if (streets) 'calles', for (final k in places) k.name].join(',');

  static MapLook decode(String? s) {
    if (s == null) return const MapLook();
    final parts = s.split(',').toSet();
    return MapLook(
      photo: parts.contains('foto'),
      streets: parts.contains('calles'),
      places: {
        for (final k in offered.keys)
          if (parts.contains(k.name)) k,
      },
    );
  }
}

class MapLookSheet extends StatefulWidget {
  const MapLookSheet({super.key, required this.look, required this.onChanged});
  final MapLook look;
  final ValueChanged<MapLook> onChanged;

  @override
  State<MapLookSheet> createState() => _MapLookSheetState();
}

class _MapLookSheetState extends State<MapLookSheet> {
  late var _look = widget.look;

  void _set(MapLook l) {
    setState(() => _look = l);
    widget.onChanged(l);
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Qué se ve', style: Txt.title),
        const SizedBox(height: 6),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('Foto aérea', style: Txt.label.copyWith(fontSize: 15)),
          value: _look.photo,
          onChanged: (v) => _set(_look.copyWith(photo: v, streets: v ? null : true)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('Calles, nombres y sitios', style: Txt.label.copyWith(fontSize: 15)),
          value: _look.streets,
          onChanged: (v) => _set(_look.copyWith(streets: v, photo: v ? null : true)),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final MapEntry(key: k, value: label) in MapLook.offered.entries)
              FilterChip(
                avatar: Icon(WaypointLook.of(k).$1, size: 16, color: WaypointLook.of(k).$2),
                label: Text(label),
                showCheckmark: false,
                selected: _look.streets && _look.places.contains(k),
                onSelected: !_look.streets
                    ? null
                    : (on) => _set(_look.copyWith(places: on ? {..._look.places, k} : ({..._look.places}..remove(k)))),
              ),
          ],
        ),
      ],
    ),
  );
}

/// Lo que hace falta y está más cerca, de lo guardado en el móvil.
Future<List<NearPlace>> nearestPlaces(StreetTiles tiles, GeoPoint from, {double withinM = 8000}) async {
  final (x, y) = WebMercator.tile(from.lat, from.lon, Streets.zoom);
  final n = 1 << Streets.zoom;
  final found = <NearPlace>[];
  // Nueve teselas (unos 4,5 km de lado en Bélgica) bastan casi siempre; en el campo, 25.
  for (final reach in const [1, 2]) {
    found.clear();
    final got = await Future.wait([
      for (var dy = -reach; dy <= reach; dy++)
        for (var dx = -reach; dx <= reach; dx++)
          if (x + dx >= 0 && x + dx < n && y + dy >= 0 && y + dy < n) tiles.load(Streets.zoom, x + dx, y + dy),
    ]);
    for (final t in got) {
      found.addAll(t?.places ?? const []);
    }
    if (found.length > 30) break;
  }
  final far = {for (final p in found) p: Geo.distanceM(from, p.point)};
  found
    ..removeWhere((p) => far[p]! > withinM)
    ..sort((a, b) => far[a]!.compareTo(far[b]!));
  return found;
}

/// «Mis sitios» y «Lo más cerca».
class PlacesSheet extends StatefulWidget {
  const PlacesSheet({
    super.key,
    required this.points,
    required this.zones,
    required this.from,
    required this.me,
    required this.streets,
    required this.onOpen,
    required this.onShare,
    required this.onImport,
  });
  final List<Waypoint> points;
  final List<MapZone> zones;

  /// Desde dónde se mide: donde estás o, sin GPS, el centro del mapa.
  final GeoPoint from;
  final GeoPoint? me;
  final StreetTiles streets;
  final void Function(Object what) onOpen;
  final VoidCallback onShare;
  final VoidCallback onImport;

  @override
  State<PlacesSheet> createState() => _PlacesSheetState();
}

class _PlacesSheetState extends State<PlacesSheet> {
  late bool _near = widget.points.isEmpty && widget.zones.isEmpty;
  WaypointKind? _only;
  late final _found = nearestPlaces(widget.streets, widget.from);

  Widget _row(WaypointKind k, String name, String detail, Object what) {
    final (icon, bg, fg, _) = WaypointLook.of(k);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: IconSquare(icon: icon, color: bg, iconColor: fg, size: 36),
      title: Text(name, style: Txt.label.copyWith(fontSize: 15), maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(detail, style: Txt.bodySoft),
      onTap: () {
        Navigator.pop(context);
        widget.onOpen(what);
      },
    );
  }

  String _far(GeoPoint p) => fmtDistance(Geo.distanceM(widget.from, p));

  List<Widget> _mine() {
    final all = <(WaypointKind, String, String, GeoPoint, Object)>[
      for (final w in widget.points) (w.kind, w.name, WaypointLook.of(w.kind).$4, w.point, w),
      for (final z in widget.zones)
        (z.kind, z.name, 'Zona de ${Areas.text(Areas.m2(z.ring))}', Areas.center(z.ring), z),
    ]..sort((a, b) => Geo.distanceM(widget.from, a.$4).compareTo(Geo.distanceM(widget.from, b.$4)));
    return [
      if (all.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text('Aún no has marcado nada. Deja el dedo pulsado en el mapa para marcar un sitio.', style: Txt.body),
        ),
      for (final (k, name, what, p, o) in all) _row(k, name, name == what ? 'A ${_far(p)}' : '$what, a ${_far(p)}', o),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          if (all.isNotEmpty)
            ActionChip(
              avatar: const Icon(Icons.ios_share_rounded, size: 16),
              label: const Text('Enviar mis marcas'),
              onPressed: () {
                Navigator.pop(context);
                widget.onShare();
              },
            ),
          ActionChip(
            avatar: const Icon(Icons.file_open_outlined, size: 16),
            label: const Text('Traer marcas de un archivo'),
            onPressed: () {
              Navigator.pop(context);
              widget.onImport();
            },
          ),
        ],
      ),
    ];
  }

  Widget _nearList() => FutureBuilder<List<NearPlace>>(
    future: _found,
    builder: (context, snap) {
      final all = snap.data;
      if (all == null) {
        return const Padding(padding: EdgeInsets.all(28), child: Center(child: CircularProgressIndicator()));
      }
      final list = [
        for (final p in all)
          if (_only == null || p.kind == _only) p,
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final MapEntry(key: k, value: label) in MapLook.offered.entries)
                if (all.any((p) => p.kind == k))
                  ChoiceChip(
                    avatar: Icon(WaypointLook.of(k).$1, size: 16, color: _only == k ? null : WaypointLook.of(k).$2),
                    label: Text(label),
                    selected: _only == k,
                    showCheckmark: false,
                    onSelected: (on) => setState(() => _only = on ? k : null),
                  ),
            ],
          ),
          const SizedBox(height: 6),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'No hay nada guardado de esta zona. Con internet, abre el mapa aquí o descárgalo.',
                style: Txt.body,
              ),
            ),
          for (final p in list.take(60)) _row(p.kind, p.name, '${p.name == p.what ? '' : '${p.what}, '}a ${_far(p.point)}', p),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Datos de OpenStreetMap. Puede faltar algún sitio o haber cerrado.', style: Txt.bodySoft),
          ),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: .62,
    maxChildSize: .92,
    builder: (context, scroll) => ListView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: PillToggle<bool>(
            options: const [(false, 'Mis marcas'), (true, 'Lo más cerca')],
            value: _near,
            onChanged: (v) => setState(() => _near = v),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 10, 0, 8),
          child: Text(widget.me == null ? 'Distancias desde el centro del mapa.' : 'Distancias desde donde estás.', style: Txt.bodySoft),
        ),
        if (_near) _nearList() else ..._mine(),
      ],
    ),
  );
}

/// Las zonas guardadas en el móvil.
class PacksSheet extends StatelessWidget {
  const PacksSheet({super.key, required this.packs, required this.onSee, required this.onResume, required this.onNew});
  final MapPacks packs;
  final ValueChanged<MapPack> onSee;
  final ValueChanged<MapPack> onResume;
  final VoidCallback onNew;

  Future<void> _remove(BuildContext context, MapPack p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('¿Borrar el mapa «${p.name}»?'),
        content: Text('Libera ${videoSize(p.bytes)}. Tus marcas no se borran.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Borrar')),
        ],
      ),
    );
    if (ok ?? false) unawaited(packs.remove(p.id));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: packs,
    builder: (context, _) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Mapas en el móvil', style: Txt.title),
          const SizedBox(height: 4),
          Text(
            packs.packs.isEmpty
                ? 'Ninguno todavía. Descarga tu zona y la verás aunque no haya internet.'
                : 'Se ven sin internet. Ocupan ${videoSize(packs.bytes)}.',
            style: Txt.body,
          ),
          for (final p in packs.packs)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(p.name, style: Txt.label.copyWith(fontSize: 15)),
              subtitle: Text(
                [
                  '${(p.box.widthM / 1000).round()} km de lado',
                  videoSize(p.bytes),
                  if (!p.complete) packs.job?.packId == p.id ? 'bajando' : 'a medias, ${(100 * p.done / p.total).floor()} %',
                ].join(' · '),
                style: Txt.bodySoft,
              ),
              onTap: () {
                Navigator.pop(context);
                onSee(p);
              },
              trailing: packs.job?.packId == p.id
                  ? null
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!p.complete && packs.job == null)
                          TextButton(
                            onPressed: () {
                              Navigator.pop(context);
                              onResume(p);
                            },
                            child: const Text('Seguir'),
                          ),
                        IconButton(
                          tooltip: 'Borrar ${p.name}',
                          onPressed: () => _remove(context, p),
                          icon: Icon(Icons.delete_outline_rounded, size: 20, color: Ui.inkSoft),
                        ),
                      ],
                    ),
            ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: packs.job != null
                ? null
                : () {
                    Navigator.pop(context);
                    onNew();
                  },
            icon: const Icon(Icons.download_rounded, size: 19),
            label: const Text('Descargar una zona'),
          ),
        ],
      ),
    ),
  );
}
