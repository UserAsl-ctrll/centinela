import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/watch.dart';
import '../../core/watch_dims.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import '../translate/translations.dart';
import 'world_home.dart' show openSource;

Tone dimTone(IndicatorState s) => switch (s) {
  IndicatorState.alert => Tone.red,
  IndicatorState.watch => Tone.amber,
  IndicatorState.normal => Tone.green,
  IndicatorState.unknown => Tone.neutral,
};

IconData dimIcon(Dimension d) => switch (d) {
  Dimension.tech => Icons.precision_manufacturing_outlined,
  Dimension.resources => Icons.bolt_outlined,
  Dimension.cyber => Icons.shield_outlined,
  Dimension.space => Icons.satellite_alt_outlined,
  Dimension.markets => Icons.query_stats_outlined,
  _ => Icons.public,
};

String _ago(DateTime at, DateTime now) {
  final m = now.difference(at).inMinutes;
  if (m.abs() < 60) return m >= 0 ? 'hace ${m < 1 ? 1 : m} min' : 'en ${-m} min';
  final h = m ~/ 60;
  if (h.abs() < 24) return h >= 0 ? 'hace $h h' : 'en ${-h} h';
  return h >= 0 ? 'hace ${h ~/ 24} d' : 'en ${-h ~/ 24} d';
}

/// Tarjeta compacta de una dimensión (para Mundo o el centro de
/// inteligencia).
class DimensionCard extends StatelessWidget {
  const DimensionCard({super.key, required this.board, required this.now, this.onTap});
  final DimensionBoard board;
  final DateTime now;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final w = board.worst;
    final shown = board.indicators.where((i) => i.state != IndicatorState.unknown).take(3).toList();
    return SurfaceCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: TagPill(icon: dimIcon(board.dimension), label: board.dimension.label, tone: dimTone(w)),
            trailing: w == IndicatorState.unknown ? null : w.label.toUpperCase(),
          ),
          const SizedBox(height: 8),
          Text(board.summary, style: Txt.body),
          if (shown.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final i in shown)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    Icon(Icons.circle, size: 8, color: dimTone(i.state).fg),
                    const SizedBox(width: 8),
                    Expanded(child: Text(i.label, style: Txt.bodySoft.copyWith(fontSize: 12), maxLines: 1, overflow: TextOverflow.ellipsis)),
                    Text(i.valueText, style: Txt.label.copyWith(fontSize: 12)),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Las cinco dimensiones juntas: tarjetas que abren su pantalla.
class DimensionsSection extends StatelessWidget {
  const DimensionsSection({super.key, required this.board, required this.now});
  final Blackboard board;
  final DateTime now;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: board,
    builder: (context, _) {
      final d = board.latest<DimensionsBoard>();
      if (d == null) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final dim in DimensionsBoard.covered)
            if (d.of(dim) case final b?) ...[
              DimensionCard(
                board: b,
                now: now,
                onTap: () => DimensionsScreen.open(context, board: board, now: now, initial: dim),
              ),
              const SizedBox(height: Ui.gap),
            ],
        ],
      );
    },
  );
}

/// Pantalla de las dimensiones, una pestaña por dimensión.
class DimensionsScreen extends StatelessWidget {
  const DimensionsScreen({super.key, required this.board, required this.now, this.initial = Dimension.tech});
  final Blackboard board;
  final DateTime now;
  final Dimension initial;

