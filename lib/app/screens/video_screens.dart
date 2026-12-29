import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../core/saber/guides.dart';
import '../../core/saber/videos.dart';
import '../library/downloads.dart';
import '../library/saber.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'own_videos_section.dart';
import 'situation_widgets.dart';
import 'skill_screens.dart';

extension on SkillVideo {
  OfflineItem get item =>
      OfflineItem(name: '$id.${url.path.split('.').last}', url: url, sha256: sha256, bytes: bytes);
}

/// «85 MB» o «1,2 GB».
String videoSize(int b) => b < 1 << 30 ? '${(b / (1 << 20)).round()} MB' : '${fmt1(b / (1 << 30))} GB';

/// Todos los vídeos, por temas.
class VideosScreen extends StatelessWidget {
  const VideosScreen({super.key, required this.videos, required this.topics, this.shelf});
  final List<SkillVideo> videos;
  final List<GuideTopic> topics;
  final OfflineShelf? shelf;

  @override
  Widget build(BuildContext context) {
    final s = shelf ?? OfflineShelf.shared;
    return Scaffold(
      backgroundColor: Ui.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            const SkillHeader(
              title: 'Vídeos',
              note: 'Descárgalos con wifi y se ven sin conexión, con subtítulos en español hechos por máquina.',
            ),
            ListenableBuilder(
              listenable: s,
              builder: (context, _) {
                final left = _left(s, videos);
                final have = videos.length - left.length;
                final busy = videos.any((v) => s.progress(v.item.name)?.running ?? false);
                return SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('$have de ${videos.length} en el móvil', style: Txt.title.copyWith(fontSize: 18)),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: have / videos.length,
                          minHeight: 8,
                          backgroundColor: Ui.track,
                          color: Tone.green.fg,
                        ),
                      ),
                      if (have < videos.length) ...[
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: busy ? null : () => unawaited(_all(context, s, left)),
                          icon: const Icon(Icons.download_rounded, size: 18),
                          label: Text(busy ? 'Descargando…' : 'Descargar ${have == 0 ? 'todos' : 'el resto'} · ${videoSize(_bytes(left))}'),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
            OwnVideosSection(topics: topics),
            for (final t in topics)
              if (videos.any((v) => v.topic == t.id)) ...[
                _TopicTitle(topic: t, videos: _of(t), shelf: s, onAll: () => unawaited(_all(context, s, _left(s, _of(t))))),
                for (final v in videos)
                  if (v.topic == t.id) ...[VideoTile(video: v, shelf: s), const SizedBox(height: 8)],
              ],
          ],
        ),
      ),
    );
  }

  List<SkillVideo> _of(GuideTopic t) => [
    for (final v in videos)
      if (v.topic == t.id) v,
  ];

  static List<SkillVideo> _left(OfflineShelf s, List<SkillVideo> l) => [
    for (final v in l)
      if (s.file(v.item.name) == null) v,
  ];

  static int _bytes(List<SkillVideo> l) => l.fold(0, (a, v) => a + v.bytes);

  Future<void> _all(BuildContext context, OfflineShelf s, List<SkillVideo> which) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Descargar ${which.length} vídeos'),
        content: Text('Son ${videoSize(_bytes(which))}. Hazlo con wifi y el móvil enchufado. Si se corta, sigue donde estaba.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Ahora no')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Descargar')),
        ],
      ),
    );
    if (!(ok ?? false)) return;
    // De uno en uno: el móvil y el servidor lo agradecen.
    // Uno que falle no frena a los demás; tres seguidos es que no hay red.
    var bad = 0;
    for (final v in which) {
      if (s.file(v.item.name) == null) await s.fetch(v.item);
      bad = s.progress(v.item.name)?.error == null ? 0 : bad + 1;
      if (bad == 3) return;
    }
  }
}

