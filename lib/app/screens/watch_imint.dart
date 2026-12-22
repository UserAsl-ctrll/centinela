import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/imagery.dart';
import '../../core/imint.dart';
import '../../core/imint_explain.dart';
import '../../core/imint_report.dart';
import '../../core/vhr.dart';
import '../map/tile_map.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'imint_reports.dart';
import 'imint_zones.dart';
import 'vhr_image.dart' show VhrBoxesPainter;
import 'vhr_shared.dart';
import 'vhr_site.dart';
import 'world_home.dart' show openSource;
import 'world_map_screen.dart';

// Vigía por satélite: la tarjeta (centro de inteligencia y Mundo), la
// pantalla con el mapa de los sitios y la ficha de cada sitio, con lo medido,
// antes y después, y lo que la IA cree ver. Todo se lee del ImintBoard de la
// pizarra; la pantalla publica ImintAsk, y la ficha, además, la zona activa
// y la alta resolución (vhr_site.dart). Desde el mapa se añaden sitios
// propios (imint_zones.dart) y se abren los informes (imint_reports.dart).

/// Lo que se ve y lo que no a 10 m, dicho siempre igual.
const imintHonest =
    'A 10\u00A0m no se ven tanques sueltos ni tropas: sí parques de vehículos que se llenan o se vacían, desbroces, '
    'caminos y obras. La intención no se ve desde el espacio.';

/// Días que cuenta un cambio para el color de su sitio.
const imintRecentDays = 30;

Tone imintLevelTone(ChangeLevel l) => switch (l) {
  ChangeLevel.warning => Tone.red,
  ChangeLevel.watch => Tone.amber,
  ChangeLevel.info => Tone.blue,
};

/// Cómo está un sitio, para el color de su marca en el mapa.
enum SiteLook {
  alert('Con cambio importante', Tone.red),
  watch('Vigilar', Tone.amber),
  quiet('Sin cambios', Tone.green),
  noData('Sin datos', Tone.neutral);

  const SiteLook(this.label, this.tone);
  final String label;
  final Tone tone;

  /// El peor cambio del sitio en los últimos [imintRecentDays] días; sin
  /// cambios, si ya hay alguna pasada medida.
  static SiteLook of(ImintBoard b, ImintSite s, DateTime now) {
    final since = now.subtract(const Duration(days: imintRecentDays));
    var worst = -1;
    for (final c in b.changes) {
      if (c.siteId == s.id && c.at.isAfter(since) && c.level.index > worst) worst = c.level.index;
    }
    if (worst == ChangeLevel.warning.index) return SiteLook.alert;
    if (worst == ChangeLevel.watch.index) return SiteLook.watch;
    final st = b.status[s.id];
    if (st == null || (st.lastS1 == null && st.lastS2 == null)) return SiteLook.noData;
    return SiteLook.quiet;
  }
}

String _d(DateTime t) {
  final l = t.toLocal();
  return '${l.day}/${l.month}/${l.year}';
}

String _dm(DateTime t) {
  final l = t.toLocal();
  return '${l.day}/${l.month}';
}

/// «hace 7 h», «hace 2 días» (con espacio duro: la cifra no se separa de su unidad).
String _ago(DateTime at, DateTime now) {
  final m = now.difference(at).inMinutes;
  if (m < 60) return 'hace ${m < 1 ? 1 : m}\u00A0min';
  final h = m ~/ 60;
  return h < 48 ? 'hace $h\u00A0h' : 'hace ${h ~/ 24}\u00A0días';
}

String _ha(double v) => v >= 10 || v == v.roundToDouble() ? '${v.round()} ha' : '${fmt1(v)} ha';

/// «5», «2,5»: sin decimales si no hacen falta.
String _num(double v) => v == v.roundToDouble() ? '${v.round()}' : fmt1(v);

String _pct(double v) => '${(v * 100).round()} %';

/// La última pasada medida de todo el tablero y de qué sensor.
(DateTime, ImintSensor)? _lastPass(Iterable<SiteStatus> status) {
  (DateTime, ImintSensor)? best;
  for (final st in status) {
    for (final (t, s) in [(st.lastS1, ImintSensor.s1), (st.lastS2, ImintSensor.s2)]) {
      if (t != null && (best == null || t.isAfter(best.$1))) best = (t, s);
    }
  }
  return best;
}

String _sensorShort(ImintSensor s) => s == ImintSensor.s1 ? 'radar' : 'óptico';

/// Nivel de un cambio: punto de color y texto en tinta (se lee bien en
/// claro y en oscuro).
class _LevelPill extends StatelessWidget {
  const _LevelPill(this.level);
  final ChangeLevel level;

