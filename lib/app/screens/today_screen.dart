import 'package:material_ui/material_ui.dart';

import '../../core/alert_prefs.dart';
import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../../core/module_host.dart';
import '../../core/situation.dart';
import '../../core/today.dart';
import '../../core/watch.dart';
import '../../core/watch_brief.dart';
import '../speaker.dart';
import '../today_visit.dart';
import '../translate/translations.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'accuracy_screen.dart';
import 'cbrn_screen.dart';
import 'emergency_card.dart';
import 'family_message_sheet.dart';
import 'health_screen.dart';
import 'press_screen.dart';
import 'quick_settings_screen.dart';
import 'situation_screen.dart';
import 'situation_widgets.dart';
import 'watch_brief.dart';

/// Pestaña «Hoy»: contesta en diez segundos «¿tengo que hacer algo?». Después,
/// qué no se ve, qué ha cambiado y las situaciones abiertas. Los titulares
/// están en «Prensa leída», no aquí.
class TodayScreen extends StatefulWidget {
  const TodayScreen({
    super.key,
    required this.host,
    this.now = DateTime.now,
    this.share = FamilyMessageSheet.systemShare,
    this.dial = EmergencyCard.dial,
  });
  final ModuleHost host;
  final DateTime Function() now;
  final ShareText share;

  /// Abre el marcador con el número puesto; no llama.
  final void Function(String number) dial;

  /// Situaciones a la vista; el resto, en «Ver todas».
  static const shown = 5;

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> with WidgetsBindingObserver {
  SituationDomain? _layer;
  bool _weakOpen = false;

  Blackboard get _board => widget.host.blackboard;
  EventBus get _bus => widget.host.bus;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    TodayVisit.load().then((_) {
      if (mounted) setState(() {});
    }).ignore();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    TodayVisit.leave(_board.latest<SituationBoard>(), widget.now()).ignore();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      TodayVisit.leave(_board.latest<SituationBoard>(), widget.now()).ignore();
    } else if (state == AppLifecycleState.resumed) {
      setState(() => TodayVisit.back(widget.now()));
    }
  }

  TodayModel _model() => TodayModel.of(
    board: _board.latest<SituationBoard>(),
    deliveries: _board.recent<AlertDelivery>(),
    prefs: _board.latest<AlertPrefs>(),
    coverage: _board.latest<CoverageBoard>()?.layers,
    seen: TodayVisit.base,
    now: widget.now(),
  );

  void _refresh() => _bus
    ..publish(WatchRefresh(source: 'ui', at: widget.now()))
    ..publish(WorldRefresh(source: 'ui', at: widget.now()));

  void _open(String id) =>
      SituationScreen.open(context, id, board: _board, bus: _bus, now: widget.now, share: widget.share, dial: widget.dial);

  void _listen(TodayModel m) {
    if (Speaker.instance.speaking.value) {
      Speaker.instance.stop();
      return;
    }
    Speaker.instance.say(m.spoken(es: Translations.es));
  }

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
  Widget build(BuildContext context) {
    final m = _model();
    final layer = _layer;
    final open = m.board?.situations.where((s) => !s.closed).toList() ?? const <Situation>[];
    final list = layer == null ? m.shown : [for (final s in open) if (s.domain == layer || s.also.contains(layer)) s];
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: () async {
          _refresh();
          await Future<void>.delayed(const Duration(seconds: 1));
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, Ui.navClearance),
          children: [
            _bar(m),
            const SizedBox(height: 18),
            _Verdict(model: m, onOpen: m.asking.isEmpty ? null : () => _open(m.asking.first.id)),
            if (m.ask == TodayAsk.act) ...[const SizedBox(height: Ui.gap), _urgentButtons(m)],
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
              for (final s in list.take(TodayScreen.shown)) ...[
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
              if (list.length > TodayScreen.shown || (layer == null && m.muted > 0))
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => SituationsScreen.open(context, board: _board, now: widget.now, onOpen: _open),
                    child: Text('Ver todas (${layer == null ? open.length : list.length})'),
                  ),
                ),
              if (m.board!.weak.isNotEmpty) ...[const SizedBox(height: 8), _weak(m)],
            ],
            if (m.ask != TodayAsk.act) ...[const BlockTitle('Los tuyos'), _familyButtons(m)],
            const BlockTitle('Más'),
            _more(m),
          ],
        ),
      ),
    );
  }

  Widget _bar(TodayModel m) => Row(
    children: [
      Expanded(
        child: Text('Hoy', style: Txt.title.copyWith(color: Ui.inkSoft)),
      ),
      if (m.board != null || m.notices.isNotEmpty) ...[
        ValueListenableBuilder(
          valueListenable: Speaker.instance.speaking,
          builder: (context, on, _) => RoundOutlineButton(
            icon: on ? Icons.stop_rounded : Icons.volume_up_outlined,
            tooltip: on ? 'Parar' : 'Escuchar',
            onPressed: () => _listen(m),
          ),
        ),
        const SizedBox(width: 8),
      ],
      RoundOutlineButton(
        icon: Icons.tune_rounded,
        tooltip: 'Ajustes rápidos',
        onPressed: () => QuickSettingsScreen.open(context, widget.host, now: widget.now),
      ),
    ],
  );

  Widget _urgentButtons(TodayModel m) {
    final number = _board.latest<EmergencyInfo>()?.contact.number ?? '112';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: () => widget.dial(number),
          icon: const Icon(Icons.call_rounded),
          label: Text('Abrir el teléfono con el $number'),
        ),
        const SizedBox(height: 4),
        Text('Solo si hay peligro para la vida. No llama hasta que tú pulses.', style: Txt.body),
        const SizedBox(height: 10),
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

  Widget _more(TodayModel m) {
    final hour = m.prefs?.briefHour ?? AlertPrefs.defaultBriefHour;
    final b = m.board;
    return SurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        children: [
          LinkRow(
            icon: Icons.wb_twilight_rounded,
            title: 'Resumen de la mañana, a las $hour:00',
            detail: b == null ? 'Todavía no hay situaciones que resumir.' : MorningText.of(b, m.now, prefs: m.prefs, es: Translations.es),
            onTap: () => _board.latest<DailyBriefing>() == null
                ? QuickSettingsScreen.open(context, widget.host, now: widget.now)
                : BriefingScreen.open(context, board: _board, now: m.now),
          ),
          LinkRow(
            icon: Icons.fact_check_outlined,
            title: '¿Acierta Centinela?',
            detail: 'Avisos y pronósticos, con sus fallos a la vista.',
            onTap: () => AccuracyScreen.open(context, board: _board, bus: _bus, now: widget.now),
          ),
          LinkRow(
            icon: Icons.newspaper_rounded,
            title: 'Prensa leída',
            detail: b == null || b.read == 0 ? 'Los titulares crudos.' : '${b.read} titulares leídos, ${b.kept} pasaron el filtro.',
            onTap: () => PressScreen.open(context, board: _board, bus: _bus, now: widget.now),
          ),
          LinkRow(
            icon: Icons.monitor_heart_outlined,
            title: 'Salud de Centinela',
            detail: 'Qué pieza funciona y cuál no.',
            onTap: () => HealthScreen.open(context, widget.host, now: widget.now),
          ),
        ],
      ),
    );
  }
}

