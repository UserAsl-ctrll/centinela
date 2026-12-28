import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/plants.dart' show fold;
import '../../core/remedies.dart';
import '../../core/saber/ailments.dart';
import '../../core/saber/guides.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'remedy_card.dart';
import 'situation_widgets.dart';
import 'skill_screens.dart';

/// Icono de cada grupo de dolencias.
IconData ailmentIcon(String group) => switch (group) {
  'respirar' => Icons.air_rounded,
  'digestion' => Icons.restaurant_rounded,
  'dolor' => Icons.bolt_rounded,
  'piel' => Icons.healing_outlined,
  _ => Icons.accessibility_new_rounded,
};

/// «Curar con plantas»: las dolencias más comunes, por partes del cuerpo.
class AilmentsScreen extends StatefulWidget {
  const AilmentsScreen({super.key, required this.ailments, required this.remedies, required this.guides});
  final AilmentBook ailments;
  final Remedies remedies;
  final GuideBook guides;

  @override
  State<AilmentsScreen> createState() => _AilmentsScreenState();
}

class _AilmentsScreenState extends State<AilmentsScreen> {
  var _q = '';

  @override
  Widget build(BuildContext context) {
    final b = widget.ailments;
    final q = fold(_q.trim());
    bool hit(Ailment a) => q.isEmpty || fold('${a.name} ${a.words.join(' ')}').contains(q);
    final herbs = widget.guides.of('hierbas');
    return Scaffold(
      backgroundColor: Ui.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            const SkillHeader(
              title: 'Curar con plantas',
              note: 'Las 25 dolencias más comunes: qué hacer, qué planta ayuda y cuándo una planta no basta.',
            ),
            TextField(
              onChanged: (v) => setState(() => _q = v),
              style: Txt.body.copyWith(fontSize: 15),
              decoration: InputDecoration(
                hintText: '¿Qué te pasa?',
                filled: true,
                fillColor: Ui.card,
                prefixIcon: const Icon(Icons.search_rounded),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(Ui.rInner), borderSide: BorderSide.none),
              ),
            ),
            if (!b.ailments.any(hit))
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 20, 4, 0),
                child: Text('No está entre las 25. Pregúntalo en Supervivencia, o llama a un médico.', style: Txt.body),
              ),
            for (final g in b.groups)
              if ([
                    for (final a in b.ailments)
                      if (a.group == g.id && hit(a)) a,
                  ]
                  case final l when l.isNotEmpty) ...[
                BlockTitle(g.title),
                _rows([
                  for (final a in l)
                    LinkRow(
                      icon: ailmentIcon(a.group),
                      title: a.name,
                      onTap: () => AilmentScreen.open(context, a, remedies: widget.remedies, guides: widget.guides),
                    ),
                ]),
              ],
            if (herbs.isNotEmpty && q.isEmpty) ...[
              const BlockTitle('Preparar las plantas'),
              GuideList(guides: herbs, book: widget.guides),
            ],
            Padding(padding: const EdgeInsets.fromLTRB(4, 18, 4, 0), child: Text(b.notice, style: Txt.bodySoft)),
          ],
        ),
      ),
    );
  }

  static Widget _rows(List<Widget> rows) => SurfaceCard(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: Column(children: rows),
  );
}

/// Una dolencia: primero lo grave, luego qué hacer, luego las plantas.
class AilmentScreen extends StatefulWidget {
  const AilmentScreen({super.key, required this.ailment, required this.remedies, required this.guides, this.dial});
  final Ailment ailment;
  final Remedies? remedies;
  final GuideBook guides;

  /// Para tests.
  final void Function(String number)? dial;

  static void open(BuildContext context, Ailment ailment, {required Remedies? remedies, required GuideBook guides}) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AilmentScreen(ailment: ailment, remedies: remedies, guides: guides),
        ),
      );

  @override
  State<AilmentScreen> createState() => _AilmentScreenState();
}

class _AilmentScreenState extends State<AilmentScreen> {
  var _who = Person.adult;

  void _call() => (widget.dial ?? (n) => unawaited(launchUrl(Uri(scheme: 'tel', path: n))))('112');

