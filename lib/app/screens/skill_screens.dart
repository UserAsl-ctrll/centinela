import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/plants.dart' show fold;
import '../../core/saber/guides.dart';
import '../../core/saber/videos.dart';
import '../library/own_videos.dart';
import '../library/saber.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'manual_screen.dart';
import 'own_videos_section.dart';
import 'situation_widgets.dart';
import 'video_screens.dart';

/// Icono de cada tema de Supervivencia.
IconData skillIcon(String topic) => switch (topic) {
  'salud' => Icons.medical_services_outlined,
  'agua' => Icons.water_drop_outlined,
  'fuego' => Icons.local_fire_department_outlined,
  'refugio' => Icons.cabin_outlined,
  'frio' => Icons.ac_unit_rounded,
  'comida' => Icons.set_meal_outlined,
  'conservar' => Icons.kitchen_outlined,
  'huerto' => Icons.grass_rounded,
  'animales' => Icons.egg_outlined,
  'casa' => Icons.home_outlined,
  'higiene' => Icons.soap_outlined,
  'orientacion' => Icons.explore_outlined,
  'senales' => Icons.flare_outlined,
  'campamento' => Icons.handyman_outlined,
  'cuerdas' => Icons.all_inclusive_rounded,
  'hierbas' => Icons.spa_outlined,
  'construir' => Icons.foundation_outlined,
  'trampas' => Icons.phishing_rounded,
  'nuclear' => Icons.warning_amber_rounded,
  _ => Icons.menu_book_outlined,
};

/// Cabecera de pantalla de Supervivencia: volver y título grande.
class SkillHeader extends StatelessWidget {
  const SkillHeader({super.key, required this.title, this.note, this.trailing});
  final String title;
  final String? note;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          RoundOutlineButton(
            icon: Icons.arrow_back_rounded,
            tooltip: 'Volver',
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const Spacer(),
          ?trailing,
        ],
      ),
      const SizedBox(height: 14),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Semantics(header: true, child: Text(title, style: Txt.headline)),
      ),
      if (note case final n?)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
          child: Text(n, style: Txt.body.copyWith(color: Ui.inkSoft)),
        ),
      const SizedBox(height: 14),
    ],
  );
}

/// Las guías de un tema, y sus vídeos.
class SkillTopicScreen extends StatelessWidget {
  const SkillTopicScreen({super.key, required this.topic, required this.book, this.videos = const []});
  final GuideTopic topic;
  final GuideBook book;
  final List<SkillVideo> videos;

