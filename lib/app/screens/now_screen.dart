import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/brain.dart';
import '../../core/countries.dart';
import '../../core/event_bus.dart';
import '../../core/now.dart';
import '../../core/situation.dart';
import '../../core/today.dart';
import '../translate/translations.dart';
import '../ui/tokens.dart';
import 'analysis_cards.dart';
import 'situation_screen.dart';
import 'situation_widgets.dart';
import 'threat_widgets.dart' show compactTitle;

IconData nowLook(NowKind k) => switch (k) {
  NowKind.sabotage => Icons.content_cut_rounded,
  NowKind.attack => Icons.crisis_alert_rounded,
  NowKind.cyber => Icons.bug_report_outlined,
  NowKind.military => Icons.shield_outlined,
  NowKind.supply => Icons.bolt_rounded,
  NowKind.hazard => Icons.warning_amber_rounded,
  NowKind.economy => Icons.trending_down_rounded,
  NowKind.politics => Icons.account_balance_outlined,
};

abstract final class NowText {
  static String sources(NowItem i) => switch (i.trust) {
    NowTrust.official => i.outlets > 1 ? 'oficial y ${i.outlets - 1} más' : 'fuente oficial',
    NowTrust.several || NowTrust.same => '${i.outlets} medios',
    NowTrust.single => 'una sola fuente',
  };

  static String places(NowItem i) => [for (final c in i.places.take(3)) ?Countries.byCode(c)?.name].join(', ');
}

/// Los filtros por clase, con cuántas hay de cada una. Sin ninguna, no sale.
class NowFilter extends StatelessWidget {
  const NowFilter({super.key, required this.board, required this.value, required this.onChanged});
  final NowBoard board;
  final NowKind? value;
  final ValueChanged<NowKind?> onChanged;

  @override
  Widget build(BuildContext context) {
    final options = <(NowKind?, String, int)>[
      (null, 'Todo', board.items.length),
      for (final k in NowKind.values)
        if (board.of(k).length case final n when n > 0) (k, k.plural, n),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (k, label, n) in options)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                key: ValueKey('ahora:${k?.name ?? 'todo'}'),
                label: Text('$label $n'),
                labelStyle: Txt.label.copyWith(color: k == value ? Ui.bg : Ui.ink),
                selected: k == value,
                showCheckmark: false,
                selectedColor: Ui.ink,
                backgroundColor: Ui.card,
                side: BorderSide(color: k == value ? Ui.ink : Ui.line),
                shape: const StadiumBorder(),
                onSelected: (_) => onChanged(k),
              ),
            ),
        ],
      ),
    );
  }
}

/// Una noticia en la lista: qué es, qué ha pasado, cuándo y quién lo dice.
class NowRow extends StatelessWidget {
  const NowRow({super.key, required this.item, required this.now, required this.onTap});
  final NowItem item;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final alone = item.trust == NowTrust.single;
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Ui.rInner),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(nowLook(item.kind), size: 20, color: Ui.ink),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(Translations.es(item.title), style: compactTitle, maxLines: 3, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: '${item.kind.label}, ${SituationText.ago(item.at, now)}, '),
                          TextSpan(
                            text: NowText.sources(item),
                            style: alone ? TextStyle(color: Tone.amber.fg, fontWeight: FontWeight.w600) : null,
                          ),
                        ],
                      ),
                      style: Txt.bodySoft.copyWith(height: 1.3),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Todas las noticias de las últimas horas, con su filtro.
class NowScreen extends StatefulWidget {
  const NowScreen({super.key, required this.board, required this.bus, this.kind, this.now = DateTime.now});
  final Blackboard board;
  final EventBus bus;
  final NowKind? kind;
  final DateTime Function() now;

  static Future<void> open(BuildContext context, {required Blackboard board, required EventBus bus, NowKind? kind, DateTime Function() now = DateTime.now}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NowScreen(board: board, bus: bus, kind: kind, now: now)));

  @override
  State<NowScreen> createState() => _NowScreenState();
}

class _NowScreenState extends State<NowScreen> {
  late NowKind? _kind = widget.kind;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: const Text('Ahora mismo'), backgroundColor: Ui.bg),
    body: ListenableBuilder(
      listenable: Listenable.merge([widget.board, Translations.book]),
      builder: (context, _) {
        final b = widget.board.latest<NowBoard>();
        final now = widget.now();
        final list = b?.of(_kind) ?? const <NowItem>[];
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
          itemCount: list.length + 1,
          itemBuilder: (context, i) => i == 0
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (b != null) NowFilter(board: b, value: _kind, onChanged: (k) => setState(() => _kind = k)),
                    const SizedBox(height: 8),
                    if (list.isEmpty) const BlockNote('Ahora no hay ninguna noticia de esto.'),
                  ],
                )
              : NowRow(
                  item: list[i - 1],
                  now: now,
                  onTap: () => NowItemScreen.open(context, list[i - 1].id, board: widget.board, bus: widget.bus, now: widget.now),
                ),
        );
      },
    ),
  );
}

