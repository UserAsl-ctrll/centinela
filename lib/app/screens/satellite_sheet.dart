import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/imagery.dart';
import '../keys/keys_screen.dart';
import '../map/tile_map.dart';
import '../sat/sat_service.dart';
import '../ui/tokens.dart';
import 'world_home.dart' show openSource;
import 'world_map_screen.dart';

/// "Ver desde el satélite": el sitio en el mosaico sin nubes (10 m), qué ha
/// cambiado (Sentinel-2 reciente; con Copernicus, también vegetación,
/// quemado y radar a través de nubes) y la vista amplia (incendios y luces
/// de noche). Si no hay imagen, dice por qué.
class SatelliteSheet extends StatefulWidget {
  const SatelliteSheet({
    super.key,
    required this.name,
    required this.lat,
    required this.lon,
    required this.event,
    required this.now,
    this.scenes,
    this.service,
  });
  final String name;
  final double lat;
  final double lon;

  /// Cuándo pasó (o hoy): separa el antes del después.
  final DateTime event;
  final DateTime now;

  /// Para pruebas: las escenas ya conocidas (sin ir al catálogo).
  final Future<List<SatScene>>? scenes;
  final SatService? service;

  static Future<void> show(
    BuildContext context, {
    required String name,
    required double lat,
    required double lon,
    required DateTime event,
    required DateTime now,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Ui.bg,
    builder: (_) => SatelliteSheet(name: name, lat: lat, lon: lon, event: event, now: now),
  );

  /// Ventanas de antes y después de un suceso.
  static ({DateTime from, DateTime to}) beforeWindow(DateTime event, {bool radar = false}) => (
    from: event.subtract(Duration(days: radar ? 24 : 60)),
    to: event.subtract(const Duration(days: 1)),
  );

  static ({DateTime from, DateTime to}) afterWindow(DateTime event, DateTime now) =>
      (from: event, to: now.isAfter(event) ? now : event.add(const Duration(days: 1)));

  /// Por qué no hay "después": nadie pasó, o pasó con nubes.
  static ImageryIssue? afterIssue(List<SatScene> scenes, DateTime event, {double maxCloud = 30}) {
    final ev = DateTime.utc(event.year, event.month, event.day);
    final after = scenes.where((s) => !s.day.isBefore(ev)).toList();
    if (after.isEmpty) return ImageryIssue.noPass;
    if (after.every((s) => s.cloud > maxCloud)) return ImageryIssue.clouds;
    return null;
  }

  @override
  State<SatelliteSheet> createState() => _SatelliteSheetState();
}

class _SatelliteSheetState extends State<SatelliteSheet> {
  late final SatService _svc = widget.service ?? SatService();
  late final Future<bool> _hasKey = widget.scenes != null ? Future.value(false) : _svc.hasCopernicus();
  late Future<List<SatScene>> _scenes = _loadScenes();
  CdseView _view = CdseView.trueColor;
  Future<(SatImage, SatImage)>? _cdse;
  late final Future<(SatImage, SatImage, SatImage)> _wide = _loadWide();

  static const maxCloud = 30.0;

  Future<List<SatScene>> _loadScenes() =>
      widget.scenes ??
      _svc.scenes(widget.lat, widget.lon, widget.event.subtract(const Duration(days: 60)), widget.now).catchError(
        (Object _) => const <SatScene>[],
      );

  Future<(SatImage, SatImage)> _loadCdse(CdseView v) async {
    final b = SatelliteSheet.beforeWindow(widget.event, radar: v == CdseView.radar);
    final a = SatelliteSheet.afterWindow(widget.event, widget.now);
    final before = await _svc.copernicus(v, widget.lat, widget.lon, b.from, b.to, caption: 'Antes · ${_range(b.from, b.to)}');
    final after = await _svc.copernicus(v, widget.lat, widget.lon, a.from, a.to, caption: 'Después · ${_range(a.from, a.to)}');
    return (before, after);
  }

  /// Luces de noche: Black Marble (sin nubes, corregida de luna) si ya está
  /// publicada para ese día; si no, la diaria casi en tiempo real (ENCC).
  Future<SatImage> _night(DateTime day, double km) async {
    final w = widget;
    final px = Gibs.pixels(Gibs.nightLights, km) ?? 256;
    final filled = await _svc.gibs(
      Gibs.wms(Gibs.nightLights, w.lat, w.lon, day, km: km, size: px),
      caption: 'Noche · ${_d(day)} · Black Marble',
    );
    if (filled.ok) return filled;
    final rpx = Gibs.pixels(Gibs.nightLightsRaw, km) ?? 256;
    return _svc.gibs(
      Gibs.wms(Gibs.nightLightsRaw, w.lat, w.lon, day, km: km, size: rpx),
      caption: 'Noche · ${_d(day)} · VIIRS diaria (las nubes pueden tapar)',
    );
  }

