import '../../core/brain.dart';
import '../../core/situation.dart';

/// Guardar los análisis: rehacerlos cuesta minutos de IA. Los consejos no se
/// guardan: se vuelven a pedir a la biblioteca.
abstract final class BrainCodec {
  static Map<String, Object?> _finding(Finding f) => {
    't': f.text,
    's': f.standing.name,
    if (f.evidence.isNotEmpty) 'e': f.evidence,
    if (f.why.isNotEmpty) 'w': f.why,
  };
  static Finding? _asFinding(Object? j) => j is! Map || j['t'] is! String
      ? null
      : Finding(
          text: j['t'] as String,
          standing: ClaimStanding.values.asNameMap()['${j['s']}'] ?? ClaimStanding.unproven,
          evidence: _strings(j['e']),
          why: '${j['w'] ?? ''}',
        );
  static List<String> _strings(Object? j) => [if (j is List) for (final x in j) '$x'];
  static List<T> _list<T>(Object? j, T? Function(Object?) f) => [if (j is List) for (final x in j) ?f(x)];

  static Map<String, Object?> evidence(SituationEvidence e) => {
    'id': e.id,
    'k': e.kind.name,
    'o': e.origin,
    'n': e.outlet,
    't': e.title,
    'at': e.at.toIso8601String(),
    'u': ?e.url,
    'l': e.lang,
    if (e.interested) 'i': true,
    if (e.against) 'a': true,
  };
  static SituationEvidence? asEvidence(Object? j) {
    if (j is! Map || j['id'] is! String) return null;
    final at = DateTime.tryParse('${j['at']}');
    if (at == null) return null;
    return SituationEvidence(
      id: j['id'] as String,
      kind: EvidenceKind.values.asNameMap()['${j['k']}'] ?? EvidenceKind.press,
      origin: '${j['o'] ?? ''}',
      outlet: '${j['n'] ?? ''}',
      title: '${j['t'] ?? ''}',
      at: at,
      url: j['u'] as String?,
      lang: '${j['l'] ?? 'es'}',
      interested: j['i'] == true,
      against: j['a'] == true,
    );
  }

  static Map<String, Object?> analysis(SituationAnalysis a) => {
    'id': a.situationId,
    'v': a.situationVersion,
    'at': a.at.toIso8601String(),
    'what': a.what,
    'agreed': [for (final f in a.agreed) _finding(f)],
    'disputed': [for (final f in a.disputed) _finding(f)],
    'versions': [
      for (final v in a.versions)
        {'side': v.side, 'says': v.says, 'int': v.interest, 'om': v.omits, 'claims': [for (final f in v.claims) _finding(f)]},
    ],
    'matters': a.matters,
    'next': a.next,
    'gaps': a.gaps,
    'ev': [for (final e in a.evidence) evidence(e)],
    'un': a.unverified,
    'ai': a.byAi,
  };

  static SituationAnalysis withAdvice(SituationAnalysis a, List<Advice> advice) => SituationAnalysis(
    source: a.source,
    at: a.at,
    situationId: a.situationId,
    situationVersion: a.situationVersion,
    what: a.what,
    agreed: a.agreed,
    disputed: a.disputed,
    versions: a.versions,
    matters: a.matters,
    next: a.next,
    advice: advice,
    gaps: a.gaps,
    evidence: a.evidence,
    unverified: a.unverified,
    byAi: a.byAi,
  );

  static SituationAnalysis? asAnalysis(Object? j, {List<Advice> advice = const [], String source = 'brain'}) {
    if (j is! Map || j['id'] is! String) return null;
    final at = DateTime.tryParse('${j['at']}');
    if (at == null) return null;
    return SituationAnalysis(
      source: source,
      at: at,
      situationId: j['id'] as String,
      situationVersion: (j['v'] as num?)?.toInt() ?? 0,
      what: '${j['what'] ?? ''}',
      agreed: _list(j['agreed'], _asFinding),
      disputed: _list(j['disputed'], _asFinding),
      versions: _list(
        j['versions'],
        (x) => x is! Map
            ? null
            : SideVersion(
                side: '${x['side']}',
                says: '${x['says']}',
                interest: '${x['int'] ?? ''}',
                omits: '${x['om'] ?? ''}',
                claims: _list(x['claims'], _asFinding),
              ),
      ),
      matters: '${j['matters'] ?? ''}',
      next: _strings(j['next']),
      gaps: _strings(j['gaps']),
      evidence: _list(j['ev'], asEvidence),
      unverified: _strings(j['un']),
      byAi: j['ai'] == true,
      advice: advice,
    );
  }
}
