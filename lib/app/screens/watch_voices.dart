import 'package:material_ui/material_ui.dart';

import '../../core/watch.dart';
import '../../core/watch_voices.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import '../translate/translations.dart';
import 'world_home.dart' show openSource;

/// Tarjeta para Mundo: de qué hablan a la vez varios bloques y la asimetría
/// de volumen. Se abre la pantalla completa al tocarla.
class VoicesCard extends StatelessWidget {
  const VoicesCard({super.key, required this.board, required this.now});
  final VoicesBoard board;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final top = board.topics.take(3).toList();
    return SurfaceCard(
      onTap: () => VoicesScreen.open(context, board, now),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: const TagPill(icon: Icons.record_voice_over_outlined, label: 'Voces del mundo', tone: Tone.blue),
            trailing: '${board.covered.length} BLOQUES',
          ),
          const SizedBox(height: 8),
          Text(
            top.isEmpty ? 'Aún no hay temas comunes entre bloques.' : 'De qué hablan a la vez',
            style: Txt.label.copyWith(fontSize: 15),
          ),
          const SizedBox(height: 10),
          for (final t in top) ...[
            Text(t.label, style: Txt.body.copyWith(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Wrap(spacing: 4, runSpacing: 4, children: [for (final b in t.blocs) _BlocChip(b)]),
            const SizedBox(height: 10),
          ],
          Text(
            'Cada bloque tiene el mismo espacio y su procedencia a la vista. ${VoiceLabels.officialNote}',
            style: Txt.bodySoft.copyWith(fontSize: 11),
          ),
          const SizedBox(height: 6),
          Text('Ver todas las voces', style: Txt.label.copyWith(fontSize: 12, color: Tone.blue.fg)),
        ],
      ),
    );
  }
}

class _BlocChip extends StatelessWidget {
  const _BlocChip(this.bloc);
  final Bloc bloc;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: Tone.neutral.bg, borderRadius: BorderRadius.circular(99)),
    child: Text(bloc.label, style: Txt.caption.copyWith(fontSize: 10, color: Tone.neutral.fg)),
  );
}

/// «Voces del mundo»: tema a tema, qué dice cada bloque, quién lo dice y qué
/// calla; y cuánto publica cada uno.
class VoicesScreen extends StatelessWidget {
  const VoicesScreen({super.key, required this.board, required this.now});
  final VoicesBoard board;
  final DateTime now;

  static Future<void> open(BuildContext context, VoicesBoard board, DateTime now) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => VoicesScreen(board: board, now: now)),
  );

  Widget _section(String t) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 8),
    child: Text(t, style: Txt.caption),
  );

  @override
  Widget build(BuildContext context) {
    final covered = board.covered;
    return Scaffold(
      backgroundColor: Ui.bg,
      appBar: AppBar(title: const Text('Voces del mundo'), backgroundColor: Ui.bg),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(
            'Lo que dice cada bloque sobre los mismos temas, con el mismo espacio para todos. '
            'La neutralidad no sale de promediar: sale de oír a todos, ver quién habla y lo que cada uno calla. '
            '${VoiceLabels.officialNote}',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
          _section('TEMAS'),
          if (board.topics.isEmpty) Text('Aún no hay temas de los que hablen varios bloques.', style: Txt.bodySoft),
          for (final t in board.topics) _TopicCard(topic: t, covered: covered, now: now),
          _section('Cuánto publica cada bloque (48 h)'),
          _Volume(volume: board.volume),
          const SizedBox(height: 6),
          Text(
            'Unos publican mucho más que otros. Por eso nadie ocupa más de ${VoiceTopic.perBloc} titulares por tema.',
            style: Txt.bodySoft.copyWith(fontSize: 11),
          ),
          _section('A quién se escucha'),
          for (final s in board.sources)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '${s.bloc.label} · ${s.name} · ${VoiceLabels.of(s.kind, s.id)} · fiabilidad ${s.reliability.code}',
                style: Txt.body.copyWith(fontSize: 12),
              ),
            ),
          const SizedBox(height: 8),
          Text(
            'No se recogen ni enlazan los medios rusos cuya difusión está prohibida en la UE (RT, Sputnik, RIA Novosti '
            'y otros, con sus espejos). La posición rusa llega por fuentes no sancionadas: Kremlin, Gobierno, TASS.',
            style: Txt.bodySoft.copyWith(fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _TopicCard extends StatelessWidget {
  const _TopicCard({required this.topic, required this.covered, required this.now});
  final VoiceTopic topic;
  final Set<Bloc> covered;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final t = topic;
    final silent = t.silent(covered);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t.label, style: Txt.label.copyWith(fontSize: 16)),
            const SizedBox(height: 4),
            TrText(t.headline, prefix: '${t.blocs.length} bloques · «', suffix: '»', style: Txt.bodySoft.copyWith(fontSize: 12)),
            for (final s in t.slots) ...[
              const SizedBox(height: 10),
              Text(s.bloc.label.toUpperCase(), style: Txt.caption.copyWith(fontSize: 10)),
              for (final i in s.items)
                InkWell(
                  onTap: i.url == null ? null : () => openSource(i.url!),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: TrText(
                      i.title,
                      prefix: '${i.sourceName} (${i.voice}, ${i.reliability.code}): ',
                      style: Txt.body.copyWith(fontSize: 12),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              if (s.omits.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    'No menciona: ${s.omits.join(', ')}',
                    style: Txt.bodySoft.copyWith(fontSize: 11, color: Tone.amber.fg),
                  ),
                ),
            ],
            if (silent.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Sin titulares sobre esto: ${silent.map((b) => b.label).join(', ')}.',
                style: Txt.bodySoft.copyWith(fontSize: 11),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Volume extends StatelessWidget {
  const _Volume({required this.volume});
  final Map<Bloc, int> volume;

  @override
  Widget build(BuildContext context) {
    final entries = [
      for (final b in Bloc.values)
        if (volume.containsKey(b)) (b, volume[b]!),
    ];
    final maxV = entries.fold<int>(1, (m, e) => e.$2 > m ? e.$2 : m);
    return Column(
      children: [
        for (final (b, n) in entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                SizedBox(width: 110, child: Text(b.label, style: Txt.body.copyWith(fontSize: 12))),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: n / maxV,
                      minHeight: 6,
                      backgroundColor: Ui.line,
                      color: Tone.blue.fg,
                    ),
                  ),
                ),
                SizedBox(width: 36, child: Text('$n', textAlign: TextAlign.right, style: Txt.caption)),
              ],
            ),
          ),
      ],
    );
  }
}
