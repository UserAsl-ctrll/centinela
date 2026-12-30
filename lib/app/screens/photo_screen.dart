import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/ai.dart';
import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/saber/guides.dart';
import '../../core/saber/label.dart';
import '../../core/saber/look.dart';
import '../../core/saber/plant_eye.dart';
import '../eyes/eyes.dart';
import '../library/library.dart';
import '../translate/translations.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'brain_card.dart';
import 'chat_screen.dart';
import 'plant_screen.dart';
import 'safety_cards.dart';
import 'situation_widgets.dart';
import 'skill_screens.dart';

/// Qué se le pregunta a la foto.
enum PhotoAsk {
  plant('Planta', '¿Qué planta es?', Icons.eco_outlined),
  label('Etiqueta', '¿Está caducado?', Icons.event_available_outlined),
  look('Lo que hay', '¿Qué ves aquí?', Icons.visibility_outlined);

  const PhotoAsk(this.short, this.question, this.icon);
  final String short;
  final String question;
  final IconData icon;
}

/// Enseñarle algo a Centinela: una planta, una etiqueta o lo que sea. La foto
/// no sale del móvil.
class PhotoScreen extends StatefulWidget {
  const PhotoScreen({
    super.key,
    required this.ask,
    required this.board,
    required this.bus,
    this.library,
    this.eyes = const Eyes(),
    this.sources,
    this.photo,
    this.now = DateTime.now,
  });
  final PhotoAsk ask;
  final Blackboard board;
  final EventBus bus;
  final BookLibrary? library;
  final Eyes eyes;

  /// Para tests.
  final Future<ChatSources>? sources;
  final File? photo;
  final DateTime Function() now;

  static Future<void> open(
    BuildContext context,
    PhotoAsk ask, {
    required Blackboard board,
    required EventBus bus,
    BookLibrary? library,
    DateTime Function() now = DateTime.now,
  }) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => PhotoScreen(ask: ask, board: board, bus: bus, library: library, now: now)));

  @override
  State<PhotoScreen> createState() => _PhotoScreenState();
}

class _PhotoScreenState extends State<PhotoScreen> {
  late PhotoAsk _ask = widget.ask;
  late final Future<ChatSources> _sources = widget.sources ?? ChatSources.load();
  final _question = TextEditingController();
  StreamSubscription<AiLookAnswer>? _sub;

  /// Varias, si son de la misma planta.
  final _photos = <File>[];
  bool _busy = false;
  String? _failed;
  PlantSight? _plant;
  LabelRead? _label;
  String? _translated;
  PhotoLook? _look;
  List<Guide> _guides = const [];
  String? _lookId;

  bool get _sees => widget.board.latest<AiState>()?.active[AiTask.vision] != null;

