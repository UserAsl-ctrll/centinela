import 'package:material_ui/material_ui.dart';

import '../../core/event_bus.dart';
import '../../core/rule_quality.dart';
import '../../core/watch.dart';
import '../../core/watch_ai.dart';
import '../../core/watch_cases.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import '../translate/translations.dart';
import 'watch_ai_center.dart';
import 'world_home.dart' show openSource;

Tone bandTone(IcdBand b) => switch (b) {
  IcdBand.almostCertain || IcdBand.veryLikely => Tone.red,
  IcdBand.likely => Tone.amber,
  IcdBand.evenChance => Tone.violet,
  IcdBand.unlikely => Tone.blue,
  IcdBand.veryUnlikely || IcdBand.almostNoChance => Tone.neutral,
};

Tone statusTone(ClaimStatus s) => switch (s) {
  ClaimStatus.official => Tone.green,
  ClaimStatus.corroborated => Tone.blue,
  ClaimStatus.unverified => Tone.neutral,
  ClaimStatus.denied || ClaimStatus.retracted => Tone.red,
};

Widget _section(String t) => Padding(padding: const EdgeInsets.only(top: 22, bottom: 8), child: Text(t, style: Txt.caption));

Widget _bullet(String t, {double size = 13}) => Padding(
  padding: const EdgeInsets.only(bottom: 5),
  child: Text('• $t', style: Txt.body.copyWith(fontSize: size)),
);

/// Tarjeta de Mundo: los casos abiertos y su hipótesis más probable.
class CasesCard extends StatelessWidget {
  const CasesCard({super.key, required this.board, required this.now, this.bus});
  final CasesBoard board;
  final DateTime now;
  final EventBus? bus;

  @override
  Widget build(BuildContext context) {
    final top = board.cases.take(3).toList();
    return SurfaceCard(
      onTap: top.isEmpty ? null : () => CaseScreen.open(context, top.first, now, ai: board.ai, bus: bus),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: const TagPill(icon: Icons.balance_outlined, label: 'Casos abiertos', tone: Tone.violet),
            trailing: '${board.cases.length}',
          ),
          const SizedBox(height: 8),
          Text('Quién afirma qué y por qué creemos cada cosa', style: Txt.label.copyWith(fontSize: 15)),
          const SizedBox(height: 10),
          if (top.isEmpty) Text('Ningún caso con atribución en disputa ahora mismo.', style: Txt.bodySoft),
          for (final v in top) _CaseRow(view: v, now: now, ai: board.ai, bus: bus),
          CenterAiLine(ai: board.ai, onTap: bus == null ? null : () => AiCenterScreen.open(context, board.ai, bus!, now)),
          const SizedBox(height: 4),
          Text(
            'Las probabilidades salen de las pruebas (código), no de la IA. Quién gana sirve para plantear hipótesis, no para confirmarlas.',
            style: Txt.bodySoft.copyWith(fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _CaseRow extends StatelessWidget {
  const _CaseRow({required this.view, required this.now, required this.ai, this.bus});
  final CaseView view;
  final DateTime now;
  final CenterAi ai;
  final EventBus? bus;

  @override
  Widget build(BuildContext context) {
    final l = view.leader;
    final a = l == null ? null : view.assessmentOf(l.id);
    return InkWell(
      onTap: () => CaseScreen.open(context, view, now, ai: ai, bus: bus),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TrText(view.data.title, style: Txt.body.copyWith(fontSize: 13, fontWeight: FontWeight.w600)),
            if (l != null && a != null)
              Text(
                '${l.label}: ${a.band.label.toLowerCase()} (${a.band.range}) · ${a.confidence.label.toLowerCase()}',
                style: Txt.bodySoft.copyWith(fontSize: 12, color: bandTone(a.band).fg),
              ),
          ],
        ),
      ),
    );
  }
}

/// Un caso: hipótesis con su probabilidad, por qué, abogado del diablo, lo
/// que falta, la matriz ACH y quién afirma qué.
class CaseScreen extends StatelessWidget {
  const CaseScreen({super.key, required this.view, required this.now, this.ai = const CenterAi(), this.bus});
  final CaseView view;
  final DateTime now;

  /// La IA en el centro: sus propuestas para este caso.
  final CenterAi ai;

  /// Para tus revisiones (correcto, corregir, descartar).
  final EventBus? bus;

  static Future<void> open(BuildContext context, CaseView view, DateTime now, {CenterAi ai = const CenterAi(), EventBus? bus}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CaseScreen(view: view, now: now, ai: ai, bus: bus)));

