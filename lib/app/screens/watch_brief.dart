import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/watch.dart';
import '../../core/watch_brief.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import '../translate/translations.dart';
import 'world_home.dart' show openSource;

String _ago(DateTime at, DateTime now) {
  final m = now.difference(at).inMinutes;
  if (m < 60) return 'hace ${m < 1 ? 1 : m} min';
  final h = m ~/ 60;
  return h < 24 ? 'hace $h h' : 'hace ${h ~/ 24} d';
}

/// Portada de Mundo: lo esencial del briefing y la puerta al completo.
class BriefingCard extends StatelessWidget {
  const BriefingCard({super.key, required this.board, required this.now});
  final Blackboard board;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final b = board.latest<DailyBriefing>();
    if (b == null) {
      return SurfaceCard(
        child: Text('El briefing se está preparando: el centro de inteligencia hace su primera vuelta.', style: Txt.bodySoft),
      );
    }
    final p = board.latest<BriefingProse>();
    final prose = p != null && p.digest == b.digest ? p.sections[BriefSection.essentials] : null;
    final ess = b.of(BriefSection.essentials);
    return SurfaceCard(
      onTap: () => BriefingScreen.open(context, board: board, now: now),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: const TagPill(icon: Icons.summarize_outlined, label: 'Briefing', tone: Tone.blue),
            trailing: b.edition,
          ),
          const SizedBox(height: 10),
          if (prose != null)
            Text(prose, style: Txt.prose)
          else if (ess.isEmpty)
            Text('Sin novedades de peso ahora mismo.', style: Txt.bodySoft)
          else
            for (final i in ess) ...[
              _BriefText(item: i, briefing: b, prefix: '• ', style: Txt.body),
              const SizedBox(height: 6),
            ],
          const SizedBox(height: 8),
          Text(
            'Fuentes al día: ${b.sourcesOk} de ${b.sourcesTotal} · actualizado ${_ago(b.at, now)}',
            style: Txt.caption.copyWith(fontSize: 11),
          ),
          const SizedBox(height: 4),
          Text('Abrir el briefing completo', style: Txt.label.copyWith(fontSize: 12, color: Tone.blue.fg)),
        ],
      ),
    );
  }
}

class BriefingScreen extends StatelessWidget {
  const BriefingScreen({super.key, required this.board, required this.now});
  final Blackboard board;
  final DateTime now;

  static Future<void> open(BuildContext context, {required Blackboard board, required DateTime now}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => BriefingScreen(board: board, now: now)));

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: const Text('Briefing'), backgroundColor: Ui.bg),
    body: ListenableBuilder(
      listenable: board,
      builder: (context, _) {
        final b = board.latest<DailyBriefing>();
        if (b == null) return Center(child: Text('Preparando…', style: Txt.bodySoft));
        final p = board.latest<BriefingProse>();
        final prose = p != null && p.digest == b.digest ? p : null;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Text('Edición ${b.edition} · ${_ago(b.at, now)}', style: Txt.caption),
            if (prose != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Redacción pulida por la IA local (${prose.model}) a partir de las notas; las notas, debajo de cada bloque.',
                  style: Txt.bodySoft.copyWith(fontSize: 11),
                ),
              ),
            for (final s in BriefSection.values)
              if (b.of(s).isNotEmpty) _Section(section: s, items: b.of(s), prose: prose?.sections[s], briefing: b, now: now),
            const SizedBox(height: 20),
            Text('Salud del sistema', style: Txt.caption),
            const SizedBox(height: 6),
            Text(
              '${b.sourcesOk} de ${b.sourcesTotal} fuentes con datos de las últimas 24 h.'
              '${b.stale.isEmpty ? '' : ' Sin datos recientes: ${b.stale.take(12).join(', ')}${b.stale.length > 12 ? '…' : ''}.'}'
              ' Que una fuente calle no significa que todo esté en calma.',
              style: Txt.bodySoft.copyWith(fontSize: 12),
            ),
          ],
        );
      },
    ),
  );
}

