import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/brain.dart';
import '../../core/event_bus.dart';
import '../../core/sanctions.dart';
import '../../core/situation.dart';
import '../translate/translations.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'brain_card.dart';
import 'situation_widgets.dart';
import 'threat_widgets.dart';
import 'world_home.dart' show openSource;

/// El análisis más nuevo de una situación; null si aún no hay.
SituationAnalysis? analysisOf(Blackboard board, String situationId) {
  SituationAnalysis? best;
  for (final a in board.recent<SituationAnalysis>()) {
    if (a.situationId == situationId && (best == null || a.at.isAfter(best.at))) best = a;
  }
  return best;
}

(IconData, Tone) standingLook(ClaimStanding s) => switch (s) {
  ClaimStanding.proven => (Icons.verified_outlined, Tone.green),
  ClaimStanding.partly => (Icons.rule_rounded, Tone.blue),
  ClaimStanding.unproven => (Icons.help_outline_rounded, Tone.amber),
  ClaimStanding.contradicted => (Icons.cancel_outlined, Tone.red),
};

/// El sello de una afirmación: icono de color y el nombre en tinta.
class StandingSeal extends StatelessWidget {
  const StandingSeal(this.standing, {super.key});
  final ClaimStanding standing;

  @override
  Widget build(BuildContext context) {
    final (icon, tone) = standingLook(standing);
    return IconPill(icon: icon, text: standing.label, tone: tone);
  }
}

/// Una afirmación con su sello, por qué lo lleva y de dónde sale.
class FindingTile extends StatelessWidget {
  const FindingTile({super.key, required this.finding, required this.evidence});
  final Finding finding;

  /// Pruebas por id, para enseñar las que cita.
  final Map<String, SituationEvidence> evidence;

  @override
  Widget build(BuildContext context) {
    final f = finding;
    final cited = [for (final id in f.evidence) ?evidence[id]];
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TrText(f.text, style: Txt.body.copyWith(fontSize: 15)),
          const SizedBox(height: 6),
          StandingSeal(f.standing),
          if (f.why.isNotEmpty) ...[const SizedBox(height: 4), Text(Translations.es(f.why), style: Txt.bodySoft)],
          // Sin pruebas citadas se dice, lleve el sello que lleve.
          if (cited.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Sin fuente citada.', style: Txt.bodySoft),
            )
          else
            SourceLinks(cited),
        ],
      ),
    );
  }
}

/// De dónde sale algo: un nombre por fuente, que abre el original.
class SourceLinks extends StatelessWidget {
  const SourceLinks(this.sources, {super.key});
  final List<SituationEvidence> sources;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 4,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      for (final e in sources.take(6))
        if (e.url != null && !EuSanctions.isBlockedUrl(e.url))
          TextButton.icon(
            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6)),
            onPressed: () => openSource(e.url!),
            icon: const Icon(Icons.open_in_new_rounded, size: 14),
            label: Text(_name(e), style: Txt.bodySoft),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Text(_name(e), style: Txt.bodySoft),
          ),
    ],
  );

  /// Una parte interesada se marca: lo que cuenta de sí misma vale menos.
  static String _name(SituationEvidence e) =>
      '${e.outlet.isEmpty ? e.origin : e.outlet}${e.interested ? ' (parte interesada)' : ''}';
}

/// El análisis imparcial: qué pasa, en qué coinciden, qué se discute, qué dice
/// cada parte, qué puede venir y qué hacer.
class AnalysisSection extends StatelessWidget {
  const AnalysisSection({super.key, required this.analysis, required this.situation, required this.now, this.unseen = const []});
  final SituationAnalysis analysis;
  final Situation situation;
  final DateTime Function() now;

  /// Lo que no vemos, además de los huecos del análisis.
  final List<String> unseen;

