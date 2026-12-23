import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../../core/family_plan.dart';
import '../../core/sealed_prefs.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';

/// Dónde se guarda el plan familiar (en el móvil).
abstract final class FamilyPlanStore {
  static const _key = 'ui.familyPlan.v1';

  static Future<FamilyPlan> load() async {
    try {
      // Cifrado en el móvil: nombres, teléfonos y puntos de encuentro.
      final raw = await SealedPrefsStore.device.read(_key);
      return raw == null ? const FamilyPlan() : FamilyPlan.fromJson(jsonDecode(raw));
    } catch (_) {
      return const FamilyPlan();
    }
  }

  static Future<void> save(FamilyPlan p) async {
    try {
      await SealedPrefsStore.device.write(_key, jsonEncode(p.toJson()));
    } catch (_) {
      // Sin almacenamiento (tests): se queda en memoria.
    }
  }
}

/// Plan familiar y simulacros: punto de encuentro, reserva, contacto fuera de
/// la zona y cuándo ir; se comparte por la malla y se ensaya con un pase de
/// lista marcado como simulacro.
class FamilyPlanSheet extends StatefulWidget {
  const FamilyPlanSheet({super.key, required this.board, required this.bus, required this.now, this.initial, this.mesh = true});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  /// Hay grupo de malla en marcha: sin él, ni se comparte ni se ensaya por ahí.
  final bool mesh;

  /// Plan con el que abrir (en tests); si es null, se lee del móvil.
  final FamilyPlan? initial;

  static Future<void> show(BuildContext context, Blackboard board, EventBus bus, DateTime Function() now, {bool mesh = true}) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Ui.bg,
        builder: (_) => FamilyPlanSheet(board: board, bus: bus, now: now, mesh: mesh),
      );

  @override
  State<FamilyPlanSheet> createState() => _FamilyPlanSheetState();
}

class _FamilyPlanSheetState extends State<FamilyPlanSheet> {
  FamilyPlan _plan = const FamilyPlan();
  final _meeting = TextEditingController();
  final _backup = TextEditingController();
  final _outside = TextEditingController();
  String? _note;

  @override
  void initState() {
    super.initState();
    if (widget.initial case final p?) {
      _set(p);
    } else {
      FamilyPlanStore.load().then((p) {
        if (mounted) setState(() => _set(p));
      });
    }
  }

  void _set(FamilyPlan p) {
    _plan = p;
    _meeting.text = p.meeting;
    _backup.text = p.backup;
    _outside.text = p.outsideContact;
  }

  @override
  void dispose() {
    _meeting.dispose();
    _backup.dispose();
    _outside.dispose();
    super.dispose();
  }

  FamilyPlan get _current => _plan.copyWith(meeting: _meeting.text, backup: _backup.text, outsideContact: _outside.text);

  void _announce() => widget.bus.publish(FamilyPlanChanged(source: 'ui', at: widget.now(), plan: _plan));

  Future<void> _save() async {
    _plan = _current;
    await FamilyPlanStore.save(_plan);
    _announce();
    if (mounted) setState(() => _note = 'Guardado en este móvil.');
  }

  Future<void> _share() async {
    await _save();
    widget.bus.publish(MeshSendText(source: 'ui', at: widget.now(), text: _plan.toText()));
    if (mounted) setState(() => _note = 'Enviado al grupo por la malla.');
  }

  Future<void> _drill() async {
    _plan = _current.copyWith(lastDrill: widget.now());
    await FamilyPlanStore.save(_plan);
    _announce();
    widget.bus
      ..publish(
        MeshSendText(
          source: 'ui',
          at: widget.now(),
          text: 'SIMULACRO: es un ensayo, no una emergencia. Contestad al pase de lista y repasad el plan familiar.',
        ),
      )
      ..publish(MeshRollCall(source: 'ui', at: widget.now()));
    if (mounted) setState(() => _note = 'Simulacro en marcha: las respuestas salen abajo.');
  }