  @override
  Widget build(BuildContext context) {
    final tone = imintLevelTone(level);
    return Container(
      padding: const EdgeInsets.fromLTRB(7, 3, 9, 3),
      decoration: BoxDecoration(color: tone.bg, borderRadius: BorderRadius.circular(99)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: tone.fg, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(level.label, style: Txt.label.copyWith(fontSize: 11, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

Widget _dot(Color c, {double size = 9}) => Container(
  width: size,
  height: size,
  decoration: BoxDecoration(color: c, shape: BoxShape.circle),
);

Widget _section(String t) => Padding(
  padding: const EdgeInsets.only(top: 22, bottom: 8),
  child: Text(t, style: Txt.caption),
);

// ─────────────────────────────────────────────────────────────── Tarjeta ──

/// Tarjeta del vigía por satélite para el centro de inteligencia y Mundo.
class ImintCard extends StatelessWidget {
  const ImintCard({super.key, required this.board, required this.now, this.onOpen});

  /// El tablero de la pizarra; null mientras el vigía da su primera vuelta.
  final ImintBoard? board;
  final DateTime now;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final b = board;
    if (b == null) {
      return SurfaceCard(
        onTap: onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const CardHeader(
              tag: TagPill(icon: Icons.satellite_alt_outlined, label: 'Vigía por satélite', tone: Tone.neutral),
            ),
            const SizedBox(height: 10),
            Text(
              'El vigía por satélite está empezando: en su primera vuelta mide los sitios de la frontera con Rusia.',
              style: Txt.bodySoft,
            ),
          ],
        ),
      );
    }
    final week = now.subtract(const Duration(days: 7));
    final names = {for (final s in b.sites) s.id: s.name};
    final recent = b.changes.where((c) => c.at.isAfter(week) && c.level != ChangeLevel.info).toList()
      ..sort((a, c) => a.level != c.level ? c.level.index - a.level.index : c.at.compareTo(a.at));
    final watched = b.status.values.where((s) => s.lastS1 != null || s.lastS2 != null).length;
    final last = _lastPass(b.status.values);
    final capped = b.budgetToday > 0 && b.usedToday >= b.budgetToday;
    final warn = b.note ?? (capped ? 'Tope de datos de hoy alcanzado (${fmtBytes(b.budgetToday)}): sigue mañana.' : null);
    final tone = recent.isEmpty ? (watched == 0 ? Tone.neutral : Tone.green) : imintLevelTone(recent.first.level);
    return SurfaceCard(
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: TagPill(icon: Icons.satellite_alt_outlined, label: 'Vigía por satélite', tone: tone),
            trailing: recent.isEmpty ? 'Sin cambios' : '${recent.length} en 7 días',
          ),
          const SizedBox(height: 10),
          Text(
            '${b.sites.length} sitios vigilados en las dos orillas de la frontera con Rusia'
            '${watched < b.sites.length ? ' ($watched ya medidos)' : ''}.',
            style: Txt.body.copyWith(fontSize: 13),
          ),
          const SizedBox(height: 10),
          if (recent.isEmpty)
            Text('Sin cambios importantes en los últimos 7 días.', style: Txt.bodySoft.copyWith(fontSize: 13))
          else
            for (final c in recent.take(3)) ...[
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          names[c.siteId] ?? c.siteId,
                          style: Txt.label.copyWith(fontSize: 14),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 1),
                        Text(
                          '${c.kind.label} · ${_ago(c.at, now)}',
                          style: Txt.bodySoft.copyWith(fontSize: 12),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _LevelPill(c.level),
                ],
              ),
              const SizedBox(height: 8),
            ],
          if (recent.length > 3) Text('y ${recent.length - 3} más', style: Txt.caption.copyWith(fontSize: 11)),
          const SizedBox(height: 6),
          Text(
            last == null
                ? 'Aún sin pasadas medidas.'
                : 'Última pasada: ${_ago(last.$1, now)} (${_sensorShort(last.$2)}).',
            style: Txt.caption.copyWith(fontSize: 11),
          ),
          if (warn != null) ...[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.data_usage_rounded, size: 15, color: Tone.amber.fg),
                const SizedBox(width: 6),
                Expanded(child: Text(warn, style: Txt.body.copyWith(fontSize: 12))),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Text('Ver el vigía por satélite', style: Txt.label.copyWith(fontSize: 12, color: Tone.blue.fg)),
        ],
      ),
    );
  }
}

// ───────────────────────────────────────────────────────────── Pantalla ──

/// El vigía por satélite: mapa de los sitios por estado, filtros por lado y
/// zona, cambios recientes, sitios por zona y el gasto de datos de hoy.
class ImintScreen extends StatefulWidget {
  const ImintScreen({super.key, required this.board, required this.bus, required this.now});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  static Future<void> open(
    BuildContext context, {
    required Blackboard board,
    required EventBus bus,
    required DateTime Function() now,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => ImintScreen(board: board, bus: bus, now: now)),
  );

  @override
  State<ImintScreen> createState() => _ImintScreenState();
}

class _ImintScreenState extends State<ImintScreen> {
  ImintSide? _side;
  ImintZone? _zone;

  /// Centro del mapa: el del encuadre y, si se movió, el último (con la
  /// clave del mapa en que se movió).
  (double, double) _fitCenter = (60.0, 30.0);
  (double, double)? _moved;
  String? _movedKey;

  static const _mapHeight = 300.0;

  String get _mapKey => 'imint-map:${_side?.name}:${_zone?.name}';

  (double, double) get _center => _movedKey == _mapKey ? (_moved ?? _fitCenter) : _fitCenter;

  void _addSite(ImintBoard b, double lat, double lon) =>
      unawaited(addImintUserSite(context, imint: b, bus: widget.bus, now: widget.now, lat: lat, lon: lon));

  void _openSite(ImintSite s) =>
      ImintSiteScreen.open(context, board: widget.board, bus: widget.bus, now: widget.now, siteId: s.id);

  /// Centro y zoom para que quepan todos los sitios.
  static (double, double, double) _fit(List<ImintSite> sites, double w, double h) {
    if (sites.isEmpty) return (60, 30, 3.5);
    var x0 = 1.0, x1 = 0.0, y0 = 1.0, y1 = 0.0;
    for (final s in sites) {
      final (x, y) = WebMercator.norm(s.lat, s.lon);
      x0 = math.min(x0, x);
      x1 = math.max(x1, x);
      y0 = math.min(y0, y);
      y1 = math.max(y1, y);
    }
    final (lat, lon) = WebMercator.point((x0 + x1) / 2, (y0 + y1) / 2);
    // Un margen para que las marcas no queden en el borde.
    final dx = math.max(x1 - x0, 1e-4) * 1.3 + 4 / 256;
    final dy = math.max(y1 - y0, 1e-4) * 1.3 + 4 / 256;
    final z = math.min(math.log(w / (256 * dx)), math.log(h / (256 * dy))) / math.ln2;
    return (lat, lon, z.clamp(3.0, 10.0).toDouble());
  }

  Widget _chip(Key key, String label, bool on, VoidCallback tap) => Padding(
    padding: const EdgeInsets.only(right: 6),
    child: ChoiceChip(key: key, label: Text(label), selected: on, showCheckmark: false, onSelected: (_) => tap()),
  );

