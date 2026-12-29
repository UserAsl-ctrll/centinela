import 'dart:convert';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/coords.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../../core/geo.dart';
import '../../core/geo_files.dart';
import '../../core/way_back.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'situation_widgets.dart';

/// Aspecto de cada tipo de punto marcado.
abstract final class WaypointLook {
  static Map<WaypointKind, (IconData, Color, Color, String)> get _looks => {
    WaypointKind.camp: (Icons.home_rounded, Ui.ink, Ui.onInk, 'Campamento'),
    WaypointKind.water: (Icons.water_drop_rounded, Ui.cobalt, Colors.white, 'Agua'),
    WaypointKind.vehicle: (Icons.directions_car_rounded, Ui.lime, Ui.onAccent, 'Vehículo'),
    WaypointKind.shelter: (Icons.night_shelter_rounded, Color(0xFF22A851), Colors.white, 'Refugio'),
    WaypointKind.danger: (Icons.warning_rounded, Color(0xFFE5484D), Colors.white, 'Peligro'),
    WaypointKind.home: (Icons.cottage_rounded, const Color(0xFF7A5AF8), Colors.white, 'Casa'),
    WaypointKind.meeting: (Icons.flag_rounded, const Color(0xFF0E9384), Colors.white, 'Encuentro'),
    WaypointKind.friend: (Icons.people_alt_rounded, const Color(0xFFDD2590), Colors.white, 'Amigos y familia'),
    WaypointKind.food: (Icons.restaurant_rounded, const Color(0xFFF79009), Colors.white, 'Comida'),
    WaypointKind.health: (Icons.medical_services_rounded, const Color(0xFFD92D20), Colors.white, 'Salud'),
    WaypointKind.emergency: (Icons.emergency_rounded, const Color(0xFFB42318), Colors.white, 'Emergencia'),
    WaypointKind.supplies: (Icons.inventory_2_rounded, const Color(0xFF93591F), Colors.white, 'Reservas'),
    WaypointKind.other: (Icons.place_rounded, Ui.magenta, Colors.white, 'Punto'),
  };
  static (IconData, Color, Color, String) of(WaypointKind k) => _looks[k]!;
}

/// Distancia legible: "350 m", "2,4 km".
String fmtDistance(double m) => m < 1000
    ? '${m.round()} m'
    : m < 10000
    ? '${fmt1(m / 1000)} km'
    : '${(m / 1000).round()} km';

/// Guarda un archivo donde elija la persona; false si cancela.
typedef SaveBytes = Future<bool> Function(String fileName, Uint8List bytes, String mimeType);

Future<bool> saveWithDialog(String fileName, Uint8List bytes, String mimeType) async =>
    await FilePicker.saveFile(fileName: fileName, bytes: bytes, mimeType: mimeType, dialogTitle: 'Guardar puntos') !=
    null;

Future<Uint8List?> pickPointsFile() async {
  final f = await FilePicker.pickFile(dialogTitle: 'Elige un archivo GPX, KML, KMZ o GeoJSON');
  return f?.readAsBytes();
}

/// Hacia dónde guía la brújula: el sitio elegido con «Ir aquí» o, si no hay
/// ninguno, el campamento.
Waypoint? navTarget(Blackboard b) {
  final ws = b.latest<WaypointsChanged>()?.waypoints ?? const <Waypoint>[];
  final id = b.latest<NavTargetChanged>()?.waypointId;
  return ws.where((w) => w.id == id).firstOrNull ?? ws.where((w) => w.kind == WaypointKind.camp).firstOrNull;
}

/// La brújula, solo si la lectura es reciente (publica al menos cada segundo).
HeadingChanged? freshHeading(Blackboard b, DateTime now) {
  final h = b.latest<HeadingChanged>();
  return h != null && now.difference(h.at) < const Duration(seconds: 3) ? h : null;
}

/// Distancia a la que se da por llegado: el error del GPS, con un mínimo.
double arrivedWithinM(LocationFix f) => max(15, f.accuracyM);

