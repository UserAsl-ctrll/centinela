import '../../core/blackboard.dart';
import '../../core/channels.dart';
import '../../core/events.dart';
import '../../core/imint.dart';
import '../../core/news.dart';
import '../../core/origins.dart';
import '../../core/rings.dart';
import '../../core/situation.dart';
import '../../core/situation_signals.dart';
import '../../core/situations.dart';
import '../../core/strategic_filter.dart';
import '../../core/translate.dart' show Script, Scripts, TranslationBook;
import '../../core/warning.dart';
import '../../core/watch.dart' show Bloc, EventType, WatchSourceKind, stableId;
import '../../core/watch_cases.dart';
import '../../core/watch_dims.dart';
import '../../core/watch_east.dart';
import '../../core/watch_sweep.dart';
import '../../core/watch_voices.dart';

/// Lo leído en una vuelta: las piezas y cuántos titulares pasaron el filtro.
class Collected {
  final pieces = <SignalPiece>[];

  /// Lo que decía cada fuente debajo del titular, en español si lo hay.
  final summaries = <String, String>{};
  int read = 0;
  int kept = 0;

  /// Partes que fallaron (para no confundir un fallo con calma).
  final failed = <String>[];
}

typedef _Line = ({
  String id,
  String title,
  String? titleEs,
  String summary,
  String outlet,
  String? url,
  String lang,
  Bloc bloc,
  DateTime at,
  bool statement,
  OriginHint? hint,
  Set<SituationDomain> layers,
});

typedef _Judged = (_Line, String?, StrategicVerdict);

/// Traduce lo que publican los demás módulos (por la pizarra) a piezas. Si una
/// parte falla, las demás siguen.
class Collector {
  Collector(this.board, this.now, this.home);
  final Blackboard board;
  final DateTime now;
  final String home;
  final out = Collected();

  static Collected run(Blackboard board, DateTime now, String home) => Collector(board, now, home)._all();

  Collected _all() {
    final parts = <String, void Function()>{
      'noticias': _news,
      'voces': _voices,
      'flanco este': _east,
      'dimensiones': _dims,
      'barrido': _sweep,
      'casos': _cases,
      'satélite': _imint,
      'mundo': _world,
      'señales de guerra': _warning,
      'canales': _channels,
      'señales': _signals,
    };
    for (final e in parts.entries) {
      try {
        e.value();
      } catch (_) {
        out.failed.add(e.key);
      }
    }
    return out;
  }

  DateTime _past(DateTime t) => t.isAfter(now) ? now : t;

  // ── Prensa ───────────────────────────────────────────────────────────

  void _news() {
    final b = board.latest<NewsBoard>();
    if (b == null) return;
    var seen = 0;
    for (final s in b.stories) {
      seen += s.refs.length;
      _story('noticia:${s.id}', [
        for (final r in s.refs.take(40))
          (
            id: r.id, title: r.title, titleEs: r.titleEs, summary: r.summary, outlet: r.outlet, url: r.url, //
            lang: r.lang, bloc: r.bloc, at: r.at, statement: r.statement, hint: _hint(r), layers: r.layers,
          ),
      ]);
    }
    // Los titulares que ni llegaron a la lista también se leyeron.
    out.read += b.headlines > seen ? b.headlines : seen;
  }

  /// Lo que sabe el catálogo de quien firma. Lo que no viene del catálogo
  /// sigue con lo que se adivina por el nombre.
  static OriginHint? _hint(NewsRef r) {
    if (r.layers.isEmpty && r.stake == null && r.owner == null) return null;
    final body = r.stake == null && (r.kind == WatchSourceKind.official || r.kind == WatchSourceKind.scientific);
    return OriginHint(stake: r.stake, owner: r.owner, body: body);
  }

