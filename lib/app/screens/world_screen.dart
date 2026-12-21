import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai.dart';
import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../../core/imint.dart';
import '../../core/personal.dart';
import '../../core/tension.dart';
import '../../core/warning.dart';
import '../../core/watch_east.dart';
import '../../core/track_record.dart';
import '../map/map_view.dart';
import '../map/world_map.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'ai_sheet.dart';
import 'world_future.dart';
import 'world_home.dart';
import 'world_personal.dart';
import 'world_tension.dart';
import 'world_warning.dart';
import 'intel_hub.dart';
import 'intel_map.dart';
import 'watch_east.dart';
import 'watch_brief.dart';
import 'watch_imint.dart';
import 'satellite_sheet.dart';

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

  @override
  Widget build(BuildContext context) {
    final snap = board.latest<WorldSnapshot>();
    final t = now();
    final changed = snap == null ? const <WorldItem>[] : snap.changed.toList();
    final near = snap?.nearby ?? const <WorldItem>[];
    final nearIds = {for (final i in near) i.id};
    // Lo de cerca ya sale en su tarjeta; aquí, el resto del mundo.
    final active = snap == null
        ? const <WorldItem>[]
        : snap.items.where((i) => i.change == WorldChange.none && !nearIds.contains(i.id)).take(activeRows).toList();
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, Ui.navClearance),
        children: [
          _Header(
            onRefresh: () => bus.publish(WorldRefresh(source: 'ui', at: now())),
          ),
          const SizedBox(height: 16),
          // El briefing del centro de inteligencia va primero: lo esencial de hoy.
          BriefingCard(board: board, now: t),
          const SizedBox(height: Ui.gap),
          // Lo más vigilado: la frontera de Europa con Rusia.
          if (board.latest<EastFlankBoard>() case final east?) ...[
            EastFlankCard(board: east, now: t),
            const SizedBox(height: Ui.gap),
          ],
          if (board.latest<ImintBoard>() case final imint?) ...[
            ImintCard(board: imint, now: t, onOpen: () => ImintScreen.open(context, board: board, bus: bus, now: now)),
            const SizedBox(height: Ui.gap),
          ],
          IntelHubEntry(board: board, bus: bus, now: now),
          const SizedBox(height: Ui.gap),
          WorldMapEntry(board: board, now: now),
          const SizedBox(height: Ui.gap),
          if (snap == null)
            const _Waiting()
          else ...[
            // Primero lo que puede venir y por qué; luego tu familia; después lo que ya pasa.
            FutureSection(
              snapshot: snap,
              now: t,
              onItem: (i) => _ItemSheet.show(context, i, t),
              links: FutureLinks(
                track: TrackRecord.stats(board.latest<PersonalState>()?.forecasts ?? const []),
                onWhatIf: (ctx, set) => WhatIfSheet.show(
                  ctx,
                  board,
                  bus,
                  now,
                  snap.home?.name,
                  initial: countryScenario(set.country, set.countryName),
                ),
              ),
            ),
            if (snap.home != null) ...[
              const SizedBox(height: Ui.gap),
              RingsCard(snapshot: snap, now: t, onItem: (i) => _ItemSheet.show(context, i, t)),
            ],
            if (snap.risk.isNotEmpty) ...[
              const SizedBox(height: Ui.gap),
              RiskCard(risk: snap.risk, items: snap.items, now: t, onItem: (i) => _ItemSheet.show(context, i, t)),
            ],
            if (board.latest<WarningBoard>() case final wb? when wb.countries.isNotEmpty) ...[
              const SizedBox(height: Ui.gap),
              WarningCard(board: wb, now: t),
            ],
            if (snap.impacts.isNotEmpty) ...[const SizedBox(height: Ui.gap), HomeImpactSection(snapshot: snap, now: t)],
            if (board.latest<AiState>() != null) ...[
              const SizedBox(height: Ui.gap),
              AiCard(board: board, bus: bus, now: now),
            ],
            if (board.latest<TensionReport>() case final tr?) ...[
              const SizedBox(height: Ui.gap),
              TensionCard(report: tr, board: board, bus: bus, now: now),
            ],
            if (snap.home != null) ...[
              const SizedBox(height: Ui.gap),
              PersonalCard(board: board, bus: bus, now: now, home: snap.home?.name),
            ],
            if (snap.home != null) ...[const SizedBox(height: Ui.gap), BriefCard(snapshot: snap)],
            if (snap.family case final f?) ...[const SizedBox(height: Ui.gap), _FamilyCard(f)],
            const SizedBox(height: Ui.gap),
            _StatusCard(snap, t),
            const SizedBox(height: Ui.gap),
            _NearCard(snap, near, t),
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
              empty: 'Nada activo en el mundo fuera de lo nuevo.',
            ),
            if (snap.pulse != null || snap.headlines.isNotEmpty) ...[
              const SizedBox(height: Ui.gap),
              _PulseCard(snap, t),
            ],
            if (snap.home != null) ...[const SizedBox(height: Ui.gap), DiscoveriesSection(snapshot: snap, now: t)],
            if (snap.cycle.isNotEmpty) ...[const SizedBox(height: Ui.gap), CycleCard(countries: snap.cycle, now: t)],
            if (snap.calibration.isNotEmpty) ...[const SizedBox(height: Ui.gap), CalibrationSection(cases: snap.calibration, now: t)],
            if (snap.home case final h? when snap.trends.isNotEmpty) ...[
              const SizedBox(height: Ui.gap),
              TrendsCard(trends: snap.trends, home: h.name, now: t),
            ],
            const SizedBox(height: Ui.gap),
            _FeedsCard(snap, onClear: () => bus.publish(WorldClearHistory(source: 'ui', at: now()))),
          ],
        ],
      ),
    );
  }
}

