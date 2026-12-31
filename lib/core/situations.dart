/// El motor de situaciones: junta pruebas de todas las capas en unas pocas
/// situaciones estratégicas y decide qué piden de ti.
///
/// Es determinista y puro (sin red, sin disco, sin IA). Se junta por este
/// orden: el mismo hecho; el mismo tablero ([Theatres]); el mismo asunto
/// mundial; los mismos dos Estados; y, si no, el mismo sitio y capa con
/// palabras en común. Varias capas a la vez en un sitio suben el interés, no
/// la certeza.
library;

import 'dart:math' as math;

import 'base_rates.dart';
import 'countries.dart';
import 'family_plan.dart';
import 'origins.dart';
import 'personal.dart';
import 'rings.dart';
import 'sanctions.dart';
import 'situation.dart';
import 'situation_playbook.dart';
import 'situation_signals.dart';
import 'situation_theatres.dart';
import 'strategic_filter.dart';
import 'watch.dart' show stableId;

class SituationContext {
  const SituationContext({
    required this.now,
    this.home = 'BE',
    this.profile = const PersonalProfile(),
    this.plan = const FamilyPlan(),
    this.coverage = const [],
    this.read = 0,
    this.kept = 0,
    this.source = 'situation',
  });
  final DateTime now;
  final String home;
  final PersonalProfile profile;
  final FamilyPlan plan;
  final List<LayerCoverage> coverage;
  final int read;
  final int kept;
  final String source;
}

class _Group {
  _Group({required this.id, required this.key, required this.firstAt});
  final String id;

  /// `t:` tablero, `m:` asunto, `p:` pareja de Estados, `x:` hecho suelto.
  final String key;
  final DateTime firstAt;
  final pieces = <String, SignalPiece>{};
  final words = <String>{};
  int version = 1;
  String digest = '';
  DateTime? closedAt;
  DateTime? changedAt;

  bool get loose => key.startsWith('x:');

  void add(SignalPiece p) {
    pieces[p.id] = p;
    if (loose) words.addAll(Origins.bag(p.headline ?? p.evidence.title));
  }
}

class SituationEngine {
  /// Como mucho tantas abiertas; el resto, a señales débiles.
  static const maxOpen = 12;
  static const maxWeak = 30;
  static const maxEvidence = 30;

  /// Lo cerrado se enseña dos días («se acabó») y luego se olvida.
  static const keepClosed = Duration(hours: 48);

  /// Hechos distintos en el mismo sitio con menos de esto se leen juntos si
  /// son de las capas de presión encubierta.
  static const convergeWithin = Duration(hours: 72);
  /// Países que salen en todo: que dos noticias nombren a uno de ellos no
  /// dice que vayan de lo mismo.
  static const _everywhere = {'US', 'RU', 'CN', 'GB', 'FR', 'DE', 'IN', 'IL', 'IR', 'TR', 'UA', 'SA'};

  /// Lo que cuenta como «ha pasado».
  static const eventsFor = Duration(hours: 30);
  static const maxEvents = 3;
  static const _pressure = {
    SituationDomain.cyber,
    SituationDomain.hybrid,
    SituationDomain.energy,
    SituationDomain.military,
  };

  final _groups = <_Group>[];
  final _byKey = <String, _Group>{};
  final _byFact = <String, _Group>{};
  final _byPiece = <String, _Group>{};
  final _byPlace = <String, Set<_Group>>{};

  int get length => _groups.where((g) => g.closedAt == null).length;

  /// Todo lo que se guarda de las abiertas (también lo que la prensa ya no trae).
  Iterable<SignalPiece> get pieces => [for (final g in _groups) if (g.closedAt == null) ...g.pieces.values];

  /// A qué situación abierta va cada pieza.
  Map<String, String> get homes => {
    for (final e in _byPiece.entries)
      if (e.value.closedAt == null) e.key: e.value.id,
  };

  // ── Juntar ───────────────────────────────────────────────────────────

  static Duration _window(SignalPiece p) {
    final ttl = Playbook.of(p.domain).ttl * 2;
    return ttl > const Duration(days: 14) ? const Duration(days: 14) : ttl;
  }

  static Iterable<String> _placeKeys(SignalPiece p) sync* {
    for (final s in p.states) {
      yield s;
    }
    if (p.states.isEmpty) {
      yield p.organizations.isEmpty ? '*${p.domain.name}' : p.organizations.first;
    }
  }