class _Section extends StatelessWidget {
  const _Section({required this.section, required this.items, required this.prose, required this.briefing, required this.now});
  final BriefSection section;
  final List<BriefItem> items;
  final String? prose;
  final DailyBriefing briefing;
  final DateTime now;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(section.label.toUpperCase(), style: Txt.caption),
        const SizedBox(height: 8),
        if (prose != null) ...[Text(prose!, style: Txt.prose), const SizedBox(height: 8)],
        for (final (n, i) in items.indexed)
          InkWell(
            onTap: () => WhySheet.show(context, item: i, ref: 'N${n + 1}', now: now, translation: briefing.translationOf(i)),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 30,
                    child: Text(
                      '[N${n + 1}]',
                      style: Txt.caption.copyWith(fontSize: 10, color: briefing.isNew(i) ? Tone.amber.fg : null),
                    ),
                  ),
                  Expanded(
                    child: _BriefText(
                      item: i,
                      briefing: briefing,
                      prefix: section == BriefSection.voices && i.bloc != null ? '${i.bloc!.label}: ' : '',
                      suffix: [
                        if (i.probability case final p?) ' (${IcdBand.of(p).label.toLowerCase()}, ${IcdBand.of(p).range})',
                        if (briefing.isNew(i)) ' · nuevo',
                      ].join(),
                      style: prose == null ? Txt.body : Txt.bodySoft.copyWith(fontSize: 12),
                    ),
                  ),
                  Icon(Icons.help_outline_rounded, size: 14, color: Ui.inkSoft),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

/// "¿Por qué creemos esto?": de dónde sale una frase del briefing.
class WhySheet extends StatelessWidget {
  const WhySheet({super.key, required this.item, required this.ref, required this.now, this.translation});
  final BriefItem item;
  final String ref;
  final DateTime now;

  /// Si la frase lleva algo traducido: el original.
  final BriefTranslation? translation;

  static Future<void> show(
    BuildContext context, {
    required BriefItem item,
    required String ref,
    required DateTime now,
    BriefTranslation? translation,
  }) => showModalBottomSheet<void>(
    context: context,
    backgroundColor: Ui.bg,
    builder: (_) => WhySheet(item: item, ref: ref, now: now, translation: translation),
  );

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('¿Por qué creemos esto?', style: Txt.title),
          const SizedBox(height: 10),
          Text('[$ref] ${item.text}', style: Txt.body),
          if (translation case final t?) ...[
            const SizedBox(height: 6),
            Text(
              '${t.hint}${t.doubtful ? ' (dudosa: las cifras no cuadraban)' : ''}. Original: «${t.original}»',
              style: Txt.bodySoft.copyWith(fontSize: 12),
            ),
          ],
          const SizedBox(height: 10),
          Text('Bloque: ${item.section.label} · ${_ago(item.at, now)}', style: Txt.bodySoft.copyWith(fontSize: 12)),
          if (item.probability case final p?)
            Text(
              'Probabilidad: ${IcdBand.of(p).label} (${IcdBand.of(p).range})',
              style: Txt.bodySoft.copyWith(fontSize: 12),
            ),
          if (item.confidence case final c?) Text(c.label, style: Txt.bodySoft.copyWith(fontSize: 12)),
          if (item.bloc case final b?) Text('Procedencia: ${b.label}', style: Txt.bodySoft.copyWith(fontSize: 12)),
          Text(
            item.basis.isEmpty ? 'Frase de contexto, sin datos enlazados.' : 'Se apoya en ${item.basis.length} datos registrados.',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
          const SizedBox(height: 6),
          Text(
            'La frase la arma el código con reglas fijas; la IA local solo puede pulir la redacción, nunca añadir hechos.',
            style: Txt.caption.copyWith(fontSize: 11),
          ),
          if (item.url case final u?) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => openSource(u),
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: const Text('Ver la fuente'),
            ),
          ],
        ],
      ),
    ),
  );
}

/// Una frase del briefing: en español, con su original a un toque si
/// llevaba algo traducido.
class _BriefText extends StatelessWidget {
  const _BriefText({required this.item, required this.briefing, required this.style, this.prefix = '', this.suffix = ''});
  final BriefItem item;
  final DailyBriefing briefing;
  final TextStyle style;
  final String prefix;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    final t = briefing.translationOf(item);
    if (t == null) return Text('$prefix${item.text}$suffix', style: style);
    return TrText.done(item.text, original: t.original, hint: t.hint, doubtful: t.doubtful, prefix: prefix, suffix: suffix, style: style);
  }
}
