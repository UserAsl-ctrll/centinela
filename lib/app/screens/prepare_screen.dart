import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../../core/family_plan.dart';
import '../../core/module_host.dart';
import '../../core/personal.dart';
import '../../core/prep.dart';
import '../../core/situation.dart';
import '../features.dart';
import '../map/packs.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'dashboard_screen.dart';
import 'family_message_sheet.dart';
import 'family_plan_sheet.dart';
import 'situation_widgets.dart';
import 'world_home.dart' show openSource;
import 'world_personal.dart' show PersonalSheet;

/// Pestaña «Preparar»: como mucho tres tareas esta semana, elegidas por cómo
/// es tu casa y por lo que está abierto. Nada de listas interminables.
class PrepareScreen extends StatefulWidget {
  const PrepareScreen({
    super.key,
    required this.host,
    this.now = DateTime.now,
    this.packs,
    this.radar = Features.radar,
    this.group = Features.group,
    this.share = FamilyMessageSheet.systemShare,
  });
  final ModuleHost host;
  final DateTime Function() now;
  final PackLibrary? packs;

  /// Para el Panel: en pausa en la app (ver `features.dart`).
  final bool radar;
  final bool group;
  final ShareText share;

  @override
  State<PrepareScreen> createState() => _PrepareScreenState();
}

class _PrepareScreenState extends State<PrepareScreen> {
  Map<String, DateTime> _done = const {};
  FamilyPlan _plan = const FamilyPlan();

  Blackboard get _board => widget.host.blackboard;
  EventBus get _bus => widget.host.bus;

  @override
  void initState() {
    super.initState();
    PrepStore.load().then((d) {
      if (mounted) setState(() => _done = d);
    }).ignore();
    FamilyPlanStore.load().then((p) {
      if (mounted) setState(() => _plan = p);
    }).ignore();
  }

  void _mark(PrepTask t, bool done) {
    setState(() {
      _done = {..._done};
      if (done) {
        _done[t.id] = widget.now().toUtc();
      } else {
        _done.remove(t.id);
      }
    });
    PrepStore.save(_done).ignore();
  }

  void _openPlan() => FamilyPlanSheet.show(context, _board, _bus, widget.now, mesh: _board.latest<MeshIdentity>() != null);

