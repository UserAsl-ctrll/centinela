import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/today.dart';
import '../../core/watch_cases.dart';
import '../home_slots.dart';
import '../translate/translations.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'situation_widgets.dart';
import 'watch_cases.dart';

/// Los pronósticos: abiertos, acertados, fallados, su nota y su copia de
/// seguridad. Cada uno se apunta antes de saber qué pasa.
class ForecastsScreen extends StatefulWidget {
  const ForecastsScreen({
    super.key,
    required this.board,
    required this.bus,
    this.now = DateTime.now,
    this.slots = const HomeSlots(),
  });
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  /// Guardar y recuperar la copia, si esa parte está puesta.
  final HomeSlots slots;

  static Future<void> open(
    BuildContext context, {
    required Blackboard board,
    required EventBus bus,
    DateTime Function() now = DateTime.now,
    HomeSlots slots = const HomeSlots(),
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => ForecastsScreen(board: board, bus: bus, now: now, slots: slots)),
  );

  /// Acertó si le dio más de la mitad a lo que pasó. Uno suelto dice poco: la
  /// nota los mide todos juntos.
  static bool hit(Forecast f) => (f.p >= 0.5) == f.outcome!;

  @override
  State<ForecastsScreen> createState() => _ForecastsScreenState();
}

enum _Tab {
  open('Abiertos'),
  hit('Acertados'),
  miss('Fallados');

  const _Tab(this.label);
  final String label;
}

class _ForecastsScreenState extends State<ForecastsScreen> {
  static const _page = 20;
  _Tab _tab = _Tab.open;
  int _shown = _page;
  bool _busy = false;

  Future<void> _run(Future<String> Function(BuildContext) task) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    String said;
    try {
      said = await task(context);
    } catch (_) {
      said = 'No se ha podido hacer. La copia anterior sigue como estaba.';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (said.isNotEmpty) messenger.showSnackBar(SnackBar(content: Text(said)));
  }

