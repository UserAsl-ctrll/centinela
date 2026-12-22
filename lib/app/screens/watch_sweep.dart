import 'package:material_ui/material_ui.dart';

import '../../core/watch_sweep.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import '../translate/translations.dart';
import 'world_home.dart' show openSource;

Tone sweepTone(int level) => switch (level) {
  >= 3 => Tone.red,
  2 => Tone.red,
  1 => Tone.amber,
  _ => Tone.green,
};

String _ratio(SweepAnomaly a) {
  final r = a.ratio;
  return r >= 10 ? '×${r.round()}' : '×${r.toStringAsFixed(1).replaceAll('.', ',')}';
}

/// Tarjeta de Mundo: lo que se sale de lo normal en cualquier país.
class GlobalSweepCard extends StatelessWidget {
  const GlobalSweepCard({super.key, required this.sweep, required this.now});
  final GlobalSweep sweep;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final top = sweep.anomalies.take(4).toList();
    final maxLevel = top.isEmpty ? 0 : top.map((a) => a.level).reduce((a, b) => a > b ? a : b);
    return SurfaceCard(
      onTap: () => GlobalSweepScreen.open(context, sweep, now),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: TagPill(icon: Icons.public_rounded, label: 'Barrido mundial', tone: sweepTone(maxLevel)),
            trailing: top.isEmpty ? 'Sin picos' : '${sweep.anomalies.length} fuera de lo normal',
          ),
          const SizedBox(height: 10),
          if (top.isEmpty)
            Text(
              sweep.slicesToday == 0 && sweep.lastSlice == null
                  ? 'Leyendo la prensa mundial (GDELT)…'
                  : 'Ningún país se sale de lo normal en protestas, coerción o violencia.',
              style: Txt.body.copyWith(fontSize: 13),
            ),
          for (final a in top) ...[
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(right: 8),
                  decoration: BoxDecoration(color: sweepTone(a.level).fg, shape: BoxShape.circle),
                ),
                Expanded(
                  child: Text(
                    '${a.name} · ${a.kind.label.toLowerCase()}',
                    style: Txt.body.copyWith(fontSize: 13),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text('${_ratio(a)} lo normal', style: Txt.caption.copyWith(fontSize: 11)),
              ],
            ),
            const SizedBox(height: 6),
          ],
          if (sweep.offRadar.firstOrNull case final o?) ...[
            const SizedBox(height: 6),
            Text('Lo que no sale en titulares', style: Txt.caption.copyWith(fontSize: 10)),
            const SizedBox(height: 4),
            TrText(o.title, style: Txt.body.copyWith(fontSize: 13), maxLines: 2, overflow: TextOverflow.ellipsis),
          ],
          const SizedBox(height: 8),
          Text(
            'Prensa mundial (GDELT) frente a lo normal de cada país'
            '${sweep.coldStart ? ' · aún aprendiendo lo normal (${sweep.historyDays} de 14 días)' : ''}.',
            style: Txt.bodySoft.copyWith(fontSize: 11),
          ),
        ],
      ),
    );
  }
}

/// Detalle del barrido: cada pico con su línea base, tendencia y noticias.
class GlobalSweepScreen extends StatelessWidget {
  const GlobalSweepScreen({super.key, required this.sweep, required this.now});
  final GlobalSweep sweep;
  final DateTime now;

  static Future<void> open(BuildContext context, GlobalSweep sweep, DateTime now) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => GlobalSweepScreen(sweep: sweep, now: now)),
  );

  Widget _section(String t) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 8),
    child: Text(t, style: Txt.caption),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: const Text('Barrido mundial'), backgroundColor: Ui.bg),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        Text(
          'Protestas, disturbios, coerción, amenazas, movimientos militares y violencia en todos los países, '
          'contados en la prensa mundial cada 15 minutos y comparados con lo normal de cada país '
          '(mismo día de la semana, últimas 4 semanas).',
          style: Txt.bodySoft.copyWith(fontSize: 12),
        ),
        _section('Fuera de lo normal'),
        if (sweep.anomalies.isEmpty) Text('Ningún pico ahora mismo.', style: Txt.bodySoft),
        for (final a in sweep.anomalies.take(30)) ...[_AnomalyTile(a: a, now: now), const SizedBox(height: 10)],
        if (sweep.offRadar.isNotEmpty) ...[
          _section('Lo que no sale en titulares'),
          for (final o in sweep.offRadar) ...[
            SurfaceCard(
              onTap: o.url == null ? null : () => openSource(o.url!),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TrText(o.title, style: Txt.label.copyWith(fontSize: 15)),
                  const SizedBox(height: 6),
                  Text(o.why, style: Txt.bodySoft.copyWith(fontSize: 12)),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
        ],
        _section('Cómo se calcula'),
        Text(
          '• Fuente: GDELT 2.0, que codifica automáticamente noticias de todo el mundo (tipos CAMEO). Sirve para '
          'volúmenes y tendencias; una noticia suelta puede estar mal codificada (fiabilidad C3).\n'
          '• Pico: sucesos de hoy frente a lo esperable para las mismas horas, con una dispersión robusta; '
          'si todo el país sale más en las noticias, se amortigua.\n'
          '• Hace falta que lo cuenten al menos 2 medios distintos.\n'
          '• Con menos de 14 días de historia el umbral es más exigente.\n'
          '• Relevancia para ti: gravedad × cercanía a Bélgica × novedad × variedad de medios.\n'
          '• Leídas hoy: ${sweep.slicesToday} rebanadas de 15 min'
          '${sweep.lastSlice == null ? '' : ' (última: ${_hm(sweep.lastSlice!)} UTC)'}.',
          style: Txt.body.copyWith(fontSize: 12),
        ),
      ],
    ),
  );

  static String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

class _AnomalyTile extends StatelessWidget {
  const _AnomalyTile({required this.a, required this.now});
  final SweepAnomaly a;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final tone = sweepTone(a.level);
    final days = a.since == null ? 0 : now.difference(a.since!).inDays;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(a.name, style: Txt.label.copyWith(fontSize: 16))),
              TagPill(icon: Icons.trending_up_rounded, label: a.levelLabel, tone: tone),
            ],
          ),
          const SizedBox(height: 4),
          Text(a.kind.label, style: Txt.body.copyWith(fontSize: 13)),
          const SizedBox(height: 6),
          Text(
            '${a.count} sucesos hoy · ~${a.expected.round()} normales (${_ratio(a)}) · ${a.domains} medios'
            '${days >= 1 ? ' · desde hace $days ${days == 1 ? 'día' : 'días'}' : ''}'
            '${a.coldStart ? ' · aún aprendiendo lo normal' : ''}',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
          const SizedBox(height: 8),
          MiniBarChart(values: a.trend, tone: tone, height: 36),
          const SizedBox(height: 4),
          Text('Últimos 14 días (sucesos por cuarto de hora)', style: Txt.caption.copyWith(fontSize: 9)),
          const SizedBox(height: 8),
          for (final r in a.refs.take(4))
            InkWell(
              onTap: r.url.isEmpty ? null : () => openSource(r.url),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: TrText(
                  r.title,
                  prefix: '• ',
                  suffix: ' — ${r.domain}',
                  style: Txt.body.copyWith(fontSize: 12),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
