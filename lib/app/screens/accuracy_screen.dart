import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/rule_quality.dart';
import '../../core/situation.dart';
import '../../core/today.dart';
import '../../core/watch_cases.dart';
import '../corrections.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'situation_widgets.dart';
import 'watch_cases.dart';

/// «¿Acierta Centinela?»: los avisos que sonaron, los pronósticos y sus notas,
/// con los errores más grandes a la vista. Y lo que la app no puede hacer.
class AccuracyScreen extends StatefulWidget {
  const AccuracyScreen({super.key, required this.board, this.now = DateTime.now});
  final Blackboard board;
  final DateTime Function() now;

  static Future<void> open(BuildContext context, {required Blackboard board, DateTime Function() now = DateTime.now}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AccuracyScreen(board: board, now: now)));

  @override
  State<AccuracyScreen> createState() => _AccuracyScreenState();
}

class _AccuracyScreenState extends State<AccuracyScreen> {
  List<Correction> _corrections = const [];

  @override
  void initState() {
    super.initState();
    CorrectionStore.load().then((c) {
      if (mounted) setState(() => _corrections = c);
    }).ignore();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: const Text('¿Acierta Centinela?'), backgroundColor: Ui.bg),
    body: ListenableBuilder(
      listenable: widget.board,
      builder: (context, _) {
        final now = widget.now();
        final sounded = [
          for (final d in widget.board.recent<AlertDelivery>())
            if (d.sound) d,
        ];
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
          children: [
            _score(widget.board.latest<ActionScore>()),
            const BlockTitle('Avisos que sonaron'),
            if (sounded.isEmpty)
              const BlockNote('Ninguno desde que se abrió la app.')
            else
              SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final d in sounded.take(12))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(d.title, style: Txt.body.copyWith(fontSize: 15)),
                            Text(
                              '${d.tier.label}, ${SituationText.ago(d.at, now)}${d.kind == DeliveryKind.correction
                                  ? '. Corregido'
                                  : d.kind == DeliveryKind.allClear
                                  ? '. Se acabó'
                                  : ''}',
                              style: Txt.bodySoft,
                            ),
                          ],
                        ),
                      ),
                    Text('Aquí salen los de esta sesión; la nota de arriba los cuenta todos.', style: Txt.bodySoft),
                  ],
                ),
              ),
            const BlockTitle('Pronósticos'),
            _forecasts(widget.board.latest<ForecastBook>(), widget.board.latest<QualityBoard>()),
            if (_corrections.isNotEmpty) ...[
              const BlockTitle('Lo que has corregido'),
              SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [for (final c in _corrections.take(20)) PointRow('${c.title}: ${c.text}')],
                ),
              ),
            ],
            const BlockTitle('Qué puede y qué no puede hacer'),
            _limits(),
          ],
        );
      },
    ),
  );

  Widget _score(ActionScore? s) {
    final done = s == null ? 0 : s.confirmed + s.wrong;
    final goal = (ActionScore.target * 100).round();
    final ok = s != null && s.enough && s.precision! >= ActionScore.target;
    return SizedBox(
      width: double.infinity,
      child: SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s == null || !s.enough
                  ? 'Aún no hay bastantes avisos comprobados'
                  : 'De cada 100 avisos que sonaron, ${(s.precision! * 100).round()} eran ciertos',
              style: Txt.title,
            ),
            const SizedBox(height: 8),
            Text(
              s == null || !s.enough
                  ? 'Llevamos $done de los ${ActionScore.minN} que hacen falta para dar un porcentaje. Dar uno antes engañaría.'
                  : ok
                  ? 'Se cumple el objetivo del $goal %.'
                  : 'No llega al objetivo del $goal %. Hasta que llegue, comprueba dos veces lo que suene.',
              style: Txt.body.copyWith(fontSize: 15),
            ),
            if (s != null) ...[
              const SizedBox(height: 14),
              PointRow('${s.confirmed} se confirmaron', icon: Icons.check_rounded, iconSize: 18, color: Tone.green.fg),
              PointRow('${s.wrong} fueron falsas alarmas', icon: Icons.close_rounded, iconSize: 18, color: Tone.red.fg),
              if (s.open > 0) PointRow('${s.open} están por comprobar', icon: Icons.hourglass_empty_rounded, iconSize: 18),
            ],
            const SizedBox(height: 6),
            Text(
              'El objetivo es que al menos $goal de cada 100 avisos de «Actuar» sean ciertos. '
              'Mide lo que suena, no lo que se nos escapa.',
              style: Txt.bodySoft,
            ),
          ],
        ),
      ),
    );
  }

  /// Los pronósticos salen del libro común ([ForecastBook]); tus votos y las
  /// cuentas de los casos, de [QualityBoard].
  Widget _forecasts(ForecastBook? b, QualityBoard? q) {
    if (b == null || b.all.isEmpty) return const BlockNote('Todavía no se ha apuntado ninguno.');
    final waiting = b.waiting(widget.now());
    final worst = [...b.scored]..sort((x, y) => _miss(y).compareTo(_miss(x)));
    final lately = [for (final f in b.all) if (f.resolved && f.emitter != 'base') f];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(b.enough ? 'La nota de los pronósticos' : 'Aún sin nota', style: Txt.title.copyWith(fontSize: 18)),
                const SizedBox(height: 8),
                Text(b.status, style: Txt.body),
                const SizedBox(height: 8),
                Text(
                  '${b.open.length} abiertos, ${b.resolved.length} comprobados y ${b.voided.length} anulados. '
                  'Cada uno se apunta antes de saber qué pasa, con su plazo y su regla.',
                  style: Txt.body,
                ),
                if (b.enough)
                  for (final c in b.calibration.where((c) => c.enough))
                    PointRow(
                      'Cuando dijimos entre ${(c.low * 100).round()} y ${(c.high * 100).round()} %, '
                      'pasó el ${(c.frequency * 100).round()} % de las veces (${c.n} casos).',
                    ),
                const SizedBox(height: 8),
                Text(
                  'Muchos son preguntas fijas sobre cosas frecuentes, como terremotos o tormentas solares. '
                  'Acertar en esas no demuestra que acertemos en las raras.',
                  style: Txt.bodySoft,
                ),
                if (q != null && q.useful + q.noise + q.late > 0) ...[
                  const SizedBox(height: 8),
                  Text('Tus notas de este mes: ${q.useful} útiles, ${q.noise} ruido, ${q.late} tarde.', style: Txt.body),
                ],
                if (q != null)
                  TextButton(onPressed: () => QualityScreen.open(context, q), child: const Text('Ver las cuentas completas')),
              ],
            ),
          ),
        ),
        if (waiting.isNotEmpty) ...[
          const BlockTitle('Vencidos por comprobar'),
          for (final f in waiting.take(5)) _forecast(f.question, 'La app no puede comprobarlo sola. Si nadie lo hace, se anula.'),
        ],
        const BlockTitle('Los errores más grandes'),
        if (worst.isEmpty) const BlockNote('Todavía no hay ninguno comprobado.'),
        for (final f in worst.take(5))
          _forecast(f.question, 'Dijimos ${SituationText.percent(f.p)} y ${f.outcome! ? 'pasó' : 'no pasó'}.'),
        if (lately.isNotEmpty) ...[
          const BlockTitle('Los últimos comprobados'),
          for (final f in lately.take(5))
            _forecast(
              f.question,
              '${f.calibrated ? 'Dijimos ${SituationText.percent(f.p)}' : 'Dijimos «${(f.word ?? 'sin cifra').toLowerCase()}», sin calibrar,'} '
              'y ${f.outcome! ? 'pasó' : 'no pasó'}.',
            ),
        ],
        const BlockTitle('Reglas que intentan adelantarse'),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Probadas con crisis y falsas alarmas del pasado. Ninguna llega al ${(RuleQuality.target * 100).round()} %, así que no suenan solas.',
                style: Txt.body,
              ),
              const SizedBox(height: 8),
              for (final (label, id) in const [
                ('Escalada «posible» en un país', 'foresight:possible'),
                ('Escalada «probable» en un país', 'foresight:likely'),
                ('Embajada que manda salir a su gente', 'signal:evacuation'),
              ])
                if (RuleQuality.of(id) case final r when r.n > 0)
                  PointRow(
                    '$label: acertó ${r.hits} de ${r.n}. Con tan pocos casos, el valor real puede estar '
                    'entre ${(r.low! * 100).round()} y ${(r.high! * 100).round()} %.',
                  ),
            ],
          ),
        ),
      ],
    );
  }

  static double _miss(Forecast f) => (f.p - (f.outcome! ? 1 : 0)).abs();

  Widget _forecast(String question, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: SizedBox(
      width: double.infinity,
      child: SurfaceCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(question, style: Txt.body.copyWith(fontSize: 15)),
            const SizedBox(height: 4),
            Text(text, style: Txt.bodySoft),
          ],
        ),
      ),
    ),
  );

  Widget _limits() => SurfaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Puede', style: Txt.label.copyWith(fontSize: 15)),
        const SizedBox(height: 8),
        for (final t in const [
          'Avisar con horas o días de tormentas, crecidas, olas de calor o frío.',
          'Decirte pronto que algo ya ha empezado: un apagón, un ciberataque, una lectura rara de radiación.',
          'Enseñar que un riesgo está más alto de lo normal, y por qué.',
        ])
          PointRow(t, icon: Icons.check_rounded, iconSize: 18, color: Tone.green.fg),
        const SizedBox(height: 6),
        Text('No puede', style: Txt.label.copyWith(fontSize: 15)),
        const SizedBox(height: 8),
        for (final t in const [
          'Predecir una guerra, un atentado o un accidente, ni darte una fecha.',
          'Ver lo que las fuentes públicas no enseñan.',
          'Sustituir a BE-Alert, al 112 ni a las autoridades.',
        ])
          PointRow(t, icon: Icons.close_rounded, iconSize: 18, color: Tone.red.fg),
      ],
    ),
  );
}
