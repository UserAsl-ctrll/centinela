import 'dart:convert';
import 'dart:math';

import '../../../core/countries.dart';
import '../../../core/events.dart';
import '../../../core/personal.dart';
import '../foresight.dart';
import 'knowledge.dart';
import 'series.dart';

/// Una arista del grafo causal.
class CausalEdge {
  const CausalEdge({
    required this.from,
    required this.to,
    required this.weight,
    required this.lag,
    required this.why,
    this.learned = false,
  });
  final String from;
  final String to;
  final double weight;
  final String lag;
  final String why;

  /// Aprendida de un patrón confirmado, no del conocimiento de partida.
  final bool learned;
}

/// Qué señal, en un país con qué papel, pone en marcha qué nodo.
class CausalEntry {
  const CausalEntry({required this.kinds, required this.role, required this.node, required this.label});
  final Set<String> kinds;
  final String role;
  final String node;
  final String label;
}

/// Exposición de un país en un ámbito.
class Exposure {
  const Exposure({required this.weight, required this.why, this.refs = const []});
  final double weight;
  final String why;
  final List<SourceRef> refs;
}

/// La base de conocimiento ([knowledgeJson]) ya leída.
class Knowledge {
  Knowledge._(this.roles, this.homeRoles, this.entries, this.nodes, this.edges, this.profiles);

  factory Knowledge.parse(String raw) {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    Set<String> codes(Object? l) => {for (final c in (l as List? ?? const [])) '$c'};
    final roles = {for (final e in (j['roles'] as Map<String, dynamic>).entries) e.key: codes(e.value)};
    final homeRoles = {
      for (final e in (j['homeRoles'] as Map<String, dynamic>? ?? const {}).entries)
        e.key: {for (final r in (e.value as Map<String, dynamic>).entries) r.key: codes(r.value)},
    };
    final entries = [
      for (final e in (j['entries'] as List).cast<Map<String, dynamic>>())
        CausalEntry(
          kinds: codes(e['kinds']),
          role: e['role'] as String,
          node: e['node'] as String,
          label: e['label'] as String,
        ),
    ];
    final nodes = (j['nodes'] as Map<String, dynamic>).cast<String, String>();
    final edges = <String, List<CausalEdge>>{};
    for (final e in (j['edges'] as List).cast<Map<String, dynamic>>()) {
      final edge = CausalEdge(
        from: e['f'] as String,
        to: e['t'] as String,
        weight: (e['w'] as num).toDouble(),
        lag: e['lag'] as String? ?? '',
        why: e['why'] as String? ?? '',
      );
      edges.putIfAbsent(edge.from, () => []).add(edge);
    }
    final profiles = <String, ({String name, Map<ImpactDomain, Exposure> exposure})>{};
    for (final p in (j['profiles'] as Map<String, dynamic>).entries) {
      final v = p.value as Map<String, dynamic>;
      profiles[p.key] = (
        name: v['name'] as String,
        exposure: {
          for (final e in (v['exposure'] as Map<String, dynamic>).entries)
            ImpactDomain.values.byName(e.key): Exposure(
              weight: ((e.value as Map)['w'] as num).toDouble(),
              why: (e.value as Map)['why'] as String,
              refs: [for (final r in ((e.value as Map)['refs'] as List? ?? const [])) SourceRef(name: r['n'] as String, url: r['u'] as String?)],
            ),
        },
      );
    }
    return Knowledge._(roles, homeRoles, entries, nodes, edges, profiles);
  }

  static Knowledge? _builtIn;
  static Knowledge get builtIn => _builtIn ??= Knowledge.parse(knowledgeJson);

  final Map<String, Set<String>> roles;
  final Map<String, Map<String, Set<String>>> homeRoles;
  final List<CausalEntry> entries;
  final Map<String, String> nodes;
  final Map<String, List<CausalEdge>> edges;
  final Map<String, ({String name, Map<ImpactDomain, Exposure> exposure})> profiles;

  String label(String node) => nodes[node] ?? node;