  void _index(_Group g, SignalPiece p) {
    g.add(p);
    _byPiece[p.id] = g;
    if (p.fact != null) _byFact[p.fact!] = g;
    for (final k in _placeKeys(p)) {
      (_byPlace[k] ??= {}).add(g);
    }
  }

  static String? keyOf(SignalPiece p) {
    // Un aviso de la autoridad o una medida química manda sobre su hecho.
    if (p.authority || p.domain == SituationDomain.cbrn) return null;
    final theatre = Theatres.of(p);
    if (theatre != null) return 't:${theatre.id}';
    final theme = Theatres.themeOf(p);
    if (theme != null) return 'm:$theme';
    if (Theatres.hard.contains(p.domain) && p.states.length == 2 && !p.states.every(_everywhere.contains)) {
      return 'p:${(p.states.toList()..sort()).join('-')}';
    }
    return null;
  }

  /// Presión encubierta: un sabotaje, un ciberataque, un corte o una
  /// incursión. Una visita a las tropas o una compra de cazas, no.
  static bool _presses(SignalPiece p) =>
      !p.weak && _pressure.contains(p.domain) && (p.domain != SituationDomain.military || p.ideas.any(_incursion.contains));
  static const _incursion = {'violation', 'airspace', 'gnss', 'sabotage', 'borderclose', 'mobilize'};

  /// Los países de los que va el grupo: los de al menos la mitad de sus piezas.
  /// Así no se encadenan noticias por el país de una sola.
  static Set<String> _core(_Group g) {
    final n = <String, int>{};
    for (final p in g.pieces.values) {
      for (final s in p.states) {
        n[s] = (n[s] ?? 0) + 1;
      }
    }
    return {for (final x in n.entries) if (x.value * 2 >= g.pieces.length) x.key};
  }

  _Group? _match(SignalPiece p) {
    final words = Origins.bag(p.headline ?? p.evidence.title);
    _Group? best;
    var top = 0.0;
    final seen = <_Group>{};
    for (final k in _placeKeys(p)) {
      for (final g in _byPlace[k] ?? const <_Group>{}) {
        if (g.closedAt != null || !g.loose || !seen.add(g)) continue;
        final some = g.pieces.values.first;
        final sameLayer = g.pieces.values.any((x) => x.domain == p.domain);
        var s = 0.0;
        if (sameLayer && g.words.isNotEmpty) {
          final common = words.where(g.words.contains).length;
          if (common >= 2) s = common / math.min(words.length, g.words.length);
        }
        final near = p.at.difference(some.at).abs() <= convergeWithin;
        if (s < 0.4 &&
            near &&
            p.states.isNotEmpty &&
            _presses(p) &&
            g.pieces.values.any((x) => _presses(x) && x.domain != p.domain) &&
            _core(g).any((s) => p.states.contains(s) && !_everywhere.contains(s))) {
          s = 0.41;
        }
        if (s >= 0.4 && s > top) {
          top = s;
          best = g;
        }
      }
    }
    return best;
  }

  void _put(SignalPiece p, DateTime now) {
    final known = _byPiece[p.id];
    if (known != null) {
      if (known.closedAt == null) known.pieces[p.id] = p;
      return;
    }
    if (now.difference(p.at) > _window(p)) return;
    _Group? open(_Group? g) => g?.closedAt == null ? g : null;
    final byFact = p.fact == null ? null : _byFact[p.fact!];
    if (byFact != null && byFact.closedAt != null) return; // ya se dio por acabado
    var g = byFact;
    if (g == null && p.resolved) return; // se acabó algo que nunca se vio
    final key = keyOf(p);
    g ??= key == null ? _match(p) : open(_byKey[key]);
    if (g == null) {
      final k = key ?? 'x:${stableId('h', p.fact ?? p.id)}';
      g = _Group(id: _newId(k, p.at), key: k, firstAt: p.at);
      _groups.add(g);
      _byKey[k] = g;
    }
    _index(g, p);
  }

  String _newId(String key, DateTime at) {
    final base = key.startsWith('x:') ? 'sit:${key.substring(2)}' : 'sit:${key.substring(2)}:${at.toUtc().toIso8601String().substring(0, 10)}';
    var id = base;
    for (var n = 2; _groups.any((g) => g.id == id); n++) {
      id = '$base:$n';
    }
    return id;
  }

  // ── El tablero ───────────────────────────────────────────────────────