  @override
  Widget build(BuildContext context) {
    final c = view.data;
    final sorted = [...c.hypotheses]
      ..sort((a, b) => (view.assessmentOf(b.id)?.probability ?? 0).compareTo(view.assessmentOf(a.id)?.probability ?? 0));
    final claims = [...c.claims]..sort((a, b) => b.at.compareTo(a.at));
    final proposals = ai.of(c.id);
    return Scaffold(
      backgroundColor: Ui.bg,
      appBar: AppBar(title: const Text('Caso abierto'), backgroundColor: Ui.bg),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          TrText(c.title, style: Txt.headline.copyWith(fontSize: 22), hintSize: 11),
          if (view.auto) ...[
            const SizedBox(height: 4),
            Text('Detectado por el vigía: revisa las afirmaciones.', style: Txt.caption.copyWith(fontSize: 11)),
          ],
          if (c.summary.isNotEmpty) ...[const SizedBox(height: 8), Text(c.summary, style: Txt.prose)],
          _section('Hipótesis (lenguaje de probabilidad ICD 203)'),
          for (final h in sorted) _HypothesisTile(h: h, a: view.assessmentOf(h.id), leader: h.id == view.leaderId),
          if (view.devil.isNotEmpty) ...[
            _section('Abogado del diablo'),
            Text(view.devil, style: Txt.body.copyWith(fontSize: 13)),
          ],
          if (view.missing.isNotEmpty) ...[
            _section('Lo que falta'),
            Text(view.missing, style: Txt.body.copyWith(fontSize: 13, color: Tone.amber.fg)),
          ],
          if (c.interests.isNotEmpty) ...[
            _section('Intereses: quién gana (genera hipótesis, no las confirma)'),
            for (final i in c.interests) _bullet(i),
          ],
          _section('Matriz ACH'),
          Text(
            'C: la apoya · I: la contradice · N: no dice nada. Gana la hipótesis con menos inconsistencias, no la de más apoyos.',
            style: Txt.bodySoft.copyWith(fontSize: 11),
          ),
          const SizedBox(height: 8),
          _AchTable(view: view),
          _section('QUIÉN AFIRMA QUÉ (${claims.length})'),
          for (final cl in claims) _ClaimTile(claim: cl, hypotheses: c.hypotheses),
          if (proposals.isNotEmpty) ...[
            _section('LO QUE LEYÓ LA IA LOCAL (${proposals.length})'),
            Text(
              'Propuestas de la IA para titulares que las reglas no resolvían. Cuentan si las confirmas o corriges, o '
              'solas si el modelo aprobó la prueba y su validación es buena. ${ai.mode.label}.',
              style: Txt.bodySoft.copyWith(fontSize: 11),
            ),
            const SizedBox(height: 8),
            for (final p in proposals) ProposalTile(key: ValueKey(p.id), proposal: p, now: now, bus: bus),
          ],
          _section('Cómo se calcula'),
          Text(
            'Cada afirmación pesa según su tipo de prueba (judicial > técnica > patrón > móvil > ninguna), la fiabilidad '
            'de la fuente (A–F), la credibilidad de la información (1–6, sube si otras fuentes independientes la '
            'corroboran con pruebas) y su estado. Tres medios que citan el mismo artículo cuentan como uno. La negación de la parte '
            'señalada pesa un cuarto. Sin pruebas técnicas, judiciales o de patrón, ninguna hipótesis pasa de «tan '
            'probable como no».',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _HypothesisTile extends StatelessWidget {
  const _HypothesisTile({required this.h, required this.a, required this.leader});
  final Hypothesis h;
  final Assessment? a;
  final bool leader;

  @override
  Widget build(BuildContext context) {
    final x = a;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SurfaceCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(h.label, style: Txt.label.copyWith(fontSize: 14))),
                if (x != null) TagPill(icon: Icons.percent_rounded, label: x.band.label, tone: bandTone(x.band)),
              ],
            ),
            if (x != null) ...[
              const SizedBox(height: 6),
              Text(
                '${x.band.range} · ${x.confidence.label}${leader ? ' · la más probable' : ''}',
                style: Txt.bodySoft.copyWith(fontSize: 12),
              ),
              Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: 6),
                  title: Text('¿Por qué creemos esto?', style: Txt.label.copyWith(fontSize: 12, color: Tone.blue.fg)),
                  children: [
                    Text(x.rationale, style: Txt.body.copyWith(fontSize: 12)),
                    if (x.missing.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(x.missing, style: Txt.bodySoft.copyWith(fontSize: 12)),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AchTable extends StatelessWidget {
  const _AchTable({required this.view});
  final CaseView view;

  @override
  Widget build(BuildContext context) {
    final hs = view.ach.hypotheses;
    Widget cell(String t, {Color? color, bool bold = false, double w = 44}) => SizedBox(
      width: w,
      child: Text(
        t,
        textAlign: TextAlign.center,
        style: Txt.body.copyWith(fontSize: 12, color: color, fontWeight: bold ? FontWeight.w700 : null),
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(width: 200, child: Text('Afirmación', style: Txt.caption.copyWith(fontSize: 10))),
              for (final (i, _) in hs.indexed) cell('H${i + 1}', bold: true),
            ],
          ),
          for (final r in view.ach.rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  SizedBox(
                    width: 200,
                    child: Text(
                      '${r.claim.claimant} (${r.claim.code})',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Txt.bodySoft.copyWith(fontSize: 11),
                    ),
                  ),
                  for (final h in hs)
                    cell(
                      r.cells[h.id]!.mark,
                      color: switch (r.cells[h.id]!) {
                        AchCell.consistent => Tone.green.fg,
                        AchCell.inconsistent => Tone.red.fg,
                        AchCell.neutral => Ui.inkFaint,
                      },
                    ),
                ],
              ),
            ),
          const Divider(),
          Row(
            children: [
              SizedBox(width: 200, child: Text('Inconsistencias', style: Txt.label.copyWith(fontSize: 11))),
              for (final h in hs) cell((view.ach.inconsistency[h.id] ?? 0).toStringAsFixed(2), bold: true),
            ],
          ),
          const SizedBox(height: 6),
          for (final (i, h) in hs.indexed)
            Text('H${i + 1}: ${h.label}', style: Txt.bodySoft.copyWith(fontSize: 11)),
        ],
      ),
    );
  }
}

