import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/depot.dart';
import '../../core/event_bus.dart';
import '../library/library.dart';
import '../map/map_packs.dart';
import '../offline_kit.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'situation_widgets.dart';
import 'skill_screens.dart' show SkillHeader;

/// Una descarga en una línea: cuánto lleva, a qué espera, y pararla o seguirla.
class JobRow extends StatelessWidget {
  const JobRow({super.key, required this.job, required this.depot});
  final DepotJob job;
  final Depot depot;

  /// Lo que se lee debajo de la barra.
  static String status(DepotJob j) {
    final of = j.size;
    final got = of == null
        ? Depot.sizeLabel(j.received)
        : j.received == 0
        ? Depot.sizeLabel(of)
        : '${Depot.sizeLabel(j.received)} de ${Depot.sizeLabel(of)}';
    return switch (j.state) {
      JobState.queued => 'En cola · $got',
      JobState.checking => 'Comprobando que ha llegado entera.',
      JobState.waiting => j.note ?? 'Esperando.',
      JobState.paused => 'Parada · $got',
      JobState.failed => j.note ?? 'No se pudo descargar.',
      JobState.running => [
        got,
        if (j.speed > 1024) '${_speed(j.speed)}/s',
        if (j.left case final l?) 'faltan ${Depot.timeLabel(l)}',
      ].join(' · '),
    };
  }

  static String _speed(double b) =>
      b >= 1 << 20 ? '${(b / (1 << 20)).toStringAsFixed(1).replaceAll('.', ',')} MB' : '${(b / 1024).round()} KB';

  @override
  Widget build(BuildContext context) {
    final j = job;
    final wifi = j.state == JobState.waiting && j.wait == WaitFor.wifi;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(j.title, style: Txt.label.copyWith(fontSize: 15, height: 1.3))),
              IconButton(
                tooltip: j.running ? 'Parar ${j.title}' : 'Seguir ${j.title}',
                onPressed: () => j.running ? depot.pause(j.id) : depot.resume(j.id),
                icon: Icon(j.running ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Ui.ink),
              ),
              IconButton(
                tooltip: 'Quitar ${j.title}',
                onPressed: () => unawaited(depot.drop(j.id)),
                icon: Icon(Icons.close_rounded, size: 20, color: Ui.inkSoft),
              ),
            ],
          ),
          Padding(padding: const EdgeInsets.only(right: 8), child: DownloadBar(job: j)),
          const SizedBox(height: 6),
          Text(status(j), style: Txt.bodySoft.copyWith(color: j.state == JobState.failed ? Tone.red.fg : null)),
          if (wifi)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: () => depot.resume(j.id, anyNetwork: true), child: const Text('Usar datos móviles')),
            ),
        ],
      ),
    );
  }
}

/// La barra de una descarga. Quieta si espera: una barra que se mueve sin
/// avanzar engaña.
class DownloadBar extends StatelessWidget {
  const DownloadBar({super.key, required this.job});
  final DepotJob job;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(99),
    child: LinearProgressIndicator(
      value: job.checking ? null : (job.value ?? (job.state == JobState.running ? null : 0)),
      minHeight: 6,
      backgroundColor: Ui.track,
      color: switch (job.state) {
        JobState.failed => Tone.red.fg,
        JobState.waiting || JobState.paused => Ui.inkSoft,
        _ => Ui.accent,
      },
    ),
  );
}

/// Las partes del «móvil listo», con su estado.
class KitCard extends StatelessWidget {
  const KitCard({super.key, required this.kit, this.onOpen});
  final OfflineKit kit;

  /// Con ella es la versión corta, que lleva a la pantalla.
  final VoidCallback? onOpen;