  Widget _filters(ImintBoard b) {
    final zones = {
      for (final s in b.sites)
        if (_side == null || s.side == _side) s.zone,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _chip(const ValueKey('side:all'), 'Todos los lados', _side == null, () => setState(() => _side = null)),
              for (final s in ImintSide.values)
                _chip(
                  ValueKey('side:${s.name}'),
                  s.label,
                  _side == s,
                  () => setState(() {
                    _side = _side == s ? null : s;
                    if (_zone != null && !b.sites.any((x) => x.zone == _zone && (_side == null || x.side == _side))) {
                      _zone = null;
                    }
                  }),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _chip(const ValueKey('zone:all'), 'Todas las zonas', _zone == null, () => setState(() => _zone = null)),
              for (final z in ImintZone.values)
                if (zones.contains(z))
                  _chip(ValueKey('zone:${z.name}'), z.label, _zone == z, () => setState(() => _zone = _zone == z ? null : z)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _map(ImintBoard b, List<ImintSite> sites, DateTime t) {
    // Las de más peso, encima.
    final order = [...sites]..sort((a, c) => SiteLook.of(b, c, t).index - SiteLook.of(b, a, t).index);
    return ClipRRect(
      borderRadius: BorderRadius.circular(Ui.rInner),
      child: SizedBox(
        height: _mapHeight,
        child: LayoutBuilder(
          builder: (context, box) {
            final (lat, lon, zoom) = _fit(sites, box.maxWidth, _mapHeight);
            _fitCenter = (lat, lon);
            return TileMap(
              key: ValueKey(_mapKey),
              base: EoxCloudless.current,
              lat: lat,
              lon: lon,
              zoom: zoom,
              maxZoom: 14,
              onLongPress: (la, lo) => _addSite(b, la, lo),
              onMoved: (la, lo, _) {
                _moved = (la, lo);
                _movedKey = _mapKey;
              },
              markers: [
                for (final s in order)
                  MapMarker(
                    lat: s.lat,
                    lon: s.lon,
                    label: s.name,
                    color: SiteLook.of(b, s, t).tone.fg,
                    onTap: () => _openSite(s),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _legend(ImintBoard b, List<ImintSite> sites, DateTime t) {
    final count = <SiteLook, int>{};
    for (final s in sites) {
      final l = SiteLook.of(b, s, t);
      count[l] = (count[l] ?? 0) + 1;
    }
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      children: [
        for (final l in SiteLook.values)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _dot(l.tone.fg),
              const SizedBox(width: 5),
              Flexible(
                child: Text('${l.label} (${count[l] ?? 0})', style: Txt.caption.copyWith(fontSize: 11, letterSpacing: 0)),
              ),
            ],
          ),
      ],
    );
  }

  Widget _data(ImintBoard b) {
    final cap = b.budgetToday;
    final frac = cap <= 0 ? 0.0 : b.usedToday / cap;
    final tone = frac >= 1 ? Tone.red : (frac >= 0.8 ? Tone.amber : Tone.green);
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Datos de hoy', style: Txt.label)),
              Text(
                cap > 0 ? '${fmtBytes(b.usedToday)} de ${fmtBytes(cap)}' : fmtBytes(b.usedToday),
                style: Txt.label.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ToneBar(value: frac, tone: tone, height: 8),
          if (b.note case final n?) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded, size: 15, color: Tone.amber.fg),
                const SizedBox(width: 6),
                Expanded(child: Text(n, style: Txt.body.copyWith(fontSize: 12))),
              ],
            ),
          ] else if (frac >= 1) ...[
            const SizedBox(height: 8),
            Text('Tope de hoy alcanzado: sigue mañana.', style: Txt.body.copyWith(fontSize: 12)),
          ],
          const SizedBox(height: 6),
          Text(
            'Sin pasadas nuevas no gasta nada: primero mira el catálogo, que pesa poco.',
            style: Txt.bodySoft.copyWith(fontSize: 11),
          ),
        ],
      ),
    );
  }

  List<Widget> _content(ImintBoard b, DateTime t) {
    final sites = b.sites
        .where((s) => (_side == null || s.side == _side) && (_zone == null || s.zone == _zone))
        .toList();
    final ids = {for (final s in sites) s.id};
    final byId = {for (final s in b.sites) s.id: s};
    final changes = b.changes.where((c) => ids.contains(c.siteId)).toList();
    return [
      Text(
        'Mide solo, desde este móvil, cada pasada nueva de Sentinel-1 (radar) y Sentinel-2 (óptico) sobre sitios '
        'públicos de las dos orillas de la frontera con Rusia, y avisa de los cambios que duran.',
        style: Txt.bodySoft.copyWith(fontSize: 12),
      ),
      const SizedBox(height: 12),
      _filters(b),
      const SizedBox(height: 12),
      _map(b, sites, t),
      const SizedBox(height: 8),
      _legend(b, sites, t),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          OutlinedButton.icon(
            key: const ValueKey('imint-zones'),
            onPressed: () => ImintZonesScreen.open(context, board: widget.board, bus: widget.bus, now: widget.now),
            icon: const Icon(Icons.track_changes_rounded, size: 18),
            label: Text(b.active.isEmpty ? 'Zonas activas' : 'Zonas activas · ${b.active.length}'),
          ),
          OutlinedButton.icon(
            key: const ValueKey('imint-reports'),
            onPressed: () => ImintReportsScreen.open(context, board: widget.board, bus: widget.bus, now: widget.now),
            icon: const Icon(Icons.summarize_outlined, size: 18),
            label: const Text('Informes'),
          ),
          OutlinedButton.icon(
            key: const ValueKey('imint-here'),
            onPressed: () => _addSite(b, _center.$1, _center.$2),
            icon: const Icon(Icons.add_location_alt_outlined, size: 18),
            label: const Text('Vigilar aquí'),
          ),
        ],
      ),
      const SizedBox(height: 6),
      Text(
        'Mantén pulsado el mapa, o usa «Vigilar aquí» en su centro, para vigilar un sitio propio (solo a 10\u00A0m).',
        style: Txt.caption.copyWith(fontSize: 10.5, letterSpacing: 0),
      ),
      const SizedBox(height: 12),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.visibility_outlined, size: 16, color: Ui.inkSoft),
          const SizedBox(width: 8),
          Expanded(child: Text(imintHonest, style: Txt.body.copyWith(fontSize: 12))),
        ],
      ),
      const SizedBox(height: 12),
      _data(b),
      _section('Cambios recientes'),
      if (changes.isEmpty)
        Text('Sin cambios en estos sitios en los últimos 60 días.', style: Txt.bodySoft.copyWith(fontSize: 13)),
      for (final c in changes.take(40))
        _ChangeTile(
          change: c,
          site: byId[c.siteId],
          now: t,
          onTap: byId[c.siteId] == null ? null : () => _openSite(byId[c.siteId]!),
        ),
      for (final z in ImintZone.values)
        if (sites.where((s) => s.zone == z).toList() case final list when list.isNotEmpty) ...[
          _section('${z.label.toUpperCase()} · ${list.length}'),
          SurfaceCard(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                for (final s in list..sort((a, c) => a.priority != c.priority ? a.priority - c.priority : a.name.compareTo(c.name)))
                  _SiteRow(site: s, look: SiteLook.of(b, s, t), status: b.status[s.id], now: t, onTap: () => _openSite(s)),
              ],
            ),
          ),
        ],
      const SizedBox(height: 16),
      Text(
        'Imágenes: Copernicus Sentinel (UE/ESA) servidas por Microsoft Planetary Computer, sin cuenta. Mapa: '
        '${EoxCloudless.attribution(2025)} · ${EoxCloudless.licence}.',
        style: Txt.caption.copyWith(fontSize: 10, letterSpacing: 0),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: const Text('Vigía por satélite'), backgroundColor: Ui.bg),
    body: ListenableBuilder(
      listenable: widget.board,
      builder: (context, _) {
        final b = widget.board.latest<ImintBoard>();
        final t = widget.now();
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: b == null
              ? [
                  const SizedBox(height: 12),
                  ImintCard(board: null, now: t),
                  const SizedBox(height: 16),
                  Text(imintHonest, style: Txt.bodySoft.copyWith(fontSize: 12)),
                ]
              : _content(b, t),
        );
      },
    ),
  );
}

