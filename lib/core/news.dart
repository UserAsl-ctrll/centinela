/// Noticias en vivo: titulares de muchos medios agrupados en sucesos.
///
/// Reglas puras (sin red ni disco): qué titulares cuentan lo mismo, cuánto
/// importa cada suceso, qué hay de nuevo y por qué te puede tocar.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'ai.dart';
import 'events.dart';
import 'situation.dart' show SituationDomain;
import 'watch.dart';

enum NewsTopic {
  war('Guerra y seguridad'),
  cyber('Ciberataques'),
  disaster('Catástrofes'),
  health('Salud'),
  economy('Economía'),
  politics('Política'),
  tech('Tecnología'),
  other('Mundo');

  const NewsTopic(this.label);
  final String label;
}

/// Lo cerca que te queda.
enum NewsReach {
  world('Mundo'),
  europe('Europa'),
  home('Tu país');

  const NewsReach(this.label);
  final String label;
}

/// Cómo lo cuenta un medio.
class NewsRef {
  const NewsRef({
    required this.id,
    required this.outlet,
    required this.title,
    required this.at,
    this.summary = '',
    this.url,
    this.lang = 'en',
    this.bloc = Bloc.intl,
    this.titleEs,
    this.kind = WatchSourceKind.media,
    this.stake,
    this.owner,
    this.layers = const {},
  });

  /// Medio, agencia, organismo, empresa…
  final WatchSourceKind kind;

  /// En nombre de quién habla: un Estado, la OTAN, la propia empresa
  /// («company»). Null: de nadie, que se sepa.
  final String? stake;

  /// Dueño que comparte con otros medios.
  final String? owner;

  /// Las capas que mira su autor (la primera, la suya por defecto).
  final Set<SituationDomain> layers;

  /// Un comunicado: dice algo sobre lo suyo. Son palabras, no una prueba.
  bool get statement => kind == WatchSourceKind.company || stake == 'company' || (kind == WatchSourceKind.official && stake != null);
  final String id;
  final String outlet;
  final String title;
  final String summary;
  final String? url;
  final DateTime at;
  final String lang;
  final Bloc bloc;
  final String? titleEs;
}

/// Un suceso: lo mismo contado por uno o varios medios.
class NewsStory {
  const NewsStory({
    required this.id,
    required this.title,
    required this.topic,
    required this.reach,
    required this.refs,
    required this.score,
    this.severe = false,
    this.lang = 'es',
  });

  /// El id del primer titular: estable mientras el suceso siga vivo.
  final String id;

  /// El mejor titular (en español si algún medio lo da así).
  final String title;
  final String lang;
  final NewsTopic topic;
  final NewsReach reach;

  /// Del más nuevo al más viejo.
  final List<NewsRef> refs;
  final double score;
  final bool severe;

  DateTime get firstAt => refs.last.at;
  DateTime get lastAt => refs.first.at;
  Set<String> get outlets => {for (final r in refs) r.outlet};
  Set<Bloc> get blocs => {for (final r in refs) r.bloc};

  /// Medios que lo han contado en las últimas 3 h: si son varios, va a más.
  bool growing(DateTime now) {
    final recent = {for (final r in refs) if (now.difference(r.at).inMinutes <= 180) r.outlet};
    return recent.length >= 3;
  }

  bool isNew(DateTime now) => now.difference(firstAt).inHours < 3;
}

/// Los sucesos de ahora, del más importante al menos.
class NewsBoard extends AppEvent {
  const NewsBoard({
    required super.source,
    required super.at,
    required this.stories,
    required this.home,
    this.outletsOk = 0,
    this.outletsTotal = 0,
    this.headlines = 0,
  });
  final List<NewsStory> stories;

  /// Nombre del país de casa.
  final String home;
  final int outletsOk;
  final int outletsTotal;

  /// Titulares leídos en la ventana.
  final int headlines;

  NewsStory? story(String id) => stories.where((s) => s.id == id || s.refs.any((r) => r.id == id)).firstOrNull;

  @override
  bool get keepHistory => false;
}

/// Pide a la IA local que investigue un suceso (o que conteste [question]).
class StoryInvestigate extends AppEvent {
  const StoryInvestigate({required super.source, required super.at, required this.storyId, this.question, this.evidence});
  final String storyId;
  final String? question;

