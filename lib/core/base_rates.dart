/// Tasas base: cuántas veces pasa algo de normal, contado en una fuente
/// pública con fecha y enlace (assets/intel/base_rates.json).
///
/// La probabilidad sale de contar, no de opinar: «6 cortes en 5 años» da un
/// 26 % en 90 días, con su margen. Las señales de ahora pueden moverla poco y
/// con tope ([maxRatio]); nunca sale de [floor]–[ceiling]. Si no hay una
/// frecuencia comprobada, no se da número y se dice por qué.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;

import 'forecast.dart';
import 'rates_math.dart';
import 'situation.dart';

/// Una clase de pregunta con su cuenta.
class BaseRate {
  const BaseRate({
    required this.id,
    required this.question,
    required this.k,
    required this.from,
    required this.to,
    required this.days,
    required this.source,
    required this.url,
    required this.checked,
    required this.fact,
    required this.rule,
    this.n,
    this.stepDays,
    this.cluster = 1,
    this.probeDays,
    this.note = '',
    this.domains = const {},
    this.words = const [],
    this.places = const {},
    this.adjustable = false,
  });
  final String id;
  final String question;

  /// Veces que pasó entre [from] y [to].
  final int k;
  final DateTime from;
  final DateTime to;

  /// Si se cuentan periodos («2 de 23 meses»): cuántos y de cuántos días.
  final int? n;
  final double? stepDays;

  /// Sucesos que vienen juntos por la misma causa (2: de dos en dos).
  final double cluster;

  /// El plazo de la pregunta.
  final int days;

  /// Plazo más corto para las preguntas que se abren solas.
  final int? probeDays;
  final String source;
  final String url;
  final DateTime checked;

  /// La cuenta en palabras: «6 en 5 años».
  final String fact;
  final String note;
  final ResolutionRule rule;
  final Set<SituationDomain> domains;
  final List<String> words;
  final Set<String> places;

  /// ¿Tiene sentido que las señales de ahora la muevan? A un terremoto, no.
  final bool adjustable;

  int get observedDays => to.difference(from).inDays + 1;

  RateEstimate estimate(int days) => n != null
      ? RatesMath.share(k: k, n: n!, stepDays: stepDays!, days: days.toDouble())
      : RatesMath.atLeastOne(k: k / cluster, observedDays: observedDays.toDouble(), days: days.toDouble());

  String questionIn(int days) => '$question (${BaseRates.span(days)})';

  /// ¿Va de esto una situación? Coincide la capa, el lugar y alguna palabra.
  bool fits(Situation s) {
    if (!domains.contains(s.domain) && !s.also.any(domains.contains)) return false;
    if (places.isNotEmpty && !s.places.any(places.contains)) return false;
    if (words.isEmpty) return true;
    // De qué va: el título y lo que se juega, sin el último titular. Un
    // titular suelto entre veinte no convierte la situación en otra cosa.
    if (speaksOf('${s.title} ${s.summary.split('Lo último:').first}')) return true;
    final hits = s.evidence.where((e) => speaksOf(e.title)).length;
    return hits > 0 && (hits >= 2 || s.evidence.length <= 3) && hits * 4 >= s.evidence.length;
  }

  /// ¿Habla este texto de la pregunta?
  bool speaksOf(String text) {
    if (words.isEmpty) return true;
    final t = ' ${text.toLowerCase()} ';
    return words.any((w) => _has(t, w));
  }

  /// Las palabras cortas, enteras («war» no está en «software»).
  static bool _has(String text, String w) =>
      w.length > 5 ? text.contains(w) : RegExp('(^|[^\\p{L}\\p{N}])${RegExp.escape(w)}', unicode: true).hasMatch(text);

  static BaseRate? fromJson(Object? j) {
    if (j is! Map) return null;
    final rule = ResolutionRule.fromJson(j['rule']);
    final from = DateTime.tryParse('${j['from']}T00:00:00Z');
    final to = DateTime.tryParse('${j['to']}T00:00:00Z');
    final checked = DateTime.tryParse('${j['checked']}T00:00:00Z');
    final m = j['match'];
    if (rule == null || from == null || to == null || checked == null || m is! Map) return null;
    if (j['id'] is! String || j['k'] is! int || j['days'] is! int) return null;
    return BaseRate(
      id: j['id'] as String,
      question: '${j['q']}',
      k: j['k'] as int,
      from: from,
      to: to,
      n: j['n'] as int?,
      stepDays: (j['step'] as num?)?.toDouble(),
      cluster: (j['cluster'] as num?)?.toDouble() ?? 1,
      days: j['days'] as int,
      probeDays: j['probe'] as int?,
      source: '${j['source']}',
      url: '${j['url']}',
      checked: checked,
      fact: '${j['fact']}',
      note: '${j['note'] ?? ''}',
      rule: rule,
      domains: {
        for (final d in (m['domains'] as List? ?? const []))
          for (final v in SituationDomain.values)
            if (v.name == d) v,
      },
      words: [for (final w in (m['words'] as List? ?? const [])) '$w'.toLowerCase()],
      places: {for (final p in (m['places'] as List? ?? const [])) '$p'},
      adjustable: j['adjust'] == true,
    );
  }
}

abstract final class BaseRates {
  static const asset = 'assets/intel/base_rates.json';

  /// Nunca se da menos ni más que esto: con cuentas así, nada es imposible
  /// ni seguro.
  static const floor = 0.02;
  static const ceiling = 0.90;

  /// Tope de lo que pueden mover las señales de ahora (en momios).
  static const maxRatio = 2.0;