/// Las tres formas de dar una posición, cada una con su botón de copiar.
class CoordsBlock extends StatelessWidget {
  const CoordsBlock({super.key, required this.point});
  final GeoPoint point;

  @override
  Widget build(BuildContext context) {
    Widget row(String label, String value) => Row(
      children: [
        SizedBox(width: 64, child: Text(label, style: Txt.bodySoft.copyWith(fontSize: 12))),
        Expanded(
          child: Text(value, style: Txt.label.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
        ),
        IconButton(
          tooltip: 'Copiar $label',
          visualDensity: VisualDensity.compact,
          icon: Icon(Icons.copy_rounded, size: 17, color: Ui.inkSoft),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: value));
            ScaffoldMessenger.maybeOf(context)
                ?.showSnackBar(SnackBar(content: Text('Copiado: $value'), duration: const Duration(seconds: 2)));
          },
        ),
      ],
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
      decoration: BoxDecoration(color: Ui.bg, borderRadius: BorderRadius.circular(Ui.rInner)),
      child: Column(
        children: [
          row('Grados', Coords.decimal(point)),
          row('GMS', Coords.dms(point)),
          row('UTM', Coords.utmText(point)),
          if (Coords.mgrs(point) case final m?) row('MGRS', m),
        ],
      ),
    );
  }
}

/// Brújula y camino de vuelta, sin mapa: una flecha grande que apunta al sitio
/// guardado o deshace el camino andado, la distancia y cuánto queda. Sin
/// destino es una brújula. Enciende el sensor solo mientras se ve.
class GuideScreen extends StatefulWidget {
  const GuideScreen({
    super.key,
    required this.board,
    required this.bus,
    required this.now,
    this.pickPoints,
    this.savePoints,
  });
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  /// Para las pruebas; si no, el selector de archivos del sistema.
  final Future<Uint8List?> Function()? pickPoints;
  final SaveBytes? savePoints;

  static Future<void> open(
    BuildContext context, {
    required Blackboard board,
    required EventBus bus,
    required DateTime Function() now,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        backgroundColor: Ui.bg,
        appBar: AppBar(title: const Text('Brújula y camino de vuelta'), backgroundColor: Ui.bg),
        body: GuideScreen(board: board, bus: bus, now: now),
      ),
    ),
  );

  @override
  State<GuideScreen> createState() => _GuideScreenState();
}

class _GuideScreenState extends State<GuideScreen> with WidgetsBindingObserver {
  bool _wantsCompass = false;

  /// Deshacer el camino andado en vez de ir en línea recta a un sitio.
  bool _retrace = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _compass(true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _compass(state == AppLifecycleState.resumed);

  @override
  void dispose() {
    _compass(false);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Pide o suelta la brújula, sin pedirla dos veces.
  void _compass(bool on) {
    if (on == _wantsCompass) return;
    _wantsCompass = on;
    widget.bus.publish(CompassWanted(source: 'ui', at: widget.now(), on: on));
  }

  void _goTo(String? id) {
    setState(() => _retrace = false);
    widget.bus.publish(NavTargetChanged(source: 'ui', at: widget.now(), waypointId: id));
  }

  void _say(String text) =>
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));

  /// Puntos y camino a GPX o KML, para abrirlos en OsmAnd, Organic Maps, ATAK…
  Future<void> _export(String format) async {
    final b = widget.board;
    final points = b.latest<WaypointsChanged>()?.waypoints ?? const <Waypoint>[];
    final track = b.latest<TrackChanged>()?.points ?? const <GeoPoint>[];
    final text = format == 'kml'
        ? GeoFiles.kml(points, track: track)
        : GeoFiles.gpx(points, track: track, now: widget.now());
    final t = widget.now();
    final name =
        'centinela_${t.year}${t.month.toString().padLeft(2, '0')}${t.day.toString().padLeft(2, '0')}.$format';
    final mime = format == 'kml' ? 'application/vnd.google-earth.kml+xml' : 'application/gpx+xml';
    try {
      final saved = await (widget.savePoints ?? saveWithDialog)(name, Uint8List.fromList(utf8.encode(text)), mime);
      if (saved && mounted) _say('Guardado $name: ${points.length} puntos${track.length > 1 ? ' y el camino' : ''}.');
    } on Object {
      if (mounted) _say('No se pudo guardar el archivo.');
    }
  }

