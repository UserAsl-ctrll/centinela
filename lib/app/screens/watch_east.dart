import 'package:material_ui/material_ui.dart';

import '../../core/countries.dart';
import '../../core/watch_east.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import '../translate/translations.dart';
import 'world_home.dart' show openSource;

Tone eastTone(EastState s) => switch (s) {
  EastState.calm => Tone.green,
  EastState.chronic => Tone.blue,
  EastState.elevated => Tone.amber,
  EastState.regime => Tone.red,
};

String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

String _ago(DateTime at, DateTime now) {
  final d = now.difference(at);
  if (d.inMinutes < 60) return 'hace ${d.inMinutes.clamp(1, 59)} min';
  if (d.inHours < 48) return 'hace ${d.inHours} h';
  return 'hace ${d.inDays} días';
}

/// Tarjeta del Flanco Este para Mundo: el semáforo de las siete dimensiones.
class EastFlankCard extends StatelessWidget {
  const EastFlankCard({super.key, required this.board, required this.now});
  final EastFlankBoard board;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final worst = board.worst;
    final last48 = board.incidents.where((i) => now.difference(i.at).inHours <= 48).length;
    return SurfaceCard(
      onTap: () => EastFlankScreen.open(context, board, now),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: TagPill(icon: Icons.shield_outlined, label: 'Flanco Este', tone: eastTone(worst)),
            trailing: worst.label.toUpperCase(),
          ),
          const SizedBox(height: 10),
          for (final i in board.indicators) ...[
            Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(color: eastTone(i.state).fg, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(i.dim.label, style: Txt.body.copyWith(fontSize: 13))),
                Text(i.state.label, style: Txt.caption.copyWith(fontSize: 11, color: eastTone(i.state).fg)),
              ],
            ),
            const SizedBox(height: 6),
          ],
          const SizedBox(height: 4),
          Text(
            '$last48 incidentes en 48 h. Ruido crónico frente a cambio de régimen (percentil 95 de 90 días).',
            style: Txt.bodySoft.copyWith(fontSize: 11),
          ),
          const SizedBox(height: 6),
          Text('Ver el Flanco Este', style: Txt.label.copyWith(fontSize: 12, color: Tone.blue.fg)),
        ],
      ),
    );
  }
}

/// Pantalla completa: semáforo con su historia, cronología con atribución y
/// lo que no se puede ver.
class EastFlankScreen extends StatelessWidget {
  const EastFlankScreen({super.key, required this.board, required this.now});
  final EastFlankBoard board;
  final DateTime now;

  static Future<void> open(BuildContext context, EastFlankBoard board, DateTime now) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => EastFlankScreen(board: board, now: now)),
  );

  Widget _section(String t) => Padding(padding: const EdgeInsets.only(top: 22, bottom: 8), child: Text(t, style: Txt.caption));

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: const Text('Flanco Este'), backgroundColor: Ui.bg),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Text(
          'Europa–Rusia, del Ártico al Mar Negro. El ruido híbrido de fondo ya es alto: lo que importa es si algo '
          'se sale de lo normal de los últimos 90 días (percentil 95, dos días seguidos) o si hay un hecho con daños '
          'confirmado por fuentes oficiales.',
          style: Txt.bodySoft.copyWith(fontSize: 12),
        ),
        _section('SEMÁFORO'),
        for (final i in board.indicators) _IndicatorTile(indicator: i),
        _section('CRONOLOGÍA (30 DÍAS)'),
        if (board.incidents.isEmpty) Text('Sin incidentes registrados todavía.', style: Txt.bodySoft),
        for (final i in board.incidents.take(60)) _IncidentTile(incident: i, now: now),
        _section('LO QUE NO PODEMOS VER'),
        for (final b in EastFlankBoard.blindSpots)
          Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('• $b', style: Txt.body.copyWith(fontSize: 12))),
        _section('FUENTES'),
        Text(
          'Ministerios de Defensa (Alemania, Estonia, Lituania, Rumanía), TASS (posición rusa), interferencia GPS '
          'medida por Centinela con adsb.lol (ODbL), barcos sobre cables con AIS abierto de Digitraffic (Finlandia), '
          'aviones militares del vigía y lo que traen la prensa y las voces del centro.',
          style: Txt.bodySoft.copyWith(fontSize: 12),
        ),
      ],
    ),
  );
}

class _IndicatorTile extends StatelessWidget {
  const _IndicatorTile({required this.indicator});
  final EastIndicator indicator;

  @override
  Widget build(BuildContext context) {
    final i = indicator;
    final tone = eastTone(i.state);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SurfaceCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(i.dim.label, style: Txt.label.copyWith(fontSize: 15))),
                TagPill(icon: Icons.circle, label: i.state.label, tone: tone),
              ],
            ),
            const SizedBox(height: 4),
            Text(i.dim.what, style: Txt.bodySoft.copyWith(fontSize: 12)),
            const SizedBox(height: 6),
            Text(
              [
                'Hoy: ${_num(i.value)} ${i.unit}',
                if (i.baseline != null) 'lo normal: ${_num(i.baseline!)}',
                if (i.percentile != null) 'percentil ${i.percentile!.round()}',
                if (i.trend7 != null) '7 días ×${i.trend7!.toStringAsFixed(1)}',
                if (i.trend30 != null) '30 días ×${i.trend30!.toStringAsFixed(1)}',
              ].join(' · '),
              style: Txt.body.copyWith(fontSize: 12),
            ),
            if (i.detail.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(i.detail, style: Txt.caption.copyWith(fontSize: 10)),
            ],
          ],
        ),
      ),
    );
  }
}

class _IncidentTile extends StatelessWidget {
  const _IncidentTile({required this.incident, required this.now});
  final EastIncident incident;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final i = incident;
    final tone = i.confirmed ? Tone.red : (i.damage ? Tone.amber : Tone.neutral);
    return InkWell(
      onTap: i.url == null ? null : () => openSource(i.url!),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 4,
              height: 46,
              margin: const EdgeInsets.only(right: 10, top: 2),
              decoration: BoxDecoration(color: tone.fg, borderRadius: BorderRadius.circular(2)),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TrText(i.title, style: Txt.body.copyWith(fontSize: 13), maxLines: 3, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 3),
                  Text(
                    [
                      Countries.byCode(i.country)?.name ?? i.country,
                      i.dim.label.toLowerCase(),
                      _ago(i.at, now),
                      '${i.source} (${i.claimantBloc.label})',
                      if (i.sources > 1) '${i.sources} fuentes',
                      i.attribution.label.toLowerCase(),
                      if (i.blamed case final b?) 'se señala a $b',
                      if (i.confirmed) 'daños confirmados',
                    ].join(' · '),
                    style: Txt.caption.copyWith(fontSize: 10),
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
