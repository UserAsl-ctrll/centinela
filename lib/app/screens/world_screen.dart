import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../map/map_view.dart';
import '../map/world_map.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';

/// Pestaña principal: el vigía mundial (OSINT). Estado del mundo en una
/// cifra, mapa de lo que pasa, lo nuevo, el pulso de la prensa y las fuentes.
class WorldScreen extends StatelessWidget {
  const WorldScreen({super.key, required this.board, required this.bus, this.now = DateTime.now});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  static const title = 'Vigía mundial';

  /// Máximo de filas en "Activo ahora" (el resto, en el mapa).
  static const activeRows = 12;

  /// Borrar el historial pide confirmación: no se puede deshacer.
  Future<void> _confirmClear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Borrar el historial de inteligencia?'),
        content: const Text(
          'Se borran los sucesos y las series guardadas en este móvil. El vigía vuelve a empezar desde '
          'cero y no avisará de lo que ya esté pasando. No se puede deshacer.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Borrar')),
        ],
      ),
    );
    if (ok != true) return;
    bus.publish(WorldClearHistory(source: 'ui', at: now()));
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Historial borrado')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final snap = board.latest<WorldSnapshot>();
    final t = now();
    final changed = snap == null ? const <WorldItem>[] : snap.changed.toList();
    final active = snap == null
        ? const <WorldItem>[]
        : snap.items.where((i) => i.change == WorldChange.none && i.level != WorldLevel.low).take(activeRows).toList();
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, Ui.navClearance),
        children: [
          _Header(onRefresh: () => bus.publish(WorldRefresh(source: 'ui', at: now()))),
          const SizedBox(height: 16),
          if (snap == null)
            const _Waiting()
          else ...[
            _StatusCard(snap, t),
            const SizedBox(height: Ui.gap),
            _MapCard(items: snap.items),
            if (changed.isNotEmpty) ...[
              const SizedBox(height: Ui.gap),
              _ItemsCard(icon: Icons.fiber_new_rounded, label: 'Lo nuevo', tone: Tone.violet, items: changed, now: t),
            ],
            const SizedBox(height: Ui.gap),
            _ItemsCard(
              icon: Icons.warning_amber_rounded,
              label: 'Activo ahora',
              tone: Tone.amber,
              items: active,
              now: t,
              empty: 'Nada grave activo fuera de lo nuevo. Los sucesos leves están en el mapa.',
            ),
            if (snap.pulse != null || snap.headlines.isNotEmpty) ...[
              const SizedBox(height: Ui.gap),
              _PulseCard(snap, t),
            ],
            if (snap.baselines.isNotEmpty) ...[
              const SizedBox(height: Ui.gap),
              _BaselinesCard(snap.baselines),
            ],
            const SizedBox(height: Ui.gap),
            _FeedsCard(snap, onClear: () => _confirmClear(context)),
          ],
        ],
      ),
    );
  }
}

// ----------------------------------------------------------------- ayudas --

Tone toneOf(WorldLevel l) => switch (l) {
  WorldLevel.low => Tone.green,
  WorldLevel.elevated => Tone.amber,
  WorldLevel.high => Tone.red,
  WorldLevel.critical => Tone.red,
};

String levelName(WorldLevel l) => switch (l) {
  WorldLevel.low => 'Bajo',
  WorldLevel.elevated => 'Medio',
  WorldLevel.high => 'Alto',
  WorldLevel.critical => 'Crítico',
};

IconData hazardIcon(WorldHazard h) => switch (h) {
  WorldHazard.earthquake => Icons.vibration_rounded,
  WorldHazard.tsunami => Icons.waves_rounded,
  WorldHazard.cyclone => Icons.air_rounded,
  WorldHazard.flood => Icons.water_drop_rounded,
  WorldHazard.volcano => Icons.terrain_rounded,
  WorldHazard.wildfire => Icons.local_fire_department_rounded,
  WorldHazard.drought => Icons.wb_sunny_rounded,
  WorldHazard.storm => Icons.bolt_rounded,
  WorldHazard.heat => Icons.thermostat_rounded,
  WorldHazard.space => Icons.satellite_alt_rounded,
  WorldHazard.unrest => Icons.campaign_rounded,
  WorldHazard.signal => Icons.insights_rounded,
};

