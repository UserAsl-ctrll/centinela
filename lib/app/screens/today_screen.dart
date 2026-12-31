import 'package:material_ui/material_ui.dart';

import '../../core/backup.dart';
import '../../core/blackboard.dart';
import '../../core/brain.dart';
import '../../core/central.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../../core/module_host.dart';
import '../../core/now.dart';
import '../../core/situation.dart';
import '../../core/today.dart';
import '../../core/watch.dart';
import '../advice_done.dart';
import '../speaker.dart';
import '../today_visit.dart';
import '../translate/translations.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'brain_card.dart';
import 'central_card.dart';
import 'day_screen.dart';
import 'emergency_card.dart';
import 'family_message_sheet.dart';
import 'now_screen.dart';
import 'situation_screen.dart';
import 'situation_widgets.dart';
import 'threat_widgets.dart';
import 'threats_screen.dart';

/// Pestaña «Hoy»: el día de un vistazo. Una frase, qué ha pasado, qué amenaza
/// y qué hacer; todo en la primera pantalla de un móvil pequeño. El resto,
/// detrás de «Ver más». Sin datos o a ciegas se dice: nunca se finge calma.
class TodayScreen extends StatefulWidget {
  const TodayScreen({
    super.key,
    required this.host,
    this.now = DateTime.now,
    this.share = FamilyMessageSheet.systemShare,
    this.dial = EmergencyCard.dial,
    this.restore,
  });
  final ModuleHost host;
  final DateTime Function() now;
  final ShareText share;

  /// Abre el marcador con el número puesto; no llama.
  final void Function(String number) dial;

  /// Recupera una copia de antes de reinstalar; dice qué ha pasado.
  final Future<String> Function(BuildContext context)? restore;

  /// Filas de cada parte: tres caben sin desplazar.
  static const rows = 3;