class _ChangeTile extends StatelessWidget {
  const _ChangeTile({required this.change, required this.site, required this.now, this.onTap});
  final SiteChange change;
  final ImintSite? site;
  final DateTime now;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = change;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Ui.rInner),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 4,
              height: 54,
              margin: const EdgeInsets.only(right: 10, top: 2),
              decoration: BoxDecoration(color: imintLevelTone(c.level).fg, borderRadius: BorderRadius.circular(2)),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          '${site?.name ?? c.siteId} · ${c.kind.label}',
                          style: Txt.label.copyWith(fontSize: 14),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _LevelPill(c.level),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(c.summary, style: Txt.body.copyWith(fontSize: 12), maxLines: 3, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 4),
                  Text(
                    [
                      ImintGrid.where(c.cells),
                      _ha(c.areaHa),
                      'confianza ${_pct(c.confidence)}',
                      _sensorShort(c.sensor),
                      _ago(c.at, now),
                    ].join(' · '),
                    style: Txt.caption.copyWith(fontSize: 10.5, letterSpacing: 0),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SiteRow extends StatelessWidget {
  const _SiteRow({required this.site, required this.look, required this.status, required this.now, required this.onTap});
  final ImintSite site;
  final SiteLook look;
  final SiteStatus? status;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final last = status == null ? null : _lastPass([status!]);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        child: Row(
          children: [
            _dot(look.tone.fg, size: 10),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(site.name, style: Txt.label.copyWith(fontSize: 14), maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(
                    '${site.kind.label} · ${site.side.label}',
                    style: Txt.caption.copyWith(fontSize: 11, letterSpacing: 0),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              last == null ? look.label.toLowerCase() : _ago(last.$1, now),
              style: Txt.caption.copyWith(fontSize: 11, letterSpacing: 0),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: Ui.inkFaint),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────── Ficha de sitio ──

/// Una petición de explicación que espera respuesta.
class _Pending {
  const _Pending(this.cloud, this.before);
  final bool cloud;

  /// Las explicaciones de ese tipo que había al pedirla.
  final String before;
}

/// La ficha de un sitio: qué es y por qué se vigila, sus pasadas, la línea
/// de tiempo con los cambios y cada cambio con lo medido, antes y después y
/// las explicaciones.
class ImintSiteScreen extends StatefulWidget {
  const ImintSiteScreen({super.key, required this.board, required this.bus, required this.now, required this.siteId});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;
  final String siteId;

  /// Cuánto se espera una explicación antes de dar la petición por perdida.
  static const wait = Duration(minutes: 5);

  static Future<void> open(
    BuildContext context, {
    required Blackboard board,
    required EventBus bus,
    required DateTime Function() now,
    required String siteId,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ImintSiteScreen(board: board, bus: bus, now: now, siteId: siteId),
    ),
  );

  @override
  State<ImintSiteScreen> createState() => _ImintSiteScreenState();
}

class _ImintSiteScreenState extends State<ImintSiteScreen> {
  /// Por id de cambio.
  final _pending = <String, _Pending>{};
  final _failed = <String, String>{};
  final _timers = <String, Timer>{};
  StreamSubscription<ImintExplainResult>? _sub;

  @override
  void initState() {
    super.initState();
    widget.board.addListener(_onBoard);
    _sub = widget.bus.on<ImintExplainResult>().listen(_onResult);
  }

  @override
  void dispose() {
    widget.board.removeListener(_onBoard);
    _sub?.cancel();
    for (final t in _timers.values) {
      t.cancel();
    }
    super.dispose();
  }

  static String _sig(ImintBoard? b, String changeId, bool cloud) => [
    for (final x in b?.explanations[changeId] ?? const <ImintExplanation>[])
      if (x.cloud == cloud) '${x.by}|${x.before}|${x.now}|${x.change}',
  ].join('#');

  void _done(String changeId, {String? failed}) {
    _pending.remove(changeId);
    _timers.remove(changeId)?.cancel();
    if (failed != null) _failed[changeId] = failed;
  }

  /// Llega una explicación nueva al tablero: deja de esperar.
  void _onBoard() {
    if (_pending.isEmpty || !mounted) return;
    final b = widget.board.latest<ImintBoard>();
    final arrived = [
      for (final e in _pending.entries)
        if (_sig(b, e.key, e.value.cloud) != e.value.before) e.key,
    ];
    if (arrived.isEmpty) return;
    setState(() {
      for (final id in arrived) {
        _done(id);
      }
    });
  }

  /// El resultado de la IA; si falla, se dice por qué. (El id de la
  /// petición lleva el del cambio.)
  void _onResult(ImintExplainResult r) {
    if (!mounted) return;
    final id = _pending.keys.where((k) => r.id == k || r.id.contains(k)).firstOrNull;
    if (id == null) return;
    setState(() => _done(id, failed: r.failed));
  }

  void _ask(SiteChange c, {required bool cloud}) {
    setState(() {
      _failed.remove(c.id);
      _timers.remove(c.id)?.cancel();
      _pending[c.id] = _Pending(cloud, _sig(widget.board.latest<ImintBoard>(), c.id, cloud));
      _timers[c.id] = Timer(ImintSiteScreen.wait, () {
        if (mounted) setState(() => _done(c.id, failed: 'Sin respuesta. Prueba otra vez más tarde.'));
      });
    });
    widget.bus.publish(ImintAsk(source: 'ui', at: widget.now(), changeId: c.id, cloud: cloud));
  }

  Future<void> _askCloud(SiteChange c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Pedir segunda opinión'),
        content: const Text(
          'Se mandan las imágenes de antes y de después, lo medido y los datos del sitio a tu proveedor de IA '
          '(Gemini, OpenAI o Anthropic) con tu clave, y solo a él. Puede contar en tu cuota.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Mandar')),
        ],
      ),
    );
    if (ok == true && mounted) _ask(c, cloud: true);
  }

  Widget _header(ImintSite s, SiteLook look) => SurfaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CardHeader(
          tag: TagPill(icon: Icons.place_outlined, label: s.kind.label, tone: look.tone),
          trailing: look.label,
          trailingColor: Ui.ink,
        ),
        const SizedBox(height: 10),
        Text(
          '${s.side.label} · ${s.zone.label}${s.priority == 1 ? ' · prioridad alta' : ''}',
          style: Txt.label.copyWith(fontSize: 13, color: Ui.inkSoft),
        ),
        if (s.why.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(s.why, style: Txt.body.copyWith(fontSize: 15)),
        ],
        const SizedBox(height: 10),
        Text('Se mira: ${s.signals.map((x) => x.label.toLowerCase()).join(', ')}.', style: Txt.bodySoft.copyWith(fontSize: 12)),
        const SizedBox(height: 2),
        Text(
          'Recuadro de ${_num(s.halfKm * 2)} × ${_num(s.halfKm * 2)} km en ${ImintGrid.n} × ${ImintGrid.n} celdas '
          '(~${(s.halfKm * 2000 / ImintGrid.n).round()} m cada una).',
          style: Txt.bodySoft.copyWith(fontSize: 12),
        ),
        if (s.sources.isNotEmpty) ...[
          const SizedBox(height: 10),
          for (final u in s.sources) _SourceLink(url: u),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () => WorldMapScreen.open(
              context,
              lat: s.lat,
              lon: s.lon,
              zoom: 12,
              now: widget.now(),
              markers: [MapMarker(lat: s.lat, lon: s.lon, label: s.name)],
            ),
            icon: const Icon(Icons.map_outlined, size: 18),
            label: const Text('Abrir en el mapa del mundo'),
          ),
        ),
      ],
    ),
  );

  Widget _passes(SiteStatus? st, List<SiteChange> changes, DateTime t) {
    Widget row(String label, DateTime? at) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: Txt.body.copyWith(fontSize: 13))),
          Text(
            at == null ? 'ninguna aún' : '${_d(at)} · ${_ago(at, t)}',
            style: Txt.label.copyWith(fontSize: 13),
          ),
        ],
      ),
    );
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          row('Radar (Sentinel-1)', st?.lastS1),
          row('Óptico (Sentinel-2)', st?.lastS2),
          Text('${st?.scenes ?? 0} pasadas guardadas en su serie.', style: Txt.bodySoft.copyWith(fontSize: 12)),
          if (st?.note case final n?) ...[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded, size: 15, color: Tone.amber.fg),
                const SizedBox(width: 6),
                Expanded(child: Text(n, style: Txt.body.copyWith(fontSize: 12))),
              ],
            ),
          ],
          const SizedBox(height: 14),
          _Timeline(changes: changes, lastS1: st?.lastS1, lastS2: st?.lastS2, now: t),
        ],
      ),
    );
  }

  List<Widget> _content(ImintBoard b, ImintSite s, DateTime t) {
    final changes = b.changes.where((c) => c.siteId == s.id).toList()..sort((a, c) => c.at.compareTo(a.at));
    return [
      _header(s, SiteLook.of(b, s, t)),
      const SizedBox(height: Ui.gap),
      ImintActiveCard(site: s, imint: b, bus: widget.bus, now: widget.now),
      _section('Últimas pasadas y cambios (60 días)'),
      _passes(b.status[s.id], changes, t),
      if (b.counts[s.id] case final sc? when sc.latest.isNotEmpty || sc.note != null) ...[
        _section('Recuento a 10\u00A0m · gratis'),
        _CountsCard(site: s, counts: sc, now: t),
      ],
      _section('Cambios'),
      if (changes.isEmpty)
        Text('Sin cambios duraderos en los últimos 60 días.', style: Txt.bodySoft.copyWith(fontSize: 13)),
      for (final c in changes) ...[
        _ChangeCard(
          key: ValueKey('imint-change:${c.id}'),
          site: s,
          change: c,
          explanations: b.explanations[c.id] ?? const [],
          pending: _pending[c.id],
          failed: _failed[c.id],
          onLocal: () => _ask(c, cloud: false),
          onCloud: () => _askCloud(c),
        ),
        const SizedBox(height: Ui.gap),
      ],
      _section('ALTA RESOLUCIÓN'),
      VhrSiteSection(site: s, board: widget.board, bus: widget.bus, now: widget.now),
      const SizedBox(height: 16),
      Text(imintHonest, style: Txt.bodySoft.copyWith(fontSize: 12)),
      const SizedBox(height: 8),
      Text(
        'Imágenes: Copernicus Sentinel (UE/ESA) servidas por Microsoft Planetary Computer, sobre '
        '${EoxCloudless.attribution(2025)} · ${EoxCloudless.licence}.',
        style: Txt.caption.copyWith(fontSize: 10, letterSpacing: 0),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.board,
    builder: (context, _) {
      final b = widget.board.latest<ImintBoard>();
      final site = b?.sites.where((s) => s.id == widget.siteId).firstOrNull;
      return Scaffold(
        backgroundColor: Ui.bg,
        appBar: AppBar(title: Text(site?.name ?? 'Sitio'), backgroundColor: Ui.bg),
        body: b == null || site == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('Este sitio no está en el tablero del vigía.', style: Txt.bodySoft),
                ),
              )
            : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: _content(b, site, widget.now())),
      );
    },
  );
}

