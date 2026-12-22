import 'package:material_ui/material_ui.dart';

import '../../core/daylight.dart';
import '../../core/events.dart';
import '../../core/geo.dart';
import '../../core/module_host.dart';
import '../map/nearby_help.dart';
import '../features.dart';
import '../map/packs.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'dashboard_model.dart';
import 'emergency_card.dart';
import 'modules_screen.dart';
import 'radar_screen.dart';

/// Panel: cómo estás aquí y ahora en un bloque, y debajo las cifras que importan.
/// Cada dato sale una sola vez: el estado y sus avisos arriba; batería, cerca,
/// luz y emergencia en su propia tarjeta.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({
    super.key,
    required this.host,
    this.now = DateTime.now,
    this.packs,
    this.radar = Features.radar,
    this.group = Features.group,
  });
  final ModuleHost host;
  final DateTime Function() now;

  /// Tarjeta «Cerca» (radar Bluetooth) y grupo al alcance: en pausa (ver `features.dart`).
  final bool radar;
  final bool group;

  /// Paquetes de zona: de ahí salen el hospital, la farmacia… más cercanos.
  final PackLibrary? packs;

  @override
  Widget build(BuildContext context) {
    final m = DashboardModel.read(host.blackboard, now());
    final fix = host.blackboard.latest<LocationFix>();
    final emergency = ListenableBuilder(
      listenable: packs ?? const AlwaysStoppedAnimation(0),
      builder: (context, _) => EmergencyCard(
        info: host.blackboard.latest<EmergencyInfo>(),
        hasFix: fix != null,
        help: fix == null || packs == null ? const [] : NearbyHelp.nearest(packs!.maps, fix.point),
      ),
    );
    // Con peligro, lo primero es a quién llamar; si no, va después del estado.
    final danger = m.situation.level == SituationLevel.danger;
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, Ui.navClearance),
        children: [
          _Header(host: host),
          const SizedBox(height: 16),
          _NowCard(m, group: group),
          if (danger) ...[const SizedBox(height: Ui.gap), emergency],
          const SizedBox(height: Ui.gap),
          if (radar)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _BatteryCard(m)),
                  const SizedBox(width: Ui.gap),
                  Expanded(
                    child: _NearbyCard(m, onOpen: () => RadarScreen.open(context, host.blackboard)),
                  ),
                ],
              ),
            )
          else
            IntrinsicHeight(child: _BatteryCard(m)), // su Spacer necesita una altura acotada
          if (m.daylight case final d?) ...[const SizedBox(height: Ui.gap), _DaylightCard(d)],
          if (!danger) ...[const SizedBox(height: Ui.gap), emergency],
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.host});
  final ModuleHost host;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          // El logo de la app, teñido con el color del texto (claro u oscuro).
          Image.asset('assets/brand/logo.png', height: 24, color: Ui.ink, semanticLabel: 'Centinela'),
          const SizedBox(width: 6),
          Expanded(
            child: Text('Centinela', style: Txt.title.copyWith(fontSize: 19), overflow: TextOverflow.ellipsis),
          ),
          ValueListenableBuilder(
            valueListenable: host.energyMode,
            builder: (_, mode, _) => PillToggle<EnergyMode>(
              options: const [(EnergyMode.patrol, 'Patrulla'), (EnergyMode.saver, 'Ahorro')],
              value: mode,
              onChanged: host.setEnergyMode,
            ),
          ),
          const SizedBox(width: 8),
          RoundOutlineButton(
            icon: Icons.tune_rounded,
            tooltip: 'Ajustes',
            onPressed: () => ModulesScreen.open(context, host),
          ),
        ],
      ),
    );
  }
}

class _BatteryCard extends StatelessWidget {
  const _BatteryCard(this.m);
  final DashboardModel m;

  @override
  Widget build(BuildContext context) {
    final level = m.battery;
    final tone = level != null && level <= 20 ? Tone.red : Tone.blue;
    final detail = level == null
        ? 'Sin lectura'
        : m.charging
        ? 'Cargando'
        : m.minutesToEmpty == null
        ? 'Midiendo consumo'
        : '≈ ${fmtDuration(m.minutesToEmpty!)}';
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TagPill(icon: Icons.battery_charging_full_rounded, label: 'Batería', tone: tone),
          const SizedBox(height: 18),
          BigNumber(value: level == null ? '—' : '$level', unit: '%'),
          const Spacer(),
          const SizedBox(height: 14),
          ToneBar(value: (level ?? 0) / 100, tone: tone),
          const SizedBox(height: 8),
          Text(detail, style: Txt.bodySoft.copyWith(fontSize: 12)),
        ],
      ),
    );
  }
}

