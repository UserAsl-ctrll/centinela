import '../../../core/countries.dart';
import '../../../core/events.dart';
import '../../../core/rates_math.dart';
import '../../../core/rule_quality.dart';
import '../foresight.dart';
import 'casebook.dart';
import 'quietbook.dart';

/// Cómo le habría ido a cada regla con las crisis ([Casebook]) y las falsas
/// alarmas ([Quietbook]) del pasado, día a día y solo con lo que se sabía ese
/// día.
class RuleRecord {
  const RuleRecord({
    required this.ruleId,
    required this.label,
    required this.leads,
    required this.late,
    required this.missed,
    required this.falseAlarms,
    required this.quiet,
  });
  final String ruleId;
  final String label;

  /// Días de antelación de cada acierto.
  final List<int> leads;

  /// Crisis en las que se encendió cuando ya había empezado.
  final int late;

  /// Crisis en las que no dijo nada a tiempo ni después.
  final int missed;
  final int falseAlarms;

  /// Épocas sin crisis en las que se probó.
  final int quiet;

  int get hits => leads.length;
  int get alarms => hits + falseAlarms;
  int get crises => hits + late + missed;
  int? get medianLead => leads.isEmpty ? null : ([...leads]..sort())[leads.length ~/ 2];
}

abstract final class Retro {
  /// Se acierta si pasa en este plazo. Fijado antes de mirar los resultados.
  static const horizon = 90;

  static const rules = <String, String>{
    'foresight:possible': 'Escalada «posible» o más',
    'foresight:likely': 'Escalada «probable» o más',
    'foresight:very_likely': 'Escalada «muy probable»',
    'signal:evacuation': 'EE. UU. ordena salir de una embajada',
    'signal:airspace': 'EASA avisa de un cielo nuevo',
  };

  static bool _fires(String rule, Set<String> region, List<WorldItem> items, DateTime day) {
    if (rule == 'signal:evacuation') return items.any((i) => i.feed == 'state' && i.id.endsWith(':od'));
    if (rule == 'signal:airspace') return items.any((i) => i.feed == 'easa' && i.level == WorldLevel.high);
    final least = switch (rule) {
      'foresight:very_likely' => Likelihood.veryLikely,
      'foresight:likely' => Likelihood.likely,
      _ => Likelihood.evenChance,
    };
    return Foresight.evaluate(items, day).any(
      (s) => region.contains(s.country) && s.top.id != 'routine' && s.top.likelihood.index >= least.index,
    );
  }

  /// El primer día en que se enciende (null: nunca hasta [end]).
  static DateTime? _first(String rule, Set<String> region, List<CaseSignal> signals, DateTime end) {
    if (signals.isEmpty) return null;
    var from = signals.map((s) => s.item.at).reduce((a, b) => a.isBefore(b) ? a : b);
    final floor = end.subtract(const Duration(days: 400));
    if (from.isBefore(floor)) from = floor;
    for (var d = DateTime.utc(from.year, from.month, from.day, 23); !d.isAfter(end); d = d.add(const Duration(days: 1))) {
      final items = [
        for (final s in signals)
          if (!s.item.at.isAfter(d)) s.item,
      ];
      if (items.isNotEmpty && _fires(rule, region, items, d)) return DateTime.utc(d.year, d.month, d.day);
    }
    return null;
  }

  /// Las crisis que cuentan: las de un país y con señales de las fuentes de
  /// ahora (la de 1973 es una reconstrucción y la de los precios es otra cosa).
  static List<CaseSpec> get crises => [
    for (final c in Casebook.cases)
      if (c.target == 'country' && !c.historical) c,
  ];

  static RuleRecord record(String rule) {
    final leads = <int>[];
    var late = 0, missed = 0, wrong = 0;
    for (final c in crises) {
      final d = _first(rule, c.region, c.signals, c.eventDate.add(const Duration(days: 14)));
      final lead = d == null ? null : DateTime.utc(c.eventDate.year, c.eventDate.month, c.eventDate.day).difference(d).inDays;
      if (lead == null) {
        missed++;
      } else if (lead <= 0) {
        late++;
      } else if (lead <= horizon) {
        leads.add(lead);
      } else {
        // Avisó, pero tan pronto que a los 90 días habría contado como error.
        wrong++;
        missed++;
      }
    }
    for (final q in Quietbook.all) {
      if (_first(rule, {q.country}, q.signals, q.date.add(const Duration(days: horizon))) != null) wrong++;
    }
    return RuleRecord(
      ruleId: rule,
      label: rules[rule]!,
      leads: leads,
      late: late,
      missed: missed,
      falseAlarms: wrong,
      quiet: Quietbook.all.length,
    );
  }

  static List<RuleRecord> table() => [for (final r in rules.keys) record(r)];

  static String _pc(double v) => '${(v * 100).round()} %';

  static String _rate(int k, int n) {
    if (n == 0) return 'sin casos';
    final i = RatesMath.jeffreys(k, n);
    return '$k de $n (${_pc(k / n)}; entre ${_pc(i.low)} y ${_pc(i.high)})';
  }

  static String _date(DateTime t) => '${t.day}-${t.month}-${t.year}';
  static String _country(String c) => Countries.byCode(c)?.name ?? c;

