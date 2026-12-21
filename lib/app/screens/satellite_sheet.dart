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
    this.pairs,
    this.service,
  });
  final String name;
  final double lat;
  final double lon;

  /// Cuándo pasó (o hoy): separa el antes del después.
  final DateTime event;
  final DateTime now;

  /// Para pruebas y capturas: el antes y después ya elegidos (sin red).
  final Future<SatPair> Function(SatView view)? pairs;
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
  late final Future<bool> _hasKey = widget.pairs != null ? Future.value(false) : _svc.hasCopernicus();
  SatView _view = SatView.trueColor;

  /// Copernicus (cuenta del usuario) en vez de Planetary Computer.
  bool _useCdse = false;
  Future<SatPair>? _optical;
  Future<SatPair>? _radar;
  Future<(SatImage, SatImage)>? _cdse;
  late final Future<(SatImage, SatImage, SatImage)> _wide = _loadWide();

  Future<SatPair> _pair() {
    final w = widget;
    if (_view == SatView.radar) {
      return _radar ??= w.pairs?.call(SatView.radar) ?? _svc.radarPair(w.lat, w.lon, w.event, w.now);
    }
    return _optical ??= w.pairs?.call(_view) ?? _svc.opticalPair(w.lat, w.lon, w.event, w.now);
  }

  void _setView(SatView v) => setState(() {
    _view = v;
    _cdse = null;
  });

  Future<(SatImage, SatImage)> _loadCdse(CdseView v) async {
    final w = SatWindows.of(widget.event, widget.now, radar: v == CdseView.radar);
    final before = await _svc.copernicus(
      v,
      widget.lat,
      widget.lon,
      w.beforeFrom,
      w.beforeTo,
      caption: 'Antes · ${_range(w.beforeFrom, w.beforeTo)}',
    );
    final after = await _svc.copernicus(
      v,
      widget.lat,
      widget.lon,
      w.afterFrom,
      w.afterTo,
      caption: '${w.recent ? 'Ahora' : 'Después'} · ${_range(w.afterFrom, w.afterTo)}',
    );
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

  Widget _issue(ImageryIssue i, {String? detail, String? lead}) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: Ui.card, borderRadius: BorderRadius.circular(12)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (lead != null) ...[Text(lead, style: Txt.body.copyWith(fontSize: 13, fontWeight: FontWeight.w600)), const SizedBox(height: 4)],
        Text(i.message, style: Txt.body.copyWith(fontSize: 13)),
        if (detail != null && detail.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text('Servidor: $detail', style: Txt.bodySoft.copyWith(fontSize: 11)),
        ],
        if (i == ImageryIssue.noKey || i == ImageryIssue.badKey)
          TextButton(
            onPressed: () => KeysScreen.open(context).then((_) {
              if (!mounted) return;
              setState(() => _cdse = null);
            }),
            child: const Text('Revisar la cuenta de Copernicus'),
          ),
        if (i == ImageryIssue.offline || i == ImageryIssue.server)
          TextButton(
            onPressed: () => setState(() {
              _optical = null;
              _radar = null;
              _cdse = null;
            }),
            child: const Text('Reintentar'),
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

  String _when(SatScene s) {
    final t = s.at;
    final h = t == null ? '' : ' ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')} UTC';
    return '${_d(s.day)}$h';
  }

  String _label(String what, SatScene s) {
    final extra = s.radar
        ? s.geometry
        : (s.local != null ? 'nubes aquí ${(s.local! * 100).round()} %' : 'nubes en la escena ${s.cloud.round()} %');
    return '$what · ${_when(s)}${extra.isEmpty ? '' : ' · $extra'}';
  }

  Widget _sceneMap(SatScene s) => TileMap(
    base: EoxCloudless.current,
    overlay: PlanetaryComputer.of(s, _view),
    lat: widget.lat,
    lon: widget.lon,
    zoom: 13,
    interactive: false,
    showAttribution: false,
    pin: (widget.lat, widget.lon),
  );

  Widget _viewChips() => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final v in SatView.values)
        ChoiceChip(label: Text(v.label), selected: _view == v, onSelected: (_) => _setView(v)),
    ],
  );

  /// Escala de colores de NDVI y NBR (rojo, amarillo, verde, de −1 a 1).
  Widget _scale() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Container(
        height: 10,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(5),
          gradient: const LinearGradient(colors: [Color(0xFFA50026), Color(0xFFFDAE61), Color(0xFFFFFFBF), Color(0xFFA6D96A), Color(0xFF006837)]),
        ),
      ),
      const SizedBox(height: 2),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text('−1', style: Txt.caption.copyWith(fontSize: 10)),
          Text(_view == SatView.nbr ? 'quemado ← → sano' : 'sin vegetación ← → vegetación densa', style: Txt.caption.copyWith(fontSize: 10)),
          Text('1', style: Txt.caption.copyWith(fontSize: 10)),
        ],
      ),
    ],
  );

  Widget _legend() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (_view == SatView.ndvi || _view == SatView.nbr) ...[const SizedBox(height: 8), _scale()],
      const SizedBox(height: 6),
      _note(_view.legend),
    ],
  );

  /// Lo que se hizo para elegir las imágenes (para fiarse de ellas).
  String _method(SatPair p) {
    final w = p.window;
    final windows = w.recent
        ? 'Lo último (desde el ${_d(w.afterFrom)}) frente a lo de antes (${_range(w.beforeFrom, w.beforeTo)}).'
        : 'Después del suceso (desde el ${_d(w.afterFrom)}) frente a los días de antes (${_range(w.beforeFrom, w.beforeTo)}).';
    if (_view == SatView.radar) {
      return '$windows Radar Sentinel-1 sin clave (Microsoft Planetary Computer); se comparan pasadas con la misma '
          'geometría para que el cambio sea real.';
    }
    final how = p.localChecked
        ? 'Nubes comprobadas justo en este punto (capa SCL de Sentinel-2) en ${p.checked} pasada${p.checked == 1 ? '' : 's'}.'
        : 'El servidor no dejó mirar las nubes en el punto: elegidas por las nubes de la escena entera.';
    return '$windows Sentinel-2 sin clave (Microsoft Planetary Computer). $how';
  }

  Widget _cloudActions() => Wrap(
    spacing: 8,
    children: [
      if (_view != SatView.radar)
        TextButton.icon(
          onPressed: () => _setView(SatView.radar),
          icon: const Icon(Icons.radar_rounded, size: 18),
          label: const Text('Ver el radar (atraviesa nubes)'),
        ),
    ],
  );

  Widget _publicChange() => FutureBuilder<SatPair>(
    future: _pair(),
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) {
        return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
      }
      final p = snap.data;
      if (p == null) return _issue(ImageryIssue.server, detail: '${snap.error ?? ''}');
      final latest = p.latest == null
          ? ''
          : ' Última pasada: ${_when(p.latest!)}${p.latest!.radar ? '' : ' (nubes en la escena ${p.latest!.cloud.round()} %)'}.';
      final method = Text('${_method(p)}$latest', style: Txt.bodySoft.copyWith(fontSize: 11));
      if (p.ok) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _frame(
              BeforeAfter(
                key: ValueKey('ba-${_view.name}-${p.before!.id}-${p.after!.id}'),
                before: _sceneMap(p.before!),
                after: _sceneMap(p.after!),
                beforeLabel: 'Antes · ${_d(p.before!.day)}',
                afterLabel: '${p.window.recent ? 'Ahora' : 'Después'} · ${_d(p.after!.day)}',
              ),
              height: 280,
            ),
            const SizedBox(height: 6),
            Text(_label('Antes', p.before!), style: Txt.caption.copyWith(fontSize: 10)),
            Text(_label(p.window.recent ? 'Ahora' : 'Después', p.after!), style: Txt.caption.copyWith(fontSize: 10)),
            Text('Desliza para comparar.', style: Txt.caption.copyWith(fontSize: 10)),
            _legend(),
            const SizedBox(height: 4),
            method,
          ],
        );
      }
      final only = p.after ?? p.before;
      final why = p.issue ?? (p.before == null ? ImageryIssue.clouds : ImageryIssue.noPass);
      final missing = p.after == null
          ? (p.window.recent ? 'No hay una pasada despejada reciente.' : 'No hay una pasada despejada después del suceso.')
          : 'No hay una pasada despejada de antes para comparar.';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (only != null) ...[
            _frame(_sceneMap(only), height: 260),
            const SizedBox(height: 4),
            Text(_label(only == p.after ? (p.window.recent ? 'Ahora' : 'Después') : 'Antes', only), style: Txt.caption.copyWith(fontSize: 10)),
            _legend(),
            const SizedBox(height: 8),
          ],
          _issue(
            why,
            detail: p.detail,
            lead: why == ImageryIssue.clouds && p.checked > 0
                ? '$missing Revisé ${p.checked} pasadas: todas con nubes justo aquí.'
                : (only != null ? missing : null),
          ),
          if (why == ImageryIssue.clouds) _cloudActions(),
          const SizedBox(height: 4),
          method,
        ],
      );
    },
  );

  Widget _copernicusChange() {
    final f = _cdse ??= _loadCdse(_view.cdse);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
        _legend(),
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
          _view == SatView.radar
              ? 'Radar de Copernicus corregido del relieve (más preciso en montaña que el de Planetary Computer).'
              : 'Mosaico con menos nubes de cada ventana (Sentinel-2, 10 m).',
        ),
      ],
    );
  }

  Widget _change() => FutureBuilder<bool>(
    future: _hasKey,
    builder: (context, snap) {
      final hasKey = snap.data == true;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _viewChips(),
          if (hasKey) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('Sin cuenta (Planetary Computer)'),
                  selected: !_useCdse,
                  onSelected: (_) => setState(() => _useCdse = false),
                ),
                ChoiceChip(
                  label: const Text('Tu cuenta de Copernicus'),
                  selected: _useCdse,
                  onSelected: (_) => setState(() => _useCdse = true),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          if (hasKey && _useCdse) _copernicusChange() else _publicChange(),
        ],
      );
    },
  );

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
          _section('QUÉ HA CAMBIADO · SIN CUENTA'),
          _change(),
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
            'Sentinel-2 y Sentinel-1: Copernicus (UE/ESA), servidos por Microsoft Planetary Computer. NASA GIBS: dominio público.',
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
