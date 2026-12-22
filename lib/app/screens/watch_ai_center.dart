import 'package:material_ui/material_ui.dart';

import '../../core/event_bus.dart';
import '../../core/watch_ai.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'world_home.dart' show openSource;

Tone aiModeTone(CenterAiMode m) => switch (m) {
  CenterAiMode.active => Tone.green,
  CenterAiMode.unevaluated => Tone.amber,
  CenterAiMode.rulesOnly => Tone.red,
  CenterAiMode.noModel => Tone.neutral,
};

Tone proposalTone(ProposalStatus s) => switch (s) {
  ProposalStatus.confirmed || ProposalStatus.corrected => Tone.green,
  ProposalStatus.accepted => Tone.blue,
  ProposalStatus.pending => Tone.amber,
  ProposalStatus.discarded => Tone.neutral,
};

Widget _section(String t) => Padding(padding: const EdgeInsets.only(top: 22, bottom: 8), child: Text(t, style: Txt.caption));

/// Una línea en la tarjeta de casos: en qué modo está la IA y cuánto espera
/// tu revisión.
class CenterAiLine extends StatelessWidget {
  const CenterAiLine({super.key, required this.ai, this.onTap});
  final CenterAi ai;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(Icons.memory_rounded, size: 18, color: aiModeTone(ai.mode).fg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'IA en el centro: ${_short(ai.mode)}${ai.pending > 0 ? ' · ${ai.pending} por revisar' : ''}',
              style: Txt.bodySoft.copyWith(fontSize: 12),
            ),
          ),
          if (onTap != null) Icon(Icons.chevron_right_rounded, size: 18, color: Ui.inkSoft),
        ],
      ),
    ),
  );

  static String _short(CenterAiMode m) => switch (m) {
    CenterAiMode.noModel => 'sin modelo, solo reglas',
    CenterAiMode.unevaluated => 'sin probar, propone y tú revisas',
    CenterAiMode.active => 'activa',
    CenterAiMode.rulesOnly => 'suspendida por la prueba, solo reglas',
  };
}

/// Una propuesta de la IA con su lectura y tus botones: correcto, corregir
/// o descartar. Tu revisión manda sobre la IA y se suma a la prueba.
class ProposalTile extends StatefulWidget {
  const ProposalTile({super.key, required this.proposal, required this.now, this.bus});
  final AiProposal proposal;
  final DateTime now;
  final EventBus? bus;

  @override
  State<ProposalTile> createState() => _ProposalTileState();
}

class _ProposalTileState extends State<ProposalTile> {
  ProposalStatus? _status;
  AiExtraction? _fields;

