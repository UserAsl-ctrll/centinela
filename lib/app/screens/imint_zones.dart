import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/imint.dart';
import '../../core/vhr.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'vhr_shared.dart';
import 'vhr_site.dart' show VhrPill;
import 'watch_imint.dart' show ImintSiteScreen, SiteLook;

// Zonas activas y sitios propios: la lista de las zonas en seguimiento
// activo (ImintBoard.active) y de los sitios que añadió el usuario, y la hoja
// para añadir uno (nombre, radio de 1 a 5 km, zona y lado). Publica
// ImintActivate e ImintUserSite.

/// Sitios propios como mucho (los mismos que acepta el vigía).
const imintMaxUserSites = 30;

const _userOnly10m =
    'Los sitios propios se vigilan solo a 10\u00A0m (Sentinel-1 y Sentinel-2): parques que se llenan o se vacían, '
    'obras y desbroces. Sin alta resolución.';

Widget _section(String t) => Padding(
  padding: const EdgeInsets.only(top: 22, bottom: 8),
  child: Text(t, style: Txt.caption),
);

/// Lo que se puede pedir a un sitio nuevo: la zona y el lado del sitio
/// vigilado más cercano.
(ImintZone, ImintSide)? imintNearest(List<ImintSite> sites, double lat, double lon) {
  ImintSite? best;
  var d = double.infinity;
  for (final s in sites) {
    final dy = s.lat - lat;
    final dx = (s.lon - lon) * math.cos(lat * math.pi / 180);
    final e = dx * dx + dy * dy;
    if (e < d) {
      d = e;
      best = s;
    }
  }
  return best == null ? null : (best.zone, best.side);
}

/// Lee «60.98, 29.05» o «60,98 29,05».
(double, double)? imintParseCoords(String text) {
  final m = RegExp(r'-?\d+(?:[.,]\d+)?').allMatches(text).map((x) => x[0]!.replaceAll(',', '.')).toList();
  if (m.length != 2) return null;
  final lat = double.tryParse(m[0]), lon = double.tryParse(m[1]);
  if (lat == null || lon == null || lat.abs() > 90 || lon.abs() > 180) return null;
  return (lat, lon);
}

String _slug(String name) {
  const from = 'áàäâéèëêíìïîóòöôúùüûñç';
  const to = 'aaaaeeeeiiiioooouuuunc';
  final b = StringBuffer();
  for (final ch in name.toLowerCase().split('')) {
    final i = from.indexOf(ch);
    b.write(i >= 0 ? to[i] : ch);
  }
  final s = b.toString().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  return s.isEmpty ? 'sitio' : (s.length > 24 ? s.substring(0, 24) : s);
}

/// La hoja para vigilar un sitio propio. Devuelve el sitio, o null.
Future<ImintSite?> showUserSiteSheet(
  BuildContext context, {
  required List<ImintSite> sites,
  required DateTime Function() now,
  double? lat,
  double? lon,
}) => showModalBottomSheet<ImintSite>(
  context: context,
  isScrollControlled: true,
  builder: (_) => _UserSiteSheet(sites: sites, now: now, lat: lat, lon: lon),
);

/// Añade un sitio propio con la hoja y lo publica.
Future<void> addImintUserSite(
  BuildContext context, {
  required ImintBoard? imint,
  required EventBus bus,
  required DateTime Function() now,
  double? lat,
  double? lon,
}) async {
  final own = imint?.sites.where((s) => imintUserSite(s.id)).length ?? 0;
  final messenger = ScaffoldMessenger.of(context);
  if (own >= imintMaxUserSites) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Tope de $imintMaxUserSites sitios propios: quita uno para añadir otro.')),
    );
    return;
  }
  final site = await showUserSiteSheet(context, sites: imint?.sites ?? const [], now: now, lat: lat, lon: lon);
  if (site == null) return;
  bus.publish(ImintUserSite(source: 'ui', at: now(), site: site));
  messenger.showSnackBar(SnackBar(content: Text('${site.name}: se medirá en la próxima vuelta del vigía.')));
}