class _SourceLink extends StatelessWidget {
  const _SourceLink({required this.url});
  final String url;

  String get _text {
    final u = Uri.tryParse(url);
    if (u == null || u.host.isEmpty) return url;
    var path = u.path.length > 1 ? u.path : '';
    try {
      path = Uri.decodeFull(path);
    } catch (_) {
      // Mal codificada: se enseña tal cual.
    }
    final s = '${u.host.replaceFirst('www.', '')}$path';
    return s.length > 52 ? '${s.substring(0, 51)}…' : s;
  }

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => openSource(url),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(Icons.open_in_new_rounded, size: 15, color: Tone.blue.fg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Txt.body.copyWith(fontSize: 13, color: Tone.blue.fg),
            ),
          ),
        ],
      ),
    ),
  );
}

// ──────────────────────────────────────────────────── Línea de tiempo ──

class _Timeline extends StatelessWidget {
  const _Timeline({required this.changes, required this.lastS1, required this.lastS2, required this.now});
  final List<SiteChange> changes;
  final DateTime? lastS1;
  final DateTime? lastS2;
  final DateTime now;

  static const days = 60;

  @override
  Widget build(BuildContext context) {
    final from = now.subtract(const Duration(days: days));
    Widget legend(Widget mark, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        mark,
        const SizedBox(width: 5),
        Flexible(child: Text(label, style: Txt.caption.copyWith(fontSize: 10, letterSpacing: 0))),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 46,
          child: CustomPaint(
            painter: _TimelinePainter(
              from: from,
              to: now,
              changes: [for (final c in changes) (c.since, c.at, imintLevelTone(c.level).fg)],
              passes: [
                if (lastS1 case final t?) (t, Tone.blue.fg),
                if (lastS2 case final t?) (t, Tone.green.fg),
              ],
              axis: Ui.outline,
              tick: Ui.inkFaint,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(_d(from), style: Txt.caption.copyWith(fontSize: 10, letterSpacing: 0)),
            Text('hoy', style: Txt.caption.copyWith(fontSize: 10, letterSpacing: 0)),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            legend(
              Container(
                width: 16,
                height: 6,
                decoration: BoxDecoration(color: Tone.red.fg, borderRadius: BorderRadius.circular(3)),
              ),
              'cambio: de la primera pasada a la última que lo confirma',
            ),
            legend(_Triangle(color: Tone.blue.fg), 'última pasada de radar'),
            legend(_Triangle(color: Tone.green.fg), 'última óptica'),
          ],
        ),
      ],
    );
  }
}

