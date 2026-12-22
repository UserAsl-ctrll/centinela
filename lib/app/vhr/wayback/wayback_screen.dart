import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../core/event_bus.dart';
import '../../../core/imagery.dart';
import '../../../core/imint.dart';
import '../../../core/vhr.dart';
import '../../map/tile_map.dart';
import '../../ui/components.dart';
import '../../ui/tokens.dart';
import '../vhr_service.dart';
import 'wayback.dart';

// Wayback de Esri en un sitio: línea de tiempo con las fechas reales de
// captura, antes y después con deslizador entre dos versiones (zoom 17–18,
// centrado en el sitio) y recuadros propuestos sobre el recorte. Solo uso
// personal: nada de aquí va a los informes para clientes.

const _months = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sept', 'oct', 'nov', 'dic'];

/// «3 nov 2023» (fecha UTC: las de Esri son días, sin hora).
String waybackDay(DateTime t) {
  final u = t.toUtc();
  return '${u.day}\u00A0${_months[u.month - 1]}\u00A0${u.year}';
}

/// «0,3», «1,5», «12».
String waybackMeters(double v) {
  if (v >= 10) return '${v.round()}';
  final s = v.toStringAsFixed(v >= 1 ? 1 : 2);
  final t = s.contains('.') ? s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '') : s;
  return t.replaceAll('.', ',');
}

/// Una línea con lo que se sabe de una versión: captura, fuente, resolución,
/// precisión y fecha del mosaico.
String waybackLine(String side, WaybackVersion v) {
  final m = v.meta;
  final res = m?.resolutionM;
  final acc = m?.accuracyM;
  return [
    '$side: ${v.hasCaptureDate ? 'captura del ${waybackDay(v.date)}' : 'fecha de captura desconocida'}',
    ?m?.sourceLabel,
    if (res != null) '${waybackMeters(res)}\u00A0m',
    if (acc != null) 'precisión ±${waybackMeters(acc)}\u00A0m',
    'mosaico del ${waybackDay(v.release.date)}',
  ].join(' · ');
}

/// El aviso de uso personal. true si el usuario lo acepta.
Future<bool> showWaybackNotice(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      title: const Text('Imágenes de Esri Wayback'),
      content: const SingleChildScrollView(child: Text(Wayback.notice)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Volver')),
        FilledButton(
          key: const ValueKey('wayback-accept'),
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Acepto: uso personal'),
        ),
      ],
    ),
  );
  return ok ?? false;
}

enum _Phase { notice, loading, ready, failed }

/// Wayback de un sitio del lado ruso o bielorruso.
class WaybackScreen extends StatefulWidget {
  const WaybackScreen({super.key, required this.site, required this.bus, this.wayback, this.clock, this.hub});
  final ImintSite site;
  final EventBus bus;

  /// El centro de alta resolución (por defecto, el enganchado en la app): se
  /// le anuncia cada recorte con VhrReady y se leen sus análisis.
  final VhrService? hub;

  /// El cliente (las pruebas pasan uno con red falsa).
  final Wayback? wayback;
  final DateTime Function()? clock;

  /// Cuánto se esperan los recuadros antes de darlos por perdidos.
  static const wait = Duration(minutes: 5);

  static Future<void> open(
    BuildContext context, {
    required ImintSite site,
    required EventBus bus,
    Wayback? wayback,
    VhrService? hub,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => WaybackScreen(site: site, bus: bus, wayback: wayback, hub: hub)),
  );

  @override
  State<WaybackScreen> createState() => _WaybackScreenState();
}

class _WaybackScreenState extends State<WaybackScreen> {
  late final Wayback _wb = widget.wayback ?? Wayback();
  late final DateTime Function() _now = widget.clock ?? DateTime.now;
  late final VhrService? _hub = widget.hub ?? VhrService.current;

  _Phase _phase = _Phase.notice;
  WaybackHistory? _history;
  String? _error;

  /// Números de versión elegidos.
  int? _before;
  int? _after;

  /// El próximo toque en la línea de tiempo elige el «después».
  bool _pickAfter = false;
  int _zoom = Wayback.minZoom;

  /// Recortes por versión y zoom; análisis por id de imagen.
  final _images = <String, VhrImage>{};
  final _analyses = <String, VhrAnalysis>{};
  final _waiting = <String>{};
  final _failed = <String, String>{};
  final _timers = <String, Timer>{};
  bool _cropping = false;
  String? _cropError;
  final _subs = <StreamSubscription<Object?>>[];