  /// Una copia con lo aprendido: cada patrón confirmado, en sentido directo,
  /// entre dos series que el grafo representa con nodos distintos y sin
  /// arista entre ellos, se convierte en una arista nueva. Fuerza prudente
  /// (60 % de la correlación, entre 0,1 y 0,4): lo aprendido no puede pesar
  /// más que lo que se sabe.
  Knowledge withLearned(List<DiscoveredLink> links, SeriesBook book, String home) {
    final added = <String, List<CausalEdge>>{for (final e in edges.entries) e.key: [...e.value]};
    var any = false;
    for (final l in links) {
      if (l.status != PatternStatus.confirmed || l.r <= 0) continue;
      final ma = book.meta[l.a], mb = book.meta[l.b];
      if (ma == null || mb == null) continue;
      final a = Impact.nodeOfSeries(ma, home, this), b = Impact.nodeOfSeries(mb, home, this);
      if (a == null || b == null || a == b) continue;
      if ((added[a] ?? const []).any((e) => e.to == b)) continue;
      final pct = (l.r * 100).round();
      added
          .putIfAbsent(a, () => [])
          .add(
            CausalEdge(
              from: a,
              to: b,
              weight: (l.r * 0.6).clamp(0.1, 0.4).toDouble(),
              lag: l.lagDays == 0 ? 'el mismo día' : '≈ ${l.lagDays} días',
              why: 'Aprendido por Centinela: «${l.aLabel}» se adelanta a «${l.bLabel}» (fuerza $pct %, '
                  'confirmado con datos posteriores).',
              learned: true,
            ),
          );
      any = true;
    }
    return any ? Knowledge._(roles, homeRoles, entries, nodes, added, profiles) : this;
  }

  /// Aristas aprendidas (para enseñarlas).
  List<CausalEdge> get learnedEdges => [
    for (final l in edges.values)
      for (final e in l)
        if (e.learned) e,
  ];

  /// ¿Tiene [country] el papel [role] para alguien que vive en [home]?
  bool hasRole(String role, String? country, String home) {
    if (role == 'any') return true;
    if (country == null) return false;
    if (role == 'home') return country == home;
    if (country == home) return false; // lo de tu país entra por sus propios temas
    if (role.startsWith('home:')) return homeRoles[home]?[role.substring(5)]?.contains(country) ?? false;
    return roles[role]?.contains(country) ?? false;
  }

  /// Camino más corto de [from] a [to] en el grafo (null = no hay).
  List<String>? path(String from, String to, {int maxDepth = 5}) {
    final prev = <String, String>{};
    var frontier = [from];
    final seen = {from};
    for (var d = 0; d < maxDepth && frontier.isNotEmpty; d++) {
      final next = <String>[];
      for (final n in frontier) {
        for (final e in edges[n] ?? const <CausalEdge>[]) {
          if (!seen.add(e.to)) continue;
          prev[e.to] = n;
          if (e.to == to) {
            final out = [to];
            var c = to;
            while (prev.containsKey(c)) {
              c = prev[c]!;
              out.add(c);
            }
            return out.reversed.toList();
          }
          next.add(e.to);
        }
      }
      frontier = next;
    }
    return null;
  }
}

/// Propaga lo que pasa en el mundo por el grafo causal hasta tu país.
///
/// 1. Cada suceso con señal se traduce en un «tipo» (evacuación, apagón,
///    tema de prensa de tu país, inflación…) y, según el papel de su país
///    para el tuyo, entra en uno o varios nodos del grafo.
/// 2. Fuerza de entrada = gravedad del suceso × peso de su tipo (más si en
///    ese país ya se cruzan varias señales).
/// 3. Se recorre el grafo multiplicando por la fuerza de cada arista
///    (se para por debajo de [minStrength] o a [maxDepth] pasos).
/// 4. Al llegar a un ámbito de tu vida (`out:*`) se multiplica por lo
///    expuesto que está tu país en él.
/// 5. Por ámbito, se junta lo de orígenes distintos con un O lógico
///    (1 − Π(1 − fuerza)): dos causas independientes suman, pero nunca
///    pasan de 1. «Muy probable» exige al menos dos orígenes distintos.
abstract final class Impact {
  static const maxDepth = 6;
  static const minStrength = 0.03;
  static const maxChains = 4;

  static double _levelWeight(WorldLevel l) => switch (l) {
    WorldLevel.low => 0.2,
    WorldLevel.elevated => 0.4,
    WorldLevel.high => 0.7,
    WorldLevel.critical => 1.0,
  };