  Future<(SatImage, SatImage, SatImage)> _loadWide() async {
    final w = widget;
    final yesterday = w.now.subtract(const Duration(days: 1));
    const km = 200.0;
    final px = Gibs.pixels(Gibs.trueColorDaily, km) ?? 512;
    final fire = Gibs.wms('${Gibs.trueColorDaily},${Gibs.fires}', w.lat, w.lon, yesterday, km: km, size: px);
    final r = await Future.wait([
      _svc.gibs(fire, caption: 'Ayer · ${_d(yesterday)} · color e incendios activos'),
      _night(w.event.subtract(const Duration(days: 14)), km),
      _night(yesterday, km),
    ]);
    return (r[0], r[1], r[2]);
  }

  String _d(DateTime d) => '${d.day}/${d.month}/${d.year}';
  String _range(DateTime a, DateTime b) => '${_d(a)}–${_d(b)}';

  Widget _section(String t) => Padding(padding: const EdgeInsets.only(top: 20, bottom: 8), child: Text(t, style: Txt.caption));

  Widget _note(String t, {Color? color}) =>
      Text(t, style: Txt.bodySoft.copyWith(fontSize: 12, color: color));

  Widget _issue(ImageryIssue i, {String? detail}) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: Ui.card, borderRadius: BorderRadius.circular(12)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(i.message, style: Txt.body.copyWith(fontSize: 13)),
        if (detail != null && detail.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text('Servidor: $detail', style: Txt.bodySoft.copyWith(fontSize: 11)),
        ],
        if (i == ImageryIssue.noKey || i == ImageryIssue.badKey || i == ImageryIssue.clouds)
          TextButton(
            onPressed: () => KeysScreen.open(context).then((_) {
              if (!mounted) return;
              setState(() {
                _scenes = _loadScenes();
                _cdse = null;
              });
            }),
            child: const Text('Añadir o revisar la cuenta de Copernicus'),
          ),
      ],
    ),
  );

  Widget _frame(Widget child, {double height = 260}) =>
      ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox(height: height, child: child));

  Widget _image(SatImage i) => i.ok
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _frame(Image.memory(i.bytes!, fit: BoxFit.cover, gaplessPlayback: true, width: double.infinity), height: 220),
            const SizedBox(height: 4),
            Text(i.caption, style: Txt.caption.copyWith(fontSize: 10)),
          ],
        )
      : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(i.caption, style: Txt.caption.copyWith(fontSize: 10)),
            const SizedBox(height: 4),
            _issue(i.issue ?? ImageryIssue.server, detail: i.detail),
          ],
        );

  Widget _publicChange() => FutureBuilder<List<SatScene>>(
    future: _scenes,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) {
        return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
      }
      final scenes = snap.data ?? const <SatScene>[];
      final p = Cmr.pair(scenes, widget.event, maxCloud: maxCloud);
      final last = scenes.isEmpty ? null : (scenes.toList()..sort((a, b) => b.day.compareTo(a.day))).first;
      final source = Text(
        'Sentinel-2 reciente, sin clave (Microsoft Planetary Computer)'
        '${last == null ? '' : ' · última pasada: ${_d(last.day)}'}.',
        style: Txt.bodySoft.copyWith(fontSize: 11),
      );
      TileMap scene(SatScene s) => TileMap(
        base: EoxCloudless.current,
        overlay: PlanetaryComputer.scene(s.id ?? ''),
        lat: widget.lat,
        lon: widget.lon,
        zoom: 13,
        interactive: false,
        showAttribution: false,
        pin: (widget.lat, widget.lon),
      );
      String label(String what, SatScene s) => '$what · ${_d(s.day)} · nubes ${s.cloud.round()} %';
      if (p.before != null && p.after != null && p.before!.id != null && p.after!.id != null) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _frame(
              BeforeAfter(
                before: scene(p.before!),
                after: scene(p.after!),
                beforeLabel: label('Antes', p.before!),
                afterLabel: label('Después', p.after!),
              ),
            ),
            const SizedBox(height: 6),
            Text(label('Antes', p.before!), style: Txt.caption.copyWith(fontSize: 10)),
            Text(label('Después', p.after!), style: Txt.caption.copyWith(fontSize: 10)),
            const SizedBox(height: 4),
            source,
          ],
        );
      }
      final issue = scenes.isEmpty
          ? ImageryIssue.noPass
          : (SatelliteSheet.afterIssue(scenes, widget.event, maxCloud: maxCloud) ?? ImageryIssue.clouds);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (p.before case final b? when b.id != null) ...[
            _frame(scene(b)),
            const SizedBox(height: 4),
            Text(label('Antes', b), style: Txt.caption.copyWith(fontSize: 10)),
            const SizedBox(height: 8),
          ],
          _issue(issue),
          const SizedBox(height: 4),
          source,
        ],
      );
    },
  );

  Widget _copernicusChange() {
    final f = _cdse ??= _loadCdse(_view);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final v in CdseView.values)
              ChoiceChip(
                label: Text(v.label),
                selected: _view == v,
                onSelected: (_) => setState(() {
                  _view = v;
                  _cdse = null;
                }),
              ),
          ],
        ),
        const SizedBox(height: 10),
        FutureBuilder<(SatImage, SatImage)>(
          future: f,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done || snap.data == null) {
              return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
            }
            final (before, after) = snap.data!;
            if (before.ok && after.ok) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _frame(
                    BeforeAfter(
                      before: Image.memory(before.bytes!, fit: BoxFit.cover, gaplessPlayback: true),
                      after: Image.memory(after.bytes!, fit: BoxFit.cover, gaplessPlayback: true),
                      beforeLabel: 'Antes',
                      afterLabel: 'Después',
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(before.caption, style: Txt.caption.copyWith(fontSize: 10)),
                  Text(after.caption, style: Txt.caption.copyWith(fontSize: 10)),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [_image(before), const SizedBox(height: 10), _image(after)],
            );
          },
        ),
        const SizedBox(height: 6),
        FutureBuilder<PuMeter>(
          future: _svc.meter(),
          builder: (context, snap) => snap.data == null
              ? const SizedBox.shrink()
              : _note(
                  'Copernicus: ${snap.data!.usedIn(widget.now).toStringAsFixed(1)} de '
                  '${Cdse.monthlyUnits.round()} unidades gratuitas usadas este mes.',
                ),
        ),
        _note(
          _view == CdseView.radar
              ? 'Radar Sentinel-1: ve de noche y a través de las nubes. Sirve para inundaciones, barcos y grandes '
                    'estructuras, no como una foto.'
              : 'Mosaico con menos nubes de cada ventana (Sentinel-2, 10 m).',
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          Text('${w.name} desde el satélite', style: Txt.headline.copyWith(fontSize: 22)),
          const SizedBox(height: 6),
          _note(
            'A 10 m se ven incendios, inundaciones, zonas quemadas, campamentos, obras nuevas o barcos grandes; '
            'no tanques ni tropas (eso es satélite de pago).',
          ),
          _section('EL SITIO · MOSAICO SIN NUBES 2025 · 10 M'),
          // Dentro de la hoja no se arrastra (se movería el mapa en vez de la
          // hoja): un toque abre el mapa del mundo en este punto.
          GestureDetector(
            onTap: () => WorldMapScreen.open(context, lat: w.lat, lon: w.lon, zoom: 12, now: w.now),
            child: _frame(
              TileMap(
                base: EoxCloudless.current,
                lat: w.lat,
                lon: w.lon,
                zoom: 13,
                pin: (w.lat, w.lon),
                maxZoom: 15,
                interactive: false,
              ),
              height: 240,
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => WorldMapScreen.open(context, lat: w.lat, lon: w.lon, zoom: 12, now: w.now),
              icon: const Icon(Icons.map_outlined, size: 18),
              label: const Text('Abrir en el mapa del mundo'),
            ),
          ),
          _section('QUÉ HA CAMBIADO'),
          FutureBuilder<bool>(
            future: _hasKey,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
              }
              return snap.data == true ? _copernicusChange() : _publicChange();
            },
          ),
          _section('VISTA AMPLIA · 200 KM'),
          _note('Donde sirven las imágenes diarias de la NASA: humo, incendios activos, nieve y luces de ciudades.'),
          const SizedBox(height: 8),
          FutureBuilder<(SatImage, SatImage, SatImage)>(
            future: _wide,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done || snap.data == null) {
                return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
              }
              final (fire, n0, n1) = snap.data!;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _image(fire),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _image(n0)),
                      const SizedBox(width: 8),
                      Expanded(child: _image(n1)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  _note(
                    'Luces de noche (Black Marble si ya está publicada: sin nubes y corregida de luna). Una ciudad que se '
                    'apaga puede ser un apagón (ataques a la red, cortes).',
                  ),
                ],
              );
            },
          ),
          _section('MIRARLO TÚ'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => unawaited(openSource(Gibs.worldview(w.lat, w.lon, w.now.subtract(const Duration(days: 1))).toString())),
                icon: const Icon(Icons.public_rounded, size: 18),
                label: const Text('NASA Worldview'),
              ),
              OutlinedButton.icon(
                onPressed: () => unawaited(openSource(Gibs.copernicus(w.lat, w.lon, w.now).toString())),
                icon: const Icon(Icons.satellite_alt_rounded, size: 18),
                label: const Text('Copernicus (10 m)'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '${EoxCloudless.attribution(2025)} · ${EoxCloudless.licence}. '
            'Sentinel-2 y Sentinel-1: Copernicus (UE/ESA). NASA GIBS: dominio público.',
            style: Txt.caption.copyWith(fontSize: 10),
          ),
        ],
      ),
    );
  }
}

/// Botón para abrir la hoja desde cualquier sitio.
class SatelliteButton extends StatelessWidget {
  const SatelliteButton({
    super.key,
    required this.name,
    required this.lat,
    required this.lon,
    required this.event,
    required this.now,
  });
  final String name;
  final double lat;
  final double lon;
  final DateTime event;
  final DateTime now;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: () => SatelliteSheet.show(context, name: name, lat: lat, lon: lon, event: event, now: now),
    icon: Icon(Icons.satellite_alt_outlined, size: 18, color: Tone.blue.fg),
    label: Text('Ver $name desde el satélite', style: Txt.label.copyWith(fontSize: 12, color: Tone.blue.fg)),
  );
}
