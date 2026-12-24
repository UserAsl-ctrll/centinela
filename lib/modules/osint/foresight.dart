import '../../core/countries.dart';
import '../../core/events.dart';
import '../../core/geo.dart';
import 'military.dart';

/// Motor de hipótesis: junta las señales de cada país y propone explicaciones
/// que compiten entre sí (análisis de hipótesis competitivas, Heuer), siempre
/// con la de "precaución o coincidencia". Cada una dice qué la apoya, qué la
/// contradice y qué falta para confirmarla, con su confianza en palabras.
///
/// Reglas de la casa:
///  - Lo que se hace (evacuar, cerrar el cielo, hundirse la moneda) pesa más
///    que lo que se dice o se apuesta ([SignalKind.weight]).
///  - Hacen falta al menos dos tipos de señal distintos en [window]: una sola
///    es ruido.
///  - Nunca "seguro": como mucho, "muy probable". Las hipótesis no se
///    reparten por la malla ni se presentan como hechos.
///
/// Después, el nivel de alerta para tu familia, con qué hacer en cada uno.
extension on WorldItem {
  double get kindWeight => Foresight.kindOf(this)?.weight ?? 0;
}

abstract final class Foresight {
  /// Señales que cuentan juntas.
  static const window = Duration(days: 21);

  /// Tipo de señal de cada suceso (null = no cuenta para las hipótesis).
  static SignalKind? kindOf(WorldItem i) => switch (i.feed) {
    'state' when i.id.endsWith(':od') => SignalKind.evacuation,
    'state' when i.level.index >= WorldLevel.elevated.index => SignalKind.travelBan,
    'easa' => SignalKind.airspace,
    'fx' => SignalKind.currency,
    'ioda' => SignalKind.blackout,
    'poly' => SignalKind.forecast,
    'adsb' => SignalKind.militaryAir,
    'sky' => SignalKind.airspace,
    'ships' => SignalKind.shipping,
    'gdacs' || 'usgs' || 'emsc' || 'eonet' || 'cap' when i.level.index >= WorldLevel.high.index => SignalKind.disaster,
    _ => null,
  };

  static List<WorldHypothesisSet> evaluate(
    List<WorldItem> items,
    DateTime now, {
    GeoPoint? here,
    Map<String, double> press = const {},
  }) {
    final byCountry = <String, List<WorldItem>>{};
    for (final i in items) {
      final c = i.country;
      // Los avisos de embajadas y de espacio aéreo siguen vigentes aunque sean viejos.
      final stale = now.difference(i.at) > window && i.feed != 'state' && i.feed != 'easa';
      if (c == null || kindOf(i) == null || stale) {
        continue;
      }
      byCountry.putIfAbsent(c, () => []).add(i);
    }
    // La actividad aérea militar es de una zona, no de un país: se suma a los
    // países de la zona que ya tienen otra señal (sola no abre caso).
    for (final i in items.where((i) => i.feed == 'adsb' && now.difference(i.at) <= window)) {
      final t = MilitaryAir.theater(i.id.split(':')[1]);
      for (final c in t?.countries ?? const <String>{}) {
        byCountry[c]?.add(i);
      }
    }
    final out = <WorldHypothesisSet>[];
    for (final MapEntry(key: code, value: list) in byCountry.entries) {
      final kinds = {for (final i in list) kindOf(i)!};
      // Dos tipos distintos, o una evacuación sola: es la acción más cara y la
      // que más se adelanta (Ucrania 2022: un mes antes; ver casebook.dart).
      if (kinds.length < 2 && !kinds.contains(SignalKind.evacuation)) continue;
      final country = Countries.byCode(code);
      out.add(
        WorldHypothesisSet(
          country: code,
          countryName: country?.name ?? code,
          signals: kinds,
          hypotheses: _hypotheses(kinds, list, now, press: press[code], name: country?.name ?? code),
          evidence: [...list]..sort((a, b) => b.kindWeight.compareTo(a.kindWeight)),
          distanceKm: here == null || country == null ? null : Geo.distanceM(here, country.center) / 1000,
          press: press[code],
        ),
      );
    }
    out.sort((a, b) => b.top.likelihood.index - a.top.likelihood.index);
    return out;
  }