  @override
  void initState() {
    super.initState();
    _subs
      ..add(widget.bus.on<VhrDetectResult>().listen(_onResult))
      ..add(widget.bus.on<VhrReviewed>().listen((e) => _onAnalysis(e.analysis)))
      ..add(widget.bus.on<VhrBoard>().listen(_onBoard));
    if (!Wayback.allowed(widget.site)) {
      _phase = _Phase.failed;
      _error = Wayback.notAllowed;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_start()));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    for (final t in _timers.values) {
      t.cancel();
    }
    super.dispose();
  }

  Future<void> _start() async {
    if (!await WaybackConsent.accepted()) {
      if (!mounted) return;
      final ok = await showWaybackNotice(context);
      if (!mounted) return;
      if (!ok) {
        unawaited(Navigator.of(context).maybePop());
        return;
      }
      await WaybackConsent.accept();
    }
    await _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _phase = _Phase.loading;
      _error = null;
    });
    try {
      final h = await _wb.historyFor(widget.site);
      if (!mounted) return;
      setState(() {
        _history = h;
        _phase = _Phase.ready;
        final v = h.versions;
        _after = v.isEmpty ? null : v.first.release.number;
        _before = v.length < 2 ? _after : v[1].release.number;
      });
      await _restore();
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.failed;
        _error = '$e';
      });
    }
  }

  WaybackVersion? _version(int? n) =>
      n == null ? null : _history?.versions.where((v) => v.release.number == n).firstOrNull;

  /// Las versiones elegidas, la más antigua primero (una si son la misma).
  List<WaybackVersion> get _pair {
    final b = _version(_before), a = _version(_after);
    return [?b, if (a != null && a.release.number != b?.release.number) a];
  }

  String _key(WaybackVersion v) => '${v.release.number}-$_zoom';

  /// Lado del recorte: 1 km a zoom 17 (unas 64 teselas), 0,5 km a zoom 18.
  double get _km => _zoom >= Wayback.maxZoom ? 0.5 : 1.0;

  VhrAoi get _aoi => VhrAoi.around(widget.site.lat, widget.site.lon, _km);

  /// Los recortes y recuadros ya guardados de las versiones elegidas.
  Future<void> _restore() async {
    for (final v in _pair) {
      final key = _key(v);
      if (_images.containsKey(key)) continue;
      final im = await _wb.cachedCrop(widget.site, v.release, _aoi, zoom: _zoom);
      if (im == null || !mounted) continue;
      final a = await _known(im.id);
      if (!mounted) return;
      setState(() {
        _images[key] = im;
        if (a != null) _analyses[im.id] = a;
      });
    }
  }

  void _pick(WaybackVersion v) {
    setState(() {
      if (_pickAfter) {
        _after = v.release.number;
      } else {
        _before = v.release.number;
      }
      // «Antes» es siempre la más antigua.
      final b = _version(_before), a = _version(_after);
      if (b != null && a != null && b.date.isAfter(a.date)) {
        final t = _before;
        _before = _after;
        _after = t;
      }
      _pickAfter = !_pickAfter;
      _cropError = null;
    });
    unawaited(_restore());
  }

  void _setZoom(int z) {
    if (z == _zoom) return;
    setState(() {
      _zoom = z;
      _cropError = null;
    });
    unawaited(_restore());
  }

  /// Recorta las dos versiones y pide recuadros de las que no los tienen.
  Future<void> _propose() async {
    final pair = _pair;
    if (pair.isEmpty || _cropping) return;
    setState(() {
      _cropping = true;
      _cropError = null;
    });
    try {
      for (final v in pair) {
        final key = _key(v);
        final im = _images[key] ?? await _wb.crop(widget.site, v.release, _aoi, zoom: _zoom, meta: v.meta);
        if (!mounted) return;
        setState(() => _images[key] = im);
        final known = _analyses[im.id] ?? await _known(im.id);
        if (!mounted) return;
        if (known != null) {
          setState(() => _analyses[im.id] = known);
          continue;
        }
        _ask(im);
      }
    } on Exception catch (e) {
      if (mounted) setState(() => _cropError = '$e');
    } finally {
      if (mounted) setState(() => _cropping = false);
    }
  }

  /// El análisis del centro si lo tiene; si no, el guardado con Wayback.
  Future<VhrAnalysis?> _known(String imageId) async {
    final hub = _hub;
    return (hub == null ? null : await hub.analysisFor(imageId)) ?? await _wb.analysisFor(imageId);
  }

  void _ask(VhrImage im) {
    setState(() {
      _waiting.add(im.id);
      _failed.remove(im.id);
    });
    _timers.remove(im.id)?.cancel();
    _timers[im.id] = Timer(WaybackScreen.wait, () {
      if (!mounted || !_waiting.contains(im.id)) return;
      setState(() {
        _waiting.remove(im.id);
        _failed[im.id] = 'Sin respuesta del detector.';
      });
    });
    // El recorte se anuncia al centro, que lo registra y pide los recuadros
    // (o dice que falta la clave). Sin centro, se piden directamente.
    widget.bus.publish(VhrReady(source: Wayback.source, at: _now(), image: im));
    if (_hub == null) widget.bus.publish(VhrDetectRequest(source: Wayback.source, at: _now(), image: im));
  }

  bool _ours(String imageId) => _images.values.any((i) => i.id == imageId);

  void _onResult(VhrDetectResult r) {
    if (!_ours(r.imageId)) return;
    final a = r.analysis;
    if (a != null) {
      _onAnalysis(a);
      return;
    }
    _timers.remove(r.imageId)?.cancel();
    if (!mounted) return;
    setState(() {
      _waiting.remove(r.imageId);
      _failed[r.imageId] = r.failed ?? 'El detector no devolvió recuadros.';
    });
  }

  void _onAnalysis(VhrAnalysis a) {
    if (!_ours(a.imageId)) return;
    _timers.remove(a.imageId)?.cancel();
    unawaited(_wb.saveAnalysis(a));
    if (!mounted) return;
    setState(() {
      _waiting.remove(a.imageId);
      _failed.remove(a.imageId);
      _analyses[a.imageId] = a;
    });
  }

  void _onBoard(VhrBoard b) {
    for (final im in _images.values.toList()) {
      final a = b.analyses[im.id];
      final old = _analyses[im.id];
      if (a == null) continue;
      if (old == null || a.at != old.at || a.reviewed != old.reviewed || a.boxes.length != old.boxes.length) {
        _onAnalysis(a);
      }
    }
  }

  // ───────────────────────────────────────────────────── Interfaz ──

  TextStyle get _caption => Txt.caption.copyWith(fontSize: 10.5, letterSpacing: 0);

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: Text('Wayback · ${widget.site.name}'), backgroundColor: Ui.bg),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        const _Honest(),
        const SizedBox(height: 12),
        ..._body(),
        const SizedBox(height: 16),
        Text(
          'Imágenes: ${Wayback.credit}. ${Wayback.license}: no van en exportaciones ni en informes para clientes.',
          style: _caption,
        ),
      ],
    ),
  );

  List<Widget> _body() {
    switch (_phase) {
      case _Phase.notice:
        return [Text('Falta aceptar el aviso de uso personal.', style: Txt.bodySoft)];
      case _Phase.loading:
        return [
          const Center(
            child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()),
          ),
          Text('Buscando las versiones de Esri con cambios en el sitio…', textAlign: TextAlign.center, style: Txt.bodySoft),
        ];
      case _Phase.failed:
        return [
          Text(_error ?? 'No se pudo consultar Wayback.', style: Txt.bodySoft),
          if (Wayback.allowed(widget.site)) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => unawaited(_load()),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Reintentar'),
              ),
            ),
          ],
        ];
      case _Phase.ready:
        final h = _history;
        if (h == null || h.versions.isEmpty) {
          return [Text('Esri no tiene versiones con cambios en el centro de este sitio.', style: Txt.bodySoft)];
        }
        return _ready(h);
    }
  }

  List<Widget> _ready(WaybackHistory h) {
    final b = _version(_before), a = _version(_after);
    final n = h.versions.length;
    return [
      Text(
        n == 1 ? 'Una versión con cambios en el centro del sitio' : '$n versiones con cambios en el centro del sitio',
        style: Txt.title.copyWith(fontSize: 16),
      ),
      const SizedBox(height: 2),
      Text(
        'Consultado el ${waybackDay(h.at)}; se vuelve a mirar como mucho una vez por semana. '
        'Toca una fecha para elegir el ${_pickAfter ? 'después' : 'antes'}.',
        style: _caption,
      ),
      const SizedBox(height: 10),
      SizedBox(
        height: 76,
        child: ListView.separated(
          // La más nueva a la derecha, que es donde empieza.
          reverse: true,
          scrollDirection: Axis.horizontal,
          itemCount: n,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (context, i) {
            final v = h.versions[i];
            return _VersionChip(
              key: ValueKey('wayback-v${v.release.number}'),
              version: v,
              before: v.release.number == _before,
              after: v.release.number == _after,
              onTap: () => _pick(v),
            );
          },
        ),
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          PillToggle<bool>(
            options: const [(false, 'Antes'), (true, 'Después')],
            value: _pickAfter,
            onChanged: (v) => setState(() => _pickAfter = v),
          ),
          PillToggle<int>(options: const [(17, 'Zoom 17'), (18, 'Zoom 18')], value: _zoom, onChanged: _setZoom),
        ],
      ),
      if (b != null && a != null) ...[
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: AspectRatio(
            aspectRatio: 1,
            child: BeforeAfter(
              key: ValueKey('wayback-ba:${b.release.number}:${a.release.number}:$_zoom'),
              before: _map(b),
              after: _map(a),
              beforeLabel: 'Antes · ${waybackDay(b.date)}',
              afterLabel: 'Después · ${waybackDay(a.date)}',
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(waybackLine('Antes', b), style: _caption),
        Text(waybackLine('Después', a), style: _caption),
        if (b.release.number == a.release.number)
          Text('Solo hay una versión elegida: toca otra fecha para comparar.', style: _caption),
        const SizedBox(height: 14),
        ..._proposeSection(),
      ],
    ];
  }

  Widget _map(WaybackVersion v) => TileMap(
    base: TileSource(
      id: 'wayback-${v.release.number}',
      label: 'Esri Wayback ${waybackDay(v.release.date)}',
      template: v.release.xyzTemplate,
      attribution: Wayback.credit,
      maxZoom: Wayback.maxZoom,
    ),
    lat: widget.site.lat,
    lon: widget.site.lon,
    zoom: _zoom.toDouble(),
    minZoom: Wayback.minZoom.toDouble(),
    maxZoom: Wayback.maxZoom.toDouble(),
    interactive: false,
    showAttribution: false,
  );

  List<Widget> _proposeSection() {
    final pair = _pair;
    final sides = <(String, VhrImage)>[
      for (final (k, v) in pair.indexed)
        if (_images[_key(v)] case final im?) (pair.length == 1 ? 'Imagen' : (k == 0 ? 'Antes' : 'Después'), im),
    ];
    final waiting = sides.any((s) => _waiting.contains(s.$2.id));
    final km = _km == 1.0 ? '1' : '0,5';
    return [
      FilledButton.icon(
        key: const ValueKey('wayback-propose'),
        onPressed: _cropping || waiting ? null : () => unawaited(_propose()),
        icon: const Icon(Icons.crop_free_rounded),
        label: Text(_cropping ? 'Recortando…' : (waiting ? 'Esperando los recuadros…' : 'Proponer recuadros')),
      ),
      const SizedBox(height: 4),
      Text(
        'Recorta $km × $km km alrededor del centro en las versiones elegidas y pide recuadros (cazas, aviones '
        'grandes, helicópteros, vehículos, barcos). Son propuestas de la IA: un analista las revisa.',
        style: _caption,
      ),
      if (_cropError case final e?) ...[
        const SizedBox(height: 4),
        Text(e, style: Txt.body.copyWith(fontSize: 12, color: Tone.red.fg)),
      ],
      for (final (label, im) in sides)
        if (_failed[im.id] case final f?) Text('$label: $f', style: Txt.body.copyWith(fontSize: 12, color: Tone.red.fg)),
      if (sides.isNotEmpty) ...[
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: AspectRatio(
            aspectRatio: sides.first.$2.height == 0 ? 1.0 : sides.first.$2.width / sides.first.$2.height,
            child: sides.length == 2
                ? BeforeAfter(
                    key: ValueKey('wayback-boxes:${sides[0].$2.id}:${sides[1].$2.id}'),
                    before: WaybackBoxes(image: sides[0].$2, analysis: _analyses[sides[0].$2.id]),
                    after: WaybackBoxes(image: sides[1].$2, analysis: _analyses[sides[1].$2.id]),
                    beforeLabel: 'Antes · ${waybackDay(sides[0].$2.capturedAt)}',
                    afterLabel: 'Después · ${waybackDay(sides[1].$2.capturedAt)}',
                  )
                : WaybackBoxes(image: sides.first.$2, analysis: _analyses[sides.first.$2.id]),
          ),
        ),
        const SizedBox(height: 6),
        for (final (label, im) in sides) Text(_counts(label, im), style: _caption),
        const SizedBox(height: 6),
        const _Legend(),
      ],
    ];
  }

  String _counts(String label, VhrImage im) {
    if (_waiting.contains(im.id)) return '$label: esperando los recuadros…';
    final a = _analyses[im.id];
    if (a == null) return '$label: sin recuadros todavía.';
    final c = a.counts;
    final state = a.reviewed ? 'revisado' : 'sin revisar';
    if (c.isEmpty) return '$label: ningún objeto propuesto ($state).';
    final parts = [for (final e in c.entries) '${e.value} × ${e.key.label.toLowerCase()}'];
    return '$label: ${parts.join(', ')} ($state).';
  }
}