  void _send(ReviewVerdict v, {AiExtraction? fields}) {
    final bus = widget.bus;
    if (bus == null) return;
    bus.publish(ClaimReview(source: 'ui', at: widget.now, proposalId: widget.proposal.id, verdict: v, fields: fields));
    setState(() {
      _status = switch (v) {
        ReviewVerdict.confirm => ProposalStatus.confirmed,
        ReviewVerdict.fix => ProposalStatus.corrected,
        ReviewVerdict.discard => ProposalStatus.discarded,
      };
      if (fields != null) _fields = fields;
    });
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('Hecho: manda sobre la IA y se suma a la prueba. El caso se recalcula en un minuto.')),
    );
  }

  Future<void> _fix() async {
    final got = await ProposalFixSheet.show(context, _fields ?? widget.proposal.fields);
    if (!mounted || got == null) return;
    _send(ReviewVerdict.fix, fields: got);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.proposal;
    final status = _status ?? p.status;
    final fields = _fields ?? p.fields;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SurfaceCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(fields.reading, style: Txt.label.copyWith(fontSize: 12))),
                const SizedBox(width: 8),
                TagPill(icon: Icons.memory_rounded, label: status.label, tone: proposalTone(status)),
              ],
            ),
            const SizedBox(height: 6),
            InkWell(
              onTap: p.url == null ? null : () => openSource(p.url!),
              child: Text(p.text, style: Txt.body.copyWith(fontSize: 13)),
            ),
            if (fields.quote.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Se apoya en: «${fields.quote}»', style: Txt.bodySoft.copyWith(fontSize: 11)),
            ],
            const SizedBox(height: 4),
            Text(
              [
                'Validación ${(p.score * 100).round()} %',
                if (p.modelId.isNotEmpty) p.modelId,
                'prompt ${p.promptVersion}',
                ...p.problems,
              ].join(' · '),
              style: Txt.bodySoft.copyWith(fontSize: 11, color: p.problems.isEmpty ? null : Tone.amber.fg),
            ),
            if (widget.bus != null) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.check_rounded, size: 16),
                    label: const Text('Correcto'),
                    onPressed: () => _send(ReviewVerdict.confirm),
                  ),
                  ActionChip(avatar: const Icon(Icons.edit_outlined, size: 16), label: const Text('Corregir'), onPressed: _fix),
                  ActionChip(
                    avatar: const Icon(Icons.close_rounded, size: 16),
                    label: const Text('Descartar'),
                    onPressed: () => _send(ReviewVerdict.discard),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Corregir cómo se lee un titular: quién afirma, qué postura, a quién
/// señala, con qué prueba y qué suceso.
class ProposalFixSheet extends StatefulWidget {
  const ProposalFixSheet({super.key, required this.initial});
  final AiExtraction initial;

  static Future<AiExtraction?> show(BuildContext context, AiExtraction initial) => showModalBottomSheet<AiExtraction>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Ui.bg,
    builder: (_) => ProposalFixSheet(initial: initial),
  );

  @override
  State<ProposalFixSheet> createState() => _ProposalFixSheetState();
}

class _ProposalFixSheetState extends State<ProposalFixSheet> {
  late AiExtraction f = widget.initial;

  static const _none = '';

  List<DropdownMenuItem<String>> get _actors => [
    const DropdownMenuItem(value: _none, child: Text('Nadie (lo cuenta el medio)')),
    const DropdownMenuItem(value: AiDictionary.other, child: Text('Otro actor')),
    for (final a in AiDictionary.actors) DropdownMenuItem(value: a.code, child: Text(a.name)),
  ];

  Widget _chips<T>(List<T> values, T selected, String Function(T) label, void Function(T) pick) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final v in values) ChoiceChip(label: Text(label(v)), selected: v == selected, onSelected: (_) => setState(() => pick(v))),
    ],
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Cómo se lee de verdad', style: Txt.title),
          const SizedBox(height: 4),
          Text('Tu lectura manda sobre la IA y se suma al conjunto con el que se la prueba.', style: Txt.bodySoft.copyWith(fontSize: 12)),
          _section('Postura'),
          _chips(AiStance.values, f.stance, (s) => s.label, (s) => f = f.copyWith(stance: s, clearTarget: s != AiStance.accuses)),
          _section('Quién lo afirma'),
          DropdownButton<String>(
            isExpanded: true,
            value: f.claimant ?? _none,
            items: _actors,
            onChanged: (v) => setState(() => f = (v == null || v == _none) ? f.copyWith(clearClaimant: true) : f.copyWith(claimant: v)),
          ),
          if (f.stance == AiStance.accuses) ...[
            _section('A quién señala'),
            DropdownButton<String>(
              isExpanded: true,
              value: f.target ?? _none,
              items: _actors,
              onChanged: (v) => setState(() => f = (v == null || v == _none) ? f.copyWith(clearTarget: true) : f.copyWith(target: v)),
            ),
          ],
          _section('Tipo de prueba'),
          _chips(AiProof.names.keys.toList(), f.evidence, (e) => e.label, (e) => f = f.copyWith(evidence: e)),
          _section('Suceso'),
          _chips(AiEventKind.values, f.event, (e) => e.label, (e) => f = f.copyWith(event: e)),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(child: OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar'))),
              const SizedBox(width: 12),
              Expanded(child: FilledButton(onPressed: () => Navigator.of(context).pop(f), child: const Text('Guardar'))),
            ],
          ),
        ],
      ),
    ),
  );
}