/// "hace 5 min", "hace 3 h", "hace 2 d".
String fmtAgo(DateTime at, DateTime now) {
  final d = now.difference(at);
  if (d.inMinutes < 1) return 'ahora';
  if (d.inMinutes < 60) return 'hace ${d.inMinutes} min';
  if (d.inHours < 48) return 'hace ${d.inHours} h';
  return 'hace ${d.inDays} d';
}

String _band(int index) => index < 15
    ? 'Calma'
    : index < 35
    ? 'Vigilancia'
    : index < 60
    ? 'Tensión'
    : 'Crisis';

Tone _bandTone(int index) => index < 15
    ? Tone.green
    : index < 35
    ? Tone.blue
    : index < 60
    ? Tone.amber
    : Tone.red;

// ---------------------------------------------------------------- tarjetas --

class _Header extends StatelessWidget {
  const _Header({required this.onRefresh});
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          Icon(Icons.public_rounded, size: 22, color: Ui.ink),
          const SizedBox(width: 6),
          Expanded(
            child: Text(WorldScreen.title, style: Txt.title.copyWith(fontSize: 19), overflow: TextOverflow.ellipsis),
          ),
          RoundOutlineButton(icon: Icons.refresh_rounded, tooltip: 'Actualizar', onPressed: onRefresh),
        ],
      ),
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting();

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const TagPill(icon: Icons.travel_explore_rounded, label: 'Buscando', tone: Tone.blue),
          const SizedBox(height: 14),
          Text('Revisando las fuentes del mundo…', style: Txt.headline.copyWith(fontSize: 20)),
          const SizedBox(height: 8),
          Text(
            'Desastres de la ONU y la UE, terremotos, satélites de la NASA, clima espacial y la prensa '
            'mundial. Hace falta conexión la primera vez; después, lo último se guarda para verlo sin red.',
            style: Txt.bodySoft,
          ),
        ],
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard(this.s, this.now);
  final WorldSnapshot s;
  final DateTime now;

  String _summary() {
    final serious = s.items.where((i) => i.level.index >= WorldLevel.high.index).toList();
    final red = serious.where((i) => i.level == WorldLevel.critical).length;
    final fresh = s.changed.length;
    final parts = <String>[
      if (serious.isEmpty)
        'Ningún suceso grave activo.'
      else
        '${serious.length} ${serious.length == 1 ? 'suceso grave activo' : 'sucesos graves activos'}'
            '${red > 0 ? ' ($red en rojo)' : ''}.',
      if (fresh > 0) '$fresh ${fresh == 1 ? 'novedad' : 'novedades'} en 12 h.',
      if (s.pulse case final p? when p.level != WorldLevel.low)
        'La prensa habla de conflicto ×${fmt1(p.ratio)} de lo normal.',
      switch (s.trend) {
        WorldTrend.worse => 'Empeora desde la última revisión.',
        WorldTrend.better => 'Mejora desde la última revisión.',
        WorldTrend.steady => '',
      },
    ];
    return parts.where((p) => p.isNotEmpty).join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final tone = _bandTone(s.index);
    final near = s.items.where((i) => i.isNear && i.level != WorldLevel.low).toList();
    final trendIcon = switch (s.trend) {
      WorldTrend.worse => Icons.trending_up_rounded,
      WorldTrend.better => Icons.trending_down_rounded,
      WorldTrend.steady => Icons.trending_flat_rounded,
    };
    final checked = s.checkedAt.toLocal();
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Wrap: en un móvil estrecho o con letra grande, «Sin conexión» baja de línea.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 8,
            children: [
              TagPill(icon: Icons.public_rounded, label: 'Estado del mundo', tone: tone),
              if (s.fromCache)
                const TagPill(icon: Icons.cloud_off_rounded, label: 'Sin conexión', tone: Tone.neutral),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Caption('Ahora'),
                    const SizedBox(height: 6),
                    Text(_band(s.index), style: Txt.headline),
                    const SizedBox(height: 6),
                    Text(_summary(), style: Txt.bodySoft),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ScoreRing(score: s.index / 10, label: '${s.index}', tone: tone, icon: trendIcon),
            ],
          ),
          if (near.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: Tone.red.bg, borderRadius: BorderRadius.circular(Ui.rInner)),
              child: Row(
                children: [
                  Icon(Icons.near_me_rounded, size: 16, color: Tone.red.fg),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Cerca de ti: ${near.first.title} a ${near.first.distanceKm!.round()} km',
                      style: Txt.label.copyWith(fontSize: 13, color: Tone.red.fg),
                    ),
                  ),
                ],
              ),
            ),
          ],
          Divider(height: 28, color: Ui.line),
          Text(
            s.fromCache
                ? 'Datos guardados de las ${fmtClock(checked)} (${fmtAgo(s.checkedAt, now)}).'
                : 'Revisado a las ${fmtClock(checked)}'
                      '${s.nextCheckAt == null ? '' : ' · próxima a las ${fmtClock(s.nextCheckAt!.toLocal())}'}.',
            style: Txt.bodySoft.copyWith(fontSize: 12, color: Ui.inkFaint),
          ),
        ],
      ),
    );
  }
}

