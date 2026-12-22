import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/blackboard.dart';
import '../../core/channels.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../../core/translate.dart';
import '../../modules/channels/catalog.dart';
import '../map/map_view.dart';
import '../map/offline_areas.dart';
import '../map/osm_tiles.dart';
import '../map/tile_cache.dart';
import '../map/world_map.dart';
import '../translate/languages_screen.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'map_guide.dart' show CoordsBlock;
import 'satellite_sheet.dart';
import 'tg_account_sheet.dart';
import 'world_screen.dart' show fmtAgo;

/// Centro de inteligencia: lo que cuentan ahora los canales OSINT de todas las
/// partes, en el mapa y en un flujo con foto, lado y hora. Arriba, los sitios
/// de los que de pronto se habla mucho.
class IntelScreen extends StatefulWidget {
  const IntelScreen({
    super.key,
    required this.board,
    required this.bus,
    this.now = DateTime.now,
    this.tiles,
    this.areas,
    this.photo,
  });
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;
  final TileCache? tiles;
  final OfflineAreas? areas;

  /// Para las capturas: la foto de un mensaje sin red.
  final ImageProvider Function(String url)? photo;

  @override
  State<IntelScreen> createState() => _IntelScreenState();
}

enum _Filter { all, ukraine, middleEast, world, mine, placed }

class _IntelScreenState extends State<IntelScreen> {
  final _cam = MapController();
  final _map = WorldMapAsset.load();
  late final OsmTiles _osm = OsmTiles(areas: widget.areas ?? OfflineAreas.shared, cache: widget.tiles);
  final _sheet = DraggableScrollableController();
  _Filter _filter = _Filter.all;
  Hotspot? _focus;
  bool _placed = false;

  @override
  void initState() {
    super.initState();
    OsmTiles.resolve(widget.tiles ?? TileCache.shared);
  }

  @override
  void dispose() {
    _osm.dispose();
    _cam.dispose();
    _sheet.dispose();
    super.dispose();
  }

