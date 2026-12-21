import '../../../core/watch.dart';
import '../../../core/watch_ai.dart';
import 'extract.dart';

/// El puente entre lo que propone la IA y los casos: lo que leen las reglas
/// en el mismo formato (para compararlas con el conjunto de oro), cuándo
/// merece la pena preguntar a la IA y cómo una propuesta se convierte en
/// afirmación del caso.
abstract final class AiClaims {
  /// Lo que leen las reglas de un titular, en el formato de la IA.
  static AiExtraction readByRules(String text) {
    final verbAccuse = CaseRules.accuse.firstMatch(text);
    final verbDeny = CaseRules.deny.firstMatch(text);
    final verbClaim = CaseRules.claimResponsibility.firstMatch(text);
    final verb = [verbAccuse, verbDeny, verbClaim].whereType<RegExpMatch>().fold<RegExpMatch?>(
      null,
      (best, m) => best == null || m.start < best.start ? m : best,
    );
    final event = eventOf(text);
    final evidence = CaseRules.evidenceOf(text);
    final incident = CaseRules.incident.hasMatch(text);
    if (verb == null) {
      return AiExtraction(stance: incident ? AiStance.reports : AiStance.none, evidence: incident ? evidence : EvidenceType.none, event: event);
    }
    final found = CaseRules.actorsIn(text);
    final before = found.where((a) => a.at < verb.start).toList();
    final after = found.where((a) => a.at > verb.start).toList();
    final speaker = before.isEmpty ? null : before.last.actor.code;
    if (identical(verb, verbDeny)) {
      return AiExtraction(
        claimant: speaker ?? (found.isEmpty ? null : found.first.actor.code),
        stance: AiStance.denies,
        evidence: evidence,
        event: event,
      );
    }
    if (identical(verb, verbClaim)) {
      return AiExtraction(claimant: speaker ?? AiDictionary.other, stance: AiStance.claims, evidence: evidence, event: event);
    }
    final target =
        after.where((a) => a.actor.code != speaker).firstOrNull?.actor.code ??
        before.where((a) => a.actor.code != speaker).firstOrNull?.actor.code;
    return AiExtraction(claimant: speaker, target: target, stance: AiStance.accuses, evidence: evidence, event: event);
  }

  /// Qué tipo de suceso cuenta un titular (por palabras).
  static AiEventKind eventOf(String text) {
    final s = text.toLowerCase();
    if (RegExp(r'cyber|hack|ddos|кибер|хакер|хактив|ciber|pirat|cyberatak|haker|haktyw').hasMatch(s)) return AiEventKind.cyber;
    if (RegExp(r'cable|câble|кабел|kabel').hasMatch(s)) return AiEventKind.cable;
    if (RegExp(r'drone|dron|дрон|беспилот').hasMatch(s)) return AiEventKind.drone;
    if (RegExp(r'balloon|globo|ballon|шар|balon|airspace|espacio aéreo|espace aérien|воздушн\S* пространств|przestrze\S* powietrzn').hasMatch(s)) {
      return AiEventKind.incursion;
    }
    if (RegExp(r'explos|blast|взрыв|eksploz|wybuch').hasMatch(s)) return AiEventKind.explosion;
    if (RegExp(r'arson|incendi|поджог|зажигат|podpal|zapalaj').hasMatch(s)) return AiEventKind.arson;
    if (RegExp(r'sabota|диверс|dywers').hasMatch(s)) return AiEventKind.sabotage;
    return AiEventKind.other;
  }

  /// Las reglas no lo resuelven bien: no sacan nada, o el titular mezcla
  /// acusación y negación, o nombra a muchos actores.
  static bool rulesUnsure(String text, int ruleClaims) {
    if (ruleClaims == 0) return true;
    final verbs = [CaseRules.accuse, CaseRules.deny, CaseRules.claimResponsibility].where((r) => r.hasMatch(text)).length;
    return verbs >= 2 || CaseRules.actorsIn(text).length >= 3;
  }