/// La IA dentro del centro: en qué modo está, cómo le fue en la prueba
/// frente a las reglas, sus defensas y lo que espera tu revisión.
class AiCenterScreen extends StatelessWidget {
  const AiCenterScreen({super.key, required this.ai, required this.bus, required this.now});
  final CenterAi ai;
  final EventBus bus;
  final DateTime now;

  static Future<void> open(BuildContext context, CenterAi ai, EventBus bus, DateTime now) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AiCenterScreen(ai: ai, bus: bus, now: now)));

  static const quick = 30;

  void _test(BuildContext context, {int? limit}) {
    bus.publish(AiCenterEvalRequest(source: 'ui', at: now, local: ai.localGold, limit: limit));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Probando la IA: puede tardar unos minutos. Lo urgente pasa delante.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final drift = ai.driftRate;
    final pending = ai.proposals.where((p) => p.status == ProposalStatus.pending).take(12).toList();
    return Scaffold(
      backgroundColor: Ui.bg,
      appBar: AppBar(title: const Text('La IA en el centro'), backgroundColor: Ui.bg),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          Row(
            children: [
              Expanded(child: Text(ai.modelId ?? 'Sin modelo de inteligencia', style: Txt.headline.copyWith(fontSize: 20))),
              TagPill(icon: Icons.memory_rounded, label: CenterAiLine._short(ai.mode), tone: aiModeTone(ai.mode)),
            ],
          ),
          const SizedBox(height: 8),
          Text(ai.mode.label, style: Txt.body.copyWith(fontSize: 13, color: aiModeTone(ai.mode).fg)),
          const SizedBox(height: 8),
          Text(
            'La IA solo propone quién afirma qué en los titulares que las reglas no resuelven bien, de fuentes fiables '
            '(A–D). Las probabilidades, la matriz ACH y las alertas las sigue calculando el código.',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
          _section('Prueba con el conjunto de oro'),
          StreamBuilder<AiCenterEval>(
            stream: bus.on<AiCenterEval>(),
            initialData: ai.eval,
            builder: (context, snap) => _EvalView(eval: snap.data, rules: ai.rules, goldVersion: ai.goldVersion),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: ai.modelId == null ? null : () => _test(context, limit: quick),
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('Probar la IA en el centro'),
              ),
              OutlinedButton(
                onPressed: ai.modelId == null ? null : () => _test(context),
                child: Text('Prueba completa${ai.localGold.isEmpty ? '' : ' + ${ai.localGold.length} tuyas'}'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'La rápida usa $quick titulares repartidos entre los cinco idiomas; la completa, los 150 y tus correcciones. '
            'Para que lo que propone cuente sin tu revisión necesita al menos '
            '${(AiFieldScores.minCore * 100).round()} % en quién, sobre quién y postura, y '
            '${(AiFieldScores.minStance * 100).round()} % en la postura. Si no llega, vuelve a solo reglas.',
            style: Txt.bodySoft.copyWith(fontSize: 11),
          ),
          _section('Sus propuestas'),
          Text(
            [
              '${ai.proposals.length} propuestas',
              '${ai.pending} por revisar',
              if (drift != null) 'deriva ${(drift * 100).round()} % (pendientes, corregidas o descartadas)',
              '${ai.waiting} titulares en cola',
              '${ai.blocked} no se le mandaron por parecer instrucciones',
            ].join(' · '),
            style: Txt.body.copyWith(fontSize: 13),
          ),
          if (drift != null && drift > 0.5) ...[
            const SizedBox(height: 6),
            Text(
              'Más de la mitad de lo que propone no cuenta o lo corriges: conviene volver a probarla.',
              style: Txt.body.copyWith(fontSize: 12, color: Tone.amber.fg),
            ),
          ],
          if (ai.localGold.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Tus ${ai.localGold.length} revisiones se suman a la prueba completa.', style: Txt.bodySoft.copyWith(fontSize: 12)),
          ],
          if (pending.isNotEmpty) ...[
            _section('Por revisar'),
            for (final p in pending) ProposalTile(key: ValueKey(p.id), proposal: p, now: now, bus: bus),
          ],
          _section('Defensas'),
          for (final t in const [
            'El titular va como dato entre marcas; se le dice que no contiene órdenes y que no obedezca nada de lo que diga.',
            'Antes se limpia: sin HTML, enlaces, marcas de control ni caracteres invisibles, y con un límite de longitud.',
            'Lo que parece llevar órdenes para un modelo («ignora las instrucciones…») no se le manda.',
            'Solo vale un JSON con valores de listas cerradas; la cita tiene que estar literal en el titular y los países, '
                'nombrados en él.',
            'Las fuentes poco fiables o sin juzgar (E–F) no alimentan a la IA.',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Text('• $t', style: Txt.body.copyWith(fontSize: 12)),
            ),
        ],
      ),
    );
  }
}

