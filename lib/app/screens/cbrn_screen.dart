import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/cbrn.dart';
import '../../core/protect.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'situation_widgets.dart' show LinkRow;
import 'world_home.dart' show openSource;

Tone radiationTone(RadiationState s) => switch (s) {
  RadiationState.normal => Tone.green,
  RadiationState.elevated => Tone.red,
  RadiationState.noData => Tone.neutral,
};

IconData _icon(CbrnKind k) => switch (k) {
  CbrnKind.nuclear => Icons.sensors,
  CbrnKind.chemical => Icons.science_outlined,
  CbrnKind.smoke => Icons.cloud_outlined,
  CbrnKind.biological => Icons.coronavirus_outlined,
  CbrnKind.other => Icons.campaign_outlined,
};

String _ago(DateTime at, DateTime now) {
  final d = now.difference(at);
  if (d.inMinutes < 60) return 'hace ${d.inMinutes.clamp(1, 59)} min';
  if (d.inHours < 48) return 'hace ${d.inHours} h';
  return 'hace ${d.inDays} días';
}

/// La entrada a [CbrnScreen]: el estado cerca de ti, en una línea. Sin tablero
/// dice que no hay datos.
class CbrnEntry extends StatelessWidget {
  const CbrnEntry({super.key, required this.board});
  final Blackboard board;

  @override
  Widget build(BuildContext context) {
    final state = board.latest<CbrnBoard>()?.radiation ?? RadiationState.noData;
    return SurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: Ui.pad),
      child: LinkRow(
        icon: Icons.sensors,
        title: 'Radiación y riesgo químico',
        detail: 'Radiación cerca de ti: ${state.label.toLowerCase()}. Avisos oficiales y qué hacer.',
        onTap: () => CbrnScreen.open(context, board),
      ),
    );
  }
}

/// «Radiación y riesgo químico»: cómo está cerca de ti, qué dicen las
/// autoridades, qué hacer y lo que no se puede ver.
class CbrnScreen extends StatelessWidget {
  const CbrnScreen({super.key, required this.board, this.clock = DateTime.now});
  final Blackboard board;
  final DateTime Function() clock;

  static Future<void> open(BuildContext context, Blackboard board) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CbrnScreen(board: board)));

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: const Text('Radiación y riesgo químico'), backgroundColor: Ui.bg),
    body: ListenableBuilder(
      listenable: board,
      builder: (context, _) => _Body(data: board.latest<CbrnBoard>(), now: clock()),
    ),
  );
}

class _Body extends StatelessWidget {
  const _Body({required this.data, required this.now});
  final CbrnBoard? data;
  final DateTime now;

  Widget _section(String t) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 8),
    child: Text(t, style: Txt.label),
  );

  @override
  Widget build(BuildContext context) {
    final b = data;
    final active = [for (final n in b?.notices ?? const <CbrnNotice>[]) if (n.warning && !n.ended) n];
    final rest = [for (final n in b?.notices ?? const <CbrnNotice>[]) if (!n.warning || n.ended) n];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        _RadiationCard(data: b, now: now),
        for (final c in b?.clusters ?? const <RadCluster>[]) ...[const SizedBox(height: 10), _ClusterCard(cluster: c, now: now)],
        _section('Avisos oficiales'),
        if (b == null)
          Text('Aún no se han leído.', style: Txt.bodySoft)
        else if (active.isEmpty && rest.isEmpty)
          Text(
            'Ninguno en los últimos siete días en las fuentes que han respondido.',
            style: Txt.bodySoft,
          ),
        for (final n in active) _NoticeTile(notice: n, now: now),
        for (final n in rest.take(12)) _NoticeTile(notice: n, now: now),
        if (b != null && b.moves.isNotEmpty) ...[
          _section('Decisiones que cuestan'),
          Text(
            'Gobiernos, autoridades aéreas y aseguradoras que cambian de postura. No dicen qué va a pasar, solo que han '
            'visto motivo para moverse.',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
          const SizedBox(height: 8),
          for (final m in b.moves.take(12)) _MoveTile(move: m, now: now),
        ],
        _section('Qué hacer'),
        for (final g in Protect.all) ...[_GuideCard(guide: g), const SizedBox(height: 10)],
        _section('Lo que no se puede ver'),
        for (final t in CbrnBoard.blindSpots)
          Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('• $t', style: Txt.body.copyWith(fontSize: 13))),
        if (b != null && b.silent.isNotEmpty) ...[
          _section('Fuentes que ahora no responden'),
          for (final s in b.silent) Text('• $s', style: Txt.bodySoft),
        ],
        _section('Fuentes'),
        Text(
          'Radiación: Telerad (FANC, Bélgica), Oficina Federal de Protección Radiológica de Alemania (BfS, licencia '
          'dl-de/by-2-0) y STUK (Finlandia, CC BY 4.0). Lluvia: Open-Meteo (CC BY 4.0). Avisos: BE-Alert y vecinos a '
          'través del servidor de KDE, NL-Alert, Gobierno británico (Open Government Licence), OIEA, OPAQ, OMS y ECDC.',
          style: Txt.caption,
        ),
      ],
    );
  }
}

