import '../../core/brain.dart';
import '../../core/news.dart';
import '../../core/origins.dart';
import '../../core/personal.dart';
import '../../core/situation.dart';
import 'chain.dart';
import 'seal.dart';
import 'sides.dart';
import 'text.dart';

/// El plan B: el análisis y el día de un vistazo sin ningún modelo, solo con
/// reglas. Es lo que se enseña hasta que la IA termina, y siempre si no hay.
abstract final class BrainRules {
  /// Las pruebas de una situación, listas para leer. Con [board] se añade el
  /// resumen que traía cada titular.
  static List<SourceNote> notes(Situation s, {NewsBoard? board, Map<String, String> pages = const {}}) {
    final sums = <String, String>{
      for (final st in board?.stories ?? const <NewsStory>[])
        for (final r in st.refs)
          if (r.summary.isNotEmpty) ...{r.id: r.summary, if (r.url != null) r.url!: r.summary},
    };
    return [
      for (final e in s.evidence)
        SourceNote(
          id: e.id,
          title: e.title,
          body: pages[e.id] ?? sums[e.id] ?? sums[e.url] ?? '',
          kind: e.kind,
          origin: e.origin,
          outlet: e.outlet,
          at: e.at,
          url: e.url,
          lang: e.lang,
          side: Sides.ofCode(Origins.stateOf(e.outlet, e.url)),
          interested: e.interested,
          against: e.against,
        ),
    ];
  }

  static SituationAnalysis analysis(Situation s, PersonalProfile p, DateTime now, {String source = 'brain', Interests? interests}) {
    final n = s.origins.length;
    final kinds = [for (final k in s.kinds) k.label.toLowerCase()];
    final proof = Situation.corroborated(s.evidence);
    final confirmed = proof
        ? 'Está confirmado por fuentes que no son parte.'
        : n >= 2
        ? 'Lo cuentan $n orígenes independientes, sin confirmación oficial.'
        : 'Por ahora lo cuenta un solo origen: hay que tomarlo con cautela.';
    // En lo que coinciden: el hecho principal, con su sello.
    final firm = [for (final e in s.evidence) if (!e.interested && !e.against) e];
    final notesOf = notes(s);
    final agreed = <Finding>[
      if (firm.isNotEmpty)
        Seal.of(
          ClaimGroup([
            for (final x in notesOf)
              if (!x.interested && !x.against) SourceClaim(side: x.side ?? BrainChain.fact, text: s.title, note: x),
          ]),
          text: BrainText.dot(BrainText.neutral(s.title)),
        ),
    ];
    final disputed = [
      for (final e in s.evidence.where((e) => e.against).take(3))
        Finding(
          text: BrainText.dot('En contra: «${e.title}»'),
          standing: ClaimStanding.unproven,
          evidence: [e.id],
          why: 'Lo publica ${e.outlet.isEmpty ? Origins.label(e.origin) : e.outlet}.',
        ),
    ];
    // Una versión por parte: los medios que hablan por un Estado, y la prensa
    // de cada bloque.
    final groups = <String, List<SourceNote>>{};
    for (final x in notesOf) {
      (groups[x.side ?? Origins.label(x.origin)] ??= []).add(x);
    }
    return SituationAnalysis(
      source: source,
      at: now,
      situationId: s.id,
      situationVersion: s.version,
      what: [
        BrainText.dot(BrainText.neutral(s.title)),
        if (s.summary.isNotEmpty && NewsDesk.fold(s.summary) != NewsDesk.fold(s.title)) BrainText.dot(BrainText.neutral(s.summary)),
        confirmed,
      ].join(' '),
      agreed: agreed,
      disputed: disputed,
      versions: [
        for (final e in groups.entries.take(5))
          SideVersion(
            side: e.key,
            says: '«${e.value.first.title}»',
            interest: interests?.call(e.key, s.title) ?? '',
            claims: [
              for (final x in e.value.take(2))
                Seal.of(ClaimGroup([SourceClaim(side: e.key, text: x.title, note: x)]), text: '«${x.title}»'),
            ],
          ),
      ],
      matters: s.impact.isNotEmpty
          ? s.impact.first
          : switch (s.reach) {
              2 => 'Pasa en tu país.',
              1 => 'Pasa en Europa: puede notarse aquí en precios, energía o viajes.',
              _ => 'Queda lejos y, por ahora, no se ve que te afecte.',
            },
      next: [
        for (final r in s.raises.take(2)) 'Iría a más si: ${BrainText.dot(BrainText.lowerFirst(r))}',
        for (final r in s.lowers.take(1)) 'Se calmaría si: ${BrainText.dot(BrainText.lowerFirst(r))}',
      ],
      advice: advice([s], p, now),
      gaps: {
        ...s.unseen.take(3),
        if (n < 2) 'Falta una segunda fuente independiente.',
        if (!kinds.contains(EvidenceKind.official.label.toLowerCase())) 'No hay fuente oficial.',
      }.toList(),
    );
  }