  /// Noticias de ahora en la portada; el resto, en «Ver las N».
  static const news = 7;

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> with WidgetsBindingObserver {
  Blackboard get _board => widget.host.blackboard;
  EventBus get _bus => widget.host.bus;

  /// Marcados en esta visita: siguen a la vista, por si hay que deshacer.
  final _justDone = <String>{};

  /// Qué clase de noticias se está mirando (null: todas).
  NowKind? _kind;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AdviceDone.load(widget.now()).ignore();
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

  void _refresh() => _bus
    ..publish(WatchRefresh(source: 'ui', at: widget.now()))
    ..publish(WorldRefresh(source: 'ui', at: widget.now()));

  void _open(String id) =>
      SituationScreen.open(context, id, board: _board, bus: _bus, now: widget.now, share: widget.share, dial: widget.dial);

  void _more() => DayScreen.open(context, widget.host, now: widget.now, share: widget.share, dial: widget.dial);

  void _listen(TodayModel m, Glance g) {
    if (Speaker.instance.speaking.value) {
      Speaker.instance.stop();
      return;
    }
    Speaker.instance.say(m.spoken(es: Translations.es, line: g.line));
  }

  void _mark(Advice a, bool done) {
    _justDone.add(a.id);
    AdviceDone.mark(a, widget.now(), done: done).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final m = todayModel(_board, widget.now());
    final g = Glance.of(m, digest: _board.latest<DayDigest>(), threats: _board.latest<ThreatBoard>());
    final brain = _board.latest<BrainState>();
    final brainOn = BrainText.on(brain?.phase);
    final act = m.ask == TodayAsk.act;
    final central = _board.latest<CentralState>();
    final served = central?.alive(widget.now()) ?? false;
    // Recién abierta, la central está llegando: aún no se ofrece otra cosa.
    final coming = central != null && central.on && central.problem == null && !served;
    final board = _board.latest<NowBoard>();
    // Si de la clase elegida ya no queda nada, se vuelve a todo.
    if (_kind != null && (board?.of(_kind).isEmpty ?? true)) _kind = null;
    final news = board?.of(_kind) ?? const <NowItem>[];
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: () async {
          _refresh();
          await Future<void>.delayed(const Duration(seconds: 1));
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          children: [
            if (act) ...[
              const SizedBox(height: 4),
              _ActNow(model: m, onOpen: m.asking.isEmpty ? null : () => _open(m.asking.first.id)),
              const SizedBox(height: Ui.gap),
              _urgentButtons(m),
            ] else
              _head(m, g),
            _status(m, brainOn ? brain : null, served ? central : null),
            if (m.blind.isNotEmpty) _blind(m),
            if (news.isNotEmpty)
              ..._now(board!, news)
            else ...[
              const _Section('Qué ha pasado'),
              if (g.happened.isEmpty) _Nothing(g.noNews),
              for (final d in g.happened.take(TodayScreen.rows))
                _HappenedRow(item: d, onTap: d.situationId == null ? _more : () => _open(d.situationId!)),
            ],
            // Con algo que hacer ya, nada que distraiga.
            // Con la central al día el análisis ya viene hecho: no hace falta
            // descargar nada para empezar.
            if (!brainOn && !act && !served && !coming) ...[
              const SizedBox(height: 8),
              BrainCard(board: _board, bus: _bus, now: widget.now),
            ],
            const _Section('Amenazas'),
            if (g.threats.isEmpty) _Nothing(g.noThreats),
            for (final t in g.threats.take(TodayScreen.rows))
              ThreatRow(
                key: ValueKey('amenaza:${t.id}'),
                threat: t,
                onTap: () => ThreatScreen.open(context, t.id, board: _board, bus: _bus, now: widget.now),
              ),
            const _Section('Qué te recomiendo'),
            _advice(g),
            if (!act && widget.restore != null && (_board.latest<BackupState>()?.offer ?? false)) ...[
              const SizedBox(height: 8),
              _RestoreCard(restore: widget.restore!),
            ],
            const SizedBox(height: 4),
            TextButton(
              key: const Key('hoy-ver-mas'),
              style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: _more,
              child: const Text('Ver más'),
            ),
          ],
        ),
      ),
    );
  }

  /// Las noticias de ahora: por clase, y cada una con su estudio detrás.
  List<Widget> _now(NowBoard b, List<NowItem> news) => [
    const _Section('Ahora mismo'),
    const SizedBox(height: 4),
    NowFilter(board: b, value: _kind, onChanged: (k) => setState(() => _kind = k)),
    const SizedBox(height: 4),
    for (final i in news.take(TodayScreen.news))
      NowRow(
        key: ValueKey('noticia:${i.id}'),
        item: i,
        now: widget.now(),
        onTap: () => NowItemScreen.open(context, i.id, board: _board, bus: _bus, now: widget.now),
      ),
    if (news.length > TodayScreen.news)
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          key: const Key('hoy-todas'),
          style: TextButton.styleFrom(minimumSize: const Size(48, 48), padding: const EdgeInsets.symmetric(horizontal: 4)),
          onPressed: () => NowScreen.open(context, board: _board, bus: _bus, kind: _kind, now: widget.now),
          child: Text('Ver las ${news.length}'),
        ),
      ),
  ];

  Widget _head(TodayModel m, Glance g) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
          child: Semantics(
            header: true,
            liveRegion: true,
            child: Text(g.line, style: Txt.headline.copyWith(fontSize: 23, height: 1.18, letterSpacing: -0.6)),
          ),
        ),
      ),
      if (m.board != null)
        ValueListenableBuilder(
          valueListenable: Speaker.instance.speaking,
          builder: (context, on, _) => IconButton(
            tooltip: on ? 'Parar' : 'Escuchar',
            onPressed: () => _listen(m, g),
            icon: Icon(on ? Icons.stop_rounded : Icons.volume_up_outlined, color: Ui.ink),
          ),
        ),
    ],
  );

  /// Cuándo se miró y, con la inteligencia activa, qué está haciendo.
  Widget _status(TodayModel m, BrainState? brain, CentralState? central) {
    final b = m.board;
    final text = [
      if (b == null)
        m.watching
      else if (m.stale)
        m.watching
      else if (central != null)
        CentralText.line(central, m.now)
      else
        'Visto ${SituationText.ago(b.at, m.now)}.',
      if (brain != null) '${BrainText.line(brain).replaceAll(RegExp(r'[.…]+$'), '')}.',
    ].join(' ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
      child: Text(text, style: Txt.bodySoft),
    );
  }

  /// Lo que no se ve, en una línea; al tocar, el detalle.
  Widget _blind(TodayModel m) {
    final all = m.blind.length == m.layers.length || m.ask == TodayAsk.blind;
    final names = [for (final c in m.blind.take(2)) domainShort(c.domain).toLowerCase()].join(' y ');
    final more = m.blind.length - 2;
    return InkWell(
      onTap: _more,
      borderRadius: BorderRadius.circular(Ui.rInner),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          children: [
            Icon(Icons.visibility_off_outlined, size: 18, color: Tone.amber.fg),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                all
                    ? 'Vigilando a ciegas en todo'
                    : 'Vigilando a ciegas en $names${more > 0 ? ' y $more más' : ''}',
                style: Txt.body.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: Ui.inkSoft),
          ],
        ),
      ),
    );
  }

  Widget _advice(Glance g) => ValueListenableBuilder(
    valueListenable: AdviceDone.marks,
    builder: (context, _, _) {
      final now = widget.now();
      final list = [
        for (final a in g.advice)
          if (_justDone.contains(a.id) || !AdviceDone.isDone(a, now)) a,
      ].take(TodayScreen.rows).toList();
      return SurfaceCard(
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: list.isEmpty ? 14 : 2),
        child: SizedBox(
          width: double.infinity,
          child: list.isEmpty
              ? Text(g.noAdvice, style: Txt.body.copyWith(fontSize: 15))
              : Column(
                  children: [
                    for (final (i, a) in list.indexed) ...[
                      if (i > 0) Divider(height: 1, color: Ui.line),
                      AdviceRow(advice: a, done: AdviceDone.isDone(a, now), onDone: (v) => _mark(a, v)),
                    ],
                  ],
                ),
        ),
      );
    },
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
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: Ui.card),
          onPressed: () => FamilyMessageSheet.show(
            context,
            board: _board,
            bus: _bus,
            now: widget.now,
            situation: m.asking.firstOrNull,
            partial: m.partial,
            share: widget.share,
          ),
          icon: const Icon(Icons.family_restroom_rounded),
          label: const Text('Avisar a mi familia'),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// Título de una parte de la portada: pequeño, que lo importante son las filas.
