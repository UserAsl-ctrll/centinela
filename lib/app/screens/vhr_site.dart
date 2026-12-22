import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/imint.dart';
import '../../core/vhr.dart';
import '../keys/keys_screen.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import '../vhr/vhr_service.dart';
import '../vhr/wayback/wayback.dart';
import '../vhr/wayback/wayback_screen.dart';
import 'imint_reports.dart' show ImintReportSettingsScreen;
import 'vhr_image.dart';
import 'vhr_shared.dart';

// En la ficha de un sitio: el interruptor «Zona activa» y la sección de alta
// resolución (catálogo con lo gratuito primero, compra con el precio a la
// vista, pedidos e imágenes del sitio). Lee el ImintBoard y el VhrBoard de la
// pizarra y publica ImintActivate, VhrCue y VhrBuy.

Widget _note(String text, {IconData icon = Icons.info_outline_rounded, Tone tone = Tone.amber, Widget? action}) =>
    Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(color: tone.bg, borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: tone.fg),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text, style: Txt.body.copyWith(fontSize: 12.5, height: 1.35)),
                ?action,
              ],
            ),
          ),
        ],
      ),
    );

/// Píldora pequeña de estado (precio, «Gratis», «Procesando»…).
class VhrPill extends StatelessWidget {
  const VhrPill({super.key, required this.text, required this.tone, this.icon});
  final String text;
  final Tone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(8, 3, 9, 3),
    decoration: BoxDecoration(color: tone.bg, borderRadius: BorderRadius.circular(99)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon case final i?) ...[Icon(i, size: 12, color: tone.fg), const SizedBox(width: 4)],
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Txt.label.copyWith(fontSize: 11.5, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

// ──────────────────────────────────────────────────────────── Zona activa ──

/// El interruptor «Zona activa» de un sitio, con la insignia de las
/// automáticas.
class ImintActiveCard extends StatefulWidget {
  const ImintActiveCard({super.key, required this.site, required this.imint, required this.bus, required this.now});
  final ImintSite site;
  final ImintBoard imint;
  final EventBus bus;
  final DateTime Function() now;

  @override
  State<ImintActiveCard> createState() => _ImintActiveCardState();
}

class _ImintActiveCardState extends State<ImintActiveCard> {
  /// Lo que pidió el usuario mientras el vigía no lo refleja.
  bool? _want;

  ImintActiveZone? get _zone => widget.imint.active.where((z) => z.siteId == widget.site.id).firstOrNull;

  @override
  void didUpdateWidget(ImintActiveCard old) {
    super.didUpdateWidget(old);
    if (_want != null && _want == (_zone != null)) _want = null;
  }

  void _set(bool on) {
    setState(() => _want = on);
    widget.bus.publish(ImintActivate(source: 'ui', at: widget.now(), siteId: widget.site.id, active: on));
  }

  @override
  Widget build(BuildContext context) {
    final zone = _zone;
    final on = _want ?? zone != null;
    final until = zone?.until;
    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.track_changes_rounded, size: 20, color: on ? Tone.red.fg : Ui.inkSoft),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Zona activa', style: Txt.label.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(
                      vhrAllowed(widget.site)
                          ? 'Más vueltas, alta resolución cada 12 h y sitio fijo en cada informe.'
                          : 'Más vueltas y sitio fijo en cada informe (solo a 10\u00A0m).',
                      style: Txt.bodySoft.copyWith(fontSize: 12),
                    ),
                  ],
                ),
              ),
              Switch(key: const ValueKey('imint-active'), value: on, onChanged: _set),
            ],
          ),
          if (zone != null && on) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 32),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (zone.auto)
                    VhrPill(
                      text: until == null ? 'Automática' : 'Automática hasta el ${vhrDayShort(until)}',
                      tone: Tone.amber,
                      icon: Icons.bolt_rounded,
                    )
                  else
                    VhrPill(text: 'Fijada el ${vhrDayShort(zone.since)}', tone: Tone.blue, icon: Icons.push_pin_outlined),
                  if (zone.reason.isNotEmpty)
                    Text(zone.reason, style: Txt.bodySoft.copyWith(fontSize: 12), maxLines: 2),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────── Alta resolución ──

String _status(String s) => switch (s) {
  VhrService.ordered => 'Pedida',
  VhrService.processing => 'Procesando',
  VhrService.downloading => 'Descargando',
  VhrService.ready => 'Lista',
  VhrService.failed => 'Falló',
  _ => s,
};

Tone _statusTone(String s) => switch (s) {
  VhrService.ready => Tone.green,
  VhrService.failed => Tone.red,
  _ => Tone.amber,
};