  Widget _field(TextEditingController c, String label, String hint) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: c,
      decoration: InputDecoration(labelText: label, hintText: hint),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final waypoints = widget.board.latest<WaypointsChanged>()?.waypoints ?? const <Waypoint>[];
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      builder: (context, scroll) => ListenableBuilder(
        listenable: widget.board,
        builder: (context, _) {
          final call = widget.board.recent<MeshRollCallState>(since: const Duration(hours: 1)).firstOrNull;
          final drill = call == null ? null : DrillResult.of(call, widget.board.recent<MeshRollCallReply>());
          final t = widget.now();
          return ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
            children: [
              Text('Plan familiar', style: Txt.headline.copyWith(fontSize: 22)),
              const SizedBox(height: 6),
              Text(
                'Decididlo ahora, con calma: en una emergencia no habrá red para ponerse de acuerdo. '
                '${widget.mesh ? 'Compartidlo por la malla y ensayadlo cada pocos meses.' : 'Sale en los mensajes que mandes a tu familia.'}',
                style: Txt.bodySoft.copyWith(fontSize: 12),
              ),
              const SizedBox(height: 16),
              _field(_meeting, 'Punto de encuentro', 'p. ej. la puerta del colegio de los niños'),
              if (waypoints.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final w in waypoints.take(4))
                        SoftChip(
                          icon: Icons.place_outlined,
                          label: 'Usar «${w.name}»',
                          onTap: () => setState(() => _meeting.text = w.name),
                        ),
                    ],
                  ),
                ),
              _field(_backup, 'Si no se puede llegar', 'un segundo sitio, lejos del primero'),
              _field(_outside, 'Contacto fuera de la zona', 'alguien en otra ciudad a quien todos avisan'),
              Text('Cuándo ir', style: Txt.caption),
              const SizedBox(height: 6),
              for (final r in MeetRule.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: ChoiceChip(
                    label: Text(r.text, style: Txt.body.copyWith(fontSize: 13)),
                    selected: _plan.when == r,
                    onSelected: (_) => setState(() => _plan = _current.copyWith(when: r)),
                  ),
                ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(onPressed: _save, child: const Text('Guardar')),
                  if (widget.mesh) ...[
                    OutlinedButton(onPressed: _share, child: const Text('Compartir con el grupo')),
                    OutlinedButton(onPressed: _drill, child: const Text('Hacer un simulacro')),
                  ],
                ],
              ),
              if (_note != null) ...[const SizedBox(height: 8), Text(_note!, style: Txt.bodySoft.copyWith(fontSize: 12))],
              const SizedBox(height: 16),
              if (widget.mesh)
                Text(
                  _plan.lastDrill == null
                      ? 'Aún no habéis hecho ningún simulacro.'
                      : _plan.drillDue(t)
                      ? 'El último simulacro fue hace ${t.difference(_plan.lastDrill!).inDays} días: toca repetirlo.'
                      : 'Último simulacro hace ${t.difference(_plan.lastDrill!).inDays} días.',
                  style: Txt.body.copyWith(fontSize: 13),
                ),
              if (drill != null) ...[
                const SizedBox(height: 12),
                SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Último pase de lista', style: Txt.caption),
                      const SizedBox(height: 4),
                      Text(
                        'Contestaron ${drill.answered} de ${drill.asked}'
                        '${drill.slowest == null ? '' : '; el último tardó ${drill.slowest!.inMinutes} min ${drill.slowest!.inSeconds % 60} s'}.',
                        style: Txt.body.copyWith(fontSize: 13),
                      ),
                      if (drill.needHelp > 0)
                        Text('${drill.needHelp} pidieron ayuda.', style: Txt.body.copyWith(fontSize: 13, color: Tone.red.fg)),
                      if (drill.missing.isNotEmpty)
                        Text('Sin respuesta: ${drill.missing.join(', ')}.', style: Txt.bodySoft.copyWith(fontSize: 12)),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