  @override
  Widget build(BuildContext context) {
    final a = analysis;
    final evidence = {for (final e in situation.evidence) e.id: e, for (final e in a.evidence) e.id: e};
    final old = a.situationVersion < situation.version;
    final cards = <Widget>[
      SheetCard('Qué pasa', [
        TrText(a.what, style: Txt.body.copyWith(fontSize: 16, height: 1.45)),
        if (a.matters.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Cómo te toca', style: Txt.label.copyWith(fontSize: 14, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          TrText(a.matters, style: Txt.body.copyWith(fontSize: 15)),
        ],
        const SizedBox(height: 10),
        Text(
          '${a.byAi ? 'Lo ha escrito la IA de ${a.source == 'central' ? 'la central' : 'tu móvil'} con las fuentes de abajo. Puede equivocarse.' : 'Hecho con reglas, a partir de las fuentes de abajo.'}'
          '${old ? ' Ha habido novedades después: se pondrá al día.' : ''}',
          style: Txt.bodySoft,
        ),
      ]),
      if (a.agreed.isNotEmpty)
        SheetCard('En qué coinciden', [for (final f in a.agreed) FindingTile(finding: f, evidence: evidence)]),
      if (a.disputed.isNotEmpty)
        SheetCard('Qué se discute', [for (final f in a.disputed) FindingTile(finding: f, evidence: evidence)]),
      if (a.versions.isNotEmpty) ...[
        const BlockTitle('Cada versión'),
        const BlockNote('Todas las partes tienen un interés. El sello lo ponen las pruebas, no quién lo dice.'),
        for (final v in a.versions) SideCard(version: v, evidence: evidence),
      ],
      if (a.next.isNotEmpty)
        SheetCard('Qué puede venir', [
          for (final n in a.next) PointRow(Translations.es(n), icon: Icons.call_split_rounded, iconSize: 16),
          Text('Son caminos posibles, sin orden ni probabilidad.', style: Txt.bodySoft),
        ]),
      if (a.advice.isNotEmpty) SheetCard('Qué te recomiendo', [AdviceList(advice: a.advice, now: now)]),
      if (a.gaps.isNotEmpty || unseen.isNotEmpty || a.unverified.isNotEmpty)
        SheetCard('Qué no sabemos', [
          for (final g in {...a.gaps, ...unseen}) PointRow(Translations.es(g)),
          if (a.unverified.isNotEmpty) ...[
            Text('Dicho sin fuente: no te fíes', style: Txt.label.copyWith(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            for (final u in a.unverified)
              PointRow(Translations.es(u), icon: Icons.help_outline_rounded, iconSize: 16, color: Tone.amber.fg),
          ],
        ]),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, c) in cards.indexed) ...[if (i > 0) const SizedBox(height: Ui.gap), c],
      ],
    );
  }
}

/// La versión de una parte: qué dice, qué gana, qué se calla y qué hay de verdad.
class SideCard extends StatelessWidget {
  const SideCard({super.key, required this.version, required this.evidence});
  final SideVersion version;
  final Map<String, SituationEvidence> evidence;

  @override
  Widget build(BuildContext context) {
    final v = version;
    Widget part(String title, String text) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Txt.label.copyWith(fontSize: 14, fontWeight: FontWeight.w600)),
          const SizedBox(height: 3),
          TrText(text, style: Txt.body.copyWith(fontSize: 15)),
        ],
      ),
    );
    return SizedBox(
      width: double.infinity,
      child: SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(header: true, child: Text(v.side, style: Txt.title.copyWith(fontSize: 19))),
            part('Qué dice', v.says),
            if (v.interest.isNotEmpty) part('Qué gana', v.interest),
            if (v.omits.isNotEmpty) part('Qué se calla', v.omits),
            if (v.claims.isNotEmpty) ...[
              const SizedBox(height: 14),
              Divider(height: 1, color: Ui.line),
              const SizedBox(height: 14),
              for (final c in v.claims) FindingTile(finding: c, evidence: evidence),
            ],
          ],
        ),
      ),
    );
  }
}

/// «Investigar más»: la inteligencia busca en Internet y enseña qué ha buscado,
/// qué ha encontrado y de dónde sale.
class ResearchCard extends StatefulWidget {
  const ResearchCard({super.key, required this.board, required this.bus, required this.now, required this.situation});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;
  final Situation situation;

  @override
  State<ResearchCard> createState() => _ResearchCardState();
}

class _ResearchCardState extends State<ResearchCard> {
  /// Pasado esto sin respuesta, se dice y se puede repetir.
  static const patience = Duration(minutes: 3);

  final _question = TextEditingController();
  ResearchRequest? _asked;

  @override
  void dispose() {
    _question.dispose();
    super.dispose();
  }