  /// Puntos de un GPX, KML, KMZ o GeoJSON de otra app (o de otro Centinela).
  Future<void> _import() async {
    final Uint8List? bytes;
    try {
      bytes = await (widget.pickPoints ?? pickPointsFile)();
    } on Object {
      if (mounted) _say('No se pudo abrir el archivo.');
      return;
    }
    if (bytes == null) return;
    var data = bytes;
    // KMZ = un KML dentro de un zip.
    if (bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
      try {
        final kml = ZipDecoder().decodeBytes(bytes).files.where((f) => f.name.toLowerCase().endsWith('.kml')).first;
        data = kml.content;
      } on Object {
        if (mounted) _say('El KMZ no trae ningún KML dentro.');
        return;
      }
    }
    final List<GeoMark> found;
    try {
      found = GeoFiles.readPoints(utf8.decode(data, allowMalformed: true));
    } on FormatException catch (e) {
      if (mounted) _say(e.message);
      return;
    }
    const most = 500;
    for (final p in found.take(most)) {
      widget.bus.publish(MarkWaypoint(source: 'ui', at: widget.now(), kind: p.kind, name: p.name, point: p.point, note: p.note));
    }
    if (!mounted) return;
    _say(
      found.isEmpty
          ? 'El archivo no tiene puntos (las rutas y caminos no se importan).'
          : 'Importados ${min(found.length, most)} puntos${found.length > most ? ' (de ${found.length})' : ''}.',
    );
  }