  void _voices() {
    final b = board.latest<VoicesBoard>();
    if (b == null) return;
    for (final t in b.topics) {
      final lines = <_Line>[
        for (final s in t.slots)
          for (final i in s.items)
            (
              id: 'voz:${i.url ?? stableId(i.sourceId, i.title)}', title: i.title, titleEs: null, summary: i.summary, //
              outlet: i.sourceName, url: i.url, lang: i.lang, bloc: i.bloc, at: i.at,
              // Un gobierno es fiable para saber qué dice, no si es verdad.
              statement: i.kind == WatchSourceKind.official, hint: null, layers: const {},
            ),
      ];
      out.read += lines.length;
      _story('voz:${t.id}', lines);
    }
  }

  /// Las traducciones que ya hay: lo que llega sin la suya la coge de aquí.
  late final TranslationBook? _book = board.latest<TranslationBook>();

  /// Un suceso contado por uno o varios medios. Si al agrupar se coló un
  /// titular que habla de otros países, va por su cuenta: un canje de presos
  /// entre Rusia y Ucrania no es una noticia sobre Cuba.
  void _story(String fact, List<_Line> lines) {
    if (lines.isEmpty) return;
    final all = [
      for (final l in lines)
        if (l.titleEs ?? (l.lang == 'es' ? null : _book?.of(l.title)?.es) case final es) (l, es, StrategicFilter.judgeBoth(l.title, es)),
    ];
    for (final (i, part) in _apart(all).indexed) {
      final name = i == 0 ? fact : '$fact:${part.map((j) => j.$1.id).reduce((a, b) => a.compareTo(b) < 0 ? a : b)}';
      final who = _about([for (final (_, _, v) in part) v.states]);
      final odd = [for (final j in part) if (_foreign(j.$3.states, who)) j];
      if (odd.isEmpty) {
        _tell(name, part);
        continue;
      }
      _tell(name, [for (final j in part) if (!odd.contains(j)) j]);
      for (final j in odd) {
        _tell('$name:${j.$1.id}', [j]);
      }
    }
  }

  /// Un grupo de titulares, separado en noticias de verdad: se quedan juntos
  /// los que comparten alguna palabra que no sea un país ni una muletilla.
  /// «82 mujeres asesinadas en Italia» y «Bélgica entrega a Italia la defensa
  /// aérea del Báltico» solo comparten Italia. La más contada, la primera.
  static List<List<_Judged>> _apart(List<_Judged> all) {
    if (all.length < 2) return [all];
    final words = [
      for (final (l, es, _) in all) {for (final w in {...Origins.bag(l.title), if (es != null) ...Origins.bag(es)}) if (!_common(w)) w},
    ];
    // Sin traducir y en otro idioma no se puede comparar: se queda donde está.
    final blind = [for (final (l, es, _) in all) es == null && l.lang != 'es' && l.lang != 'en'];
    final group = List<int>.generate(all.length, (i) => i);
    int root(int i) {
      while (group[i] != i) {
        i = group[i];
      }
      return i;
    }

    for (var i = 0; i < all.length; i++) {
      for (var k = 0; k < i; k++) {
        if (words[i].isEmpty || words[k].isEmpty || words[i].any(words[k].contains)) group[root(i)] = root(k);
      }
    }
    final parts = <int, List<int>>{};
    for (var i = 0; i < all.length; i++) {
      if (!blind[i]) (parts[root(i)] ??= []).add(i);
    }
    if (parts.length < 2) return [all];
    final list = parts.values.toList()..sort((a, b) => b.length != a.length ? b.length - a.length : a.first - b.first);
    for (var i = 0; i < all.length; i++) {
      if (blind[i]) list.first.add(i);
    }
    return [
      for (final p in list) [for (final i in p..sort()) all[i]],
    ];
  }

  static final _seen = <String, bool>{};
  static final _filler = RegExp(
    r'^(?:presiden|gobiern|govern|minist|primer|prime$|pais|countr|person|people|informe?$|report|millon|million|mundo|mundial|world|internacional|international|estado|state|unido|unida|united|said|dijo|afirma|asegura|mil$|\d+$|ano$|muestra|video|foto|noticia|news|live$|vivo$)',
  );

