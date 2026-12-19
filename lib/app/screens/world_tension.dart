import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/personal.dart';
import '../../core/tension.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'world_home.dart' show openSource;
import 'world_screen.dart' show fmtAgo;

Tone tensionTone(int level) => switch (level) {
  >= 4 => Tone.red,
  3 => Tone.red,
  2 => Tone.amber,
  1 => Tone.blue,
  _ => Tone.green,
};

const _weekday = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];
const _weekdayLong = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];
const _month = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
String _day(DateTime d) => '${_weekdayLong[d.weekday - 1]} ${d.day} ${_month[d.month - 1]}';

/// Peldaños de la escalera, con el actual marcado.
class _Ladder extends StatelessWidget {
  const _Ladder({required this.stage, this.big = false});
  final TensionStage stage;
  final bool big;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final s in TensionStage.values)
        Expanded(
          child: Container(
            height: big ? 8 : 6,
            margin: const EdgeInsets.only(right: 3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(3),
              color: s.index <= stage.index ? tensionTone((s.index * 4 / 5).round()).fg : Ui.line,
            ),
          ),
        ),
    ],
  );
}

/// Los próximos siete días, de un vistazo.
class _Week extends StatelessWidget {
  const _Week({required this.days});
  final List<TensionDay> days;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final d in days)
        Expanded(
          child: Column(
            children: [
              Text(_weekday[d.day.weekday - 1], style: Txt.caption.copyWith(fontSize: 10)),
              const SizedBox(height: 3),
              Container(
                height: 22,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: tensionTone(d.risk).bg, borderRadius: BorderRadius.circular(6)),
                child: Text('${d.day.day}', style: Txt.label.copyWith(fontSize: 11, color: tensionTone(d.risk).fg)),
              ),
            ],
          ),
        ),
    ],
  );
}

/// Tarjeta de tensión social: nivel, peldaño de la escalera, la semana y
/// los factores que más pesan.
class TensionCard extends StatelessWidget {
  const TensionCard({super.key, required this.report, required this.board, required this.bus, required this.now});
  final TensionReport report;
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) {
    final r = report;
    final tone = tensionTone(r.level);
    return SurfaceCard(
      onTap: () => TensionSheet.show(context, r, board, bus, now),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: TagPill(icon: Icons.groups_2_outlined, label: 'Tensión social', tone: tone),
            trailing: r.levelLabel.toUpperCase(),
          ),
          const SizedBox(height: 8),
          Text(r.headline, style: Txt.label.copyWith(fontSize: 16)),
          const SizedBox(height: 4),
          Text('${r.stage.label}: ${r.stage.description}', style: Txt.bodySoft.copyWith(fontSize: 12)),
          const SizedBox(height: 10),
          _Ladder(stage: r.stage),
          const SizedBox(height: 12),
          _Week(days: r.days),
          const SizedBox(height: 10),
          for (final f in r.factors.where((f) => f.score > 0.15).take(2))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('${f.label}: ${f.detail}', style: Txt.body.copyWith(fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          if (r.advice.isNotEmpty) Text(r.advice.first, style: Txt.body.copyWith(fontSize: 12, color: tone.fg)),
          const SizedBox(height: 6),
          Text('Ver el análisis completo', style: Txt.label.copyWith(fontSize: 12, color: Tone.blue.fg)),
        ],
      ),
    );
  }
}

