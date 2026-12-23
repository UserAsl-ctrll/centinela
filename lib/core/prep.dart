/// «Prepararme»: pocas tareas, las que más te sirven a ti, sacadas de la guía
/// oficial. Como mucho tres por semana: una lista larga no se hace.
library;

import 'dart:convert';

import 'family_plan.dart';
import 'key_value_store.dart';
import 'personal.dart';
import 'situation.dart';

/// Guías oficiales. Los enlaces se comprobaron el 23-12-2026.
abstract final class PrepGuide {
  static const kit = 'https://crisiscenter.be/en/what-can-you-do/build-emergency-kit/emergency-kit-home';
  static const plan = 'https://crisiscenter.be/en/what-can-you-do/make-plan';
  static const brochure = 'https://crisiscenter.be/en/brochure-prepared-together';
  static const beAlert = 'https://www.be-alert.be/';
  static const eu = 'https://commission.europa.eu/topics/preparedness_en';
}

class PrepTask {
  const PrepTask({
    required this.id,
    required this.title,
    required this.how,
    required this.lasts,
    this.url = PrepGuide.kit,
    this.deps = const {},
    this.domains = const {},
    this.only = const {},
    this.opensPlan = false,
  });
  final String id;
  final String title;

  /// Cómo se hace, en una o dos frases.
  final String how;

  /// Cuándo conviene revisarlo. La guía oficial solo pide revisarlo «con
  /// regularidad»: el plazo es de Centinela.
  final Duration lasts;
  final String url;

  /// Sube si dependes de esto.
  final Set<Dependency> deps;

  /// Sube si hay una situación abierta en estas capas.
  final Set<SituationDomain> domains;

  /// Solo sale si en casa se cumple algo de esto (vacío: para todos).
  final Set<Dependency> only;

  /// Se hace dentro de la app: abre el plan familiar.
  final bool opensPlan;
}

/// Una tarea con el porqué de que te toque a ti ahora.
class PrepPick {
  const PrepPick({required this.task, this.why = '', this.doneAt});
  final PrepTask task;
  final String why;
  final DateTime? doneAt;
  bool get done => doneAt != null;
}

abstract final class Prep {
  static const perWeek = 3;

  static const _half = Duration(days: 182);
  static const _year = Duration(days: 365);