  /// Un país, una ciudad conocida o una muletilla: que dos titulares la
  /// compartan no dice que vayan de lo mismo.
  static bool _common(String w) {
    if (_seen.length > 20000) _seen.clear();
    return _seen[w] ??= () {
      if (_filler.hasMatch(w)) return true;
      final p = StrategicFilter.places(w);
      return p.states.isNotEmpty || p.organizations.isNotEmpty;
    }();
  }

  /// De qué países va un grupo: los que nombra al menos la mitad de quienes
  /// nombran alguno (y al menos dos).
  static Set<String> _about(List<Set<String>> titles) {
    final n = <String, int>{};
    var named = 0;
    for (final t in titles) {
      if (t.isEmpty) continue;
      named++;
      for (final s in t) {
        n[s] = (n[s] ?? 0) + 1;
      }
    }
    return {for (final e in n.entries) if (e.value >= 2 && e.value * 2 >= named) e.key};
  }

  static bool _foreign(Set<String> states, Set<String> who) =>
      states.isNotEmpty && who.isNotEmpty && !states.any(who.contains);

  void _tell(String fact, List<_Judged> told) {
    final lines = [for (final (l, _, _) in told) l];
    final spanish = {for (final (l, es, _) in told) l.id: ?es};
    final judged = [for (final (l, _, v) in told) (l, v)];
    final passed = [for (final j in judged) if (j.$2.kept) j];
    // Entra si pasan al menos un tercio de los titulares: uno raro entre
    // diez que hablan de fútbol no convierte el fútbol en estrategia.
    final keep = passed.isNotEmpty && passed.length * 3 >= lines.length;
    final odd = !keep && judged.any((j) => j.$2.gate != StrategicGate.drop);
    if (keep) out.kept += lines.length;
    if (!keep && !odd) return;
    final from = keep ? passed : [for (final j in judged) if (j.$2.gate != StrategicGate.drop) j];

    Set<String> common(Set<String> Function(StrategicVerdict v) pick) {
      final n = <String, int>{};
      for (final (_, v) in from) {
        for (final x in pick(v)) {
          n[x] = (n[x] ?? 0) + 1;
        }
      }
      return {for (final e in n.entries) if (e.value * 3 >= from.length) e.key};
    }

    final states = common((v) => v.states);
    final orgs = common((v) => v.organizations);
    final chokes = common((v) => v.chokepoints);
    final ideas = common((v) => v.ideas);
    final (byWords, more) = StrategicFilter.domainOf(ideas, chokes);
    // Si las palabras no dicen de qué capa es, lo dicen los especialistas que
    // lo cuentan (una web de salud habla de salud).
    final expert = _expert(lines);
    final domain = expert != null && StrategicFilter.vague(ideas) ? expert : byWords;
    final also = {...more, ?expert, if (domain != byWords && ideas.isNotEmpty) byWords}..remove(domain);
    final origins = Origins.of([
      for (final l in lines)
        (id: l.id, title: l.title, summary: l.summary, outlet: l.outlet, url: l.url, lang: l.lang, bloc: l.bloc),
    ], hints: {for (final l in lines) l.id: ?l.hint});
    for (final (l, v) in judged) {
      if (l.summary.isNotEmpty) {
        final text = l.lang == 'es' ? l.summary : _book?.of(l.summary)?.es;
        if (text != null) out.summaries[l.id] = text;
      }
      final about = {...states, ...orgs};
      final interested = switch (l.hint?.stake) {
        final s? => Origins.interestedStake(s, about),
        null => l.hint == null && Origins.interested(l.outlet, l.url, about),
      };
      out.pieces.add(
        SignalPiece(
          fact: fact,
          evidence: SituationEvidence(
            id: l.id,
            kind: l.statement || v.words || interested ? EvidenceKind.words : EvidenceKind.press,
            origin: Origins.label(origins[l.id]!),
            outlet: l.outlet,
            title: l.title,
            at: _past(l.at),
            url: l.url,
            lang: l.lang,
            interested: interested,
          ),
          headline: spanish[l.id] ?? (l.lang == 'es' ? l.title : null),
          aside: !v.kept,
          domain: domain,
          also: also,
          states: states,
          organizations: orgs,
          chokepoints: chokes,
          ideas: ideas,
          weak: !keep,
          urgent: keep && _urgent(ideas),
        ),
      );
    }
  }

