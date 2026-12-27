/// El filtro geoestratégico: qué entra en Centinela y qué se queda fuera.
///
/// Entra lo que cruza fronteras, cambia lo que puede hacer un Estado o una
/// alianza, daña un sistema del que dependen muchos o mueve un indicador de
/// algo que ya se vigila. Lo demás (sucesos, juicios, deporte, tiempo normal,
/// política de casa) no. Lo dudoso y raro no se borra: va a señales débiles.
///
/// Son reglas fijas sobre palabras enteras ([strategicIdeas]), sin IA: el
/// mismo titular da siempre lo mismo, y se puede decir por qué.
library;

import 'situation.dart';
import 'strategic_lexicon.dart';

enum StrategicGate { keep, weak, drop }

enum StrategicRule {
  crossesBorders('Cruza fronteras'),
  changesPower('Cambia lo que puede hacer un Estado o una alianza'),
  harmsSystem('Daña un sistema del que dependen muchos'),
  movesIndicator('Mueve un indicador que ya se vigila'),
  odd('Raro, pero sin confirmar que importe'),
  noise('No es un asunto estratégico');

  const StrategicRule(this.label);
  final String label;
}

class StrategicVerdict {
  const StrategicVerdict({
    required this.gate,
    required this.rule,
    required this.reason,
    this.domain = SituationDomain.political,
    this.also = const {},
    this.states = const {},
    this.organizations = const {},
    this.chokepoints = const {},
    this.ideas = const {},
    this.words = false,
  });
  final StrategicGate gate;
  final StrategicRule rule;

  /// Por qué, en una frase.
  final String reason;
  final SituationDomain domain;
  final Set<SituationDomain> also;

  /// Códigos de país y de organización (OTAN, UE, ONU…) que nombra.
  final Set<String> states;
  final Set<String> organizations;

  /// Mares y pasos estratégicos.
  final Set<String> chokepoints;

  /// Ideas reconocidas (claves de [strategicIdeas]).
  final Set<String> ideas;

  /// Solo declaraciones: nadie ha hecho nada todavía.
  final bool words;

  bool get kept => gate == StrategicGate.keep;
}

typedef _Hit = ({String kind, String name});
typedef _Rest = ({_Hit hit, List<(String, bool)> next});

abstract final class StrategicFilter {
  static const _from = 'áàâäãåāéèêëēęěíìîïīóòôöõőøúùûüűūñńçćčśšşșżźžłţțğýąёґ';
  static const _to = 'aaaaaaaeeeeeeeiiiiiooooooouuuuuunncccsssszzzlttgyaег';
  static final _map = {
    for (var i = 0; i < _from.length; i++) _from.codeUnitAt(i): _to.codeUnitAt(i),
  };

  /// Minúsculas y sin tildes, también en cirílico.
  static String fold(String s) {
    final b = StringBuffer();
    for (final c in s.toLowerCase().codeUnits) {
      switch (c) {
        case 0xdf:
          b.write('ss');
        case 0xe6:
          b.write('ae');
        case 0x153:
          b.write('oe');
        default:
          b.writeCharCode(_map[c] ?? c);
      }
    }
    return b.toString();
  }

  static bool _letter(int c) =>
      (c >= 0x61 && c <= 0x7a) ||
      (c >= 0x30 && c <= 0x39) ||
      (c >= 0x430 && c <= 0x44f) ||
      c == 0x454 ||
      c == 0x456 ||
      c == 0x457;

  static List<String> tokens(String s) {
    final f = fold(s);
    final out = <String>[];
    var from = -1;
    for (var i = 0; i <= f.length; i++) {
      final ok = i < f.length && _letter(f.codeUnitAt(i));
      if (ok && from < 0) from = i;
      if (!ok && from >= 0) {
        out.add(f.substring(from, i));
        from = -1;
      }
    }
    return out;
  }

  static final _exact = <String, List<_Rest>>{};
  static final _prefix = <String, List<_Rest>>{};
  static var _ready = false;

