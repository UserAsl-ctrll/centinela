/// «Ahora mismo»: las noticias reales de las últimas horas, una fila por
/// suceso y ordenadas por lo que son (sabotajes, ataques, ciberataques…).
///
/// Sale de las mismas piezas que las situaciones, sin IA: cada suceso lleva
/// quién lo cuenta, cuántos orígenes independientes tiene y a qué situación
/// pertenece, que es donde está el análisis.
library;

import 'events.dart';
import 'news.dart';
import 'situation.dart';
import 'situation_signals.dart';
import 'situation_theatres.dart';
import 'strategic_filter.dart';

enum NowKind {
  sabotage('Sabotajes', 'Sabotaje y espionaje'),
  attack('Ataques', 'Ataque'),
  cyber('Ciberataques', 'Ciberseguridad'),
  military('Ejércitos', 'Movimiento militar'),
  supply('Energía y rutas', 'Energía y rutas'),
  hazard('Emergencias', 'Catástrofe o salud'),
  economy('Economía', 'Economía y sanciones'),
  politics('Política', 'Política y diplomacia');

  const NowKind(this.plural, this.label);

  /// Para el filtro y para una fila.
  final String plural;
  final String label;

  static const _ideas = <(NowKind, Set<String>)>[
    (sabotage, {'sabotage', 'seabed', 'shadowfleet', 'spy', 'gnss', 'disinfo'}),
    (cyber, {'cyber', 'vuln', 'ransom'}),
    (hazard, {'cbrn', 'plague', 'quake', 'disaster', 'outbreak', 'spacewx'}),
    (attack, {'battle', 'terror'}),
  ];

  /// De qué va un titular, por lo que dice él y no el tema en el que cae.
  /// Hablar de una tregua o de unas sanciones no es un ataque.
  static NowKind of(Set<String> ideas, SituationDomain domain) {
    bool has(Set<String> x) => ideas.any(x.contains);
    for (final (k, x) in _ideas) {
      if (has(x)) return k;
    }
    if (has(const {'truce', 'treaty', 'meet', 'dipbreak'})) return politics;
    if (has(const {'kinetic'})) return attack;
    if (has(const {'troops', 'drills', 'arms', 'weapon', 'mobilize', 'nucpost', 'airspace', 'violation'})) return military;
    if (has(const {'sanction', 'trade', 'chips', 'finance', 'laborstrike'})) return economy;
    if (has(const {'outage', 'energysup', 'ship', 'seized'})) return supply;
    return switch (domain) {
      SituationDomain.hybrid => sabotage,
      SituationDomain.cyber => cyber,
      SituationDomain.military => military,
      SituationDomain.energy => supply,
      SituationDomain.economic => economy,
      SituationDomain.cbrn || SituationDomain.health || SituationDomain.natural || SituationDomain.space => hazard,
      SituationDomain.political || SituationDomain.social => politics,
    };
  }
}

/// Cuánto te puedes fiar, contado y no opinado.
enum NowTrust {
  official('Lo dice una fuente oficial'),
  several('Lo cuentan varias fuentes independientes'),
  same('Lo cuentan varios medios parecidos'),
  single('Una sola fuente, sin confirmar');

  const NowTrust(this.label);
  final String label;
}

class NowItem {
  const NowItem({
    required this.id,
    required this.kind,
    required this.title,
    required this.at,
    required this.sources,
    this.lang = 'es',
    this.summary = '',
    this.origins = 1,
    this.outlets = 1,
    this.trust = NowTrust.single,
    this.places = const {},
    this.situationId,
    this.score = 0,
  });
  final String id;
  final NowKind kind;

  /// En español si ya hay traducción; si no, como lo publicó su fuente.
  final String title;
  final String lang;

  /// Lo que cuenta la fuente debajo del titular (vacío si no trae nada).
  final String summary;
  final DateTime at;

  /// De la más nueva a la más vieja, con su enlace.
  final List<SituationEvidence> sources;

  /// Orígenes independientes (diez medios copiando a una agencia son uno).
  final int origins;

  /// Medios distintos que lo publican, copien o no.
  final int outlets;
  final NowTrust trust;
  final Set<String> places;

  /// Dónde está el análisis.
  final String? situationId;
  final double score;
}

class NowBoard extends AppEvent {
  const NowBoard({required super.source, required super.at, required this.items, this.read = 0});

  /// De lo que más pesa a lo que menos.
  final List<NowItem> items;
  final int read;

  List<NowItem> of(NowKind? k) => k == null ? items : [for (final i in items) if (i.kind == k) i];
  NowItem? byId(String id) => items.where((i) => i.id == id).firstOrNull;

  @override
  bool get keepHistory => false;
}

abstract final class NowNews {
  static const window = Duration(hours: 36);

  /// Sabotajes y ciberataques hay pocos y tardan en aclararse: cuatro días.
  static const longWindow = Duration(days: 4);