  /// docs/RETROCESO.md. Se genera; no se escribe a mano.
  static String markdown() {
    final t = table();
    final b = StringBuffer()
      ..writeln('# Retroceso: qué habría avisado Centinela y cuántas veces de más')
      ..writeln()
      ..writeln('Este documento lo genera el código (`Retro.markdown()`), y una prueba comprueba que está al día.')
      ..writeln()
      ..writeln('**En una frase: ninguna regla que intente anticipar un conflicto llega al 95 % de aciertos, así que ninguna suena.** '
          'Suena lo que dice una autoridad, lo que mide tu móvil y los hechos que sostienen dos orígenes independientes.')
      ..writeln()
      ..writeln('## Qué se ha probado')
      ..writeln()
      ..writeln('- ${crises.length} crisis y ${Quietbook.all.length} épocas en las que hubo miedo o avisos y no pasó nada, con fecha y fuente.')
      ..writeln('- Día a día, con lo que se sabía ese día.')
      ..writeln('- Acierto: la crisis empieza entre 1 y $horizon días después del aviso. Si tarda más, cuenta como falsa alarma; si avisa el mismo día o después, llegó tarde.')
      ..writeln('- El margen es el intervalo de Jeffreys del 95 %.')
      ..writeln()
      ..writeln('## Resultado por regla')
      ..writeln()
      ..writeln('| Regla | Cuando avisa, acierta | Crisis vistas a tiempo | Tarde | Falsas alarmas en épocas tranquilas | Antelación (mediana) | Hasta dónde sube |')
      ..writeln('|---|---|---|---|---|---|---|');
    for (final r in t) {
      final q = RuleQuality.of(r.ruleId);
      final early = r.falseAlarms - _quietAlarms(r.ruleId);
      b.writeln(
        '| ${r.label} | ${_rate(r.hits, r.alarms)} | ${_rate(r.hits, r.crises)} | ${r.late} | '
        '${_rate(r.falseAlarms - early, r.quiet)} | ${r.medianLead == null ? '—' : '${r.medianLead} días'} | ${q.maxTier.label} |',
      );
    }
    b
      ..writeln()
      ..writeln('«Vigilar» y «Preparar» no suenan. Para que una deducción suene hacen falta al menos ${RuleQuality.minN} avisos en el histórico y un ${_pc(RuleQuality.target)} de aciertos.')
      ..writeln()
      ..writeln('## Lo que estos números no dicen')
      ..writeln()
      ..writeln('- **Son pocos casos.** El margen es ancho a propósito: con 1 de 1 no se sabe casi nada.')
      ..writeln('- **La muestra no es completa ni al azar.** Las crisis se eligieron por conocidas y las salidas de embajadas, porque encontramos su fecha. La proporción real de falsas alarmas puede ser otra.')
      ..writeln(
        '- **Las épocas tranquilas se buscaron por tener una señal** (${_quietAlarms('foresight:possible')} de ${Quietbook.all.length}), '
        'así que su columna no dice cada cuánto hay falsas alarmas, sino en cuántas de esas la habría dado cada regla. '
        'Que no pasara nada en $horizon días es una lectura nuestra; en la tabla se dice qué hubo.',
      )
      ..writeln('- **Casi todo es fuera de Europa.** No sirve para calcular la probabilidad de una guerra en Bélgica.')
      ..writeln('- **Hay reglas sin medir**: la tensión social, el «cambio de régimen» del flanco este y los impactos personales. No hay archivo con el que reproducirlas, así que tampoco suenan por sí solas.')
      ..writeln()
      ..writeln('## Las crisis')
      ..writeln()
      ..writeln('| Crisis | Fecha | Primer aviso | Fuentes |')
      ..writeln('|---|---|---|---|');
    for (final c in crises) {
      final d = _first('foresight:possible', c.region, c.signals, c.eventDate.add(const Duration(days: 14)));
      final lead = d == null ? null : DateTime.utc(c.eventDate.year, c.eventDate.month, c.eventDate.day).difference(d).inDays;
      final said = switch (lead) {
        null => 'nunca',
        0 => 'el mismo día',
        < 0 => '${-lead} días tarde',
        _ => '$lead días antes',
      };
      final urls = {
        ?c.eventUrl: 'qué pasó',
        for (final s in c.signals)
          ?s.source.url: s.source.name,
      };
      b.writeln('| ${c.title} | ${_date(c.eventDate)} | $said | ${[for (final e in urls.entries) '[${e.value}](${e.key})'].join(', ')} |');
    }
    b
      ..writeln()
      ..writeln('## Las épocas tranquilas')
      ..writeln()
      ..writeln('| Qué parecía | País | Fecha | ¿Avisaba? | Qué hubo | Fuentes |')
      ..writeln('|---|---|---|---|---|---|');
    for (final q in Quietbook.all) {
      final on = _first('foresight:possible', {q.country}, q.signals, q.date.add(const Duration(days: horizon))) != null;
      final urls = {
        for (final s in q.sources)
          ?s.url: s.name,
      };
      b.writeln(
        '| ${q.title} | ${_country(q.country)} | ${_date(q.date)} | ${on ? 'sí, de más' : 'no'} | ${q.how} | '
        '${[for (final e in urls.entries) '[${e.value}](${e.key})'].join(', ')} |',
      );
    }
    return b.toString();
  }

  static int _quietAlarms(String rule) => [
    for (final q in Quietbook.all)
      if (_first(rule, {q.country}, q.signals, q.date.add(const Duration(days: horizon))) != null) q,
  ].length;
}