  /// Las notas con las que trabajar cuando no es un suceso de la prensa sino
  /// una situación (entonces [storyId] es el id de la situación).
  final List<AiEvidence>? evidence;
}

/// Lo que ha sacado la IA de un suceso, solo a partir de sus titulares.
class StoryDossier extends AppEvent {
  const StoryDossier({
    required super.source,
    required super.at,
    required this.storyId,
    this.question,
    this.text = '',
    this.evidence = const [],
    this.unverified = const [],
    this.model = '',
    this.working = false,
    this.failed,
  });
  final String storyId;
  final String? question;
  final String text;
  final List<AiEvidence> evidence;

  /// Cifras de la respuesta que no están en ninguna fuente.
  final List<String> unverified;
  final String model;
  final bool working;
  final String? failed;
}

abstract final class NewsDesk {
  static const window = Duration(hours: 48);

  // ── Palabras ─────────────────────────────────────────────────────────

  static const _from = 'áàâäãéèêëíìîïóòôöõúùûüñç';
  static const _to = 'aaaaaeeeeiiiiooooouuuunc';
  static final _plain = {for (var i = 0; i < _from.length; i++) _from.codeUnitAt(i): _to.codeUnitAt(i)};
  static String fold(String s) {
    final b = StringBuffer();
    for (final c in s.toLowerCase().codeUnits) {
      b.writeCharCode(c < 0x80 ? c : _plain[c] ?? c);
    }
    return b.toString();
  }

  static final _stop = {
    for (final w in ('the and for with from that this have has after over into their says said what about more than were will '
            'your they been not but its are was who why how out new his her him she you all can could would may amid '
            'against during before under while where when which being also first two three one day days week year years '
            'los las del una uno unos unas por para con sin que como mas pero sus este esta estos estas ese esa son '
            'fue han hay ser sobre entre tras desde hasta donde cuando quien cual muy sera segun ante contra dos tres '
            'dia dias ano anos semana hoy ayer nuevo nueva nuevos nuevas dice dicen asi todo todos '
            'les des une est dans sur pour par avec qui que pas plus son ses aux cette ces ont ete apres mais '
            'live video news update updates latest watch explained analysis directo ultima hora noticias foto fotos')
        .split(' '))
      w,
  };

  /// Lo mismo en español, inglés y francés → una sola palabra.
  static final _same = () {
    const groups = [
      'russia rusia russie russian ruso rusa rusos rusas russes russe russians',
      'ukraine ucrania ukrainian ucraniano ucraniana ucranianos ukrainien',
      'israel israeli israelies israelien', 'gaza gazati', 'iran irani iranian iranien iranies',
      'germany alemania german aleman alemana allemagne allemand', 'france francia french frances francesa francais',
      'spain espana spanish espanol espanola espagne', 'belgium belgica belgian belga belgas belgique belge belges',
      'brussels bruselas bruxelles', 'china chinese chino china chinos chine chinois', 'taiwan taiwanes taiwanese',
      'poland polonia polish polaco polaca pologne', 'turkey turquia turkish turco turquie', 'syria siria syrian sirio syrie',
      'lebanon libano lebanese libanes liban', 'japan japon japanese japones', 'korea corea korean coreano coree',
      'united unidos unis eeuu usa', 'kingdom reino royaume', 'europe europa european europeo europea europeen europeos',
      'nato otan', 'trump trumps', 'zelensky zelenski zelenskyy', 'putin poutine', 'netanyahu netanyahou',
      'attack ataque ataques attacks attaque attaques ataca atacan strike strikes bombardeo bombardeos frappe frappes',
      'cyberattack ciberataque ciberataques cyberattacks cyberattaque', 'hackers hacker piratas pirates hackeo hackeos hacked hack',
      'explosion explosions explosiones blast', 'fire incendio incendios fires incendie', 'war guerra guerre',
      'earthquake terremoto sismo seisme quake', 'flood inundaciones inundacion floods flooding inondations',
      'storm tormenta tempestad tempete temporal', 'killed muertos muertes mueren morts dead deaths dies muere mort muerto',
      'injured heridos wounded blesses', 'election elecciones elections electoral eleccion', 'president presidente presidenta',
      'minister ministro ministra ministre', 'government gobierno gouvernement', 'court tribunal corte juez judge cour',
      'police policia policial', 'airport aeropuerto aeroport', 'drone drones dron', 'missile misil misiles missiles',
      'ceasefire tregua alto cessez', 'peace paz paix', 'hostages rehenes otages hostage', 'plane avion aircraft flight vuelo',
      'ship buque barco vessel navire tanker petrolero', 'hospital hospitales hospitals hopital', 'sanctions sanciones',
      'tariffs aranceles tariff arancel', 'strikers huelga greve walkout', 'protest protesta protests protestas manifestation',
      'virus brote outbreak epidemia epidemic', 'prices precios inflation inflacion', 'oil petroleo petrole crude crudo',
      'gas gaz', 'nuclear nucleaire', 'power electricidad electrico apagon blackout outage', 'pope papa pape',
      'market mercado mercados markets', 'parliament parlamento parlement', 'army ejercito armee military militar',
    ];
    return {for (final g in groups) for (final w in g.split(' ')) w: g.split(' ').first};
  }();

