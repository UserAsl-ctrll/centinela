import 'dart:math';

import '../../core/events.dart';
import '../../core/geo.dart';

/// Motor de cambios: compara cada vuelta con lo ya visto y decide qué es
/// nuevo, qué ha empeorado y qué se ha calmado. Adaptado del delta engine de
/// Crucix (calesthio/Crucix, `lib/delta/engine.mjs`): memoria de lo visto en
/// varias vueltas (no solo la anterior), umbrales para no avisar de ruido y
/// tres niveles de aviso (FLASH, PRIORITY, ROUTINE).
class WorldDelta {
  const WorldDelta({required this.items, required this.calmed, required this.seen, required this.alerting});

  /// Sucesos de esta vuelta, marcados con su [WorldChange] (dura [markFor]).
  final List<WorldItem> items;

  /// Cuántos han bajado de nivel o desaparecido desde la vuelta anterior.
  final int calmed;

  /// Memoria actualizada de todo lo visto.
  final Map<String, SeenItem> seen;

  /// Ids que han aparecido o empeorado JUSTO en esta vuelta: los únicos que
  /// pueden notificar (cada suceso avisa una vez, no en cada vuelta).
  final Set<String> alerting;

  /// Cuánto tiempo se recuerda un suceso que ya no sale.
  static const memory = Duration(days: 14);

  /// Cuánto tiempo sale marcado como nuevo o "empeora" en la lista.
  static const markFor = Duration(hours: 12);

  static WorldDelta compute({
    required List<WorldItem> current,
    required List<WorldItem> previous,
    required Map<String, SeenItem> seen,
    required DateTime now,
    bool? firstRun,
  }) {
    // Primera vuelta: es la línea base. Nada es "nuevo" ni avisa. (Una vuelta
    // en dos fases lo indica para que la segunda siga siendo línea base.)
    firstRun ??= seen.isEmpty;
    final nextSeen = <String, SeenItem>{
      for (final e in seen.entries)
        if (now.difference(e.value.lastSeen) < memory) e.key: e.value,
    };

    final alerting = <String>{};
    final marked = <WorldItem>[];
    for (final item in current) {
      final before = nextSeen[item.id];
      final SeenItem s;
      if (before == null) {
        // Lo que ya te afecta avisa incluso en la primera vuelta: es justo
        // lo que hay que saber nada más abrir la app.
        final urgent = item.affectsYou && item.level.index >= WorldLevel.elevated.index;
        final baseline = firstRun && !urgent;
        s = SeenItem(item.level, firstSeen: now, lastSeen: now, baseline: baseline);
        if (!baseline) alerting.add(item.id);
      } else if (item.level.index > before.level.index) {
        // Solo cuenta superar el PEOR nivel visto: si baja y vuelve a subir
        // al mismo, no se repite el aviso.
        s = SeenItem(
          item.level,
          firstSeen: before.firstSeen,
          lastSeen: now,
          baseline: before.baseline,
          escalatedAt: now,
        );
        alerting.add(item.id);
      } else {
        s = SeenItem(
          before.level,
          firstSeen: before.firstSeen,
          lastSeen: now,
          baseline: before.baseline,
          escalatedAt: before.escalatedAt,
        );
      }
      nextSeen[item.id] = s;
      final escalated = s.escalatedAt != null && now.difference(s.escalatedAt!) < markFor;
      final fresh = !s.baseline && now.difference(s.firstSeen) < markFor;
      final change = escalated
          ? WorldChange.escalated
          : fresh
          ? WorldChange.fresh
          : WorldChange.none;
      marked.add(change == item.change ? item : item.copyWith(change: change));
    }

    final nowById = {for (final i in current) i.id: i};
    var calmed = 0;
    for (final p in previous) {
      final n = nowById[p.id];
      if (n == null ? p.level.index >= WorldLevel.elevated.index : n.level.index < p.level.index) calmed++;
    }
    return WorldDelta(items: marked, calmed: calmed, seen: nextSeen, alerting: alerting);
  }
}

class SeenItem {
  const SeenItem(
    this.level, {
    required this.firstSeen,
    required this.lastSeen,
    this.baseline = false,
    this.escalatedAt,
  });

  /// Peor nivel visto.
  final WorldLevel level;
  final DateTime firstSeen;
  final DateTime lastSeen;

  /// Ya estaba la primera vez que se miró: no se marca como nuevo.
  final bool baseline;
  final DateTime? escalatedAt;
}

/// Prioridad de aviso de un suceso nuevo o que empeora.
enum WorldTier {
  /// Notificación urgente: rojo en el mundo, o naranja cerca de ti.
  flash,

  /// Notificación normal: naranja en el mundo, o amarillo cerca de ti.
  priority,

  /// Solo se ve en la pestaña Mundo.
  routine;

  static const relayedZoneKm = 50.0;

  static WorldTier of(WorldItem i) {
    if (i.change == WorldChange.none) return routine;
    // Una apuesta lejana no es motivo para sonar.
    if (i.claim == Claim.forecast && !i.isNear) return routine;
    // Un aviso oficial solo es "tuyo" si estás dentro de su zona: los de la
    // comarca de al lado se ven en la lista, sin notificar.
    final near = i.feed != 'cap'
        ? i.isNear
        // Uno que llega por la malla trae su punto, no su zona: cuenta como
        // tuyo si estás a menos de [relayedZoneKm].
        : i.relayed
        ? (i.distanceKm ?? double.infinity) <= relayedZoneKm
        : i.affectsYou;
    if (i.level == WorldLevel.critical || (near && i.level == WorldLevel.high)) return flash;
    if (i.level == WorldLevel.high || (near && i.level == WorldLevel.elevated)) return priority;
    return routine;
  }
}

