import 'package:material_ui/material_ui.dart';

import '../../core/saber/garden.dart';
import '../../core/saber/guides.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'situation_widgets.dart';
import 'skill_screens.dart';

Color _color(GardenTask t) => switch (t) {
  GardenTask.sowInside => Tone.red.fg,
  GardenTask.sowOutside => Tone.amber.fg,
  GardenTask.plantOut => Tone.blue.fg,
  GardenTask.harvest => Tone.green.fg,
};

const _months = ['E', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D'];
const _monthNames = [
  'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', //
  'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre',
];

/// El huerto: qué toca ahora, cuánta comida sale y el calendario entero.
class GardenScreen extends StatefulWidget {
  const GardenScreen({super.key, required this.garden, required this.guides, this.now = DateTime.now});
  final GardenBook garden;
  final GuideBook guides;
  final DateTime Function() now;

  @override
  State<GardenScreen> createState() => _GardenScreenState();
}

class _GardenScreenState extends State<GardenScreen> {
  late final _today = gardenHalf(widget.now());
  late var _half = _today;
  var _m2 = 50.0;
  var _people = 2;

  @override
  Widget build(BuildContext context) {
    final now = widget.garden.now(_half);
    final plan = GardenPlan.of(widget.garden, m2: _m2, people: _people);
    return Scaffold(
      backgroundColor: Ui.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            const SkillHeader(title: 'Huerto', note: 'Fechas para Bélgica. En las Ardenas, dos semanas más tarde en primavera.'),
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Quincena anterior',
                        onPressed: () => setState(() => _half = (_half + 23) % 24),
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      Expanded(
                        child: Column(
                          children: [
                            Text(
                              _half == _today ? 'Ahora toca' : 'Tocará',
                              style: Txt.title.copyWith(fontSize: 18),
                              textAlign: TextAlign.center,
                            ),
                            Text(
                              '${_half.isEven ? 'Primera' : 'Segunda'} quincena de ${_monthNames[_half ~/ 2]}',
                              style: Txt.bodySoft,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Quincena siguiente',
                        onPressed: () => setState(() => _half = (_half + 1) % 24),
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (now.isEmpty) Text('Nada que sembrar ni recoger. Buen momento para el compost y el plano.', style: Txt.body),
                  for (final MapEntry(key: t, value: l) in now.entries) ...[
                    Row(
                      children: [
                        Container(width: 10, height: 10, decoration: BoxDecoration(color: _color(t), shape: BoxShape.circle)),
                        const SizedBox(width: 8),
                        Text(t.label, style: Txt.label.copyWith(fontSize: 14)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final c in l) ActionChip(label: Text(c.name), onPressed: () => CropScreen.open(context, c, _today)),
                      ],
                    ),
                    const SizedBox(height: 14),
                  ],
                ],
              ),
            ),
            const BlockTitle('Cuánta comida da'),
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('${plan.days.round()}', style: Txt.display),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            'días de comida para $_people ${_people == 1 ? 'persona' : 'personas'}, con ${_m2.round()} m²',
                            style: Txt.body.copyWith(fontSize: 15),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text('Metros cuadrados: ${_m2.round()}', style: Txt.label),
                  Slider(value: _m2, min: 5, max: 1000, divisions: 199, onChanged: (v) => setState(() => _m2 = v)),
                  Text('Personas: $_people', style: Txt.label),
                  Slider(
                    value: _people.toDouble(),
                    min: 1,
                    max: 8,
                    divisions: 7,
                    onChanged: (v) => setState(() => _people = v.round()),
                  ),
                  const SizedBox(height: 4),
                  for (final r in plan.rows)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          Expanded(child: Text(r.crop.name, style: Txt.body)),
                          Text('${r.m2 < 10 ? fmt1(r.m2) : r.m2.round()} m²', style: Txt.bodySoft),
                          SizedBox(
                            width: 76,
                            child: Text('${r.kg.round()} kg', style: Txt.label.copyWith(fontSize: 14), textAlign: TextAlign.right),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    'Contando 2.000 kcal al día y el 60 % de lo que saca alguien con experiencia. Faltan grasa y proteína: '
                    'un huerto acompaña a la despensa, no la sustituye.',
                    style: Txt.bodySoft,
                  ),
                ],
              ),
            ),
            const BlockTitle('Calendario'),
            Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                for (final t in GardenTask.values)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(width: 14, height: 8, decoration: BoxDecoration(color: _color(t), borderRadius: BorderRadius.circular(3))),
                      const SizedBox(width: 6),
                      Text(t.label, style: Txt.bodySoft),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 10),
            SurfaceCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Column(
                children: [
                  for (final c in widget.garden.crops)
                    InkWell(
                      onTap: () => CropScreen.open(context, c, _today),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: Row(
                          children: [
                            SizedBox(width: 104, child: Text(c.name, style: Txt.label)),
                            Expanded(child: YearBars(crop: c, today: _today)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const BlockTitle('Cómo se hace'),
            GuideList(guides: widget.guides.of('huerto'), book: widget.guides),
            const BlockTitle('De dónde sale'),
            SurfaceCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Column(
                children: [for (final s in widget.garden.sources) SourceRow(source: GuideSource(label: s.label, url: s.url))],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// El año de una planta en una franja: una línea por tarea.
class YearBars extends StatelessWidget {
  const YearBars({super.key, required this.crop, required this.today, this.letters = false});
  final Crop crop;
  final int today;
  final bool letters;

  @override
  Widget build(BuildContext context) => Semantics(
    label: [
      for (final t in GardenTask.values)
        if (crop.when[t]!.isNotEmpty) '${t.label}: ${{for (final h in crop.when[t]!) _monthNames[h ~/ 2]}.join(', ')}',
    ].join('. '),
    child: Column(
      children: [
        CustomPaint(size: const Size(double.infinity, 22), painter: _YearPainter(crop, today, Ui.line, Ui.ink)),
        if (letters) ...[
          const SizedBox(height: 4),
          ExcludeSemantics(
            child: Row(
              children: [
                for (final m in _months)
                  Expanded(child: Text(m, style: Txt.mono, textAlign: TextAlign.center)),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}

class _YearPainter extends CustomPainter {
  _YearPainter(this.crop, this.today, this.line, this.ink);
  final Crop crop;
  final int today;
  final Color line, ink;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width / 24, h = size.height / 4;
    final grid = Paint()..color = line;
    for (var m = 0; m <= 12; m++) {
      canvas.drawRect(Rect.fromLTWH(m * 2 * w - .5, 0, 1, size.height), grid);
    }
    for (final (i, t) in GardenTask.values.indexed) {
      final p = Paint()..color = _color(t);
      for (final q in crop.when[t]!) {
        canvas.drawRect(Rect.fromLTWH(q * w, i * h + 1, w + .3, h - 2), p);
      }
    }
    canvas.drawRect(Rect.fromLTWH((today + .5) * w - 1, -2, 2, size.height + 4), Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_YearPainter old) => old.crop != crop || old.today != today || old.ink != ink;
}

/// Todo de una planta del huerto.
class CropScreen extends StatelessWidget {
  const CropScreen({super.key, required this.crop, required this.today});
  final Crop crop;
  final int today;

  static void open(BuildContext context, Crop c, int today) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CropScreen(crop: c, today: today)));

  @override
  Widget build(BuildContext context) {
    final c = crop;
    final rows = <(String, String)>[
      ('Entre plantas', '${c.between} cm'),
      ('Entre filas', '${c.rows} cm'),
      if (c.seedGrams case final g?) ('Semilla para 10 m²', '${g == g.roundToDouble() ? g.round() : fmt1(g)} g'),
      if (c.sprout case final s?) ('Nace en', '$s días'),
      if (c.warmth case final w?) ('Temperatura para nacer', '$w °C'),
      if (c.yield case (final a, final b))
        ('Da por metro de fila', a == b ? '${fmt1(a)} kg' : 'de ${fmt1(a)} a ${fmt1(b)} kg'),
      ('Calorías', '${c.kcal} por 100 g'),
      ('Grupo para rotar', c.family),
    ];
    return Scaffold(
      backgroundColor: Ui.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            SkillHeader(title: c.name, note: c.tip),
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  YearBars(crop: c, today: today, letters: true),
                  const SizedBox(height: 12),
                  for (final t in GardenTask.values)
                    if (c.when[t]!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          children: [
                            Container(width: 10, height: 10, decoration: BoxDecoration(color: _color(t), shape: BoxShape.circle)),
                            const SizedBox(width: 8),
                            Text(t.label, style: Txt.body),
                          ],
                        ),
                      ),
                ],
              ),
            ),
            const SizedBox(height: Ui.gap),
            SurfaceCard(
              child: Column(
                children: [
                  for (final (k, v) in rows)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Expanded(child: Text(k, style: Txt.body.copyWith(color: Ui.inkSoft))),
                          Text(v, style: Txt.label.copyWith(fontSize: 15)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: Ui.gap),
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Para guardarlo', style: Txt.title.copyWith(fontSize: 17)),
                  const SizedBox(height: 6),
                  Text(c.keep, style: Txt.body.copyWith(fontSize: 15)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
