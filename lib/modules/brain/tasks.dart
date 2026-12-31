import '../../core/brain.dart';
import '../../core/news.dart';
import '../../core/situation.dart';
import '../../core/strategic_filter.dart';
import 'chain.dart';
import 'prompts.dart';
import 'rules.dart';
import 'text.dart';

/// Los trabajos cortos: el día de un vistazo, señales débiles y puntos
/// débiles. Lo que no pasa las comprobaciones se queda como lo dejan las
/// reglas.
abstract final class BrainTasks {
  static Future<DayDigest> digest(BrainChain chain, DayDigest plain, List<Situation> list, String home, DateTime now) async {
    if (list.isEmpty) return plain;
    final notes = [
      for (final (i, s) in list.indexed)
        '${i + 1}. ${BrainText.dot(BrainText.safe(s.title, max: 200).text)}'
            '${s.summary.isEmpty ? '' : ' ${BrainText.dot(BrainText.safe(s.summary, max: 220).text)}'}'
            ' Orígenes: ${s.origins.length}. ${s.tier.label}: ${s.tier.meaning}'
            '${s.impact.isEmpty ? '' : ' Efecto: ${s.impact.first}'}',
    ];
    bool ok(String t) => t.isNotEmpty && BrainText.judging(t).isEmpty && BrainText.newNumbers(t, notes).isEmpty && BrainText.spanish(t);
    final got = await chain.askJson<({String line, Map<int, (String, String)> items})>(
      system: BrainPrompts.digestSystem,
      prompt: BrainPrompts.digest(notes, home),
      schema: BrainPrompts.digestSchema,
      maxTokens: 520,
      check: (j) {
        final line = BrainText.neutral(BrainText.field(j['line'], max: 220));
        if (j['items'] is! List) return null;
        return (
          line: line,
          items: {
            for (final x in j['items']! as List)
              if (x is Map && x['n'] is int)
                x['n'] as int: (BrainText.neutral(BrainText.field(x['text'], max: 220)), BrainText.neutral(BrainText.field(x['effect'], max: 110))),
          },
        );
      },
    );
    if (got == null) return plain;
    // Lo urgente se dice con las palabras de las reglas: que la IA no lo ablande.
    final urgent = list.first.tier.index >= ActionTier.act.index;
    return DayDigest(
      source: plain.source,
      at: now,
      // La frase del día la leen todos: solo vale si habla de lo primero de la
      // lista y no manda a nadie hacer nada (los consejos van aparte, con su porqué).
      line: urgent || plain.line.contains('ciegas') || !ok(got.line) || !_same(got.line, notes.first) || _orders.hasMatch(NewsDesk.fold(got.line))
          ? plain.line
          : BrainText.dot(got.line),
      happened: [
        for (final (i, h) in plain.happened.indexed)
          DigestItem(
            // Un suceso concreto se queda como se contó: la IA tiende a
            // cambiarlo por una generalidad. Solo escribe donde no lo hay.
            text: switch (got.items[i + 1]) {
              _ when i < list.length && list[i].events.any((e) => e.title == h.text) => h.text,
              (final t, _) when ok(t) && _same(t, h.text) => BrainText.dot(t),
              _ => h.text,
            },
            effect: switch (got.items[i + 1]) {
              (_, final e) when e.length >= 5 && list[i].impact.isNotEmpty && ok(e) => e,
              _ => h.effect,
            },
            situationId: h.situationId,
            at: h.at,
            origins: h.origins,
          ),
      ],
      advice: plain.advice,
      byAi: true,
    );
  }

  static final _orders = RegExp(r'\b(?:actualice|prepare|evite|mantenga|revise|verifique|asegurese|compruebe|siga|este atent|debe|deben|deberia|actualiza|prepara|evita|revisa)\w*');

  /// Habla de lo mismo que la nota (que no haya cambiado de número).
  static bool _same(String a, String b) {
    final x = NewsDesk.words(a), y = NewsDesk.words(b);
    return x.isEmpty || y.isEmpty || x.any(y.contains);
  }