  /// Homenajes, opinión y explicaciones: hablan de un suceso, no lo son.
  static final _notNews = RegExp(
    r'homenaje|\bfuneral|^(?:opinion|editorial|analisis|entrevista|explicado|perfil|podcast|video|fotos|galeria)\b|^(?:por que|que sabemos|lo que sabemos|como (?:se|la|el|los|las|un|una)|quien es)\b',
  );
  static final _live = RegExp(r'^\s*(?:en vivo|en directo|directo|live|ultima hora)\s*[-–—:•|]\s*', caseSensitive: false);
  static const max = 120;

  /// [homes]: a qué situación va cada pieza. [summaries]: lo que decía cada
  /// fuente debajo del titular, ya en español.
  static List<NowItem> build(
    Iterable<SignalPiece> pieces,
    DateTime now, {
    Map<String, String> homes = const {},
    Map<String, String> summaries = const {},
    String home = 'BE',
  }) {
    final facts = <String, List<SignalPiece>>{};
    for (final p in pieces) {
      if (p.weak || p.resolved || p.evidence.origin.startsWith('GDELT') || p.evidence.kind == EvidenceKind.measurement) continue;
      if (now.difference(p.at) > longWindow) continue;
      (facts[p.fact ?? p.id] ??= []).add(p);
    }
    final out = <NowItem>[];
    for (final MapEntry(key: id, value: list) in facts.entries) {
      final item = _item(id, list, now, homes, summaries, home);
      if (item != null) out.add(item);
    }
    out.sort((a, b) => b.score.compareTo(a.score));
    return _spread(_unique(out)).take(max).toList();
  }

  static NowItem? _item(String id, List<SignalPiece> list, DateTime now, Map<String, String> homes, Map<String, String> summaries, String home) {
    list.sort((a, b) => b.at.compareTo(a.at));
    // Lo que solo cuenta una parte interesada no es una noticia: es su versión.
    final fair = [for (final p in list) if (!p.evidence.interested) p];
    if (fair.isEmpty) return null;
    String? es(SignalPiece p) => p.evidence.lang == 'es' ? p.evidence.title : p.headline;
    final clear = [for (final p in fair) if (!p.aside) p];
    final from = clear.isEmpty ? fair : clear;
    final said = from.where((p) => es(p) != null).firstOrNull ?? from.where((p) => p.evidence.lang == 'en').firstOrNull ?? from.first;
    final own = StrategicFilter.judgeBoth(said.evidence.title, es(said));
    // El titular que se enseña tiene que valer por sí mismo.
    if (!own.kept && said.evidence.kind != EvidenceKind.official) return null;
    final origins = {for (final p in fair) p.evidence.origin}.length;
    // Unas palabras contadas por uno solo no son un suceso.
    if (origins < 2 && said.evidence.kind.cheap) return null;
    final official = fair.any((p) => p.evidence.kind == EvidenceKind.official);
    final title = (es(said) ?? said.evidence.title).replaceFirst(_live, '');
    if (_notNews.hasMatch(NewsDesk.fold(title))) return null;
    final about = NowKind.of(own.ideas.isEmpty ? said.ideas : own.ideas, own.kept ? own.domain : said.domain);
    // Anunciar, amenazar o pensarse un ataque no es un ataque.
    final kind = own.words && (about == NowKind.attack || about == NowKind.military) ? NowKind.politics : about;
    if (kind != NowKind.sabotage && kind != NowKind.cyber && now.difference(list.first.at) > window) return null;
    final places = own.states.isEmpty ? said.states : own.states;
    final outlets = _outlets([for (final p in fair) p.evidence]);
    final trust = _trust(official, origins, outlets);
    final hours = now.difference(list.first.at).inMinutes / 60;
    final score =
        (origins > 5 ? 5 : origins) * 1.5 +
        (outlets > 6 ? 6 : outlets) * 0.3 +
        (official ? 1.5 : 0) +
        (places.contains(home) ? 3 : 0) +
        switch (kind) {
          NowKind.sabotage => 2.5,
          NowKind.attack => 2,
          NowKind.cyber || NowKind.hazard => 1.2,
          NowKind.military || NowKind.supply => 1,
          _ => 0,
        } -
        (es(said) == null ? 2 : 0) -
        (hours < 0 ? 0 : hours) / 5;
    return NowItem(
      id: id,
      kind: kind,
      title: title,
      lang: es(said) == null ? said.evidence.lang : 'es',
      summary: _summary([said, ...from], summaries, es(said) ?? said.evidence.title),
      at: list.first.at,
      sources: [for (final p in list.take(12)) p.evidence],
      origins: origins,
      outlets: outlets,
      trust: trust,
      places: places,
      situationId: _home(list, places, homes),
      score: score,
    );
  }