  /// [restoring]: solo se enseña lo guardado, sin dar nada por cambiado.
  SituationBoard build(Iterable<SignalPiece> pieces, SituationContext c, {bool restoring = false}) {
    final now = c.now;
    final sorted = pieces.where((p) => !p.at.isAfter(now.add(const Duration(hours: 1)))).toList()
      ..sort((a, b) => a.at.compareTo(b.at));
    for (final p in sorted) {
      _put(p, now);
    }
    final open = <Situation>[], weak = <Situation>[], closed = <Situation>[];
    for (final g in [..._groups]) {
      if (g.closedAt == null) {
        g.pieces.removeWhere((id, p) {
          final old = now.difference(p.at) > _window(p) || (p.until != null && p.until!.isBefore(now) && now.difference(p.until!) > keepClosed);
          if (old) _byPiece.remove(id);
          return old;
        });
      }
      if (g.pieces.isEmpty || (g.closedAt != null && now.difference(g.closedAt!) > keepClosed)) {
        _forget(g);
        continue;
      }
      final (s, solid) = _assess(g, c, restoring: restoring);
      if (s.closed) {
        if (solid) closed.add(s);
      } else {
        (solid ? open : weak).add(s);
      }
    }
    open.sort((a, b) => compare(a, b));
    weak.sort((a, b) => compare(a, b));
    closed.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return SituationBoard(
      source: c.source,
      at: now,
      situations: open.take(maxOpen).toList(),
      weak: [...open.skip(maxOpen), ...weak].take(maxWeak).toList(),
      closed: closed.take(maxOpen).toList(),
      coverage: c.coverage,
      home: c.home,
      read: c.read,
      kept: c.kept,
    );
  }

  /// Da por acabadas las piezas que su fuente ya no publica (un aviso que
  /// caduca, un corte que se arregla). Solo si la fuente respondió: si no
  /// contesta, no se sabe, y no se toca nada.
  void retire(bool Function(String id) gone, DateTime now) {
    for (final g in _groups) {
      if (g.closedAt != null) continue;
      for (final id in [for (final p in g.pieces.values) if (p.until == null && gone(p.id)) p.id]) {
        g.pieces[id] = g.pieces[id]!.endedAt(now.subtract(const Duration(seconds: 1)));
      }
    }
  }

  void _forget(_Group g) {
    _groups.remove(g);
    if (_byKey[g.key] == g) _byKey.remove(g.key);
    _byPiece.removeWhere((_, x) => x == g);
    _byFact.removeWhere((_, x) => x == g);
    for (final s in _byPlace.values) {
      s.remove(g);
    }
  }

  /// Primero lo que pide algo. Después, lo que más pesa: cuántos orígenes
  /// distintos lo cuentan, cuántas capas se juntan, lo cerca que está y si va
  /// a más. Una nota local de un solo medio no pasa por delante de una guerra.
  static int compare(Situation a, Situation b) {
    if (a.tier != b.tier) return b.tier.index - a.tier.index;
    final d = weightOf(b).compareTo(weightOf(a));
    if (d != 0) return d;
    final t = b.updatedAt.compareTo(a.updatedAt);
    return t != 0 ? t : a.id.compareTo(b.id);
  }

  /// Lo que pesa una situación en la lista. Ordena; no es una probabilidad.
  static double weightOf(Situation s) =>
      math.min(s.origins.length, 8) + 1.5 * s.also.length + 2.0 * s.reach + s.trend + s.confidence.index;

  // ── Valorar ──────────────────────────────────────────────────────────

  /// Orígenes de verdad distintos. Lo que cuenta GDELT es la propia prensa.
  static Set<String> independent(Iterable<SignalPiece> pieces, {bool cheap = false}) {
    final ok = [
      for (final p in pieces)
        if (!p.evidence.against && !p.evidence.interested && (cheap || !p.evidence.kind.cheap)) p,
    ];
    final press = ok.any((p) => p.evidence.kind == EvidenceKind.press && p.evidence.origin != gdelt);
    return {for (final p in ok) if (!press || p.evidence.origin != gdelt) p.evidence.origin};
  }

  static const gdelt = 'GDELT (recuento de la prensa mundial)';