  /// Tipo de señal de un suceso para el grafo (null = no entra).
  static ({String kind, double weight})? kindOf(WorldItem i) {
    // Actividad aérea militar: de una zona, no de un país.
    if (i.feed == 'ships') return (kind: i.id == 'ships:hormuz' ? 'ships:hormuz' : 'ships', weight: SignalKind.shipping.weight / 3);
    if (i.feed == 'power') return (kind: 'power', weight: 1.0);
    if (i.feed == 'who' || i.feed == 'resp') return (kind: 'outbreak', weight: 1.0);
    if (i.feed == 'fao') return (kind: 'foodprices', weight: 1.0);
    if (i.feed == 'tension') {
      return (kind: 'theme:strikes', weight: i.level == WorldLevel.critical ? 1.0 : (i.level == WorldLevel.high ? 0.85 : 0.6));
    }
    if (i.feed == 'adsb') return (kind: 'militaryAir:${i.id.split(':')[1]}', weight: SignalKind.militaryAir.weight / 3);
    final k = Foresight.kindOf(i);
    if (k != null) return (kind: k.name, weight: k.weight / 3);
    return switch (i.feed) {
      'kev' => (kind: 'cyber', weight: 0.6),
      'wiki' => (kind: 'fear', weight: 0.5),
      'home' => (kind: 'theme:${i.id.split(':').last}', weight: 0.8),
      'eurostat' when i.id.endsWith(':hicp') => (kind: 'inflation', weight: 1.0),
      'eurostat' when i.id.endsWith(':unemp') => (kind: 'unemployment', weight: 1.0),
      'eurostat' when i.id.endsWith(':asylum') => (kind: 'asylum', weight: 1.0),
      _ => null,
    };
  }

  static Likelihood _words(double score, int origins) {
    if (score >= 0.7 && origins >= 2) return Likelihood.veryLikely;
    if (score >= 0.45) return Likelihood.likely;
    if (score >= 0.25) return Likelihood.evenChance;
    if (score >= 0.1) return Likelihood.unlikely;
    return Likelihood.veryUnlikely;
  }

  static List<HomeImpact> evaluate(
    List<WorldItem> items,
    List<WorldHypothesisSet> sets,
    String home,
    DateTime now, {
    Knowledge? knowledge,
    String Function(String feed)? feedName,
    PersonalProfile? personal,
  }) {
    final k = knowledge ?? Knowledge.builtIn;
    if (k.profiles[home] == null) return const [];
    final crossed = {for (final s in sets) s.country};
    String name(String feed) => feedName?.call(feed) ?? feed;

    // Entradas: (nodo, etiqueta de origen) → fuerza y pruebas.
    final starts = <String, ({String node, String origin, double strength, List<WorldItem> items})>{};
    for (final i in items) {
      if (now.difference(i.at) > Foresight.window && !{'state', 'easa', 'eurostat'}.contains(i.feed)) continue;
      final kind = kindOf(i);
      if (kind == null) continue;
      for (final e in k.entries) {
        if (!e.kinds.contains(kind.kind) || !k.hasRole(e.role, i.country, home)) continue;
        final country = i.country == null ? '' : (Countries.byCode(i.country!)?.name ?? i.country!);
        final origin = e.label.replaceAll('{c}', country);
        var s = _levelWeight(i.level) * kind.weight;
        if (crossed.contains(i.country)) s = min(1.0, s * 1.25);
        // Lo crónico (avisos de hace más de 6 meses) pesa la mitad: no es nuevo.
        if (now.difference(i.at) > Foresight.chronicAge) s *= 0.5;
        final key = '${e.node}|$origin';
        final had = starts[key];
        starts[key] = (
          node: e.node,
          origin: origin,
          strength: max(s, had?.strength ?? 0.0),
          items: [...?had?.items, i],
        );
      }
    }

    return _propagate(
      [
        for (final st in starts.values)
          (
            node: st.node,
            origin: st.origin,
            strength: st.strength,
            sources: [
              for (final i in st.items) ...[
                SourceRef(name: name(i.feed), url: i.url, at: i.at, verification: i.verification),
                ...i.refs,
              ],
            ],
            evidence: [for (final i in st.items) i.id],
          ),
      ],
      home,
      k,
      personal,
    );
  }

  /// Qué pasaría en tu país si se enciende [node] con esta fuerza (0–1).
  /// Es un escenario con hipótesis a la vista, no una predicción.
  static List<HomeImpact> simulate(
    String node,
    double strength,
    String home, {
    Knowledge? knowledge,
    PersonalProfile? personal,
    String? label,
  }) {
    return simulateMany([(node: node, label: label)], strength, home, knowledge: knowledge, personal: personal);
  }

  /// Varias causas a la vez (un país con varios papeles: proveedor de energía
  /// y vecino de la UE, por ejemplo). Se suman como orígenes distintos.
  static List<HomeImpact> simulateMany(
    List<({String node, String? label})> nodes,
    double strength,
    String home, {
    Knowledge? knowledge,
    PersonalProfile? personal,
  }) {
    final k = knowledge ?? Knowledge.builtIn;
    final ok = [
      for (final n in nodes)
        if (k.nodes.containsKey(n.node)) n,
    ];
    if (k.profiles[home] == null || ok.isEmpty) return const [];
    return _propagate(
      [
        for (final n in ok)
          (
            node: n.node,
            origin: n.label ?? k.label(n.node),
            strength: strength.clamp(0, 1).toDouble(),
            sources: const <SourceRef>[],
            evidence: const <String>[],
          ),
      ],
      home,
      k,
      personal,
    );
  }

