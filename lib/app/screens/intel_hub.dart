import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/imint.dart';
import '../../core/watch.dart';
import '../../core/watch_cases.dart';
import '../../core/watch_east.dart';
import '../../core/watch_sweep.dart';
import '../../core/watch_voices.dart';
import '../battery_exemption.dart';
import '../keys/keys_screen.dart';
import '../translate/languages_screen.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'imint_reports.dart';
import 'intel_map.dart';
import 'watch_brief.dart';
import 'watch_cases.dart';
import 'watch_dims.dart';
import 'watch_east.dart';
import 'watch_imint.dart';
import 'watch_sweep.dart';
import 'watch_voices.dart';
import 'world_home.dart' show openSource;

/// Entrada al centro de inteligencia desde Mundo.
class IntelHubEntry extends StatelessWidget {
  const IntelHubEntry({super.key, required this.board, required this.bus, required this.now});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) {
    final h = board.latest<SourceHealthReport>();
    final t = now();
    final ok = h?.health.values.where((x) => x.fresh(t, const Duration(hours: 24))).length ?? 0;
    return SurfaceCard(
      onTap: () => IntelHubScreen.open(context, board: board, bus: bus, now: now),
      child: Row(
        children: [
          Icon(Icons.hub_outlined, color: Tone.blue.fg),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Centro de inteligencia', style: Txt.title),
                const SizedBox(height: 2),
                Text(
                  'Flanco Este, barrido mundial, voces de todas las partes, casos y fichas de actores'
                  '${h == null ? '' : ' · $ok de ${h.health.length} fuentes al día'}',
                  style: Txt.bodySoft.copyWith(fontSize: 12),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: Ui.inkSoft),
        ],
      ),
    );
  }
}

/// El centro de inteligencia: todas sus partes en una pantalla.
class IntelHubScreen extends StatelessWidget {
  const IntelHubScreen({super.key, required this.board, required this.bus, required this.now});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  static Future<void> open(
    BuildContext context, {
    required Blackboard board,
    required EventBus bus,
    required DateTime Function() now,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => IntelHubScreen(board: board, bus: bus, now: now)),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(
      title: const Text('Centro de inteligencia'),
      backgroundColor: Ui.bg,
      actions: [
        IconButton(
          tooltip: 'Actualizar todo',
          icon: const Icon(Icons.refresh_rounded),
          onPressed: () {
            bus.publish(WatchRefresh(source: 'ui', at: now(), full: true));
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Barrido completo en marcha (lo pesado puede tardar unos minutos).')),
            );
          },
        ),
      ],
    ),
    body: ListenableBuilder(
      listenable: board,
      builder: (context, _) {
        final t = now();
        final sweep = board.latest<GlobalSweep>();
        final cases = board.latest<CasesBoard>();
        final voices = board.latest<VoicesBoard>();
        final actors = board.latest<ActorBook>();
        final quality = board.latest<QualityBoard>();
        final vigil = board.latest<WatchVigilance>()?.on ?? false;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            // Lo que más se vigila ahora: la frontera con Rusia vista desde el satélite.
            ImintCard(
              board: board.latest<ImintBoard>(),
              now: t,
              onOpen: () => ImintScreen.open(context, board: board, bus: bus, now: now),
            ),
            const SizedBox(height: Ui.gap),
            // El último informe IMINT (cada 48 h) y las zonas activas.
            ImintReportsCard(
              board: board.latest<ImintBoard>(),
              now: t,
              onOpen: () => ImintReportsScreen.open(context, board: board, bus: bus, now: now),
            ),
            const SizedBox(height: Ui.gap),
            BriefingCard(board: board, now: t),
            const SizedBox(height: Ui.gap),
            ...extraCards(board, t),
            if (sweep != null) ...[GlobalSweepCard(sweep: sweep, now: t), const SizedBox(height: Ui.gap)],
            if (cases != null) ...[CasesCard(board: cases, now: t, bus: bus), const SizedBox(height: Ui.gap)],
            if (voices != null) ...[VoicesCard(board: voices, now: t), const SizedBox(height: Ui.gap)],
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => ImintScreen.open(context, board: board, bus: bus, now: now),
                  icon: const Icon(Icons.travel_explore_rounded, size: 18),
                  label: const Text('Vigía por satélite'),
                ),
                if (actors != null)
                  OutlinedButton.icon(
                    onPressed: () => ActorBookScreen.open(context, actors),
                    icon: const Icon(Icons.groups_2_outlined, size: 18),
                    label: const Text('Fichas de actores'),
                  ),
                if (quality != null)
                  OutlinedButton.icon(
                    onPressed: () => QualityScreen.open(context, quality),
                    icon: const Icon(Icons.fact_check_outlined, size: 18),
                    label: const Text('Calidad y aciertos'),
                  ),
                OutlinedButton.icon(
                  onPressed: () => openWorldMap(context, board, now()),
                  icon: const Icon(Icons.satellite_alt_outlined, size: 18),
                  label: const Text('Ver el mundo'),
                ),
                OutlinedButton.icon(
                  onPressed: () => KeysScreen.open(context),
                  icon: const Icon(Icons.key_outlined, size: 18),
                  label: const Text('Fuentes y claves'),
                ),
                OutlinedButton.icon(
                  onPressed: () => SourcesScreen.open(context, board: board, now: now),
                  icon: const Icon(Icons.dns_outlined, size: 18),
                  label: const Text('Fuentes y su salud'),
                ),
                OutlinedButton.icon(
                  onPressed: () => LanguagesScreen.open(context, board: board, bus: bus, now: now),
                  icon: const Icon(Icons.translate_rounded, size: 18),
                  label: const Text('Idiomas y traducción'),
                ),
              ],
            ),
            const SizedBox(height: 20),
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: vigil,
                    title: Text('Modo vigilancia', style: Txt.title),
                    subtitle: Text(
                      'En una crisis: lo urgente (OCAM, fuentes oficiales, Flanco Este) cada 5 minutos en vez de cada 15. '
                      'Gasta más batería.',
                      style: Txt.bodySoft.copyWith(fontSize: 12),
                    ),
                    onChanged: (on) => bus.publish(WatchVigilance(source: 'ui', at: now(), on: on)),
                  ),
                  const Divider(),
                  const _BatteryRow(),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Todo lo hace este móvil: recoge, compara con lo normal, cruza fuentes de todos los bloques y avisa. '
              'La IA local solo pule la redacción; las probabilidades y las alertas las calcula el código, y cada '
              'frase dice por qué la creemos. Probabilidad no es certeza.',
              style: Txt.bodySoft.copyWith(fontSize: 11),
            ),
          ],
        );
      },
    ),
  );

  /// Tarjetas de las partes que se van sumando (Flanco Este, dimensiones,
  /// satélite): las rellena la integración de cada parte.
  static List<Widget> extraCards(Blackboard board, DateTime now) => [
    if (board.latest<EastFlankBoard>() case final e?) ...[EastFlankCard(board: e, now: now), const SizedBox(height: Ui.gap)],
    DimensionsSection(board: board, now: now),
    const SizedBox(height: Ui.gap),
  ];
}