  /// Países y palabras tan comunes que por sí solas no unen dos titulares.
  static const _weak = {
    'russia', 'ukraine', 'israel', 'gaza', 'iran', 'germany', 'france', 'spain', 'belgium', 'china', 'united', 'kingdom',
    'europe', 'president', 'minister', 'government', 'attack', 'killed', 'injured', 'war', 'police', 'trump', 'putin',
    'zelensky', 'netanyahu', 'macron', 'starmer', 'merz', 'states', 'estados', 'etats', 'world', 'mundo', 'monde', 'army', 'court', 'fire', 'election', 'peace',
  };

  static Set<String> words(String title) {
    final out = <String>{};
    for (final raw in fold(title).split(RegExp(r'[^a-z0-9]+'))) {
      if (raw.length < 3 || _stop.contains(raw)) continue;
      var w = _same[raw];
      if (w == null) {
        var x = raw;
        if (x.length > 5 && x.endsWith('es')) {
          x = x.substring(0, x.length - 2);
        } else if (x.length > 4 && x.endsWith('s')) {
          x = x.substring(0, x.length - 1);
        }
        w = _same[x] ?? x;
      }
      out.add(w);
    }
    return out;
  }

  /// Nombres propios: palabras con mayúscula en mitad de un titular (sin
  /// contar los que ponen mayúscula a todo). Unen más que las demás.
  static Set<String> _names(List<NewsRef> refs) {
    final out = <String>{};
    for (final r in refs) {
      final ws = r.title.split(RegExp(r'\s+')).where((w) => w.length > 3).toList();
      if (ws.length < 4) continue;
      bool cap(String w) => w[0] != w[0].toLowerCase();
      if (ws.where(cap).length > ws.length * 0.6) continue;
      for (final w in ws.skip(1).where(cap)) {
        out.addAll(words(w));
      }
    }
    return out;
  }

  // ── Agrupar ──────────────────────────────────────────────────────────