class _NearbyCard extends StatelessWidget {
  const _NearbyCard(this.m, {required this.onOpen});
  final DashboardModel m;

  /// Abre el radar completo.
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final tone = m.nearest.isNotEmpty && m.nearest.first.approaching ? Tone.red : Tone.amber;
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: TagPill(icon: Icons.radar_rounded, label: 'Cerca', tone: tone)),
              Tooltip(
                message: 'Radar',
                child: Icon(Icons.chevron_right_rounded, size: 20, color: Ui.inkFaint),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (m.nearest.isEmpty)
            Text('Nadie al alcance del Bluetooth.', style: Txt.bodySoft.copyWith(fontSize: 12))
          else
            for (var i = 0; i < m.nearest.length; i++)
              MiniBarRow(
                label: '${i + 1}',
                value: DashboardModel.closeness(m.nearest[i].distanceM),
                trailing: '${m.nearest[i].distanceM.round()} m',
                tone: tone,
                highlighted: i == 0,
              ),
        ],
      ),
    );
  }
}

/// Cuánta luz queda para andar y, con campamento o coche marcado, a qué hora
/// salir para llegar con luz.
class _DaylightCard extends StatelessWidget {
  const _DaylightCard(this.d);
  final DaylightPlan d;

  static String _clock(DateTime? t) => t == null ? '—' : fmtClock(t.toLocal());

  @override
  Widget build(BuildContext context) {
    final left = d.lightLeft;
    final leaveBy = d.leaveBy;
    final late = leaveBy != null && !d.now.isBefore(leaveBy);
    final soon = leaveBy != null && !late && leaveBy.difference(d.now) < const Duration(minutes: 45);
    final tone = !d.isLight || late
        ? Tone.red
        : soon || (left != null && left < const Duration(hours: 1))
        ? Tone.amber
        : Tone.green;

    final (String big, String? unit) = !d.isLight
        ? ('Noche', null)
        : left == null
        ? ('Todo el día', null)
        : left.inMinutes >= 60
        ? ('${left.inHours} h ${(left.inMinutes % 60).toString().padLeft(2, '0')}', 'min')
        : ('${left.inMinutes}', 'min');

    final sunset = d.today.sunset;
    final detail = !d.isLight
        ? 'Habrá luz para andar a las ${_clock(d.nextLight)}.'
        : left == null
        ? 'Sol de medianoche: hoy no oscurece.'
        : '${sunset != null && sunset.isAfter(d.now) ? 'Se pone el sol a las ${_clock(sunset)}. ' : ''}'
              'Sin linterna, hasta las ${_clock(d.darkAt)}.';

    final target = d.target;
    final plan = target == null || leaveBy == null
        ? null
        : late
        ? 'No llegas con luz a ${target.name} (${fmtDuration(d.walkMinutes!)}): '
              'llegarías a las ${_clock(d.arrival)}. Prepara el frontal.'
        : 'Para llegar con luz a ${target.name} '
              '(${Geo.formatDistance(d.distanceM!)}, ${fmtDuration(d.walkMinutes!)}), sal antes de las ${_clock(leaveBy)}.';

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: TagPill(icon: Icons.wb_twilight_rounded, label: 'Luz', tone: tone),
            trailing: sunset == null ? null : 'Puesta ${_clock(sunset)}',
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // «Todo el día» o «Noche» no caben a tamaño de cifra: se encogen.
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.bottomLeft,
                  child: BigNumber(value: big, unit: unit),
                ),
              ),
              const SizedBox(width: 8),
              if (left != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('de luz', style: Txt.bodySoft),
                ),
            ],
          ),
          const SizedBox(height: 12),
          ToneBar(value: d.fractionLeft, tone: tone),
          const SizedBox(height: 10),
          Text(detail, style: Txt.bodySoft.copyWith(fontSize: 13)),
          if (plan != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: tone.bg, borderRadius: BorderRadius.circular(Ui.rInner)),
              child: Text(plan, style: Txt.label.copyWith(fontSize: 13, color: tone.fg)),
            ),
          ],
        ],
      ),
    );
  }
}

Tone _toneOf(SituationLevel l) => switch (l) {
  SituationLevel.calm => Tone.green,
  SituationLevel.attentive => Tone.amber,
  SituationLevel.danger => Tone.red,
};