  void _answer(Forecast f, bool happened) =>
      widget.bus.publish(ResolveForecast(source: 'ui', at: widget.now(), id: f.id, happened: happened));

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: const Text('Pronósticos'), backgroundColor: Ui.bg),
    body: ListenableBuilder(listenable: widget.board, builder: (context, _) => _body()),
  );

  Widget _body() {
    final now = widget.now();
    final b = widget.board.latest<ForecastBook>();
    final waiting = b?.waiting(now) ?? const <Forecast>[];
    final lists = {
      _Tab.open: [
        for (final f in b?.open ?? const <Forecast>[])
          if (!now.isAfter(f.resolveBy)) f,
      ]..sort((x, y) => x.resolveBy.compareTo(y.resolveBy)),
      _Tab.hit: [for (final f in b?.scored ?? const <Forecast>[]) if (ForecastsScreen.hit(f)) f],
      _Tab.miss: [for (final f in b?.scored ?? const <Forecast>[]) if (!ForecastsScreen.hit(f)) f],
    };
    final list = lists[_tab]!;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
      children: [
        _score(b, widget.board.latest<QualityBoard>()),
        if (waiting.isNotEmpty) ...[
          const BlockTitle('¿Pasó esto?'),
          const BlockNote('La app no puede comprobarlo sola. Contesta solo si lo sabes: si no, se anula y no cuenta.'),
          const SizedBox(height: 8),
          for (final f in waiting.take(5)) _card(f.question, f.criterion, actions: _answers(f)),
        ],
        const SizedBox(height: 18),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final t in _Tab.values)
              ChoiceChip(
                key: ValueKey('pronosticos:${t.name}'),
                label: Text('${t.label} (${lists[t]!.length})'),
                selected: _tab == t,
                showCheckmark: false,
                onSelected: (_) => setState(() {
                  _tab = t;
                  _shown = _page;
                }),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (list.isEmpty)
          BlockNote(switch (_tab) {
            _Tab.open => 'Ninguno abierto ahora.',
            _Tab.hit => 'Todavía no hay ninguno acertado.',
            _Tab.miss => 'Todavía no hay ninguno fallado.',
          }),
        for (final f in list.take(_shown)) _card(f.question, _said(f, now)),
        if (list.length > _shown)
          TextButton(onPressed: () => setState(() => _shown += _page), child: const Text('Ver más')),
        ..._backup(),
      ],
    );
  }

  static String _day(DateTime t) {
    final l = t.toLocal();
    return '${l.day}/${l.month}/${l.year}';
  }

  static String _said(Forecast f, DateTime now) {
    final said = f.calibrated ? 'Decimos ${SituationText.percent(f.p)}' : 'Decimos «${(f.word ?? 'sin cifra').toLowerCase()}», sin cifra';
    return f.outcome == null
        ? '$said. Se sabrá el ${_day(f.resolveBy)}.'
        : 'Dijimos ${SituationText.percent(f.p)} y ${f.outcome! ? 'pasó' : 'no pasó'}'
              '${f.resolvedAt == null ? '' : ', ${SituationText.ago(f.resolvedAt!, now)}'}.';
  }

  Widget _score(ForecastBook? b, QualityBoard? q) {
    if (b == null || b.all.isEmpty) {
      return SheetCard('La nota', [
        Text(
          'Todavía no se ha apuntado ninguno. Salen solos cuando hay una pregunta que se pueda comprobar.',
          style: Txt.body.copyWith(fontSize: 15),
        ),
      ]);
    }
    return SheetCard('La nota', [
      Text(b.enough ? 'Cómo vamos' : 'Aún sin nota', style: Txt.title.copyWith(fontSize: 18)),
      const SizedBox(height: 8),
      Text(b.status, style: Txt.body.copyWith(fontSize: 15)),
      if (b.enough)
        for (final c in b.calibration.where((c) => c.enough))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: PointRow(
              'Cuando dijimos entre ${(c.low * 100).round()} y ${(c.high * 100).round()} %, '
              'pasó el ${(c.frequency * 100).round()} % de las veces (${c.n} casos).',
            ),
          ),
      const SizedBox(height: 8),
      Text(
        'Acertado es darle más de la mitad a lo que luego pasó. Uno suelto dice poco; la nota los mide todos juntos. '
        'Muchos son preguntas fijas sobre cosas frecuentes, como terremotos: acertar en esas no demuestra que '
        'acertemos en las raras.',
        style: Txt.bodySoft,
      ),
      if (q != null) ...[
        if (q.useful + q.noise + q.late > 0) ...[
          const SizedBox(height: 8),
          Text('Tus notas de este mes: ${q.useful} útiles, ${q.noise} ruido, ${q.late} tarde.', style: Txt.body),
        ],
        TextButton(onPressed: () => QualityScreen.open(context, q), child: const Text('Ver las cuentas completas')),
      ],
    ]);
  }

  /// «No lo sé» no hace falta: sin respuesta se anula solo.
  Widget _answers(Forecast f) => Wrap(
    spacing: 8,
    children: [
      OutlinedButton(onPressed: () => _answer(f, true), child: const Text('Sí, pasó')),
      OutlinedButton(onPressed: () => _answer(f, false), child: const Text('No pasó')),
    ],
  );

  Widget _card(String question, String text, {Widget? actions}) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: SizedBox(
      width: double.infinity,
      child: SurfaceCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(Translations.es(question), style: Txt.body.copyWith(fontSize: 15)),
            const SizedBox(height: 4),
            Text(text, style: Txt.bodySoft),
            if (actions != null) ...[const SizedBox(height: 8), actions],
          ],
        ),
      ),
    ),
  );

  List<Widget> _backup() {
    final save = widget.slots.saveBackup, restore = widget.slots.restoreBackup;
    if (save == null && restore == null) return const [];
    return [
      const BlockTitle('Copia de seguridad'),
      SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Un archivo con todos los pronósticos. Guárdalo fuera del móvil: si lo cambias o borras la app, se recupera.',
              style: Txt.body.copyWith(fontSize: 15),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (save != null)
                  FilledButton(onPressed: _busy ? null : () => _run(save), child: const Text('Guardar copia')),
                if (restore != null)
                  OutlinedButton(onPressed: _busy ? null : () => _run(restore), child: const Text('Recuperar copia')),
              ],
            ),
          ],
        ),
      ),
    ];
  }
}
