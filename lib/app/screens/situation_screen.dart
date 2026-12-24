import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../../core/situation.dart';
import '../../core/today.dart';
import '../../core/watch.dart';
import '../advice_done.dart';
import '../corrections.dart';
import '../translate/translations.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'analysis_cards.dart';
import 'cbrn_screen.dart';
import 'emergency_card.dart';
import 'family_message_sheet.dart';
import 'situation_widgets.dart';

/// Una situación entera, en el orden en que se necesita: qué haces tú (si hay
/// algo), el análisis (qué pasa, en qué coinciden, cada versión) o, si aún no
/// hay, qué pasa; después cómo de probable, cómo de seguros, qué más puede ser, qué
/// no vemos, qué lo cambiaría, y al final las pruebas.
class SituationScreen extends StatefulWidget {
  const SituationScreen({
    super.key,
    required this.id,
    required this.board,
    required this.bus,
    this.now = DateTime.now,
    this.share = FamilyMessageSheet.systemShare,
    this.dial = EmergencyCard.dial,
  });
  final String id;
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;
  final ShareText share;

  /// Abre el marcador con el número puesto; no llama.
  final void Function(String number) dial;

  static Future<void> open(
    BuildContext context,
    String id, {
    required Blackboard board,
    required EventBus bus,
    DateTime Function() now = DateTime.now,
    ShareText share = FamilyMessageSheet.systemShare,
    void Function(String number) dial = EmergencyCard.dial,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SituationScreen(id: id, board: board, bus: bus, now: now, share: share, dial: dial),
    ),
  );

  @override
  State<SituationScreen> createState() => _SituationScreenState();
}

class _SituationScreenState extends State<SituationScreen> {
  static const _evidenceShown = 8;

  Situation? _last;
  bool _allEvidence = false;
  AlertFeedback? _voted;
  List<Correction> _corrections = const [];

  @override
  void initState() {
    super.initState();
    AdviceDone.load(widget.now()).ignore();
    CorrectionStore.load().then((c) {
      if (mounted) setState(() => _corrections = c);
    }).ignore();
  }

  void _vote(AlertFeedback f) {
    widget.bus.publish(IntelAlertFeedback(source: 'ui', at: widget.now(), key: 'situation:${widget.id}', feedback: f));
    setState(() => _voted = f);
  }

  Future<void> _correct(Situation s) async {
    final text = await showDialog<String>(context: context, builder: (_) => const _CorrectionDialog());
    if (text == null || text.trim().isEmpty) return;
    final all = await CorrectionStore.add(
      Correction(situationId: s.id, title: s.title, text: text.trim(), at: widget.now().toUtc()),
    );
    if (mounted) setState(() => _corrections = all);
  }

