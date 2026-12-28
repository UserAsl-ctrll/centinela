import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../../core/news.dart';
import '../../core/translate.dart';
import '../../core/watch.dart';
import '../speaker.dart';
import '../translate/translations.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'investigate_card.dart';
import 'world_home.dart' show openSource;

String newsAgo(DateTime at, DateTime now) {
  final m = now.difference(at).inMinutes;
  if (m < 1) return 'ahora';
  if (m < 60) return 'hace $m min';
  final h = m ~/ 60;
  return h < 24 ? 'hace $h h' : 'hace ${h ~/ 24} d';
}

IconData topicIcon(NewsTopic t) => switch (t) {
  NewsTopic.war => Icons.shield_outlined,
  NewsTopic.cyber => Icons.bug_report_outlined,
  NewsTopic.disaster => Icons.warning_amber_rounded,
  NewsTopic.health => Icons.medical_services_outlined,
  NewsTopic.economy => Icons.trending_up_rounded,
  NewsTopic.politics => Icons.account_balance_outlined,
  NewsTopic.tech => Icons.memory_rounded,
  NewsTopic.other => Icons.public_rounded,
};

/// «Prensa leída»: los titulares crudos de los que salen algunas pruebas. Es
/// una pantalla secundaria a propósito: que algo salga en prensa no quiere
/// decir que te pida nada; eso lo dice «Hoy».
class PressScreen extends StatefulWidget {
  const PressScreen({super.key, required this.board, required this.bus, this.now = DateTime.now});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  static Future<void> open(
    BuildContext context, {
    required Blackboard board,
    required EventBus bus,
    DateTime Function() now = DateTime.now,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        backgroundColor: Ui.bg,
        appBar: AppBar(title: const Text('Prensa leída'), backgroundColor: Ui.bg),
        body: ListenableBuilder(
          listenable: board,
          builder: (_, _) => PressScreen(board: board, bus: bus, now: now),
        ),
      ),
    ),
  );

  @override
  State<PressScreen> createState() => _PressScreenState();
}

class _PressScreenState extends State<PressScreen> {
  NewsTopic? _topic;
  bool _homeOnly = false;

  Blackboard get _board => widget.board;
  EventBus get _bus => widget.bus;

  void _refresh() {
    _bus
      ..publish(WatchRefresh(source: 'ui', at: widget.now()))
      ..publish(WorldRefresh(source: 'ui', at: widget.now()));
  }

  void _open(NewsStory s) => StoryScreen.open(context, s.id, board: _board, bus: _bus, now: widget.now);

  String _es(String t) => _board.latest<TranslationBook>()?.render(t).text ?? t;