/// El triángulo de las pasadas, igual que en la línea de tiempo.
class _Triangle extends StatelessWidget {
  const _Triangle({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(size: const Size(10, 9), painter: _TrianglePainter(color));
}

class _TrianglePainter extends CustomPainter {
  _TrianglePainter(this.color);
  final Color color;

  static Path path(double cx, double top, double w, double h) => Path()
    ..moveTo(cx, top)
    ..lineTo(cx - w / 2, top + h)
    ..lineTo(cx + w / 2, top + h)
    ..close();

  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawPath(path(size.width / 2, 0, size.width, size.height), Paint()..color = color);

  @override
  bool shouldRepaint(_TrianglePainter old) => old.color != color;
}

class _TimelinePainter extends CustomPainter {
  _TimelinePainter({
    required this.from,
    required this.to,
    required this.changes,
    required this.passes,
    required this.axis,
    required this.tick,
  });
  final DateTime from;
  final DateTime to;
  final List<(DateTime, DateTime, Color)> changes;
  final List<(DateTime, Color)> passes;
  final Color axis;
  final Color tick;

  @override
  void paint(Canvas canvas, Size size) {
    final span = to.difference(from).inMinutes.toDouble();
    double x(DateTime t) => size.width * (t.difference(from).inMinutes / span).clamp(0.0, 1.0);
    final base = size.height - 12;
    final p = Paint()..strokeWidth = 2;
    canvas.drawLine(Offset(0, base), Offset(size.width, base), p..color = axis);
    // Una marca por semana, contando hacia atrás desde hoy.
    final tp = Paint()
      ..color = tick
      ..strokeWidth = 1;
    for (var t = to; t.isAfter(from); t = t.subtract(const Duration(days: 7))) {
      canvas.drawLine(Offset(x(t), base - 4), Offset(x(t), base + 4), tp);
    }
    // Los cambios, en carriles si se pisan.
    final ends = <double>[];
    for (final (since, at, color) in changes) {
      final a = x(since);
      final b = math.max(x(at), a + 8);
      var lane = ends.indexWhere((e) => e < a - 2);
      if (lane < 0) {
        lane = ends.length;
        ends.add(b);
      } else {
        ends[lane] = b;
      }
      final top = base - 16 - (lane % 3) * 9.0;
      final fill = Paint()..color = color;
      canvas.drawRRect(RRect.fromLTRBR(a, top - 3, b, top + 3, const Radius.circular(3)), fill);
      canvas.drawCircle(Offset(b, top), 4.5, fill);
    }
    // Las últimas pasadas, como triángulos sobre el eje.
    for (final (t, color) in passes) {
      final cx = x(t).clamp(5.0, size.width - 5).toDouble();
      canvas.drawPath(_TrianglePainter.path(cx, base - 2, 10, 10), Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_TimelinePainter old) =>
      old.from != from || old.to != to || old.changes.length != changes.length || old.passes.length != passes.length;
}

// ──────────────────────────────────────────────────────── Un cambio ──

class _ChangeCard extends StatelessWidget {
  const _ChangeCard({
    super.key,
    required this.site,
    required this.change,
    required this.explanations,
    required this.pending,
    required this.failed,
    required this.onLocal,
    required this.onCloud,
  });
  final ImintSite site;
  final SiteChange change;
  final List<ImintExplanation> explanations;
  final _Pending? pending;
  final String? failed;
  final VoidCallback onLocal;
  final VoidCallback onCloud;

  Widget _fact(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 96, child: Text(label, style: Txt.body.copyWith(fontSize: 13, color: Ui.inkSoft))),
        Expanded(child: Text(value, style: Txt.body.copyWith(fontSize: 13))),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = change;
    final tone = imintLevelTone(c.level);
    final ordered = [...explanations.where((x) => !x.cloud), ...explanations.where((x) => x.cloud)];
    final wait = pending;
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TagPill(icon: Icons.change_circle_outlined, label: c.kind.label, tone: tone),
              ),
              const SizedBox(width: 8),
              _LevelPill(c.level),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(Icons.straighten_rounded, size: 15, color: Ui.ink),
              const SizedBox(width: 6),
              Text('Lo medido', style: Txt.caption.copyWith(color: Ui.ink)),
            ],
          ),
          const SizedBox(height: 6),
          Text(c.summary, style: Txt.body.copyWith(fontSize: 15)),
          const SizedBox(height: 4),
          Text(c.kind.meaning, style: Txt.bodySoft.copyWith(fontSize: 12)),
          const SizedBox(height: 10),
          _fact('Dónde', ImintGrid.where(c.cells)),
          _fact('Área', '${_ha(c.areaHa)} (${c.cells.length} celdas)'),
          _fact('Confianza', _pct(c.confidence)),
          _fact('Nivel', c.level.label),
          _fact('Sensor', [c.sensor.label, ?c.track].join(' · ')),
          _fact('Fechas', 'desde el ${_d(c.since)}; confirmado el ${_d(c.at)}'),
          if (c.measures.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Cifras medidas: ${c.measures.entries.map((e) => '${e.key} ${'${e.value}'.replaceAll('.', ',')}').join(' · ')}',
              style: Txt.mono.copyWith(fontSize: 10.5),
            ),
          ],
          const SizedBox(height: 14),
          _SceneCompare(site: site, change: c),
          const SizedBox(height: 16),
          for (final x in ordered) ...[_ExplanationView(x), const SizedBox(height: 10)],
          if (ordered.isEmpty) ...[
            Text(
              'Aún sin explicación. La IA del móvil la escribe al confirmarse el cambio; sin modelo, se explica por reglas.',
              style: Txt.bodySoft.copyWith(fontSize: 12),
            ),
            const SizedBox(height: 10),
          ],
          if (wait != null) ...[
            Row(
              children: [
                const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    wait.cloud ? 'Esperando la segunda opinión…' : 'La IA del móvil está mirando las dos imágenes…',
                    style: Txt.body.copyWith(fontSize: 13),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          if (failed case final f?) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.error_outline_rounded, size: 16, color: Tone.red.fg),
                const SizedBox(width: 6),
                Expanded(child: Text(f, style: Txt.body.copyWith(fontSize: 13))),
              ],
            ),
            const SizedBox(height: 10),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: wait == null ? onLocal : null,
                icon: const Icon(Icons.phone_android_rounded, size: 18),
                label: const Text('Explicar con la IA del móvil'),
              ),
              OutlinedButton.icon(
                onPressed: wait == null ? onCloud : null,
                icon: const Icon(Icons.cloud_outlined, size: 18),
                label: const Text('Pedir segunda opinión'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'La segunda opinión manda las dos imágenes a tu proveedor de IA con tu clave.',
            style: Txt.caption.copyWith(fontSize: 10.5, letterSpacing: 0),
          ),
        ],
      ),
    );
  }
}

