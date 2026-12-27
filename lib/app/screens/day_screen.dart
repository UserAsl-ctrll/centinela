import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/module_host.dart';
import '../../core/situation.dart';
import '../../core/today.dart';
import '../today_visit.dart';
import '../translate/translations.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'cbrn_screen.dart';
import 'emergency_card.dart';
import 'family_message_sheet.dart';
import 'situation_screen.dart';
import 'situation_widgets.dart';

/// «Ver más» de la portada: qué no se ve, qué ha cambiado desde que miraste,
/// las capas, todas las situaciones abiertas y las señales débiles.
class DayScreen extends StatefulWidget {
  const DayScreen({
    super.key,
    required this.host,
    this.now = DateTime.now,
    this.share = FamilyMessageSheet.systemShare,
    this.dial = EmergencyCard.dial,
  });

  static Future<void> open(
    BuildContext context,
    ModuleHost host, {
    DateTime Function() now = DateTime.now,
    ShareText share = FamilyMessageSheet.systemShare,
    void Function(String number) dial = EmergencyCard.dial,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => DayScreen(host: host, now: now, share: share, dial: dial)),
  );
  final ModuleHost host;
  final DateTime Function() now;
  final ShareText share;

  /// Abre el marcador con el número puesto; no llama.
  final void Function(String number) dial;

  /// Situaciones a la vista; el resto, en «Ver todas».
  static const shown = 5;

  @override
  State<DayScreen> createState() => _DayScreenState();
}

class _DayScreenState extends State<DayScreen> {
  SituationDomain? _layer;
  bool _weakOpen = false;

  Blackboard get _board => widget.host.blackboard;
  EventBus get _bus => widget.host.bus;

  void _open(String id) =>
      SituationScreen.open(context, id, board: _board, bus: _bus, now: widget.now, share: widget.share, dial: widget.dial);

  /// Lo que más pide; si nada pide, que hoy no hay que hacer nada.
  void _tellFamily(TodayModel m) => FamilyMessageSheet.show(
    context,
    board: _board,
    bus: _bus,
    now: widget.now,
    situation: m.asking.firstOrNull,
    partial: m.partial,
    share: widget.share,
  );

  void _imFine() => FamilyMessageSheet.showFine(context, board: _board, bus: _bus, now: widget.now, share: widget.share);

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: const Text('Todo lo de hoy'), backgroundColor: Ui.bg),
    body: ListenableBuilder(listenable: _board, builder: (context, _) => _page()),
  );

  Widget _page() {
    final m = todayModel(_board, widget.now());
    final layer = _layer;
    final open = m.board?.situations.where((s) => !s.closed).toList() ?? const <Situation>[];
    final list = layer == null ? m.shown : [for (final s in open) if (s.domain == layer || s.also.contains(layer)) s];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(m.watching, style: Txt.body.copyWith(fontSize: 15)),
        ),
        if (m.blindText case final b?) ...[const SizedBox(height: 16), _Blind(text: b, all: m.ask == TodayAsk.blind)],
        if (m.seen != null && m.board != null) _changes(m),
        if (m.board != null) ...[
          const BlockTitle('Qué estamos mirando'),
          _Layers(layers: m.layers, selected: layer, onTap: (d) => setState(() => _layer = _layer == d ? null : d)),
          BlockTitle(
            layer == null ? 'Situaciones abiertas' : 'Abiertas: ${domainShort(layer)}',
            trailing: layer == null
                ? null
                : TextButton(onPressed: () => setState(() => _layer = null), child: const Text('Quitar filtro')),
          ),
          if (layer == SituationDomain.cbrn) ...[CbrnEntry(board: _board), const SizedBox(height: 8)],
          if (list.isEmpty) _empty(m, layer),
          for (final s in list.take(DayScreen.shown)) ...[
            SituationRow(key: ValueKey('sit:${s.id}'), situation: s, now: m.now, onTap: () => _open(s.id)),
            const SizedBox(height: 8),
          ],
          if (layer == null && m.muted > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
              child: Text(
                m.muted == 1 ? 'Hay 1 más en capas que no sigues.' : 'Hay ${m.muted} más en capas que no sigues.',
                style: Txt.body,
              ),
            ),
          if (list.length > DayScreen.shown || (layer == null && m.muted > 0))
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => SituationsScreen.open(context, board: _board, now: widget.now, onOpen: _open),
                child: Text('Ver todas (${layer == null ? open.length : list.length})'),
              ),
            ),
          if (m.board!.weak.isNotEmpty) ...[const SizedBox(height: 8), _weak(m)],
        ],
        const BlockTitle('Los tuyos'),
        _familyButtons(m),
      ],
    );
  }

  Widget _familyButtons(TodayModel m) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: Ui.card),
        onPressed: () => _tellFamily(m),
        icon: const Icon(Icons.family_restroom_rounded),
        label: const Text('Avisar a mi familia'),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: Ui.card),
        onPressed: _imFine,
        icon: const Icon(Icons.check_rounded),
        label: const Text('Estoy bien'),
      ),
    ],
  );

  Widget _changes(TodayModel m) {
    final since = SituationText.ago(m.seen!.at, m.now);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const BlockTitle('Desde que miraste'),
        if (m.changes.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              m.partial ? 'No hemos visto cambios ($since), pero no lo vemos todo.' : 'Nada ha cambiado ($since).',
              style: Txt.body.copyWith(fontSize: 15),
            ),
          )
        else
          SurfaceCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              children: [
                for (final c in m.changes.take(6))
                  InkWell(
                    onTap: c.situationId == null ? null : () => _open(c.situationId!),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Icon(_changeIcon(c.kind), size: 17, color: Ui.inkSoft),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: '${c.kind.label}: ',
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                  TextSpan(text: Translations.es(c.title)),
                                  if (c.detail.isNotEmpty) TextSpan(text: ' (${c.detail})', style: TextStyle(color: Ui.inkSoft)),
                                ],
                              ),
                              style: Txt.body.copyWith(fontSize: 15),
                              maxLines: 5,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  static IconData _changeIcon(ChangeKind k) => switch (k) {
    ChangeKind.fresh => Icons.add_rounded,
    ChangeKind.up => Icons.north_east_rounded,
    ChangeKind.down => Icons.south_east_rounded,
    ChangeKind.updated => Icons.update_rounded,
    ChangeKind.over => Icons.check_rounded,
    ChangeKind.corrected => Icons.edit_outlined,
  };

  Widget _empty(TodayModel m, SituationDomain? layer) {
    final blind = layer != null && m.blind.any((c) => c.domain == layer);
    return SurfaceCard(
      child: Text(
        blind
            ? 'Esta capa va a ciegas: no sabemos si hay algo.'
            : layer != null
            ? 'No hay ninguna situación abierta en esta capa.'
            : m.partial
            ? 'No hay ninguna situación abierta en lo que vemos.'
            : 'No hay ninguna situación abierta. Una noticia suelta no abre una: hace falta que cambie lo que puede pasar.',
        style: Txt.body.copyWith(fontSize: 15),
      ),
    );
  }

  Widget _weak(TodayModel m) {
    final weak = m.board!.weak;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          expanded: _weakOpen,
          child: InkWell(
            borderRadius: BorderRadius.circular(Ui.rInner),
            onTap: () => setState(() => _weakOpen = !_weakOpen),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Señales débiles (${weak.length})', style: Txt.label.copyWith(fontSize: 15)),
                  ),
                  Icon(_weakOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: Ui.ink),
                ],
              ),
            ),
          ),
        ),
        if (_weakOpen) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
            child: Text(
              'Cosas raras y sin confirmar. La mayoría quedan en nada. No avisan ni piden nada: no las reenvíes como si fueran ciertas.',
              style: Txt.body,
            ),
          ),
          for (final s in weak.take(10)) ...[
            SituationRow(situation: s, now: m.now, weak: true, onTap: () => _open(s.id)),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }
}