  /// La fuente puede alimentar a la IA: fiabilidad A–D. Lo poco fiable (E) o
  /// sin juzgar (F) no se le manda: ahí es donde más fácil es colar órdenes.
  static bool sourceOk(Reliability? r) => r != null && r.index <= Reliability.d.index;

  /// El código aparece en el texto (si las reglas saben reconocerlo; si no,
  /// no se puede comprobar y no se penaliza).
  static bool mentioned(String code, String text) {
    final term = CaseRules.actors.where((a) => a.code == code).firstOrNull;
    if (term == null) return true;
    return term.re.hasMatch(text);
  }

  /// Hipótesis de un caso que señala a [code].
  static Hypothesis? hypothesisOf(IntelCase c, String code) =>
      c.hypotheses.where((h) => actorCodes(h.actor).contains(code)).firstOrNull;

  /// Hipótesis que hacen falta en un caso detectado por el vigía para que la
  /// propuesta cuente (el actor señalado aún no tenía la suya).
  static Hypothesis? missingHypothesis(AiProposal p, IntelCase c) {
    final t = p.fields.target;
    if (p.fields.stance != AiStance.accuses || t == null || t == AiDictionary.other) return null;
    if (hypothesisOf(c, t) != null) return null;
    return Hypothesis(id: '${c.id}:h:$t', caseId: c.id, label: 'Responsabilidad de ${AiDictionary.nameOf(t)}', actor: t);
  }

  /// La afirmación que añade una propuesta a su caso, o null si no dice nada
  /// sobre ninguna hipótesis del caso.
  static IntelClaim? toClaim(AiProposal p, IntelCase c, {SourceInfo? source}) {
    final f = p.fields;
    final speaker = f.claimant == null || f.claimant == AiDictionary.other ? null : AiDictionary.of(f.claimant);
    final supports = <String>{};
    final contradicts = <String>{};
    switch (f.stance) {
      case AiStance.accuses:
        final h = f.target == null ? null : hypothesisOf(c, f.target!);
        if (h != null) {
          supports.add(h.id);
          contradicts.addAll(c.hypotheses.where((x) => x.id != h.id).map((x) => x.id));
        }
      case AiStance.denies:
        final h = f.claimant == null ? null : hypothesisOf(c, f.claimant!);
        if (h != null) contradicts.add(h.id);
      case AiStance.claims:
        final h = f.claimant == null ? null : hypothesisOf(c, f.claimant!);
        if (h != null) supports.add(h.id);
      case AiStance.reports || AiStance.none:
        break;
    }
    if (supports.isEmpty && contradicts.isEmpty) return null;
    return IntelClaim(
      id: stableId('claim', 'ai|${p.id}'),
      caseId: c.id,
      text: p.text,
      claimant: speaker?.name ?? source?.name ?? p.sourceId,
      claimantBloc: speaker?.bloc ?? source?.bloc ?? Bloc.intl,
      at: p.at,
      sourceId: p.sourceId,
      url: p.url,
      lang: p.lang,
      evidence: f.evidence,
      reliability: source?.reliability ?? Reliability.f,
      supports: supports,
      contradicts: contradicts,
      origin: p.origin,
      byAi: p.status != ProposalStatus.corrected,
    );
  }

  /// Cómo se lee una propuesta, en una línea.
  static String describe(AiExtraction f) {
    String who(String? c) => c == null ? 'alguien sin nombrar' : (c == AiDictionary.other ? 'otro actor' : AiDictionary.nameOf(c));
    final what = switch (f.stance) {
      AiStance.accuses => '${who(f.claimant)} acusa a ${who(f.target)}',
      AiStance.denies => '${who(f.claimant)} niega su implicación',
      AiStance.claims => '${who(f.claimant)} reivindica la autoría',
      AiStance.reports => 'Cuenta el suceso sin atribuirlo',
      AiStance.none => 'No es un suceso que atribuir',
    };
    return '$what · ${f.event.label} · prueba: ${f.evidence.label.toLowerCase()}';
  }
}