/// Un tema, con lo que pesa bajarlo entero.
class _TopicTitle extends StatelessWidget {
  const _TopicTitle({required this.topic, required this.videos, required this.shelf, required this.onAll});
  final GuideTopic topic;
  final List<SkillVideo> videos;
  final OfflineShelf shelf;
  final VoidCallback onAll;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: shelf,
    builder: (context, _) {
      final left = VideosScreen._left(shelf, videos);
      return BlockTitle(
        topic.title,
        trailing: left.length < 2
            ? null
            : TextButton(onPressed: onAll, child: Text('Bajar ${left.length} · ${videoSize(VideosScreen._bytes(left))}')),
      );
    },
  );
}

/// Un vídeo: qué enseña, cuánto dura y pesa, y descargar o ver.
class VideoTile extends StatefulWidget {
  const VideoTile({super.key, required this.video, this.shelf});
  final SkillVideo video;
  final OfflineShelf? shelf;

  @override
  State<VideoTile> createState() => _VideoTileState();
}

class _VideoTileState extends State<VideoTile> {
  late final OfflineShelf _shelf = widget.shelf ?? OfflineShelf.shared;

  @override
  void initState() {
    super.initState();
    unawaited(_shelf.load());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _shelf,
    builder: (context, _) {
      final v = widget.video;
      final file = _shelf.file(v.item.name);
      final p = _shelf.progress(v.item.name);
      final running = p?.running ?? false;
      final (icon, tip, go) = file != null
          ? (Icons.play_circle_fill_rounded, 'Ver', () => VideoScreen.open(context, v, file))
          : running
          ? (Icons.pause_circle_outline_rounded, 'Parar', () => _shelf.stop(v.item.name))
          : (Icons.download_for_offline_outlined, 'Descargar', () => unawaited(_shelf.fetch(v.item)));
      return SurfaceCard(
        padding: const EdgeInsets.all(12),
        onTap: go,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(Ui.rInner),
                  child: Image.asset(
                    'assets/saber/miniaturas/${v.id}.webp',
                    width: 96,
                    height: 72,
                    fit: BoxFit.cover,
                    excludeFromSemantics: true,
                    errorBuilder: (_, _, _) => Container(
                      width: 96,
                      height: 72,
                      color: Ui.track,
                      child: Icon(Icons.movie_outlined, color: Ui.inkSoft),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(v.title, style: Txt.label.copyWith(fontSize: 15, height: 1.25)),
                      const SizedBox(height: 3),
                      Text(v.about, style: Txt.bodySoft),
                      const SizedBox(height: 4),
                      Text('${v.minutes} min · ${videoSize(v.bytes)}', style: Txt.mono),
                    ],
                  ),
                ),
                IconButton(tooltip: tip, onPressed: go, icon: Icon(icon, size: 30, color: file != null ? Ui.accent : Ui.ink)),
              ],
            ),
            if (running) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(value: p!.checking ? null : p.value, minHeight: 5, backgroundColor: Ui.track, color: Ui.accent),
              ),
            ] else if (p?.error case final e?) ...[
              const SizedBox(height: 8),
              Text(e, style: Txt.bodySoft.copyWith(color: Tone.red.fg)),
            ],
          ],
        ),
      );
    },
  );
}

/// El vídeo, con subtítulos en español y lo que hoy se hace de otra manera.
class VideoScreen extends StatefulWidget {
  const VideoScreen({super.key, required this.video, required this.file, this.onDelete});
  final SkillVideo video;
  final File file;

  /// Cómo se borra, si no es de los que se descargan.
  final VoidCallback? onDelete;

  static void open(BuildContext context, SkillVideo video, File file) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => VideoScreen(video: video, file: file)));

  @override
  State<VideoScreen> createState() => _VideoScreenState();
}