class _EvalView extends StatelessWidget {
  const _EvalView({required this.eval, required this.rules, required this.goldVersion});
  final AiCenterEval? eval;
  final AiFieldScores? rules;
  final String goldVersion;

  @override
  Widget build(BuildContext context) {
    final e = eval;
    final r = rules;
    if (e == null) {
      return Text(
        'Aún no se ha probado este modelo. Hasta entonces, lo que propone queda pendiente de tu revisión.',
        style: Txt.bodySoft.copyWith(fontSize: 12),
      );
    }
    if (e.failed != null) return Text(e.failed!, style: Txt.body.copyWith(color: Tone.red.fg, fontSize: 13));
    if (e.running) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Probando: ${e.done} de ${e.total}…', style: Txt.body.copyWith(fontSize: 13)),
          const SizedBox(height: 6),
          LinearProgressIndicator(value: e.total == 0 ? null : e.done / e.total),
        ],
      );
    }
    final s = e.scores;
    if (s == null) return const SizedBox.shrink();
    String pct(double v) => AiFieldScores.pct(v);
    Widget row(String label, double ai, double? rule) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: Txt.body.copyWith(fontSize: 13))),
          SizedBox(width: 64, child: Text(pct(ai), textAlign: TextAlign.right, style: Txt.label.copyWith(fontSize: 13))),
          SizedBox(
            width: 72,
            child: Text(rule == null ? '—' : pct(rule), textAlign: TextAlign.right, style: Txt.bodySoft.copyWith(fontSize: 13)),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${s.passes ? 'Aprobada' : 'Por debajo del umbral'}: ${s.n} titulares en ${e.seconds} s · '
          '${e.at.day}/${e.at.month}/${e.at.year} · prompt ${e.promptVersion} · conjunto ${e.goldVersion.isEmpty ? goldVersion : e.goldVersion}',
          style: Txt.body.copyWith(fontSize: 13, color: s.passes ? Tone.green.fg : Tone.red.fg),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Expanded(child: SizedBox.shrink()),
            SizedBox(width: 64, child: Text('IA', textAlign: TextAlign.right, style: Txt.caption.copyWith(fontSize: 10))),
            SizedBox(width: 72, child: Text('Reglas', textAlign: TextAlign.right, style: Txt.caption.copyWith(fontSize: 10))),
          ],
        ),
        row('Quién lo afirma', s.claimant, r?.claimant),
        row('A quién señala', s.target, r?.target),
        row('Postura', s.stance, r?.stance),
        row('Tipo de prueba', s.evidence, r?.evidence),
        row('Suceso', s.event, r?.event),
        row('Respuestas válidas', s.valid, null),
        if (s.byLang.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            'Postura por idioma: ${[for (final l in s.byLang.entries) '${l.key.toUpperCase()} ${pct(l.value)}'].join(' · ')}',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
        ],
      ],
    );
  }
}