  /// Junta los titulares que cuentan lo mismo. Las palabras raras (nombres,
  /// lugares) pesan más que las comunes.
  static List<List<NewsRef>> cluster(List<NewsRef> refs) {
    final list = [...refs]..sort((a, b) => a.at.compareTo(b.at));
    final bag = {
      for (final r in list) r.id: {...words(r.title), if (r.titleEs != null) ...words(r.titleEs!)},
    };
    final df = <String, int>{};
    for (final b in bag.values) {
      for (final w in b) {
        df[w] = (df[w] ?? 0) + 1;
      }
    }
    final n = math.max(list.length, 20);
    final names = _names(list);
    double idf(String w) =>
        math.log(1 + n / (1 + (df[w] ?? 0))) *
        (_weak.contains(w)
            ? 0.45
            : names.contains(w)
            ? 1.8
            : 1);
    // Con miles de titulares, comparar todos con todos no cabe en un móvil:
    // un índice por palabra lleva solo a los que comparten algo.
    // Una palabra que sale en casi todos no distingue nada, y es la que más
    // cuesta comparar.
    bool everywhere(String w) => df[w]! > 300 && df[w]! > n * 0.06;
    final weight = {for (final w in df.keys) if (!everywhere(w)) w: idf(w)};
    final total = Float64List(list.length);
    final posts = <String, List<int>>{};
    final groupOf = Int32List(list.length);
    final common = Float64List(list.length);
    final shared = Uint8List(list.length);
    final strong = Uint8List(list.length);
    final named = Uint8List(list.length);
    final groups = <List<NewsRef>>[];
    for (final (i, r) in list.indexed) {
      final words = bag[r.id]!;
      final hits = <int>[];
      for (final w in words) {
        final p = posts[w];
        final x = weight[w];
        if (x == null) continue;
        total[i] += x;
        if (p == null) continue;
        final solid = !_weak.contains(w);
        final name = solid && names.contains(w);
        for (final j in p) {
          if (shared[j] == 0) hits.add(j);
          shared[j]++;
          common[j] += x;
          if (solid) strong[j]++;
          if (name) named[j]++;
        }
      }
      // Por grupo: el parecido mayor y la suma, para la media.
      final near = <int, ({double hi, double sum})>{};
      for (final j in hits) {
        final enough = shared[j] >= 2 && strong[j] > 0 && !(shared[j] == 2 && strong[j] < 2 && named[j] == 0);
        final m = math.min(total[i], total[j]);
        if (enough && m > 0) {
          final s = common[j] / m;
          final g = groupOf[j];
          final o = near[g];
          near[g] = o == null ? (hi: s, sum: s) : (hi: math.max(o.hi, s), sum: o.sum + s);
        }
        shared[j] = 0;
        strong[j] = 0;
        named[j] = 0;
        common[j] = 0;
      }
      var best = -1;
      var top = 0.0;
      for (final e in near.entries) {
        final g = groups[e.key];
        if (r.at.difference(g.last.at) > const Duration(hours: 30)) continue;
        // Que se parezca a uno no basta en un grupo grande: evita cadenas.
        final s = e.value.hi * 0.7 + e.value.sum / g.length * 0.3;
        if (s > top || (s == top && e.key < best)) {
          top = s;
          best = e.key;
        }
      }
      if (best >= 0 && top >= 0.4) {
        groups[best].add(r);
        groupOf[i] = best;
      } else {
        groupOf[i] = groups.length;
        groups.add([r]);
      }
      for (final w in words) {
        if (weight.containsKey(w)) (posts[w] ??= []).add(i);
      }
    }
    return groups;
  }

  // ── Entender ─────────────────────────────────────────────────────────

  static final _topics = <NewsTopic, RegExp>{
    NewsTopic.cyber: RegExp(r'cyber|ciber|hack|ransomware|ddos|malware|data breach|filtraci|phishing|botnet|zero-day'),
    NewsTopic.war: RegExp(
      r'\bwar\b|guerra|guerre|missil|misil|drone|\bdron|airstrike|bombard|troop|tropas|ejercito|\barmy\b|military|militar|'
      r'\bnato\b|\botan\b|ceasefire|tregua|rehen|hostage|terroris|sabota|invasi|soldado|soldier|frontline|houthi|hezbol|hamas',
    ),
    NewsTopic.disaster: RegExp(
      r'earthquake|terremoto|sismo|seisme|flood|inundaci|wildfire|incendio|tsunami|volcan|hurricane|huracan|typhoon|tifon|'
      r'cyclone|ciclon|landslide|storm|tormenta|temporal|crash|accidente|derail|descarril|explosion|blast|derrumb|collapse',
    ),
    NewsTopic.health: RegExp(r'virus|outbreak|brote|epidemi|pandemi|vaccin|vacuna|h5n1|ebola|measles|sarampion|cholera|colera|mpox|\boms\b'),
    NewsTopic.economy: RegExp(
      r'econom|inflaci|inflation|tariff|arancel|market|mercado|bolsa|\bbank|banco|interest rate|tipos de interes|recession|'
      r'recesion|\boil\b|petroleo|gas price|deuda|debt|jobs|empleo|huelga|strike action|\beuro\b|dollar',
    ),
    NewsTopic.tech: RegExp(r'artificial intelligence|inteligencia artificial|\bai\b|\bia\b|openai|google|apple|microsoft|nvidia|chip|satellite|spacex|tesla|\bnasa\b'),
    NewsTopic.politics: RegExp(
      r'election|eleccion|president|minister|ministr|parliament|parlament|congress|congreso|senate|senado|court|tribunal|'
      r'government|gobierno|protest|sanction|sancion|summit|cumbre|vote|voto|diplom|treaty|tratado|\bonu\b|\bue\b|\beu\b',
    ),
  };