  static List<WorldHypothesis> _hypotheses(
    Set<SignalKind> k,
    List<WorldItem> items,
    DateTime now, {
    double? press,
    String name = '',
  }) {
    final reading = press == null ? null : PressReading.of(k, press);
    final x = press?.toStringAsFixed(1).replaceAll('.', ',');
    String said(SignalKind s) => items.where((i) => kindOf(i) == s).map((i) => i.title).first;
    final recentAir = items.any((i) => i.feed == 'easa' && i.level == WorldLevel.high);
    final rising = items.any((i) => i.change != WorldChange.none);
    final t = timing(items, now);

    // H1: escalada armada o de seguridad.
    final h1For = <String>[
      if (k.contains(SignalKind.evacuation)) said(SignalKind.evacuation),
      if (k.contains(SignalKind.airspace)) said(SignalKind.airspace),
      if (k.contains(SignalKind.forecast)) said(SignalKind.forecast),
      if (k.contains(SignalKind.travelBan)) said(SignalKind.travelBan),
      if (k.contains(SignalKind.blackout)) said(SignalKind.blackout),
      if (k.contains(SignalKind.militaryAir)) said(SignalKind.militaryAir),
      if (k.contains(SignalKind.shipping)) said(SignalKind.shipping),
    ];
    if (t.accelerating) h1For.add('Las señales se aceleran: varias en menos de una semana.');
    if (reading == PressReading.silence) {
      h1For.add('La prensa mundial apenas habla de conflicto en $name (×$x de lo normal) mientras los hechos se acumulan: así empezó Yom Kipur.');
    }
    if (t.sequence) h1For.add('Siguen el orden típico de una escalada: avisos, luego evacuación, luego cielo cerrado.');
    final h1Against = <String>[
      if (!k.contains(SignalKind.airspace)) 'El espacio aéreo sigue abierto para las aerolíneas europeas.',
      if (!k.contains(SignalKind.evacuation)) 'Ningún gobierno ha ordenado evacuar a su personal.',
      if (!rising) 'Nada ha empeorado desde la última vuelta.',
      if (t.chronic) 'Todos los avisos tienen más de seis meses: situación crónica, no nueva.',
      if (reading == PressReading.noise) 'Mucho ruido en la prensa (×$x de lo normal) y ningún hecho: las palabras no son actos.',
    ];
    final double h1Score =
        (k.contains(SignalKind.evacuation) ? 3.0 : 0.0) +
        (k.contains(SignalKind.airspace) ? (recentAir ? 2.5 : 1.5) : 0.0) +
        (k.contains(SignalKind.forecast) ? 1.0 : 0.0) +
        (k.contains(SignalKind.travelBan) ? 1.0 : 0.0) +
        (k.contains(SignalKind.blackout) ? 1.5 : 0.0) +
        (k.contains(SignalKind.militaryAir) ? 2.0 : 0.0) +
        (k.contains(SignalKind.shipping) ? 1.5 : 0.0) +
        (rising ? 1.0 : 0.0) +
        (t.accelerating ? 1.0 : 0.0) +
        (t.sequence ? 0.5 : 0.0) +
        (reading == PressReading.silence ? 0.5 : 0.0) -
        (reading == PressReading.noise ? 1.0 : 0.0) -
        (t.chronic ? 1.5 : 0.0);

    // H2: crisis interna (económica o política) sin guerra abierta.
    final h2For = <String>[
      if (k.contains(SignalKind.currency)) said(SignalKind.currency),
      if (k.contains(SignalKind.travelBan)) said(SignalKind.travelBan),
      if (k.contains(SignalKind.blackout)) said(SignalKind.blackout),
    ];
    final double h2Score =
        (k.contains(SignalKind.currency) ? 2.5 : 0.0) +
        (k.contains(SignalKind.travelBan) ? 1.0 : 0.0) +
        (k.contains(SignalKind.blackout) ? 1.5 : 0.0) -
        (k.contains(SignalKind.airspace) ? 1.0 : 0.0);

    // H3: catástrofe natural, no conflicto.
    final h3Score = k.contains(SignalKind.disaster) ? 2.5 + (k.contains(SignalKind.evacuation) ? 0.5 : 0) : 0.0;

    final hs = <(double, WorldHypothesis)>[
      (
        h1Score,
        WorldHypothesis(
          id: 'escalation',
          title: 'Escalada armada o de seguridad en las próximas semanas',
          mechanism: 'Escalada: quien tiene información se protege antes de que pase.',
          likelihood: k.where((s) => s.isAction).length < 2 && _words(h1Score) == Likelihood.veryLikely
              ? Likelihood.likely // "muy probable" exige que converjan al menos dos tipos de actos
              : _words(h1Score),
          forIt: h1For,
          against: h1Against,
          missing: const [
            'Más gobiernos (no solo uno) evacuando a su personal.',
            'Cierre de espacio aéreo o de fronteras anunciado por el propio país.',
            'Movilización o toque de queda anunciados oficialmente.',
          ],
          refutedBy: const [
            'Los gobiernos que evacuaron devuelven a su personal o rebajan el aviso de viaje.',
            'Las aerolíneas vuelven a volar sobre el país.',
            'Dos semanas sin ningún acto nuevo, aunque la prensa siga hablando.',
          ],
        ),
      ),
      if (h2Score > 0)
        (
          h2Score,
          WorldHypothesis(
            id: 'internal',
            title: 'Crisis interna (económica o política), sin guerra abierta',
            mechanism: 'Crisis interna: el dinero sale y la seguridad empeora sin enfrentamiento armado.',
            likelihood: _words(h2Score),
            forIt: h2For,
            against: [
              if (k.contains(SignalKind.airspace)) 'Hay riesgo para los aviones: suele indicar conflicto armado.',
              if (k.contains(SignalKind.evacuation)) 'Evacuar embajadas es raro en una crisis solo económica.',
            ],
            missing: const ['Controles de capital, corralito o racionamiento anunciados.', 'Protestas masivas confirmadas.'],
            refutedBy: const ['La moneda se recupera y el internet vuelve.', 'Aparecen actos militares: entonces es conflicto, no crisis interna.'],
          ),
        ),
      if (h3Score > 0)
        (
          h3Score,
          WorldHypothesis(
            id: 'disaster',
            title: 'Respuesta a una catástrofe natural, no a un conflicto',
            mechanism: 'Catástrofe: las evacuaciones y avisos responden al desastre.',
            likelihood: _words(h3Score),
            forIt: [if (k.contains(SignalKind.disaster)) said(SignalKind.disaster)],
            against: [if (k.contains(SignalKind.airspace)) 'Los avisos de espacio aéreo son por conflicto, no por desastres.'],
            missing: const ['Que los avisos oficiales citen el desastre como motivo.'],
            refutedBy: const ['Los avisos oficiales hablan de seguridad o de conflicto, no del desastre.'],
          ),
        ),
      (
        t.chronic ? 4.0 : 1.5,
        WorldHypothesis(
          id: 'routine',
          title: 'Precaución rutinaria o coincidencia',
          mechanism: 'Precaución: avisos que llevan tiempo y señales que coinciden por casualidad.',
          likelihood: _words(h1Score >= 4 ? 0.5 : (t.chronic ? 4 : 2)),
          forIt: [
            if (t.chronic) 'Los avisos llevan más de seis meses: es la situación de siempre.',
            if (!rising) 'Las señales llevan tiempo igual.',
            if (!k.contains(SignalKind.evacuation)) 'Sin evacuaciones.',
          ],
          against: [if (rising) 'Algo ha cambiado hace poco.'],
          missing: const ['Que en unos días todo siga igual.'],
          refutedBy: const ['Aparece un acto nuevo: evacuación, cielo cerrado, corte de internet o la moneda hundiéndose.'],
        ),
      ),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final (_, h) in hs) h];
  }

  /// Avisos así de viejos describen una situación crónica, no algo nuevo.
  static const chronicAge = Duration(days: 180);

  /// El tiempo entre señales:
  ///  - aceleración: al menos dos tipos distintos en menos de 7 días;
  ///  - secuencia: el orden típico de una escalada (aviso o apuesta → evacuación
  ///    → cielo cerrado), con al menos dos de esos pasos en orden;
  ///  - crónico: todo tiene más de [chronicAge].
  static ({bool accelerating, bool sequence, bool chronic}) timing(List<WorldItem> items, DateTime now) {
    if (items.isEmpty) return (accelerating: false, sequence: false, chronic: false);
    final chronic = items.every((i) => now.difference(i.at) > chronicAge);
    final firstOf = <SignalKind, DateTime>{};
    for (final i in items) {
      final k = kindOf(i);
      if (k == null) continue;
      final had = firstOf[k];
      if (had == null || i.at.isBefore(had)) firstOf[k] = i.at;
    }
    var accelerating = false;
    final kinds = firstOf.keys.toList();
    for (var a = 0; a < kinds.length && !accelerating; a++) {
      for (var b = a + 1; b < kinds.length; b++) {
        if (firstOf[kinds[a]]!.difference(firstOf[kinds[b]]!).abs() <= const Duration(days: 7)) {
          accelerating = true;
          break;
        }
      }
    }
    DateTime? warn;
    for (final k in [SignalKind.travelBan, SignalKind.forecast]) {
      final d = firstOf[k];
      if (d != null && (warn == null || d.isBefore(warn))) warn = d;
    }
    final steps = [?warn, ?firstOf[SignalKind.evacuation], ?firstOf[SignalKind.airspace]];
    var sequence = steps.length >= 2;
    for (var i = 1; i < steps.length; i++) {
      if (!steps[i].isAfter(steps[i - 1])) sequence = false;
    }
    return (accelerating: accelerating, sequence: sequence, chronic: chronic);
  }

  /// Puntos → palabras. Nunca "seguro".
  static Likelihood _words(double score) => score >= 6
      ? Likelihood.veryLikely
      : score >= 4
      ? Likelihood.likely
      : score >= 2
      ? Likelihood.evenChance
      : score >= 1
      ? Likelihood.unlikely
      : Likelihood.veryUnlikely;

  // ------------------------------------------------------------ tu familia --

  static const _actions = {
    1: ['Ten preparada la mochila de 72 h y los teléfonos de la familia apuntados en papel.'],
    2: [
      'Revisa la mochila: 3 litros de agua por persona y día, comida que no se cocine, linterna, radio y medicinas.',
      'Carga baterías y guarda algo de efectivo.',
      'Acordad un punto de encuentro por si no hay teléfono.',
    ],
    3: [
      'Llena el depósito y saca efectivo para una semana.',
      'Descarga los libros de Supervivencia y comprueba cómo os vais a hablar sin red.',
      'Documentos y medicinas en una bolsa a mano.',
      'Sigue las cuentas oficiales de Protección Civil de tu país.',
    ],
    4: [
      'Sigue las instrucciones oficiales: si mandan salir, sal; si mandan quedarse dentro, quédate.',
      'Avisa a tu grupo por la malla si cae la red.',
      'No difundas rumores: comparte solo avisos oficiales.',
    ],
  };

  /// Nivel 1–4 a partir de lo que te afecta a ti, lo que pasa cerca y las hipótesis.
  static FamilyAlert family(List<WorldItem> items, List<WorldHypothesisSet> sets) {
    var level = 1;
    final reasons = <String>[];
    void raise(int to, String why) {
      if (to > level) level = to;
      reasons.add(why);
    }

    for (final i in items.where((i) => i.claim == Claim.fact)) {
      if (i.affectsYou) {
        if (i.level == WorldLevel.critical) {
          raise(4, 'Aviso rojo en tu zona: ${i.title}');
        } else if (i.level == WorldLevel.high) {
          raise(3, 'Aviso naranja en tu zona: ${i.title}');
        } else if (i.level == WorldLevel.elevated) {
          raise(2, 'Aviso amarillo en tu zona: ${i.title}');
        }
      } else if (i.isNear && i.level.index >= WorldLevel.high.index) {
        raise(2, 'Cerca de ti: ${i.title}');
      }
    }
    for (final s in sets) {
      final km = s.distanceKm;
      if (km == null) continue;
      final l = s.top.id == 'routine' ? Likelihood.veryUnlikely : s.top.likelihood;
      if (l.index >= Likelihood.likely.index && km <= 800) {
        raise(l == Likelihood.veryLikely ? 4 : 3, '${s.countryName} (${km.round()} km): ${s.top.title.toLowerCase()}, ${l.label.toLowerCase()}');
      } else if (l.index >= Likelihood.likely.index && km <= 2500) {
        raise(km <= 1500 ? 3 : 2, '${s.countryName} (${km.round()} km): ${s.top.title.toLowerCase()}, ${l.label.toLowerCase()}');
      } else if (l.index >= Likelihood.evenChance.index && km <= 1500) {
        raise(2, '${s.countryName} (${km.round()} km): ${s.top.title.toLowerCase()}, ${l.label.toLowerCase()}');
      }
    }
    return FamilyAlert(
      level: level,
      reasons: reasons.isEmpty ? const ['Nada cerca de ti ni en los países de alrededor.'] : reasons.take(5).toList(),
      actions: _actions[level]!,
    );
  }
}