/// Una noticia con su estudio: qué ha pasado, cómo de seguro es, por qué
/// importa, qué dice cada parte, qué puede venir y quién lo cuenta.
class NowItemScreen extends StatefulWidget {
  const NowItemScreen({super.key, required this.id, required this.board, required this.bus, this.now = DateTime.now});
  final String id;
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  static Future<void> open(BuildContext context, String id, {required Blackboard board, required EventBus bus, DateTime Function() now = DateTime.now}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NowItemScreen(id: id, board: board, bus: bus, now: now)));

  @override
  State<NowItemScreen> createState() => _NowItemScreenState();
}

class _NowItemScreenState extends State<NowItemScreen> {
  NowItem? _last;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: const Text('Noticia'), backgroundColor: Ui.bg),
    body: ListenableBuilder(
      listenable: widget.board,
      builder: (context, _) {
        final i = _last = widget.board.latest<NowBoard>()?.byId(widget.id) ?? _last;
        if (i == null) {
          return Padding(padding: const EdgeInsets.all(24), child: Text('Esta noticia ya no está entre las últimas.', style: Txt.body));
        }
        return _page(context, i);
      },
    ),
  );

  Widget _page(BuildContext context, NowItem i) {
    final now = widget.now();
    final s = i.situationId == null ? null : widget.board.latest<SituationBoard>()?.of(i.situationId!);
    final a = s == null ? null : analysisOf(widget.board, s.id);
    final where = NowText.places(i);
    final body = Txt.body.copyWith(fontSize: 15);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 6,
                children: [
                  Fact(icon: nowLook(i.kind), text: i.kind.label),
                  Fact(icon: Icons.schedule_rounded, text: SituationText.ago(i.at, now)),
                  if (where.isNotEmpty) Fact(icon: Icons.place_outlined, text: where),
                ],
              ),
              const SizedBox(height: 12),
              TrText(i.title, style: Txt.headline.copyWith(fontSize: 25)),
              if (i.summary.isNotEmpty) ...[const SizedBox(height: 10), TrText(i.summary, style: body)],
            ],
          ),
        ),
        const SizedBox(height: 18),
        SheetCard('Cómo de seguro es', [
          Text(i.trust.label, style: Txt.title.copyWith(fontSize: 18)),
          const SizedBox(height: 6),
          Text(switch (i.trust) {
            NowTrust.official => 'Una fuente oficial puede equivocarse o callarse algo, pero responde de lo que dice.',
            NowTrust.several => 'Lo publican ${i.outlets} medios de ${i.origins} entornos distintos: países, idiomas o agencias que no se copian entre sí.',
            NowTrust.same => 'Son ${i.outlets} medios, pero del mismo entorno: pueden estar repitiendo la misma información.',
            NowTrust.single => 'Nadie más lo ha contado por su cuenta. Espera a que lo confirme otra fuente.',
          }, style: body),
        ]),
        if (s != null) ...[
          BlockTitle('Análisis: ${s.title}'),
          SheetCard('Qué está pasando', [
            TrText(a != null && a.what.isNotEmpty ? a.what : s.summary, style: body),
            if (a?.byAi ?? false) ...[const SizedBox(height: 8), Text('Lo ha escrito una IA leyendo las fuentes de este asunto. Puede equivocarse.', style: Txt.bodySoft)],
          ]),
          for (final v in a?.versions.take(3) ?? const <SideVersion>[]) ...[
            const SizedBox(height: Ui.gap),
            SideCard(version: v, evidence: {for (final e in [...s.evidence, ...?a?.evidence]) e.id: e}),
          ],
          const SizedBox(height: Ui.gap),
          SheetCard('Cómo te toca', [
            if (s.impact.isEmpty) Text(SituationText.touch(s), style: body),
            for (final x in s.impact) PointRow(x),
          ]),
          if (a != null && a.next.isNotEmpty) ...[
            const SizedBox(height: Ui.gap),
            SheetCard('Qué puede venir', [for (final x in a.next) PointRow(x)]),
          ],
          if (s.outlook != null) ...[const SizedBox(height: Ui.gap), LikelihoodCard(outlook: s.outlook)],
          const SizedBox(height: Ui.gap),
          OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: Ui.card),
            onPressed: () => SituationScreen.open(context, s.id, board: widget.board, bus: widget.bus, now: widget.now),
            child: const Text('Ver el análisis completo'),
          ),
        ],
        if (s == null) ...[
          const SizedBox(height: Ui.gap),
          SheetCard('Análisis', [Text('Es un suceso suelto: no forma parte de ningún asunto de los que seguimos, así que aún no hay análisis.', style: body)]),
        ],
        BlockTitle('Quién lo cuenta (${i.sources.length})'),
        for (final e in i.sources) ...[EvidenceCard(evidence: e, now: now), const SizedBox(height: 8)],
      ],
    );
  }
}
