/// Qué te conviene hacer: consejos concretos, escritos y comprobados uno a uno
/// (assets/intel/advice.json), que se eligen según qué pasa, lo cerca que
/// está, cómo va y de qué depende tu casa.
///
/// Reglas de la casa:
/// - Autonomía primero: agua, luz, calor, comida, comunicaciones y tu gente,
///   sin contar con que venga nadie a ayudar.
/// - Proporción: algo lejano que solo se vigila da un consejo tranquilo o
///   ninguno; nunca más de [AdviceBook.most].
/// - Cada consejo dice por qué, de dónde sale y cuándo deja de valer.
/// - En salud, nunca dosis ni nada que sustituya a un médico cuando lo hay.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;

import 'brain.dart';
import 'crisis_topics.dart';
import 'events.dart';
import 'personal.dart';
import 'situation.dart';
import 'situation_theatres.dart';

/// De dónde sale un consejo o un punto débil.
class BookSource {
  const BookSource({required this.name, required this.url, required this.checked, required this.read});
  final String name;

  /// Vacío si es criterio de Centinela, sin una fuente externa detrás.
  final String url;
  final DateTime checked;

  /// true: se abrió la página y se leyó. false: solo se vio en los resultados
  /// de un buscador.
  final bool read;

  static BookSource? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse('${j['checked']}T00:00:00Z');
    if (at == null || j['name'] is! String || j['url'] is! String) return null;
    return BookSource(name: j['name'] as String, url: j['url'] as String, checked: at, read: j['seen'] == 'leida');
  }
}

/// Un consejo de la biblioteca, con sus condiciones.
class AdviceCard {
  const AdviceCard({
    required this.id,
    required this.text,
    required this.why,
    required this.topics,
    required this.source,
    required this.urgency,
    required this.tier,
    required this.maxTier,
    required this.reach,
    required this.days,
    required this.redo,
    this.deps = const {},
    this.without = const {},
    this.group = '',
    this.rank = 5,
    this.keepsWhenFar = false,
    this.only = const [],
  });
  final String id;
  final String text;
  final String why;
  final Set<CrisisTopic> topics;
  final BookSource source;
  final AdviceUrgency urgency;

  /// Desde qué gravedad y hasta cuál vale: comprar agua es de antes; cerrar
  /// ventanas, de durante.
  final ActionTier tier;
  final ActionTier maxTier;

  /// Desde qué cercanía (0 lejos, 1 Europa, 2 tu país).
  final int reach;

  /// Días que vale desde la última novedad.
  final int days;

  /// Días que dura hecho antes de volver a pedirlo.
  final int redo;

  /// Solo si te toca alguna de estas.
  final Set<Dependency> deps;

  /// Nunca si tienes alguna de estas.
  final Set<Dependency> without;

  /// Dos del mismo grupo dicen casi lo mismo: sale una.
  final String group;

  /// 0–9: cuánto importa a igualdad de lo demás.
  final int rank;

  /// Sirve aunque esté lejos (actualizar el móvil).
  final bool keepsWhenFar;

  /// Solo si el título habla de esto: la vacuna del sarampión no viene a
  /// cuento en un brote de gripe. Vacío: siempre.
  final List<String> only;

  /// Cuanto más concreto, antes: el que sirve para diez cosas deja sitio.
  int get focus => topics.length <= 2 ? 4 : (topics.length <= 4 ? 2 : 0);

  static AdviceCard? fromJson(Object? j, Map<String, BookSource> sources) {
    if (j is! Map) return null;
    final source = sources[j['src']];
    final urgency = AdviceUrgency.values.where((u) => u.name == j['u']).firstOrNull;
    ActionTier? tier(Object? n) => ActionTier.values.where((t) => t.name == n).firstOrNull;
    final topics = {for (final t in (j['t'] as List? ?? const [])) ?CrisisTopic.named(t)};
    if (source == null || urgency == null || topics.isEmpty || j['id'] is! String || j['text'] is! String) return null;
    Set<Dependency> deps(Object? l) => {
      for (final d in (l as List? ?? const []))
        for (final v in Dependency.values)
          if (v.name == d) v,
    };
    return AdviceCard(
      id: j['id'] as String,
      text: j['text'] as String,
      why: '${j['why'] ?? ''}',
      topics: topics,
      source: source,
      urgency: urgency,
      tier: tier(j['tier']) ?? ActionTier.prepare,
      maxTier: tier(j['max']) ?? ActionTier.official,
      reach: (j['reach'] as num?)?.toInt() ?? 1,
      days: (j['days'] as num?)?.toInt() ?? 14,
      redo: (j['redo'] as num?)?.toInt() ?? 30,
      deps: deps(j['deps']),
      without: deps(j['not']),
      group: '${j['g'] ?? ''}',
      rank: (j['rank'] as num?)?.toInt() ?? 5,
      keepsWhenFar: j['far'] == true,
      only: [for (final w in (j['only'] as List? ?? const [])) '$w'.toLowerCase()],
    );
  }
}