  (Situation, bool) _assess(_Group g, SituationContext c, {bool restoring = false}) {
    final now = c.now;
    // Lo resuelto deja de contar, pero se enseña.
    final ended = <String, DateTime>{
      for (final p in g.pieces.values)
        if (p.resolved && p.fact != null) p.fact!: p.at,
    };
    bool live(SignalPiece p) =>
        !p.resolved &&
        !(p.fact != null && ended[p.fact] != null && !p.at.isAfter(ended[p.fact]!)) &&
        !(p.until != null && p.until!.isBefore(now));
    final all = g.pieces.values.toList()..sort((a, b) => b.at.compareTo(a.at));
    final alive = [for (final p in all) if (live(p)) p];
    final used = alive.isEmpty ? all : alive;
    final support = [for (final p in used) if (!p.evidence.against) p];
    final base = support.isEmpty ? used : support;

    final domain = _mainDomain(base);
    final also = {for (final p in base) ...p.domains}..remove(domain);
    final states = {for (final p in base) ...p.states};
    final orgs = {for (final p in base) ...p.organizations};
    final chokes = {for (final p in base) ...p.chokepoints};
    final theatre = g.key.startsWith('t:') ? Theatres.byId(g.key.substring(2)) : null;
    final theme = g.key.startsWith('m:') ? Theatres.themes[g.key.substring(2)] : null;
    final book = Playbook.of(domain);

    final last = base.first.at;
    final over = alive.isEmpty || now.difference(last) > book.ttl;
    if (over) g.closedAt ??= now;
    if (!over) g.closedAt = null;

    final independentNow = independent(base);
    final hardKinds = {for (final p in base) if (!p.evidence.kind.cheap && !p.evidence.interested) p.evidence.kind};
    final reach = _reach(states, orgs, chokes, c.home, theatre, base);
    final strong =
        base.any((p) => p.authority) ||
        hardKinds.any((k) => k == EvidenceKind.official || k == EvidenceKind.measurement || k == EvidenceKind.costly) ||
        independentNow.length >= 2;
    // Lo que puede llegar a casa sale de lo que pasa en casa, no de todo el
    // tablero: un corte en Kiev no apaga Bruselas.
    final local = reach == 2 ? [for (final p in base) if (p.states.contains(c.home) || p.authority) p] : base;
    final here = reach == 2 ? _mainDomain(local) : domain;
    final effect = HomeEffects.of(
      domain: here,
      // Solo lo que de verdad pesa: una mención suelta a lo ciber en una
      // discusión sobre aviones no manda a nadie al cajero.
      domains: _carried(local, here),
      ideas: {for (final p in local) if (p.domain == here || p.authority || _carried(local, here).contains(p.domain)) ...p.ideas},
      chokepoints: chokes,
      reach: reach,
      home: c.home,
      strong: strong,
      profile: c.profile,
      plan: c.plan,
    );
    final tier = over
        ? ActionTier.watch
        : tierOf(base, local: local, reach: reach, home: c.home, now: now, actions: effect.actions);

    final trend = over ? -1 : _trend(base, now);
    final events = _events(base, theatre, now);
    final evidence = _evidence(all, first: {for (final e in events) ...e.evidence});
    final hypotheses = _hypotheses(book, base);
    final layers = 1 + also.length;
    final confidence = _confidence(base, independentNow, c.coverage, domain);

    final digest = [
      tier.name, domain.name, (also.map((d) => d.name).toList()..sort()).join(','), //
      (independentNow.toList()..sort()).join(','), hypotheses.where((h) => h.leading).firstOrNull?.id ?? '', over, reach,
    ].join('|');
    if (!restoring) {
      if (g.digest.isNotEmpty && g.digest != digest) {
        g.version++;
        g.changedAt = now;
      }
      g.digest = digest;
    }

    // «Lo último» es lo último que cuenta alguien sin parte en el asunto: la
    // propaganda se enseña en las pruebas, no como resumen.
    final newest =
        base.where((p) => !p.evidence.kind.cheap && !p.evidence.interested && !p.weak).firstOrNull ??
        base.where((p) => !p.evidence.interested).firstOrNull ??
        base.first;
    final stakes = theatre?.stakes ?? theme?.stakes;
    final couldMean = theatre?.couldMean ?? theme?.couldMean;
    final impact = [...effect.impact, if (couldMean != null) 'Si va a más: ${couldMean[0].toLowerCase()}${couldMean.substring(1)}'];
    final updated = g.changedAt != null && g.changedAt!.isAfter(last) ? g.changedAt! : last;
    Situation make({SituationOutlook? outlook, String? without}) => Situation(
      id: g.id,
      title: _title(g, theatre, theme?.title, base, domain, also, states),
      summary: [
        ?stakes,
        if (layers >= 2) 'Se juntan $layers capas: ${[domain, ...also].map((d) => d.label.toLowerCase()).join(', ')}.',
        if (stakes != null || base.length > 1)
          'Lo último: «${events.firstOrNull?.title ?? newest.headline ?? newest.evidence.title}».',
      ].join(' '),
      domain: domain,
      also: also,
      tier: tier,
      firstAt: g.firstAt,
      updatedAt: updated,
      evidence: evidence,
      places: states,
      actors: {...states, ...orgs},
      lat: base.map((p) => p.lat).nonNulls.firstOrNull,
      lon: base.map((p) => p.lon).nonNulls.firstOrNull,
      hypotheses: hypotheses,
      outlook: outlook,
      noOutlook: without,
      confidence: confidence,
      unseen: [
        ...book.unseen,
        for (final l in c.coverage)
          if (l.blind && (l.domain == domain || also.contains(l.domain)))
            'Ahora vamos a ciegas en ${l.domain.label.toLowerCase()}: puede faltar lo más nuevo.',
      ],
      raises: book.raises,
      lowers: book.lowers,
      impact: impact,
      actions: effect.actions,
      reach: reach,
      trend: trend,
      version: g.version,
      validUntil: base.map((p) => p.until).nonNulls.firstOrNull ?? last.add(book.ttl),
      closed: over,
      events: events,
    );

    final plain = make();
    // Un fallo en los pronósticos no puede dejar a nadie sin la situación.
    SituationOutlook? outlook;
    String? without;
    try {
      outlook = BaseRates.outlookFor(plain, now);
      without = outlook == null ? BaseRates.reasonWithout(plain) : null;
    } catch (_) {
      without = 'No se ha podido calcular la probabilidad.';
    }

    final firm = [for (final p in base) if (!p.weak) p];
    final voices = {for (final p in firm) if (!p.evidence.interested) p.evidence.origin};
    final outlets = {for (final p in firm) if (p.evidence.outlet.isNotEmpty) p.evidence.outlet};
    final hard = firm.any((p) => !p.evidence.kind.cheap);
    final board = theatre != null || theme != null;
    final solid =
        firm.any((p) => p.capWatch || p.authority) ||
        // Medido, costoso u oficial: basta uno.
        firm.any((p) => p.evidence.kind != EvidenceKind.press && !p.evidence.kind.cheap && !p.evidence.interested) ||
        // Un tablero estratégico se abre con dos medios; un hecho suelto,
        // con dos orígenes de verdad distintos, también si es en casa.
        (hard && (board ? outlets.length >= 2 : voices.length >= 2)) ||
        (firm.isNotEmpty && voices.length >= 2 && board);
    return (make(outlook: outlook, without: without), solid);
  }