  /// La capa de los especialistas, si son al menos la mitad de quienes lo
  /// cuentan y coinciden.
  static SituationDomain? _expert(List<_Line> lines) {
    const general = {SituationDomain.political, SituationDomain.social};
    final n = <SituationDomain, int>{};
    for (final l in lines) {
      final d = l.layers.firstOrNull;
      if (d != null && !general.contains(d)) n[d] = (n[d] ?? 0) + 1;
    }
    for (final e in n.entries) {
      if (e.value * 2 >= lines.length) return e.key;
    }
    return null;
  }

  /// Lo que, si pasa en casa, está pasando ya.
  static bool _urgent(Set<String> ideas) =>
      ideas.contains('outage') ||
      ideas.contains('cbrn') ||
      (ideas.contains('cyber') && (ideas.contains('infra') || ideas.contains('paralyse'))) ||
      (ideas.contains('weapon') && ideas.contains('kinetic'));

  // ── Centro de inteligencia ───────────────────────────────────────────

  static const _eastIdeas = <EastDim, Set<String>>{
    EastDim.sabotage: {'sabotage'},
    EastDim.incursion: {'airspace', 'weapon'},
    EastDim.gnss: {'gnss'},
    EastDim.seabed: {'seabed'},
    EastDim.military: {'troops'},
    EastDim.cyber: {'cyber'},
  };

  void _east() {
    final b = board.latest<EastFlankBoard>();
    if (b == null) return;
    for (final i in b.incidents) {
      final ideas = _eastIdeas[i.dim];
      if (ideas == null || now.difference(i.at) > const Duration(days: 10)) continue;
      final es = _book?.of(i.title)?.es;
      if (i.sourceId.startsWith('voice') && !StrategicFilter.judgeBoth(i.title, es).kept) continue;
      final (domain, also) = StrategicFilter.domainOf(ideas);
      final states = {i.country, if (i.blamed != null) 'RU'};
      final interested = Origins.interested(i.source, i.url, {...states, 'NATO'}) || i.claimantBloc == Bloc.russia;
      out.pieces.add(
        SignalPiece(
          fact: 'este:${i.id}',
          evidence: SituationEvidence(
            id: i.id,
            kind: interested
                ? EvidenceKind.words
                : i.official
                ? EvidenceKind.official
                : EvidenceKind.press,
            origin: i.source,
            outlet: i.source,
            title: i.title,
            at: _past(i.at),
            url: i.url,
            lang: Scripts.of(i.title) == Script.cyrillic ? 'ru' : 'en',
            interested: interested,
          ),
          headline: es,
          domain: domain,
          also: also,
          states: states,
          chokepoints: const {'eastflank'},
          ideas: {...ideas, if (i.type == EventType.strike) 'kinetic'},
        ),
      );
    }
    final gps = b.of(EastDim.gnss);
    if (gps != null && gps.state.index >= EastState.elevated.index) {
      out.pieces.add(
        SignalPiece(
          fact: 'este:gps',
          evidence: SituationEvidence(
            id: 'este:gps:${_day(b.at)}',
            kind: EvidenceKind.measurement,
            origin: 'Posición de los aviones (ADS-B)',
            title: '${gps.value.round()} % de los aviones con el GPS degradado sobre el Báltico y el mar Negro: ${gps.state.label.toLowerCase()}',
            at: _past(b.at),
            url: 'https://adsb.lol',
          ),
          domain: SituationDomain.hybrid,
          chokepoints: const {'eastflank'},
          ideas: const {'gnss'},
        ),
      );
    }
  }

  static String _day(DateTime t) => t.toUtc().toIso8601String().substring(0, 10);