  static void _load() {
    if (_ready) return;
    void read(String kind, String raw) {
      for (final line in raw.split('\n')) {
        final i = line.indexOf(':');
        if (i < 0) continue;
        final hit = (kind: kind, name: line.substring(0, i));
        for (final pat in line.substring(i + 1).split(',')) {
          final parts = [
            for (final p in pat.trim().split(' '))
              if (p.isNotEmpty) p.endsWith('*') ? (p.substring(0, p.length - 1), true) : (p, false),
          ];
          if (parts.isEmpty) continue;
          ((parts.first.$2 ? _prefix : _exact)[parts.first.$1] ??= []).add((hit: hit, next: parts.sublist(1)));
        }
      }
    }

    read('geo', strategicPlaces);
    read('choke', strategicChokepoints);
    read('idea', strategicIdeas);
    read('noise', strategicNoise);
    _ready = true;
  }

  /// Siglas que en minúscula son otra cosa («us», «un», «who»).
  static final _acronyms = {
    'US': RegExp(r'\bU\.?S\.?(?!\w)'),
    'EU': RegExp(r'\b(?:EU|UE)\b'),
    'UN': RegExp(r'\b(?:UN|ONU|VN|ONZ)\b'),
    'WHO': RegExp(r'\b(?:WHO|OMS)\b'),
  };

  static const organizationCodes = {'NATO', 'EU', 'UN', 'WHO', 'IAEA', 'G7'};
  static const euMembers = {
    'AT', 'BE', 'BG', 'HR', 'CY', 'CZ', 'DK', 'EE', 'FI', 'FR', 'DE', 'GR', 'HU', 'IE', //
    'IT', 'LV', 'LT', 'LU', 'MT', 'NL', 'PL', 'PT', 'RO', 'SK', 'SI', 'ES', 'SE',
  };

  static Map<String, Set<String>> _concepts(String title) {
    _load();
    final ts = tokens(title);
    final out = {'geo': <String>{}, 'choke': <String>{}, 'idea': <String>{}, 'noise': <String>{}};
    void tryAll(List<_Rest>? list, int i) {
      if (list == null) return;
      next:
      for (final r in list) {
        for (var j = 0; j < r.next.length; j++) {
          final k = i + 1 + j;
          if (k >= ts.length) continue next;
          final (w, open) = r.next[j];
          if (open ? !ts[k].startsWith(w) : ts[k] != w) continue next;
        }
        out[r.hit.kind]!.add(r.hit.name);
      }
    }

    for (var i = 0; i < ts.length; i++) {
      final x = ts[i];
      tryAll(_exact[x], i);
      for (var n = 2; n <= x.length; n++) {
        tryAll(_prefix[x.substring(0, n)], i);
      }
    }
    if (title != title.toUpperCase()) {
      for (final e in _acronyms.entries) {
        if (e.value.hasMatch(title)) out['geo']!.add(e.key);
      }
    }
    return out;
  }

  /// Solo los lugares de un texto (para situar un resumen o un canal).
  static ({Set<String> states, Set<String> organizations, Set<String> chokepoints}) places(String text) {
    final c = _concepts(text);
    return (
      states: c['geo']!.difference(organizationCodes),
      organizations: c['geo']!.intersection(organizationCodes),
      chokepoints: c['choke']!,
    );
  }

  /// Los últimos veredictos: el mismo titular se mira varias veces (al llegar,
  /// al ordenar y al armar situaciones) y siempre da lo mismo.
  static final _seen = <String, StrategicVerdict>{};
  static const _maxSeen = 8000;

  static StrategicVerdict judge(String title) {
    final known = _seen[title];
    if (known != null) return known;
    if (_seen.length >= _maxSeen) _seen.remove(_seen.keys.first);
    return _seen[title] = _judge(title);
  }

  /// Idiomas que entiende el léxico. En los demás hay que traducir antes.
  static const languages = {'es', 'en', 'fr', 'nl', 'de', 'uk', 'ru', 'pl'};

  /// Con la traducción a mano, vale el mejor de los dos: el léxico sabe más de
  /// unos idiomas que de otros, y de algunos no sabe nada.
  static StrategicVerdict judgeBoth(String title, String? spanish) {
    final v = judge(title);
    if (spanish == null || v.kept) return v;
    final e = judge(spanish);
    return e.gate.index < v.gate.index ? e : v;
  }

