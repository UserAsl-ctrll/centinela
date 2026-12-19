import 'events.dart';

/// Historial de aciertos: cada vez que Centinela dice que algo es probable,
/// lo apunta con su plazo y, al vencer, comprueba si pasó. Así se ve, con
/// datos, cuánto acierta, en vez de pedir que se le crea.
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

class Forecast {
  const Forecast({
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

  Forecast copyWith({Set<SignalKind>? seenKinds, ForecastOutcome? outcome}) => Forecast(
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

  static Forecast? fromJson(Object? raw) {
    try {
      final j = raw! as Map;
      Set<SignalKind> kinds(Object? l) => {
        for (final n in (l as List? ?? const []))
          for (final k in SignalKind.values)
            if (k.name == n) k,
      };
      DateTime t(Object? ms) => DateTime.fromMillisecondsSinceEpoch(ms! as int, isUtc: true);
      return Forecast(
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

  /// Lo que debería acertar si está bien calibrado.
  double get expected => TrackRecord.probability(likelihood);
  double? get rate => resolved == 0 ? null : hits / resolved;
}

abstract final class TrackRecord {
  /// Plazo con el que se juzga cada previsión.
  static const horizon = Duration(days: 30);
  static const maxKept = 200;

  /// Lo que significa cada palabra en probabilidad (escala del NIC de EE. UU.,
  /// la misma que usan las palabras de la app).
  static double probability(Likelihood l) => switch (l) {
    Likelihood.veryUnlikely => 0.1,
    Likelihood.unlikely => 0.25,
    Likelihood.evenChance => 0.5,
    Likelihood.likely => 0.7,
    Likelihood.veryLikely => 0.9,
  };

  /// Apunta lo nuevo, anota lo que aparece y cierra lo que vence.
  static List<Forecast> update(List<Forecast> record, List<WorldHypothesisSet> sets, DateTime now) {
    final byCountry = {for (final s in sets) s.country: s};
    final out = <Forecast>[];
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
        Forecast(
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

  static List<TrackStats> stats(List<Forecast> record) => [
    for (final l in [Likelihood.likely, Likelihood.veryLikely])
      TrackStats(
        likelihood: l,
        resolved: record.where((f) => f.likelihood == l && f.outcome != ForecastOutcome.open).length,
        hits: record.where((f) => f.likelihood == l && f.outcome == ForecastOutcome.happened).length,
      ),
  ];

  /// Puntuación de Brier (0 = perfecto, 0,25 = como tirar una moneda). Null sin datos.
  static double? brier(List<Forecast> record) {
    final done = record.where((f) => f.outcome != ForecastOutcome.open).toList();
    if (done.isEmpty) return null;
    var sum = 0.0;
    for (final f in done) {
      final p = probability(f.likelihood);
      final o = f.outcome == ForecastOutcome.happened ? 1.0 : 0.0;
      sum += (p - o) * (p - o);
    }
    return sum / done.length;
  }
}