  /// Hasta dónde llega el nivel. Público y puro para poder examinarlo.
  ///
  /// - Solo palabras o redes: «Vigilar».
  /// - «Preparar»: algo medido, costoso u oficial, o dos orígenes de prensa,
  ///   que toque a tu casa y tenga algo útil que hacer.
  /// - «Actuar»: además, confirmado por orígenes de tipo distinto (o por la
  ///   autoridad de tu zona) y está pasando ahora.
  /// - «Emergencia oficial»: solo la autoridad, para tu zona.
  static ActionTier tierOf(
    List<SignalPiece> support, {
    required List<SignalPiece> local,
    required int reach,
    required String home,
    required DateTime now,
    required List<String> actions,
  }) {
    final hard = [
      for (final p in support)
        if (!p.evidence.kind.cheap && !p.evidence.interested && !p.capWatch && !p.weak) p,
    ];
    if (hard.isEmpty) return ActionTier.watch;
    final here = [
      for (final p in local)
        if (!p.evidence.kind.cheap && !p.evidence.interested && !p.capWatch && !p.weak) p,
    ];
    final authority = [
      for (final p in here)
        if (p.authority && p.evidence.kind == EvidenceKind.official) p,
    ];
    if (authority.any((p) => p.urgent)) return ActionTier.official;
    final global = support.any((p) => p.ideas.contains('vuln') && _common.hasMatch(p.headline ?? p.evidence.title));
    if ((reach < 2 && !global) || actions.isEmpty) return ActionTier.watch;
    if (reach < 2) {
      // Un fallo en un programa que usa todo el mundo: actualizar, sin prisa.
      return independent(hard).length >= 2 || hard.any((p) => p.evidence.kind == EvidenceKind.official)
          ? ActionTier.prepare
          : ActionTier.watch;
    }
    if (here.isEmpty) return ActionTier.watch;
    final strong = here.any((p) => p.evidence.kind != EvidenceKind.press) || independent(here).length >= 2;
    if (!strong) return ActionTier.watch;
    // «Actuar» suena: hace falta que lo confirmen dos orígenes de tipo
    // distinto. Una nota oficial suelta que no es de la autoridad no basta.
    final recent = [for (final p in here) if (now.difference(p.at) <= const Duration(hours: 12)) p];
    final two = _twoKinds(recent);
    final urgent = recent.any((p) => p.urgent);
    if (urgent && two && Situation.corroborated([for (final p in recent) p.evidence])) return ActionTier.act;
    return ActionTier.prepare;
  }

