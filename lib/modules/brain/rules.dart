import '../../core/brain.dart';
import '../../core/countries.dart';
import '../../core/news.dart';
import '../../core/origins.dart';
import '../../core/personal.dart';
import '../../core/situation.dart';
import '../../core/situation_theatres.dart';
import '../../core/strategic_filter.dart';
import '../../core/translate.dart' show Langs, Script, Scripts;
import 'chain.dart';
import 'seal.dart';
import 'sides.dart';
import 'text.dart';

/// El plan B: el análisis y el día de un vistazo sin ningún modelo, solo con
/// reglas. Es lo que se enseña hasta que la IA termina, y siempre si no hay.
abstract final class BrainRules {
  /// Las pruebas de una situación, listas para leer. Con [board] se añade el
  /// resumen que traía cada titular. [spanish]: la traducción de un texto, si
  /// la hay y es buena; una IA pequeña lee mucho mejor en español que en checo.
  static List<SourceNote> notes(
    Situation s, {
    NewsBoard? board,
    Map<String, String> pages = const {},
    String? Function(String text)? spanish,
  }) {
    final sums = <String, String>{
      for (final st in board?.stories ?? const <NewsStory>[])
        for (final r in st.refs)
          if (r.summary.isNotEmpty) ...{r.id: r.summary, if (r.url != null) r.url!: r.summary},
    };
    return [
      for (final e in s.evidence)
        if (Langs.canon(e.lang) == 'es' ? null : spanish?.call(e.title) case final es)
          SourceNote(
            id: e.id,
            title: es ?? e.title,
            body: switch (pages[e.id] ?? sums[e.id] ?? sums[e.url] ?? '') {
              final b when es != null && b.isNotEmpty => spanish?.call(b) ?? b,
              final b => b,
            },
            kind: e.kind,
            origin: e.origin,
            outlet: e.outlet,
            at: e.at,
            url: e.url,
            lang: es == null ? e.lang : 'es',
            side: Sides.ofCode(Origins.stateOf(e.outlet, e.url)),
            interested: e.interested,
            against: e.against,
          ),
    ];
  }

  /// Un titular de prensa que ni pasa el filtro ni nombra un país se juntó por
  /// una palabra suelta («tregua de Año Nuevo» y «fuegos de Año Nuevo»).
  static bool belongs(SourceNote n) =>
      n.kind == EvidenceKind.measurement ||
      n.kind == EvidenceKind.costly ||
      !StrategicFilter.languages.contains(n.lang) ||
      StrategicFilter.judge(n.title).kept ||
      StrategicFilter.places(n.title).states.isNotEmpty ||
      Countries.mentionedIn(n.title).isNotEmpty;

  /// Que un medio estatal cuente algo de un tercero tampoco entra en el asunto.
  /// Ni un titular que solo nombra países que no se la juegan ahí.
  static bool fits(SourceNote n, Situation s) {
    if (!belongs(n)) return false;
    final board = Theatres.ofSituation(s.id);
    if (board == null) return true;
    final v = StrategicFilter.judge(n.title);
    if (board.core.isNotEmpty && v.states.isNotEmpty && !v.states.any(board.core.contains) && !v.chokepoints.any(board.chokepoints.contains)) {
      return false;
    }
    return n.side == null || _onTopic(n, s);
  }

  /// Negarlo también es una versión, aunque no diga más.
  static final _denies = RegExp(r'\bnieg|\bdesmient|\brechaz|\bdenie|\brejects?\b|\bdement|\bontken|опроверг|отрица|спросту');

  /// ¿Habla de esto? Que un medio chino cuente algo de Japón no es la versión
  /// de China sobre Taiwán: tiene que nombrar el sitio, o su propio país.
  static bool _onTopic(SourceNote x, Situation s) {
    if (_denies.hasMatch(NewsDesk.fold(x.title))) return true;
    final v = StrategicFilter.judge(x.title);
    final board = Theatres.ofSituation(s.id);
    if (!v.kept || board == null) return v.kept;
    return v.states.any((c) => board.core.contains(c) || Sides.ofCode(c) == x.side) || v.chokepoints.any(board.chokepoints.contains);
  }

  static List<SourceNote> _about(List<SourceNote> all, SituationEvent e) => [
    for (final x in all)
      if (e.evidence.contains(x.id)) x,
  ];