  static List<HomeImpact> _propagate(
    List<({String node, String origin, double strength, List<SourceRef> sources, List<String> evidence})> starts,
    String home,
    Knowledge k,
    PersonalProfile? personal,
  ) {
    final profile = k.profiles[home]!;
    double exposureOf(ImpactDomain d) => min(1.0, (profile.exposure[d]?.weight ?? 0.5) * (personal?.factor(d) ?? 1.0));
    final chains = <ImpactDomain, List<ImpactChain>>{};
    for (final st in starts) {
      final sources = st.sources;
      void walk(String node, double s, List<ImpactStep> steps, Set<String> seen) {
        if (node.startsWith('out:')) {
          final domain = ImpactDomain.values.byName(node.substring(4));
          final total = s * exposureOf(domain);
          if (total < minStrength) return;
          chains
              .putIfAbsent(domain, () => [])
              .add(
                ImpactChain(
                  origin: st.origin,
                  steps: steps,
                  strength: total,
                  sources: sources,
                  evidence: st.evidence,
                ),
              );
          return;
        }
        if (steps.length >= maxDepth) return;
        for (final e in k.edges[node] ?? const <CausalEdge>[]) {
          final ns = s * e.weight;
          if (ns < minStrength || seen.contains(e.to)) continue;
          walk(e.to, ns, [...steps, ImpactStep(label: k.label(e.to), why: e.why, lag: e.lag, learned: e.learned)], {...seen, e.to});
        }
      }

      walk(st.node, st.strength, [ImpactStep(label: k.label(st.node))], {st.node});
    }

    final out = <HomeImpact>[];
    for (final domain in ImpactDomain.values) {
      final list = chains[domain] ?? const <ImpactChain>[];
      // Por origen, la cadena más fuerte; luego O lógico entre orígenes.
      final best = <String, ImpactChain>{};
      for (final c in list) {
        final had = best[c.origin];
        if (had == null || c.strength > had.strength) best[c.origin] = c;
      }
      final top = best.values.toList()..sort((a, b) => b.strength.compareTo(a.strength));
      final score = 1 - top.fold<double>(1, (p, c) => p * (1 - c.strength));
      final exp = profile.exposure[domain];
      out.add(
        HomeImpact(
          domain: domain,
          score: score,
          likelihood: _words(score, top.length),
          chains: top.take(maxChains).toList(),
          exposure: exp?.why ?? '',
          exposureSources: exp?.refs ?? const [],
          personal: personal?.because(domain) ?? const [],
        ),
      );
    }
    out.sort((a, b) => b.score.compareTo(a.score));
    return out;
  }

  /// Nodo del grafo que representa una serie (para explicar correlaciones).
  static String? nodeOfSeries(SeriesMeta m, String home, Knowledge k) {
    final id = m.id;
    if (id.startsWith('home:')) {
      final theme = id.split(':').last;
      for (final e in k.entries) {
        if (e.kinds.contains('theme:$theme')) return e.node;
      }
    }
    if (id.startsWith('air:')) {
      final theater = id.split(':')[1];
      for (final e in k.entries) {
        if (e.kinds.contains('militaryAir:$theater')) return e.node;
      }
    }
    if (id.startsWith('wiki:')) return 'public_fear';
    if (id.startsWith('kev:')) return 'cyber_wave';
    if (id.startsWith('fx:')) return 'financial_stress';
    if (id.startsWith('gdelt:conflict')) return 'conflict_near_eu';
    if (id.startsWith('ioda:') || id.startsWith('evt:')) {
      for (final e in k.entries) {
        if (e.role != 'any' && e.role != 'home' && k.hasRole(e.role, m.country, home)) return e.node;
      }
    }
    return null;
  }

  /// Explica una correlación descubierta con un camino del grafo, si lo hay.
  static String? explain(DiscoveredLink l, SeriesBook book, String home, {Knowledge? knowledge}) {
    final k = knowledge ?? Knowledge.builtIn;
    final ma = book.meta[l.a], mb = book.meta[l.b];
    if (ma == null || mb == null) return null;
    final a = nodeOfSeries(ma, home, k), b = nodeOfSeries(mb, home, k);
    if (a == null || b == null) return null;
    if (a == b) return 'Miden lo mismo visto desde dos fuentes: ${k.label(a)}.';
    final p = k.path(a, b) ?? k.path(b, a);
    if (p == null) return null;
    return p.map(k.label).join(' → ');
  }
}