  /// Su situación, si de verdad va de lo mismo: un análisis de Corea debajo de
  /// una noticia de Turquía es peor que ninguno.
  static String? _home(List<SignalPiece> list, Set<String> places, Map<String, String> homes) {
    bool fits(String id) {
      // Un suceso suelto no tiene análisis de su asunto: sería el suyo mismo.
      if (Theatres.ofSituation(id) == null && !Theatres.themes.keys.any((k) => id.startsWith('sit:$k:'))) return false;
      final t = Theatres.ofSituation(id);
      return t == null || t.core.isEmpty || places.any(t.core.contains) || list.first.chokepoints.any(t.chokepoints.contains);
    }

    return list.map((p) => homes[p.id]).nonNulls.where(fits).firstOrNull ??
        homes.values.where((id) => Theatres.ofSituation(id)?.core.isNotEmpty ?? false).where(fits).firstOrNull;
  }

  static String _summary(List<SignalPiece> from, Map<String, String> summaries, String title) {
    for (final p in from) {
      final s = summaries[p.id]?.trim() ?? '';
      if (s.length < 40 || NewsDesk.fold(s) == NewsDesk.fold(title)) continue;
      if (s.length <= 420) return s;
      final cut = s.lastIndexOf(RegExp(r'[.!?] '), 420);
      return cut > 120 ? s.substring(0, cut + 1) : '${s.substring(0, s.lastIndexOf(' ', 400))}…';
    }
    return '';
  }

  static int _outlets(Iterable<SituationEvidence> list) =>
      {for (final e in list) if (!e.interested) e.outlet.isEmpty ? e.origin : e.outlet}.length;

  static NowTrust _trust(bool official, int origins, int outlets) => official
      ? NowTrust.official
      : origins >= 2
      ? NowTrust.several
      : outlets >= 2
      ? NowTrust.same
      : NowTrust.single;

  static Set<String> _words(String s) => {
    for (final w in NewsDesk.fold(s).split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)))
      if (w.length >= 4) w,
  };

  /// La misma noticia puede llegar por dos caminos (prensa, voces, flanco
  /// este): se queda la que más pesa, con las fuentes de las dos.
  static List<NowItem> _unique(List<NowItem> sorted) {
    final out = <NowItem>[];
    final words = <Set<String>>[];
    for (final i in sorted) {
      final w = _words(i.title);
      final urls = {for (final s in i.sources) ?s.url};
      final at = [
        for (var k = 0; k < out.length; k++)
          if (out[k].sources.any((s) => urls.contains(s.url)) || _alike(w, words[k])) k,
      ].firstOrNull;
      if (at == null) {
        out.add(i);
        words.add(w);
        continue;
      }
      out[at] = _join(out[at], i);
    }
    return out;
  }

  static bool _alike(Set<String> a, Set<String> b) {
    if (a.length < 3 || b.length < 3) return false;
    final n = a.intersection(b).length;
    return n / (a.length + b.length - n) >= 0.5;
  }

  static NowItem _join(NowItem a, NowItem b) {
    final seen = {for (final s in a.sources) s.url ?? s.id};
    final sources = [...a.sources, for (final s in b.sources) if (seen.add(s.url ?? s.id)) s]..sort((x, y) => y.at.compareTo(x.at));
    final origins = {for (final s in sources) if (!s.interested) s.origin}.length;
    final outlets = _outlets(sources);
    final official = a.trust == NowTrust.official || b.trust == NowTrust.official;
    return NowItem(
      id: a.id,
      kind: a.kind,
      title: a.title,
      lang: a.lang,
      summary: a.summary.isEmpty ? b.summary : a.summary,
      at: a.at.isAfter(b.at) ? a.at : b.at,
      sources: sources.take(12).toList(),
      origins: origins,
      outlets: outlets,
      trust: _trust(official, origins, outlets),
      places: a.places,
      situationId: a.situationId ?? b.situationId,
      score: a.score,
    );
  }

  /// Para que arriba no salga cinco veces la misma guerra: cada noticia más de
  /// una situación o de una clase espera un poco.
  static List<NowItem> _spread(List<NowItem> sorted) {
    final left = [...sorted];
    final n = <Object, int>{};
    final out = <NowItem>[];
    double worth(NowItem i) => i.score - 1.4 * (n[i.situationId ?? i.id] ?? 0) - 0.7 * (n[i.kind] ?? 0);
    // Solo importa el orden de lo que se ve primero.
    while (left.isNotEmpty && out.length < 30) {
      final best = left.reduce((a, b) => worth(b) > worth(a) ? b : a);
      left.remove(best);
      out.add(best);
      n[best.situationId ?? best.id] = (n[best.situationId ?? best.id] ?? 0) + 1;
      n[best.kind] = (n[best.kind] ?? 0) + 1;
    }
    return [...out, ...left];
  }
}