/// Lo que no se ve. Siempre a la vista: el silencio no es calma.
class _Blind extends StatelessWidget {
  const _Blind({required this.text, required this.all});
  final String text;
  final bool all;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(Ui.rInner),
      border: Border.all(color: Tone.amber.fg, width: 1.5),
    ),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.visibility_off_outlined, size: 20, color: Ui.ink),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  all ? 'Vigilando a ciegas en todo' : 'Vigilando a ciegas',
                  style: Txt.label.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(text, style: Txt.body),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Las capas, una al lado de otra: icono, nombre y estado con palabras.
class _Layers extends StatelessWidget {
  const _Layers({required this.layers, required this.selected, required this.onTap});
  final List<LayerState> layers;
  final SituationDomain? selected;
  final void Function(SituationDomain d) onTap;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    clipBehavior: Clip.none,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final l in layers)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: _chip(l, selected == l.domain),
          ),
      ],
    ),
  );

  Widget _chip(LayerState l, bool on) {
    final fg = on ? Ui.onInk : Ui.ink;
    return Semantics(
      button: true,
      selected: on,
      label: '${l.domain.label}: ${l.label}',
      excludeSemantics: true,
      child: Material(
        color: on ? Ui.ink : Ui.card,
        borderRadius: BorderRadius.circular(Ui.rInner),
        child: InkWell(
          key: ValueKey('capa:${l.domain.name}'),
          borderRadius: BorderRadius.circular(Ui.rInner),
          onTap: () => onTap(l.domain),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(domainLook(l.domain), size: 16, color: fg),
                    const SizedBox(width: 6),
                    Text(domainShort(l.domain), style: Txt.label.copyWith(fontSize: 14, color: fg)),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      l.blind
                          ? Icons.visibility_off_outlined
                          : l.open > 0
                          ? Icons.adjust_rounded
                          : l.known
                          ? Icons.visibility_outlined
                          : Icons.help_outline_rounded,
                      size: 14,
                      color: on
                          ? fg
                          : l.blind
                          ? Tone.amber.fg
                          : Ui.inkSoft,
                    ),
                    const SizedBox(width: 6),
                    Text(l.label, style: Txt.bodySoft.copyWith(color: on ? fg : null)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Todas las abiertas y las que se han cerrado hace poco.
class SituationsScreen extends StatelessWidget {
  const SituationsScreen({super.key, required this.board, required this.now, required this.onOpen});
  final Blackboard board;
  final DateTime Function() now;
  final void Function(String id) onOpen;

  static Future<void> open(
    BuildContext context, {
    required Blackboard board,
    required DateTime Function() now,
    required void Function(String id) onOpen,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => SituationsScreen(board: board, now: now, onOpen: onOpen)),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: const Text('Situaciones'), backgroundColor: Ui.bg),
    body: ListenableBuilder(
      listenable: board,
      builder: (context, _) {
        final b = board.latest<SituationBoard>();
        final t = now();
        final open = [for (final s in b?.situations ?? const <Situation>[]) if (!s.closed) s];
        final closed = b?.closed ?? const <Situation>[];
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            BlockTitle('Abiertas (${open.length})'),
            for (final s in open) ...[SituationRow(situation: s, now: t, onTap: () => onOpen(s.id)), const SizedBox(height: 8)],
            if (closed.isNotEmpty) const BlockTitle('Cerradas hace poco'),
            for (final s in closed) ...[
              SituationRow(situation: s, now: t, weak: true, onTap: () => onOpen(s.id)),
              const SizedBox(height: 8),
            ],
          ],
        );
      },
    ),
  );
}