  void _tell(Situation s) =>
      FamilyMessageSheet.show(context, board: widget.board, bus: widget.bus, now: widget.now, situation: s, share: widget.share);

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: const Text('Situación'), backgroundColor: Ui.bg),
    body: ListenableBuilder(
      listenable: widget.board,
      builder: (context, _) {
        final b = widget.board.latest<SituationBoard>();
        final found = b?.of(widget.id);
        final s = _last = found ?? _last;
        if (s == null) {
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Esta situación ya no está en la lista. Si tenías un aviso suyo, mira en Hoy si se corrigió o se acabó.', style: Txt.body),
          );
        }
        return _page(context, s, b, gone: found == null);
      },
    ),
  );

  Widget _page(BuildContext context, Situation s, SituationBoard? b, {required bool gone}) {
    final now = widget.now();
    final coverage =
        widget.board.latest<CoverageBoard>()?.of(s.domain) ?? b?.coverage.where((c) => c.domain == s.domain).firstOrNull;
    final urgent = s.tier.index >= ActionTier.act.index;
    final weak = b?.weak.any((w) => w.id == s.id) ?? false;
    final hasTodo = s.actions.isNotEmpty || s.tier.index >= ActionTier.prepare.index;
    final pro = [for (final e in s.evidence) if (!e.against) e];
    final con = [for (final e in s.evidence) if (e.against) e];
    final todo = _todo(s, urgent: urgent);
    final analysis = analysisOf(widget.board, s.id);
    final blindLine = switch (coverage?.blindSince) {
      null => null,
      final at => 'La capa «${s.domain.label}» va a ciegas desde ${SituationText.clock(at, now)}. Que no salga nada nuevo no significa calma.',
    };
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (weak)
                    const IconPill(icon: Icons.blur_on_rounded, text: 'Señal débil', tone: Tone.neutral)
                  else
                    TierPill(s.tier),
                  for (final d in {s.domain, ...s.also}) Fact(icon: domainLook(d), text: d.label),
                ],
              ),
              const SizedBox(height: 12),
              TrText(s.title, style: Txt.headline.copyWith(fontSize: 27)),
              const SizedBox(height: 8),
              Text(
                weak
                    ? 'Rara y sin confirmar. No avisa ni pide nada: la enseñamos por si va a más.'
                    : s.closed || gone
                    ? 'Cerrada. Ya no pide nada.'
                    : s.tier.meaning,
                style: Txt.body.copyWith(fontSize: 15),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  Fact(icon: trendIcon(s.trend), text: SituationText.trend(s.trend)),
                  Fact(icon: Icons.schedule_rounded, text: 'Último cambio, ${SituationText.ago(s.updatedAt, now)}'),
                  if (s.validUntil case final v?) Fact(icon: Icons.event_outlined, text: 'Vale hasta ${SituationText.clock(v, now)}'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        if (hasTodo && !weak && !s.closed && !gone) ...[todo, const SizedBox(height: Ui.gap)],
        if (analysis != null)
          AnalysisSection(analysis: analysis, situation: s, now: widget.now, unseen: [?blindLine, ...s.unseen])
        else ...[
          SheetCard('Qué pasa', [
            TrText(s.summary.isEmpty ? s.title : s.summary, style: Txt.body.copyWith(fontSize: 15)),
            const SizedBox(height: 12),
            Text('Cómo te toca', style: Txt.label),
            const SizedBox(height: 6),
            if (s.impact.isEmpty) Text(SituationText.touch(s), style: Txt.body.copyWith(fontSize: 15)),
            for (final i in s.impact) PointRow(i),
          ]),
          if (!hasTodo && !weak) ...[
            const SizedBox(height: Ui.gap),
            SheetCard('Qué haces tú', [Text('Nada. Lo seguimos y, si llega a pedirte algo, te avisamos.', style: Txt.body.copyWith(fontSize: 15))]),
          ],
        ],
        const SizedBox(height: Ui.gap),
        ResearchCard(board: widget.board, bus: widget.bus, now: widget.now, situation: s),
        if (s.domain == SituationDomain.cbrn || s.also.contains(SituationDomain.cbrn)) ...[
          const SizedBox(height: Ui.gap),
          CbrnEntry(board: widget.board),
        ],
        const SizedBox(height: Ui.gap),
        LikelihoodCard(outlook: s.outlook, why: s.noOutlook),
        const SizedBox(height: Ui.gap),
        SheetCard('Cómo de seguros estamos', [
          Text('Confianza ${s.confidence.label.toLowerCase()}', style: Txt.title.copyWith(fontSize: 18)),
          const SizedBox(height: 8),
          for (final w in SituationText.confidenceWhy(s, coverage: coverage)) PointRow(w),
        ]),
        if (s.hypotheses.isNotEmpty) ...[
          const SizedBox(height: Ui.gap),
          SheetCard('Qué puede ser', [
            for (final h in _ordered(s.hypotheses)) _Hypothesis(h),
            Text('Los orígenes que apoyan cada explicación no son una probabilidad.', style: Txt.bodySoft),
          ]),
        ],
        // Con análisis, lo que no se sabe ya va allí, junto.
        if (analysis == null) ...[
          const SizedBox(height: Ui.gap),
          SheetCard('Qué no vemos', [
            if (blindLine != null)
              PointRow(
                blindLine,
                icon: Icons.visibility_off_outlined,
                iconSize: 16,
                color: Tone.amber.fg,
              ),
            for (final u in s.unseen) PointRow(u),
            if (s.unseen.isEmpty && !(coverage?.blind ?? false))
              Text('No tenemos apuntado nada concreto, pero siempre hay cosas que las fuentes públicas no enseñan.', style: Txt.body),
          ]),
        ],
        if (s.raises.isNotEmpty || s.lowers.isNotEmpty) ...[
          const SizedBox(height: Ui.gap),
          SheetCard('Qué nos haría cambiar de idea', [
            for (final r in s.raises) PointRow('Subiría si: $r', icon: Icons.north_east_rounded, iconSize: 16),
            for (final l in s.lowers) PointRow('Bajaría si: $l', icon: Icons.south_east_rounded, iconSize: 16),
          ]),
        ],
        BlockTitle('Pruebas a favor (${pro.length})'),
        if (pro.isEmpty) const BlockNote('Ninguna todavía.'),
        for (final e in _allEvidence ? pro : pro.take(_evidenceShown)) ...[EvidenceCard(evidence: e, now: now), const SizedBox(height: 8)],
        if (!_allEvidence && pro.length > _evidenceShown)
          TextButton(onPressed: () => setState(() => _allEvidence = true), child: Text('Ver las ${pro.length}')),
        BlockTitle('Pruebas en contra (${con.length})'),
        if (con.isEmpty) const BlockNote('No hemos encontrado ninguna. Eso no la confirma.'),
        for (final e in con) ...[EvidenceCard(evidence: e, now: now), const SizedBox(height: 8)],
        const SizedBox(height: 14),
        const SizedBox(height: Ui.gap),
        _history(s, now),
        const SizedBox(height: Ui.gap),
        _feedback(s),
        if (!hasTodo) ...[
          const SizedBox(height: Ui.gap),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: () => _tell(s),
            icon: const Icon(Icons.family_restroom_rounded),
            label: const Text('Avisar a mi familia'),
          ),
        ],
      ],
    );
  }

  static List<SituationHypothesis> _ordered(List<SituationHypothesis> h) =>
      [...h]..sort((a, b) => a.leading != b.leading ? (a.leading ? -1 : 1) : b.support - a.support);

  Widget _todo(Situation s, {required bool urgent}) {
    final number = widget.board.latest<EmergencyInfo>()?.contact.number ?? '112';
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(header: true, child: Text(urgent ? 'Haz esto ahora' : 'Qué haces tú', style: Txt.title)),
          const SizedBox(height: 12),
          if (s.actions.isEmpty)
            Text(
              s.tier == ActionTier.official
                  ? 'Sigue las instrucciones de las autoridades: BE-Alert, radio y televisión públicas.'
                  : 'No tenemos una instrucción concreta. No te expongas y sigue a las autoridades.',
              style: Txt.body.copyWith(fontSize: 16),
            ),
          for (final (i, a) in s.actions.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Numeradas: se hacen en este orden.
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: tierTone(s.tier).bg, shape: BoxShape.circle),
                    child: Text('${i + 1}', textScaler: TextScaler.noScaling, style: Txt.label.copyWith(fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(a, style: Txt.body.copyWith(fontSize: 16))),
                ],
              ),
            ),
          const SizedBox(height: 6),
          if (urgent) ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Tone.red.fg,
                foregroundColor: Ui.onAccent,
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed: () => widget.dial(number),
              icon: const Icon(Icons.call_rounded),
              label: Text('Abrir el teléfono con el $number'),
            ),
            const SizedBox(height: 6),
            Text('Solo si hay peligro para la vida. No llama hasta que tú pulses.', style: Txt.bodySoft),
            const SizedBox(height: 10),
          ],
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: () => _tell(s),
            icon: const Icon(Icons.family_restroom_rounded),
            label: const Text('Avisar a mi familia'),
          ),
        ],
      ),
    );
  }

  Widget _history(Situation s, DateTime now) {
    final sent = [
      for (final d in widget.board.recent<AlertDelivery>())
        if (d.situationId == s.id) d,
    ];
    return SheetCard('Historia', [
      Fact(icon: Icons.flag_outlined, text: 'Se abrió ${SituationText.ago(s.firstAt, now)}.'),
      for (final d in sent.reversed) ...[
        const SizedBox(height: 8),
        Fact(
          icon: switch (d.kind) {
            DeliveryKind.fresh => Icons.notifications_none_rounded,
            DeliveryKind.update => Icons.update_rounded,
            DeliveryKind.correction => Icons.edit_outlined,
            DeliveryKind.allClear => Icons.check_rounded,
          },
          text: '${switch (d.kind) {
            DeliveryKind.fresh => d.sound ? 'Te avisamos' : 'Apuntado sin sonar',
            DeliveryKind.update => 'Puesto al día',
            DeliveryKind.correction => 'Corregido',
            DeliveryKind.allClear => 'Se acabó',
          }} a ${SituationText.clock(d.at, now)}: ${d.title}',
        ),
      ],
      const SizedBox(height: 8),
      Fact(
        icon: Icons.schedule_rounded,
        text: 'Último cambio ${SituationText.ago(s.updatedAt, now)}${s.version > 1 ? ', versión ${s.version}' : ''}.',
      ),
    ]);
  }

  Widget _feedback(Situation s) {
    final mine = [for (final c in _corrections) if (c.situationId == s.id) c];
    return SheetCard('¿Te sirve?', [
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          ChoiceChip(
            label: const Text('Útil'),
            selected: _voted == AlertFeedback.useful,
            onSelected: (_) => _vote(AlertFeedback.useful),
          ),
          ChoiceChip(
            label: const Text('Es ruido'),
            selected: _voted == AlertFeedback.noise,
            onSelected: (_) => _vote(AlertFeedback.noise),
          ),
          ActionChip(label: const Text('Hay un error'), onPressed: () => _correct(s)),
        ],
      ),
      const SizedBox(height: 6),
      Text(
        _voted == null
            ? 'Queda apuntado en «¿Acierta Centinela?». No cambia la probabilidad; con cinco votos y mayoría de ruido, este tipo de aviso deja de sonar.'
            : 'Apuntado en «¿Acierta Centinela?».',
        style: Txt.bodySoft,
      ),
      for (final c in mine) ...[
        const SizedBox(height: 10),
        Text('Tu corrección, ${SituationText.ago(c.at, widget.now())}', style: Txt.label),
        Text(c.text, style: Txt.body),
      ],
    ]);
  }
}

class _Hypothesis extends StatelessWidget {
  const _Hypothesis(this.h);
  final SituationHypothesis h;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(h.label, style: Txt.body.copyWith(fontSize: 15, fontWeight: h.leading ? FontWeight.w600 : FontWeight.w400)),
        const SizedBox(height: 2),
        Text(
          '${h.leading ? 'La más apoyada. ' : ''}'
          '${h.support == 0
              ? 'Ningún origen la apoya.'
              : h.support == 1
              ? '1 origen la apoya.'
              : '${h.support} orígenes la apoyan.'}',
          style: Txt.bodySoft,
        ),
      ],
    ),
  );
}

class _CorrectionDialog extends StatefulWidget {
  const _CorrectionDialog();

  @override
  State<_CorrectionDialog> createState() => _CorrectionDialogState();
}

class _CorrectionDialogState extends State<_CorrectionDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('¿Qué está mal?'),
    content: TextField(
      controller: _text,
      autofocus: true,
      minLines: 2,
      maxLines: 5,
      decoration: const InputDecoration(hintText: 'Por ejemplo: eso era un simulacro'),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
      FilledButton(onPressed: () => Navigator.of(context).pop(_text.text), child: const Text('Guardar')),
    ],
  );
}
