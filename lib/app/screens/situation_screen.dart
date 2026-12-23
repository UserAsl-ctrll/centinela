import 'package:material_ui/material_ui.dart';

import '../../core/ai.dart';
import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../../core/sanctions.dart';
import '../../core/situation.dart';
import '../../core/today.dart';
import '../../core/watch.dart';
import '../corrections.dart';
import '../translate/translations.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'cbrn_screen.dart';
import 'emergency_card.dart';
import 'family_message_sheet.dart';
import 'investigate_card.dart';
import 'situation_widgets.dart';
import 'world_home.dart' show openSource;

/// Una situación entera, en el orden en que se necesita: qué haces tú (si hay
/// algo), qué pasa, cómo de probable, cómo de seguros, qué más puede ser, qué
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
        _card('Qué pasa', [
          TrText(s.summary.isEmpty ? s.title : s.summary, style: Txt.body.copyWith(fontSize: 15)),
          const SizedBox(height: 12),
          Text('Cómo te toca', style: Txt.label),
          const SizedBox(height: 6),
          if (s.impact.isEmpty) Text(SituationText.touch(s), style: Txt.body.copyWith(fontSize: 15)),
          for (final i in s.impact) PointRow(i),
        ]),
        if (!hasTodo && !weak) ...[
          const SizedBox(height: Ui.gap),
          _card('Qué haces tú', [Text('Nada. Lo seguimos y, si llega a pedirte algo, te avisamos.', style: Txt.body.copyWith(fontSize: 15))]),
        ],
        if (s.domain == SituationDomain.cbrn || s.also.contains(SituationDomain.cbrn)) ...[
          const SizedBox(height: Ui.gap),
          CbrnEntry(board: widget.board),
        ],
        const SizedBox(height: Ui.gap),
        _likelihood(s),
        const SizedBox(height: Ui.gap),
        _card('Cómo de seguros estamos', [
          Text('Confianza ${s.confidence.label.toLowerCase()}', style: Txt.title.copyWith(fontSize: 18)),
          const SizedBox(height: 8),
          for (final w in SituationText.confidenceWhy(s, coverage: coverage)) PointRow(w),
        ]),
        if (s.hypotheses.isNotEmpty) ...[
          const SizedBox(height: Ui.gap),
          _card('Qué puede ser', [
            for (final h in _ordered(s.hypotheses)) _Hypothesis(h),
            Text('Los orígenes que apoyan cada explicación no son una probabilidad.', style: Txt.bodySoft),
          ]),
        ],
        const SizedBox(height: Ui.gap),
        _card('Qué no vemos', [
          if (coverage?.blindSince case final at?)
            PointRow(
              'La capa «${s.domain.label}» va a ciegas desde ${SituationText.clock(at, now)}. Que no salga nada nuevo no significa calma.',
              icon: Icons.visibility_off_outlined,
              iconSize: 16,
              color: Tone.amber.fg,
            ),
          for (final u in s.unseen) PointRow(u),
          if (s.unseen.isEmpty && !(coverage?.blind ?? false))
            Text('No tenemos apuntado nada concreto, pero siempre hay cosas que las fuentes públicas no enseñan.', style: Txt.body),
        ]),
        if (s.raises.isNotEmpty || s.lowers.isNotEmpty) ...[
          const SizedBox(height: Ui.gap),
          _card('Qué nos haría cambiar de idea', [
            for (final r in s.raises) PointRow('Subiría si: $r', icon: Icons.north_east_rounded, iconSize: 16),
            for (final l in s.lowers) PointRow('Bajaría si: $l', icon: Icons.south_east_rounded, iconSize: 16),
          ]),
        ],
        BlockTitle('Pruebas a favor (${pro.length})'),
        if (pro.isEmpty) const BlockNote('Ninguna todavía.'),
        for (final e in _allEvidence ? pro : pro.take(_evidenceShown)) ...[_Evidence(evidence: e, now: now), const SizedBox(height: 8)],
        if (!_allEvidence && pro.length > _evidenceShown)
          TextButton(onPressed: () => setState(() => _allEvidence = true), child: Text('Ver las ${pro.length}')),
        BlockTitle('Pruebas en contra (${con.length})'),
        if (con.isEmpty) const BlockNote('No hemos encontrado ninguna. Eso no la confirma.'),
        for (final e in con) ...[_Evidence(evidence: e, now: now), const SizedBox(height: 8)],
        const SizedBox(height: 14),
        InvestigateCard(
          board: widget.board,
          bus: widget.bus,
          now: widget.now,
          storyId: s.id,
          evidence: _notes(s),
          about: 'esta situación',
        ),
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

  /// Las pruebas, como notas numeradas para la IA del móvil.
  static List<AiEvidence> _notes(Situation s) => [
    for (final (i, e) in s.evidence.take(14).indexed)
      AiEvidence(
        ref: 'N${i + 1}',
        text: '${e.outlet.isEmpty || e.outlet == e.origin ? e.origin : '${e.outlet} (origen: ${e.origin})'}, '
            '${e.kind.label.toLowerCase()}${e.against ? ', en contra' : ''}: ${e.title}',
        url: e.url,
      ),
  ];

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

  Widget _likelihood(Situation s) {
    final o = s.outlook;
    if (o == null) {
      return _card('Cómo de probable', [
        Text('No damos una cifra', style: Txt.title.copyWith(fontSize: 18)),
        const SizedBox(height: 8),
        Text(
          s.noOutlook ?? 'No hay historial de casos parecidos con el que calcularla de forma honesta.',
          style: Txt.body.copyWith(fontSize: 15),
        ),
      ]);
    }
    final often = SituationText.often(o.p);
    return _card('Cómo de probable', [
      TrText(o.question, style: Txt.body.copyWith(fontSize: 15)),
      const SizedBox(height: 10),
      Text('${often[0].toUpperCase()}${often.substring(1)}', style: Txt.title),
      const SizedBox(height: 4),
      Text(
        '${SituationText.percent(o.p)}, entre ${SituationText.percent(o.low)} y ${SituationText.percent(o.high)}, '
        '${SituationText.horizon(o.horizon)}.',
        style: Txt.body.copyWith(fontSize: 15),
      ),
      const SizedBox(height: 14),
      _RangeBar(outlook: o),
      const SizedBox(height: 12),
      PointRow(SituationText.versusNormal(o)),
      if (o.basis.isNotEmpty) PointRow(o.basis),
      PointRow(
        o.scored == 0
            ? 'Todavía no se ha comprobado ningún pronóstico de esta clase: tómalo con cautela.'
            : o.scored == 1
            ? 'Se ha comprobado 1 pronóstico de esta clase: aún es muy poco.'
            : 'Se han comprobado ${o.scored} pronósticos de esta clase${o.scored < 20 ? ': aún son pocos' : ''}.',
      ),
    ]);
  }

  Widget _history(Situation s, DateTime now) {
    final sent = [
      for (final d in widget.board.recent<AlertDelivery>())
        if (d.situationId == s.id) d,
    ];
    return _card('Historia', [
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
    return _card('¿Te sirve?', [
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

  static Widget _card(String title, List<Widget> children) => SizedBox(
    width: double.infinity,
    child: SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(header: true, child: Text(title, style: Txt.label.copyWith(fontSize: 14, color: Ui.inkSoft))),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    ),
  );
}

/// El intervalo entero, el punto central y la marca de lo normal, de 0 a 100 %.
class _RangeBar extends StatelessWidget {
  const _RangeBar({required this.outlook});
  final SituationOutlook outlook;

  @override
  Widget build(BuildContext context) => Semantics(
    label:
        'De 0 a 100 %: entre ${SituationText.percent(outlook.low)} y ${SituationText.percent(outlook.high)}. '
        'Lo normal, ${SituationText.percent(outlook.baseRate)}.',
    excludeSemantics: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 22,
          width: double.infinity,
          child: CustomPaint(
            painter: _RangePainter(outlook, track: Ui.track, range: Ui.inkSoft, point: Ui.ink, normal: Tone.blue.fg),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 14,
          runSpacing: 4,
          children: [
            const Fact(icon: Icons.circle, text: 'Ahora, con su margen'),
            Fact(icon: Icons.height_rounded, text: 'Lo normal: ${SituationText.percent(outlook.baseRate)}'),
          ],
        ),
      ],
    ),
  );
}

class _RangePainter extends CustomPainter {
  _RangePainter(this.o, {required this.track, required this.range, required this.point, required this.normal});
  final SituationOutlook o;
  final Color track, range, point, normal;

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 7.0;
    final y = size.height / 2;
    double x(double p) => pad + p.clamp(0.0, 1.0) * (size.width - 2 * pad);
    final line = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 8;
    canvas
      ..drawLine(Offset(x(0), y), Offset(x(1), y), line..color = track)
      ..drawLine(Offset(x(o.low), y), Offset(x(o.high), y), line..color = range.withValues(alpha: 0.45))
      ..drawLine(
        Offset(x(o.baseRate), 1),
        Offset(x(o.baseRate), size.height - 1),
        Paint()
          ..strokeWidth = 2.5
          ..color = normal,
      )
      ..drawCircle(Offset(x(o.p), y), 7, Paint()..color = point);
  }

  @override
  bool shouldRepaint(_RangePainter old) => old.o != o || old.track != track || old.point != point;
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

class _Evidence extends StatelessWidget {
  const _Evidence({required this.evidence, required this.now});
  final SituationEvidence evidence;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final e = evidence;
    // Los medios sancionados en la UE no se enlazan.
    final url = EuSanctions.isBlockedUrl(e.url) ? null : e.url;
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      onTap: url == null ? null : () => openSource(url),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TrText(e.title, style: Txt.body.copyWith(fontSize: 15, fontWeight: FontWeight.w500)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              Fact(icon: Icons.call_split_rounded, text: 'Origen: ${e.origin}'),
              if (e.outlet.isNotEmpty && e.outlet != e.origin) Fact(icon: Icons.article_outlined, text: 'Leído en ${e.outlet}'),
              Fact(icon: Icons.fact_check_outlined, text: e.kind.label),
              Fact(icon: Icons.schedule_rounded, text: SituationText.ago(e.at, now)),
              if (url != null) const Fact(icon: Icons.open_in_new_rounded, text: 'Abrir la fuente'),
            ],
          ),
        ],
      ),
    );
  }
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