/// Ahora: el estado en dos tonos («Atento.» y por qué), lo que lo explica
/// (presión, grupo, avisos) y la presión de las últimas 3 h. Sustituye al
/// resumen en frase, a la tarjeta de estado y a la de alertas, que repetían lo mismo.
class _NowCard extends StatelessWidget {
  const _NowCard(this.m, {required this.group});
  final DashboardModel m;

  /// Con el grupo en pausa no se enseña cuántos hay al alcance.
  final bool group;

  @override
  Widget build(BuildContext context) {
    final s = m.situation;
    final tone = _toneOf(s.level);
    final (label, icon) = switch (s.level) {
      SituationLevel.calm => ('Tranquilo', Icons.verified_user_outlined),
      SituationLevel.attentive => ('Atento', Icons.visibility_rounded),
      SituationLevel.danger => ('Peligro', Icons.warning_rounded),
    };
    final change = m.pressureChange3h;
    final (trendIcon, trendText, trendTone) = change == null
        ? (Icons.more_horiz_rounded, 'tendencia en 30 min', Tone.neutral)
        : change <= -1
        ? (Icons.trending_down_rounded, 'baja ${fmt1(-change)} en 3 h', change <= -3 ? Tone.red : Tone.amber)
        : change >= 1
        ? (Icons.trending_up_rounded, 'sube ${fmt1(change)} en 3 h', Tone.green)
        : (Icons.trending_flat_rounded, 'estable', Tone.green);
    final hasBars = m.pressureBars.whereType<double>().length >= 2;
    // El primer aviso ya es el «por qué» del titular: aquí solo su detalle.
    final rest = m.alerts.where((a) => a.title != s.reason && '${a.from}: ${a.title}' != s.reason).take(3);
    final lead = m.alerts.where((a) => a.title == s.reason || '${a.from}: ${a.title}' == s.reason).firstOrNull;

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: TagPill(icon: icon, label: 'Ahora', tone: tone),
            trailing: 'Calma ${fmt1(s.score)}/10',
            trailingColor: tone.fg,
          ),
          const SizedBox(height: 14),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: '$label. '),
                TextSpan(
                  text: s.reason,
                  style: TextStyle(color: Ui.sheetGrey),
                ),
              ],
            ),
            style: Txt.specimen,
          ),
          if (lead != null && lead.body.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(lead.body, style: Txt.bodySoft),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (m.pressureHPa != null) ...[
                SoftChip(icon: Icons.compress_rounded, label: '${m.pressureHPa!.round()} hPa'),
                SoftChip(
                  icon: trendIcon,
                  label: trendText,
                  iconColor: trendTone == Tone.red || trendTone == Tone.amber ? trendTone.fg : null,
                ),
              ] else
                const SoftChip(icon: Icons.compress_rounded, label: 'Midiendo la presión'),
              if (group)
                SoftChip(
                  icon: Icons.groups_rounded,
                  label: m.groupPeers == 1 ? '1 del grupo al alcance' : '${m.groupPeers} del grupo al alcance',
                ),
            ],
          ),
          for (final a in rest) _AlertRow(a),
          if (hasBars) ...[
            Divider(height: 28, color: Ui.line),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Text('Presión, últimas 3 h', style: Txt.bodySoft.copyWith(color: Ui.inkFaint, fontSize: 12)),
                ),
                SizedBox(width: 150, child: MiniBarChart(values: m.pressureBars, tone: trendTone)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _AlertRow extends StatelessWidget {
  const _AlertRow(this.a);
  final AlertItem a;

  @override
  Widget build(BuildContext context) {
    final (tone, icon) = switch (a.level) {
      AlertLevel.info => (Tone.blue, Icons.info_rounded),
      AlertLevel.warning => (Tone.amber, Icons.warning_amber_rounded),
      AlertLevel.critical => (Tone.red, Icons.report_rounded),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconSquare(icon: icon, color: tone.bg, iconColor: tone.fg, size: 34),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(a.title, style: Txt.label.copyWith(fontWeight: FontWeight.w600, fontSize: 14)),
                const SizedBox(height: 2),
                Text(a.body, style: Txt.bodySoft, maxLines: 2, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            a.from == null ? fmtClock(a.at) : '${a.from} · ${fmtClock(a.at)}',
            style: Txt.caption.copyWith(letterSpacing: 0),
          ),
        ],
      ),
    );
  }
}