class _VideoScreenState extends State<VideoScreen> {
  late final _c = VideoPlayerController.file(widget.file);
  Subtitles? _subs;
  String? _failed;
  var _wide = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      await _c.initialize();
      await _c.play();
    } on Object {
      if (mounted) setState(() => _failed = 'Este móvil no puede reproducir el vídeo. Bórralo y descárgalo otra vez.');
      return;
    }
    final s = widget.video.spoken.isEmpty ? null : await SaberAssets.subtitles(widget.video.id);
    if (mounted) setState(() => _subs = s);
  }

  @override
  void dispose() {
    unawaited(_c.dispose());
    if (_wide) unawaited(_turn(false));
    super.dispose();
  }

  Future<void> _turn(bool wide) async {
    await SystemChrome.setPreferredOrientations(
      wide ? const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight] : const [],
    );
    await SystemChrome.setEnabledSystemUIMode(wide ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
  }

  void _toggle() {
    setState(() => _wide = !_wide);
    unawaited(_turn(_wide));
  }

  Widget _player() => ValueListenableBuilder(
    valueListenable: _c,
    builder: (context, v, _) {
      if (!v.isInitialized) {
        return AspectRatio(
          aspectRatio: 4 / 3,
          child: Center(
            child: _failed == null
                ? const CircularProgressIndicator()
                : Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_failed!, style: Txt.body.copyWith(color: Colors.white), textAlign: TextAlign.center),
                  ),
          ),
        );
      }
      final line = _subs?.at(v.position.inMilliseconds);
      String clock(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Stack(
              alignment: Alignment.bottomCenter,
              children: [
                GestureDetector(
                  onTap: () => unawaited(v.isPlaying ? _c.pause() : _c.play()),
                  child: AspectRatio(aspectRatio: v.aspectRatio, child: VideoPlayer(_c)),
                ),
                if (line != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(6)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        child: Text(
                          line,
                          textAlign: TextAlign.center,
                          style: Txt.body.copyWith(color: Colors.white, fontSize: 16),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Row(
            children: [
              IconButton(
                tooltip: v.isPlaying ? 'Pausa' : 'Reproducir',
                color: Colors.white,
                icon: Icon(v.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                onPressed: () => unawaited(v.isPlaying ? _c.pause() : _c.play()),
              ),
              IconButton(
                tooltip: 'Atrás 10 segundos',
                color: Colors.white,
                icon: const Icon(Icons.replay_10_rounded),
                onPressed: () => unawaited(_c.seekTo(v.position - const Duration(seconds: 10))),
              ),
              Expanded(
                child: Slider(
                  value: v.position.inMilliseconds.clamp(0, v.duration.inMilliseconds).toDouble(),
                  max: v.duration.inMilliseconds.toDouble().clamp(1, double.infinity),
                  activeColor: Ui.accent,
                  inactiveColor: Colors.white24,
                  onChanged: (x) => unawaited(_c.seekTo(Duration(milliseconds: x.round()))),
                ),
              ),
              Text('${clock(v.position)} / ${clock(v.duration)}', style: Txt.mono.copyWith(color: Colors.white70)),
              IconButton(
                tooltip: _wide ? 'Salir de pantalla completa' : 'Pantalla completa',
                color: Colors.white,
                icon: Icon(_wide ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded),
                onPressed: _toggle,
              ),
            ],
          ),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final v = widget.video;
    if (_wide) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _toggle();
        },
        child: Scaffold(backgroundColor: Colors.black, body: Center(child: _player())),
      );
    }
    return Scaffold(
      backgroundColor: Ui.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: SkillHeader(
                title: v.title,
                note: v.about,
                trailing: IconButton(
                  tooltip: 'Borrar del móvil',
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () {
                    (widget.onDelete ?? () => unawaited(OfflineShelf.shared.remove(v.item.name)))();
                    Navigator.of(context).pop();
                  },
                ),
              ),
            ),
            ColoredBox(color: Colors.black, child: _player()),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (v.warning case final w?) ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(color: Tone.amber.bg, borderRadius: BorderRadius.circular(Ui.rCard)),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.warning_amber_rounded, color: Tone.amber.fg),
                          const SizedBox(width: 10),
                          Expanded(child: Text(w, style: Txt.body.copyWith(fontSize: 15))),
                        ],
                      ),
                    ),
                    const SizedBox(height: Ui.gap),
                  ],
                  if (v.author.isNotEmpty) Text('${v.author} · ${v.licence}', style: Txt.bodySoft),
                  if (v.spoken.isNotEmpty) Text('Hablan en ${v.language}. Subtítulos hechos por máquina.', style: Txt.bodySoft),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