  /// De la que más sirve a la que menos, a igualdad de todo lo demás.
  static const tasks = [
    PrepTask(
      id: 'water',
      title: 'Agua para tres días',
      how: 'Entre 3 y 10 litros por persona y día. Con 3 litros solo da para beber y cocinar. Empieza por un paquete de más en la compra.',
      lasts: _half,
      deps: {Dependency.highFloor},
      domains: {SituationDomain.energy, SituationDomain.natural, SituationDomain.hybrid},
    ),
    PrepTask(
      id: 'plan',
      title: 'Punto de encuentro con los tuyos',
      how: 'Decidid dónde os veis si no hay red y a quién avisáis fuera de la zona. Son cinco minutos.',
      lasts: _half,
      url: PrepGuide.plan,
      deps: {Dependency.children, Dependency.elderly, Dependency.familyAbroad},
      domains: {SituationDomain.military, SituationDomain.hybrid, SituationDomain.natural},
      opensPlan: true,
    ),
    PrepTask(
      id: 'bealert',
      title: 'Apúntate a BE-Alert',
      how: 'Es el aviso oficial al móvil en Bélgica. Registra tu casa y, si quieres, el colegio o el trabajo.',
      lasts: _year,
      url: PrepGuide.beAlert,
      domains: {SituationDomain.cbrn, SituationDomain.natural, SituationDomain.hybrid, SituationDomain.military},
    ),
    PrepTask(
      id: 'radio',
      title: 'Radio a pilas o de manivela',
      how: 'Sin luz ni internet, es como llegan las instrucciones. Mejor con FM y DAB+, y con pilas de repuesto.',
      lasts: _year,
      deps: {Dependency.remoteWork},
      domains: {SituationDomain.energy, SituationDomain.cyber, SituationDomain.cbrn, SituationDomain.military, SituationDomain.space},
    ),
    PrepTask(
      id: 'cash',
      title: 'Algo de efectivo en casa',
      how: 'Lo justo para comprar lo básico unas 72 horas, en billetes pequeños. La guía desaconseja guardar mucho.',
      lasts: _half,
      deps: {Dependency.cardPayments},
      domains: {SituationDomain.cyber, SituationDomain.economic, SituationDomain.energy},
    ),
    PrepTask(
      id: 'medication',
      title: 'Vuestra medicación habitual para tres días',
      how: 'Comprueba que siempre quedan al menos tres días de la que ya tomáis. Si no llega, pregunta en tu farmacia o a tu médico.',
      lasts: Duration(days: 30),
      deps: {Dependency.medication, Dependency.elderly},
      domains: {SituationDomain.health, SituationDomain.economic},
      only: {Dependency.medication, Dependency.elderly},
    ),
    PrepTask(
      id: 'light',
      title: 'Linterna y batería externa cargada',
      how: 'La linterna, con pilas de repuesto o de dinamo. La batería externa, cargada y con el cable al lado.',
      lasts: Duration(days: 90),
      deps: {Dependency.remoteWork, Dependency.highFloor},
      domains: {SituationDomain.energy, SituationDomain.natural},
    ),
    PrepTask(
      id: 'food',
      title: 'Comida que no haya que cocinar, para tres días',
      how: 'Latas, frutos secos, galletas: lo que ya coméis, sin necesitar agua, gas ni luz. Y un abrelatas.',
      lasts: _half,
      domains: {SituationDomain.energy, SituationDomain.economic, SituationDomain.natural},
    ),
    PrepTask(
      id: 'documents',
      title: 'Copia de los documentos importantes',
      how: 'Documento de identidad, seguros y una lista de teléfonos en papel, en una bolsa que puedas coger al salir.',
      lasts: _year,
      deps: {Dependency.familyAbroad},
      domains: {SituationDomain.natural, SituationDomain.cyber},
    ),
    PrepTask(
      id: 'warmth',
      title: 'Mantas y una habitación fácil de calentar',
      how: 'Si falla la calefacción, juntaos en una sola habitación. No uséis barbacoas ni estufas de exterior dentro de casa.',
      lasts: _year,
      deps: {Dependency.electricHeating, Dependency.gasHeating},
      domains: {SituationDomain.energy},
      only: {Dependency.electricHeating, Dependency.gasHeating},
    ),
    PrepTask(
      id: 'children',
      title: 'Lo de los niños para tres días',
      how: 'Comida infantil, pañales y algo que les entretenga sin pantalla.',
      lasts: Duration(days: 90),
      deps: {Dependency.children},
      only: {Dependency.children},
    ),
    PrepTask(
      id: 'firstaid',
      title: 'Botiquín básico',
      how: 'Vendas, gasas, tijeras, pinzas y desinfectante. Mira las fechas de lo que ya tienes.',
      lasts: _year,
    ),
  ];

  /// Lunes a las 00:00 (hora local) de la semana de [now].
  static DateTime weekStart(DateTime now) {
    final l = now.toLocal();
    return DateTime(l.year, l.month, l.day - (l.weekday - 1));
  }

  static DateTime dueAgain(PrepTask t, DateTime doneAt) => doneAt.add(t.lasts);

  static bool _applies(PrepTask t, PersonalProfile p) => t.only.isEmpty || t.only.any(p.deps.contains);

