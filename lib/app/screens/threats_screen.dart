import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/brain.dart';
import '../../core/event_bus.dart';
import '../../core/forecast.dart';
import '../../core/today.dart';
import '../advice_done.dart';
import '../home_slots.dart';
import '../today_visit.dart';
import '../translate/translations.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'forecasts_screen.dart';
import 'situation_screen.dart';
import 'situation_widgets.dart';
import 'threat_widgets.dart';

/// Las amenazas de ahora mismo, vengan del tablero o de las situaciones.
Glance _glance(Blackboard board, DateTime now) =>
    Glance.of(todayModel(board, now), digest: board.latest<DayDigest>(), threats: board.latest<ThreatBoard>());

/// Pestaña «Amenazas»: todo lo que puede ir a peor, separado por lo cerca que
/// está de pasar, y los pronósticos con su nota.
class ThreatsScreen extends StatelessWidget {
  const ThreatsScreen({
    super.key,
    required this.board,
    required this.bus,
    this.now = DateTime.now,
    this.slots = const HomeSlots(),
  });
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;
  final HomeSlots slots;

  static String _meaning(ThreatStage s) => switch (s) {
    ThreatStage.active => 'Ya te puede tocar.',
    ThreatStage.building => 'Hay señales de que va a más.',
    ThreatStage.horizon => 'Posible, pero aún lejos. Solo se vigila.',
  };

  @override
  Widget build(BuildContext context) {
    final t = now();
    final m = todayModel(board, t);
    final g = _glance(board, t);
    final book = board.latest<ForecastBook>();
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Semantics(header: true, child: Text('Amenazas', style: Txt.headline)),
          ),
          if (m.blindText case final b?) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: PointRow('Vigilando a ciegas: $b', icon: Icons.visibility_off_outlined, iconSize: 18, color: Tone.amber.fg),
            ),
          ],
          if (g.threats.isEmpty) ...[
            const SizedBox(height: 12),
            SurfaceCard(
              child: SizedBox(
                width: double.infinity,
                child: Text(g.noThreats, style: Txt.body.copyWith(fontSize: 15)),
              ),
            ),
          ],
          for (final stage in ThreatStage.values.reversed)
            if (g.threats.where((x) => x.stage == stage).toList() case final list when list.isNotEmpty) ...[
              BlockTitle('${stage.label} (${list.length})'),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                child: Text(_meaning(stage), style: Txt.bodySoft),
              ),
              _StageCard(
                key: ValueKey('etapa:${stage.name}'),
                list: list,
                onOpen: (x) => ThreatScreen.open(context, x.id, board: board, bus: bus, now: now),
              ),
            ],
          if (g.threats.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
              child: Text(
                'Las barras dicen lo grave que sería para ti si pasa, no lo probable que es. '
                'La probabilidad solo sale cuando se puede calcular.',
                style: Txt.bodySoft,
              ),
            ),
          const BlockTitle('Pronósticos'),
          SurfaceCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: LinkRow(
              icon: Icons.fact_check_outlined,
              title: 'Qué hemos dicho y qué ha pasado',
              detail: book == null || book.all.isEmpty
                  ? 'Todavía no hay ninguno apuntado.'
                  : '${book.open.length} abiertos, ${book.resolved.length} comprobados.',
              onTap: () => ForecastsScreen.open(context, board: board, bus: bus, now: now, slots: slots),
            ),
          ),
        ],
      ),
    );
  }
}

/// Una amenaza entera: en qué punto está, su punto débil, por qué lo creemos,
/// lo probable que es y qué hacer.
class ThreatScreen extends StatefulWidget {
  const ThreatScreen({super.key, required this.id, required this.board, required this.bus, this.now = DateTime.now});
  final String id;
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  static Future<void> open(
    BuildContext context,
    String id, {
    required Blackboard board,
    required EventBus bus,
    DateTime Function() now = DateTime.now,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => ThreatScreen(id: id, board: board, bus: bus, now: now)),
  );

  @override
  State<ThreatScreen> createState() => _ThreatScreenState();
}

class _ThreatScreenState extends State<ThreatScreen> {
  /// Si desaparece mientras se lee, la ficha sigue y lo dice.
  Threat? _last;