  /// Lo que llevan los móviles y ordenadores de cualquiera. Un fallo en otra
  /// cosa se sigue, pero no pide nada en casa.
  static final _common = RegExp(
    r'windows|microsoft|office|outlook|\bedge\b|android|pixel|samsung|xiaomi|\bios\b|iphone|ipad|macos|\bapple\b|safari|chrome|'
    r'firefox|google|whatsapp|telegram|signal|instagram|facebook|\bzoom\b|adobe|acrobat|winrar|7-zip|\bvlc\b|router|wi-?fi|bluetooth|'
    r'fritz|tp-link|asus|netgear|d-link|qualcomm|mediatek|smart ?tv|navegador|browser|m[oó]viles',
    caseSensitive: false,
  );

  static bool _twoKinds(List<SignalPiece> list) {
    for (final a in list) {
      for (final b in list) {
        if (a.evidence.origin != b.evidence.origin && a.evidence.kind != b.evidence.kind) return true;
      }
    }
    return false;
  }

  static int _reach(
    Set<String> states,
    Set<String> orgs,
    Set<String> chokes,
    String home,
    Theatre? theatre,
    List<SignalPiece> base,
  ) {
    if (base.any((p) => p.authority)) return 2;
    if (states.contains(home)) {
      if (theatre == null || theatre.core.contains(home)) return 2;
      // En un tablero grande tu país sale nombrado a menudo: toca de cerca si
      // de verdad va de él.
      final mine = [for (final p in base) if (p.states.contains(home)) p];
      if (mine.length >= 3 && mine.length * 5 >= base.length) return 2;
    }
    final region = Rings.of(home).region;
    // En un tablero cuenta dónde se juega, no quién más se mete: que Rusia
    // opine de Corea no acerca Corea.
    if (theatre != null) return theatre.core.any(region.contains) ? 1 : theatre.reach;
    if (states.any(region.contains)) return 1;
    if (orgs.contains('EU') || orgs.contains('NATO')) return 1;
    return chokes.isEmpty ? 0 : 1;
  }

  /// Las capas que llevan al menos una cuarta parte de las pruebas, y nunca una
  /// sola.
  static Set<SituationDomain> _carried(List<SignalPiece> pieces, SituationDomain main) {
    final n = <SituationDomain, int>{};
    for (final p in pieces) {
      n[p.domain] = (n[p.domain] ?? 0) + 1;
    }
    return {
      main,
      for (final e in n.entries)
        if (e.value >= 2 && e.value * 4 >= pieces.length) e.key,
      for (final p in pieces)
        if (p.authority) ...p.domains,
    };
  }

  /// Los sucesos concretos: lo que cuentan más orígenes a la vez. De un solo
  /// medio, solo si no hay otra cosa.
  static List<SituationEvent> _events(List<SignalPiece> base, Theatre? theatre, DateTime now) {
    final facts = <String, List<SignalPiece>>{};
    for (final p in base) {
      if (p.weak || p.resolved || p.evidence.interested || p.evidence.kind.cheap) continue;
      if (p.evidence.origin == gdelt || now.difference(p.at) > eventsFor) continue;
      // En un tablero, tiene que ir de quien se la juega ahí.
      if (theatre != null && theatre.core.isNotEmpty && p.states.isNotEmpty && !p.states.any(theatre.core.contains)) continue;
      (facts[p.fact ?? p.id] ??= []).add(p);
    }
    final list = [
      for (final f in facts.values)
        (pieces: f..sort((a, b) => b.at.compareTo(a.at)), n: independent(f).length, outlets: {for (final p in f) p.evidence.outlet}.length),
    ]..sort((a, b) {
        for (final d in [b.n - a.n, b.outlets - a.outlets, b.pieces.first.ideas.length - a.pieces.first.ideas.length]) {
          if (d != 0) return d;
        }
        return b.pieces.first.at.compareTo(a.pieces.first.at);
      });
    return [
      for (final f in list.take(maxEvents))
        () {
          final clear = [for (final p in f.pieces) if (!p.aside) p];
          final from = clear.isEmpty ? f.pieces : clear;
          final said =
              from.where((p) => p.evidence.lang == 'es').firstOrNull ??
              from.where((p) => p.headline != null).firstOrNull ??
              from.where((p) => p.evidence.lang == 'en').firstOrNull ??
              from.first;
          final es = said.evidence.lang == 'es' || said.headline != null;
          return SituationEvent(
            title: said.evidence.lang == 'es' ? said.evidence.title : said.headline ?? said.evidence.title,
            lang: es ? 'es' : said.evidence.lang,
            at: f.pieces.first.at,
            evidence: [for (final p in f.pieces) p.id],
            origins: f.n,
          );
        }(),
    ];
  }