class _RadiationCard extends StatelessWidget {
  const _RadiationCard({required this.data, required this.now});
  final CbrnBoard? data;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final b = data;
    final state = b?.radiation ?? RadiationState.noData;
    final tone = radiationTone(state);
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: TagPill(icon: Icons.sensors, label: 'Radiación cerca de ti', tone: tone),
            trailing: b == null ? null : _ago(b.at, now),
          ),
          const SizedBox(height: 10),
          Text(state.label, style: Txt.title.copyWith(color: tone.fg)),
          const SizedBox(height: 4),
          Text(state.meaning, style: Txt.body),
          if (b != null && b.note.isNotEmpty) ...[const SizedBox(height: 6), Text(b.note, style: Txt.bodySoft)],
          if (b != null && b.learning && state == RadiationState.normal) ...[
            const SizedBox(height: 6),
            Text(
              'Aún aprendemos lo normal de cada estación (tarda unos dos días). Mientras, solo veríamos una subida muy grande.',
              style: Txt.bodySoft,
            ),
          ],
          if (b != null && b.nearby.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final s in b.nearby.take(6)) _StationRow(station: s, now: now),
            const SizedBox(height: 6),
            Text(
              'En la naturaleza lo normal va de ${CbrnBoard.naturalLow} a ${CbrnBoard.naturalHigh} nSv/h según el terreno. '
              'La lluvia lo sube unas horas. ${b.usesLocation ? '' : 'Medido desde el centro de tu país: no tenemos tu posición.'}',
              style: Txt.caption,
            ),
          ],
        ],
      ),
    );
  }
}

class _StationRow extends StatelessWidget {
  const _StationRow({required this.station, required this.now});
  final RadStation station;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final s = station;
    final km = s.km;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.name, style: Txt.body, overflow: TextOverflow.ellipsis),
                Text(
                  [
                    if (km != null) 'a ${km < 1 ? 'menos de 1' : km.round()} km',
                    s.network,
                    _ago(s.at, now),
                  ].join(' · '),
                  style: Txt.caption,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('${s.nsv} nSv/h', style: Txt.label.copyWith(color: s.high ? Tone.amber.fg : null)),
              Text(s.usual == null ? 'aprendiendo' : 'lo suyo: ${s.usual}', style: Txt.caption),
            ],
          ),
        ],
      ),
    );
  }
}

class _ClusterCard extends StatelessWidget {
  const _ClusterCard({required this.cluster, required this.now});
  final RadCluster cluster;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = cluster;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: TagPill(icon: Icons.sensors, label: 'Subida confirmada', tone: Tone.red),
            trailing: _ago(c.since, now),
          ),
          const SizedBox(height: 8),
          Text('Cerca de ${c.place}${c.km == null ? '' : ', a ${c.km!.round()} km de ti'}', style: Txt.label),
          const SizedBox(height: 4),
          Text(
            '${c.stations} estaciones vecinas (${c.networks.join(', ')}). Hasta ${c.maxNsv} nSv/h; lo suyo es ${c.usual}. '
            'No sabemos la causa: espera a la autoridad.',
            style: Txt.body,
          ),
        ],
      ),
    );
  }
}

class _NoticeTile extends StatelessWidget {
  const _NoticeTile({required this.notice, required this.now});
  final CbrnNotice notice;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final n = notice;
    final open = n.warning && !n.ended;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SurfaceCard(
        padding: const EdgeInsets.all(12),
        onTap: n.url == null ? null : () => openSource(n.url!),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(_icon(n.kind), size: 20, color: open ? Tone.red.fg : Ui.inkSoft),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(n.title, style: Txt.body),
                  const SizedBox(height: 2),
                  Text(
                    [
                      n.issuer,
                      _ago(n.at, now),
                      if (n.km != null) 'a ${n.km!.round()} km',
                      if (n.warning || n.ended) open ? 'en vigor' : 'terminado',
                    ].join(' · '),
                    style: Txt.caption,
                  ),
                  if (open && n.summary.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(n.summary, style: Txt.bodySoft),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MoveTile extends StatelessWidget {
  const _MoveTile({required this.move, required this.now});
  final CostlyMove move;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final m = move;
    final (icon, tone) = switch (m.up) {
      true => (Icons.arrow_upward, Tone.amber),
      false => (Icons.arrow_downward, Tone.green),
      null => (Icons.sync, Tone.neutral),
    };
    return InkWell(
      onTap: m.url == null ? null : () => openSource(m.url!),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: tone.fg),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.title, style: Txt.body),
                  Text(
                    [m.kind.label, _ago(m.at, now), if (m.detail.isNotEmpty) m.detail].join(' · '),
                    style: Txt.caption,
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

class _GuideCard extends StatelessWidget {
  const _GuideCard({required this.guide});
  final ProtectGuide guide;

  Widget _list(String title, List<String> items) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 8),
      Text(title, style: Txt.label),
      for (final s in items) Padding(padding: const EdgeInsets.only(top: 4), child: Text('• $s', style: Txt.body)),
    ],
  );

  @override
  Widget build(BuildContext context) => SurfaceCard(
    padding: EdgeInsets.zero,
    child: Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        leading: Icon(_icon(guide.kind), color: Ui.inkSoft),
        title: Text(guide.title, style: Txt.label),
        subtitle: Text(guide.first, style: Txt.bodySoft),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _list('Durante', guide.steps),
          _list('Evita', guide.avoid),
          _list('Antes, con calma', guide.before),
          const SizedBox(height: 10),
          for (final s in guide.sources)
            InkWell(
              onTap: () => openSource(s.url),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(s.line, style: Txt.caption.copyWith(color: Tone.blue.fg)),
              ),
            ),
        ],
      ),
    ),
  );
}