  void _dims() {
    final b = board.latest<DimensionsBoard>();
    if (b == null) return;
    for (final d in b.boards.values) {
      for (final i in d.indicators) {
        final alert = i.state == IndicatorState.alert;
        final (domain, ideas, states, weak) = switch (i.id) {
          'geomag' || 'geomag-forecast' when alert => (SituationDomain.space, {'spacewx'}, <String>{}, false),
          'price' when alert => (SituationDomain.energy, {'energysup'}, {'BE'}, false),
          'outages' when i.state != IndicatorState.normal => (SituationDomain.energy, {'outage'}, {'BE'}, true),
          _ when alert && i.id.startsWith('gas:') => (
            SituationDomain.energy,
            {'energysup'},
            {i.id.substring(4)},
            false,
          ),
          _ => (SituationDomain.energy, const <String>{}, <String>{}, true),
        };
        if (ideas.isEmpty) continue;
        final at = _past(i.at ?? b.at);
        out.pieces.add(
          SignalPiece(
            fact: 'dim:${i.id}',
            evidence: SituationEvidence(
              id: 'dim:${i.id}:${_day(at)}',
              kind: EvidenceKind.measurement,
              origin: i.source,
              title: '${i.label}: ${i.valueText}',
              at: at,
              url: i.url,
            ),
            headline: '${i.label}: ${i.valueText}',
            domain: domain,
            states: states,
            ideas: ideas,
            weak: weak,
          ),
        );
      }
    }
  }

  void _sweep() {
    final b = board.latest<GlobalSweep>();
    if (b == null) return;
    for (final a in b.anomalies.take(25)) {
      if (a.level < 2 || !a.kind.act || a.domains < 3) continue;
      final title = '${a.name}: ${a.kind.label.toLowerCase()} muy por encima de lo normal (${a.count} sucesos hoy, lo esperable ${a.expected.round()})';
      out.pieces.add(
        SignalPiece(
          fact: 'barrido:${a.country}:${a.kind.name}',
          evidence: SituationEvidence(
            id: '${a.key}:${_day(b.at)}',
            kind: EvidenceKind.press,
            origin: SituationEngine.gdelt,
            title: title,
            at: _past(b.at),
            url: a.refs.firstOrNull?.url,
          ),
          headline: title,
          domain: a.kind == SweepKind.riot || a.kind == SweepKind.coerce ? SituationDomain.social : SituationDomain.military,
          states: {a.country},
          ideas: {
            if (a.kind == SweepKind.posture) 'troops',
            if (a.kind == SweepKind.fight || a.kind == SweepKind.massViolence) 'battle',
          },
          weak: true,
        ),
      );
    }
    for (final o in b.offRadar.take(8)) {
      final v = StrategicFilter.judge(o.title);
      if (v.gate == StrategicGate.drop) continue;
      out.pieces.add(
        SignalPiece(
          fact: 'radar:${o.url ?? o.title}',
          evidence: SituationEvidence(
            id: stableId('radar', o.url ?? o.title),
            kind: EvidenceKind.press,
            origin: SituationEngine.gdelt,
            title: o.title,
            at: _past(b.at),
            url: o.url,
            lang: 'en',
          ),
          domain: v.domain,
          also: v.also,
          states: {o.country, ...v.states},
          ideas: v.ideas,
          weak: true,
        ),
      );
    }
  }

  void _cases() {
    final b = board.latest<CasesBoard>();
    if (b == null) return;
    for (final c in b.cases) {
      if (now.difference(c.data.at) > const Duration(days: 14)) continue;
      final v = StrategicFilter.judge(c.data.title);
      final claims = c.data.claims.take(12).toList();
      final own = [for (final k in claims) StrategicFilter.judgeBoth(k.text, _book?.of(k.text)?.es).states];
      final who = {...c.data.countries, ...v.states};
      for (final (i, k) in claims.indexed) {
        // Una afirmación que nombra otros países se coló en el caso.
        if (_foreign(own[i], who)) continue;
        final interested = Origins.interested(k.claimant, k.url, {...c.data.countries, ...v.states});
        out.pieces.add(
          SignalPiece(
            fact: 'caso:${c.data.id}',
            evidence: SituationEvidence(
              id: 'caso:${k.id}',
              // Lo que alguien afirma son palabras; con prueba judicial o
              // técnica detrás, pesa como un hecho contado.
              kind: k.evidence.weight >= 3 && !interested ? EvidenceKind.press : EvidenceKind.words,
              origin: k.origin ?? k.claimant,
              outlet: k.claimant,
              title: k.text,
              at: _past(k.at),
              url: k.url,
              lang: k.lang,
              interested: interested,
            ),
            headline: c.data.title,
            domain: v.ideas.isEmpty ? SituationDomain.hybrid : v.domain,
            also: v.also,
            states: {...c.data.countries, ...v.states},
            ideas: v.ideas.isEmpty ? const {'sabotage'} : v.ideas,
          ),
        );
      }
    }
  }