  static SituationDomain _mainDomain(List<SignalPiece> pieces) {
    final votes = <SituationDomain, Set<String>>{};
    for (final p in pieces) {
      if (p.authority) return p.domain;
      (votes[p.domain] ??= {}).add('${p.evidence.origin}|${p.fact ?? p.id}');
    }
    final list = votes.entries.toList()
      ..sort((a, b) => b.value.length != a.value.length ? b.value.length - a.value.length : a.key.index - b.key.index);
    return list.first.key;
  }

  static int _trend(List<SignalPiece> pieces, DateTime now) {
    double heat(int from, int to) {
      final slice = [
        for (final p in pieces)
          if (now.difference(p.at).inHours >= from && now.difference(p.at).inHours < to) p,
      ];
      final facts = {for (final p in slice) p.fact ?? p.id};
      final layers = {for (final p in slice) p.domain};
      return facts.length + 2.0 * math.max(0, layers.length - 1);
    }

    final today = heat(0, 24), before = heat(24, 48);
    if (today > before * 1.3 && today > before) return 1;
    if (today < before * 0.7) return -1;
    return 0;
  }

  static Confidence _confidence(
    List<SignalPiece> base,
    Set<String> origins,
    List<LayerCoverage> coverage,
    SituationDomain domain,
  ) {
    final blind = coverage.any((l) => l.domain == domain && l.blind);
    final ok = Situation.corroborated([for (final p in base) if (!p.weak) p.evidence]);
    if (ok && origins.length >= 3 && !blind) return Confidence.high;
    if (ok || origins.length >= 2) return blind ? Confidence.low : Confidence.medium;
    return Confidence.low;
  }

  static List<SituationHypothesis> _hypotheses(LayerPlaybook book, List<SignalPiece> base) {
    final counts = [
      for (final h in book.guesses)
        independent([for (final p in base) if (p.ideas.any(h.cues.contains)) p]).length,
    ];
    final top = counts.fold(0, math.max);
    // Empate o nada: ninguna va por delante, y se dice así.
    final clear = top > 0 && counts.where((n) => n == top).length == 1;
    return [
      for (final (i, h) in book.guesses.indexed)
        SituationHypothesis(id: h.id, label: h.label, support: counts[i], leading: clear && counts[i] == top),
      const SituationHypothesis(id: 'other', label: Playbook.other),
    ];
  }

  /// De la más nueva a la más vieja, con pocas por origen: diez copias no
  /// llenan la ficha.
  /// Las de los sucesos ([first]) entran siempre: sin ellas no se podría ver
  /// en qué se basa lo que se dice que ha pasado.
  static List<SituationEvidence> _evidence(List<SignalPiece> sorted, {Set<String> first = const {}}) {
    final perOrigin = <String, int>{};
    final out = <SituationEvidence>[];
    final order = [for (final p in sorted) if (first.contains(p.id)) p, for (final p in sorted) if (!first.contains(p.id)) p];
    for (final p in order) {
      final o = p.evidence.origin;
      final n = perOrigin[o] ?? 0;
      if (n >= 10) continue;
      perOrigin[o] = n + 1;
      out.add(p.evidence);
      if (out.length >= maxEvidence) break;
    }
    return out..sort((a, b) => b.at.compareTo(a.at));
  }

  static String _name(String code) => Countries.byCode(code)?.name ?? code;

  static String _title(
    _Group g,
    Theatre? theatre,
    String? theme,
    List<SignalPiece> base,
    SituationDomain domain,
    Set<SituationDomain> also,
    Set<String> states,
  ) {
    if (theatre != null) return theatre.title;
    if (theme != null) return theme;
    if (g.key.startsWith('p:')) {
      final about = [
        for (final e in StrategicFilter.ideaNames.entries)
          if (base.any((p) => p.ideas.contains(e.key))) e.value,
      ].firstOrNull;
      return '${g.key.substring(2).split('-').map(_name).join(' y ')}: ${about ?? 'diplomacia'}';
    }
    final facts = {for (final p in base) if (!p.weak) p.fact ?? p.id};
    if (facts.length >= 2 && also.isNotEmpty && states.length == 1) {
      return 'Varias señales a la vez en ${_name(states.first)}: ${[domain, ...also].take(3).map((d) => d.label.toLowerCase()).join(', ')}';
    }
    // El título en español si lo hay; si no, el de la prueba más firme.
    final spoken = base.where((p) => p.headline != null).lastOrNull;
    if (spoken != null) return spoken.headline!;
    return (base.where((p) => p.evidence.lang == 'es').lastOrNull ?? base.last).evidence.title;
  }