class _BatteryRow extends StatefulWidget {
  const _BatteryRow();

  @override
  State<_BatteryRow> createState() => _BatteryRowState();
}

class _BatteryRowState extends State<_BatteryRow> {
  bool? _ok;

  @override
  void initState() {
    super.initState();
    BatteryExemption.granted().then((v) {
      if (mounted) setState(() => _ok = v);
    }).ignore();
  }

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(_ok == true ? Icons.battery_charging_full_rounded : Icons.battery_alert_outlined),
    title: Text('Trabajar con la pantalla apagada', style: Txt.title),
    subtitle: Text(
      _ok == true
          ? 'Android deja a Centinela trabajar sin recortes.'
          : 'Android puede retrasar los barridos para ahorrar batería. Toca para pedir que no lo haga.',
      style: Txt.bodySoft.copyWith(fontSize: 12),
    ),
    onTap: _ok == true
        ? null
        : () async {
            await BatteryExemption.request();
            await Future<void>.delayed(const Duration(seconds: 2));
            final v = await BatteryExemption.granted();
            if (mounted) setState(() => _ok = v);
          },
  );
}

/// Fuentes, su bloque, su fiabilidad y si responden.
class SourcesScreen extends StatelessWidget {
  const SourcesScreen({super.key, required this.board, required this.now});
  final Blackboard board;
  final DateTime Function() now;

  static Future<void> open(BuildContext context, {required Blackboard board, required DateTime Function() now}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SourcesScreen(board: board, now: now)));

  @override
  Widget build(BuildContext context) {
    final h = board.latest<SourceHealthReport>();
    final t = now();
    final sources = {for (final s in h?.sources ?? const <IntelSource>[]) s.id: s}.values.toList()
      ..sort((a, b) => a.bloc.index != b.bloc.index ? a.bloc.index - b.bloc.index : a.name.compareTo(b.name));
    final names = {for (final s in sources) s.id: s.name};
    return Scaffold(
      backgroundColor: Ui.bg,
      appBar: AppBar(title: const Text('Fuentes y su salud'), backgroundColor: Ui.bg),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(
            'Fiabilidad en escala Admiralty/OTAN (A totalmente fiable … F no se puede juzgar). Para una fuente oficial, '
            'mide lo fiable que es como posición oficial, no que lo que dice sea verdad. Los medios sancionados en la UE '
            'están bloqueados.',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
          const SizedBox(height: 12),
          if (h == null) Text('Aún sin datos.', style: Txt.bodySoft),
          for (final e in (h?.health.entries.toList() ?? const <MapEntry<String, SourceHealth>>[])
            ..sort((a, b) => a.key.compareTo(b.key)))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                e.value.fresh(t, const Duration(hours: 24)) ? Icons.check_circle_outline : Icons.error_outline,
                color: e.value.fresh(t, const Duration(hours: 24)) ? Tone.green.fg : Tone.amber.fg,
                size: 18,
              ),
              title: Text(names[e.key] ?? e.key, style: Txt.body.copyWith(fontSize: 13)),
              subtitle: Text(
                [
                  if (e.value.lastOk case final ok?) 'último dato: ${ok.toLocal().toString().substring(0, 16)}',
                  if (e.value.failures > 0) '${e.value.failures} fallos seguidos (${e.value.lastError ?? '?'})',
                  ?h?.notes[e.key],
                ].join(' · '),
                style: Txt.caption.copyWith(fontSize: 10),
              ),
            ),
          const SizedBox(height: 16),
          Text('CATÁLOGO', style: Txt.caption),
          for (final s in sources)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('${s.name} · ${s.bloc.label}', style: Txt.body.copyWith(fontSize: 13)),
              subtitle: Text(
                '${s.kind.label} · fiabilidad ${s.reliability.code} (${s.reliability.label.toLowerCase()}) · ${s.license}',
                style: Txt.caption.copyWith(fontSize: 10),
              ),
              onTap: () => openSource(s.url),
            ),
        ],
      ),
    );
  }
}