  static String _day(DateTime at) {
    final l = at.toLocal();
    return '${l.day}/${l.month}/${l.year}';
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.now();
    final profile = _board.latest<PersonalState>()?.profile ?? const PersonalProfile();
    final plan = _board.latest<FamilyPlanChanged>()?.plan ?? _plan;
    final open = [
      for (final s in _board.latest<SituationBoard>()?.situations ?? const <Situation>[])
        if (!s.closed) s,
    ];
    final week = Prep.week(now: now, done: _done, profile: profile, open: open, plan: plan);
    final left = week.where((p) => !p.done).length;
    final weekIds = {for (final p in week) p.task.id};
    final ready = [for (final p in Prep.ready(now: now, done: _done)) if (!weekIds.contains(p.task.id)) p];
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, Ui.navClearance),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    left == 0
                        ? 'Esta semana, nada más'
                        : left == 1
                        ? 'Una cosa esta semana'
                        : left == 2
                        ? 'Dos cosas esta semana'
                        : 'Tres cosas esta semana',
                    style: Txt.headline,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Para aguantar tres días en casa sin ayuda, que es lo que aconsejan Bélgica y la Unión Europea. Sin prisa.',
                  style: Txt.body.copyWith(fontSize: 15),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          for (final p in week) ...[
            _Task(
              pick: p,
              onDone: (v) => _mark(p.task, v),
              onPlan: p.task.opensPlan ? _openPlan : null,
            ),
            const SizedBox(height: 8),
          ],
          if (profile.isEmpty) ...[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => PersonalSheet.show(context, _bus, profile, widget.now),
                icon: const Icon(Icons.home_outlined),
                label: const Text('Cuéntale cómo es tu casa, para elegir mejor'),
              ),
            ),
          ],
          if (ready.isNotEmpty) ...[
            const BlockTitle('Ya lo tienes'),
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final p in ready)
                    PointRow(
                      '${p.task.title}. Revísalo el ${_day(Prep.dueAgain(p.task, p.doneAt!))}.',
                      icon: Icons.check_rounded,
                      iconSize: 18,
                      color: Tone.green.fg,
                    ),
                ],
              ),
            ),
          ],
          const BlockTitle('Los tuyos'),
          SurfaceCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Column(
              children: [
                LinkRow(
                  icon: Icons.place_outlined,
                  title: 'Nuestro plan',
                  detail: plan.meeting.trim().isEmpty ? 'Dónde os veis si no hay red. Aún sin poner.' : 'Nos vemos en: ${plan.meeting.trim()}',
                  onTap: _openPlan,
                ),
                LinkRow(
                  icon: Icons.check_rounded,
                  title: 'Mandar «Estoy bien»',
                  detail: 'Un mensaje corto, con tu sitio solo si quieres.',
                  onTap: () => FamilyMessageSheet.showFine(context, board: _board, bus: _bus, now: widget.now, share: widget.share),
                ),
              ],
            ),
          ),
          const BlockTitle('Aquí y ahora'),
          SurfaceCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Column(
              children: [
                LinkRow(
                  icon: Icons.space_dashboard_outlined,
                  title: 'Panel',
                  detail: 'A quién llamar aquí, batería, luz del día y ajustes de módulos.',
                  onTap: () => openPanel(context, widget.host, now: widget.now, packs: widget.packs, radar: widget.radar, group: widget.group),
                ),
              ],
            ),
          ),
          const BlockTitle('Guías oficiales'),
          SurfaceCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Column(
              children: [
                LinkRow(
                  icon: Icons.open_in_new_rounded,
                  title: 'Qué tener en casa',
                  detail: 'Centro de Crisis de Bélgica, en inglés.',
                  onTap: () => openSource(PrepGuide.kit),
                ),
                LinkRow(
                  icon: Icons.open_in_new_rounded,
                  title: 'La guía completa',
                  detail: 'Folleto «Prepared Together» del Centro de Crisis.',
                  onTap: () => openSource(PrepGuide.brochure),
                ),
                LinkRow(
                  icon: Icons.open_in_new_rounded,
                  title: 'Preparación en la Unión Europea',
                  detail: 'Comisión Europea, en inglés.',
                  onTap: () => openSource(PrepGuide.eu),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(
              'Las tareas salen de la guía oficial. Cada cuánto revisarlas lo propone Centinela: la guía solo pide hacerlo con regularidad.',
              style: Txt.body.copyWith(fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

/// El Panel de siempre, ahora como pantalla aparte.
Future<void> openPanel(
  BuildContext context,
  ModuleHost host, {
  DateTime Function() now = DateTime.now,
  PackLibrary? packs,
  bool radar = Features.radar,
  bool group = Features.group,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => Scaffold(
      backgroundColor: Ui.bg,
      appBar: AppBar(title: const Text('Panel'), backgroundColor: Ui.bg),
      body: ListenableBuilder(
        listenable: host.blackboard,
        builder: (_, _) => DashboardScreen(host: host, now: now, packs: packs, radar: radar, group: group),
      ),
    ),
  ),
);

class _Task extends StatelessWidget {
  const _Task({required this.pick, required this.onDone, this.onPlan});
  final PrepPick pick;
  final ValueChanged<bool> onDone;
  final VoidCallback? onPlan;

  @override
  Widget build(BuildContext context) {
    final t = pick.task;
    if (pick.done) {
      return SurfaceCard(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            Icon(Icons.check_circle_rounded, size: 22, color: Tone.green.fg),
            const SizedBox(width: 12),
            Expanded(child: Text(t.title, style: Txt.body.copyWith(fontSize: 15))),
            TextButton(onPressed: () => onDone(false), child: const Text('Deshacer')),
          ],
        ),
      );
    }
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t.title, style: Txt.title.copyWith(fontSize: 19)),
          const SizedBox(height: 6),
          Text(t.how, style: Txt.body.copyWith(fontSize: 15)),
          const SizedBox(height: 10),
          Fact(icon: Icons.info_outline_rounded, text: '${pick.why}.'),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilledButton(
                key: ValueKey('hecho:${t.id}'),
                onPressed: () => onDone(true),
                child: const Text('Hecho'),
              ),
              if (onPlan != null)
                OutlinedButton(onPressed: onPlan, child: const Text('Abrir el plan'))
              else
                TextButton(
                  onPressed: () => openSource(t.url),
                  child: Text(t.url == PrepGuide.beAlert ? 'Ir a BE-Alert' : 'Ver la guía oficial'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