// ------------------------------------------------- nivel familiar e hipótesis --

/// Tu nivel de alerta (1–4), por qué y qué hacer.
class _FamilyCard extends StatelessWidget {
  const _FamilyCard(this.f);
  final FamilyAlert f;

  @override
  Widget build(BuildContext context) {
    final tone = switch (f.level) {
      1 => Tone.green,
      2 => Tone.amber,
      _ => Tone.red,
    };
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: TagPill(icon: Icons.family_restroom_rounded, label: 'Tu familia', tone: tone),
            trailing: 'Nivel ${f.level} · ${f.label}',
            trailingColor: tone.fg,
          ),
          const SizedBox(height: 12),
          for (final r in f.reasons) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(r, style: Txt.body)),
          const SizedBox(height: 8),
          Text('Qué hacer', style: Txt.label),
          const SizedBox(height: 6),
          for (final a in f.actions)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.check_circle_outline_rounded, size: 18, color: tone.fg),
                  const SizedBox(width: 8),
                  Expanded(child: Text(a, style: Txt.body)),
                ],
              ),
            ),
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
  WorldHazard.cyclone => Icons.cyclone_rounded,
  WorldHazard.flood => Icons.water_drop_rounded,
  WorldHazard.volcano => Icons.terrain_rounded,
  WorldHazard.wildfire => Icons.local_fire_department_rounded,
  WorldHazard.drought => Icons.wb_sunny_rounded,
  WorldHazard.storm => Icons.bolt_rounded,
  WorldHazard.space => Icons.satellite_alt_rounded,
  WorldHazard.unrest => Icons.campaign_rounded,
  WorldHazard.heat => Icons.thermostat_rounded,
  WorldHazard.cold => Icons.ac_unit_rounded,
  WorldHazard.snow => Icons.cloudy_snowing,
  WorldHazard.wind => Icons.air_rounded,
  WorldHazard.other => Icons.info_rounded,
  WorldHazard.signal => Icons.insights_rounded,
};