/// Una fecha de la línea de tiempo.
class _VersionChip extends StatelessWidget {
  const _VersionChip({super.key, required this.version, required this.before, required this.after, required this.onTap});
  final WaybackVersion version;
  final bool before;
  final bool after;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final v = version;
    final tone = after ? Tone.amber : (before ? Tone.blue : null);
    final m = v.meta;
    final res = m?.resolutionM;
    final tag = before && after
        ? 'ANTES Y DESPUÉS'
        : after
        ? 'DESPUÉS'
        : before
        ? 'ANTES'
        : 'MOSAICO ${v.release.date.year}';
    final what = [if (m != null && m.provider.isNotEmpty) m.provider, if (res != null) '${waybackMeters(res)}\u00A0m'];
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 122,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: tone?.bg ?? Ui.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: tone?.fg ?? Ui.line, width: tone == null ? 1 : 2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tag,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Txt.caption.copyWith(fontSize: 9, letterSpacing: 0.4, color: tone?.fg),
            ),
            const SizedBox(height: 2),
            Text(
              v.hasCaptureDate ? waybackDay(v.date) : '¿${waybackDay(v.date)}?',
              maxLines: 1,
              style: Txt.label.copyWith(fontSize: 13),
            ),
            Text(
              what.isEmpty ? 'sin metadatos' : what.join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Txt.caption.copyWith(fontSize: 10, letterSpacing: 0),
            ),
          ],
        ),
      ),
    );
  }
}