  @override
  void initState() {
    super.initState();
    AdviceDone.load(widget.now()).ignore();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: const Text('Amenaza'), backgroundColor: Ui.bg),
    body: ListenableBuilder(
      listenable: widget.board,
      builder: (context, _) {
        final found = _glance(widget.board, widget.now()).threats.where((t) => t.id == widget.id).firstOrNull;
        final t = _last = found ?? _last;
        if (t == null) {
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Esta amenaza ya no está en la lista.', style: Txt.body.copyWith(fontSize: 15)),
          );
        }
        return _page(t, gone: found == null);
      },
    ),
  );

  Widget _page(Threat t, {required bool gone}) {
    final now = widget.now();
    final severity = t.severity.clamp(1, 3);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Fact(icon: domainLook(t.domain), text: t.domain.label),
              const SizedBox(height: 10),
              TrText(t.title, style: Txt.headline.copyWith(fontSize: 27)),
              const SizedBox(height: 10),
              Text(gone ? 'Ya no está en la lista: puede que se haya acabado.' : '${t.stage.label}.', style: Txt.body.copyWith(fontSize: 16)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 16,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ExcludeSemantics(child: SeverityBar(severity)),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text('${ThreatText.severity(severity)} si pasa', style: Txt.label.copyWith(fontSize: 14)),
                      ),
                    ],
                  ),
                  Fact(icon: Icons.near_me_outlined, text: ThreatText.reach(t.reach)),
                  if (t.updatedAt case final u?) Fact(icon: Icons.schedule_rounded, text: 'Al día ${SituationText.ago(u, now)}'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        if (t.advice.isNotEmpty) ...[
          SheetCard('Qué te recomiendo', [AdviceList(advice: t.advice, now: widget.now)]),
          const SizedBox(height: Ui.gap),
        ],
        if (t.weakness.isNotEmpty) ...[
          SheetCard('El punto débil', [TrText(t.weakness, style: Txt.body.copyWith(fontSize: 15))]),
          const SizedBox(height: Ui.gap),
        ],
        SheetCard('Por qué lo vigilamos', [
          if (t.why.isEmpty) Text('No tenemos apuntado el motivo.', style: Txt.body),
          for (final w in t.why) PointRow(Translations.es(w)),
          Text('Confianza ${t.confidence.label.toLowerCase()}.', style: Txt.bodySoft),
        ]),
        const SizedBox(height: Ui.gap),
        LikelihoodCard(outlook: t.outlook),
        if (t.situationId case final id?) ...[
          const SizedBox(height: Ui.gap),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: () => SituationScreen.open(context, id, board: widget.board, bus: widget.bus, now: widget.now),
            icon: const Icon(Icons.article_outlined),
            label: const Text('Ver la situación entera'),
          ),
        ],
        // Con situación, las pruebas están allí: no se repiten.
        if (t.situationId == null && t.evidence.isNotEmpty) ...[
          BlockTitle('Pruebas (${t.evidence.length})'),
          for (final e in t.evidence.take(12)) ...[EvidenceCard(evidence: e, now: now), const SizedBox(height: 8)],
        ],
      ],
    );
  }
}

/// Las de una etapa: las que más importan, y el resto a un toque.
class _StageCard extends StatefulWidget {
  const _StageCard({super.key, required this.list, required this.onOpen});
  final List<Threat> list;
  final ValueChanged<Threat> onOpen;

  static const few = 8;

  @override
  State<_StageCard> createState() => _StageCardState();
}

class _StageCardState extends State<_StageCard> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final list = widget.list;
    final shown = _all || list.length <= _StageCard.few + 1 ? list : list.take(_StageCard.few).toList();
    return SurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: Column(
        children: [
          for (final (i, x) in shown.indexed) ...[
            if (i > 0) Divider(height: 1, color: Ui.line),
            ThreatRow(key: ValueKey('amenaza:${x.id}'), threat: x, grouped: true, onTap: () => widget.onOpen(x)),
          ],
          if (shown.length < list.length)
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: () => setState(() => _all = true),
              child: Text('Ver las otras ${list.length - shown.length}'),
            ),
        ],
      ),
    );
  }
}