  static String? _sideOf(ImintSite s) => switch (s.zone) {
    ImintZone.belarus => 'BY',
    ImintZone.natoPoland => 'PL',
    ImintZone.natoBaltic => 'LT',
    ImintZone.natoNorth => 'FI',
    _ => s.side == ImintSide.ukraine ? 'UA' : 'RU',
  };

  void _imint() {
    final b = board.latest<ImintBoard>();
    if (b == null) return;
    final sites = {for (final s in b.sites) s.id: s};
    for (final c in b.changes) {
      final s = sites[c.siteId];
      final posture = const {ChangeKind.vehiclesUp, ChangeKind.aircraft, ChangeKind.ships, ChangeKind.construction}.contains(c.kind);
      if (s == null || !posture || c.level == ChangeLevel.info || c.confidence < 0.6) continue;
      if (now.difference(c.at) > const Duration(days: 10)) continue;
      out.pieces.add(
        SignalPiece(
          fact: 'satelite:${c.id}',
          evidence: SituationEvidence(
            id: 'satelite:${c.id}',
            kind: EvidenceKind.measurement,
            origin: 'Satélite europeo Sentinel',
            title: '${s.name}: ${c.summary}',
            at: _past(c.at),
          ),
          domain: SituationDomain.military,
          states: {?_sideOf(s)},
          chokepoints: s.zone == ImintZone.ukraineBorder ? const {'blacksea'} : const {'eastflank'},
          ideas: const {'troops'},
          lat: s.lat,
          lon: s.lon,
        ),
      );
    }
  }

  // ── Mundo ────────────────────────────────────────────────────────────

  void _world() {
    final w = board.latest<WorldSnapshot>();
    if (w == null) return;
    for (final i in w.items) {
      final p = _item(i);
      if (p != null) out.pieces.add(p);
    }
  }

  static const _feedNames = {
    'state': 'Departamento de Estado de EE. UU.', 'easa': 'Agencia europea de seguridad aérea (EASA)', //
    'fx': 'Mercado de divisas', 'ioda': 'Medición de internet (IODA)', 'adsb': 'Posición de los aviones (ADS-B)',
    'sky': 'Posición de los aviones (ADS-B)', 'ships': 'Tránsito de barcos (PortWatch)', 'gdacs': 'GDACS (ONU y UE)',
    'usgs': 'Servicio Geológico de EE. UU.', 'emsc': 'Centro Sismológico Euromediterráneo', 'eonet': 'NASA',
    'who': 'Organización Mundial de la Salud', 'resp': 'Vigilancia de la gripe', 'swpc': 'NOAA',
    'power': 'Mercado eléctrico',
  };

