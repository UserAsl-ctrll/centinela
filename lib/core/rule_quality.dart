/// Cuánto se puede fiar uno de cada regla, y hasta dónde la dejamos subir.
///
/// Hay tres clases de regla:
/// - la que repite lo que dice una autoridad o mide tu propio móvil;
/// - la que cuenta un hecho (suena si lo sostienen dos orígenes, y eso lo
///   decide el mostrador);
/// - la que **deduce** algo que aún no ha pasado. Esta solo puede sonar si en
///   el histórico ha acertado al menos [RuleQuality.target], con
///   [RuleQuality.minN] casos o más. Hoy no lo cumple ninguna.
///
/// Las cuentas salen de reproducir crisis y falsas alarmas reales
/// (docs/RETROCESO.md). Una prueba comprueba que estos números son los que da
/// el motor: si el motor cambia, hay que ponerlos al día.
library;

import 'rates_math.dart';
import 'situation.dart';

enum RuleBasis { authority, fact, inference }

/// Tus votos sobre una familia de avisos.
class RuleVotes {
  const RuleVotes({required this.noise, required this.total});
  final int noise;
  final int total;

  /// Con menos votos que esto no cambia nada.
  static const minVotes = 5;

  /// Los votos más viejos dejan de contar: una regla puede recuperarse.
  static const keep = Duration(days: 90);

  bool get lowers => total >= minVotes && noise * 2 > total;
}

class RuleQuality {
  const RuleQuality._({
    required this.ruleId,
    required this.family,
    required this.basis,
    required this.hits,
    required this.n,
    required this.maxTier,
    required this.lowered,
    required this.note,
  });
  final String ruleId;
  final String family;
  final RuleBasis basis;

  /// Aciertos y casos del histórico (0 casos: sin medir).
  final int hits;
  final int n;

  /// Hasta dónde puede subir.
  final ActionTier maxTier;

  /// Ha bajado un nivel por tus votos de ruido.
  final bool lowered;
  final String note;

  /// Lo que se exige para que una deducción suene.
  static const target = 0.95;
  static const minN = 20;

  double? get precision => n == 0 ? null : hits / n;
  double? get low => n == 0 ? null : RatesMath.jeffreys(hits, n).low;
  double? get high => n == 0 ? null : RatesMath.jeffreys(hits, n).high;
  bool get maySound => maxTier.index >= ActionTier.act.index;

  /// En una frase, con el margen y el tamaño de la muestra.
  String get summary {
    if (n == 0) return note;
    String pc(double v) => '${(v * 100).round()} %';
    return 'En el histórico acertó $hits de $n (${pc(precision!)}; con tan pocos casos, entre ${pc(low!)} y ${pc(high!)}). $note';
  }

  /// Aciertos y casos de cada deducción. No se tocan a mano: los da
  /// `Retro.table()` y los comprueba test/forecast/retro_test.dart.
  static const measured = <String, ({int hits, int n})>{
    'foresight:possible': (hits: 6, n: 30),
    'foresight:likely': (hits: 2, n: 7),
    'foresight:very_likely': (hits: 1, n: 1),
    'signal:evacuation': (hits: 6, n: 28),
    'signal:airspace': (hits: 2, n: 4),
  };

  /// Qué deducción medida hay detrás de cada aviso.
  static const _behind = {
    'family:2': 'foresight:possible',
    'family:3': 'foresight:likely',
    'family:4': 'foresight:very_likely',
  };

  static const _inference = {'foresight', 'signal', 'family', 'personal', 'tension'};
  static const _authority = {'world:cap', 'mesh', 'battery_critical', 'battery_low', 'return_critical', 'return_warning'};

  /// Familias que han bajado por tus votos (las pone al día el mostrador).
  static Set<String> loweredFamilies = const {};

  /// `watch:news:…` es `watch:news`; `world:near:gdacs:…` es `world:gdacs`.
  static String familyOf(String ruleId) {
    final p = [for (final x in ruleId.split(':')) if (x != 'near') x];
    return p.length > 1 && (p.first == 'watch' || p.first == 'world') ? '${p[0]}:${p[1]}' : p.first;
  }

  static RuleQuality of(String ruleId) {
    final family = familyOf(ruleId);
    final basis = ruleId.startsWith('watch:east:regime') || _inference.contains(family)
        ? RuleBasis.inference
        : _authority.contains(family)
        ? RuleBasis.authority
        : RuleBasis.fact;
    final m = basis == RuleBasis.inference ? measured[_behind[ruleId] ?? ruleId] : null;
    final hits = m?.hits ?? 0, n = m?.n ?? 0;
    final proven = n >= minN && hits / n >= target;
    var tier = switch (basis) {
      RuleBasis.authority => ActionTier.official,
      RuleBasis.fact => ActionTier.act,
      RuleBasis.inference when proven => ActionTier.act,
      // Falla más que acierta, con casos de sobra para verlo: solo se enseña.
      RuleBasis.inference when n >= minN && hits * 2 < n => ActionTier.watch,
      RuleBasis.inference => ActionTier.prepare,
    };
    // Lo que dice una autoridad o tu propio móvil no se baja con votos.
    final down = basis != RuleBasis.authority && loweredFamilies.contains(family);
    if (down) tier = tier.index > ActionTier.prepare.index ? ActionTier.prepare : ActionTier.watch;
    return RuleQuality._(
      ruleId: ruleId,
      family: family,
      basis: basis,
      hits: hits,
      n: n,
      maxTier: tier,
      lowered: down,
      note: down
          ? 'La marcaste como ruido varias veces: ha bajado un nivel y no suena.'
          : switch (basis) {
              RuleBasis.authority => 'Lo dice una autoridad o lo mide tu móvil: suena.',
              RuleBasis.fact => 'Cuenta un hecho: suena si es oficial o lo sostienen dos orígenes independientes.',
              RuleBasis.inference when proven => 'Cumple lo exigido para sonar.',
              RuleBasis.inference when n == 0 => 'Es una deducción sin medir: no hay histórico con el que comprobarla, así que no suena.',
              RuleBasis.inference => 'Es una deducción y no llega al 95 % con $minN casos: no suena.',
            },
    );
  }

  /// Las reglas medidas, para enseñarlas.
  static List<RuleQuality> get all => [for (final id in measured.keys) of(id)];
}