  /// El parte hablado: lo principal, con lo que te toca.
  void _listen(NewsBoard b) {
    if (Speaker.instance.speaking.value) {
      Speaker.instance.stop();
      return;
    }
    final top = b.stories.take(5).toList();
    Speaker.instance.say([
      'Prensa leída.',
      for (final (i, s) in top.indexed)
        '${i + 1}. ${_es(s.title)}. ${s.outlets.length > 1 ? 'Lo cuentan ${s.outlets.length} medios. ' : ''}${NewsDesk.why(s, b.home)}',
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.now();
    final b = _board.latest<NewsBoard>();
    final all = b?.stories ?? const <NewsStory>[];
    final list = [
      for (final s in all)
        if ((_topic == null || s.topic == _topic) && (!_homeOnly || s.reach == NewsReach.home)) s,
    ];
    final filtered = _topic != null || _homeOnly;
    final hero = filtered || list.isEmpty ? null : list.first;
    final rest = hero == null ? list : list.skip(1).toList();
    final near = [for (final s in all) if (s.reach == NewsReach.home) s].take(3).toList();
    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () async {
          _refresh();
          await Future<void>.delayed(const Duration(seconds: 1));
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            _header(b, t),
            const SizedBox(height: 14),
            if (all.isEmpty)
              _waiting()
            else ...[
              if (hero != null) ...[
                _Hero(story: hero, home: b!.home, now: t, onTap: () => _open(hero)),
                const SizedBox(height: Ui.gap),
                if (near.isNotEmpty && near.first.id != hero.id) ...[
                  _Near(stories: near, home: b.home, now: t, onTap: _open),
                  const SizedBox(height: Ui.gap),
                ],
              ],
              _filters(all, b!.home),
              const SizedBox(height: 10),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text('Nada de esto en las últimas 48 horas.', style: Txt.bodySoft),
                ),
              for (final s in rest.take(40)) ...[
                StoryRow(story: s, now: t, isNew: s.isNew(t), onTap: () => _open(s)),
                const SizedBox(height: 8),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _header(NewsBoard? b, DateTime t) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Titulares tal como salen, sin filtrar por importancia. Que varios medios repitan algo no lo confirma.',
              style: Txt.body,
            ),
            const SizedBox(height: 4),
            Text(
              b == null || b.stories.isEmpty ? 'Primera vuelta en marcha' : '${b.outletsOk} de ${b.outletsTotal} medios, ${newsAgo(b.at, t)}',
              style: Txt.bodySoft,
            ),
          ],
        ),
      ),
      if (b != null && b.stories.isNotEmpty) ...[
        const SizedBox(width: 8),
        ValueListenableBuilder(
          valueListenable: Speaker.instance.speaking,
          builder: (context, on, _) => RoundOutlineButton(
            icon: on ? Icons.stop_rounded : Icons.volume_up_outlined,
            tooltip: on ? 'Parar' : 'Escuchar los titulares',
            onPressed: () => _listen(b),
          ),
        ),
      ],
    ],
  );

  Widget _waiting() => SurfaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Leyendo los medios', style: Txt.title),
        const SizedBox(height: 6),
        Text(
          'Lo primero sale en menos de un minuto. Si no llega nada, mira en Salud de Centinela qué está fallando.',
          style: Txt.bodySoft,
        ),
      ],
    ),
  );

  void _filter(NewsTopic? topic, {bool home = false}) => setState(() {
    _topic = topic;
    _homeOnly = home;
  });

  Widget _filters(List<NewsStory> all, String home) {
    final topics = [
      for (final t in NewsTopic.values)
        if (t != NewsTopic.other && all.any((s) => s.topic == t)) t,
    ];
    Widget chip(String label, bool on, VoidCallback tap) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: on ? Ui.ink : Ui.card,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: tap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Text(label, style: Txt.label.copyWith(fontSize: 13, color: on ? Ui.onInk : Ui.ink)),
          ),
        ),
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          chip('Todo', _topic == null && !_homeOnly, () => _filter(null)),
          chip(home, _homeOnly, () => _filter(null, home: true)),
          for (final t in topics) chip(t.label, _topic == t, () => _filter(t)),
        ],
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.story, required this.home, required this.now, required this.onTap});
  final NewsStory story;
  final String home;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = story.severe ? Tone.red : Tone.blue;
    return SurfaceCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: TagPill(icon: topicIcon(story.topic), label: story.topic.label, tone: tone),
            trailing: newsAgo(story.lastAt, now),
          ),
          const SizedBox(height: 12),
          TrText(story.title, style: Txt.headline.copyWith(fontSize: 25), maxLines: 5, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 12),
          OutletBar(story: story),
          const SizedBox(height: 14),
          _Answer('Qué te toca', NewsDesk.why(story, home)),
          const SizedBox(height: 8),
          _Answer('Qué hacer', NewsDesk.action(story)),
        ],
      ),
    );
  }
}

class _Answer extends StatelessWidget {
  const _Answer(this.head, this.text);
  final String head;
  final String text;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        TextSpan(text: '$head  ', style: Txt.label.copyWith(fontSize: 13)),
        TextSpan(text: text, style: Txt.bodySoft.copyWith(fontSize: 13)),
      ],
    ),
  );
}

/// Cuántos medios lo cuentan y de qué parte del mundo.
class OutletBar extends StatelessWidget {
  const OutletBar({super.key, required this.story});
  final NewsStory story;

  static Color _color(Bloc b) => switch (b) {
    Bloc.euNato => Tone.blue.fg,
    Bloc.us => Tone.violet.fg,
    Bloc.arab => Tone.green.fg,
    Bloc.china => Tone.red.fg,
    Bloc.india => Tone.amber.fg,
    _ => Ui.inkSoft,
  };