class _ClaimTile extends StatelessWidget {
  const _ClaimTile({required this.claim, required this.hypotheses});
  final IntelClaim claim;
  final List<Hypothesis> hypotheses;

  @override
  Widget build(BuildContext context) {
    final c = claim;
    String names(Set<String> ids) => hypotheses.where((h) => ids.contains(h.id)).map((h) => '«${h.label}»').join(', ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: c.url == null ? null : () => openSource(c.url!),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${c.claimant} · ${c.claimantBloc.label}',
                    style: Txt.label.copyWith(fontSize: 12),
                  ),
                ),
                TagPill(icon: Icons.verified_outlined, label: '${c.code} · ${c.status.label}', tone: statusTone(c.status)),
              ],
            ),
            const SizedBox(height: 4),
            TrText(c.text, style: Txt.body.copyWith(fontSize: 13)),
            const SizedBox(height: 4),
            Text(
              [
                '${c.at.day}/${c.at.month}/${c.at.year}',
                c.evidence.label,
                if (c.supports.isNotEmpty) 'apoya ${names(c.supports)}',
                if (c.contradicts.isNotEmpty) 'contradice ${names(c.contradicts)}',
                if (c.byAi) 'propuesto por la IA local',
              ].join(' · '),
              style: Txt.bodySoft.copyWith(fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────── Fichas de actor ──

class ActorBookScreen extends StatelessWidget {
  const ActorBookScreen({super.key, required this.book});
  final ActorBook book;

  static Future<void> open(BuildContext context, ActorBook book) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ActorBookScreen(book: book)));

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: const Text('Actores: qué quieren y qué temen'), backgroundColor: Ui.bg),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
      children: [
        Text(
          'En política no hay amistades sino intereses. Cada ficha: qué quiere, qué teme, qué le obliga en casa, qué '
          'puede hacer, de qué depende, qué emoción o estatus está en juego y qué cambiaría su cálculo. '
          'Versión ${book.version}, revisada a mano.',
          style: Txt.bodySoft.copyWith(fontSize: 12),
        ),
        const SizedBox(height: 12),
        for (final a in book.cards)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SurfaceCard(
              padding: const EdgeInsets.all(14),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ActorCardScreen(card: a))),
              child: Row(
                children: [
                  Expanded(child: Text(a.name, style: Txt.label.copyWith(fontSize: 15))),
                  Text(a.bloc.label, style: Txt.caption.copyWith(fontSize: 11)),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

class ActorCardScreen extends StatelessWidget {
  const ActorCardScreen({super.key, required this.card});
  final ActorCard card;

  @override
  Widget build(BuildContext context) {
    final a = card;
    List<Widget> block(String title, List<String> items) => items.isEmpty ? const [] : [_section(title), for (final i in items) _bullet(i)];
    return Scaffold(
      backgroundColor: Ui.bg,
      appBar: AppBar(title: Text(a.name), backgroundColor: Ui.bg),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          Text('${a.name} · ${a.bloc.label}', style: Txt.headline.copyWith(fontSize: 22)),
          ...block('Qué quiere', a.wants),
          ...block('Qué teme', a.fears),
          ...block('Qué le obliga en casa', a.domestic),
          ...block('Qué puede hacer', a.capabilities),
          ...block('De qué depende', a.dependencies),
          ...block('Emoción y estatus en juego', a.emotion),
          ...block('Qué cambiaría su cálculo', a.changers),
          if (a.sources.isNotEmpty) ...[
            _section('Fuentes'),
            for (final s in a.sources)
              InkWell(
                onTap: () => openSource(s.url),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(s.title, style: Txt.body.copyWith(fontSize: 12, decoration: TextDecoration.underline)),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────── Calidad ──

class QualityScreen extends StatelessWidget {
  const QualityScreen({super.key, required this.board});
  final QualityBoard board;

  static Future<void> open(BuildContext context, QualityBoard board) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => QualityScreen(board: board)));

  String _n(double? v, {int d = 2}) => v == null ? '—' : v.toStringAsFixed(d);

  @override
  Widget build(BuildContext context) {
    final b = board;
    final skill = b.brierSkill;
    return Scaffold(
      backgroundColor: Ui.bg,
      appBar: AppBar(title: const Text('Calidad del centro'), backgroundColor: Ui.bg),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          Text('¿Acertamos?', style: Txt.headline.copyWith(fontSize: 22)),
          const SizedBox(height: 6),
          Text(
            'Cada pronóstico se guarda con su probabilidad, su criterio y su fecha de resolución, y se puntúa. '
            'Se compara con la tasa base («lo que suele pasar»): si no la mejora, el centro no aporta.',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
          _section('Puntuaciones'),
          Text('Pronósticos abiertos: ${b.open} · resueltos: ${b.resolvedCount}', style: Txt.body),
          Text('Brier (0 es perfecto): ${_n(b.brier)}', style: Txt.body),
          Text(
            'Mejora sobre la tasa base: ${skill == null ? '—' : '${(skill * 100).round()} %'}'
            '${skill == null ? ' (aún sin resolver suficientes)' : skill > 0 ? ' (aporta)' : ' (no mejora a la tasa base)'}',
            style: Txt.body.copyWith(color: skill == null ? null : (skill > 0 ? Tone.green.fg : Tone.red.fg)),
          ),
          Text('Puntuación logarítmica: ${_n(b.logScore)}', style: Txt.body),
          _section('CALIBRACIÓN (TRAMOS CON AL MENOS ${Scoring.minN} CASOS)'),
          for (final c in b.calibration.where((c) => c.n > 0))
            Text(
              '${(c.low * 100).round()}–${(c.high * 100).round()} %: dijimos ${(c.meanP * 100).round()} %, pasó '
              '${(c.frequency * 100).round()} % (${c.n})${c.enough ? '' : ' · pocos casos'}',
              style: Txt.body.copyWith(fontSize: 13, color: c.enough ? null : Ui.inkFaint),
            ),
          if (b.calibration.every((c) => c.n == 0)) Text('Aún no hay pronósticos resueltos.', style: Txt.bodySoft),
          _section('Post-mortems: lo que peor salió'),
          if (b.worst.isEmpty) Text('Nada resuelto todavía.', style: Txt.bodySoft),
          for (final f in b.worst)
            _bullet('${f.question} Dijimos ${(f.p * 100).round()} %; resultado: ${f.outcome! ? 'sí' : 'no'}.'),
          _section('Tus valoraciones de las alertas (30 días)'),
          Text(
            'Útiles: ${b.useful} · ruido: ${b.noise} · tarde: ${b.late}'
            '${b.noiseShare == null ? '' : ' · ruido ${(b.noiseShare! * 100).round()} % (objetivo: menos del 30 %)'}',
            style: Txt.body,
          ),
          if (b.noisyAlerts.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Marcadas como ruido: ${b.noisyAlerts.join(', ')}', style: Txt.bodySoft.copyWith(fontSize: 12)),
          ],
          const SizedBox(height: 6),
          Text(
            'Si ${RuleVotes.minVotes} votos o más de los últimos 90 días sobre un tipo de aviso son en su mayoría «ruido», baja un nivel y deja de sonar. '
            'Lo oficial y lo urgente no cambian. '
            '${b.lowered.isEmpty ? 'Ahora no hay ninguno bajado.' : 'Bajados ahora: ${b.lowered.join(', ')}.'}',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// «¿Te sirvió?» bajo una alerta: alimenta los post-mortems.
class AlertFeedbackButtons extends StatelessWidget {
  const AlertFeedbackButtons({super.key, required this.alertKey, required this.bus, required this.now});
  final String alertKey;
  final EventBus bus;
  final DateTime Function() now;

  void _send(BuildContext context, AlertFeedback f) {
    bus.publish(IntelAlertFeedback(source: 'ui', at: now(), key: alertKey, feedback: f));
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Gracias: queda apuntado en la nota de los avisos')));
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    children: [
      ActionChip(label: const Text('Útil'), onPressed: () => _send(context, AlertFeedback.useful)),
      ActionChip(label: const Text('Ruido'), onPressed: () => _send(context, AlertFeedback.noise)),
      ActionChip(label: const Text('Llegó tarde'), onPressed: () => _send(context, AlertFeedback.late)),
    ],
  );
}