abstract final class AdviceBook {
  static const asset = 'assets/intel/advice.json';

  /// Nunca más de estos a la vez.
  static const most = 5;

  static List<AdviceCard> _cards = const [];
  static List<AdviceCard> get cards => _cards;
  static bool get loaded => _cards.isNotEmpty;

  /// Lo que la persona ya ha hecho y cuándo. Lo pone al día el módulo de
  /// amenazas; se guarda en el móvil.
  static Map<String, DateTime> done = const {};

  /// Dónde se guarda lo hecho: `{id: milisegundos}`.
  static const doneKey = 'consejos.hechos.v1';

  static Future<void> load([Future<String> Function(String path)? read]) async {
    if (loaded) return;
    use(await (read ?? rootBundle.loadString)(asset).timeout(const Duration(seconds: 10)));
  }

  static void use(String raw) {
    final j = jsonDecode(raw);
    if (j is! Map) return;
    final sources = <String, BookSource>{
      for (final e in ((j['sources'] as Map?) ?? const {}).entries) '${e.key}': ?BookSource.fromJson(e.value),
    };
    _cards = [for (final a in (j['advice'] as List? ?? const [])) ?AdviceCard.fromJson(a, sources)];
  }

  static AdviceCard? byId(String id) => _cards.where((c) => c.id == id).firstOrNull;

  /// Lo único que llega a casa desde lejos mientras solo se vigila: precios,
  /// medicinas, viajes y lo que viaja con la gente.
  static const _fromAfar = {
    CrisisTopic.fuel, CrisisTopic.heating, CrisisTopic.medicines, CrisisTopic.transport, CrisisTopic.travel, //
    CrisisTopic.outbreakAir, CrisisTopic.outbreakGut, CrisisTopic.outbreakTouch, CrisisTopic.outbreakBite,
    CrisisTopic.nuclear, CrisisTopic.cyber,
  };

  /// Lo que conviene hacer ante una situación, de más a menos urgente.
  static List<Advice> forSituation(Situation s, PersonalProfile p, DateTime now) {
    if (s.closed) return const [];
    final watched = s.places.any(p.countries.contains);
    final topics = CrisisTopic.of(
      domains: {s.domain, ...s.also},
      title: s.title,
      summary: s.summary.split('Lo último:').first,
      headlines: [for (final e in s.evidence) if (!e.against) e.title],
    );
    // Lo de lejos no se prepara llenando garrafas: para eso tiene que
    // jugarse en Europa, o estar pasando ya.
    const nearWar = {'BE', 'NL', 'LU', 'FR', 'DE', 'GB', 'DK', 'NO', 'SE', 'FI', 'EE', 'LV', 'LT', 'PL', 'RO', 'UA'};
    final where = Theatres.ofSituation(s.id)?.core ?? s.places;
    if (s.tier == ActionTier.watch && !where.any(nearWar.contains)) topics.removeWhere((t) => !_fromAfar.contains(t));
    final tense =
        s.domain == SituationDomain.military || s.domain == SituationDomain.political || topics.contains(CrisisTopic.unrest);
    return pick(
      topics: [
        if (watched && s.reach < 2 && tense) CrisisTopic.travel,
        // Lejos y porque lo sigues: importa ir o volver, no tu despensa.
        if (!(watched && s.reach == 0 && tense)) ...topics,
      ],
      text: s.title,
      tier: s.tier,
      // Un país que sigues te toca como si estuviera más cerca.
      reach: watched ? math.max(s.reach, 1) : s.reach,
      since: s.updatedAt,
      validUntil: s.validUntil,
      profile: p,
      now: now,
      situationId: s.id,
    );
  }

  /// Lo que conviene hacer ante una amenaza que aún no ha pasado.
  static List<Advice> forThreat(Threat t, PersonalProfile p, DateTime now) {
    final named = [for (final n in t.topics) ?CrisisTopic.named(n)];
    return pick(
      topics: named.isNotEmpty ? named : CrisisTopic.of(domains: {t.domain}, title: t.title, summary: t.weakness),
      tier: t.unconfirmed
          ? ActionTier.watch
          : switch (t.stage) {
              ThreatStage.horizon => ActionTier.watch,
              ThreatStage.building => ActionTier.prepare,
              ThreatStage.active => ActionTier.act,
            },
      reach: t.reach,
      text: '${t.title} ${t.weakness}',
      // Aún no ha pasado: nada de «hoy» ni de lo que solo vale unos días.
      imminent: t.stage == ThreatStage.active,
      since: t.updatedAt ?? now,
      profile: p,
      now: now,
      situationId: t.situationId,
      threatId: t.id,
    );
  }

  /// Cuántos caben según lo grave y lo cerca que está.
  static int room(ActionTier tier, int reach) => switch (tier) {
    ActionTier.watch => reach == 0 ? 0 : reach.clamp(0, 2),
    ActionTier.prepare => const [1, 3, 4][reach.clamp(0, 2)],
    ActionTier.act || ActionTier.official => const [1, 3, most][reach.clamp(0, 2)],
  };