/// El análisis completo: escalera, factores con su teoría, calendario,
/// sitios, lo que se dice, antecedentes y tus vigías.
class TensionSheet extends StatelessWidget {
  const TensionSheet({super.key, required this.report, required this.board, required this.bus, required this.now});
  final TensionReport report;
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  static Future<void> show(BuildContext context, TensionReport r, Blackboard board, EventBus bus, DateTime Function() now) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Ui.bg,
        builder: (_) => TensionSheet(report: r, board: board, bus: bus, now: now),
      );

  Widget _section(String title) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Text(title, style: Txt.caption),
  );

  @override
  Widget build(BuildContext context) {
    final r = report;
    final t = now();
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          Text('Tensión social · ${r.countryName}', style: Txt.headline.copyWith(fontSize: 22)),
          const SizedBox(height: 6),
          Text(
            'Medida con datos de grupo: cuánto se convoca y se habla de choques en redes abiertas, los avisos del tren, '
            'el nivel de amenaza oficial, el tiempo y la prensa. No sigue a ninguna persona. Es orientativo: '
            'la mayoría de las protestas son pacíficas.',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
          _section('EN QUÉ PELDAÑO ESTAMOS'),
          _Ladder(stage: r.stage, big: true),
          const SizedBox(height: 8),
          for (final s in TensionStage.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '${s == r.stage ? '▶ ' : ''}${s.label}: ${s.description}',
                style: (s == r.stage ? Txt.label : Txt.bodySoft).copyWith(fontSize: 12),
              ),
            ),
          _section('LOS PRÓXIMOS SIETE DÍAS'),
          for (final d in r.days)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 120, child: Text(_day(d.day), style: Txt.body.copyWith(fontSize: 13))),
                  TagPill(icon: Icons.circle, label: d.label, tone: tensionTone(d.risk)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(d.why.join(' · '), style: Txt.bodySoft.copyWith(fontSize: 12))),
                ],
              ),
            ),
          if (r.advice.isNotEmpty) ...[
            _section('QUÉ HACER'),
            for (final a in r.advice) Text('• $a', style: Txt.body.copyWith(fontSize: 13)),
          ],
          _section('POR QUÉ: LOS FACTORES Y SU TEORÍA'),
          for (final f in r.factors)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(f.label, style: Txt.label)),
                        Text('${(f.score * 100).round()} %', style: Txt.caption.copyWith(color: tensionTone((f.score * 4).round()).fg)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: f.score,
                        minHeight: 5,
                        backgroundColor: Ui.line,
                        color: tensionTone((f.score * 4).round()).fg,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(f.detail, style: Txt.body.copyWith(fontSize: 13)),
                    const SizedBox(height: 6),
                    Text(f.theory, style: Txt.bodySoft.copyWith(fontSize: 12)),
                    for (final s in f.sources.where((s) => s.url != null).take(3))
                      TextButton(
                        style: TextButton.styleFrom(padding: EdgeInsets.zero, alignment: Alignment.centerLeft),
                        onPressed: () => openSource(s.url!),
                        child: Text('${s.name}${s.at == null ? '' : ' · ${fmtAgo(s.at!, t)}'}', style: Txt.label.copyWith(fontSize: 12)),
                      ),
                  ],
                ),
              ),
            ),
          if (r.dates.isNotEmpty) ...[
            _section('FECHAS ANUNCIADAS Y DE RIESGO'),
            for (final d in r.dates.take(8))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '${_day(d.day)}: ${d.what} (${d.origin.toLowerCase()}${d.mentions > 1 ? ', ${d.mentions} menciones' : ''})',
                  style: Txt.body.copyWith(fontSize: 13),
                ),
              ),
          ],
          if (r.places.isNotEmpty) ...[
            _section('SITIOS QUE MÁS SE MENCIONAN HOY'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final e in r.places.entries.take(6))
                  TagPill(icon: Icons.place_outlined, label: '${e.key} · ${e.value}', tone: Tone.amber),
              ],
            ),
          ],
          if (r.threatLevel != null) ...[
            _section('NIVEL DE AMENAZA OFICIAL'),
            Text(
              'OCAM: nivel ${r.threatLevel} de 4. Con 3 o más hay más policía y militares en estaciones y sitios '
              'concurridos, y más controles en grandes actos.',
              style: Txt.body.copyWith(fontSize: 13),
            ),
          ],
          if (r.precedents.isNotEmpty) ...[
            _section('ESTO YA PASÓ AQUÍ'),
            for (final p in r.precedents)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SurfaceCard(
                  onTap: () => openSource(p.url),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${p.title} · ${p.when}', style: Txt.label),
                      const SizedBox(height: 4),
                      Text('Detonante: ${p.trigger}.', style: Txt.bodySoft.copyWith(fontSize: 12)),
                      Text(p.happened, style: Txt.body.copyWith(fontSize: 13)),
                      const SizedBox(height: 4),
                      Text('Lección: ${p.lesson}', style: Txt.body.copyWith(fontSize: 13, color: Tone.blue.fg)),
                    ],
                  ),
                ),
              ),
          ],
          _section('LO QUE SE ESTÁ DICIENDO'),
          if (r.posts.isEmpty) Text('Nada reciente sobre protestas o altercados.', style: Txt.bodySoft),
          for (final p in r.posts.take(12))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SurfaceCard(
                onTap: () => openSource(p.url),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${p.source} · ${fmtAgo(p.at, t)}${p.tags.isEmpty ? '' : ' · ${(p.tags.toList()..sort()).map(_tagName).join(', ')}'}',
                      style: Txt.caption.copyWith(letterSpacing: 0),
                    ),
                    const SizedBox(height: 4),
                    Text(p.text, style: Txt.body.copyWith(fontSize: 13), maxLines: 5, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
            ),
          _section('TUS VIGÍAS'),
          WatchersEditor(board: board, bus: bus, now: now),
        ],
      ),
    );
  }

  static String _tagName(String t) => switch (t) {
    'protest' => 'protesta',
    'strike' => 'huelga',
    'violence' => 'choques',
    'trigger' => 'detonante',
    _ => t,
  };
}