  static StrategicVerdict _judge(String title) {
    final c = _concepts(title);
    final states = c['geo']!.difference(organizationCodes);
    final orgs = c['geo']!.intersection(organizationCodes);
    final chokes = c['choke']!;
    final ideas = c['idea']!;
    final noise = c['noise']!;
    final (gate, rule) = _rules(states, orgs, chokes, ideas, noise);
    final (domain, also) = domainOf(ideas, chokes);
    return StrategicVerdict(
      gate: gate,
      rule: rule,
      reason: _reason(gate, rule, states, orgs, ideas, noise),
      domain: domain,
      also: also,
      states: states,
      organizations: orgs,
      chokepoints: chokes,
      ideas: ideas,
      words: ideas.contains('threat') && !ideas.any(_deeds.contains),
    );
  }

  /// Ideas que son hechos, no palabras.
  static const _deeds = {
    'kinetic', 'sanction', 'borderclose', 'dipbreak', 'outage', 'paralyse', 'seized', 'coup', 'mobilize', 'law', //
    'battle', 'sabotage', 'seabed', 'gnss', 'plague', 'cyber', 'vuln',
  };

  static (StrategicGate, StrategicRule) _rules(
    Set<String> states,
    Set<String> orgs,
    Set<String> chokes,
    Set<String> ideas,
    Set<String> noise,
  ) {
    bool has(Set<String> any) => ideas.any(any.contains);
    const keep = StrategicGate.keep;
    final placed = states.isNotEmpty || orgs.isNotEmpty || chokes.isNotEmpty;
    // La UE con uno de los suyos es trámite interno, no dos partes.
    final onlyEu = orgs.length == 1 && orgs.contains('EU');
    final many =
        states.length >= 2 ||
        orgs.length >= 2 ||
        (orgs.isNotEmpty && states.any((s) => !onlyEu || !euMembers.contains(s)));
    final war = states.any(strategicWarZones.contains);
    final court = noise.contains('soft_court');
    final crime = noise.contains('soft_crime');
    final scam = noise.contains('soft_scam');
    final soft = noise.any((n) => n.startsWith('soft'));

    if (noise.any((n) => n.startsWith('veto')) && !has({'mobilize', 'nucpost', 'coup'})) {
      return (StrategicGate.drop, StrategicRule.noise);
    }
    final military = has({'troops', 'arms', 'weapon', 'nucpost', 'mobilize', 'drills'});

    // 1. Indicadores que ya se vigilan.
    if (has({'seabed', 'gnss', 'shadowfleet'}) ||
        (has({'airspace'}) && (placed || military || has({'violation'}))) ||
        (has({'disinfo'}) && (states.isNotEmpty || orgs.isNotEmpty)) ||
        (has({'sabotage'}) && (placed || has({'infra', 'arms', 'energysup'})))) {
      return (keep, StrategicRule.movesIndicator);
    }
    // 2. Lo que cambia lo que puede hacer un Estado.
    if (has({'mobilize', 'coup', 'nucpost', 'cbrn'}) && !court) return (keep, StrategicRule.changesPower);
    if (has({'dipbreak', 'ultimatum'})) return (keep, StrategicRule.crossesBorders);
    if (has({'borderclose'})) return (keep, StrategicRule.changesPower);
    if (has({'spy'}) && states.isNotEmpty && !court) return (keep, StrategicRule.crossesBorders);
    if (has({'truce'}) && placed) return (keep, StrategicRule.crossesBorders);
    if (has({'sanction'}) && (placed || has({'law'}))) return (keep, StrategicRule.crossesBorders);
    if (has({'emergency'}) && placed) return (keep, StrategicRule.changesPower);
    if (has({'trade'}) && (states.isNotEmpty || orgs.isNotEmpty)) return (keep, StrategicRule.changesPower);
    if (has({'drills'}) && (placed || has({'troops'}))) return (keep, StrategicRule.changesPower);
    if (!crime && has({'weapon'}) && (placed || has({'kinetic', 'troops', 'arms', 'airspace', 'infra', 'ship'}))) {
      return (keep, StrategicRule.crossesBorders);
    }
    if (!crime && !court && has({'arms'}) && placed) return (keep, StrategicRule.changesPower);
    // La tropa por sí sola es la vida del cuartel: hace falta que pase algo.
    if (!crime &&
        !court &&
        has({'troops'}) &&
        placed &&
        (many || has({'kinetic', 'violation', 'interstate', 'meet', 'threat', 'state', 'law', 'massive', 'infra', 'diplo', 'migration'}))) {
      return (keep, StrategicRule.changesPower);
    }
    if (!crime && !court && war && has({'kinetic', 'violation', 'battle', 'migration'})) {
      return (keep, StrategicRule.crossesBorders);
    }
    if (!court && has({'terror'}) && placed) return (keep, StrategicRule.crossesBorders);
    if (has({'ship'}) && has({'kinetic', 'seized', 'weapon'})) return (keep, StrategicRule.crossesBorders);
    if (!crime &&
        !court &&
        has({'kinetic'}) &&
        (many || chokes.isNotEmpty || (states.isNotEmpty && has({'state', 'diplo', 'ship', 'threat'})))) {
      return (keep, StrategicRule.crossesBorders);
    }
    if (has({'diplo'}) && many) return (keep, StrategicRule.crossesBorders);
    if (has({'treaty'}) && many) return (keep, StrategicRule.changesPower);
    if (orgs.contains('NATO')) return (keep, StrategicRule.changesPower);

    // 3. Sistemas de los que dependen muchos.
    final system =
        has({'vuln', 'finance', 'spacewx'}) ||
        (has({'edgeware'}) && has({'cyber', 'kinetic'})) ||
        (has({'chips'}) && placed && has({'trade', 'law', 'sanction', 'threat', 'seized', 'paralyse'})) ||
        (!court &&
            has({'cyber'}) &&
            (many ||
                has({'infra', 'energysup', 'outage', 'paralyse'}) ||
                (!scam && has({'state', 'massive', 'trade'})))) ||
        (has({'outage'}) && (placed || has({'massive', 'infra'}))) ||
        (has({'energysup'}) &&
            (states.isNotEmpty || orgs.isNotEmpty || chokes.isNotEmpty) &&
            has({'kinetic', 'paralyse', 'massive', 'threat', 'interstate', 'weapon', 'trade', 'violation', 'emergency'})) ||
        (has({'laborstrike'}) && has({'infra', 'paralyse'})) ||
        (has({'infra'}) && has({'paralyse'}) && placed) ||
        (has({'plague'}) && (placed || has({'healthsys'}))) ||
        (has({'outbreak'}) && (many || orgs.contains('WHO') || has({'healthsys', 'massive'})));
    if (system) return (keep, StrategicRule.harmsSystem);

    if (has({'battle'}) && states.isNotEmpty && !court && !crime) return (keep, StrategicRule.crossesBorders);
    if (has({'migration'}) && many && !court) return (keep, StrategicRule.crossesBorders);
    if (states.length + orgs.length >= 3 && ideas.isNotEmpty && !soft) return (keep, StrategicRule.crossesBorders);
    if (chokes.isNotEmpty && has({'interstate', 'threat', 'paralyse'})) return (keep, StrategicRule.harmsSystem);
    if (many &&
        has({'interstate', 'meet', 'threat', 'state'}) &&
        !court &&
        !crime &&
        !noise.contains('soft_politics')) {
      return (keep, StrategicRule.crossesBorders);
    }

    if (soft) return (StrategicGate.drop, StrategicRule.noise);
    final odd =
        has({
          'quake', 'disaster', 'plague', 'battle', 'migration', 'outage', 'outbreak', 'cyber', 'weapon', 'terror', //
          'sabotage', 'spy', 'threat',
        }) ||
        (has({'kinetic'}) && placed) ||
        // Dos países, una guerra abierta o un paso estratégico, sin una palabra
        // que se reconozca: no se tira, queda como señal débil.
        (noise.isEmpty && (many || war || chokes.isNotEmpty));
    return odd ? (StrategicGate.weak, StrategicRule.odd) : (StrategicGate.drop, StrategicRule.noise);
  }