  void _send() {
    final typed = _question.text.trim();
    final at = widget.now();
    final r = ResearchRequest(
      source: 'ui',
      at: at,
      id: 'ui:${widget.situation.id}:${at.millisecondsSinceEpoch}',
      question: typed.isEmpty ? widget.situation.title : typed,
      situationId: widget.situation.id,
    );
    _question.clear();
    FocusScope.of(context).unfocus();
    setState(() => _asked = r);
    widget.bus.publish(r);
  }

  /// La respuesta a lo último que se pidió desde aquí.
  ResearchResult? _result() {
    final id = _asked?.id;
    if (id == null) return null;
    ResearchResult? best;
    for (final r in widget.board.recent<ResearchResult>()) {
      if (r.id == id && (best == null || !r.at.isBefore(best.at))) best = r;
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final phase = widget.board.latest<BrainState>()?.phase ?? BrainPhase.off;
    if (!BrainText.on(phase)) {
      return SheetCard('Investigar más', [
        Text(
          phase == BrainPhase.unsupported
              ? 'Este móvil no puede buscar por su cuenta. Las pruebas de arriba siguen siendo las de siempre.'
              : 'Para buscar más por su cuenta, Centinela necesita la inteligencia. Actívala desde Hoy.',
          style: Txt.body.copyWith(fontSize: 15),
        ),
      ]);
    }
    final r = _result();
    final asked = _asked;
    final late = asked != null && (r == null || r.working) && widget.now().difference(asked.at) > patience;
    final busy = asked != null && !late && (r == null || r.working);
    return SheetCard('Investigar más', [
      Text(
        'Busca en Internet, compara y te dice de dónde sale cada cosa. Lo que escribas sale a Internet: no pongas datos tuyos.',
        style: Txt.body.copyWith(fontSize: 15),
      ),
      const SizedBox(height: 10),
      TextField(
        key: const Key('investigar-pregunta'),
        controller: _question,
        style: Txt.body,
        textInputAction: TextInputAction.search,
        onSubmitted: busy ? null : (_) => _send(),
        decoration: InputDecoration(
          hintText: 'Tu pregunta (opcional)',
          filled: true,
          fillColor: Ui.track,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(Ui.rInner), borderSide: BorderSide.none),
        ),
      ),
      const SizedBox(height: 10),
      FilledButton.icon(
        key: const Key('investigar'),
        style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
        onPressed: busy ? null : _send,
        icon: const Icon(Icons.travel_explore_rounded),
        label: Text(busy ? 'Buscando…' : 'Investigar más'),
      ),
      if (busy && r == null) ...[const SizedBox(height: 12), const LinearProgressIndicator(minHeight: 4)],
      if (late) ...[const SizedBox(height: 12), Text('No ha contestado a tiempo. Prueba otra vez.', style: Txt.body)],
      if (r != null) ..._answer(r),
    ]);
  }

  List<Widget> _answer(ResearchResult r) {
    final evidence = {
      for (final e in widget.situation.evidence) e.id: e,
      for (final e in r.evidence) e.id: e,
    };
    return [
      const SizedBox(height: 16),
      Text(r.question, style: Txt.label.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
      if (r.queries.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text('Ha buscado: ${r.queries.map((q) => '«$q»').join(', ')}.', style: Txt.bodySoft),
      ],
      if (r.working) ...[const SizedBox(height: 10), const LinearProgressIndicator(minHeight: 4)],
      if (r.failed case final f?) ...[
        const SizedBox(height: 8),
        PointRow(f, icon: Icons.error_outline_rounded, iconSize: 16, color: Tone.amber.fg),
      ],
      if (r.answer.isNotEmpty) ...[
        const SizedBox(height: 10),
        TrText(r.answer, style: Txt.body.copyWith(fontSize: 15, height: 1.45)),
      ],
      if (r.findings.isNotEmpty) ...[
        const SizedBox(height: 12),
        for (final f in r.findings) FindingTile(finding: f, evidence: evidence),
      ],
      if (r.evidence.isNotEmpty) ...[
        const SizedBox(height: 4),
        Text('Fuentes', style: Txt.label.copyWith(fontSize: 14, fontWeight: FontWeight.w600)),
        for (final e in r.evidence.take(8)) ...[
          const SizedBox(height: 8),
          TrText(e.title, style: Txt.body),
          SourceLinks([e]),
        ],
      ] else if (!r.working && r.failed == null) ...[
        const SizedBox(height: 8),
        Text('No ha encontrado fuentes nuevas.', style: Txt.bodySoft),
      ],
    ];
  }
}