  @override
  void initState() {
    super.initState();
    _sub = widget.bus.on<AiLookAnswer>().listen(_onLook);
    if (widget.photo case final f?) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_use(f)));
    } else {
      unawaited(_lost());
    }
  }

  Future<void> _lost() async {
    final f = await widget.eyes.lost();
    if (f != null && mounted) await _use(f);
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    _question.dispose();
    super.dispose();
  }

  Future<void> _pick({required bool camera, bool more = false}) async {
    try {
      final f = await widget.eyes.pick(camera: camera);
      if (f != null && mounted) await _use(f, more: more);
    } on Object {
      if (mounted) setState(() => _failed = 'No se ha podido abrir la ${camera ? 'cámara' : 'galería'}.');
    }
  }

  Future<void> _use(File f, {bool more = false}) async {
    if (!more) _photos.clear();
    _photos.add(f);
    await _run();
  }

  void _change(PhotoAsk a) {
    setState(() => _ask = a);
    if (_photos.isNotEmpty) unawaited(_run());
  }

  Future<void> _run() async {
    final ask = _ask;
    setState(() {
      _busy = true;
      _failed = null;
      _plant = null;
      _label = null;
      _translated = null;
      _look = null;
      _guides = const [];
      _lookId = null;
    });
    try {
      switch (ask) {
        case PhotoAsk.plant:
          final s = await _sources;
          final r = await widget.eyes.plant([..._photos], book: s.plants, safety: s.safety);
          if (mounted && ask == _ask) setState(() => _plant = r);
        case PhotoAsk.label:
          final r = await widget.eyes.label(_photos.last);
          if (mounted && ask == _ask) setState(() => _label = r);
        case PhotoAsk.look:
          if (!_sees) return;
          final image = await widget.eyes.small(_photos.last);
          if (!mounted || ask != _ask) return;
          final id = _lookId = 'foto:${widget.now().microsecondsSinceEpoch}';
          widget.bus.publish(
            AiLookRequest(source: 'ui', at: widget.now(), id: id, image: image, question: _question.text.trim().isEmpty ? null : _question.text.trim()),
          );
          return; // contesta por el bus
      }
    } on Object {
      if (mounted && ask == _ask) setState(() => _failed = 'No he podido leer esta foto. Prueba con otra.');
    } finally {
      if (mounted && _lookId == null) setState(() => _busy = false);
    }
  }

  Future<void> _onLook(AiLookAnswer a) async {
    if (a.id != _lookId || a.working || !mounted) return;
    if (a.failed != null) {
      setState(() {
        _busy = false;
        _failed = a.failed;
      });
      return;
    }
    final look = LookPrompt.read(a.text);
    setState(() {
      _busy = false;
      _look = look;
      if (look.empty) _failed = 'No ha sabido decir qué hay. Prueba con otra foto, más cerca y con luz.';
    });
    // Qué hacer: lo dicen las guías, no la foto.
    try {
      final s = await _sources;
      final ids = {for (final r in LookRule.of(look)) ...r.guides};
      if (mounted && _look == look) setState(() => _guides = [for (final id in ids.take(3)) ?s.guides[id]]);
    } on Object {
      // Sin guías a mano, queda lo que se ve.
    }
  }

  Future<void> _translate(String text) async {
    final t = Translations.translator;
    if (t == null) return;
    setState(() => _translated = '');
    final out = <String>[];
    for (final l in text.split('\n')) {
      final e = await t.toSpanish(l, detect: true, want: true);
      out.add(e?.es ?? l);
    }
    if (mounted) setState(() => _translated = out.join('\n'));
  }

  void _chat(String q) => unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatScreen(board: widget.board, bus: widget.bus, library: widget.library, initial: q.isEmpty ? null : q, now: widget.now),
      ),
    ),
  );

  Future<void> _openGuide(Guide g) async {
    final s = await _sources;
    if (mounted) SkillGuideScreen.open(context, g, s.guides);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: const Text('Enséñamelo'), backgroundColor: Ui.bg),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (final a in PhotoAsk.values)
                ChoiceChip(avatar: Icon(a.icon, size: 16), label: Text(a.short), selected: a == _ask, onSelected: (_) => _change(a)),
            ],
          ),
          const SizedBox(height: 10),
          if (_photos.isEmpty) _intro() else _preview(),
          const SizedBox(height: 12),
          _buttons(),
          const SizedBox(height: 14),
          if (_ask == PhotoAsk.look && !_sees)
            _noVision()
          else if (_busy)
            Row(
              children: [
                const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _ask == PhotoAsk.look ? 'La IA del móvil la está mirando. Puede tardar un minuto.' : 'Mirando…',
                    style: Txt.body,
                  ),
                ),
              ],
            ),
          if (_failed case final f?) SurfaceCard(child: Text(f, style: Txt.body)),
          if (_plant case final p?) ..._plantResult(p),
          if (_label case final l?) ..._labelResult(l),
          if (_look case final l? when !l.empty) ..._lookResult(l),
        ],
      ),
    ),
  );

  Widget _intro() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_ask.question, style: Txt.title.copyWith(fontSize: 20)),
        const SizedBox(height: 6),
        Text(switch (_ask) {
          PhotoAsk.plant =>
            'Una hoja o una flor, de cerca, en el centro y con luz. Te diré a qué se parece y con qué se confunde. Sin conexión.',
          PhotoAsk.label => 'La fecha y el texto, derechos y sin reflejos. Te diré qué fecha es, qué significa y qué alérgenos nombra.',
          PhotoAsk.look => 'Lo que sea: una grieta, un bicho, un cuadro eléctrico, humo. Te diré qué se ve y te llevo a la guía que toca.',
        }, style: Txt.body),
        const SizedBox(height: 6),
        Text('La foto no sale del móvil.', style: Txt.bodySoft),
      ],
    ),
  );

  Widget _preview() => SizedBox(
    height: 220,
    child: ListView(
      scrollDirection: Axis.horizontal,
      children: [
        for (final f in _photos)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Ui.rCard),
              child: Image.file(f, height: 220, fit: BoxFit.cover, errorBuilder: (_, _, _) => Container(width: 220, color: Ui.track)),
            ),
          ),
      ],
    ),
  );

  Widget _buttons() {
    final again = _photos.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_ask == PhotoAsk.look && _sees) ...[
          TextField(
            key: const Key('foto-pregunta'),
            controller: _question,
            style: Txt.body.copyWith(fontSize: 15),
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => again ? unawaited(_run()) : null,
            decoration: InputDecoration(
              hintText: '¿Qué quieres saber? (si quieres)',
              filled: true,
              fillColor: Ui.card,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(Ui.rInner), borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 10),
        ],
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                onPressed: _busy ? null : () => unawaited(_pick(camera: true)),
                icon: const Icon(Icons.photo_camera_outlined, size: 19),
                label: Text(again ? 'Otra foto' : 'Hacer foto'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                onPressed: _busy ? null : () => unawaited(_pick(camera: false)),
                icon: const Icon(Icons.photo_library_outlined, size: 19),
                label: const Text('Elegir'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Para mirar cualquier cosa hace falta el modelo grande.
  Widget _noVision() {
    final light = widget.board.latest<AiState>()?.supported == false;
    return light
        ? SurfaceCard(
            child: Text(
              'Este móvil no puede con la IA que mira fotos. Las plantas y las etiquetas sí funcionan.',
              style: Txt.body,
            ),
          )
        : ListenableBuilder(
            listenable: widget.board,
            builder: (_, _) => BrainCard(board: widget.board, bus: widget.bus, now: widget.now),
          );
  }

  // ───────────────────────────────────────────────────────────── Planta ──

  List<Widget> _plantResult(PlantSight s) {
    if (s.verdict == PlantVerdict.none) {
      return [
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('No la reconozco', style: Txt.title.copyWith(fontSize: 19)),
              const SizedBox(height: 6),
              Text('Prueba con la hoja o la flor más cerca, con luz y sin otras plantas detrás. Si no sabes qué es, no la toques ni la comas.', style: Txt.body),
              const SizedBox(height: 10),
              _more(),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _limits(),
      ];
    }
    final clear = s.verdict == PlantVerdict.clear;
    final warned = <String>{};
    return [
      _limits(),
      const SizedBox(height: 10),
      if (s.hemlockKin) ...[
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PointRow(
                'Es de la familia de la cicuta, o se le parece.',
                icon: Icons.dangerous_outlined,
                iconSize: 18,
                color: Tone.red.fg,
                style: Txt.label.copyWith(fontSize: 16),
              ),
              Text(
                'Hojas de perejil y flores en paraguas: unas son de cocina y otras matan con un bocado, y en una foto son iguales. '
                'No la cojas ni la pruebes, y lávate las manos si la has tocado.',
                style: Txt.body,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
      ],
      if (!clear) ...[
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Puede ser una de estas', style: Txt.title.copyWith(fontSize: 19)),
              const SizedBox(height: 4),
              Text('Otra foto de la misma planta (la flor, o la hoja por detrás) ayuda mucho.', style: Txt.body),
              const SizedBox(height: 8),
              _more(),
            ],
          ),
        ),
        const SizedBox(height: 10),
      ],
      for (final g in clear ? s.guesses.take(1) : s.guesses) ...[_guess(g), const SizedBox(height: 10)],
      for (final g in s.guesses)
        for (final c in g.confusions)
          if (warned.add(c.id)) ...[ConfusionCard(confusion: c), const SizedBox(height: 10)],
    ];
  }

  Widget _more() => OutlinedButton.icon(
    onPressed: _busy ? null : () => unawaited(_pick(camera: true, more: true)),
    icon: const Icon(Icons.add_a_photo_outlined, size: 18),
    label: const Text('Añadir otra foto de la misma'),
  );

  /// Siempre a la vista: es lo que evita una desgracia.
  Widget _limits() => SurfaceCard(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PointRow('No comas nada por lo que diga una foto.', icon: Icons.warning_amber_rounded, iconSize: 18, color: Tone.red.fg, style: Txt.label.copyWith(fontSize: 15)),
        Text(
          'Se equivoca a menudo: en la prueba acertó 2 de cada 3. Y no conoce las setas, ${PlantEye.unknownDeadly.join(' ni ')}: '
          'si es una de ellas, dirá otra cosa.',
          style: Txt.body,
        ),
      ],
    ),
  );

  Widget _guess(PlantGuess g) {
    final p = g.plant;
    return SurfaceCard(
      onTap: p == null ? null : () => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PlantScreen(plant: p)))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(g.likeness, style: Txt.caption),
          const SizedBox(height: 4),
          Text(_cap(g.name), style: Txt.title.copyWith(fontSize: 20)),
          Text(g.scientific, style: Txt.bodySoft.copyWith(fontStyle: FontStyle.italic)),
          if (g.banned?.warning ?? (g.toxic ? p?.warning : null) case final w?) ...[
            const SizedBox(height: 10),
            PointRow(w, icon: Icons.dangerous_outlined, iconSize: 18, color: Tone.red.fg),
          ],
          if (p != null && p.recognize.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Compruébalo', style: Txt.label.copyWith(fontSize: 15)),
            const SizedBox(height: 6),
            for (final r in p.recognize.take(3)) PointRow('${r.title}: ${r.text}'),
          ],
          const SizedBox(height: 6),
          Text(p == null ? 'No tengo ficha de esta planta: no sé si es tóxica.' : 'Toca para abrir su ficha.', style: Txt.bodySoft),
        ],
      ),
    );
  }

  static String _cap(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

  // ─────────────────────────────────────────────────────────── Etiqueta ──

  List<Widget> _labelResult(LabelRead l) {
    if (l.text.isEmpty) {
      return [SurfaceCard(child: Text('No se lee nada. Acércate, con luz y sin reflejos.', style: Txt.body))];
    }
    final d = l.main;
    final say = d == null ? null : LabelReader.say(l, d, widget.now());
    final others = [for (final x in l.dates) if (x != d) x];
    return [
      SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (say == null) ...[
              Text('No veo ninguna fecha', style: Txt.title.copyWith(fontSize: 19)),
              const SizedBox(height: 6),
              Text('Suele estar en la tapa, en el borde o en el fondo, a veces solo grabada.', style: Txt.body),
            ] else ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(say.bad ? Icons.do_not_disturb_on_outlined : Icons.event_outlined, color: say.bad ? Tone.red.fg : Ui.ink),
                  const SizedBox(width: 10),
                  Expanded(child: Text(say.title, style: Txt.title.copyWith(fontSize: 20))),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'He leído «${d!.raw}»: ${d.monthOnly ? 'hasta el final de ' : ''}${fmtDate(d.date, month: d.monthOnly)}. Compruébalo en el envase.',
                style: Txt.bodySoft,
              ),
              const SizedBox(height: 10),
              Text(say.text, style: Txt.body),
              for (final o in others) ...[
                const SizedBox(height: 6),
                Text('También pone «${o.raw}».', style: Txt.bodySoft),
              ],
            ],
          ],
        ),
      ),
      if (l.allergens.isNotEmpty) ...[
        const SizedBox(height: 10),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Nombra estos alérgenos', style: Txt.title.copyWith(fontSize: 17)),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [for (final a in l.allergens) SoftChip(icon: Icons.report_outlined, label: a)]),
              const SizedBox(height: 8),
              Text('Puede haber más que no se lean en la foto. Con una alergia, lee la etiqueta entera.', style: Txt.bodySoft),
            ],
          ),
        ),
      ],
      const SizedBox(height: 10),
      SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Lo que pone', style: Txt.title.copyWith(fontSize: 17)),
            const SizedBox(height: 8),
            SelectableText((_translated ?? '').isEmpty ? l.text : _translated!, style: Txt.body),
            if (Translations.translator != null)
              TextButton(
                onPressed: _translated == '' ? null : () => _translated == null ? unawaited(_translate(l.text)) : setState(() => _translated = null),
                child: Text(
                  _translated == null
                      ? 'Traducir'
                      : _translated!.isEmpty
                      ? 'Traduciendo…'
                      : 'Ver el original',
                ),
              ),
          ],
        ),
      ),
    ];
  }

  // ──────────────────────────────────────────────────────────── Lo que hay ──

  List<Widget> _lookResult(PhotoLook l) {
    final rules = LookRule.of(l);
    final notes = [for (final r in rules) ?r.note];
    return [
      if (notes.isNotEmpty) ...[
        SurfaceCard(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Column(
            children: [
              for (final n in notes.take(3))
                PointRow(n, icon: Icons.warning_amber_rounded, iconSize: 18, color: Tone.red.fg, style: Txt.label.copyWith(fontSize: 15, height: 1.35)),
            ],
          ),
        ),
        const SizedBox(height: 10),
      ],
      SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (l.answer.isNotEmpty) ...[Text(l.answer, style: Txt.title.copyWith(fontSize: 18, height: 1.35)), const SizedBox(height: 10)],
            Text(l.seen, style: Txt.body.copyWith(fontSize: 16)),
            if (l.dangers.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Puede ser peligroso', style: Txt.label.copyWith(fontSize: 15)),
              const SizedBox(height: 6),
              for (final d in l.dangers) PointRow(d, icon: Icons.warning_amber_rounded, iconSize: 17, color: Tone.amber.fg),
            ],
            if (l.unknown.isNotEmpty) ...[const SizedBox(height: 8), Text('No se sabe por la foto: ${l.unknown}', style: Txt.bodySoft)],
            const SizedBox(height: 10),
            Text(
              'Lo cuenta la IA del móvil. Se le escapan cosas, sobre todo las pequeñas o del fondo: mira tú antes de fiarte.',
              style: Txt.bodySoft.copyWith(fontSize: 12),
            ),
          ],
        ),
      ),
      if (rules.any((r) => r.plant) || rules.any((r) => r.label)) ...[
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          children: [
            if (rules.any((r) => r.plant))
              ActionChip(avatar: Icon(PhotoAsk.plant.icon, size: 16), label: const Text('¿Qué planta es?'), onPressed: () => _change(PhotoAsk.plant)),
            if (rules.any((r) => r.label))
              ActionChip(avatar: Icon(PhotoAsk.label.icon, size: 16), label: const Text('Leer la etiqueta'), onPressed: () => _change(PhotoAsk.label)),
          ],
        ),
      ],
      if (_guides.isNotEmpty) ...[
        const BlockTitle('Qué dicen las guías'),
        SurfaceCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: [
              for (final g in _guides) LinkRow(icon: skillIcon(g.topic), title: g.title, onTap: () => unawaited(_openGuide(g))),
            ],
          ),
        ),
      ],
      const SizedBox(height: 10),
      OutlinedButton.icon(
        onPressed: () => _chat(l.dangers.isEmpty ? '' : '¿Qué hago si hay ${l.dangers.first.toLowerCase()}'),
        icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
        label: const Text('Seguir preguntando'),
      ),
    ];
  }
}

const _monthNames = [
  'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre', //
];

/// «12 de mayo de 2027»; con [month], «mayo de 2027».
String fmtDate(DateTime d, {bool month = false}) => '${month ? '' : '${d.day} de '}${_monthNames[d.month - 1]} de ${d.year}';