/// Los recuentos automáticos a 10 m de un sitio (aviones grandes o barcos):
/// la cifra, la serie, la mediana de referencia y la pasada con sus recuadros.
class _CountsCard extends StatelessWidget {
  const _CountsCard({required this.site, required this.counts, required this.now});
  final ImintSite site;
  final SiteCounts counts;
  final DateTime now;

  static String _word(VhrClass c, int n) => vhrCount(c, n).substring('$n '.length);

  Widget _one(VhrClass cls, ObjectCount oc) {
    final series = counts.series[cls] ?? const <ObjectCount>[];
    final base = counts.baseline[cls];
    final delta = base == null ? null : oc.count - base;
    return Column(
      key: ValueKey('imint-count:${cls.name}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text('${oc.count}', style: Txt.figure.copyWith(fontSize: 34)),
            const SizedBox(width: 8),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_word(cls, oc.count), style: Txt.label.copyWith(fontSize: 14, fontWeight: FontWeight.w600)),
                    Text(
                      '${_sensorShort(oc.sensor)}${oc.joinedScene == null ? '' : ' y óptico'} · ${_d(oc.at)} · ${_ago(oc.at, now)}',
                      style: Txt.caption.copyWith(fontSize: 10.5, letterSpacing: 0),
                    ),
                  ],
                ),
              ),
            ),
            if (base != null && delta != null)
              VhrPill(
                text: 'mediana ${vhrNum(base)} (${delta > 0 ? '+' : (delta < 0 ? '\u2212' : '')}${vhrNum(delta.abs())})',
                tone: delta.abs() >= 3 ? Tone.amber : Tone.neutral,
              ),
          ],
        ),
        if (series.length >= 2) ...[
          const SizedBox(height: 10),
          MiniBarChart(values: [for (final x in series) x.count.toDouble()], tone: Tone.violet, height: 38),
        ],
        const SizedBox(height: 10),
        _CountScene(site: site, count: oc),
        const SizedBox(height: 6),
        Text(
          [
            'En blanco, lo contado',
            if (oc.fixed > 0) 'a trazos, ${oc.fixed == 1 ? '1 reflector fijo quitado' : '${oc.fixed} reflectores fijos quitados'}',
          ].join('; '),
          style: Txt.caption.copyWith(fontSize: 10.5, letterSpacing: 0),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final latest = [
      for (final c in VhrClass.values)
        if (counts.latest[c] case final oc?) (c, oc),
    ];
    return SurfaceCard(
      key: const ValueKey('imint-counts'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, (c, oc)) in latest.indexed) ...[
            if (i > 0) const SizedBox(height: 18),
            _one(c, oc),
          ],
          if (counts.note case final n?) ...[
            if (latest.isNotEmpty) const SizedBox(height: 10),
            Text(n, style: Txt.body.copyWith(fontSize: 12.5, color: Ui.inkSoft)),
          ],
          const SizedBox(height: 8),
          Text(ImintReports.countLimitation, style: Txt.bodySoft.copyWith(fontSize: 12)),
        ],
      ),
    );
  }
}

/// La pasada del recuento sobre el recuadro del sitio, con sus recuadros.
class _CountScene extends StatelessWidget {
  const _CountScene({required this.site, required this.count});
  final ImintSite site;
  final ObjectCount count;