  static SituationAnalysis analysis(Situation s, PersonalProfile p, DateTime now, {String source = 'brain', Interests? interests}) {
    final n = s.origins.length;
    final kinds = [for (final k in s.kinds) k.label.toLowerCase()];
    final proof = Situation.corroborated(s.evidence);
    final confirmed = proof
        ? 'Está confirmado por fuentes que no son parte.'
        : n >= 2
        ? 'Lo cuentan $n orígenes independientes, sin confirmación oficial.'
        : 'Por ahora lo cuenta un solo origen: hay que tomarlo con cautela.';
    final notesOf = notes(s);
    // En lo que coinciden: los sucesos que cuentan dos orígenes o más, o que
    // están medidos. El nombre del tema no es un hecho.
    final agreed = <Finding>[
      for (final e in s.events)
        if (_about(notesOf, e) case final about when about.isNotEmpty && ({for (final x in about) x.origin}.length >= 2 || about.any((x) => x.kind == EvidenceKind.measurement)))
          Seal.of(
            ClaimGroup([for (final x in about) SourceClaim(side: x.side ?? BrainChain.fact, text: e.title, note: x)]),
            text: e.title,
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
    // Una versión por parte: quien habla por un Estado, y solo si dice algo
    // del asunto. La prensa no es una parte: sus sucesos van arriba.
    final groups = <String, List<SourceNote>>{};
    for (final x in notesOf) {
      if (!x.interested || !_onTopic(x, s)) continue;
      final mine = groups[x.side ?? Origins.label(x.origin).replaceFirst('Voz del Estado: ', '')] ??= [];
      if (mine.length < 3 && mine.every((y) => NewsDesk.fold(y.title) != NewsDesk.fold(x.title))) mine.add(x);
    }
    return SituationAnalysis(
      source: source,
      at: now,
      situationId: s.id,
      situationVersion: s.version,
      what: [
        BrainText.dot(BrainText.neutral(s.summary.isEmpty ? s.title : s.summary)),
        confirmed,
      ].join(' '),
      agreed: agreed,
      disputed: disputed,
      versions: [
        for (final e in groups.entries.take(5))
          SideVersion(
            side: e.key,
            says: e.value.first.title,
            interest: interests?.call(e.key, s.title) ?? '',
            claims: [
              for (final x in e.value.skip(1))
                Seal.of(ClaimGroup([SourceClaim(side: e.key, text: x.title, note: x)]), text: x.title),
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
    // Actualizar un programa conviene, pero no va por delante de una guerra.
    int weight(Situation s) => _chore(s) ? ActionTier.watch.index : s.tier.index;
    list.sort((a, c) {
      final t = weight(c).compareTo(weight(a));
      if (t != 0) return t;
      // De lo que ha pasado algo concreto se habla antes.
      final e = (a.events.isEmpty ? 1 : 0) - (c.events.isEmpty ? 1 : 0);
      if (e != 0) return e;
      final chore = (_chore(a) ? 1 : 0) - (_chore(c) ? 1 : 0);
      return chore != 0 ? chore : rank[a.id]!.compareTo(rank[c.id]!);
    });
    final chore = list.where(_chore).firstOrNull;
    final out = list.take(max).toList();
    // Lo que pide algo nunca se cae de la lista: cierra el día.
    if (chore != null && !out.contains(chore)) out.last = chore;
    return out;
  }

  /// Pide algo sencillo en casa, pero lo que pasa queda lejos.
  static bool _chore(Situation s) => s.tier == ActionTier.prepare && s.reach < 2;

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
        ActionTier.prepare when !_chore(top!) => 'Nada urgente, pero conviene prepararse: ${_short(top.title)}.',
        ActionTier.prepare => 'Nada urgente. Conviene tener al día móvil y ordenador: ${_short(top!.title)}.',
        _ when list.isEmpty => 'Nada nuevo que te pida hacer algo en lo que se ha podido leer.',
        _ when near > 0 => 'Hoy no tienes que hacer nada; ${near == 1 ? 'un asunto toca' : '$near asuntos tocan'} a tu país y lo seguimos.',
        _ when list.any(_chore) => 'Nada urgente en tu país. Lo más movido: ${_short(top!.title)}.',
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
            // Lo que ha pasado, tal y como se contó. Sin un suceso claro, el tema.
            text: s.events.where((e) => Scripts.of(e.title) == Script.latin).firstOrNull?.title ?? BrainText.dot(BrainText.neutral(s.title)),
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