  static Future<SignalReview?> signal(BrainChain chain, Situation s, DateTime now) async {
    final t = BrainText.safe(s.title, max: 240).text;
    if (t.isEmpty) return null;
    return chain.askJson<SignalReview>(
      system: BrainPrompts.signalSystem,
      prompt: BrainPrompts.signal(t),
      schema: BrainPrompts.signalSchema,
      maxTokens: 90,
      check: (j) => j['strategic'] is! bool
          ? null
          : SignalReview(
              source: 'brain',
              at: now,
              situationId: s.id,
              strategic: j['strategic']! as bool,
              domain: SituationDomain.values.asNameMap()['${j['layer']}'],
              why: BrainText.neutral(BrainText.field(j['why'], max: 140)),
            ),
    );
  }

  static String proposalId(WeaknessReport r) => 'debil:${r.id}';

  static SituationEvidence _evidence(WeaknessReport r) => SituationEvidence(
    id: r.id,
    kind: r.kind,
    origin: r.kind == EvidenceKind.official ? 'oficial:${r.outlet}' : 'web:${r.outlet}',
    outlet: r.outlet,
    title: r.title,
    at: r.at,
    url: r.url,
    lang: r.lang,
  );

  /// Países que nombra el informe: los pone el código, no el modelo.
  static Set<String> _countries(WeaknessReport r) =>
      r.countries.isNotEmpty ? r.countries : StrategicFilter.places('${r.title}. ${r.text}').states.take(6).toSet();

  /// Lee el informe con el modelo. Sin cita real no hay propuesta.
  static Future<ThreatProposal?> weakness(BrainChain chain, WeaknessReport r, DateTime now) async {
    final text = BrainText.safe('${BrainText.dot(r.title)} ${r.text}', max: 1100).text;
    if (text.length < 40) return null;
    final got = await chain.askJson<({ThreatProposal? p})>(
      system: BrainPrompts.weaknessSystem,
      prompt: BrainPrompts.weakness(text),
      schema: BrainPrompts.weaknessSchema,
      maxTokens: 260,
      check: (j) {
        if (j['found'] == false) return (p: null);
        final title = BrainText.neutral(BrainText.field(j['title'], max: 110));
        final weak = BrainText.neutral(BrainText.field(j['weakness'], max: 240));
        final quote = BrainText.quote(j['quote'], text);
        bool ok(String t) => t.length >= 10 && BrainText.spanish(t) && BrainText.judging(t).isEmpty && BrainText.newNumbers(t, [text]).isEmpty;
        if (!ok(title) || !ok(weak) || quote.isEmpty) return null;
        return (p: ThreatProposal(
          source: 'brain',
          at: now,
          id: proposalId(r),
          title: title,
          domain: r.domain ?? SituationDomain.values.asNameMap()['${j['layer']}'] ?? StrategicFilter.judge(r.title).domain,
          weakness: BrainText.dot(weak),
          quote: quote,
          evidence: [_evidence(r)],
          countries: _countries(r),
          byAi: true,
        ));
      },
    );
    return got?.p;
  }

  /// Sin modelo: solo si el informe dice con palabras claras que hay una
  /// debilidad, y con su frase copiada.
  static ThreatProposal? weaknessByRule(WeaknessReport r, DateTime now) {
    final s = BrainText.sentences('${BrainText.dot(r.title)} ${r.text}').where((x) => BrainRules.weakness.hasMatch(NewsDesk.fold(x))).firstOrNull;
    if (s == null) return null;
    final words = s.split(' ');
    return ThreatProposal(
      source: 'brain',
      at: now,
      id: proposalId(r),
      title: BrainText.neutral(r.title),
      domain: r.domain ?? StrategicFilter.judge(r.title).domain,
      weakness: 'Lo avisa ${r.outlet.isEmpty ? 'un informe público' : r.outlet}.',
      quote: words.take(15).join(' '),
      evidence: [_evidence(r)],
      countries: _countries(r),
    );
  }
}