  /// Guardar un sitio: donde estás, o unas coordenadas que te den.
  Future<void> _mark(LocationFix? fix) async {
    final r = await showModalBottomSheet<_Marked>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _MarkSheet(here: fix?.point),
    );
    if (r == null) return;
    final id = Waypoint.newId(widget.now());
    widget.bus.publish(
      MarkWaypoint(source: 'ui', at: widget.now(), kind: r.kind, name: r.name, point: r.point, id: id),
    );
    if (r.go) _goTo(id);
  }

  Future<void> _newTrack() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Empezar un camino nuevo?'),
        content: const Text('Se borra el camino grabado: no podrás deshacerlo.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Borrar y empezar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _retrace = false);
    widget.bus.publish(ClearTrack(source: 'ui', at: widget.now()));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: widget.board, builder: (context, _) => _page());

  Widget _page() {
    final board = widget.board;
    final target = navTarget(board);
    final fix = board.latest<LocationFix>();
    final h = freshHeading(board, widget.now());
    final compassOk = h != null && !h.needsCalibration;
    final track = board.latest<TrackChanged>();
    final canRetrace = (track?.points.length ?? 0) > 1;
    final step = _retrace && fix != null && canRetrace ? WayBack.next(track!.points, fix.point) : null;

    final GeoPoint? to = _retrace ? step?.next : target?.point;
    final double? distance;
    final double? bearing;
    if (to != null && fix != null) {
      distance = step == null || step.off ? Geo.distanceM(fix.point, to) : step.leftM;
      bearing = Geo.bearingDeg(fix.point, to);
    } else {
      distance = null;
      bearing = null;
    }
    final arrived = step != null ? step.arrived : distance != null && distance <= arrivedWithinM(fix!);
    // Con brújula, la flecha es relativa al móvil (arriba = de frente).
    // Sin ella, apunta con el norte arriba y hay que orientarse con otra cosa.
    final turn = bearing != null && compassOk ? Geo.turnDeg(h.deg, bearing) : null;
    final aligned = turn != null && turn.abs() <= 10;

    final title = _retrace ? 'Volver por donde viniste' : target?.name ?? 'Brújula';
    final String subtitle;
    if (!_retrace && target == null) {
      subtitle = 'Guarda un sitio y pulsa «Ir aquí» para que te guíe.';
    } else if (fix == null) {
      subtitle = 'Esperando al GPS para calcular la dirección…';
    } else if (arrived) {
      subtitle = _retrace ? 'Has vuelto al principio del camino.' : 'Has llegado (a menos de ${fmtDistance(arrivedWithinM(fix))}).';
    } else if (step != null && step.off) {
      subtitle = 'Te has salido del camino: primero, vuelve a él.';
    } else {
      final minutes = Geo.walkMinutes(distance!);
      subtitle = 'Rumbo ${bearing!.round()}° (${Geo.compass(bearing)}) · ≈ ${fmtDuration(minutes)} andando';
    }
    final (icon, bg, fg, _) = _retrace
        ? (Icons.u_turn_left_rounded, Ui.ink, Ui.onInk, '')
        : target == null
        ? (Icons.explore_rounded, Ui.ink, Ui.onInk, '')
        : WaypointLook.of(target.kind);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              IconSquare(icon: icon, color: bg, iconColor: fg, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Txt.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                    Text(subtitle, style: Txt.bodySoft),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SurfaceCard(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
          child: Column(
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: CustomPaint(
                    painter: _DialPainter(
                      // La rosa gira para que su N señale el norte real.
                      northDeg: compassOk ? -h.deg : 0,
                      arrowDeg: arrived ? null : (turn ?? bearing),
                      aligned: aligned,
                      ink: Ui.ink,
                      faint: Ui.inkFaint,
                      line: Ui.line,
                      north: Tone.red.fg,
                      good: Ui.lime,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (arrived)
                Icon(Icons.flag_rounded, size: 48, color: Tone.green.fg)
              else if (distance != null)
                BigNumber(value: fmtDistance(distance).split(' ').first, unit: fmtDistance(distance).split(' ').last),
              const SizedBox(height: 10),
              _hint(h, turn, arrived, bearing),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_retrace)
          OutlinedButton(
            style: _wide,
            onPressed: () => setState(() => _retrace = false),
            child: const Text('Dejar de guiar'),
          )
        else if (target != null && target.kind != WaypointKind.camp)
          OutlinedButton(style: _wide, onPressed: () => _goTo(null), child: const Text('Dejar de guiar')),
        const SizedBox(height: 8),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: () => _mark(fix),
          icon: const Icon(Icons.add_location_alt_outlined),
          label: const Text('Guardar un sitio'),
        ),
        const BlockTitle('El camino andado'),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                canRetrace
                    ? 'Llevas ${fmtDistance(track!.lengthM)} grabados. La flecha puede llevarte de vuelta por el mismo sitio.'
                    : 'Aún no hay camino grabado. Se graba solo al andar, también con la pantalla apagada.',
                style: Txt.body.copyWith(fontSize: 15),
              ),
              if (canRetrace) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    if (!_retrace)
                      OutlinedButton.icon(
                        onPressed: () => setState(() => _retrace = true),
                        icon: const Icon(Icons.u_turn_left_rounded),
                        label: const Text('Volver por donde vine'),
                      ),
                    TextButton(onPressed: _newTrack, child: const Text('Empezar un camino nuevo')),
                  ],
                ),
              ],
            ],
          ),
        ),
        const BlockTitle('Tus sitios'),
        ..._points(target, fix),
        const BlockTitle('Para otra app de mapas'),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Los sitios y el camino se pueden abrir en otra app de mapas, y al revés.', style: Txt.body),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  TextButton(onPressed: _import, child: const Text('Importar GPX, KML o GeoJSON')),
                  TextButton(onPressed: () => _export('gpx'), child: const Text('Exportar GPX')),
                  TextButton(onPressed: () => _export('kml'), child: const Text('Exportar KML')),
                ],
              ),
            ],
          ),
        ),
        if (fix != null) ...[
          const BlockTitle('Dónde estás'),
          CoordsBlock(point: fix.point),
          const SizedBox(height: 6),
          Text(
            'Con un error de ${fix.accuracyM.round()} m'
            '${fix.altitudeM == null ? '' : ', a ${fix.altitudeM!.round()} m de altitud'}.',
            style: Txt.bodySoft,
          ),
        ],
      ],
    );
  }

  static final _wide = OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52));

  /// Lo guardado, de lo más cerca a lo más lejos.
  List<Widget> _points(Waypoint? target, LocationFix? fix) {
    final all = [...?widget.board.latest<WaypointsChanged>()?.waypoints];
    if (all.isEmpty) return const [BlockNote('Aún no has guardado ninguno: el coche, el campamento, una fuente…')];
    if (fix != null) {
      all.sort((a, b) => Geo.distanceM(fix.point, a.point).compareTo(Geo.distanceM(fix.point, b.point)));
    }
    return [
      SurfaceCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Column(
          children: [
            for (final w in all)
              _PointRow(
                w: w,
                fix: fix,
                target: !_retrace && w.id == target?.id,
                onGo: () => _goTo(w.id),
                onRemove: () => widget.bus.publish(RemoveWaypoint(source: 'ui', at: widget.now(), id: w.id)),
              ),
          ],
        ),
      ),
    ];
  }

  Widget _hint(HeadingChanged? h, double? turn, bool arrived, double? bearing) {
    final (Tone, IconData, String) hint;
    if (arrived) {
      hint = (Tone.green, Icons.check_rounded, 'Estás en el punto');
    } else if (h == null) {
      hint = (
        Tone.amber,
        Icons.explore_off_outlined,
        bearing == null ? 'Sin brújula en este móvil' : 'Sin brújula: la flecha va con el norte arriba',
      );
    } else if (h.needsCalibration) {
      hint = (Tone.amber, Icons.screen_rotation_rounded, 'Brújula imprecisa: mueve el móvil en un 8');
    } else if (turn == null) {
      hint = (Tone.neutral, Icons.explore_outlined, 'Miras al ${Geo.compass(h.deg)} (${h.deg.round()}°)');
    } else {
      final t = turn.round();
      hint = t.abs() <= 10
          ? (Tone.green, Icons.straight_rounded, 'De frente: sigue recto')
          : t.abs() >= 160
          ? (Tone.amber, Icons.u_turn_left_rounded, 'Date la vuelta')
          : t > 0
          ? (Tone.neutral, Icons.turn_right_rounded, 'Gira $t° a la derecha')
          : (Tone.neutral, Icons.turn_left_rounded, 'Gira ${-t}° a la izquierda');
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
      decoration: BoxDecoration(color: hint.$1.bg, borderRadius: BorderRadius.circular(10)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(hint.$2, size: 18, color: hint.$1.fg),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              hint.$3,
              style: Txt.label.copyWith(fontSize: 14, color: hint.$1.fg, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// Esfera de brújula: rosa con el norte en rojo y una flecha gorda al destino.
class _DialPainter extends CustomPainter {
  _DialPainter({
    required this.northDeg,
    required this.arrowDeg,
    required this.aligned,
    required this.ink,
    required this.faint,
    required this.line,
    required this.north,
    required this.good,
  });
  final double northDeg;
  final double? arrowDeg;
  final bool aligned;
  final Color ink, faint, line, north, good;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 4;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = line,
    );
    // Marcas cada 10°, más largas cada 30°, y las letras cardinales.
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(northDeg * pi / 180);
    for (var d = 0; d < 360; d += 10) {
      final long = d % 30 == 0;
      final a = d * pi / 180;
      final p1 = Offset(sin(a), -cos(a)) * r;
      final p2 = Offset(sin(a), -cos(a)) * (r - (long ? 14 : 7));
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = d == 0 ? north : faint
          ..strokeWidth = long ? 2 : 1,
      );
    }
    for (final (d, label) in const [(0, 'N'), (90, 'E'), (180, 'S'), (270, 'O')]) {
      final a = d * pi / 180;
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: Txt.label.copyWith(fontSize: 15, fontWeight: FontWeight.w700, color: d == 0 ? north : ink),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final at = Offset(sin(a), -cos(a)) * (r - 30);
      canvas.save();
      canvas.translate(at.dx, at.dy);
      canvas.rotate(-northDeg * pi / 180); // las letras, siempre derechas
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
    }
    canvas.restore();

    final arrow = arrowDeg;
    if (arrow == null) return;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(arrow * pi / 180);
    final len = r - 48;
    final path = Path()
      ..moveTo(0, -len)
      ..lineTo(len * 0.42, len * 0.55)
      ..lineTo(0, len * 0.28)
      ..lineTo(-len * 0.42, len * 0.55)
      ..close();
    canvas.drawPath(path, Paint()..color = aligned ? good : ink);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.northDeg != northDeg || old.arrowDeg != arrowDeg || old.aligned != aligned || old.ink != ink;
}

/// Un sitio por guardar.
class _Marked {
  const _Marked({required this.point, required this.kind, required this.name, required this.go});
  final GeoPoint point;
  final WaypointKind kind;
  final String name;
  final bool go;
}

class _MarkSheet extends StatefulWidget {
  const _MarkSheet({required this.here});
  final GeoPoint? here;

  @override
  State<_MarkSheet> createState() => _MarkSheetState();
}

class _MarkSheetState extends State<_MarkSheet> {
  final _name = TextEditingController();
  final _coords = TextEditingController();
  var _kind = WaypointKind.camp;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _coords.dispose();
    super.dispose();
  }

  void _save({required bool go}) {
    final typed = _coords.text.trim();
    final point = typed.isEmpty ? widget.here : Coords.parse(typed);
    if (point == null) {
      setState(
        () => _error = typed.isEmpty
            ? 'Aún no hay GPS: escribe unas coordenadas o espera un momento.'
            : 'No entiendo esas coordenadas. Prueba «36.81, -2.12» o UTM «30S 578189 4074409».',
      );
      return;
    }
    Navigator.pop(context, _Marked(point: point, kind: _kind, name: _name.text.trim(), go: go));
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
    padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Guardar un sitio', style: Txt.title),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final k in WaypointKind.values)
                ChoiceChip(
                  avatar: Icon(WaypointLook.of(k).$1, size: 16),
                  label: Text(WaypointLook.of(k).$4),
                  selected: _kind == k,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _kind = k),
                ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(key: const Key('sitio-nombre'), controller: _name, style: Txt.body, decoration: _field('Nombre (opcional)')),
          const SizedBox(height: 10),
          TextField(
            key: const Key('sitio-coordenadas'),
            controller: _coords,
            style: Txt.body,
            decoration: _field(widget.here == null ? 'Coordenadas' : 'Coordenadas (vacío: donde estás)'),
          ),
          if (_error case final e?) ...[
            const SizedBox(height: 8),
            Text(e, style: Txt.body.copyWith(color: Tone.red.fg)),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilledButton(onPressed: () => _save(go: false), child: const Text('Guardar')),
              OutlinedButton(onPressed: () => _save(go: true), child: const Text('Guardar e ir')),
            ],
          ),
        ],
      ),
    ),
  );
}

class _PointRow extends StatelessWidget {
  const _PointRow({required this.w, required this.fix, required this.target, required this.onGo, required this.onRemove});
  final Waypoint w;
  final LocationFix? fix;
  final bool target;
  final VoidCallback onGo;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final (icon, bg, fg, label) = WaypointLook.of(w.kind);
    final f = fix;
    final where = f == null
        ? label
        : '${fmtDistance(Geo.distanceM(f.point, w.point))} al ${Geo.compass(Geo.bearingDeg(f.point, w.point))}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          IconSquare(icon: icon, color: bg, iconColor: fg, size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(w.name, style: Txt.label.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
                Text(target ? '$where. Te guía ahora.' : where, style: Txt.bodySoft),
              ],
            ),
          ),
          if (!target) TextButton(onPressed: onGo, child: const Text('Ir aquí')),
          IconButton(
            tooltip: 'Borrar ${w.name}',
            onPressed: onRemove,
            icon: Icon(Icons.delete_outline_rounded, size: 20, color: Ui.inkSoft),
          ),
        ],
      ),
    );
  }
}
