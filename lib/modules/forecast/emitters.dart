import '../../core/base_rates.dart';
import '../../core/brain.dart';
import '../../core/countries.dart';
import '../../core/events.dart';
import '../../core/forecast.dart';
import '../../core/personal.dart';
import '../../core/situation.dart';
import '../../core/track_record.dart';
import '../../core/warning.dart';
import 'resolver.dart';

/// Quién hace pronósticos y cómo quedan apuntados. Cada serie tiene como
/// mucho uno abierto: dos situaciones con la misma pregunta son una apuesta.
abstract final class Emitters {
  static const source = 'forecast';

  static String stamp(DateTime t) => t.toUtc().toIso8601String().substring(0, 10).replaceAll('-', '');

  static String _criterion(BaseRate r) => switch (r.rule.kind) {
    ResolutionKind.quake => 'Sí, si USGS o GDACS publican uno de esa magnitud dentro del plazo.',
    ResolutionKind.swpc => 'Sí, si NOAA mide ese nivel dentro del plazo.',
    ResolutionKind.newItem => 'Sí, si aparece en la lista oficial uno que no estaba al abrir la pregunta.',
    ResolutionKind.east => 'Sí, si una fuente oficial y otra distinta cuentan un daño ocurrido dentro del plazo.',
    _ => 'La app no puede comprobarlo sola: tienes que decirlo tú. Si nadie lo hace, se anula.',
  };

  /// Las preguntas fijas, abiertas una detrás de otra pase lo que pase: dan
  /// historial también en épocas tranquilas. Solo las que se comprueban solas,
  /// y solo si su fuente responde ahora.
  static List<RegisterForecast> fixed(DateTime now, WorldSnapshot w, bool Function(String series) hasOpen, {bool east = false}) => [
    for (final r in BaseRates.table)
      if (r.rule.automatic && !hasOpen('base:${r.id}') && (r.rule.kind == ResolutionKind.east ? east : _alive(w, r.rule.feed)))
        _ofRate(r, now, w, days: r.probeDays ?? r.days, series: 'base:${r.id}', emitter: 'base'),
  ];

  static bool _alive(WorldSnapshot w, String feed) => w.feeds.any((f) => f.id == feed && f.ok);

  static RegisterForecast _ofRate(
    BaseRate r,
    DateTime now,
    WorldSnapshot? w, {
    required int days,
    required String series,
    required String emitter,
    double? p,
    double? base,
  }) {
    final e = r.estimate(days).p.clamp(BaseRates.floor, BaseRates.ceiling);
    return RegisterForecast(
      source: source,
      at: now,
      id: '$series@${stamp(now)}',
      question: r.questionIn(days),
      criterion: _criterion(r),
      refClass: r.id,
      probability: p ?? e,
      baseRate: base ?? e,
      resolveBy: now.add(Duration(days: days)),
      rule: r.rule,
      known: w == null ? const [] : Resolver.known(r.rule, w),
      emitter: emitter,
    );
  }

  /// De las situaciones abiertas con probabilidad. Se congela la primera: la
  /// pregunta es «desde hoy», y cambiarla a mitad de plazo sería otra.
  static List<RegisterForecast> situations(
    SituationBoard b,
    DateTime now,
    WorldSnapshot? w,
    bool Function(String series) hasOpen,
  ) {
    final out = <String, RegisterForecast>{};
    for (final s in b.situations) {
      final o = s.outlook;
      if (o == null || s.closed || hasOpen(o.forecastId) || out.containsKey(o.forecastId)) continue;
      final r = BaseRates.byId(o.forecastId.replaceFirst('sit:', ''));
      // Lo que se compara con una lista necesita haberla visto.
      if (r != null && r.rule.kind == ResolutionKind.newItem && (w == null || !_alive(w, r.rule.feed))) continue;
      out[o.forecastId] = r != null
          ? _ofRate(r, now, w, days: o.horizon.inDays, series: o.forecastId, emitter: 'situation', p: o.p, base: o.baseRate)
          : RegisterForecast(
              source: source,
              at: now,
              id: '${o.forecastId}@${stamp(now)}',
              question: o.question,
              criterion: 'La app no puede comprobarlo sola: tienes que decirlo tú. Si nadie lo hace, se anula.',
              refClass: o.forecastId,
              probability: o.p,
              baseRate: o.baseRate,
              resolveBy: now.add(o.horizon),
              rule: const ResolutionRule(kind: ResolutionKind.manual),
              emitter: 'situation',
            );
    }
    return out.values.toList();
  }