  SignalPiece? _item(WorldItem i) {
    if (i.relayed) return null;
    final high = i.level.index >= WorldLevel.high.index;
    final here = i.affectsYou || i.country == home;
    final europe = i.country != null && Rings.of(home).region.contains(i.country);
    var kind = EvidenceKind.measurement;
    var also = <SituationDomain>{};
    var chokes = <String>{};
    var weak = false, authority = false, urgent = false;
    final SituationDomain domain;
    final Set<String> ideas;
    switch (i.feed) {
      case 'state' when i.id.endsWith(':od'):
        kind = EvidenceKind.costly;
        domain = SituationDomain.political;
        also = {SituationDomain.military};
        ideas = {'diplo', 'emergency'};
      case 'easa' when high:
        kind = EvidenceKind.costly;
        domain = SituationDomain.military;
        ideas = {'airspace'};
      case 'sky' when high:
        domain = SituationDomain.military;
        ideas = {'airspace', 'paralyse'};
        urgent = here;
      case 'adsb' when high:
        domain = SituationDomain.military;
        ideas = {'troops'};
        weak = true;
      case 'fx' when high:
        domain = SituationDomain.economic;
        ideas = {'finance'};
      case 'ioda' when high || here:
        domain = SituationDomain.energy;
        ideas = {'outage'};
        urgent = here && high;
      case 'power' when high:
        domain = SituationDomain.energy;
        ideas = {'energysup'};
      case 'ships':
        domain = SituationDomain.economic;
        ideas = {'ship', 'paralyse'};
        chokes = switch (i.id.split(':').last) {
          'hormuz' => {'hormuz'},
          'suez' || 'bab' || 'cape' => {'redsea'},
          'bosporus' => {'blacksea'},
          'malacca' || 'taiwan' => {'scs'},
          'panama' => {'panama'},
          _ => {},
        };
        weak = !high;
      case 'swpc' when high:
        domain = SituationDomain.space;
        ideas = {'spacewx'};
      case 'who':
        kind = EvidenceKind.official;
        domain = SituationDomain.health;
        ideas = {'outbreak'};
        weak = !high && !here && !europe;
      case 'resp' when high:
        domain = SituationDomain.health;
        ideas = {'outbreak'};
      case 'cap' when here:
        // Protección civil o el servicio del tiempo de tu país. Rojo:
        // emergencia oficial. Naranja: preparar. Amarillo: solo se apunta.
        kind = EvidenceKind.official;
        domain = SituationDomain.natural;
        ideas = {'disaster'};
        authority = high;
        weak = !high;
        urgent = i.level == WorldLevel.critical && (i.affectsYou || i.distanceKm == null);
      case 'gdacs' || 'usgs' || 'emsc' || 'eonet' when high:
        domain = SituationDomain.natural;
        ideas = {i.hazard == WorldHazard.earthquake ? 'quake' : 'disaster'};
        weak = !(here || europe || i.isNear || i.level == WorldLevel.critical);
      default:
        return null;
    }
    // Un aviso viejo describe la situación de siempre, no algo nuevo.
    if (!authority && now.difference(i.at) > const Duration(days: 14)) return null;
    return SignalPiece(
      fact: 'mundo:${i.id}',
      evidence: SituationEvidence(
        id: 'mundo:${i.id}',
        kind: kind,
        origin: i.feed == 'cap' ? 'Aviso oficial de tu zona' : _feedNames[i.feed] ?? i.feed,
        title: i.title,
        at: i.feed == 'cap' ? now : _past(i.at),
        url: i.url,
      ),
      headline: i.place == null || i.title.contains(i.place!) ? i.title : '${i.title} (${i.place})',
      domain: domain,
      also: also,
      states: {if (i.country != null) i.country! else if (authority) home},
      chokepoints: chokes,
      ideas: ideas,
      lat: i.point?.lat,
      lon: i.point?.lon,
      weak: weak,
      authority: authority,
      urgent: urgent,
    );
  }

  /// Ids del Mundo que su fuente ya no da, aunque respondió bien.
  static bool Function(String id)? goneFrom(WorldSnapshot? w) {
    if (w == null || w.fromCache) return null;
    final ok = {for (final f in w.feeds) if (f.ok) f.id};
    const lasting = {'cap', 'ioda', 'sky', 'power'};
    final ids = {for (final i in w.items) 'mundo:${i.id}'};
    return (id) {
      final p = id.split(':');
      return p.length > 2 && p.first == 'mundo' && lasting.contains(p[1]) && ok.contains(p[1]) && !ids.contains(id);
    };
  }