/// Añadir o quitar vigías: canales públicos de Telegram o cuentas de
/// Bluesky que vigilan redes y avisan.
class WatchersEditor extends StatefulWidget {
  const WatchersEditor({super.key, required this.board, required this.bus, required this.now});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  @override
  State<WatchersEditor> createState() => _WatchersEditorState();
}

class _WatchersEditorState extends State<WatchersEditor> {
  final _ctrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  PersonalProfile get _profile => widget.board.latest<PersonalState>()?.profile ?? const PersonalProfile();

  void _set(List<String> watchers) {
    widget.bus.publish(PersonalProfileChanged(source: 'ui', at: widget.now(), profile: _profile.copyWith(watchers: watchers)));
    setState(() {});
  }

  void _add() {
    final w = PersonalProfile.watcherOf(_ctrl.text);
    if (w == null) {
      setState(() => _error = 'No lo entiendo: escribe un canal de Telegram (t.me/canal) o una cuenta de Bluesky (nombre.bsky.social).');
      return;
    }
    _ctrl.clear();
    _error = null;
    _set({..._profile.watchers, w}.toList());
  }

  @override
  Widget build(BuildContext context) {
    final list = _profile.watchers;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Gente que vigila redes y avisa antes que la prensa: canales públicos de Telegram o cuentas de Bluesky en las '
          'que confíes. Sus publicaciones entran en la medida y se ven arriba. Elige fuentes con buen historial: un '
          'vigía sesgado sesga la medida.',
          style: Txt.bodySoft.copyWith(fontSize: 12),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final w in list)
              InputChip(
                avatar: Icon(w.startsWith('tg:') ? Icons.send_outlined : Icons.cloud_outlined, size: 16),
                label: Text(w.split(':').last),
                onDeleted: () => _set([...list]..remove(w)),
              ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _ctrl,
                decoration: InputDecoration(hintText: 't.me/canal o nombre.bsky.social', errorText: _error, errorMaxLines: 3),
                onSubmitted: (_) => _add(),
              ),
            ),
            IconButton(onPressed: _add, icon: const Icon(Icons.add_rounded)),
          ],
        ),
      ],
    );
  }
}