/// Mapa del mundo con un punto por suceso (color y tamaño según el nivel).
class _MapCard extends StatefulWidget {
  const _MapCard({required this.items});
  final List<WorldItem> items;

  @override
  State<_MapCard> createState() => _MapCardState();
}

class _MapCardState extends State<_MapCard> {
  final _map = WorldMapAsset.load();
  final _cam = MapController();

  @override
  void dispose() {
    _cam.dispose();
    super.dispose();
  }

  static double _radius(WorldLevel l) => switch (l) {
    WorldLevel.low => 3,
    WorldLevel.elevated => 4.5,
    WorldLevel.high => 6,
    WorldLevel.critical => 7.5,
  };

  Widget _dot(WorldItem i, Size size) {
    final o = _cam.geoToScreen(i.point!, size);
    final r = _radius(i.level);
    return Positioned(
      left: o.dx - r,
      top: o.dy - r,
      child: Container(
        width: r * 2,
        height: r * 2,
        decoration: BoxDecoration(
          color: toneOf(i.level).fg,
          shape: BoxShape.circle,
          border: Border.all(color: Ui.card, width: i.isNear ? 2.5 : 1.2),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Los más graves, encima.
    final dots = widget.items.where((i) => i.point != null).toList()
      ..sort((a, b) => a.level.index - b.level.index);
    return SurfaceCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
            child: Row(
              children: [
                const TagPill(icon: Icons.map_outlined, label: 'Mapa', tone: Tone.blue),
                const Spacer(),
                Text('${dots.length} en el mapa', style: Txt.bodySoft.copyWith(fontSize: 12)),
              ],
            ),
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(Ui.rInner),
            child: SizedBox(
              height: 190,
              child: FutureBuilder<WorldMap>(
                future: _map,
                builder: (context, snap) {
                  final map = snap.data;
                  if (map == null) return ColoredBox(color: MapColors.ocean);
                  return LayoutBuilder(
                    builder: (context, box) {
                      final size = box.biggest;
                      // El mundo entero a lo ancho, centrado algo al norte (donde hay más tierra).
                      _cam.set(0.5, 0.45, log(max(size.width, 64.0) / 256) / ln2);
                      return Stack(
                        children: [
                          Positioned.fill(
                            // Solo para mirar: el gesto de arrastre es de la lista.
                            child: IgnorePointer(child: WorldMapView(map: map, controller: _cam)),
                          ),
                          for (final i in dots) _dot(i, size),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ItemsCard extends StatelessWidget {
  const _ItemsCard({
    required this.icon,
    required this.label,
    required this.tone,
    required this.items,
    required this.now,
    this.empty,
  });
  final IconData icon;
  final String label;
  final Tone tone;
  final List<WorldItem> items;
  final DateTime now;
  final String? empty;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TagPill(icon: icon, label: label, tone: tone),
          if (items.isEmpty && empty != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(empty!, style: Txt.bodySoft),
            ),
          for (final i in items) _ItemRow(i, now),
        ],
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow(this.i, this.now);
  final WorldItem i;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final tone = toneOf(i.level);
    final strong = i.level == WorldLevel.critical;
    final meta = [
      // Lo que no es un hecho lo dice delante: «Indicio», «Previsión».
      if (i.claim != Claim.fact) i.claim.label,
      ?i.place,
      fmtAgo(i.at, now),
      if (i.distanceKm case final km?) '${km.round()} km',
    ].join(' · ');
    return InkWell(
      onTap: () => _ItemSheet.show(context, i, now),
      borderRadius: BorderRadius.circular(Ui.rInner),
      child: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconSquare(
              icon: hazardIcon(i.hazard),
              color: strong ? tone.fg : tone.bg,
              iconColor: strong ? Ui.card : tone.fg,
              size: 34,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    i.title,
                    style: Txt.label.copyWith(fontWeight: FontWeight.w600, fontSize: 14),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(meta, style: Txt.bodySoft, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              switch (i.change) {
                WorldChange.fresh => 'Nuevo',
                WorldChange.escalated => 'Empeora',
                WorldChange.none => levelName(i.level),
              },
              style: Txt.caption.copyWith(letterSpacing: 0, color: tone.fg, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ficha de un suceso: qué es, dónde, cuándo y el enlace a la fuente.
class _ItemSheet extends StatelessWidget {
  const _ItemSheet(this.i, this.now);
  final WorldItem i;
  final DateTime now;

  static Future<void> show(BuildContext context, WorldItem i, DateTime now) =>
      showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => _ItemSheet(i, now));

  @override
  Widget build(BuildContext context) {
    final tone = toneOf(i.level);
    final local = i.at.toLocal();
    final date =
        '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')} a las ${fmtClock(local)}';
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                TagPill(icon: hazardIcon(i.hazard), label: 'Nivel ${levelName(i.level).toLowerCase()}', tone: tone),
                if (i.isNear) const TagPill(icon: Icons.near_me_rounded, label: 'Cerca de ti', tone: Tone.red),
                TagPill(
                  icon: i.claim == Claim.fact ? Icons.fact_check_outlined : Icons.help_outline_rounded,
                  label: i.claim.label,
                  tone: i.claim == Claim.fact ? Tone.neutral : Tone.violet,
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(i.title, style: Txt.headline.copyWith(fontSize: 21)),
            const SizedBox(height: 8),
            Text(
              [
                ?i.place,
                if (i.distanceKm case final km?) 'a ${km.round()} km de ti',
                '$date (${fmtAgo(i.at, now)})',
              ].join(' · '),
              style: Txt.bodySoft,
            ),
            if (i.detail.isNotEmpty) ...[const SizedBox(height: 12), Text(i.detail, style: Txt.prose)],
            const SizedBox(height: 12),
            Text(
              'Fuente: ${_feedName(i.feed)} · capa ${i.layer.letter}, ${i.layer.label.toLowerCase()}',
              style: Txt.bodySoft.copyWith(fontSize: 12),
            ),
            const SizedBox(height: 4),
            Text(
              'Verificación ${i.verification.letter} · ${i.verification.label}: ${i.verification.meaning.toLowerCase()}.',
              style: Txt.bodySoft.copyWith(fontSize: 12),
            ),
            if (i.url case final url?) ...[const SizedBox(height: 12), _LinkRow(url)],
          ],
        ),
      ),
    );
  }

  static String _feedName(String id) => switch (id) {
    'gdacs' => 'GDACS (ONU y Comisión Europea)',
    'usgs' => 'USGS (Servicio Geológico de EE. UU.)',
    'eonet' => 'NASA EONET',
    'swpc' => 'NOAA, centro de clima espacial',
    'gdelt' => 'GDELT (prensa mundial)',
    _ => id,
  };
}

/// Enlace que se puede seleccionar y copiar (la app no abre el navegador).
class _LinkRow extends StatelessWidget {
  const _LinkRow(this.url);
  final String url;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: SelectableText(url, maxLines: 2, style: Txt.bodySoft.copyWith(fontSize: 12)),
        ),
        const SizedBox(width: 8),
        RoundOutlineButton(
          icon: Icons.copy_rounded,
          tooltip: 'Copiar enlace',
          onPressed: () {
            Clipboard.setData(ClipboardData(text: url));
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Enlace copiado')));
          },
        ),
      ],
    );
  }
}

/// Pulso de la prensa: pico de noticias de conflicto y titulares recientes.
class _PulseCard extends StatelessWidget {
  const _PulseCard(this.s, this.now);
  final WorldSnapshot s;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final p = s.pulse;
    final tone = p == null ? Tone.neutral : toneOf(p.level);
    final hasBars = p != null && p.bars.whereType<double>().length >= 2;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TagPill(icon: Icons.campaign_rounded, label: 'Pulso de la prensa', tone: tone),
          if (p != null) ...[
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      BigNumber(value: '×${fmt1(p.ratio)}'),
                      const SizedBox(height: 4),
                      Text(
                        'noticias de guerra, ataques y evacuaciones frente a lo normal',
                        style: Txt.bodySoft.copyWith(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                if (hasBars) SizedBox(width: 140, child: MiniBarChart(values: p.bars, tone: tone)),
              ],
            ),
          ],
          if (s.headlines.isNotEmpty) ...[
            Divider(height: 28, color: Ui.line),
            const Caption('Titulares de las últimas 6 h'),
            for (final h in s.headlines.take(5))
              InkWell(
                onTap: () => showModalBottomSheet<void>(
                  context: context,
                  builder: (_) => SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(h.title, style: Txt.title),
                          const SizedBox(height: 8),
                          Text([?h.domain, fmtAgo(h.at, now)].join(' · '), style: Txt.bodySoft),
                          const SizedBox(height: 12),
                          _LinkRow(h.url),
                        ],
                      ),
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(h.title, style: Txt.label.copyWith(fontSize: 14), maxLines: 2, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 2),
                      Text([?h.domain, fmtAgo(h.at, now)].join(' · '), style: Txt.bodySoft.copyWith(fontSize: 12)),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _FeedsCard extends StatelessWidget {
  const _FeedsCard(this.s, {required this.onClear});
  final WorldSnapshot s;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const TagPill(icon: Icons.hub_outlined, label: 'Fuentes abiertas', tone: Tone.neutral),
          for (final f in s.feeds)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                children: [
                  Icon(
                    f.ok ? Icons.check_circle_rounded : Icons.error_rounded,
                    size: 18,
                    color: f.ok ? Tone.green.fg : Tone.red.fg,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(f.name, style: Txt.label.copyWith(fontSize: 14)),
                        if (f.attribution case final a?)
                          Text(
                            'Capa ${f.layer.letter} · $a',
                            style: Txt.bodySoft.copyWith(fontSize: 11, color: Ui.inkFaint),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(f.ok ? '${f.count}' : (f.error ?? 'Falla'), style: Txt.bodySoft.copyWith(fontSize: 12)),
                ],
              ),
            ),
          if (!s.feeds.any((f) => f.layer == IntelLayer.local))
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'La capa de tu país (avisos oficiales y sismos cercanos) se activa cuando el GPS sabe dónde estás.',
                style: Txt.bodySoft.copyWith(fontSize: 12),
              ),
            ),
          const SizedBox(height: 12),
          Text(
            'Gratis y sin cuenta. Si una fuente falla, se mantiene lo último que dio. La historia se guarda '
            'solo en este móvil, más de un año, para comparar con lo normal.',
            style: Txt.bodySoft.copyWith(fontSize: 12, color: Ui.inkFaint),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: onClear,
              icon: const Icon(Icons.delete_outline_rounded, size: 18),
              label: const Text('Borrar historial'),
            ),
          ),
        ],
      ),
    );
  }
}

/// «Lo normal»: cada indicador vigilado frente a su línea base. Mientras
/// aprende, dice cuántas medidas lleva; después, el valor y su franja habitual.
class _BaselinesCard extends StatelessWidget {
  const _BaselinesCard(this.baselines);
  final List<WorldBaseline> baselines;

  static String _n(double v) =>
      (v - v.roundToDouble()).abs() < 0.05 ? v.round().toString() : v.toStringAsFixed(1).replaceAll('.', ',');

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const TagPill(icon: Icons.insights_rounded, label: 'Lo normal', tone: Tone.blue),
          for (final b in baselines)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Text(b.name, style: Txt.label.copyWith(fontSize: 14))),
                  const SizedBox(width: 12),
                  Text(
                    !b.ready
                        ? 'Aprendiendo · ${b.points} de ${b.needed}'
                        : '${_n(b.latest ?? 0)} · normal ${_n(max(b.low!, 0))}–${_n(b.high!)}',
                    style: Txt.bodySoft.copyWith(
                      fontSize: 12,
                      color: (b.score ?? 0).abs() >= 3.5 ? Tone.amber.fg : null,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Text(
            'Cada indicador se compara con sus últimos 60 días. Hacen falta 3 días de datos para saber qué es '
            'normal; lo que se sale mucho aparece arriba como indicio, nunca como hecho.',
            style: Txt.bodySoft.copyWith(fontSize: 12, color: Ui.inkFaint),
          ),
        ],
      ),
    );
  }
}