/// La sección «Alta resolución» de la ficha de un sitio.
class VhrSiteSection extends StatefulWidget {
  const VhrSiteSection({super.key, required this.site, required this.board, required this.bus, required this.now});
  final ImintSite site;
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  /// Cuánto se espera la respuesta de una búsqueda.
  static const wait = Duration(minutes: 3);

  /// Candidatas que se ven sin pedir más.
  static const shown = 5;

  @override
  State<VhrSiteSection> createState() => _VhrSiteSectionState();
}

class _VhrSiteSectionState extends State<VhrSiteSection> {
  bool _searching = false;
  String? _searchNote;
  bool _all = false;
  Timer? _timer;
  StreamSubscription<VhrCatalog>? _sub;

  ImintSite get _site => widget.site;

  @override
  void initState() {
    super.initState();
    _sub = widget.bus.on<VhrCatalog>().where((c) => c.siteId == _site.id).listen((c) {
      if (!mounted) return;
      _timer?.cancel();
      setState(() {
        _searching = false;
        _searchNote =
            c.failed ?? (c.candidates.isEmpty ? 'Sin imágenes de alta resolución de este sitio en las fuentes.' : null);
      });
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _timer?.cancel();
    super.dispose();
  }

  void _search() {
    widget.bus.publish(VhrCue(source: 'ui', at: widget.now(), site: _site, reason: 'manual'));
    _timer?.cancel();
    _timer = Timer(VhrSiteSection.wait, () {
      if (mounted && _searching) {
        setState(() {
          _searching = false;
          _searchNote = 'Sin respuesta del centro de alta resolución.';
        });
      }
    });
    setState(() {
      _searching = true;
      _searchNote = null;
    });
  }

  bool _free(VhrCandidate c) => c.openData || (VhrService.current?.isFree(_site.id, c.id) ?? false);

  void _snack(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  void _view(VhrCandidate c) {
    widget.bus.publish(VhrBuy(source: 'ui', at: widget.now(), siteId: _site.id, candidate: c, aoi: vhrAoiOf(_site)));
    _snack('Bajando la imagen gratuita de ${c.provider}…');
  }

  Future<void> _buy(VhrCandidate c, VhrBoard? hub) async {
    final aoi = await showVhrBuyDialog(context, site: _site, candidate: c, hub: hub);
    if (aoi == null || !mounted) return;
    widget.bus.publish(VhrBuy(source: 'ui', at: widget.now(), siteId: _site.id, candidate: c, aoi: aoi));
    _snack('Pedido enviado: su estado sale en «Pedidos».');
  }

  void _open(VhrImage im) =>
      VhrImageScreen.open(context, board: widget.board, bus: widget.bus, now: widget.now, image: im, siteName: _site.name);

  Widget _header(String text) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 8),
    child: Text(text, style: Txt.caption.copyWith(fontSize: 10.5)),
  );

  Widget _candidate(VhrCandidate c, VhrBoard? hub) {
    final free = _free(c);
    final price = c.priceFor(vhrAoiOf(_site).areaKm2);
    final order = hub?.orders[c.id];
    final image = hub?.images.where((i) => i.candidateId == c.id && i.siteId == _site.id).firstOrNull;
    final cloud = c.cloud;
    final Widget action;
    if (image != null) {
      action = OutlinedButton.icon(
        key: ValueKey('vhr-open:${c.id}'),
        onPressed: () => _open(image),
        icon: const Icon(Icons.open_in_full_rounded, size: 16),
        label: const Text('Abrir'),
      );
    } else if (order != null && order.status != VhrService.failed && order.status != VhrService.ready) {
      action = VhrPill(text: _status(order.status), tone: Tone.amber, icon: Icons.hourglass_top_rounded);
    } else if (free) {
      action = OutlinedButton.icon(
        key: ValueKey('vhr-view:${c.id}'),
        onPressed: () => _view(c),
        icon: const Icon(Icons.download_rounded, size: 16),
        label: Text(order?.status == VhrService.failed ? 'Reintentar' : 'Ver'),
      );
    } else {
      action = FilledButton.icon(
        key: ValueKey('vhr-buy:${c.id}'),
        onPressed: () => _buy(c, hub),
        icon: const Icon(Icons.shopping_cart_outlined, size: 16),
        label: const Text('Comprar…'),
      );
    }
    final thumb = c.thumbnail;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 52,
              height: 52,
              child: thumb == null
                  ? ColoredBox(
                      color: Ui.track,
                      child: Icon(c.sar ? Icons.radar_rounded : Icons.satellite_alt_outlined, size: 22, color: Ui.inkSoft),
                    )
                  : Image.network(
                      thumb,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => ColoredBox(
                        color: Ui.track,
                        child: Icon(c.sar ? Icons.radar_rounded : Icons.satellite_alt_outlined, size: 22, color: Ui.inkSoft),
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        '${c.provider} · ${vhrGsd(c.gsdM)}',
                        style: Txt.label.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (free)
                      const VhrPill(text: 'Gratis', tone: Tone.green)
                    else
                      VhrPill(text: price == null ? 'Sin precio' : '≈\u00A0${vhrMoney(price)}', tone: Tone.neutral),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    vhrStamp(c.capturedAt),
                    vhrKind(sar: c.sar),
                    if (cloud != null && !c.sar) 'nubes ${(cloud * 100).round()}\u00A0%',
                  ].join(' · '),
                  style: Txt.caption.copyWith(fontSize: 11, letterSpacing: 0),
                ),
                if (c.license.isNotEmpty)
                  Text(
                    'Licencia: ${c.license}',
                    style: Txt.caption.copyWith(fontSize: 10.5, letterSpacing: 0),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                const SizedBox(height: 6),
                action,
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _order(VhrOrderUpdate o, VhrCandidate? c) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                c == null ? o.candidateId : '${c.provider} · ${vhrGsd(c.gsdM)} · ${vhrDay(c.capturedAt)}',
                style: Txt.label.copyWith(fontSize: 13),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                [
                  'actualizado ${vhrStamp(o.at)}',
                  if (o.costUsd case final v? when v > 0) vhrMoney(v),
                ].join(' · '),
                style: Txt.caption.copyWith(fontSize: 10.5, letterSpacing: 0),
              ),
              if (o.note case final n? when n.isNotEmpty)
                Text(n, style: Txt.body.copyWith(fontSize: 12, color: Ui.inkSoft), maxLines: 3),
            ],
          ),
        ),
        const SizedBox(width: 8),
        VhrPill(text: _status(o.status), tone: _statusTone(o.status)),
      ],
    ),
  );

  Widget _imageTile(VhrImage im, VhrAnalysis? a, double width) {
    final counts = vhrCounts(a);
    final total = counts.values.fold(0, (s, n) => s + n);
    final state = a == null ? 'sin recuadros' : '$total objetos · ${a.reviewed ? 'revisado' : 'sin revisar'}';
    return SizedBox(
      width: width,
      child: InkWell(
        key: ValueKey('vhr-image:${im.id}'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => _open(im),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: AspectRatio(
                aspectRatio: 1,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    VhrBoxesView(image: im, analysis: a, labels: false, cacheWidth: 480),
                    if (vhrPersonalOnly(im))
                      Positioned(
                        left: 6,
                        top: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: const Color(0xB3000000), borderRadius: BorderRadius.circular(99)),
                          child: Text(
                            'Uso personal',
                            style: Txt.label.copyWith(fontSize: 10, color: Colors.white, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${im.provider} · ${vhrGsd(im.gsdM)}',
              style: Txt.label.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              '${vhrDay(im.capturedAt)} · $state',
              style: Txt.caption.copyWith(fontSize: 10.5, letterSpacing: 0),
              maxLines: 2,
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _catalog(VhrBoard? hub) {
    final list = hub?.catalog[_site.id] ?? const <VhrCandidate>[];
    // Gratis primero (el centro ya las ordena así; aquí por si acaso).
    final ordered = [...list.where(_free), ...list.where((c) => !_free(c))];
    final freeCount = list.where(_free).length;
    final shown = _all ? ordered : ordered.take(VhrSiteSection.shown).toList();
    return [
      _header(list.isEmpty ? 'CATÁLOGO' : 'CATÁLOGO · ${list.length} (${freeCount == 1 ? '1 gratis' : '$freeCount gratis'})'),
      if (list.isEmpty)
        Text(
          hub == null
              ? 'El centro de alta resolución aún no ha dado su estado.'
              : 'Sin candidatas todavía: «Buscar ahora» mira todas las fuentes (gratis).',
          style: Txt.bodySoft.copyWith(fontSize: 12.5),
        ),
      for (final (i, c) in shown.indexed) ...[
        if (i > 0) Divider(height: 1, color: Ui.line),
        _candidate(c, hub),
      ],
      if (ordered.length > shown.length)
        TextButton(
          onPressed: () => setState(() => _all = true),
          child: Text('Ver ${ordered.length - shown.length} más'),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (!vhrAllowed(_site)) {
      return _note(
        imintUserSite(_site.id)
            ? 'Alta resolución: los sitios propios se vigilan solo a 10\u00A0m.'
            : 'Alta resolución solo en el lado ruso o bielorruso: este sitio se vigila a 10\u00A0m.',
        icon: Icons.satellite_alt_outlined,
        tone: Tone.neutral,
      );
    }
    final hub = widget.board.latest<VhrBoard>();
    final hasKey = hub?.hasKey ?? false;
    final catalog = hub?.catalog[_site.id] ?? const <VhrCandidate>[];
    final orders = [
      for (final o in hub?.orders.values ?? const <VhrOrderUpdate>[])
        if (o.siteId == _site.id) o,
    ]..sort((a, b) => b.at.compareTo(a.at));
    final images = [
      for (final i in hub?.images ?? const <VhrImage>[])
        if (i.siteId == _site.id) i,
    ];
    final cap = hub?.capMonthUsd ?? 0;
    return Column(
      key: const ValueKey('vhr-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SurfaceCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CardHeader(
                tag: const TagPill(icon: Icons.satellite_alt_rounded, label: 'Submétrica · 30–70 cm', tone: Tone.violet),
                trailing: hasKey ? 'SkyFi conectado' : 'Solo gratis',
                trailingColor: hasKey ? Ui.accent : Ui.inkSoft,
              ),
              const SizedBox(height: 10),
              Text(
                'Aquí sí se cuentan aviones, vehículos y barcos. Primero lo gratuito; lo de pago, solo si lo confirmas.',
                style: Txt.body.copyWith(fontSize: 13.5),
              ),
              if (!hasKey) ...[
                const SizedBox(height: 10),
                _note(
                  'Sin clave de SkyFi solo hay fuentes gratuitas (datos abiertos y Esri Wayback). Comprar es opcional '
                  'y de pago.',
                  action: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                      onPressed: () => KeysScreen.open(context),
                      child: const Text('Fuentes y claves'),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    key: const ValueKey('vhr-search'),
                    onPressed: _searching ? null : _search,
                    icon: const Icon(Icons.travel_explore_rounded, size: 18),
                    label: Text(_searching ? 'Buscando…' : 'Buscar ahora'),
                  ),
                  if (Wayback.allowed(_site))
                    OutlinedButton.icon(
                      key: const ValueKey('vhr-wayback'),
                      onPressed: () => WaybackScreen.open(context, site: _site, bus: widget.bus),
                      icon: const Icon(Icons.history_rounded, size: 18),
                      label: const Text('Historial submétrico (Esri Wayback)'),
                    ),
                ],
              ),
              if (_searching) ...[
                const SizedBox(height: 10),
                const LinearProgressIndicator(minHeight: 2),
                const SizedBox(height: 4),
                Text('Mirando el catálogo de todas las fuentes (no cuesta nada)…', style: Txt.bodySoft.copyWith(fontSize: 12)),
              ],
              if (_searchNote case final n?) ...[
                const SizedBox(height: 8),
                Text(n, style: Txt.body.copyWith(fontSize: 12.5, color: Ui.inkSoft)),
              ],
              ..._catalog(hub),
              if (orders.isNotEmpty) ...[
                _header('PEDIDOS · ${orders.length}'),
                for (final o in orders) _order(o, catalog.where((c) => c.id == o.candidateId).firstOrNull),
              ],
            ],
          ),
        ),
        const SizedBox(height: Ui.gap),
        SurfaceCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CardHeader(
                tag: const TagPill(icon: Icons.photo_library_outlined, label: 'Imágenes del sitio', tone: Tone.blue),
                trailing: images.isEmpty ? 'ninguna' : (images.length == 1 ? '1 imagen' : '${images.length} imágenes'),
                trailingColor: Ui.inkSoft,
              ),
              const SizedBox(height: 12),
              if (images.isEmpty)
                Text(
                  'Aún no hay imágenes submétricas de este sitio en el móvil.',
                  style: Txt.bodySoft.copyWith(fontSize: 12.5),
                )
              else
                LayoutBuilder(
                  builder: (context, box) {
                    final w = (box.maxWidth - 12) / 2;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 14,
                      children: [for (final im in images) _imageTile(im, hub?.analyses[im.id], w)],
                    );
                  },
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      cap <= 0
                          ? 'Tope mensual de compra: 0 USD (no se compra nada).'
                          : 'Tope mensual: ${vhrMoney(hub?.spentMonthUsd ?? 0)} gastados de ${vhrMoney(cap)}.',
                      style: Txt.caption.copyWith(fontSize: 11, letterSpacing: 0),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('vhr-settings'),
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                    onPressed: () => ImintReportSettingsScreen.open(context, board: widget.board, bus: widget.bus, now: widget.now),
                    child: const Text('Ajustes'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────── Diálogo de compra ──

/// Confirma una compra con el precio, la licencia y el tope a la vista.
/// Devuelve el recuadro elegido, o null si no se compra.
Future<VhrAoi?> showVhrBuyDialog(
  BuildContext context, {
  required ImintSite site,
  required VhrCandidate candidate,
  required VhrBoard? hub,
}) => showDialog<VhrAoi>(
  context: context,
  builder: (_) => _BuyDialog(site: site, candidate: candidate, hub: hub),
);

class _BuyDialog extends StatefulWidget {
  const _BuyDialog({required this.site, required this.candidate, required this.hub});
  final ImintSite site;
  final VhrCandidate candidate;
  final VhrBoard? hub;

  @override
  State<_BuyDialog> createState() => _BuyDialogState();
}

class _BuyDialogState extends State<_BuyDialog> {
  double _km = 1;

  Widget _row(String k, String v, {bool strong = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 112, child: Text(k, style: Txt.body.copyWith(fontSize: 13, color: Ui.inkSoft))),
        Expanded(
          child: Text(
            v,
            style: Txt.body.copyWith(fontSize: strong ? 15 : 13, fontWeight: strong ? FontWeight.w700 : FontWeight.w400),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = widget.candidate;
    final hub = widget.hub;
    final aoi = vhrAoiOf(widget.site, km: _km);
    final price = c.priceFor(aoi.areaKm2);
    final cap = hub?.capMonthUsd ?? 0;
    final spent = hub?.spentMonthUsd ?? 0;
    final perKm2 = c.pricePerKm2;
    final min = c.minKm2;
    final String? stop = !(hub?.hasKey ?? false)
        ? 'Falta la clave de SkyFi (Fuentes y claves).'
        : price == null
        ? 'Sin precio en el catálogo: no se compra.'
        : cap <= 0
        ? 'Tu tope mensual es 0 USD: no se compra nada. Súbelo en los ajustes.'
        : spent + price > cap + 1e-9
        ? 'Pasa del tope mensual (${vhrMoney(spent)} gastados de ${vhrMoney(cap)}): no se compraría.'
        : null;
    return AlertDialog(
      title: const Text('Comprar imagen'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                c.sensor.isEmpty ? c.provider : '${c.provider} · ${c.sensor}',
                style: Txt.title.copyWith(fontSize: 17),
              ),
              const SizedBox(height: 2),
              Text(
                '${vhrGsd(c.gsdM)} · ${vhrKind(sar: c.sar)} · ${vhrStamp(c.capturedAt)}',
                style: Txt.bodySoft.copyWith(fontSize: 12.5),
              ),
              const SizedBox(height: 14),
              Text('RECUADRO', style: Txt.caption),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                children: [
                  for (final km in const [1.0, 2.0])
                    ChoiceChip(
                      key: ValueKey('vhr-km:${km.round()}'),
                      label: Text('${km.round()} × ${km.round()} km'),
                      selected: _km == km,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _km = km),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              _row('Precio estimado', price == null ? 'sin precio' : vhrMoney(price), strong: true),
              if (perKm2 != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    '${vhrMoney(perKm2)} por km²'
                    '${min == null ? '' : ' · mínimo ${vhrNum(min)} km²: se paga al menos el mínimo'}.',
                    style: Txt.caption.copyWith(fontSize: 11, letterSpacing: 0),
                  ),
                ),
              _row('Licencia', c.license.isEmpty ? 'la del proveedor (uso con crédito)' : c.license),
              _row('Tope del mes', cap <= 0 ? '0 USD' : '${vhrMoney(spent)} gastados de ${vhrMoney(cap)}'),
              const SizedBox(height: 8),
              _note(
                'Se cobrará en tu cuenta de SkyFi. SkyFi da el precio exacto antes de pedir: si pasa del tope, no se '
                'compra.',
                icon: Icons.payments_outlined,
              ),
              if (stop != null) ...[
                const SizedBox(height: 10),
                Text(stop, style: Txt.body.copyWith(fontSize: 12.5, color: Tone.red.fg)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(key: const ValueKey('vhr-buy-cancel'), onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          key: const ValueKey('vhr-buy-confirm'),
          onPressed: stop == null ? () => Navigator.pop(context, aoi) : null,
          child: const Text('Comprar'),
        ),
      ],
    );
  }
}