/// "hace 5 min", "hace 3 h", "hace 2 d"; si aún no ha empezado (avisos
/// previstos), "desde las 12:00" o "desde el 19/12".
String fmtAgo(DateTime at, DateTime now) {
  final d = now.difference(at);
  if (d.inMinutes <= -1) {
    final l = at.toLocal();
    final n = now.toLocal();
    final today = l.year == n.year && l.month == n.month && l.day == n.day;
    return today ? 'desde las ${fmtClock(l)}' : 'desde el ${l.day}/${l.month} ${fmtClock(l)}';
  }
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
    // Lo que te afecta primero; los avisos de zonas vecinas no cuentan aquí.
    final near = s.nearby.where((i) => i.level != WorldLevel.low && (i.affectsYou || i.feed != 'cap')).toList();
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
              if (s.fromCache) const TagPill(icon: Icons.cloud_off_rounded, label: 'Sin conexión', tone: Tone.neutral),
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
                    Text(_summary(), style: Txt.bodySoft, maxLines: 4, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ScoreRing(score: s.index / 10, tone: tone, icon: trendIcon),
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
                      near.first.affectsYou
                          ? 'Te afecta: ${near.first.title}'
                          : 'Cerca de ti: ${near.first.title} a ${near.first.distanceKm!.round()} km',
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
    final dots = widget.items.where((i) => i.point != null).toList()..sort((a, b) => a.level.index - b.level.index);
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
                            child: IgnorePointer(
                              child: WorldMapView(map: map, controller: _cam),
                            ),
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

/// Lo que te puede afectar a ti: avisos oficiales de tu zona, terremotos y
/// fuegos cercanos, y cualquier suceso del mundo a menos de 300 km.
class _NearCard extends StatelessWidget {
  const _NearCard(this.s, this.near, this.now);
  final WorldSnapshot s;
  final List<WorldItem> near;
  final DateTime now;

  /// Avisos de zonas vecinas que se listan; el resto se resume en una línea.
  static const neighbourRows = 3;
  static const maxRows = 10;

  @override
  Widget build(BuildContext context) {
    final yours = near.where((i) => i.affectsYou).toList();
    final neighbours = near.where((i) => !i.affectsYou && i.feed == 'cap').toList();
    final around = near.where((i) => !i.affectsYou && i.feed != 'cap').toList();
    // Tras lo tuyo: de más a menos grave y, a igualdad, lo más cerca.
    final rest = [...around, ...neighbours.take(neighbourRows)]
      ..sort((a, b) => a.level != b.level ? b.level.index - a.level.index : a.distanceKm!.compareTo(b.distanceKm!));
    final rows = [...yours, ...rest].take(maxRows).toList();
    final hidden = near.length - rows.length;
    final worst = yours.isEmpty ? null : yours.map((i) => i.level).reduce((a, b) => a.index >= b.index ? a : b);
    final tone = switch (worst) {
      null => s.here == null ? Tone.neutral : Tone.green,
      final l => toneOf(l),
    };
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TagPill(
            icon: Icons.my_location_rounded,
            label: yours.isEmpty ? 'Cerca de ti' : 'Te afecta (${yours.length})',
            tone: tone,
          ),
          if (s.here == null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Activa la ubicación para ver los avisos oficiales de tu zona, los terremotos cercanos '
                'y los fuegos vistos por satélite. Sin GPS no se sabe qué te afecta.',
                style: Txt.bodySoft,
              ),
            )
          else if (near.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Nada que te afecte ahora mismo: sin avisos oficiales en tu zona, '
                'sin terremotos a menos de 300 km y sin fuegos a menos de 30 km.',
                style: Txt.bodySoft,
              ),
            )
          else ...[
            for (final i in rows) _ItemRow(i, now),
            if (hidden > 0)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  hidden == 1 ? 'Y 1 aviso más en los alrededores.' : 'Y $hidden avisos más en los alrededores.',
                  style: Txt.bodySoft.copyWith(fontSize: 13),
                ),
              ),
          ],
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
      ?i.place,
      fmtAgo(i.at, now),
      if (i.affectsYou) 'en tu zona' else if (i.distanceKm case final km?) '${km.round()} km',
      if (i.relayed) 'vía malla',
      if (i.claim != Claim.fact) i.claim.label.toLowerCase(),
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
            Text(switch (i.change) {
              WorldChange.fresh => 'Nuevo',
              WorldChange.escalated => 'Empeora',
              WorldChange.none => i.affectsYou ? 'Te afecta' : levelName(i.level),
            }, style: Txt.caption.copyWith(letterSpacing: 0, color: tone.fg, fontWeight: FontWeight.w600)),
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
                if (i.affectsYou)
                  const TagPill(icon: Icons.my_location_rounded, label: 'Te afecta', tone: Tone.red)
                else if (i.isNear)
                  const TagPill(icon: Icons.near_me_rounded, label: 'Cerca de ti', tone: Tone.red),
                if (i.relayed) const TagPill(icon: Icons.hub_rounded, label: 'Por la malla', tone: Tone.neutral),
                if (i.claim != Claim.fact) TagPill(icon: Icons.insights_rounded, label: i.claim.label, tone: Tone.violet),
              ],
            ),
            const SizedBox(height: 14),
            Text(i.title, style: Txt.headline.copyWith(fontSize: 21)),
            const SizedBox(height: 8),
            Text(
              [
                ?i.place,
                if (i.affectsYou)
                  'estás dentro de la zona del aviso'
                else if (i.distanceKm case final km?)
                  'a ${km.round()} km de ti',
                '$date (${fmtAgo(i.at, now)})',
              ].join(' · '),
              style: Txt.bodySoft,
            ),
            if (i.detail.isNotEmpty) ...[const SizedBox(height: 12), Text(i.detail, style: Txt.prose)],
            const SizedBox(height: 12),
            Text(
              [
                'Fuente: ${_feedName(i.feed)}',
                'verificación ${i.verification.letter}: ${i.verification.label.toLowerCase()}',
                if (i.via case final via?) 'llegó por la malla, de $via (sin comprobarlo en la fuente)',
              ].join(' · '),
              style: Txt.bodySoft.copyWith(fontSize: 12),
            ),
            if (i.url case final url?) ...[const SizedBox(height: 12), _LinkRow(url)],
            if (i.point case final p?) ...[
              const SizedBox(height: 8),
              SatelliteButton(name: i.place ?? 'la zona', lat: p.lat, lon: p.lon, event: i.at, now: now),
            ],
            if (i.refs.isNotEmpty) ...[
              const SizedBox(height: 16),
              SourcesList(sources: i.refs, now: now, title: 'ARTÍCULOS Y DOCUMENTOS'),
            ],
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
    'cap' => 'Aviso oficial (CAP) vía el servidor público de alertas de KDE',
    'emsc' => 'EMSC (Centro Sismológico Euromediterráneo)',
    'firms' => 'NASA FIRMS (satélite NOAA-20)',
    'centinela' => 'Centinela: medido en este móvil con el historial de las fuentes',
    'state' => 'Departamento de Estado de EE. UU. (avisos de viaje)',
    'easa' => 'EASA, Agencia de la Unión Europea para la Seguridad Aérea',
    'kev' => 'CISA (catálogo de fallos explotados); la medida es de Centinela',
    'wiki' => 'Wikimedia (lecturas de Wikipedia); la medida es de Centinela',
    'fx' => 'Banco Central Europeo (tipos de referencia, vía Frankfurter)',
    'ioda' => 'IODA, Georgia Tech (cortes de internet medidos desde fuera)',
    'home' => 'GDELT (prensa de tu país por temas); el pico lo mide Centinela',
    'eurostat' => 'Eurostat (estadística oficial de la UE)',
    'adsb' => 'adsb.lol (red comunitaria ADS-B, ODbL); el recuento por zona es de Centinela',
    'sky' => 'adsb.lol (red comunitaria ADS-B, ODbL); el recuento y lo normal son de Centinela',
    'ships' => 'IMF PortWatch (tránsitos por estrechos a partir de AIS)',
    'power' => 'Energy-Charts, Fraunhofer ISE (precio mayorista de la electricidad, CC BY 4.0)',
    'who' => 'Organización Mundial de la Salud (Disease Outbreak News)',
    'fao' => 'FAO (índice de precios de los alimentos)',
    'poly' => 'Polymarket (mercado de predicción): lo que se apuesta, no lo que pasa',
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
        Expanded(child: SelectableText(url, maxLines: 2, style: Txt.bodySoft.copyWith(fontSize: 12))),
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
                if (hasBars)
                  SizedBox(
                    width: 140,
                    child: MiniBarChart(values: p.bars, tone: tone),
                  ),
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
                      Text(
                        h.title,
                        style: Txt.label.copyWith(fontSize: 14),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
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

String _n(double? v) => v == null ? '–' : (v - v.roundToDouble()).abs() < 0.05 ? '${v.round()}' : v.toStringAsFixed(1).replaceAll('.', ',');

class _FeedsCard extends StatelessWidget {
  const _FeedsCard(this.s, {required this.onClear});
  final WorldSnapshot s;
  final VoidCallback onClear;

  Future<void> _confirmClear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Borrar el historial?'),
        content: const Text(
          'Se borra todo lo que el Vigía ha guardado en este móvil: lo visto, las medidas y lo que ha '
          'aprendido como "normal". Lo siguiente se aprende de cero.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Borrar')),
        ],
      ),
    );
    if (ok ?? false) onClear();
  }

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
                  Expanded(child: Text(f.name, style: Txt.label.copyWith(fontSize: 14))),
                  Text(f.ok ? '${f.count}' : (f.error ?? 'Falla'), style: Txt.bodySoft.copyWith(fontSize: 12)),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Text(
            'Gratis y sin cuenta. Si una fuente falla, se mantiene lo último que dio.',
            style: Txt.bodySoft.copyWith(fontSize: 12, color: Ui.inkFaint),
          ),
          if (s.baselines.isNotEmpty) ...[
            const SizedBox(height: 18),
            const TagPill(icon: Icons.insights_rounded, label: 'Lo normal', tone: Tone.violet),
            for (final b in s.baselines)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  children: [
                    Expanded(child: Text(b.name, style: Txt.label.copyWith(fontSize: 14))),
                    Text(
                      b.ready
                          ? '${_n(b.latest)} (normal ${_n(b.median)})'
                          : 'aprendiendo ${b.points}/${b.needed}',
                      style: Txt.bodySoft.copyWith(fontSize: 12),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            Text(
              'Lo que se sale de lo normal aparece como «Indicio»: puede anticipar algo, o no. Nunca como un hecho.',
              style: Txt.bodySoft.copyWith(fontSize: 12, color: Ui.inkFaint),
            ),
          ],
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(onPressed: () => _confirmClear(context), child: const Text('Borrar historial')),
          ),
        ],
      ),
    );
  }
}