  /// De dónde salen los consejos: la biblioteca (`AdviceBook`), que pone el
  /// módulo al arrancar. Así estas reglas no dependen de la app.
  static List<Advice> Function(Situation s, PersonalProfile p, DateTime now) adviser = _none;
  static List<Advice> _none(Situation s, PersonalProfile p, DateTime now) => const [];

  /// Consejos de la biblioteca para estas situaciones: los más urgentes
  /// delante y sin repetir.
  static List<Advice> advice(Iterable<Situation> list, PersonalProfile p, DateTime now, {int max = 5}) {
    final seen = <String>{};
    final out = [
      for (final s in list)
        for (final a in adviser(s, p, now))
          if ((a.until == null || a.until!.isAfter(now)) && seen.add(a.id)) a,
    ];
    final order = {for (final (i, a) in out.indexed) a: i};
    out.sort((a, b) {
      final u = a.urgency.index.compareTo(b.urgency.index);
      return u != 0 ? u : order[a]!.compareTo(order[b]!);
    });
    return out.take(max).toList();
  }

  /// Lo que entra en el día: lo movido en 24 horas y lo que pide algo.
  static List<Situation> today(SituationBoard b, DateTime now, {int max = 5}) {
    final list = [
      for (final s in b.situations)
        if (!s.closed && (now.difference(s.updatedAt).inHours < 24 || s.tier.index >= ActionTier.prepare.index)) s,
    ];
    final rank = {for (final (i, s) in b.situations.indexed) s.id: i};
    list.sort((a, c) {
      final t = c.tier.index.compareTo(a.tier.index);
      return t != 0 ? t : rank[a.id]!.compareTo(rank[c.id]!);
    });
    return list.take(max).toList();
  }

  static DayDigest digest(SituationBoard b, PersonalProfile p, DateTime now, {CoverageBoard? coverage, String source = 'brain'}) {
    final list = today(b, now);
    final blind = coverage?.line;
    final String line;
    if (b.read == 0 && list.isEmpty) {
      line = 'Aún no hay datos de hoy: vigilando a ciegas.';
    } else {
      final top = list.firstOrNull;
      final near = list.where((s) => s.reach == 2).length;
      final base = switch (top?.tier) {
        ActionTier.official => 'Hay un aviso oficial: ${_short(top!.title)}.',
        ActionTier.act => 'Hay algo confirmado que pide actuar: ${_short(top!.title)}.',
        ActionTier.prepare => 'Nada urgente, pero conviene prepararse: ${_short(top!.title)}.',
        _ when list.isEmpty => 'Nada nuevo que te pida hacer algo en lo que se ha podido leer.',
        _ when near > 0 => 'Hoy no tienes que hacer nada; ${near == 1 ? 'un asunto toca' : '$near asuntos tocan'} a tu país y lo seguimos.',
        _ => 'Hoy no tienes que hacer nada. Lo más movido: ${_short(top!.title)}.',
      };
      line = blind == null ? base : '$base $blind.';
    }
    return DayDigest(
      source: source,
      at: now,
      line: line,
      happened: [
        for (final s in list)
          DigestItem(
            text: BrainText.dot(BrainText.neutral(s.title)),
            effect: s.impact.firstOrNull ?? (s.reach == 0 ? 'Nada por ahora' : s.tier.meaning),
            situationId: s.id,
            at: s.updatedAt,
            origins: s.origins.length,
          ),
      ],
      advice: advice(list, p, now),
    );
  }

  static String _short(String t) {
    final s = BrainText.lowerFirst(BrainText.neutral(t)).replaceAll(RegExp(r'[.\s]+$'), '');
    return s.length <= 110 ? s : '${s.substring(0, 107).trimRight()}…';
  }

  /// Palabras de un informe que avisa de una debilidad (varios idiomas).
  static final weakness = RegExp(
    r'vulnerab|shortage|escasez|desabastec|penurie|tekort|engpass|adequacy|margen de reserva|reserva insuficiente|winter outlook|'
    r'sin parche|unpatched|zero.?day|dia cero|fallo critico|critical flaw|outbreak|brote|understaff|dependencia de|dependence on|'
    r'dependance|warns? of|advierte de|alerta de|risk of blackout|riesgo de apagon|delestage|stockpile|existencias bajas|low stocks|aging infrastructure|envejecid',
  );
}