  static const _domains = <(SituationDomain, Set<String>)>[
    (SituationDomain.cbrn, {'cbrn'}),
    (SituationDomain.cyber, {'cyber', 'vuln', 'edgeware'}),
    (SituationDomain.hybrid, {'seabed', 'gnss', 'shadowfleet', 'sabotage', 'spy', 'disinfo'}),
    (SituationDomain.military, {'airspace', 'mobilize', 'nucpost', 'drills', 'weapon', 'troops', 'arms', 'battle', 'terror'}),
    (SituationDomain.space, {'spacewx'}),
    (SituationDomain.health, {'plague', 'outbreak'}),
    (SituationDomain.energy, {'outage', 'energysup'}),
    (SituationDomain.economic, {'trade', 'finance', 'chips'}),
    (SituationDomain.social, {'laborstrike'}),
    (SituationDomain.natural, {'quake', 'disaster'}),
    (SituationDomain.military, {'kinetic'}),
    (SituationDomain.economic, {'ship'}),
    (SituationDomain.political, {
      'dipbreak', 'ultimatum', 'borderclose', 'truce', 'sanction', 'emergency', 'diplo', 'treaty', 'coup', 'migration', //
    }),
  ];

  /// La capa principal y las otras a las que toca.
  static (SituationDomain, Set<SituationDomain>) domainOf(Set<String> ideas, [Set<String> chokepoints = const {}]) {
    final all = <SituationDomain>[
      for (final (d, i) in _domains)
        if (ideas.any(i.contains)) d,
    ];
    if (all.isEmpty) return (SituationDomain.political, const {});
    return (all.first, all.skip(1).toSet()..remove(all.first));
  }