/// Índice de alerta mundial 0–100. Regla simple y explicable, al estilo del
/// índice de inestabilidad de World Monitor: cada suceso activo suma según su
/// nivel (los de más de 3 días, la mitad), el pulso de prensa suma aparte y
/// lo que pasa cerca de ti cuenta doble.
abstract final class WorldIndex {
  static const _weight = {
    WorldLevel.low: 1.0,
    WorldLevel.elevated: 4.0,
    WorldLevel.high: 12.0,
    WorldLevel.critical: 30.0,
  };

  static int score(List<WorldItem> items, WorldPulse? pulse, DateTime now) {
    var s = 0.0;
    for (final i in items) {
      if (i.id == 'gdelt:pulse') continue; // va por su lado
      // Los avisos meteorológicos locales tienen su tarjeta ("Cerca de ti"):
      // un amarillo por viento no es una crisis mundial.
      if (i.feed == 'cap') continue;
      var w = _weight[i.level]!;
      if (now.difference(i.at) > const Duration(days: 3)) w /= 2;
      if (i.isNear) w *= 2;
      s += w;
    }
    if (pulse != null) s += min(max(pulse.ratio - 1, 0.0), 3.0) * 12;
    // Saturación suave: muchos sucesos verdes no deben parecer una crisis.
    return (100 * (1 - exp(-s / 60))).round();
  }

  static String band(int index) => index < 15
      ? 'Calma'
      : index < 35
      ? 'Vigilancia'
      : index < 60
      ? 'Tensión'
      : 'Crisis';

  static WorldTrend trend(int now, int? before) {
    if (before == null) return WorldTrend.steady;
    if (now >= before + 5) return WorldTrend.worse;
    if (now <= before - 5) return WorldTrend.better;
    return WorldTrend.steady;
  }
}

/// Une el mismo suceso contado por dos fuentes (un terremoto en GDACS y en
/// USGS, un ciclón en GDACS y en EONET): se queda el de más nivel y, a
/// igualdad, el de la fuente preferida.
List<WorldItem> mergeDuplicates(List<WorldItem> items) {
  const preference = ['gdacs', 'usgs', 'emsc', 'swpc', 'eonet', 'gdelt'];
  // Los avisos oficiales y los focos del satélite son locales: no se mezclan
  // con los grandes sucesos (una sequía de la ONU no tapa el aviso de tu zona).
  // Las de alerta temprana son señales distintas aunque coincidan en país y día
  // (una evacuación y un cierre del cielo no son "el mismo suceso").
  const local = {'cap', 'firms', 'state', 'easa', 'kev', 'wiki', 'fx', 'poly', 'ioda', 'home', 'eurostat', 'adsb', 'sky', 'ships', 'power', 'who', 'fao'};
  int rank(WorldItem i) {
    final p = preference.indexOf(i.feed);
    return p < 0 ? preference.length : p;
  }

  bool same(WorldItem a, WorldItem b) {
    if (a.feed == b.feed || a.point == null || b.point == null) return false;
    if (local.contains(a.feed) || local.contains(b.feed)) return false;
    final quake = {WorldHazard.earthquake, WorldHazard.tsunami};
    final km = Geo.distanceM(a.point!, b.point!) / 1000;
    final dt = a.at.difference(b.at).abs();
    if (quake.contains(a.hazard) && quake.contains(b.hazard)) return km < 150 && dt < const Duration(hours: 2);
    if (a.hazard != b.hazard) return false;
    final (radiusKm, window) = mergeWindow(a.hazard);
    return km < radiusKm && dt < window;
  }

  final sorted = [...items]..sort((a, b) => a.level != b.level ? b.level.index - a.level.index : rank(a) - rank(b));
  final kept = <WorldItem>[];
  for (final i in sorted) {
    if (!kept.any((k) => same(k, i))) kept.add(i);
  }
  return kept;
}

/// Hasta dónde dos avisos del mismo tipo se consideran el mismo suceso. Antes
/// era 600 km y 3 días para todo, y dos incendios distintos (o dos tormentas)
/// en la misma región se fundían en uno: se perdía un aviso real.
(double, Duration) mergeWindow(WorldHazard h) => switch (h) {
  WorldHazard.earthquake || WorldHazard.tsunami => (150, const Duration(hours: 2)),
  WorldHazard.cyclone => (500, const Duration(days: 2)),
  WorldHazard.drought => (600, const Duration(days: 7)),
  WorldHazard.space => (20000, const Duration(days: 1)), // el sol es uno solo
  WorldHazard.volcano => (30, const Duration(days: 3)),
  WorldHazard.wildfire || WorldHazard.flood => (50, const Duration(days: 1)),
  WorldHazard.storm || WorldHazard.wind || WorldHazard.snow => (150, const Duration(days: 1)),
  WorldHazard.heat || WorldHazard.cold => (300, const Duration(days: 2)),
  WorldHazard.unrest || WorldHazard.other => (50, const Duration(days: 1)),
  WorldHazard.signal => (0, Duration.zero), // cada indicio va por su lado
};

/// Orden de la lista: de más a menos grave, cerca antes que lejos y, a
/// igualdad, lo más reciente primero.
int compareItems(WorldItem a, WorldItem b) {
  if (a.level != b.level) return b.level.index - a.level.index;
  if (a.affectsYou != b.affectsYou) return a.affectsYou ? -1 : 1;
  if (a.isNear != b.isNear) return a.isNear ? -1 : 1;
  return b.at.compareTo(a.at);
}