  static void open(BuildContext context, GuideTopic topic, GuideBook book, List<SkillVideo> videos) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => SkillTopicScreen(topic: topic, book: book, videos: videos)),
      );

  @override
  Widget build(BuildContext context) {
    final mine = [
      for (final v in videos)
        if (v.topic == topic.id) v,
    ];
    return Scaffold(
      backgroundColor: Ui.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            SkillHeader(title: topic.title, note: topic.about),
            GuideList(guides: book.of(topic.id), book: book),
            if (mine.isNotEmpty) ...[
              const BlockTitle('Vídeos'),
              for (final v in mine) ...[VideoTile(video: v), const SizedBox(height: 8)],
            ],
            ListenableBuilder(
              listenable: OwnVideos.shared,
              builder: (context, _) => Column(
                children: [
                  for (final v in OwnVideos.shared.of(topic.id))
                    Padding(padding: const EdgeInsets.only(top: 8), child: OwnVideoTile(video: v, videos: OwnVideos.shared)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lista de guías, una por fila.
class GuideList extends StatelessWidget {
  const GuideList({super.key, required this.guides, required this.book});
  final List<Guide> guides;
  final GuideBook book;

  @override
  Widget build(BuildContext context) => SurfaceCard(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: Column(
      children: [
        for (final g in guides)
          LinkRow(
            icon: skillIcon(g.topic),
            title: g.title,
            detail: g.when,
            onTap: () => SkillGuideScreen.open(context, g, book),
          ),
      ],
    ),
  );
}

/// Todas las guías, con un filtro que busca mientras se escribe.
class AllGuidesScreen extends StatefulWidget {
  const AllGuidesScreen({super.key, required this.book});
  final GuideBook book;

  @override
  State<AllGuidesScreen> createState() => _AllGuidesScreenState();
}

class _AllGuidesScreenState extends State<AllGuidesScreen> {
  var _q = '';

  @override
  Widget build(BuildContext context) {
    final q = fold(_q.trim());
    bool hit(Guide g) => q.isEmpty || fold('${g.title} ${g.when} ${g.words.join(' ')}').contains(q);
    return Scaffold(
      backgroundColor: Ui.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            SkillHeader(title: 'Todas las guías', note: '${widget.book.guides.length}, revisadas el ${_day(widget.book.reviewed)}.'),
            TextField(
              onChanged: (v) => setState(() => _q = v),
              style: Txt.body.copyWith(fontSize: 15),
              decoration: InputDecoration(
                hintText: 'Filtrar',
                filled: true,
                fillColor: Ui.card,
                prefixIcon: const Icon(Icons.search_rounded),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(Ui.rInner), borderSide: BorderSide.none),
              ),
            ),
            for (final t in widget.book.topics)
              if ([
                    for (final g in widget.book.of(t.id))
                      if (hit(g)) g,
                  ]
                  case final l when l.isNotEmpty) ...[
                BlockTitle(t.title),
                GuideList(guides: l, book: widget.book),
              ],
          ],
        ),
      ),
    );
  }

  static String _day(String iso) => iso.split('-').reversed.join('/');
}

/// Una guía: lo que puede hacer daño, lo que necesitas y los pasos en orden.
class SkillGuideScreen extends StatelessWidget {
  const SkillGuideScreen({super.key, required this.guide, required this.book, this.videos});
  final Guide guide;
  final GuideBook book;

  /// Para tests; si no, los de la app.
  final Future<List<SkillVideo>>? videos;

  static void open(BuildContext context, Guide guide, GuideBook book) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SkillGuideScreen(guide: guide, book: book)));

  @override
  Widget build(BuildContext context) {
    final g = guide;
    final see = [for (final id in g.see) ?book[id]];
    return Scaffold(
      backgroundColor: Ui.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            SkillHeader(title: g.title, note: g.when),
            if (g.avoid.isNotEmpty) ...[
              SkillPanel(
                icon: Icons.warning_amber_rounded,
                title: 'Cuidado',
                tone: Tone.red,
                child: Column(
                  children: [for (final a in g.avoid) PointRow(a, icon: Icons.circle, iconSize: 6, color: Tone.red.fg)],
                ),
              ),
              const SizedBox(height: Ui.gap),
            ],
            if (g.needs.isNotEmpty) ...[
              SkillPanel(
                icon: Icons.backpack_outlined,
                title: 'Necesitas',
                child: Column(
                  children: [
                    for (final n in g.needs) PointRow(n, icon: Icons.check_rounded, iconSize: 16, color: Tone.green.fg),
                  ],
                ),
              ),
              const SizedBox(height: Ui.gap),
            ],
            SkillPanel(
              icon: Icons.format_list_numbered_rounded,
              title: 'Pasos',
              child: Column(children: [for (final (i, s) in g.steps.indexed) SkillStep(number: i + 1, text: s)]),
            ),
            if (g.videos.isNotEmpty)
              FutureBuilder<List<SkillVideo>>(
                future: videos ?? SaberAssets.videos(),
                builder: (context, snap) => Column(
                  children: [
                    for (final v in snap.data ?? const <SkillVideo>[])
                      if (g.videos.contains(v.id))
                        Padding(padding: const EdgeInsets.only(top: Ui.gap), child: VideoTile(video: v)),
                  ],
                ),
              ),
            if (g.tips.isNotEmpty) ...[
              const SizedBox(height: Ui.gap),
              SkillPanel(
                icon: Icons.lightbulb_outline_rounded,
                title: 'Trucos',
                child: Column(children: [for (final t in g.tips) PointRow(t, color: Ui.inkSoft)]),
              ),
            ],
            if (see.isNotEmpty) ...[const BlockTitle('Relacionado'), GuideList(guides: see, book: book)],
            const BlockTitle('De dónde sale'),
            SurfaceCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Column(children: [for (final s in g.sources) SourceRow(source: s)]),
            ),
          ],
        ),
      ),
    );
  }
}

/// Una fuente: abre el manual por su página o la web.
class SourceRow extends StatelessWidget {
  const SourceRow({super.key, required this.source});
  final GuideSource source;

  @override
  Widget build(BuildContext context) {
    final s = source;
    final go = switch (s) {
      GuideSource(manual: final id?, :final page, :final pdf) => () => ManualScreen.open(context, id, page: page, pdf: pdf),
      GuideSource(url: final u?) => () => unawaited(launchUrl(u, mode: LaunchMode.externalApplication)),
      _ => null,
    };
    return InkWell(
      onTap: go,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            Icon(
              s.manual != null
                  ? Icons.menu_book_rounded
                  : s.url != null
                  ? Icons.public_rounded
                  : Icons.info_outline_rounded,
              size: 17,
              color: Ui.inkSoft,
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(s.label, style: Txt.body)),
            if (go != null) Icon(Icons.chevron_right_rounded, size: 18, color: Ui.inkSoft),
          ],
        ),
      ),
    );
  }
}

/// Un apartado de una guía, con su icono y su color.
class SkillPanel extends StatelessWidget {
  const SkillPanel({super.key, required this.icon, required this.title, required this.child, this.tone});
  final IconData icon;
  final String title;
  final Widget child;
  final Tone? tone;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: tone?.bg ?? Ui.card,
      borderRadius: const BorderRadius.all(Radius.circular(Ui.rCard)),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 19, color: tone?.fg ?? Ui.ink),
              const SizedBox(width: 9),
              Expanded(child: Text(title, style: Txt.title.copyWith(fontSize: 17))),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    ),
  );
}

/// Un paso, con su número.
class SkillStep extends StatelessWidget {
  const SkillStep({super.key, required this.number, required this.text});
  final int number;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: Ui.ink, shape: BoxShape.circle),
          child: Text(
            '$number',
            style: Txt.label.copyWith(color: Ui.onInk, fontWeight: FontWeight.w600),
            textScaler: TextScaler.noScaling,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(text, style: Txt.body.copyWith(fontSize: 16, height: 1.45)),
          ),
        ),
      ],
    ),
  );
}
