import 'package:material_ui/material_ui.dart';

import '../../core/daylight.dart';
import '../../core/events.dart';
import '../../core/geo.dart';
import '../../core/module_host.dart';
import '../map/nearby_help.dart';
import '../map/packs.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'dashboard_model.dart';
import 'emergency_card.dart';

/// Panel: un resumen en una frase y las cifras que importan.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key, required this.host, this.now = DateTime.now, this.packs});
  final ModuleHost host;
  final DateTime Function() now;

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
          _SummaryCard(m),
          if (danger) ...[const SizedBox(height: Ui.gap), emergency],
          const SizedBox(height: Ui.gap),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _BatteryCard(m)),
                const SizedBox(width: Ui.gap),
                Expanded(child: _NearbyCard(m)),
              ],
            ),
          ),
          if (m.daylight case final d?) ...[const SizedBox(height: Ui.gap), _DaylightCard(d)],
          const SizedBox(height: Ui.gap),
          _SituationCard(m),
          if (!danger) ...[const SizedBox(height: Ui.gap), emergency],
          if (m.alerts.isNotEmpty) ...[const SizedBox(height: Ui.gap), _AlertsCard(m.alerts)],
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
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard(this.m);
  final DashboardModel m;

  static InlineSpan _chip(IconData icon, String text, [Tone? tone]) => WidgetSpan(
    alignment: PlaceholderAlignment.middle,
    child: InlineValue(icon: icon, text: text, tone: tone),
  );

  List<InlineSpan> _spans() {
    final s = <InlineSpan>[];
    if (m.pressureHPa != null) {
      s
        ..add(const TextSpan(text: 'La presión está en '))
        ..add(_chip(Icons.compress_rounded, '${m.pressureHPa!.round()} hPa'));
      final c = m.pressureChange3h;
      if (c == null) {
        s.add(const TextSpan(text: ' (tendencia en 30 min). '));
      } else {
        final (icon, text, tone) = c <= -1
            ? (Icons.trending_down_rounded, 'baja ${fmt1(-c)}', c <= -3 ? Tone.red : Tone.amber)
            : c >= 1
            ? (Icons.trending_up_rounded, 'sube ${fmt1(c)}', Tone.green)
            : (Icons.trending_flat_rounded, 'estable', Tone.green);
        s
          ..add(const TextSpan(text: ' y '))
          ..add(_chip(icon, text, tone))
          ..add(const TextSpan(text: ' en 3 h. '));
      }
    } else {
      s.add(const TextSpan(text: 'Midiendo la presión. '));
    }

    if (m.battery != null) {
      s
        ..add(const TextSpan(text: 'Te queda '))
        ..add(_chip(Icons.battery_5_bar_rounded, '${m.battery} %', m.battery! <= 20 ? Tone.red : Tone.blue));
      if (m.charging) {
        s.add(const TextSpan(text: ' y está cargando. '));
      } else if (m.minutesToEmpty != null) {
        s
          ..add(const TextSpan(text: ' de batería, para unas '))
          ..add(_chip(Icons.schedule_rounded, fmtDuration(m.minutesToEmpty!)))
          ..add(const TextSpan(text: '. '));
      } else {
        s.add(const TextSpan(text: ' de batería. '));
      }
    }

    s
      ..add(const TextSpan(text: 'Hay '))
      ..add(_chip(Icons.radar_rounded, '${m.nearbyCount}', m.nearest.any((p) => p.approaching) ? Tone.red : null))
      ..add(TextSpan(text: m.nearbyCount == 1 ? ' dispositivo cerca y ' : ' dispositivos cerca y '))
      ..add(_chip(Icons.groups_rounded, '${m.groupPeers}', Tone.violet))
      ..add(TextSpan(text: m.groupPeers == 1 ? ' móvil del grupo al alcance. ' : ' móviles del grupo al alcance. '))
      ..add(const TextSpan(text: 'Tu nivel de calma es '))
      ..add(_chip(Icons.shield_outlined, fmt1(m.situation.score), _toneOf(m.situation.level)))
      ..add(const TextSpan(text: ' sobre 10.'));
    return s;
  }

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const TagPill(icon: Icons.notes_rounded, label: 'Resumen', tone: Tone.violet),
          const SizedBox(height: 14),
          Text.rich(TextSpan(style: Txt.prose, children: _spans())),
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
  const _NearbyCard(this.m);
  final DashboardModel m;

  @override
  Widget build(BuildContext context) {
    final tone = m.nearest.isNotEmpty && m.nearest.first.approaching ? Tone.red : Tone.amber;
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TagPill(icon: Icons.radar_rounded, label: 'Cerca', tone: tone),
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
              BigNumber(value: big, unit: unit),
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

class _SituationCard extends StatelessWidget {
  const _SituationCard(this.m);
  final DashboardModel m;

  @override
  Widget build(BuildContext context) {
    final s = m.situation;
    final tone = _toneOf(s.level);
    final (label, icon) = switch (s.level) {
      SituationLevel.calm => ('Tranquilo', Icons.thumb_up_alt_rounded),
      SituationLevel.attentive => ('Atento', Icons.visibility_rounded),
      SituationLevel.danger => ('Peligro', Icons.warning_rounded),
    };
    final change = m.pressureChange3h;
    final barTone = change == null || change > -1
        ? Tone.green
        : change > -3
        ? Tone.amber
        : Tone.red;
    final hasBars = m.pressureBars.whereType<double>().length >= 2;

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const TagPill(icon: Icons.verified_user_outlined, label: 'Estado', tone: Tone.green),
          const SizedBox(height: 14),
          Text('Centinela cruza todas tus señales y te avisa antes de que pase.', style: Txt.label),
          Divider(height: 28, color: Ui.line),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Caption('Ahora'),
                    const SizedBox(height: 6),
                    Text(label, style: Txt.headline),
                    const SizedBox(height: 6),
                    Text(s.reason, style: Txt.bodySoft, maxLines: 3, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ScoreRing(score: s.score, tone: tone, icon: icon),
            ],
          ),
          Divider(height: 28, color: Ui.line),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Presión', style: Txt.bodySoft.copyWith(color: Ui.inkFaint, fontSize: 12)),
                    Text(
                      hasBars ? 'últimas 3 h' : 'necesita 30 min de datos',
                      style: Txt.bodySoft.copyWith(color: Ui.inkFaint, fontSize: 12),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 150,
                child: hasBars ? MiniBarChart(values: m.pressureBars, tone: barTone) : const SizedBox(height: 56),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AlertsCard extends StatelessWidget {
  const _AlertsCard(this.alerts);
  final List<AlertItem> alerts;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const TagPill(icon: Icons.notifications_rounded, label: 'Alertas', tone: Tone.amber),
          const SizedBox(height: 6),
          for (final a in alerts.take(5)) _AlertRow(a),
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