  /// Lo más urgente que puede ser: «ahora» solo si pasa aquí y está confirmado.
  static AdviceUrgency soonest(ActionTier tier, int reach) => switch (tier) {
    ActionTier.watch => AdviceUrgency.calm,
    ActionTier.prepare => reach == 2 ? AdviceUrgency.today : (reach == 1 ? AdviceUrgency.week : AdviceUrgency.calm),
    ActionTier.act || ActionTier.official => reach == 2 ? AdviceUrgency.now : (reach == 1 ? AdviceUrgency.today : AdviceUrgency.week),
  };

  static List<Advice> pick({
    required List<CrisisTopic> topics,
    required ActionTier tier,
    required int reach,
    required DateTime since,
    required PersonalProfile profile,
    required DateTime now,
    DateTime? validUntil,
    String? situationId,
    String? threatId,
    String text = '',
    bool imminent = true,
  }) {
    final limit = room(tier, reach);
    if (limit == 0 || topics.isEmpty) return const [];
    // Emergencia oficial pide lo mismo que actuar.
    final level = math.min(tier.index, ActionTier.act.index);
    final near = soonest(tier, reach);
    final cap = imminent ? near : AdviceUrgency.values[math.max(near.index, AdviceUrgency.week.index)];
    final about = text.toLowerCase();
    AdviceUrgency when(AdviceCard c) => AdviceUrgency.values[math.max(c.urgency.index, cap.index)];
    DateTime until(AdviceCard c) {
      final own = since.add(Duration(days: c.days));
      return c.urgency.index <= AdviceUrgency.today.index && validUntil != null && validUntil.isBefore(own) ? validUntil : own;
    }

    final fits = <({AdviceCard card, int score})>[];
    for (final c in _cards) {
      final place = topics.indexWhere(c.topics.contains);
      if (place < 0) continue;
      if (c.only.isNotEmpty && !c.only.any(about.contains)) continue;
      if (!imminent && c.days <= 7) continue;
      if (c.tier.index > level || c.maxTier.index < level) continue;
      if (c.reach > reach && !c.keepsWhenFar) continue;
      if (reach == 0 && !c.keepsWhenFar) continue;
      if (c.deps.isNotEmpty && !c.deps.any(profile.deps.contains)) continue;
      if (c.without.any(profile.deps.contains)) continue;
      if (!until(c).isAfter(now)) continue;
      if (done[c.id] case final at? when now.isBefore(at.add(Duration(days: c.redo)))) continue;
      fits.add((card: c, score: (place == 0 ? 6 : 0) + c.rank + c.focus + (c.deps.isEmpty ? 0 : 2)));
    }
    fits.sort((a, b) {
      final s = b.score.compareTo(a.score);
      return s != 0 ? s : a.card.id.compareTo(b.card.id);
    });
    final chosen = <AdviceCard>[];
    final groups = <String>{};
    // En una emergencia, primero lo que no puede esperar.
    for (final pass in [if (cap == AdviceUrgency.now) true, false]) {
      for (final f in fits) {
        final c = f.card;
        // Tres para ya, y sitio para lo que viene después.
        if (chosen.length >= (pass ? 3 : limit)) break;
        if (pass && c.urgency != AdviceUrgency.now) continue;
        if (chosen.contains(c) || (c.group.isNotEmpty && groups.contains(c.group))) continue;
        chosen.add(c);
        if (c.group.isNotEmpty) groups.add(c.group);
      }
    }
    final order = {for (final (i, c) in chosen.indexed) c.id: i};
    chosen.sort((a, b) {
      final u = when(a).index.compareTo(when(b).index);
      return u != 0 ? u : order[a.id]!.compareTo(order[b.id]!);
    });
    return [
      for (final c in chosen)
        Advice(
          id: c.id,
          text: c.text,
          why: c.why,
          urgency: when(c),
          until: until(c),
          source: c.source.name,
          url: c.source.url.isEmpty ? null : c.source.url,
          situationId: situationId,
          threatId: threatId,
        ),
    ];
  }

  /// Lo guardado, tal como lo escribe [encodeDone].
  static Map<String, DateTime> decodeDone(String? raw) {
    try {
      final j = raw == null ? null : jsonDecode(raw);
      return {
        if (j is Map)
          for (final e in j.entries)
            if (e.value case final int ms) '${e.key}': DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
      };
    } catch (_) {
      return const {};
    }
  }

  static String encodeDone(Map<String, DateTime> d) => jsonEncode({for (final e in d.entries) e.key: e.value.millisecondsSinceEpoch});
}

/// Orden: la persona marca un consejo como hecho (o lo desmarca).
class AdviceMark extends AppEvent {
  const AdviceMark({required super.source, required super.at, required this.adviceId, this.done = true});
  final String adviceId;
  final bool done;
}