  static Future<void> open(BuildContext context, {required Blackboard board, required DateTime now, Dimension initial = Dimension.tech}) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => DimensionsScreen(board: board, now: now, initial: initial)),
      );

  @override
  Widget build(BuildContext context) {
    const dims = DimensionsBoard.covered;
    final start = dims.indexOf(initial);
    return DefaultTabController(
      length: dims.length,
      initialIndex: start < 0 ? 0 : start,
      child: Scaffold(
        backgroundColor: Ui.bg,
        appBar: AppBar(
          title: const Text('Dimensiones'),
          backgroundColor: Ui.bg,
          bottom: TabBar(isScrollable: true, tabs: [for (final d in dims) Tab(text: d.label)]),
        ),
        body: ListenableBuilder(
          listenable: board,
          builder: (context, _) {
            final all = board.latest<DimensionsBoard>();
            return TabBarView(
              children: [
                for (final d in dims)
                  if (all?.of(d) case final b?)
                    _DimensionView(board: b, now: now)
                  else
                    Center(child: Text('Sin datos todavía.', style: Txt.bodySoft)),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DimensionView extends StatelessWidget {
  const _DimensionView({required this.board, required this.now});
  final DimensionBoard board;
  final DateTime now;

  static const _notes = <Dimension, String>{
    Dimension.tech:
        'Tecnología con impacto: robots, agentes de IA y empleo. Los anuncios de empresas son afirmaciones corporativas hasta que haya cifras independientes.',
    Dimension.resources:
        'Energía en Bélgica y vecinos, gas almacenado y controles de exportación de bienes estratégicos (chips, tierras raras, fármacos, fertilizantes).',
    Dimension.cyber:
        'Avisos oficiales (CCB, CERT-EU), fallos ya explotados (CISA) y ransomware. Atribución técnica (un grupo) no es atribución política (un Estado).',
    Dimension.space: 'Clima espacial (GPS, radio, red eléctrica) y lanzamientos, sobre todo militares o tripulados.',
    Dimension.markets:
        'Segunda opinión de los mercados de predicción. Pueden manipularse con poca liquidez y nunca disparan alertas.',
  };

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
    children: [
      Text(board.summary, style: Txt.title),
      const SizedBox(height: 6),
      Text(_notes[board.dimension] ?? '', style: Txt.bodySoft.copyWith(fontSize: 12)),
      if (board.indicators.isNotEmpty) ...[
        const SizedBox(height: 18),
        Text('INDICADORES', style: Txt.caption),
        const SizedBox(height: 8),
        for (final i in board.indicators) _IndicatorTile(i: i, now: now),
      ],
      const SizedBox(height: 18),
      Text('DESTACADO', style: Txt.caption),
      const SizedBox(height: 8),
      if (board.items.isEmpty) Text('Nada destacado en los últimos días.', style: Txt.bodySoft),
      for (final it in board.items)
        InkWell(
          onTap: it.url == null ? null : () => openSource(it.url!),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TrText(it.title, style: Txt.body, maxLines: 3, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(
                  [if (it.label.isNotEmpty) it.label, _ago(it.at, now)].join(' · '),
                  style: Txt.caption.copyWith(fontSize: 11),
                ),
                if (it.detail.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: TrText(it.detail, style: Txt.bodySoft.copyWith(fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ),
              ],
            ),
          ),
        ),
    ],
  );
}

class _IndicatorTile extends StatelessWidget {
  const _IndicatorTile({required this.i, required this.now});
  final DimIndicator i;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final tone = dimTone(i.state);
    final change = i.change;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SurfaceCard(
        padding: const EdgeInsets.all(14),
        onTap: i.url == null ? null : () => openSource(i.url!),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(i.label, style: Txt.label.copyWith(fontSize: 13))),
                TagPill(icon: Icons.circle, label: i.state.label, tone: tone),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              [
                i.valueText,
                if (change != null) '${change >= 0 ? '+' : ''}${change.abs() >= 10 ? change.round() : change.toStringAsFixed(1)} frente a antes',
                if (i.threshold != null) 'umbral ${i.threshold!.round()}${i.unit.isEmpty ? '' : ' ${i.unit}'}',
              ].join(' · '),
              style: Txt.body.copyWith(fontSize: 13),
            ),
            if (i.note.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(i.note, style: Txt.bodySoft.copyWith(fontSize: 12)),
            ],
            const SizedBox(height: 4),
            Text(
              [if (i.source.isNotEmpty) i.source, if (i.at case final at?) _ago(at, now)].join(' · '),
              style: Txt.caption.copyWith(fontSize: 10),
            ),
          ],
        ),
      ),
    );
  }
}