  @override
  Widget build(BuildContext context) {
    final view = count.sensor == ImintSensor.s1 ? SatView.radar : SatView.trueColor;
    final (s, w, n, e) = site.box;
    final (x0, y0) = WebMercator.norm(n, w);
    final (x1, y1) = WebMercator.norm(s, e);
    final (lat, lon) = WebMercator.point((x0 + x1) / 2, (y0 + y1) / 2);
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final world = width / (x1 - x0);
        final zoom = math.log(world / 256) / math.ln2;
        final height = ((y1 - y0) * world).clamp(120.0, 600.0).toDouble();
        return ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(
              children: [
                Positioned.fill(
                  child: TileMap(
                    base: EoxCloudless.current,
                    overlay: PlanetaryComputer.scene(count.sceneId, view: view),
                    lat: lat,
                    lon: lon,
                    zoom: zoom,
                    minZoom: 0,
                    maxZoom: 18,
                    interactive: false,
                    showAttribution: false,
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(painter: VhrBoxesPainter(boxes: count.boxes, labels: false)),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Antes y después del recuadro del sitio, con la rejilla de celdas encima
/// y las que cambiaron marcadas.
class _SceneCompare extends StatelessWidget {
  const _SceneCompare({required this.site, required this.change});
  final ImintSite site;
  final SiteChange change;

  @override
  Widget build(BuildContext context) {
    final c = change;
    final before = c.beforeScene;
    final after = c.afterScene;
    if (before == null || after == null) {
      return Text('Sin imágenes de antes y después guardadas para este cambio.', style: Txt.bodySoft.copyWith(fontSize: 12));
    }
    final view = c.sensor == ImintSensor.s1 ? SatView.radar : SatView.trueColor;
    final (s, w, n, e) = site.box;
    final (x0, y0) = WebMercator.norm(n, w);
    final (x1, y1) = WebMercator.norm(s, e);
    final (lat, lon) = WebMercator.point((x0 + x1) / 2, (y0 + y1) / 2);
    final what = c.sensor == ImintSensor.s1 ? 'Radar' : 'Óptico';
    final orbit = c.track == null ? '' : ' · órbita ${c.track}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            // El recuadro ocupa justo el ancho: así la rejilla cae en su sitio.
            final width = box.maxWidth;
            final world = width / (x1 - x0);
            final zoom = math.log(world / 256) / math.ln2;
            final height = ((y1 - y0) * world).clamp(120.0, 600.0).toDouble();
            Widget scene(String id) => TileMap(
              base: EoxCloudless.current,
              overlay: PlanetaryComputer.scene(id, view: view),
              lat: lat,
              lon: lon,
              zoom: zoom,
              minZoom: 0,
              maxZoom: 18,
              interactive: false,
              showAttribution: false,
            );
            return ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: width,
                height: height,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: BeforeAfter(
                        key: ValueKey('imint-ba:${c.id}:$before:$after'),
                        before: scene(before),
                        after: scene(after),
                        beforeLabel: 'Antes · ${_dm(c.beforeAt ?? c.since)}',
                        afterLabel: 'Ahora · ${_dm(c.afterAt ?? c.at)}',
                      ),
                    ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(painter: _CellsPainter(cells: c.cells.toSet(), color: Tone.red.fg)),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 6),
        Text(
          'Antes: $what · ${_d(c.beforeAt ?? c.since)}$orbit',
          style: Txt.caption.copyWith(fontSize: 10.5, letterSpacing: 0),
        ),
        Text(
          'Ahora: $what · ${_d(c.afterAt ?? c.at)}$orbit',
          style: Txt.caption.copyWith(fontSize: 10.5, letterSpacing: 0),
        ),
        const SizedBox(height: 2),
        Text(
          'Desliza para comparar. Recuadro de ${_num(site.halfKm * 2)} × ${_num(site.halfKm * 2)} km; en rojo, las '
          'celdas que cambiaron.',
          style: Txt.caption.copyWith(fontSize: 10.5, letterSpacing: 0),
        ),
      ],
    );
  }
}

class _CellsPainter extends CustomPainter {
  _CellsPainter({required this.cells, required this.color});
  final Set<int> cells;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const n = ImintGrid.n;
    final cw = size.width / n;
    final ch = size.height / n;
    final grid = Paint()
      ..color = const Color(0x40FFFFFF)
      ..strokeWidth = 1;
    for (var i = 1; i < n; i++) {
      canvas.drawLine(Offset(i * cw, 0), Offset(i * cw, size.height), grid);
      canvas.drawLine(Offset(0, i * ch), Offset(size.width, i * ch), grid);
    }
    final fill = Paint()..color = color.withValues(alpha: 0.16);
    final edge = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final i in cells) {
      if (i < 0 || i >= ImintGrid.cells) continue;
      final (r, c) = ImintGrid.rowCol(i);
      final rect = Rect.fromLTWH(c * cw, r * ch, cw, ch).deflate(1);
      canvas.drawRect(rect, fill);
      canvas.drawRect(rect, edge);
    }
  }

  @override
  bool shouldRepaint(_CellsPainter old) => old.color != color || old.cells.length != cells.length || !old.cells.containsAll(cells);
}

// ───────────────────────────────────────────────────────── Explicación ──

/// Una explicación, separada de lo medido: lo que la IA cree ver (la del
/// móvil, la segunda opinión en la nube) o el texto de las reglas.
class _ExplanationView extends StatelessWidget {
  const _ExplanationView(this.x);
  final ImintExplanation x;

  @override
  Widget build(BuildContext context) {
    final rules = x.by == ImintExplain.rulesBy;
    final tone = x.cloud ? Tone.blue : (rules ? Tone.neutral : Tone.violet);
    final title = x.cloud
        ? 'Segunda opinión (nube)'
        : (rules ? 'Explicación por reglas (sin IA)' : 'Lo que la IA del móvil cree ver');
    final icon = x.cloud ? Icons.cloud_outlined : (rules ? Icons.rule_rounded : Icons.auto_awesome_outlined);
    Widget part(String label, String text) => text.trim().isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: Txt.label.copyWith(fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(text, style: Txt.body.copyWith(fontSize: 13)),
              ],
            ),
          );
    return Container(
      key: ValueKey('imint-x:${x.cloud ? 'nube' : (rules ? 'reglas' : 'movil')}'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tone.bg,
        borderRadius: BorderRadius.circular(Ui.rInner),
        border: Border.all(color: tone.fg.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: tone.fg),
              const SizedBox(width: 6),
              Expanded(child: Text(title, style: Txt.label.copyWith(fontSize: 14, fontWeight: FontWeight.w600))),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            rules
                ? 'Texto fijo hecho con lo medido: no mira las imágenes.'
                : x.cloud
                ? 'Lo que cree ver la IA de tu proveedor, con tu clave. No es una medida: lo medido está arriba.'
                : 'Lo que la IA del móvil cree ver en las dos imágenes. No es una medida: lo medido está arriba.',
            style: Txt.body.copyWith(fontSize: 11.5, color: Ui.inkSoft),
          ),
          part('Antes', x.before),
          part('Ahora', x.now),
          part('Qué cambió', x.change),
          if (x.causes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Puede ser', style: Txt.label.copyWith(fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  for (final c in x.causes)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text('• $c', style: Txt.body.copyWith(fontSize: 13)),
                    ),
                ],
              ),
            ),
          part('Lo que no se puede saber', x.cannotTell),
          const SizedBox(height: 10),
          Text(
            'Confianza ${x.confidence.label} · escrita por ${x.by}',
            style: Txt.label.copyWith(fontSize: 12, color: Ui.inkSoft),
          ),
          if (x.problems.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'La validación quitó: ${x.problems.join('; ')}.',
              style: Txt.body.copyWith(fontSize: 11, color: Ui.inkSoft),
            ),
          ],
        ],
      ),
    );
  }
}