  /// La primera vez, el mapa encuadra lo que se está contando.
  void _frame(ChannelFeed f, Size size) {
    if (_placed) return;
    final pts = [for (final p in f.posts) ?p.point];
    if (pts.isEmpty) return;
    _placed = true;
    final hot = f.hotspots.isNotEmpty ? f.hotspots.first.point : null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Ucrania y Oriente Medio a la vista; si hay un foco, centrado en él.
      _show(hot ?? const GeoPoint(44, 36), zoom: hot == null ? 3.6 : 5.6, at: 0.27);
    });
  }

  bool _keep(ChannelPost p, ChannelFeed f) {
    if (_focus case final h?) {
      final pt = p.point;
      if (pt == null || (pt.lat - h.point.lat).abs() > 0.01 || (pt.lon - h.point.lon).abs() > 0.01) return false;
    }
    final area = f.channel(p.channel)?.area;
    return switch (_filter) {
      _Filter.all => true,
      _Filter.ukraine => area == ChannelArea.ukraine,
      _Filter.middleEast => area == ChannelArea.middleEast,
      _Filter.world => area == ChannelArea.world && !p.private,
      _Filter.mine => p.private,
      _Filter.placed => p.point != null,
    };
  }

  Size _size = const Size(390, 844);

  /// Centra [p] a la altura [at] de la pantalla (0 arriba), sobre el panel.
  void _show(GeoPoint p, {required double zoom, double at = 0.33}) {
    final px = (0.5 - at) * _size.height;
    final degPerPx = 360 / (256 * math.pow(2, zoom)) * math.cos(p.lat * math.pi / 180);
    _cam.moveTo(GeoPoint(p.lat - px * degPerPx, p.lon), zoom: zoom);
  }

  void _goTo(GeoPoint p, {double zoom = 8}) {
    _show(p, zoom: zoom);
    if (_sheet.isAttached) _sheet.animateTo(0.34, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final feed = widget.board.latest<ChannelFeed>();
    final now = widget.now();
    return FutureBuilder<WorldMap>(
      future: _map,
      builder: (context, snap) {
        final map = snap.data;
        return LayoutBuilder(
          builder: (context, box) {
            _size = box.biggest;
            if (feed != null) _frame(feed, box.biggest);
            final posts = feed == null ? const <ChannelPost>[] : feed.posts.where((p) => _keep(p, feed)).toList();
            return Stack(
              children: [
                if (map != null)
                  Positioned.fill(
                    child: WorldMapView(map: map, controller: _cam, osm: _osm),
                  ),
                if (map != null && feed != null)
                  Positioned.fill(
                    child: ListenableBuilder(
                      listenable: _cam,
                      builder: (context, _) => Stack(
                        clipBehavior: Clip.none,
                        children: [
                          for (final h in feed.hotspots.take(6))
                            _HotRing(at: _cam.geoToScreen(h.point, box.biggest), strength: h.ratio),
                          for (final g in _groups(posts, now))
                            _PostDot(
                              group: g,
                              now: now,
                              at: _cam.geoToScreen(g.point, box.biggest),
                              onTap: () => _postSheet(g.posts.first, feed),
                            ),
                        ],
                      ),
                    ),
                  ),
                Positioned(
                  left: 12,
                  right: 12,
                  top: MediaQuery.paddingOf(context).top + 10,
                  child: _Header(feed: feed, now: now, onChannels: () => _channelsSheet(), onRefresh: _refresh),
                ),
                DraggableScrollableSheet(
                  controller: _sheet,
                  initialChildSize: 0.5,
                  minChildSize: 0.16,
                  maxChildSize: 0.94,
                  snap: true,
                  snapSizes: const [0.16, 0.5, 0.94],
                  builder: (context, scroll) => DecoratedBox(
                    decoration: BoxDecoration(
                      color: Ui.bg,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(Ui.rCard)),
                      boxShadow: Ui.shadowOf(0.12, 24, -2),
                    ),
                    child: CustomScrollView(
                      controller: scroll,
                      slivers: [
                        SliverToBoxAdapter(child: _grabber()),
                        if (feed == null)
                          SliverToBoxAdapter(child: _empty('Leyendo los canales…'))
                        else ...[
                          if (feed.hotspots.isNotEmpty) SliverToBoxAdapter(child: _hotspots(feed)),
                          SliverToBoxAdapter(child: _filters(feed)),
                          ?_untranslated(posts),
                          if (posts.isEmpty)
                            SliverToBoxAdapter(child: _empty(_emptyText(feed)))
                          else
                            SliverList.builder(
                              itemCount: posts.length,
                              itemBuilder: (context, i) => _PostCard(
                                post: posts[i],
                                channel: feed.channel(posts[i].channel),
                                now: now,
                                photo: widget.photo,
                                onTap: () => _postSheet(posts[i], feed),
                                onPlace: posts[i].point == null ? null : () => _goTo(posts[i].point!),
                              ),
                            ),
                          const SliverToBoxAdapter(child: SizedBox(height: 110)),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  String _emptyText(ChannelFeed f) {
    if (_focus != null) return 'Nada más de ${_focus!.place} con este filtro.';
    if (f.loading) return 'Leyendo los canales…';
    if (f.channels.every((c) => c.ok == false)) return 'Sin conexión: no se ha podido leer ningún canal.';
    return 'Nada en las últimas 48 horas con este filtro.';
  }

  void _refresh() => widget.bus.publish(ChannelsRefresh(source: 'ui', at: widget.now()));

  /// Aviso si hay mensajes en otra escritura sin traducir: qué falta y un
  /// atajo a Idiomas (para bajarlos ya, también con datos).
  Widget? _untranslated(List<ChannelPost> posts) {
    final s = widget.board.latest<TranslationState>();
    if (s == null || !s.prefs.enabled) return null;
    final n = posts.where((p) => p.textEs == null && Scripts.of(p.text) != Script.latin).length;
    if (n == 0) return null;
    final langs = s.downloading.map(Langs.name).join(', ');
    final missing = [
      for (final l in s.needed.keys)
        if (s.supported.contains(l) && !s.downloaded.contains(l) && !s.downloading.contains(l)) Langs.name(l),
    ].join(', ');
    final text = !s.available
        ? '$n mensajes sin traducir: este móvil no tiene el traductor sin conexión.'
        : langs.isNotEmpty
        ? '$n mensajes sin traducir: bajando $langs${s.prefs.wifiOnly ? ' (espera al Wi-Fi)' : ''}. Se traducen solos al terminar.'
        : missing.isNotEmpty && !s.prefs.auto
        ? '$n mensajes sin traducir: falta $missing y la descarga automática está apagada.'
        : '$n mensajes sin traducir todavía: se están traduciendo.';
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: SurfaceCard(
          child: Row(
            children: [
              Icon(Icons.translate_rounded, color: Tone.amber.fg),
              const SizedBox(width: 10),
              Expanded(child: Text(text, style: Txt.bodySoft.copyWith(fontSize: 13))),
              if (s.available)
                TextButton(
                  onPressed: () => LanguagesScreen.open(context, board: widget.board, bus: widget.bus, now: widget.now),
                  child: const Text('Idiomas'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _grabber() => Center(
    child: Container(
      margin: const EdgeInsets.only(top: 10, bottom: 6),
      width: 40,
      height: 4.5,
      decoration: BoxDecoration(color: Ui.line, borderRadius: BorderRadius.circular(3)),
    ),
  );

  Widget _empty(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
    child: Text(text, style: Txt.bodySoft),
  );

  Widget _hotspots(ChannelFeed f) => Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text('Se habla más de lo normal de', style: Txt.label.copyWith(color: Ui.inkSoft)),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 74,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final h in f.hotspots.take(8))
                _HotCard(
                  h: h,
                  selected: identical(h, _focus) || (_focus?.place == h.place),
                  onTap: () => setState(() {
                    if (_focus?.place == h.place) {
                      _focus = null;
                    } else {
                      _focus = h;
                      _goTo(h.point, zoom: 8.5);
                    }
                  }),
                ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _filters(ChannelFeed f) {
    String label(_Filter x) => switch (x) {
      _Filter.all => 'Todo',
      _Filter.ukraine => ChannelArea.ukraine.label,
      _Filter.middleEast => ChannelArea.middleEast.label,
      _Filter.world => ChannelArea.world.label,
      _Filter.mine => 'Mis grupos',
      _Filter.placed => 'Con sitio',
    };
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        children: [
          if (_focus != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: InputChip(
                label: Text(_focus!.place),
                onDeleted: () => setState(() => _focus = null),
                backgroundColor: Ui.ink,
                labelStyle: Txt.label.copyWith(color: Ui.onInk),
                deleteIconColor: Ui.onInk,
                side: BorderSide.none,
              ),
            ),
          for (final x in _Filter.values)
            if (x != _Filter.mine || f.channels.any((c) => c.side == ChannelSide.account))
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(label(x)),
                  selected: _filter == x,
                  onSelected: (_) => setState(() => _filter = x),
                  selectedColor: Ui.ink,
                  backgroundColor: Ui.card,
                  labelStyle: Txt.label.copyWith(color: _filter == x ? Ui.onInk : Ui.ink),
                  side: BorderSide.none,
                  showCheckmark: false,
                ),
              ),
        ],
      ),
    );
  }

  /// Mensajes en el mismo sitio, juntos: un punto por sitio con su número.
  List<_Group> _groups(List<ChannelPost> posts, DateTime now) {
    final by = <String, _Group>{};
    for (final p in posts) {
      final pt = p.point;
      if (pt == null) continue;
      final k = '${pt.lat.toStringAsFixed(2)},${pt.lon.toStringAsFixed(2)}';
      (by[k] ??= _Group(pt, [])).posts.add(p);
    }
    return by.values.toList()..sort((a, b) => a.posts.length.compareTo(b.posts.length));
  }

  void _postSheet(ChannelPost p, ChannelFeed f) {
    final c = f.channel(p.channel);
    var original = false;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.88),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ChannelLine(channel: c, id: p.channel, at: p.at, now: widget.now()),
                if (p.photo case final u?) ...[
                  const SizedBox(height: 14),
                  _Photo(url: u, video: p.video, provider: widget.photo, height: 220),
                ],
                const SizedBox(height: 14),
                SelectableText(original ? p.text : p.shown, style: Txt.body.copyWith(height: 1.4)),
                if (p.textEs != null)
                  TextButton(
                    onPressed: () => setSheet(() => original = !original),
                    style: TextButton.styleFrom(foregroundColor: Ui.inkSoft, padding: EdgeInsets.zero),
                    child: Text(original ? 'Ver traducción' : 'Ver original (traducido en el móvil)'),
                  ),
                if (p.point case final pt?) ...[
                  const SizedBox(height: 12),
                  Text(_whereText(p), style: Txt.bodySoft.copyWith(fontSize: 12.5)),
                  const SizedBox(height: 8),
                  CoordsBlock(point: pt),
                ],
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    if (p.point case final pt?) ...[
                      FilledButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _goTo(pt, zoom: 9);
                        },
                        icon: const Icon(Icons.place_rounded, size: 18),
                        label: const Text('Ver en el mapa'),
                        style: FilledButton.styleFrom(backgroundColor: Ui.ink),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          SatelliteSheet.show(
                            context,
                            name: p.place ?? 'Sitio del mensaje',
                            lat: pt.lat,
                            lon: pt.lon,
                            event: p.at,
                            now: widget.now(),
                          );
                        },
                        icon: const Icon(Icons.satellite_alt_rounded, size: 18),
                        label: const Text('¿Ha cambiado aquí?'),
                        style: OutlinedButton.styleFrom(foregroundColor: Ui.ink),
                      ),
                    ],
                    if (p.url case final url?)
                      TextButton.icon(
                        onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                        icon: const Icon(Icons.open_in_new_rounded, size: 18),
                        label: const Text('Abrir en Telegram'),
                        style: TextButton.styleFrom(foregroundColor: Ui.ink),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _whereText(ChannelPost p) => switch (p.how) {
    PlaceHow.coords => 'Sitio: las coordenadas del mensaje («${p.place}»). Sin comprobar.',
    PlaceHow.region => 'Sitio aproximado: el mensaje nombra la región «${p.place}»; el punto es su capital.',
    _ => 'Sitio aproximado: el mensaje nombra «${p.place}». Puede no ser donde pasó.',
  };

  void _channelsSheet() {
    final add = TextEditingController();
    String? error;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => ListenableBuilder(
          listenable: widget.board,
          builder: (ctx, _) {
            final f = widget.board.latest<ChannelFeed>();
            final list = f?.channels ?? const <ChannelInfo>[];
            return Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.88),
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
                  children: [
                    Text('Canales', style: Txt.title),
                    const SizedBox(height: 10),
                    _AccountTile(
                      state: widget.board.latest<TgState>(),
                      onTap: () => TgAccountSheet.show(context, board: widget.board, bus: widget.bus, now: widget.now),
                    ),
                    const SizedBox(height: 14),
                    const SizedBox(height: 4),
                    Text(
                      'Canales públicos de Telegram de todas las partes. Se leen como en el navegador, sin cuenta. '
                      'La etiqueta dice de qué lado habla cada uno, según se presenta él mismo.',
                      style: Txt.bodySoft.copyWith(fontSize: 12.5),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: add,
                            style: Txt.body,
                            decoration: InputDecoration(
                              hintText: '@canal o enlace t.me',
                              errorText: error,
                              isDense: true,
                              filled: true,
                              fillColor: Ui.card,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(Ui.rInner),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        FilledButton(
                          onPressed: () {
                            final name = ChannelCatalog.parseName(add.text);
                            if (name == null) {
                              setSheet(() => error = 'Escribe el nombre del canal (@canal) o su enlace');
                              return;
                            }
                            widget.bus.publish(ChannelsEdit(source: 'ui', at: widget.now(), add: name));
                            add.clear();
                            setSheet(() => error = null);
                          },
                          style: FilledButton.styleFrom(backgroundColor: Ui.ink),
                          child: const Text('Añadir'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    for (final c in list)
                      _ChannelRow(
                        c: c,
                        now: widget.now(),
                        onRemove: () => widget.bus.publish(
                          c.side == ChannelSide.account
                              ? TgAction(source: 'ui', at: widget.now(), what: TgDo.unfollow, value: c.id.substring(3))
                              : ChannelsEdit(source: 'ui', at: widget.now(), remove: c.id),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Group {
  _Group(this.point, this.posts);
  final GeoPoint point;
  final List<ChannelPost> posts;
}

/// Color por lo reciente: rojo la última hora, ámbar las últimas 6, gris lo demás.
Tone _ageTone(DateTime at, DateTime now) {
  final d = now.difference(at);
  return d < const Duration(hours: 1)
      ? Tone.red
      : d < const Duration(hours: 6)
      ? Tone.amber
      : Tone.neutral;
}

Tone _sideTone(ChannelSide s) => switch (s) {
  ChannelSide.ukraine => Tone.blue,
  ChannelSide.russia || ChannelSide.proRussia => Tone.red,
  ChannelSide.israel => Tone.violet,
  ChannelSide.palestine || ChannelSide.lebanon => Tone.green,
  ChannelSide.multipolar => Tone.amber,
  _ => Tone.neutral,
};

class _Header extends StatelessWidget {
  const _Header({required this.feed, required this.now, required this.onChannels, required this.onRefresh});
  final ChannelFeed? feed;
  final DateTime now;
  final VoidCallback onChannels;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final f = feed;
    final ok = f?.channels.where((c) => c.ok == true).length ?? 0;
    final checked = f?.channels
        .map((c) => c.checkedAt)
        .whereType<DateTime>()
        .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
    final status = f == null
        ? 'Preparando…'
        : f.loading
        ? 'Leyendo $ok/${f.channels.length} canales…'
        : '${f.posts.length} mensajes de $ok canales'
              '${checked == null ? '' : ' · ${fmtAgo(checked, now)}'}';
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      decoration: BoxDecoration(color: Ui.card, borderRadius: BorderRadius.circular(Ui.rCard), boxShadow: Ui.shadow),
      child: Row(
        children: [
          Icon(Icons.radar_rounded, color: Ui.ink, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Centro de inteligencia', style: Txt.title.copyWith(fontSize: 17)),
                Text(status, style: Txt.bodySoft.copyWith(fontSize: 12), maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Leer ya todos los canales',
            onPressed: f?.loading == true ? null : onRefresh,
            icon: Icon(Icons.refresh_rounded, color: Ui.ink),
          ),
          IconButton(
            tooltip: 'Canales',
            onPressed: onChannels,
            icon: Icon(Icons.tune_rounded, color: Ui.ink),
          ),
        ],
      ),
    );
  }
}

class _HotCard extends StatelessWidget {
  const _HotCard({required this.h, required this.selected, required this.onTap});
  final Hotspot h;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Ui.onInk : Ui.ink;
    final ratio = h.ratio >= 10 ? '×${h.ratio.round()}' : '×${h.ratio.toStringAsFixed(1).replaceAll('.', ',')}';
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Material(
        color: selected ? Ui.ink : Ui.card,
        borderRadius: BorderRadius.circular(Ui.rInner),
        child: InkWell(
          borderRadius: BorderRadius.circular(Ui.rInner),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minWidth: 150),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.local_fire_department_rounded, size: 16, color: selected ? Ui.onInk : Tone.red.fg),
                    const SizedBox(width: 6),
                    Text(
                      h.place,
                      style: Txt.body.copyWith(fontWeight: FontWeight.w700, color: fg),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${h.recent} en 6 h · $ratio lo normal · ${h.channels} canales',
                  style: Txt.bodySoft.copyWith(fontSize: 12, color: selected ? Ui.onInk : Ui.inkSoft),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChannelLine extends StatelessWidget {
  const _ChannelLine({required this.channel, required this.id, required this.at, required this.now});
  final ChannelInfo? channel;
  final String id;
  final DateTime at;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = channel;
    final tone = _sideTone(c?.side ?? ChannelSide.mine);
    return Row(
      children: [
        InitialsAvatar(name: c?.title ?? id, size: 34),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                c?.title ?? id,
                style: Txt.body.copyWith(fontWeight: FontWeight.w700),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(fmtAgo(at, now), style: Txt.bodySoft.copyWith(fontSize: 12)),
            ],
          ),
        ),
        if (c != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(color: tone.bg, borderRadius: BorderRadius.circular(20)),
            child: Text(
              c.official ? '${c.side.label} · oficial' : c.side.label,
              style: Txt.label.copyWith(color: tone.fg, fontSize: 11.5),
            ),
          ),
      ],
    );
  }
}

class _PostCard extends StatelessWidget {
  const _PostCard({
    required this.post,
    required this.channel,
    required this.now,
    required this.onTap,
    this.onPlace,
    this.photo,
  });
  final ChannelPost post;
  final ChannelInfo? channel;
  final DateTime now;
  final VoidCallback onTap;
  final VoidCallback? onPlace;
  final ImageProvider Function(String url)? photo;

  @override
  Widget build(BuildContext context) {
    final p = post;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Material(
        color: Ui.card,
        borderRadius: BorderRadius.circular(Ui.rCard - 6),
        child: InkWell(
          borderRadius: BorderRadius.circular(Ui.rCard - 6),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ChannelLine(channel: channel, id: p.channel, at: p.at, now: now),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        p.shown,
                        style: Txt.body.copyWith(height: 1.35),
                        maxLines: 6,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (p.photo case final u?) ...[
                      const SizedBox(width: 10),
                      _Photo(url: u, video: p.video, provider: photo, height: 84, width: 84),
                    ],
                  ],
                ),
                if (p.place != null || p.views != null) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (p.place case final place?)
                        Flexible(
                          child: InkWell(
                            onTap: onPlace,
                            borderRadius: BorderRadius.circular(20),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: _ageTone(p.at, now).bg,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.place_rounded, size: 14, color: _ageTone(p.at, now).fg),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      p.how == PlaceHow.coords ? 'Coordenadas' : place,
                                      style: Txt.label.copyWith(color: _ageTone(p.at, now).fg, fontSize: 12),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      const Spacer(),
                      if (p.textEs != null) ...[
                        Icon(Icons.translate_rounded, size: 14, color: Ui.inkFaint),
                        const SizedBox(width: 8),
                      ],
                      if (p.views case final v?) ...[
                        Icon(Icons.visibility_outlined, size: 14, color: Ui.inkFaint),
                        const SizedBox(width: 4),
                        Text(v, style: Txt.bodySoft.copyWith(fontSize: 12)),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Photo extends StatelessWidget {
  const _Photo({required this.url, required this.video, required this.height, this.width, this.provider});
  final String url;
  final bool video;
  final double height;
  final double? width;
  final ImageProvider Function(String url)? provider;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(Ui.rInner),
    child: SizedBox(
      height: height,
      width: width ?? double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: Ui.track),
          Image(
            image: url.startsWith('data:')
                ? MemoryImage(UriData.parse(url).contentAsBytes())
                : provider?.call(url) ?? NetworkImage(url),
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Icon(Icons.image_not_supported_outlined, color: Ui.inkFaint),
          ),
          if (video) const Center(child: Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 34)),
        ],
      ),
    ),
  );
}

class _PostDot extends StatelessWidget {
  const _PostDot({required this.group, required this.at, required this.now, required this.onTap});
  final _Group group;
  final DateTime now;
  final Offset at;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final n = group.posts.length;
    final newest = group.posts.map((p) => p.at).reduce((a, b) => a.isAfter(b) ? a : b);
    final tone = _ageTone(newest, now);
    final size = n == 1 ? 18.0 : (18 + 4.0 * n).clamp(22.0, 40.0);
    return Positioned(
      left: at.dx - size / 2,
      top: at.dy - size / 2,
      child: GestureDetector(
        onTap: onTap,
        child: Tooltip(
          message: group.posts.first.place ?? '',
          child: Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tone == Tone.neutral ? Ui.inkSoft : tone.fg,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
              boxShadow: Ui.shadow,
            ),
            child: n > 1
                ? Text(
                    '$n',
                    style: Txt.label.copyWith(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                  )
                : null,
          ),
        ),
      ),
    );
  }
}

/// Un foco: un halo rojo, mayor cuanto más se sale de lo normal.
class _HotRing extends StatelessWidget {
  const _HotRing({required this.at, required this.strength});
  final Offset at;
  final double strength;

  @override
  Widget build(BuildContext context) {
    final size = (60 + 8 * strength).clamp(60.0, 130.0);
    return Positioned(
      left: at.dx - size / 2,
      top: at.dy - size / 2,
      child: IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Tone.red.fg.withValues(alpha: 0.14),
            border: Border.all(color: Tone.red.fg.withValues(alpha: 0.55), width: 1.5),
          ),
        ),
      ),
    );
  }
}

class _ChannelRow extends StatelessWidget {
  const _ChannelRow({required this.c, required this.now, required this.onRemove});
  final ChannelInfo c;
  final DateTime now;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final tone = _sideTone(c.side);
    final state = c.ok == null
        ? 'Aún sin leer'
        : c.ok!
        ? [
            if (c.subscribers != null) '${c.subscribers} suscriptores',
            if (c.lastPostAt != null) 'último ${fmtAgo(c.lastPostAt!, now)}',
          ].join(' · ')
        : c.error ?? 'Error';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          InitialsAvatar(name: c.title, size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        c.title,
                        style: Txt.body.copyWith(fontWeight: FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(c.side.label, style: Txt.label.copyWith(color: tone.fg, fontSize: 11.5)),
                  ],
                ),
                Text(
                  c.note.isEmpty ? state : '${c.note}. $state',
                  style: Txt.bodySoft.copyWith(fontSize: 12, color: c.ok == false ? Tone.red.fg : null),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Dejar de seguir ${c.title}',
            onPressed: onRemove,
            icon: Icon(Icons.remove_circle_outline_rounded, color: Ui.inkFaint, size: 20),
          ),
        ],
      ),
    );
  }
}

/// «Tu cuenta de Telegram»: el acceso a los grupos privados.
class _AccountTile extends StatelessWidget {
  const _AccountTile({required this.state, required this.onTap});
  final TgState? state;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final following = s?.chats.where((c) => c.following).length ?? 0;
    final sub = switch (s?.step) {
      TgStep.ready => following == 0 ? 'Conectada. Elige qué grupos leer' : 'Conectada · $following grupos',
      TgStep.needsPhone || TgStep.needsCode || TgStep.needsPassword => 'A medio conectar: termina de entrar',
      TgStep.busy => 'Conectando…',
      TgStep.blocked => 'Telegram pide algo más',
      TgStep.unavailable => 'Aún no disponible en esta versión',
      _ => 'Para leer también tus grupos privados',
    };
    return Material(
      color: Ui.card,
      borderRadius: BorderRadius.circular(Ui.rInner),
      child: InkWell(
        borderRadius: BorderRadius.circular(Ui.rInner),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: [
              IconSquare(icon: Icons.lock_outline_rounded, color: Ui.ink, iconColor: Ui.onInk),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Tu cuenta de Telegram', style: Txt.body.copyWith(fontWeight: FontWeight.w700)),
                    Text(sub, style: Txt.bodySoft.copyWith(fontSize: 12)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: Ui.inkFaint),
            ],
          ),
        ),
      ),
    );
  }
}