class _UserSiteSheet extends StatefulWidget {
  const _UserSiteSheet({required this.sites, required this.now, this.lat, this.lon});
  final List<ImintSite> sites;
  final DateTime Function() now;
  final double? lat;
  final double? lon;

  @override
  State<_UserSiteSheet> createState() => _UserSiteSheetState();
}

class _UserSiteSheetState extends State<_UserSiteSheet> {
  final _name = TextEditingController();
  late final _coords = TextEditingController(
    text: widget.lat == null || widget.lon == null
        ? ''
        : '${widget.lat!.toStringAsFixed(5)}, ${widget.lon!.toStringAsFixed(5)}',
  );
  double _radius = 2;
  ImintZone? _zone;
  ImintSide? _side;
  SiteKind _kind = SiteKind.other;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.lat case final la?) {
      if (widget.lon case final lo?) {
        final near = imintNearest(widget.sites, la, lo);
        _zone = near?.$1;
        _side = near?.$2;
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _coords.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    final at = imintParseCoords(_coords.text);
    final zone = _zone, side = _side;
    final error = name.isEmpty
        ? 'Ponle un nombre.'
        : at == null
        ? 'Coordenadas no válidas: escribe latitud y longitud (60.98, 29.05).'
        : zone == null
        ? 'Elige la zona.'
        : side == null
        ? 'Elige el lado.'
        : null;
    if (error != null || at == null || zone == null || side == null) {
      setState(() => _error = error);
      return;
    }
    final stamp = widget.now().toUtc().millisecondsSinceEpoch.toRadixString(36);
    Navigator.pop(
      context,
      ImintSite(
        id: 'user-${_slug(name)}-$stamp',
        name: name,
        zone: zone,
        side: side,
        kind: _kind,
        lat: at.$1,
        lon: at.$2,
        halfKm: _radius,
        why: 'Sitio propio.',
      ),
    );
  }

  InputDecoration _field(String hint) => InputDecoration(
    hintText: hint,
    filled: true,
    fillColor: Ui.track,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
  );

  Widget _chips<T>(String key, List<T> values, String Function(T) label, T? selected, ValueChanged<T> pick) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final v in values)
        ChoiceChip(
          key: ValueKey('$key:${v is Enum ? v.name : v}'),
          label: Text(label(v)),
          selected: v == selected,
          showCheckmark: false,
          onSelected: (_) => setState(() => pick(v)),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Vigilar un sitio propio', style: Txt.title.copyWith(fontSize: 20)),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Tone.blue.bg, borderRadius: BorderRadius.circular(12)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded, size: 17, color: Tone.blue.fg),
                const SizedBox(width: 8),
                Expanded(child: Text(_userOnly10m, style: Txt.body.copyWith(fontSize: 12.5, height: 1.35))),
              ],
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('user-site-name'),
            controller: _name,
            maxLength: 60,
            textCapitalization: TextCapitalization.sentences,
            decoration: _field('Nombre (por ejemplo, depósito de Pskov)').copyWith(counterText: ''),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('user-site-coords'),
            controller: _coords,
            keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
            decoration: _field('Latitud, longitud'),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: Text('RADIO · ${vhrNum(_radius)} KM', style: Txt.caption)),
              Text(
                'recuadro de ${vhrNum(_radius * 2)} × ${vhrNum(_radius * 2)} km',
                style: Txt.caption.copyWith(fontSize: 11, letterSpacing: 0),
              ),
            ],
          ),
          Slider(
            key: const ValueKey('user-site-radius'),
            value: _radius,
            min: 1,
            max: 5,
            divisions: 8,
            label: '${vhrNum(_radius)} km',
            onChanged: (v) => setState(() => _radius = v),
          ),
          Text('ZONA', style: Txt.caption),
          const SizedBox(height: 8),
          _chips<ImintZone>('user-zone', ImintZone.values, (z) => z.label, _zone, (z) => _zone = z),
          const SizedBox(height: 14),
          Text('LADO', style: Txt.caption),
          const SizedBox(height: 8),
          _chips<ImintSide>('user-side', ImintSide.values, (s) => s.label, _side, (s) => _side = s),
          const SizedBox(height: 14),
          Text('TIPO', style: Txt.caption),
          const SizedBox(height: 8),
          _chips<SiteKind>('user-kind', SiteKind.values, (k) => k.label, _kind, (k) => _kind = k),
          if (_error case final e?) ...[
            const SizedBox(height: 12),
            Text(e, style: Txt.body.copyWith(fontSize: 13, color: Tone.red.fg)),
          ],
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey('user-site-save'),
              onPressed: _save,
              icon: const Icon(Icons.add_location_alt_outlined, size: 18),
              label: const Text('Vigilar este sitio'),
            ),
          ),
        ],
      ),
    ),
  );
}