  /// De las amenazas con una frecuencia comprobada. Si la misma pregunta ya
  /// está abierta por una situación, no se apuesta dos veces.
  static List<RegisterForecast> threats(ThreatBoard b, DateTime now, WorldSnapshot? w, bool Function(String series) hasOpen) {
    final out = <String, RegisterForecast>{};
    for (final t in b.threats) {
      final o = t.outlook;
      if (o == null || !o.forecastId.startsWith('amenaza:')) continue;
      final r = BaseRates.byId(o.forecastId.substring('amenaza:'.length));
      if (r == null || out.containsKey(r.id) || hasOpen(o.forecastId) || hasOpen('sit:${r.id}')) continue;
      if (r.rule.kind == ResolutionKind.newItem && (w == null || !_alive(w, r.rule.feed))) continue;
      out[r.id] = _ofRate(r, now, w, days: r.days, series: o.forecastId, emitter: 'threats', p: o.p, base: o.baseRate);
    }
    return out.values.toList();
  }

  /// Las hipótesis de país. Son palabras: solo llevan número cuando esa
  /// palabra se lo ha ganado con casos comprobados.
  static List<RegisterForecast> foresight(PersonalState s, DateTime now, Forecast? Function(String id) had) => [
    for (final c in s.forecasts)
      ?_ofCall(c, s.forecasts, now, had),
  ];

  static RegisterForecast? _ofCall(CountryCall c, List<CountryCall> record, DateTime now, Forecast? Function(String id) had) {
    final id = 'foresight:${c.country}:${c.hypothesis}@${stamp(c.at)}';
    final before = had(id);
    final outcome = switch (c.outcome) {
      ForecastOutcome.open => null,
      ForecastOutcome.happened => true,
      ForecastOutcome.didNot => false,
    };
    if (before != null && (!before.open || outcome == null)) return null;
    // Lo de antes de este libro entra sin número: ponérselo ahora sería hacer
    // trampa con lo que ya se sabe.
    final p = before == null && outcome == null ? TrackRecord.probability(c.likelihood, record) : null;
    final f = Forecast(
      id: id,
      question: '${c.countryName}: ${c.title}',
      criterion:
          'Sí, si en 30 días aparece en el país un acto que no estaba: una evacuación, el cielo cerrado, un corte de internet, la moneda hundiéndose…',
      refClass: 'foresight:${c.likelihood.name}',
      createdAt: c.at,
      resolveBy: c.due,
      history: [if (p != null) (at: c.at, p: p)],
      word: c.likelihood.label,
      rule: const ResolutionRule(kind: ResolutionKind.other),
      emitter: 'foresight',
      outcome: outcome,
      resolvedAt: outcome == null ? null : c.due,
    );
    return RegisterForecast.whole(f, source: source, at: now);
  }

  /// Los pronósticos de VIEWS que se apuntan: pocos, los que más lo merecen.
  static const maxViews = 5;

  /// VIEWS (Uppsala y PRIO) no se puede comprobar desde el móvil: el recuento
  /// de UCDP llega meses después y no lo leemos. Se apuntan para tenerlos a la
  /// vista y, si nadie los resuelve, se anulan.
  static List<RegisterForecast> views(WarningBoard b, DateTime now, Forecast? Function(String id) had) {
    final list = [
      for (final c in b.countries)
        if (c.views case final v? when v.year > 0 && v.month > 0 && v.probability >= 0.05) (c: c, v: v),
    ]..sort((x, y) => y.v.probability.compareTo(x.v.probability));
    return [
      for (final (:c, :v) in list.take(maxViews))
        if (DateTime.utc(v.year, v.month + 1) case final end when end.isAfter(now))
          if ('views:${c.code}@${v.year}${v.month.toString().padLeft(2, '0')}' case final id when had(id) == null)
            RegisterForecast(
              source: source,
              at: now,
              id: id,
              question:
                  '¿Habrá 25 muertos o más por conflicto armado en ${Countries.byCode(c.code)?.name ?? c.name} en ${v.month}/${v.year}? (modelo VIEWS)',
              criterion: 'El recuento de UCDP para ese mes. La app no lo lee: si nadie lo comprueba, se anula.',
              refClass: 'views',
              probability: v.probability.clamp(BaseRates.floor, 0.98),
              resolveBy: end,
              rule: const ResolutionRule(kind: ResolutionKind.manual),
              emitter: 'views',
            ),
    ];
  }
}