  /// El tablero de señales de guerra. Nadie ha medido aún cuántas veces se
  /// equivoca: entra como contexto y nunca pasa de «Vigilar».
  void _warning() {
    final b = board.latest<WarningBoard>();
    if (b == null) return;
    for (final c in b.countries) {
      if (c.level.index < WarningLevel.convergence.index) continue;
      final dims = c.dims.map((d) => d.label.toLowerCase()).toList();
      final title = '${c.name}: coinciden ${dims.length} señales de las que suelen anteceder a un conflicto (${dims.take(4).join(', ')})';
      final acts = c.dims.any((d) => d == WarningDim.military || d == WarningDim.logistics);
      out.pieces.add(
        SignalPiece(
          fact: 'guerra:${c.code}',
          evidence: SituationEvidence(
            id: 'guerra:${c.code}:${_day(b.at)}',
            kind: EvidenceKind.words,
            origin: 'Tablero de señales de guerra (prensa mundial y modelos)',
            title: title,
            at: _past(b.at),
            url: c.indicators.map((i) => i.url).nonNulls.firstOrNull,
          ),
          headline: title,
          domain: acts ? SituationDomain.military : SituationDomain.political,
          also: {if (c.dims.contains(WarningDim.economic)) SituationDomain.economic},
          states: {c.code},
          capWatch: true,
        ),
      );
    }
  }

  void _channels() {
    final f = board.latest<ChannelFeed>();
    if (f == null) return;
    for (final h in f.hotspots.take(10)) {
      if (h.channels < 3 || h.ratio < 3) continue;
      final near = [
        for (final p in f.posts)
          if (p.point != null && (p.point!.lat - h.point.lat).abs() < 0.02 && (p.point!.lon - h.point.lon).abs() < 0.02) p,
      ];
      final area = near.isEmpty ? null : f.channel(near.first.channel)?.area;
      final named = StrategicFilter.places('${h.place} ${near.firstOrNull?.text ?? ''}').states;
      final title = '${h.channels} canales de Telegram hablan de ${h.place} mucho más que de costumbre';
      out.pieces.add(
        SignalPiece(
          fact: 'canal:${h.place}',
          evidence: SituationEvidence(
            id: 'canal:${h.place}:${_day(f.at)}',
            kind: EvidenceKind.social,
            origin: 'Canales de Telegram',
            title: title,
            at: _past(f.at),
            url: near.firstOrNull?.url,
          ),
          headline: title,
          domain: SituationDomain.military,
          states: named.isNotEmpty
              ? named
              : switch (area) {
                  ChannelArea.ukraine => const {'UA'},
                  ChannelArea.middleEast => const {'IL'},
                  _ => const {},
                },
          lat: h.point.lat,
          lon: h.point.lon,
          weak: true,
        ),
      );
    }
  }

  // ── Radiación, química, salud, viajes… ───────────────────────────────

  static const _domainIdea = {
    SituationDomain.cbrn: 'cbrn',
    SituationDomain.health: 'outbreak',
    SituationDomain.cyber: 'cyber',
    SituationDomain.energy: 'outage',
    SituationDomain.space: 'spacewx',
    SituationDomain.natural: 'disaster',
  };

  void _signals() {
    final last = <String, StrategicSignal>{};
    for (final s in board.recent<StrategicSignal>(since: const Duration(days: 14), now: now)) {
      last.putIfAbsent(s.id, () => s); // de la más nueva a la más vieja
    }
    for (final s in last.values) {
      final v = StrategicFilter.judge(s.evidence.title);
      final official = s.evidence.kind == EvidenceKind.official && !s.evidence.against;
      final atHome = s.places.contains(home);
      out.pieces.add(
        SignalPiece(
          fact: 'senal:${s.id}',
          evidence: s.evidence,
          headline: s.headline ?? s.evidence.title,
          domain: s.domain,
          also: {...v.also}..remove(s.domain),
          states: s.places,
          organizations: v.organizations,
          chokepoints: v.chokepoints,
          ideas: {...v.ideas, ?_domainIdea[s.domain]},
          lat: s.lat,
          lon: s.lon,
          resolved: s.resolved,
          authority: official && atHome,
          urgent: official && atHome,
        ),
      );
    }
  }
}