class _Section extends StatelessWidget {
  const _Section(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 12, 4, 3),
    child: Semantics(
      header: true,
      child: Text(text, style: Txt.label.copyWith(fontSize: 14, fontWeight: FontWeight.w600, color: Ui.inkSoft)),
    ),
  );
}

class _Nothing extends StatelessWidget {
  const _Nothing(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
    child: Text(text, style: Txt.body.copyWith(fontSize: 15)),
  );
}

/// Algo que ha pasado, en una línea, y su efecto para ti debajo.
class _HappenedRow extends StatelessWidget {
  const _HappenedRow({required this.item, required this.onTap});
  final DigestItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Ui.rInner),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
        alignment: Alignment.centerLeft,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              Translations.es(item.text),
              style: compactTitle,
              maxLines: compactLines(context),
              overflow: TextOverflow.ellipsis,
            ),
            if (item.effect.isNotEmpty)
              Text(
                Translations.es(item.effect),
                style: Txt.bodySoft.copyWith(height: 1.3),
                maxLines: compactLines(context),
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
      ),
    ),
  );
}

/// Hay que hacer algo ya: el único bloque de color de la pantalla.
class _ActNow extends StatelessWidget {
  const _ActNow({required this.model, required this.onOpen});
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
    final s = m.asking.firstOrNull;
    const ink = Ui.onAccent;
    return Material(
      color: Tone.red.fg,
      borderRadius: const BorderRadius.all(Radius.circular(Ui.rCard)),
      child: InkWell(
        borderRadius: const BorderRadius.all(Radius.circular(Ui.rCard)),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  liveRegion: true,
                  child: Text(m.headline, style: Txt.headline.copyWith(height: 1.1, color: ink)),
                ),
                const SizedBox(height: 12),
                for (final (i, step) in m.steps.indexed)
                  PointRow(
                    step,
                    // Un solo paso no lleva número.
                    number: m.steps.length > 1 ? i + 1 : null,
                    icon: Icons.arrow_forward_rounded,
                    iconSize: 18,
                    color: ink,
                    style: Txt.body.copyWith(fontSize: 17, height: 1.35, fontWeight: FontWeight.w500, color: ink),
                  ),
                if (s != null) ...[
                  const SizedBox(height: 2),
                  Text('Por: ${Translations.es(s.title)}. ${_who(s)}', style: Txt.body.copyWith(color: ink)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          'Ver por qué y qué más hacer',
                          style: Txt.label.copyWith(fontSize: 14, fontWeight: FontWeight.w600, color: ink),
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded, size: 20, color: ink),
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
    );
  }
}

/// Recién reinstalada: lo de antes se puede recuperar.
class _RestoreCard extends StatefulWidget {
  const _RestoreCard({required this.restore});
  final Future<String> Function(BuildContext context) restore;

  @override
  State<_RestoreCard> createState() => _RestoreCardState();
}

class _RestoreCardState extends State<_RestoreCard> {
  bool _busy = false;
  String? _said;

  Future<void> _go() async {
    setState(() => _busy = true);
    final line = await widget.restore(context);
    if (mounted) {
      setState(() {
        _busy = false;
        _said = line;
      });
    }
  }

  @override
  Widget build(BuildContext context) => SurfaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('¿Ya usabas Centinela?', style: Txt.label.copyWith(fontSize: 16)),
        const SizedBox(height: 4),
        Text(
          _said ?? 'Recupera tus pronósticos, contactos y ajustes. La copia está en Descargas, en la carpeta Centinela.',
          style: Txt.bodySoft,
        ),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: _busy ? null : _go, child: const Text('Recuperar copia')),
      ],
    ),
  );
}