// ──────────────────────────────────────────────────────────────── Pantalla ──

/// Zonas activas y sitios propios.
class ImintZonesScreen extends StatelessWidget {
  const ImintZonesScreen({super.key, required this.board, required this.bus, required this.now});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  static Future<void> open(
    BuildContext context, {
    required Blackboard board,
    required EventBus bus,
    required DateTime Function() now,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => ImintZonesScreen(board: board, bus: bus, now: now)),
  );

  void _openSite(BuildContext context, String id) =>
      ImintSiteScreen.open(context, board: board, bus: bus, now: now, siteId: id);

  Future<void> _remove(BuildContext context, ImintSite s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Dejar de vigilar'),
        content: Text('Se quita «${s.name}» y se borra lo medido en él.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(
            key: const ValueKey('user-site-remove-ok'),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Quitar'),
          ),
        ],
      ),
    );
    if (ok == true) bus.publish(ImintUserSite(source: 'ui', at: now(), site: s, remove: true));
  }

  Widget _zoneRow(BuildContext context, ImintBoard b, ImintActiveZone z, ImintSite? s, DateTime t) {
    final until = z.until;
    return InkWell(
      key: ValueKey('zone:${z.siteId}'),
      onTap: s == null ? null : () => _openSite(context, s.id),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 11, 6, 11),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: s == null ? Ui.inkFaint : SiteLook.of(b, s, t).tone.fg,
                  shape: BoxShape.circle,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s?.name ?? z.siteId,
                    style: Txt.label.copyWith(fontSize: 14.5, fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    s == null ? 'Sitio que ya no está en el tablero' : '${s.zone.label} · ${s.side.label}',
                    style: Txt.caption.copyWith(fontSize: 11, letterSpacing: 0),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (z.auto)
                        VhrPill(
                          text: until == null ? 'Automática' : 'Automática hasta el ${vhrDayShort(until)}',
                          tone: Tone.amber,
                          icon: Icons.bolt_rounded,
                        )
                      else
                        VhrPill(text: 'Fijada el ${vhrDayShort(z.since)}', tone: Tone.blue, icon: Icons.push_pin_outlined),
                      if (s != null && vhrAllowed(s))
                        const VhrPill(text: 'Alta resolución', tone: Tone.violet, icon: Icons.satellite_alt_outlined),
                    ],
                  ),
                  if (z.reason.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(z.reason, style: Txt.bodySoft.copyWith(fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ],
              ),
            ),
            IconButton(
              key: ValueKey('zone-off:${z.siteId}'),
              tooltip: 'Quitar de las zonas activas',
              icon: Icon(Icons.close_rounded, size: 20, color: Ui.inkSoft),
              onPressed: () => bus.publish(ImintActivate(source: 'ui', at: now(), siteId: z.siteId, active: false)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _userRow(BuildContext context, ImintBoard b, ImintSite s, DateTime t) {
    final st = b.status[s.id];
    final last = [st?.lastS1, st?.lastS2].whereType<DateTime>().fold<DateTime?>(
      null,
      (a, x) => a == null || x.isAfter(a) ? x : a,
    );
    return InkWell(
      key: ValueKey('user-site:${s.id}'),
      onTap: () => _openSite(context, s.id),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 11, 6, 11),
        child: Row(
          children: [
            Icon(Icons.add_location_alt_outlined, size: 20, color: SiteLook.of(b, s, t).tone.fg),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.name,
                    style: Txt.label.copyWith(fontSize: 14.5, fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${s.zone.label} · ${s.side.label} · radio ${vhrNum(s.halfKm)} km',
                    style: Txt.caption.copyWith(fontSize: 11, letterSpacing: 0),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    last == null
                        ? '${s.lat.toStringAsFixed(4)}, ${s.lon.toStringAsFixed(4)} · aún sin pasadas'
                        : '${s.lat.toStringAsFixed(4)}, ${s.lon.toStringAsFixed(4)} · última pasada ${vhrDayShort(last)}',
                    style: Txt.caption.copyWith(fontSize: 10.5, letterSpacing: 0),
                  ),
                ],
              ),
            ),
            IconButton(
              key: ValueKey('user-site-remove:${s.id}'),
              tooltip: 'Dejar de vigilar',
              icon: Icon(Icons.delete_outline_rounded, size: 20, color: Ui.inkSoft),
              onPressed: () => _remove(context, s),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: const Text('Zonas activas y sitios propios'), backgroundColor: Ui.bg),
    body: ListenableBuilder(
      listenable: board,
      builder: (context, _) {
        final b = board.latest<ImintBoard>();
        final t = now();
        if (b == null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('El vigía por satélite aún no ha dado su primera vuelta.', style: Txt.bodySoft),
            ),
          );
        }
        final byId = {for (final s in b.sites) s.id: s};
        final own = [for (final s in b.sites) if (imintUserSite(s.id)) s]..sort((x, y) => x.name.compareTo(y.name));
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            Text(
              'Una zona activa se mira en cada vuelta, busca alta resolución cada 12\u00A0h (solo en el lado ruso o '
              'bielorruso) y sale siempre en el informe. Se activa a mano en la ficha del sitio, o sola durante 14 días '
              'tras un cambio importante.',
              style: Txt.bodySoft.copyWith(fontSize: 12.5),
            ),
            _section(b.active.isEmpty ? 'ZONAS ACTIVAS' : 'ZONAS ACTIVAS · ${b.active.length}'),
            if (b.active.isEmpty)
              SurfaceCard(
                padding: const EdgeInsets.all(18),
                child: Text(
                  'Ninguna zona activa. Actívala con «Zona activa» en la ficha de un sitio.',
                  style: Txt.bodySoft.copyWith(fontSize: 13),
                ),
              )
            else
              SurfaceCard(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    for (final (i, z) in b.active.indexed) ...[
                      if (i > 0) Divider(height: 1, indent: 38, color: Ui.line),
                      _zoneRow(context, b, z, byId[z.siteId], t),
                    ],
                  ],
                ),
              ),
            _section('SITIOS PROPIOS · ${own.length} DE $imintMaxUserSites'),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Tone.blue.bg, borderRadius: BorderRadius.circular(12)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline_rounded, size: 17, color: Tone.blue.fg),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_userOnly10m, style: Txt.body.copyWith(fontSize: 12.5, height: 1.35))),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (own.isNotEmpty)
              SurfaceCard(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    for (final (i, s) in own.indexed) ...[
                      if (i > 0) Divider(height: 1, indent: 48, color: Ui.line),
                      _userRow(context, b, s, t),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey('user-site-add'),
              onPressed: () => addImintUserSite(context, imint: b, bus: bus, now: now),
              icon: const Icon(Icons.add_location_alt_outlined, size: 18),
              label: const Text('Añadir un sitio propio'),
            ),
            const SizedBox(height: 6),
            Text(
              'También desde el mapa del vigía: mantén pulsado un punto o usa «Vigilar aquí».',
              style: Txt.caption.copyWith(fontSize: 11, letterSpacing: 0),
            ),
            if (b.note case final n?) ...[
              const SizedBox(height: 10),
              Text(n, style: Txt.body.copyWith(fontSize: 12, color: Ui.inkSoft)),
            ],
          ],
        );
      },
    ),
  );
}