  static const _icons = {
    'ia': Icons.auto_awesome_outlined,
    'libros': Icons.menu_book_rounded,
    'videos': Icons.play_circle_outline_rounded,
    'mapa': Icons.map_outlined,
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: kit,
    builder: (context, _) {
      final parts = kit.parts;
      final short = onOpen != null;
      if (short && kit.done) {
        return SurfaceCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: LinkRow(
            icon: Icons.check_circle_outline_rounded,
            title: 'Listo para estar sin internet',
            detail: 'IA, libros, vídeos y mapa, en el móvil.',
            onTap: onOpen!,
          ),
        );
      }
      final waiting = parts.any((p) => p.step == KitStep.waiting);
      final todo = parts.any((p) => p.step == KitStep.todo);
      return SurfaceCard(
        onTap: onOpen,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(kit.done ? 'Tu móvil está listo' : 'Deja el móvil listo', style: Txt.title.copyWith(fontSize: 18))),
                Text('${kit.ready} de ${kit.total}', style: Txt.label.copyWith(fontSize: 15)),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              kit.done ? 'Todo esto funciona sin internet.' : 'Descarga una vez lo imprescindible y todo funciona sin internet.',
              style: Txt.body,
            ),
            const SizedBox(height: 8),
            for (final p in parts) _part(p, short: short),
            if (todo) ...[
              const SizedBox(height: 8),
              FilledButton.icon(
                key: const Key('kit-preparar'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                onPressed: () => unawaited(kit.prepare()),
                icon: const Icon(Icons.download_rounded, size: 19),
                label: Text(kit.missing > 0 ? 'Descargar todo · ${Depot.sizeLabel(kit.missing)}' : 'Descargar todo'),
              ),
              const SizedBox(height: 6),
              Text('Con wifi. Si se corta o cierras la app, sigue sola.', style: Txt.bodySoft),
            ] else if (waiting && !short)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: OutlinedButton(
                  onPressed: () => unawaited(kit.prepare(anyNetwork: true)),
                  child: const Text('No esperar: usar datos móviles'),
                ),
              ),
          ],
        ),
      );
    },
  );

  Widget _part(KitPart p, {required bool short}) {
    final (icon, color) = switch (p.step) {
      KitStep.ready => (Icons.check_circle_rounded, Tone.green.fg),
      KitStep.unable => (Icons.block_rounded, Ui.inkSoft),
      KitStep.waiting => (Icons.schedule_rounded, Tone.amber.fg),
      _ => (_icons[p.id]!, Ui.ink),
    };
    final detail = short && p.step == KitStep.todo ? null : (p.note ?? p.about);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(p.title, style: Txt.label.copyWith(fontSize: 15, height: 1.3))),
                    if (p.step == KitStep.going && p.value != null)
                      Text('${(p.value! * 100).floor()} %', style: Txt.mono)
                    else if (p.step == KitStep.todo && p.bytes > 0)
                      Text(Depot.sizeLabel(p.bytes), style: Txt.mono),
                  ],
                ),
                if (detail != null && !(short && p.step == KitStep.ready)) Text(detail, style: Txt.bodySoft),
                if (p.value != null) ...[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: p.value,
                      minHeight: 5,
                      backgroundColor: Ui.track,
                      color: p.step == KitStep.going ? Ui.accent : Ui.inkSoft,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Descargas: qué falta para quedarse sin internet, qué está bajando y qué hay
/// ya en el móvil.
class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key, required this.board, required this.bus, this.kit, this.depot, this.now = DateTime.now});
  final Blackboard board;
  final EventBus bus;

  /// Para tests.
  final OfflineKit? kit;
  final Depot? depot;
  final DateTime Function() now;

  static Future<void> open(BuildContext context, {required Blackboard board, required EventBus bus, DateTime Function() now = DateTime.now}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DownloadsScreen(board: board, bus: bus, now: now)));

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  late final OfflineKit _kit =
      widget.kit ?? OfflineKit(board: widget.board, bus: widget.bus, library: BookLibrary.shared, now: widget.now);
  late final Depot _depot = widget.depot ?? Depot.shared;
  int? _free;

  @override
  void initState() {
    super.initState();
    unawaited(_look());
  }

  Future<void> _look() async {
    final f = await _depot.platform.freeBytes?.call();
    if (mounted) setState(() => _free = f);
  }

  @override
  void dispose() {
    if (widget.kit == null) _kit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    body: SafeArea(
      child: ListenableBuilder(
        listenable: Listenable.merge([_kit, _depot]),
        builder: (context, _) {
          final jobs = _depot.jobs;
          final map = _kit.packs.job;
          final running = jobs.any((j) => j.running);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              const SkillHeader(title: 'Sin internet', note: 'Lo que se guarda en el móvil para que todo siga funcionando.'),
              KitCard(kit: _kit),
              if (jobs.isNotEmpty || map != null) ...[
                BlockTitle(
                  'Descargando',
                  trailing: jobs.length < 2
                      ? null
                      : TextButton(
                          onPressed: running ? _depot.pauseAll : _depot.resumeAll,
                          child: Text(running ? 'Parar todo' : 'Seguir todo'),
                        ),
                ),
                SurfaceCard(
                  padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                  child: Column(
                    children: [
                      if (map != null) _MapRow(job: map),
                      for (final j in jobs) JobRow(job: j, depot: _depot),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Puedes cerrar la app: sigue en segundo plano y te avisa al terminar.',
                  style: Txt.bodySoft,
                ),
              ],
              const BlockTitle('Lo que ocupa'),
              SurfaceCard(
                child: Column(
                  children: [
                    for (final (name, bytes) in [
                      ('Vídeos y dibujos de manuales', _kit.shelf.bytes),
                      ('Biblioteca', _kit.library.books.fold(0, (s, b) => s + b.bytes)),
                      ('Mapas', _kit.packs.bytes),
                      if (_free case final free?) ('Libre en el móvil', free),
                    ])
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          children: [
                            Expanded(child: Text(name, style: Txt.body)),
                            Text(bytes == 0 ? 'nada' : Depot.sizeLabel(bytes), style: Txt.mono),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

class _MapRow extends StatelessWidget {
  const _MapRow({required this.job});
  final MapDownload job;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: job,
    builder: (context, _) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Mapa «${job.name}»', style: Txt.label.copyWith(fontSize: 15, height: 1.3))),
              IconButton(tooltip: 'Parar el mapa', onPressed: job.stop, icon: Icon(Icons.pause_rounded, color: Ui.ink)),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(value: job.value, minHeight: 6, backgroundColor: Ui.track, color: Ui.accent),
            ),
          ),
          const SizedBox(height: 6),
          Text('${(job.value * 100).floor()} % · ${Depot.sizeLabel(job.bytes)}', style: Txt.bodySoft),
        ],
      ),
    ),
  );
}