  /// Lo de esta semana: lo ya hecho cuenta, para que terminar sea terminar.
  static List<PrepPick> week({
    required DateTime now,
    Map<String, DateTime> done = const {},
    PersonalProfile profile = const PersonalProfile(),
    List<Situation> open = const [],
    FamilyPlan plan = const FamilyPlan(),
  }) {
    final from = weekStart(now);
    final finished = <PrepPick>[];
    final pending = <(int, int, PrepPick)>[];
    final byOpen = <String, String>{};
    for (final (i, t) in tasks.indexed) {
      if (!_applies(t, profile)) continue;
      final at = done[t.id];
      if (at != null && !at.toLocal().isBefore(from)) {
        finished.add(PrepPick(task: t, doneAt: at, why: 'Hecho esta semana.'));
        continue;
      }
      final expired = at != null && !now.isBefore(dueAgain(t, at));
      if (at != null && !expired) continue;
      // El punto de encuentro ya está puesto: no se pide otra vez.
      if (t.opensPlan && at == null && plan.meeting.trim().isNotEmpty) continue;
      var score = 0;
      var why = '';
      final hit = [
        for (final s in open)
          if (t.domains.contains(s.domain) || s.also.any(t.domains.contains)) s,
      ]..sort((a, b) => b.tier.index - a.tier.index);
      if (hit.firstOrNull case final s?) {
        final asks = s.tier.index >= ActionTier.prepare.index;
        score += asks ? 100 : (s.reach > 0 && s.confidence != Confidence.low ? 15 : 0);
        if (asks || (s.reach > 0 && s.confidence != Confidence.low)) {
          why = 'Viene bien por una situación abierta: ${s.title}';
          byOpen[t.id] = s.id;
        }
      }
      final dep = [for (final d in Dependency.values) if (t.deps.contains(d) && profile.deps.contains(d)) d].firstOrNull;
      if (dep != null) {
        score += 20;
        if (why.isEmpty) why = 'Porque en tu casa se cumple: ${dep.label.toLowerCase()}';
      }
      if (expired) {
        score += 10;
        if (why.isEmpty) why = 'Toca revisarlo: lo hiciste hace ${now.difference(at).inDays} días';
      }
      pending.add((score, i, PrepPick(task: t, why: why.isEmpty ? 'Está en la lista oficial para 72 horas' : why)));
    }
    pending.sort((a, b) => a.$1 != b.$1 ? b.$1 - a.$1 : a.$2 - b.$2);
    finished.sort((a, b) => a.doneAt!.compareTo(b.doneAt!));
    final left = perWeek - finished.length;
    // La misma situación se nombra una vez; las demás tareas la dan por dicha.
    final said = <String?>{};
    final chosen = [
      for (final p in pending.take(left > 0 ? left : 0))
        byOpen[p.$3.task.id] == null || said.add(byOpen[p.$3.task.id])
            ? p.$3
            : PrepPick(task: p.$3.task, why: 'Viene bien por la misma situación'),
    ];
    return [...finished.take(perWeek), ...chosen];
  }

  /// Lo que ya tienes al día y cuándo toca revisarlo.
  static List<PrepPick> ready({required DateTime now, required Map<String, DateTime> done}) => [
    for (final t in tasks)
      if (done[t.id] case final at? when now.isBefore(dueAgain(t, at))) PrepPick(task: t, doneAt: at),
  ];
}

/// Lo hecho, con su fecha (en el móvil; no sale de él).
abstract final class PrepStore {
  static const _key = 'preparar.hecho.v1';

  static Future<Map<String, DateTime>> load({KeyValueStore? store}) async {
    try {
      final raw = await (store ?? PrefsStore()).read(_key);
      final j = raw == null ? null : jsonDecode(raw);
      return {
        if (j is Map)
          for (final e in j.entries)
            if (e.value is int) '${e.key}': DateTime.fromMillisecondsSinceEpoch(e.value as int, isUtc: true),
      };
    } catch (_) {
      return {};
    }
  }

  static Future<void> save(Map<String, DateTime> done, {KeyValueStore? store}) async {
    try {
      await (store ?? PrefsStore()).write(_key, jsonEncode({for (final e in done.entries) e.key: e.value.millisecondsSinceEpoch}));
    } catch (_) {
      // Sin almacenamiento: vale para esta sesión.
    }
  }
}
