import 'events.dart';

/// Seguimiento de las hipótesis de país: cada vez que Centinela dice que algo
/// es probable, lo apunta con su plazo y, al vencer, comprueba si pasó. El
/// resultado va al libro común de pronósticos (`ForecastBook`).
///
/// «Probable» es una palabra, no un porcentaje. Hasta que haya
/// [TrackRecord.minCalibrated] casos comprobados no se convierte en número:
/// se enseña «sin calibrar».
///
/// Criterio automático (sencillo y a la vista): una hipótesis de escalada o
/// de crisis se da por cumplida si, dentro del plazo, aparece en ese país un
/// tipo de acto que no estaba cuando se dijo (una evacuación, el cielo
/// cerrado, un corte de internet, la moneda hundiéndose…). Si no aparece
/// ninguno, no pasó.
enum ForecastOutcome {
  open('Abierta'),
  happened('Pasó'),
  didNot('No pasó');

  const ForecastOutcome(this.label);
  final String label;
}

class CountryCall {
  const CountryCall({
    required this.country,
    required this.countryName,
    required this.hypothesis,
    required this.title,
    required this.likelihood,
    required this.at,
    required this.due,
    required this.startKinds,
    this.seenKinds = const {},
    this.outcome = ForecastOutcome.open,
  });
  final String country;
  final String countryName;
  final String hypothesis;
  final String title;
  final Likelihood likelihood;
  final DateTime at;
  final DateTime due;

  /// Tipos de acto que había cuando se dijo, y los que han aparecido después.
  final Set<SignalKind> startKinds;
  final Set<SignalKind> seenKinds;
  final ForecastOutcome outcome;

  /// Actos nuevos (lo que confirma).
  Set<SignalKind> get newActs => {
    for (final k in seenKinds.difference(startKinds))
      if (k.isAction) k,
  };

  CountryCall copyWith({Set<SignalKind>? seenKinds, ForecastOutcome? outcome}) => CountryCall(
    country: country,
    countryName: countryName,
    hypothesis: hypothesis,
    title: title,
    likelihood: likelihood,
    at: at,
    due: due,
    startKinds: startKinds,
    seenKinds: seenKinds ?? this.seenKinds,
    outcome: outcome ?? this.outcome,
  );

  Map<String, Object?> toJson() => {
    'c': country,
    'cn': countryName,
    'h': hypothesis,
    't': title,
    'l': likelihood.name,
    'at': at.millisecondsSinceEpoch,
    'due': due.millisecondsSinceEpoch,
    'sk': [for (final k in startKinds) k.name],
    'seen': [for (final k in seenKinds) k.name],
    'o': outcome.name,
  };

  static CountryCall? fromJson(Object? raw) {
    try {
      final j = raw! as Map;
      Set<SignalKind> kinds(Object? l) => {
        for (final n in (l as List? ?? const []))
          for (final k in SignalKind.values)
            if (k.name == n) k,
      };
      DateTime t(Object? ms) => DateTime.fromMillisecondsSinceEpoch(ms! as int, isUtc: true);
      return CountryCall(
        country: j['c'] as String,
        countryName: j['cn'] as String,
        hypothesis: j['h'] as String,
        title: j['t'] as String,
        likelihood: Likelihood.values.byName(j['l'] as String),
        at: t(j['at']),
        due: t(j['due']),
        startKinds: kinds(j['sk']),
        seenKinds: kinds(j['seen']),
        outcome: ForecastOutcome.values.byName(j['o'] as String),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Aciertos por grado de confianza.
class TrackStats {
  const TrackStats({required this.likelihood, required this.resolved, required this.hits});
  final Likelihood likelihood;
  final int resolved;
  final int hits;

  /// El porcentaje que se ha ganado esta palabra; null: sin calibrar.
  double? get calibrated => resolved < TrackRecord.minCalibrated ? null : (hits + 0.5) / (resolved + 1);
  double? get rate => resolved == 0 ? null : hits / resolved;
}

abstract final class TrackRecord {
  /// Plazo con el que se juzga cada previsión.
  static const horizon = Duration(days: 30);
  static const maxKept = 200;

  /// Casos comprobados que hacen falta para dar un porcentaje a una palabra.
  static const minCalibrated = 20;

  /// La probabilidad que hay detrás de una palabra, sacada de lo que ha pasado
  /// las otras veces que se dijo. Null: sin calibrar, y no se da número.
  static double? probability(Likelihood l, List<CountryCall> record) =>
      stats(record).where((s) => s.likelihood == l).firstOrNull?.calibrated;

  /// Apunta lo nuevo, anota lo que aparece y cierra lo que vence.
  static List<CountryCall> update(List<CountryCall> record, List<WorldHypothesisSet> sets, DateTime now) {
    final byCountry = {for (final s in sets) s.country: s};
    final out = <CountryCall>[];
    for (final f in record) {
      if (f.outcome != ForecastOutcome.open) {
        out.add(f);
        continue;
      }
      final s = byCountry[f.country];
      var g = s == null ? f : f.copyWith(seenKinds: {...f.seenKinds, ...s.signals});
      if (!now.isBefore(g.due)) {
        g = g.copyWith(outcome: g.newActs.isNotEmpty ? ForecastOutcome.happened : ForecastOutcome.didNot);
      }
      out.add(g);
    }
    for (final s in sets) {
      final h = s.top;
      if (h.id == 'routine' || h.likelihood.index < Likelihood.likely.index) continue;
      final already = out.any((f) => f.outcome == ForecastOutcome.open && f.country == s.country && f.hypothesis == h.id);
      if (already) continue;
      out.add(
        CountryCall(
          country: s.country,
          countryName: s.countryName,
          hypothesis: h.id,
          title: h.title,
          likelihood: h.likelihood,
          at: now,
          due: now.add(horizon),
          startKinds: s.signals,
          seenKinds: s.signals,
        ),
      );
    }
    out.sort((a, b) => b.at.compareTo(a.at));
    return out.length > maxKept ? out.sublist(0, maxKept) : out;
  }

  static List<TrackStats> stats(List<CountryCall> record) => [
    for (final l in [Likelihood.likely, Likelihood.veryLikely])
      TrackStats(
        likelihood: l,
        resolved: record.where((f) => f.likelihood == l && f.outcome != ForecastOutcome.open).length,
        hits: record.where((f) => f.likelihood == l && f.outcome == ForecastOutcome.happened).length,
      ),
  ];
}