  static List<BaseRate> _table = const [];
  static List<BaseRate> get table => _table;
  static bool get loaded => _table.isNotEmpty;

  /// Pronósticos ya comprobados de cada clase (lo pone al día el libro).
  static Map<String, int> scored = const {};

  /// Lee la tabla. La llama el módulo de pronósticos al arrancar.
  static Future<void> load([Future<String> Function(String path)? read]) async {
    if (loaded) return;
    use(await (read ?? rootBundle.loadString)(asset).timeout(const Duration(seconds: 10)));
  }

  static void use(String raw) {
    final j = jsonDecode(raw);
    _table = [
      for (final r in (j is Map ? j['rates'] : null) as List? ?? const []) ?BaseRate.fromJson(r),
    ];
  }

  static BaseRate? byId(String id) => _table.where((r) => r.id == id).firstOrNull;

  /// La clase de una situación. La primera que encaja: la tabla va de lo
  /// concreto a lo general.
  static BaseRate? rateFor(Situation s) => _table.where((r) => r.fits(s)).firstOrNull;

  /// Cuánto pueden mover una probabilidad las señales de ahora.
  ///
  /// No hay ningún estudio que mida estas razones: son criterio nuestro, a
  /// propósito pequeñas, y por eso se puntúan aparte en el libro. Cada origen
  /// independiente cuenta una vez (×1,5 si es oficial, una medición o una
  /// decisión costosa; ×1,2 si es prensa); lo que va en contra resta igual.
  /// Las redes y las declaraciones no mueven nada.
  ///
  /// Con [about], solo cuentan las pruebas que hablan de esa pregunta: que el
  /// GPS falle no dice nada de si se cortará un cable.
  static double ratio(Situation s, {BaseRate? about}) {
    final evidence = [
      for (final e in s.evidence)
        if (about == null || about.speaksOf(e.title)) e,
    ];
    double weight(EvidenceKind k) => switch (k) {
      EvidenceKind.official || EvidenceKind.measurement || EvidenceKind.costly => 1.5,
      EvidenceKind.press => 1.2,
      EvidenceKind.social || EvidenceKind.words => 1,
    };
    double side({required bool against}) {
      final byOrigin = <String, double>{};
      for (final e in evidence.where((e) => e.against == against)) {
        byOrigin[e.origin] = math.max(byOrigin[e.origin] ?? 1, weight(e.kind));
      }
      return byOrigin.values.fold(1.0, (a, b) => a * b);
    }

    // El primer origen es la propia noticia que abre la situación: con uno
    // solo no hay nada que añadir a la frecuencia normal.
    final origins = {for (final e in evidence) if (!e.against && !e.kind.cheap) e.origin};
    final up = origins.length < 2 ? 1.0 : side(against: false);
    return (up / side(against: true)).clamp(1 / maxRatio, maxRatio);
  }

  /// La probabilidad de que vuelva a pasar algo así, o null si no hay una
  /// frecuencia comprobada ([reasonWithout] dice por qué).
  static SituationOutlook? outlookFor(Situation s, DateTime now) {
    if (s.closed) return null;
    final r = rateFor(s);
    if (r == null) return null;
    return outlookOf(r, lr: r.adjustable ? ratio(s, about: r) : 1.0);
  }

  /// La probabilidad de una clase de pregunta. [lr]: cuánto la mueven las
  /// señales de ahora (1: nada). [series]: a qué serie del libro pertenece.
  static SituationOutlook outlookOf(BaseRate r, {double lr = 1, String series = 'sit'}) {
    final e = r.estimate(r.days);
    double fit(double p) => RatesMath.shift(p, lr).clamp(floor, ceiling);
    final x = lr.toStringAsFixed(1).replaceAll('.', ',');
    return SituationOutlook(
      forecastId: '$series:${r.id}',
      question: r.question,
      p: fit(e.p),
      low: fit(e.low),
      high: fit(e.high),
      baseRate: e.p.clamp(floor, ceiling),
      horizon: Duration(days: r.days),
      scored: scored[r.id] ?? 0,
      basis: [
        'Lo normal: ${r.fact} (${r.source}).',
        if (lr > 1.05)
          'La subimos (×$x en momios) por los orígenes independientes que hablan de esto ahora. Es criterio nuestro, con tope y aún sin probar.'
        else if (lr < 0.95)
          'La bajamos (×$x en momios) por lo que va en contra. Es criterio nuestro, con tope y aún sin probar.'
        else
          'Es la frecuencia normal, sin ajustar por lo de ahora.',
        if (r.note.isNotEmpty) r.note,
      ].join(' '),
    );
  }

  /// Por qué no hay porcentaje (null: sí lo hay).
  static String? reasonWithout(Situation s) {
    if (s.closed) return 'La situación está cerrada.';
    if (!loaded) return 'La tabla de frecuencias aún no se ha cargado.';
    if (rateFor(s) != null) return null;
    return switch (s.domain) {
      SituationDomain.military =>
        'No podemos estimarla: ningún modelo publicado acierta cuándo empieza una guerra en un país en paz. '
            'Mira qué señales se salen de lo normal.',
      SituationDomain.cbrn => 'No hay una frecuencia pública comprobada. Un número aquí sería inventado.',
      SituationDomain.economic => 'No tenemos una frecuencia comprobada para esto. Los mercados cambian demasiado para prometer un número.',
      _ => 'No tenemos una frecuencia comprobada para algo así, y no nos la inventamos.',
    };
  }

  static String span(int days) => switch (days) {
    365 => 'en los próximos 12 meses',
    1 => 'en el próximo día',
    _ => 'en los próximos $days días',
  };
}