  // ── Guardar ──────────────────────────────────────────────────────────

  static const _maxStored = 60;
  static const _maxStoredPieces = 14;

  /// 2: los sucesos sueltos ya no se encadenan por país.
  static const _format = 2;

  Map<String, Object?> toJson() {
    final list = [..._groups]
      ..sort((a, b) => b.pieces.values.map((p) => p.at).reduce(_later).compareTo(a.pieces.values.map((p) => p.at).reduce(_later)));
    return {
      'v': _format,
      'g': [
        for (final g in list.take(_maxStored))
          {
            'id': g.id,
            'k': g.key,
            'at': g.firstAt.millisecondsSinceEpoch,
            'v': g.version,
            'd': g.digest,
            'c': ?g.closedAt?.millisecondsSinceEpoch,
            'ch': ?g.changedAt?.millisecondsSinceEpoch,
            'p': [
              for (final p in (g.pieces.values.toList()..sort((a, b) => b.at.compareTo(a.at))).take(_maxStoredPieces)) p.toJson(),
            ],
          },
      ],
    };
  }

  /// Lo que se puede repartir: sin las pruebas de medios que no toca difundir.
  Map<String, Object?> toShare() {
    final j = toJson();
    return {
      'v': j['v'],
      'g': [
        for (final g in (j['g']! as List).cast<Map<String, Object?>>())
          if ([for (final p in (g['p']! as List)) if (EuSanctions.mayShare((p as Map)['u'] as String?)) p] case final p when p.isNotEmpty)
            {...g, 'p': p},
      ],
    };
  }

  /// Lo de [mine] que no está ya en [theirs]: ni el mismo asunto ni las mismas
  /// pruebas.
  static Map<String, Object?> without(Map<String, Object?> mine, Map<Object?, Object?> theirs) {
    Iterable<Map<Object?, Object?>> groups(Object? g) => [if (g is List) for (final x in g) if (x is Map) x];
    Iterable<Object?> pieces(Map<Object?, Object?> g) => [if (g['p'] is List) for (final p in g['p'] as List) if (p is Map) p['i']];
    final keys = <Object?>{}, known = <Object?>{};
    for (final g in groups(theirs['g'])) {
      keys.add(g['k']);
      known.addAll(pieces(g));
    }
    return {
      'v': _format,
      'g': [
        for (final g in groups(mine['g']))
          if (!keys.contains(g['k']) && !pieces(g).any(known.contains)) g,
      ],
    };
  }

  static DateTime _later(DateTime a, DateTime b) => a.isAfter(b) ? a : b;

  void load(Object? j) {
    if (j is! Map) return;
    // Lo guardado antes juntaba sucesos que no tenían que ver: se queda solo
    // lo que está en su sitio.
    final old = j['v'] is! int || (j['v'] as int) < _format;
    DateTime? t(Object? v) => v is int ? DateTime.fromMillisecondsSinceEpoch(v, isUtc: true) : null;
    for (final x in (j['g'] is List ? j['g'] as List : const [])) {
      if (x is! Map || x['id'] is! String || x['k'] is! String) continue;
      final at = t(x['at']);
      if (at == null || _groups.any((g) => g.id == x['id'])) continue;
      final g = _Group(id: x['id'] as String, key: x['k'] as String, firstAt: at)
        ..version = (x['v'] as num?)?.toInt() ?? 1
        ..digest = '${x['d'] ?? ''}'
        ..closedAt = t(x['c'])
        ..changedAt = t(x['ch']);
      final pieces = [
        for (final p in (x['p'] is List ? x['p'] as List : const []))
          if (SignalPiece.fromJson(p) case final s? when !old || s.authority || keyOf(s) == g.key) s,
      ];
      if (pieces.isEmpty) continue;
      _groups.add(g);
      if (g.closedAt == null || !_byKey.containsKey(g.key)) _byKey[g.key] = g;
      for (final p in pieces) {
        _index(g, p);
      }
    }
  }
}