  @override
  Widget build(BuildContext context) {
    final seen = <String, Bloc>{for (final r in story.refs) r.outlet: r.bloc};
    final n = seen.length;
    return Row(
      children: [
        for (final b in seen.values.take(10))
          Container(
            width: 14,
            height: 6,
            margin: const EdgeInsets.only(right: 3),
            decoration: BoxDecoration(color: _color(b), borderRadius: BorderRadius.circular(3)),
          ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            n == 1 ? 'Solo ${seen.keys.first}' : '$n medios: ${seen.keys.take(3).join(', ')}${n > 3 ? '…' : ''}',
            style: Txt.bodySoft.copyWith(fontSize: 12),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _Near extends StatelessWidget {
  const _Near({required this.stories, required this.home, required this.now, required this.onTap});
  final List<NewsStory> stories;
  final String home;
  final DateTime now;
  final void Function(NewsStory s) onTap;

  @override
  Widget build(BuildContext context) => SurfaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CardHeader(tag: TagPill(icon: Icons.home_outlined, label: 'Donde vives: $home', tone: Tone.green)),
        for (final s in stories)
          InkWell(
            onTap: () => onTap(s),
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TrText(s.title, style: Txt.body, maxLines: 3, overflow: TextOverflow.ellipsis),
                  ),
                  const SizedBox(width: 10),
                  Text(newsAgo(s.lastAt, now), style: Txt.bodySoft.copyWith(fontSize: 12)),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

class StoryRow extends StatelessWidget {
  const StoryRow({super.key, required this.story, required this.now, required this.onTap, this.isNew = false});
  final NewsStory story;
  final DateTime now;
  final bool isNew;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SurfaceCard(
    onTap: onTap,
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(topicIcon(story.topic), size: 15, color: story.severe ? Tone.red.fg : Ui.inkSoft),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                [
                  story.topic.label,
                  if (story.reach != NewsReach.world) story.reach.label,
                  if (story.growing(now)) 'va a más',
                ].join(' · '),
                style: Txt.bodySoft.copyWith(fontSize: 12),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (isNew) ...[
              Text('Nuevo', style: Txt.label.copyWith(fontSize: 12, color: Tone.blue.fg)),
              const SizedBox(width: 8),
            ],
            Text(newsAgo(story.lastAt, now), style: Txt.bodySoft.copyWith(fontSize: 12)),
          ],
        ),
        const SizedBox(height: 8),
        TrText(story.title, style: Txt.label.copyWith(fontSize: 16, height: 1.3), maxLines: 4, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 10),
        OutletBar(story: story),
      ],
    ),
  );
}

/// Un suceso entero: qué te toca, qué dice la IA y cómo lo cuenta cada medio.
class StoryScreen extends StatefulWidget {
  const StoryScreen({super.key, required this.id, required this.board, required this.bus, this.now = DateTime.now});
  final String id;
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  static Future<void> open(
    BuildContext context,
    String id, {
    required Blackboard board,
    required EventBus bus,
    DateTime Function() now = DateTime.now,
  }) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => StoryScreen(id: id, board: board, bus: bus, now: now)));

  @override
  State<StoryScreen> createState() => _StoryScreenState();
}

class _StoryScreenState extends State<StoryScreen> {
  NewsStory? _last;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: const Text('Suceso'), backgroundColor: Ui.bg),
    body: ListenableBuilder(
      listenable: widget.board,
      builder: (context, _) {
        final b = widget.board.latest<NewsBoard>();
        final s = _last = b?.story(widget.id) ?? _last;
        if (s == null) return Center(child: Text('Este suceso ya no está en la lista.', style: Txt.bodySoft));
        final t = widget.now();
        final home = b?.home ?? '';
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
          children: [
            TrText(s.title, style: Txt.headline.copyWith(fontSize: 26)),
            const SizedBox(height: 10),
            OutletBar(story: s),
            const SizedBox(height: 16),
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Answer('Qué te toca', NewsDesk.why(s, home)),
                  const SizedBox(height: 10),
                  _Answer('Qué hacer', NewsDesk.action(s)),
                ],
              ),
            ),
            const SizedBox(height: Ui.gap),
            InvestigateCard(
              board: widget.board,
              bus: widget.bus,
              now: widget.now,
              ids: {for (final r in s.refs) r.id},
              storyId: s.id,
            ),
            const SizedBox(height: 20),
            Text('Cómo lo cuenta cada medio', style: Txt.title),
            Text(
              'Primera noticia ${newsAgo(s.firstAt, t)}. Que varios medios lo repitan no prueba que sea verdad: pueden citar la misma fuente.',
              style: Txt.bodySoft.copyWith(fontSize: 12),
            ),
            const SizedBox(height: 10),
            for (final r in s.refs) ...[
              SurfaceCard(
                onTap: r.url == null ? null : () => openSource(r.url!),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text('${r.outlet} · ${r.bloc.label}', style: Txt.bodySoft.copyWith(fontSize: 12))),
                        Text(newsAgo(r.at, t), style: Txt.bodySoft.copyWith(fontSize: 12)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    TrText(r.title, style: Txt.label),
                    if (r.summary.length > 20) ...[
                      const SizedBox(height: 6),
                      TrText(r.summary, style: Txt.bodySoft.copyWith(fontSize: 13)),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ],
        );
      },
    ),
  );
}