  static NewsTopic topicOf(String text) {
    final t = fold(text);
    for (final e in _topics.entries) {
      if (e.value.hasMatch(t)) return e.key;
    }
    return NewsTopic.other;
  }

  static final _severe = RegExp(
    r'killed|dead|deaths|muert|mueren|\bmorts\b|explosion|blast|missil|misil|attack|ataque|invasi|earthquake|terremoto|'
    r'tsunami|outage|apagon|blackout|state of emergency|estado de emergencia|evacuat|evacua|nuclear|ransomware|cyberattack|'
    r'ciberataque|sabota|outbreak|brote|massive|masiv',
  );
  static bool severeOf(String text) => _severe.hasMatch(fold(text));

  static final _home = <String, RegExp>{
    'BE': RegExp(r'belgi|belga|\bbelge|brussel|bruselas|bruxelles|antwerp|amberes|\bgante\b|\bghent\b|liege|lieja|charleroi|flandes|flanders|wallon|valon|zaventem'),
    'ES': RegExp(r'spain|spanish|espana|espanol|madrid|barcelona|valencia|sevilla|catalu'),
    'FR': RegExp(r'\bfrance|francia|french|paris\b|macron|marseil|lyon\b'),
    'NL': RegExp(r'netherlands|dutch|holanda|paises bajos|amsterdam|rotterdam|la haya'),
    'DE': RegExp(r'german|aleman|berlin|munich|hamburg|\bmerz\b'),
  };
  static final _europe = RegExp(
    r'europ|\beu\b|\bue\b|\bnato\b|\botan\b|ukrain|ucrani|russia|\brusia|moscow|moscu|kyiv|\bkiev|poland|polonia|polish|baltic|'
    r'baltico|lituan|lithuan|leton|latvia|estoni|finland|finlandia|sweden|suecia|norway|noruega|denmark|dinamarca|german|'
    r'aleman|\bfrance|francia|french|spain|spanish|espana|ital|portug|netherlands|dutch|holanda|paises bajos|britain|british|'
    r'\buk\b|reino unido|london|londres|irland|irish|austria|hungar|hungr|czech|checa|slovak|eslovaq|roman|rumani|bulgar|'
    r'greece|grecia|greek|serbia|croat|croacia|moldov|belarus|bielorrus|switzerland|suiza|luxemb',
  );

  static NewsReach reachOf(String text, String home) {
    final t = fold(text);
    if (_home[home]?.hasMatch(t) ?? false) return NewsReach.home;
    return _europe.hasMatch(t) ? NewsReach.europe : NewsReach.world;
  }