/// La línea honesta de arriba.
class _Honest extends StatelessWidget {
  const _Honest();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: Tone.amber.bg, borderRadius: BorderRadius.circular(12)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline_rounded, size: 18, color: Tone.amber.fg),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '${Wayback.honest} Solo uso personal: no va en informes para clientes.',
            style: Txt.body.copyWith(fontSize: 12.5),
          ),
        ),
      ],
    ),
  );
}

/// Colores de los recuadros por clase.
class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 10,
    runSpacing: 4,
    children: [
      for (final c in VhrClass.values)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(width: 10, height: 10, child: ColoredBox(color: waybackBoxColor(c))),
            const SizedBox(width: 4),
            Text(c.label, style: Txt.caption.copyWith(fontSize: 10, letterSpacing: 0)),
          ],
        ),
    ],
  );
}

/// Color del recuadro de cada clase.
Color waybackBoxColor(VhrClass c) => switch (c) {
  VhrClass.fighter => const Color(0xFFFF4D4F),
  VhrClass.largeAircraft => const Color(0xFFFFB020),
  VhrClass.helicopter => const Color(0xFFB37FEB),
  VhrClass.vehicle => const Color(0xFF40A9FF),
  VhrClass.armored => const Color(0xFF73D13D),
  VhrClass.ship => const Color(0xFF36CFC9),
  VhrClass.other => const Color(0xFFD9D9D9),
};

/// Un recorte con sus recuadros encima (coordenadas 0–1). Los descartados no
/// se pintan; los confirmados, con trazo más grueso.
class WaybackBoxes extends StatelessWidget {
  const WaybackBoxes({super.key, required this.image, this.analysis});
  final VhrImage image;
  final VhrAnalysis? analysis;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      Image.file(
        File(image.path),
        fit: BoxFit.fill,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFF1C1C1C)),
      ),
      if (analysis case final a?) IgnorePointer(child: CustomPaint(painter: _BoxesPainter(a.boxes))),
    ],
  );
}

class _BoxesPainter extends CustomPainter {
  _BoxesPainter(this.boxes);
  final List<VhrBox> boxes;

  @override
  void paint(Canvas canvas, Size size) {
    for (final b in boxes) {
      if (b.status == VhrBoxStatus.rejected) continue;
      final paint = Paint()
        ..color = waybackBoxColor(b.cls)
        ..style = PaintingStyle.stroke
        ..strokeWidth = b.status == VhrBoxStatus.confirmed ? 2.5 : 1.5;
      canvas.drawRect(Rect.fromLTWH(b.x * size.width, b.y * size.height, b.w * size.width, b.h * size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_BoxesPainter old) => !identical(old.boxes, boxes);
}