  @override
  Widget build(BuildContext context) {
    final a = widget.ailment;
    final all = [
      for (final h in a.helpers)
        if (widget.remedies?[h.remedy] case final r?) (r: r, note: h.note),
    ];
    final shown = all.where((x) => _who.allows(x.r)).toList();
    final hidden = all.length - shown.length;
    final guides = [for (final id in a.guides) ?widget.guides[id]];
    return Scaffold(
      backgroundColor: Ui.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            SkillHeader(title: a.name, note: a.about),
            if (a.callNow.isNotEmpty) ...[
              SkillPanel(
                icon: Icons.emergency_rounded,
                title: 'Llama al 112 si…',
                tone: Tone.red,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _points(a.callNow, color: Tone.red.fg),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: Tone.red.fg, foregroundColor: Colors.white),
                        onPressed: _call,
                        icon: const Icon(Icons.call_rounded, size: 18),
                        label: const Text('Llamar al 112'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Ui.gap),
            ],
            SkillPanel(
              icon: Icons.local_hospital_outlined,
              title: 'Que lo vea un médico si…',
              tone: Tone.amber,
              child: _points(a.doctor, color: Tone.amber.fg),
            ),
            const SizedBox(height: Ui.gap),
            SkillPanel(
              icon: Icons.visibility_outlined,
              title: 'Cómo se reconoce',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _points(a.signs),
                  _Fact(label: 'Dura', text: a.lasts),
                  if (a.contagion case final c?) _Fact(label: 'Se pega', text: c),
                ],
              ),
            ),
            if (a.lookalikes.isNotEmpty) ...[
              const SizedBox(height: Ui.gap),
              SkillPanel(
                icon: Icons.compare_arrows_rounded,
                title: 'Puede ser otra cosa',
                child: Column(children: [for (final l in a.lookalikes) PointRow('${l.sign}: ${l.what}.', color: Ui.inkSoft)]),
              ),
            ],
            const SizedBox(height: Ui.gap),
            SkillPanel(
              icon: Icons.format_list_numbered_rounded,
              title: 'Qué hacer',
              child: Column(children: [for (final (i, s) in a.steps.indexed) SkillStep(number: i + 1, text: s)]),
            ),
            const BlockTitle('Plantas que ayudan'),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final p in Person.values)
                  ChoiceChip(label: Text(p.label), selected: _who == p, onSelected: (_) => setState(() => _who = p)),
              ],
            ),
            const SizedBox(height: 10),
            for (final x in shown) ...[
              HelperCard(remedy: x.r, note: x.note),
              const SizedBox(height: 8),
            ],
            if (shown.isEmpty) SurfaceCard(child: Text('Ninguna de la lista es para esta persona. Haz los pasos de arriba.', style: Txt.body)),
            if (hidden > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                child: Text(
                  hidden == 1 ? 'Hay 1 que la fuente no admite para esta persona.' : 'Hay $hidden que la fuente no admite para esta persona.',
                  style: Txt.bodySoft,
                ),
              ),
            const SizedBox(height: 4),
            SkillPanel(
              icon: Icons.block_rounded,
              title: 'Hasta dónde llegan las plantas',
              tone: Tone.amber,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(a.limit, style: Txt.body.copyWith(fontSize: 15)),
              ),
            ),
            if (a.avoid.isNotEmpty) ...[
              const SizedBox(height: Ui.gap),
              SkillPanel(
                icon: Icons.do_not_disturb_on_outlined,
                title: 'No hagas esto',
                child: _points(a.avoid, icon: Icons.close_rounded, color: Tone.red.fg),
              ),
            ],
            if (a.kit.isNotEmpty) ...[
              const SizedBox(height: Ui.gap),
              SkillPanel(
                icon: Icons.medical_services_outlined,
                title: 'Tenlo en casa',
                child: _points(a.kit, icon: Icons.check_rounded, color: Tone.green.fg),
              ),
            ],
            if (guides.isNotEmpty) ...[const BlockTitle('Guías relacionadas'), GuideList(guides: guides, book: widget.guides)],
            const BlockTitle('De dónde sale'),
            SurfaceCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Column(children: [for (final s in a.sources) SourceRow(source: s)]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
              child: Text(
                'Ningún sanitario ha revisado esta ficha. No sustituye a un médico: si hay uno a mano, ve.',
                style: Txt.bodySoft,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _points(List<String> l, {IconData icon = Icons.circle, Color? color}) => Column(
    children: [for (final s in l) PointRow(s, icon: icon, iconSize: icon == Icons.circle ? 6 : 16, color: color ?? Ui.inkSoft)],
  );
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.text});
  final String label, text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '$label: ', style: const TextStyle(fontWeight: FontWeight.w700)),
          TextSpan(text: text),
        ],
      ),
      style: Txt.body.copyWith(fontSize: 15),
    ),
  );
}

/// Una planta en corto: para qué va bien aquí, la dosis y de dónde es. Al
/// tocarla, la ficha entera.
class HelperCard extends StatelessWidget {
  const HelperCard({super.key, required this.remedy, this.note});
  final Remedy remedy;
  final String? note;

  static void open(BuildContext context, Remedy remedy) => unawaited(
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Ui.bg,
      builder: (_) => SingleChildScrollView(padding: const EdgeInsets.all(16), child: RemedyCard(remedy: remedy, open: true)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final r = remedy;
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      onTap: () => open(context, r),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(r.name, style: Txt.title.copyWith(fontSize: 18))),
              Icon(Icons.chevron_right_rounded, color: Ui.inkSoft),
            ],
          ),
          const SizedBox(height: 4),
          Text(note ?? '${r.problem}.', style: Txt.body.copyWith(fontSize: 15)),
          const SizedBox(height: 10),
          Text(r.dose ?? 'La fuente no da una dosis.', style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Text(
            [?r.origin, ?r.ageText, if (!r.pregnancyOk) 'No en embarazo', 'Estudios: ${(r.evidence?.verdict ?? Verdict.none).text.toLowerCase()}']
                .join(' · '),
            style: Txt.bodySoft,
          ),
        ],
      ),
    );
  }
}