  /// Los sucesos, ordenados: cuántos medios, de cuántos bloques, si es grave,
  /// si te queda cerca y, sobre todo, si es de ahora.
  /// [keep] marca los que no se pueden perder al recortar a [max].
  static List<NewsStory> stories(
    List<NewsRef> refs,
    DateTime now, {
    String home = 'BE',
    int max = 60,
    bool Function(NewsStory s)? keep,
  }) {
    final fresh = [
      for (final r in refs)
        if (now.difference(r.at) <= window && !r.at.isAfter(now.add(const Duration(hours: 1)))) r,
    ];
    final out = <NewsStory>[];
    for (final g in cluster(fresh)) {
      final sorted = [...g]..sort((a, b) => b.at.compareTo(a.at));
      final es = sorted.where((r) => r.lang == 'es').firstOrNull;
      final lead = es ?? sorted.first;
      final text = sorted.map((r) => r.title).join(' · ');
      final outlets = {for (final r in g) r.outlet}.length;
      final blocs = {for (final r in g) r.bloc}.length;
      // El tema y el alcance salen del conjunto: manda lo que más medios dicen.
      final votes = <NewsTopic, int>{};
      for (final r in g) {
        final t = topicOf(r.title);
        if (t != NewsTopic.other) votes[t] = (votes[t] ?? 0) + 1;
      }
      final topic = votes.isEmpty
          ? topicOf('$text ${g.map((r) => r.summary).join(' ')}')
          : (votes.entries.toList()..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : a.key.index.compareTo(b.key.index))).first.key;
      final reach = reachOf(text, home);
      final severe =
          severeOf(text) && topic != NewsTopic.politics && topic != NewsTopic.tech && topic != NewsTopic.other;
      final age = now.difference(sorted.first.at).inMinutes / 60;
      final weight =
          1 +
          1.6 * math.log(outlets) +
          0.3 * (blocs - 1) +
          (severe ? 0.6 : 0) +
          (switch (reach) { NewsReach.home => 1.0, NewsReach.europe => 0.5, NewsReach.world => 0.0 }) +
          // Centinela va de seguridad: un juicio famoso puede salir en todos
          // los medios y no por eso encabeza.
          (switch (topic) {
            NewsTopic.war || NewsTopic.cyber || NewsTopic.disaster || NewsTopic.health => 0.9,
            NewsTopic.economy => 0.2,
            NewsTopic.politics || NewsTopic.tech => reach == NewsReach.world ? -1.0 : -0.2,
            NewsTopic.other => -1.2,
          });
      out.add(
        NewsStory(
          id: g.first.id,
          title: lead.title,
          lang: lead.lang,
          topic: topic,
          reach: reach,
          refs: sorted,
          severe: severe,
          score: math.max(weight, 0.1) * math.pow(0.5, math.max(age, 0) / 12).toDouble(),
        ),
      );
    }
    out.sort((a, b) => b.score.compareTo(a.score));
    if (out.length <= max || keep == null) return out.take(max).toList();
    final chosen = {...out.take(60), ...out.where(keep).take(max)};
    return [for (final s in out) if (chosen.contains(s)) s];
  }

  /// Por qué te puede tocar, sin inventar: sale del tema y de lo cerca que está.
  static String why(NewsStory s, String home) {
    final how = switch (s.topic) {
      NewsTopic.war => 'seguridad, energía y precios',
      NewsTopic.cyber => 'servicios que se usan en toda Europa: bancos, transporte, salud',
      NewsTopic.disaster => 'viajes, suministros y ayuda',
      NewsTopic.health => 'contagios, viajes y hospitales',
      NewsTopic.economy => 'precios, ahorro y empleo',
      NewsTopic.politics => 'leyes y relaciones con otros países',
      NewsTopic.tech => 'los servicios y aparatos que usas',
      NewsTopic.other => '',
    };
    return switch (s.reach) {
      NewsReach.home => 'Pasa en $home o le afecta de forma directa.',
      NewsReach.europe => how.isEmpty ? 'Pasa en Europa.' : 'Pasa en Europa. Lo que podría llegar a $home: $how.',
      NewsReach.world =>
        how.isEmpty || !s.severe ? 'Queda lejos de $home.' : 'Queda lejos de $home. Si va a más, lo que se notaría: $how.',
    };
  }

  /// Qué hacer. Casi siempre, nada: se dice claro.
  static String action(NewsStory s) => switch ((s.topic, s.reach)) {
    (NewsTopic.cyber, NewsReach.home || NewsReach.europe) =>
      'Desconfía de mensajes o llamadas que usen esta noticia. Si nombra un servicio tuyo, cambia la contraseña desde su app oficial.',
    (NewsTopic.disaster, NewsReach.home) => 'Si te pilla cerca, sigue las instrucciones oficiales de emergencias.',
    (NewsTopic.health, NewsReach.home) => 'Sigue lo que diga la autoridad sanitaria.',
    _ => 'Nada por ahora. Centinela lo sigue y te avisa si cambia.',
  };

  /// Las pruebas numeradas que lee la IA.
  static List<AiEvidence> evidence(NewsStory s, {int max = 14}) => [
    for (final (i, r) in s.refs.take(max).indexed)
      AiEvidence(
        ref: 'N${i + 1}',
        text: '${r.outlet} (${r.bloc.label}, ${r.at.toUtc().toIso8601String().substring(0, 16)} UTC): '
            '${r.titleEs ?? r.title}${r.summary.isEmpty ? '' : '. ${r.summary}'}',
        url: r.url,
      ),
  ];
}