/// La respuesta. Sin nada que hacer, es solo la frase sobre el fondo; si hay
/// que actuar, se convierte en el único bloque de color de la pantalla.
class _Verdict extends StatelessWidget {
  const _Verdict({required this.model, this.onOpen});
  final TodayModel model;
  final VoidCallback? onOpen;

  /// Quién lo dice: una orden de las autoridades no es lo mismo que nuestra lectura.
  static String _who(Situation s) => s.tier == ActionTier.official
      ? 'Aviso de las autoridades.'
      : s.kinds.contains(EvidenceKind.official)
      ? 'Hay una fuente oficial; el consejo es de Centinela.'
      : 'Lo dice Centinela, no es un aviso oficial.';

  @override
  Widget build(BuildContext context) {
    final m = model;
    final act = m.ask == TodayAsk.act;
    final prepare = m.ask == TodayAsk.prepare;
    final ink = act ? Ui.onAccent : Ui.ink;
    final head = Semantics(
      header: true,
      liveRegion: true,
      child: Text(m.headline, style: Txt.specimen.copyWith(fontSize: act ? 36 : 32, height: 1.1, color: ink)),
    );
    if (!act && !prepare) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [head, const SizedBox(height: 12), Text(m.watching, style: Txt.body.copyWith(fontSize: 15))],
        ),
      );
    }
    final s = m.asking.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Material(
          color: act ? Tone.red.fg : Tone.amber.bg,
          borderRadius: const BorderRadius.all(Radius.circular(Ui.rCard)),
          child: InkWell(
            borderRadius: const BorderRadius.all(Radius.circular(Ui.rCard)),
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.all(Ui.pad),
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    head,
                    const SizedBox(height: 14),
                    for (final (i, step) in m.steps.indexed)
                      PointRow(
                        step,
                        // Un solo paso no lleva número.
                        number: act && m.steps.length > 1 ? i + 1 : null,
                        icon: Icons.arrow_forward_rounded,
                        iconSize: 18,
                        color: ink,
                        style: Txt.body.copyWith(fontSize: 17, height: 1.35, fontWeight: FontWeight.w500, color: ink),
                      ),
                    if (s != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Por: ${Translations.es(s.title)}. ${_who(s)}',
                        style: Txt.body.copyWith(color: ink),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              'Ver por qué y qué más hacer',
                              style: Txt.label.copyWith(fontSize: 14, fontWeight: FontWeight.w600, color: ink),
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded, size: 20, color: ink),
                        ],
                      ),
                    ] else if (m.notices.isNotEmpty)
                      Text(
                        '${m.notices.first.title}. ${m.notices.first.tier == ActionTier.official ? 'Aviso de las autoridades, ' : 'Avisado '}${SituationText.ago(m.notices.first.at, m.now)}.',
                        style: Txt.body.copyWith(color: ink),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(m.watching, style: Txt.body),
        ),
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
