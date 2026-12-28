import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/saber/guides.dart';
import '../../core/saber/videos.dart';
import '../library/own_videos.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'situation_widgets.dart';
import 'video_screens.dart';

/// «Tus vídeos»: los que ya están en el móvil, metidos en Supervivencia.
class OwnVideosSection extends StatefulWidget {
  const OwnVideosSection({super.key, required this.topics, this.videos});
  final List<GuideTopic> topics;

  /// Para tests.
  final OwnVideos? videos;

  @override
  State<OwnVideosSection> createState() => _OwnVideosSectionState();
}

class _OwnVideosSectionState extends State<OwnVideosSection> {
  late final _own = widget.videos ?? OwnVideos.shared;
  var _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_own.load());
  }

  Future<void> _add() async {
    setState(() => _error = null);
    try {
      final path = await _own.pick();
      if (path == null || !mounted) return;
      final file = path.split('/').last;
      final dot = file.lastIndexOf('.');
      final got = await showDialog<({String title, String topic})>(
        context: context,
        builder: (_) => _NameDialog(topics: widget.topics, name: dot > 0 ? file.substring(0, dot) : file),
      );
      if (got == null || !mounted) return;
      setState(() => _busy = true);
      await _own.add(path, title: got.title, topic: got.topic);
    } on Object {
      _error = 'No se pudo copiar el vídeo. Mira si queda sitio en el móvil.';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _own,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const BlockTitle('Tus vídeos'),
        for (final v in _own.all) ...[OwnVideoTile(video: v, videos: _own), const SizedBox(height: 8)],
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Mete aquí los vídeos que ya tengas en el móvil. Se copian dentro de la app y se ven sin conexión.', style: Txt.body),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _busy ? null : () => unawaited(_add()),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(_busy ? 'Copiando…' : 'Añadir un vídeo'),
              ),
              if (_error case final e?) ...[
                const SizedBox(height: 8),
                Text(e, style: Txt.bodySoft.copyWith(color: Tone.red.fg)),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

/// Un vídeo de la persona.
class OwnVideoTile extends StatelessWidget {
  const OwnVideoTile({super.key, required this.video, required this.videos});
  final OwnVideo video;
  final OwnVideos videos;

  static SkillVideo _card(OwnVideo v) => SkillVideo(
    id: v.name,
    title: v.title,
    about: 'Lo añadiste tú.',
    topic: v.topic,
    seconds: 0,
    bytes: v.bytes,
    sha256: '',
    url: Uri(),
    licence: '',
    author: '',
    page: Uri(),
  );

  @override
  Widget build(BuildContext context) => SurfaceCard(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: LinkRow(
      icon: Icons.play_circle_fill_rounded,
      title: video.title,
      detail: videoSize(video.bytes),
      onTap: () => _open(context, video.file),
    ),
  );

  void _open(BuildContext context, File file) => unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VideoScreen(video: _card(video), file: file, onDelete: () => unawaited(videos.remove(video))),
      ),
    ),
  );
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.topics, required this.name});
  final List<GuideTopic> topics;
  final String name;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _title = TextEditingController(text: widget.name);
  late var _topic = widget.topics.first.id;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Añadir vídeo'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(controller: _title, decoration: const InputDecoration(labelText: 'Título')),
          const SizedBox(height: 16),
          Text('Tema', style: Txt.label),
          DropdownButton<String>(
            value: _topic,
            isExpanded: true,
            items: [for (final t in widget.topics) DropdownMenuItem(value: t.id, child: Text(t.title))],
            onChanged: (v) => setState(() => _topic = v ?? _topic),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
      FilledButton(
        onPressed: () {
          final t = _title.text.trim();
          Navigator.of(context).pop((title: t.isEmpty ? widget.name : t, topic: _topic));
        },
        child: const Text('Añadir'),
      ),
    ],
  );
}