  /// ¿Las palabras no dicen de qué capa es?
  static bool vague(Set<String> ideas) => !_domains.any((d) => ideas.any(d.$2.contains));

  /// Cómo se dice cada idea.
  static const ideaNames = <String, String>{
    'seabed': 'cables submarinos',
    'violation': 'violación de fronteras o derribos',
    'edgeware': 'programas que usa todo el mundo',
    'chips': 'chips',
    'meet': 'encuentros entre gobiernos',
    'gnss': 'interferencias de GPS',
    'airspace': 'espacio aéreo',
    'shadowfleet': 'flota fantasma',
    'sabotage': 'sabotaje',
    'spy': 'espionaje',
    'disinfo': 'desinformación o guerra híbrida',
    'mobilize': 'movilización',
    'nucpost': 'armas nucleares',
    'drills': 'maniobras militares',
    'weapon': 'misiles o drones',
    'troops': 'fuerzas armadas',
    'arms': 'armamento',
    'kinetic': 'ataques',
    'battle': 'combates',
    'terror': 'terrorismo',
    'truce': 'tregua o negociación de paz',
    'dipbreak': 'ruptura diplomática',
    'ultimatum': 'ultimátum',
    'sanction': 'sanciones',
    'diplo': 'diplomacia',
    'treaty': 'tratados o alianzas',
    'trade': 'aranceles o controles de exportación',
    'borderclose': 'cierre de fronteras',
    'coup': 'golpe de Estado',
    'emergency': 'estado de emergencia',
    'cyber': 'ciberataque',
    'vuln': 'fallo informático que se está explotando',
    'outage': 'corte de luz o de red',
    'energysup': 'suministro de energía',
    'infra': 'infraestructura esencial',
    'laborstrike': 'huelga que paraliza',
    'finance': 'crisis financiera',
    'plague': 'enfermedad peligrosa',
    'outbreak': 'brote',
    'spacewx': 'tormenta solar',
    'quake': 'terremoto',
    'disaster': 'catástrofe',
    'cbrn': 'riesgo químico, biológico o radiactivo',
    'ship': 'barcos mercantes',
    'migration': 'refugiados o deportaciones',
  };

  static const _noiseNames = <String, String>{
    'veto_sport': 'deporte',
    'veto_culture': 'cultura o famosos',
    'veto_crowd': 'una avalancha de gente',
    'veto_life': 'vida diaria',
    'veto_service': 'servicio o resumen',
    'veto_history': 'historia o aniversario',
    'soft_court': 'un juicio',
    'soft_crime': 'un suceso',
    'soft_weather': 'el tiempo de siempre',
    'soft_local': 'algo local',
    'soft_politics': 'política interna',
    'soft_scam': 'una filtración o estafa aislada',
  };

  static String _reason(
    StrategicGate gate,
    StrategicRule rule,
    Set<String> states,
    Set<String> orgs,
    Set<String> ideas,
    Set<String> noise,
  ) {
    final said = [for (final e in ideaNames.entries) if (ideas.contains(e.key)) e.value];
    final about = said.isEmpty ? '' : ' Habla de ${said.take(3).join(', ')}.';
    if (gate == StrategicGate.drop) {
      final n = [for (final e in _noiseNames.entries) if (noise.contains(e.key)) e.value].firstOrNull;
      return n == null ? 'Fuera: nada que toque a otro Estado ni a un sistema común.' : 'Fuera: es $n.';
    }
    return '${rule.label}.$about';
  }
}
