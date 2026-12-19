import 'dart:math';

import '../../../core/events.dart';
import '../../../core/tension.dart';

/// Motor de tensión social: lee redes abiertas (Bluesky, canales públicos de
/// Telegram que elijas), los avisos del tren (iRail), el nivel de amenaza
/// oficial (OCAM), el tiempo (Open-Meteo) y la prensa por temas, y lo junta
/// en factores con su teoría detrás. Todo a nivel de grupo: no guarda quién
/// escribe, solo cuánto y qué se dice.

// ------------------------------------------------------------- palabras --

abstract final class TensionWords {
  static const protest = [
    'manifestation', 'manif ', 'manifestants', 'betoging', 'betogers', 'rassemblement', 'mobilisation', 'cortège',
    'marche ', 'protest', 'sit-in', 'blocage', 'blokkade', 'piquet', 'défilé', 'optocht',
  ];
  static const strike = [
    'grève', 'greve', 'staking', 'strike', 'préavis', 'stakingsaanzegging', 'action syndicale', 'vakbond', 'syndicat',
    'front commun',
  ];
  static const violence = [
    'émeute', 'emeute', 'rellen', 'relschoppers', 'affrontement', 'casseur', 'lacrymo', 'traangas', 'canon à eau',
    'waterkanon', 'arrestation', 'arrestatie', 'opgepakt', 'incendi', 'vandal', 'pillage', 'plunder', 'échauffourée',
    'heurts', 'molotov', 'caillass', 'police blessé', 'agents blessés', 'gewonde agenten',
  ];
  static const trigger = [
    'décès', 'tué par', 'mort après', 'overleden na', 'doodgeschoten', 'bavure', 'politiegeweld', 'violences policières',
    'coupe du monde', 'wereldbeker', 'finale', 'verdict', 'acquitté', 'vrijgesproken', 'réforme', 'hervorming',
    'sommet européen', 'europese top', 'agriculteurs', 'boeren', 'tracteurs', 'tractoren',
  ];

  /// Sitios de Bruselas donde suele concentrarse la gente al protestar.
  static const places = {
    'Gare du Nord': ['gare du nord', 'noordstation', 'brussel-noord', 'bruxelles-nord'],
    'Gare du Midi': ['gare du midi', 'zuidstation', 'bruxelles-midi', 'brussel-zuid'],
    'Gare Centrale': ['gare centrale', 'centraal station', 'bruxelles-central', 'brussel-centraal'],
    'Place du Luxembourg': ['place du luxembourg', 'luxemburgplein'],
    'Schuman': ['schuman'],
    'Bourse': ['bourse', 'beurs'],
    'Boulevard Lemonnier': ['lemonnier'],
    'Porte de Namur': ['porte de namur', 'naamsepoort'],
    'Cinquantenaire': ['cinquantenaire', 'jubelpark'],
    'Anderlecht': ['anderlecht', 'cureghem', 'kuregem'],
    'Molenbeek': ['molenbeek'],
    'Schaerbeek': ['schaerbeek', 'schaarbeek'],
  };

  static Set<String> tags(String text) {
    final t = text.toLowerCase();
    bool any(List<String> l) => l.any(t.contains);
    return {
      if (any(protest)) 'protest',
      if (any(strike)) 'strike',
      if (any(violence)) 'violence',
      if (any(trigger)) 'trigger',
    };
  }

  static List<String> placesIn(String text) {
    final t = text.toLowerCase();
    return [
      for (final e in places.entries)
        if (e.value.any(t.contains)) e.key,
    ];
  }
}

// ------------------------------------------------------------- fuentes --

/// Bluesky: búsqueda pública (sin cuenta) y cuentas que sigues.
abstract final class BlueskySource {
  /// Búsquedas para cada país (francés y neerlandés en Bélgica).
  static const queries = {
    'BE': ['manifestation Bruxelles', 'betoging Brussel', 'émeutes Bruxelles', 'rellen Brussel', 'grève Belgique', 'staking België'],
  };

  static Uri searchUri(String q) =>
      Uri.https('api.bsky.app', '/xrpc/app.bsky.feed.searchPosts', {'q': q, 'sort': 'latest', 'limit': '50'});

  static Uri authorUri(String handle) =>
      Uri.https('public.api.bsky.app', '/xrpc/app.bsky.feed.getAuthorFeed', {'actor': handle, 'limit': '30'});

  static TensionPost? _post(Object? p, String source) {
    if (p is! Map) return null;
    final rec = p['record'];
    final author = p['author'];
    final uri = '${p['uri'] ?? ''}';
    if (rec is! Map || author is! Map) return null;
    final text = '${rec['text'] ?? ''}'.trim();
    final at = DateTime.tryParse('${rec['createdAt'] ?? ''}')?.toUtc();
    if (text.isEmpty || at == null) return null;
    final rkey = uri.split('/').last;
    return TensionPost(
      text: text,
      at: at,
      url: 'https://bsky.app/profile/${author['handle'] ?? author['did']}/post/$rkey',
      source: source,
      tags: TensionWords.tags(text),
    );
  }

  static List<TensionPost> parseSearch(Object? json) => [
    if (json is Map)
      for (final p in (json['posts'] as List? ?? const [])) ?_post(p, 'Bluesky'),
  ];

  static List<TensionPost> parseAuthor(Object? json, String handle) => [
    if (json is Map)
      for (final f in (json['feed'] as List? ?? const []))
        if (f is Map) ?_post(f['post'], 'Bluesky · $handle'),
  ];
}

/// Canales públicos de Telegram, por su vista web (t.me/s/canal).
abstract final class TelegramSource {
  static Uri uri(String channel) => Uri.https('t.me', '/s/${channel.replaceAll('@', '').trim()}');

  static String _clean(String html) => html
      .replaceAll(RegExp(r'<br\s*/?>'), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&nbsp;', ' ')
      .trim();

  static List<TensionPost> parse(String html, String channel) {
    final out = <TensionPost>[];
    final blocks = html.split('tgme_widget_message_wrap');
    for (final b in blocks.skip(1)) {
      final post = RegExp(r'data-post="([^"]+)"').firstMatch(b)?.group(1);
      final text = RegExp(r'tgme_widget_message_text[^>]*>([\s\S]*?)</div>').firstMatch(b)?.group(1);
      final time = RegExp(r'<time[^>]*datetime="([^"]+)"').firstMatch(b)?.group(1);
      final at = time == null ? null : DateTime.tryParse(time)?.toUtc();
      if (post == null || text == null || at == null) continue;
      final clean = _clean(text);
      if (clean.isEmpty) continue;
      out.add(
        TensionPost(
          text: clean,
          at: at,
          url: 'https://t.me/$post',
          source: 'Telegram · ${channel.replaceAll('@', '')}',
          tags: TensionWords.tags(clean),
        ),
      );
    }
    return out;
  }
}

/// Avisos del tren belga (SNCB) vía iRail: huelgas e incidencias.
class RailNotice {
  const RailNotice({required this.title, required this.description, required this.at, this.url, this.planned = false});
  final String title;
  final String description;
  final DateTime at;
  final String? url;
  final bool planned;

  bool get strike => TensionWords.tags('$title $description').contains('strike');
}

abstract final class RailSource {
  static final uri = Uri.parse('https://api.irail.be/v1/disturbances/?format=json&lang=fr');

  static List<RailNotice> parse(Object? json) {
    if (json is! Map) return const [];
    final raw = json['disturbance'];
    final list = raw is List ? raw : (raw is Map ? [raw] : const []);
    return [
      for (final d in list)
        if (d is Map)
          RailNotice(
            title: '${d['title'] ?? ''}'.trim(),
            description: '${d['description'] ?? ''}'.trim(),
            at: DateTime.fromMillisecondsSinceEpoch((int.tryParse('${d['timestamp']}') ?? 0) * 1000, isUtc: true),
            url: d['link'] == null ? null : '${d['link']}',
            planned: '${d['type'] ?? ''}' == 'planned',
          ),
    ];
  }
}

/// Nivel general de amenaza terrorista en Bélgica (OCAM / CUTA).
abstract final class ThreatSource {
  static final uri = Uri.parse('https://cuta.belgium.be/general-threat-in-belgium/');
  static const page = 'https://cuta.belgium.be/general-threat-in-belgium/';

  /// 1–4, o null si la página cambió y no se entiende.
  static int? parse(String html) {
    final text = html.replaceAll(RegExp(r'<[^>]+>'), ' ').replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    final m = RegExp(r'(?:currently|current level|actuellement|momenteel|niveau actuel)[^0-9]{0,60}([1-4])').firstMatch(text);
    if (m != null) return int.parse(m.group(1)!);
    final w = RegExp(r'is assessed as (very serious|serious|medium|low)').allMatches(text).map((e) => e.group(1)).toSet();
    if (w.length != 1) return null; // la página describe todos los niveles: no se sabe cuál toca
    return switch (w.single) {
      'very serious' => 4,
      'serious' => 3,
      'medium' => 2,
      _ => 1,
    };
  }
}

/// El tiempo de los próximos días (Open-Meteo, sin clave).
class DayWeather {
  const DayWeather({required this.day, required this.tmax, required this.rain});
  final DateTime day;
  final double tmax;
  final double rain;
}

abstract final class WeatherSource {
  static Uri uri(GeoPoint p) => Uri.https('api.open-meteo.com', '/v1/forecast', {
    'latitude': p.lat.toStringAsFixed(3),
    'longitude': p.lon.toStringAsFixed(3),
    'daily': 'temperature_2m_max,precipitation_sum',
    'forecast_days': '8',
    'timezone': 'UTC',
  });

  static List<DayWeather> parse(Object? json) {
    if (json is! Map || json['daily'] is! Map) return const [];
    final d = json['daily'] as Map;
    final days = (d['time'] as List? ?? const []);
    final t = (d['temperature_2m_max'] as List? ?? const []);
    final r = (d['precipitation_sum'] as List? ?? const []);
    return [
      for (var i = 0; i < days.length && i < t.length && i < r.length; i++)
        if (DateTime.tryParse('${days[i]}') case final day?)
          DayWeather(day: DateTime.utc(day.year, day.month, day.day), tmax: (t[i] as num?)?.toDouble() ?? 0, rain: (r[i] as num?)?.toDouble() ?? 0),
    ];
  }
}

// ------------------------------------------------------- fechas anunciadas --

abstract final class AnnouncedDates {
  static const _months = {
    'janvier': 1, 'février': 2, 'fevrier': 2, 'mars': 3, 'avril': 4, 'mai': 5, 'juin': 6, 'juillet': 7, 'août': 8,
    'aout': 8, 'septembre': 9, 'octobre': 10, 'novembre': 11, 'décembre': 12, 'decembre': 12,
    'januari': 1, 'februari': 2, 'maart': 3, 'april': 4, 'mei': 5, 'juni': 6, 'juli': 7, 'augustus': 8,
    'oktober': 10, 'december': 12,
  };

  static final _re = RegExp(r'\b(\d{1,2})(?:er|e|ste|de)?\s+(' '${_months.keys.join('|')}' r')\b', caseSensitive: false);

  /// Fechas de los próximos 60 días que salen junto a una convocatoria o
  /// una huelga en el mismo texto.
  static List<({DateTime day, String kind})> extract(String text, DateTime now) {
    final tags = TensionWords.tags(text);
    if (!tags.contains('protest') && !tags.contains('strike')) return const [];
    final kind = tags.contains('strike') ? 'huelga' : 'manifestación';
    final today = DateTime.utc(now.year, now.month, now.day);
    final out = <({DateTime day, String kind})>[];
    for (final m in _re.allMatches(text)) {
      final d = int.parse(m.group(1)!);
      final mo = _months[m.group(2)!.toLowerCase()]!;
      if (d < 1 || d > 31) continue;
      var day = DateTime.utc(now.year, mo, d);
      if (day.isBefore(today.subtract(const Duration(days: 1)))) day = DateTime.utc(now.year + 1, mo, d);
      if (day.month != mo || day.difference(today).inDays > 60) continue;
      out.add((day: day, kind: kind));
    }
    final lower = text.toLowerCase();
    if (lower.contains('demain') || lower.contains('morgen ')) out.add((day: today.add(const Duration(days: 1)), kind: kind));
    return out;
  }
}

// ----------------------------------------------------------- antecedentes --

abstract final class BrusselsPrecedents {
  static const all = [
    TensionPrecedent(
      when: '27 nov 2022 (y 14 dic 2022)',
      title: 'Disturbios tras Bélgica–Marruecos en el Mundial',
      trigger: 'Partido de gran carga identitaria',
      happened:
          'Tras la victoria de Marruecos hubo vehículos quemados y choques en el centro (bulevar Lemonnier); '
          'en la semifinal Francia–Marruecos hubo 213 detenciones.',
      lesson: 'Un partido con mucha carga identitaria se vigila igual que una manifestación: el riesgo está después del pitido final, en el centro.',
      url: 'https://www.dhnet.be/actu/belgique/2022/11/27/emeutes-apres-la-victoire-du-maroc-face-aux-diables-rouges-les-tristes-images-de-bruxelles-saccagee-5IT727HFWNCT7FNTGT3XDH46VA/',
      keywords: ['match', 'coupe du monde', 'wereldbeker', 'maroc', 'marokko', 'finale', 'diables rouges', 'rode duivels'],
    ),
    TensionPrecedent(
      when: 'Cada 31 de diciembre',
      title: 'La noche de Nochevieja en Bruselas',
      trigger: 'Fiesta con petardos, alcohol y grupos de jóvenes',
      happened:
          'Todos los años: cientos de intervenciones, coches y patinetes quemados y detenciones '
          '(159 en 2024–25; 684 intervenciones y 72 detenciones judiciales en 2025–26).',
      lesson: 'Es el día más previsible del año: evita las zonas calientes de noche y no aparques en la calle si puedes.',
      url: 'https://www.dhnet.be/regions/bruxelles/2026/01/02/plus-de-70-arrestations-judiciaires-a-bruxelles-lors-de-la-nuit-du-nouvel-an-3N4JZLKFENDRXPQ4JMLT6J5T5U/',
      keywords: ['nouvel an', 'nieuwjaar', 'saint-sylvestre', 'oudejaar', 'réveillon'],
    ),
    TensionPrecedent(
      when: '10–11 abr 2020',
      title: 'Disturbios en Anderlecht tras la muerte de Adil',
      trigger: 'Muerte de un joven en una persecución policial',
      happened:
          'Un joven de 19 años murió al huir de un control; al día siguiente una convocatoria acabó en disturbios '
          'con daños a vehículos y a una comisaría.',
      lesson: 'Una muerte en una intervención policial es el detonante más rápido: de la noticia a la calle en menos de 24 horas.',
      url: 'https://www.rtbf.be/article/la-famille-d-adil-tue-a-anderlecht-demande-la-designation-d-un-juge-d-instruction-10481299',
      keywords: ['course-poursuite', 'achtervolging', 'mort après', 'décès', 'overleden', 'bavure', 'politiegeweld', 'violences policières'],
    ),
    TensionPrecedent(
      when: '21 nov 2021',
      title: 'Marcha contra las medidas covid',
      trigger: 'Medidas del Gobierno que tocan la vida diaria',
      happened: 'Unas 35.000 personas; la marcha se desbordó cerca de las instituciones europeas: 44 detenciones y policías heridos.',
      lesson: 'Una marcha grande y autorizada puede degenerar si hay grupos que buscan el choque: el riesgo está al final del recorrido.',
      url: 'https://www.lalibre.be/regions/bruxelles/2021/11/21/manifestation-anti-mesures-sanitaires-un-vehicule-arroseur-de-la-police-doit-remettre-des-manifestants-sur-le-droit-chemin-QVE64DLJKNANDORT5X4Q52EZJY/',
      keywords: ['mesures', 'maatregelen', 'pass', 'liberté', 'vrijheid'],
    ),
    TensionPrecedent(
      when: '1 feb 2024',
      title: 'Agricultores en la cumbre europea',
      trigger: 'Cumbre de la UE con un sector en pie de guerra',
      happened: 'Unos 1.300 tractores bloquearon el barrio europeo; hubo fuegos en la plaza de Luxemburgo y cañones de agua.',
      lesson: 'Las cumbres europeas atraen protestas de toda Europa: el barrio europeo se colapsa ese día.',
      url: 'https://www.rtbf.be/article/colere-du-monde-agricole-les-tracteurs-affluent-sur-bruxelles-suivez-la-situation-en-direct-11322356',
      keywords: ['sommet', 'europese top', 'agriculteurs', 'boeren', 'tracteurs', 'tractoren'],
    ),
    TensionPrecedent(
      when: '14 oct 2025',
      title: 'Manifestación sindical nacional',
      trigger: 'Reformas del Gobierno (pensiones, recortes)',
      happened: 'Entre 80.000 y 140.000 personas; choques junto a la Estación Central, gases y cañón de agua, y daños en edificios.',
      lesson: 'Las grandes marchas sindicales son pacíficas en su mayoría, pero un grupo pequeño puede provocar choques: aléjate de la cabeza y de las estaciones.',
      url: 'https://www.vrt.be/vrtnws/fr/2025/10/14/entre-80-000-et-140-000-manifestants-a-bruxelles-la-police-a-f/',
      keywords: ['syndicat', 'vakbond', 'front commun', 'pension', 'manifestation nationale', 'nationale betoging'],
    ),
    TensionPrecedent(
      when: 'jun 2026',
      title: 'Protestas de jóvenes contra la reforma educativa',
      trigger: 'Reforma que afecta a estudiantes',
      happened: 'Marchas de jóvenes varios días con incidentes; fuerte despliegue policial en la Estación Central.',
      lesson: 'Las convocatorias por redes de adolescentes crecen rápido y son difíciles de encauzar.',
      url: 'https://www.dhnet.be/regions/bruxelles/2026/06/06/important-deploiement-policier-a-la-gare-centrale-apres-de-nouveaux-appels-a-manifester-face-a-la-reforme-de-lenseignement-B7ERSHFNUBBX5ELKFMYAQRXQJQ/',
      keywords: ['enseignement', 'onderwijs', 'élèves', 'leerlingen', 'école', 'jeunes'],
    ),
  ];

  static List<TensionPrecedent> matching(Iterable<String> texts, DateTime now) {
    final all = texts.join(' ').toLowerCase();
    final nye = now.month == 12 && now.day >= 20;
    return [
      for (final p in BrusselsPrecedents.all)
        if (p.keywords.any(all.contains) || (nye && p.keywords.contains('nouvel an'))) p,
    ];
  }
}

// ------------------------------------------------------------- el motor --

abstract final class Tension {
  static const window = Duration(hours: 24);

  static double _median(List<double> xs) {
    if (xs.isEmpty) return 0;
    final l = [...xs]..sort();
    return l[l.length ~/ 2];
  }

  /// Fechas de cada año con riesgo conocido en Bélgica.
  static List<TensionDate> recurring(DateTime now) {
    final y = now.year;
    final today = DateTime.utc(now.year, now.month, now.day);
    final out = [
      for (final yy in [y, y + 1]) ...[
        TensionDate(day: DateTime.utc(yy, 12, 31), what: 'Nochevieja: noche de incidentes todos los años', origin: 'Cada año'),
        TensionDate(day: DateTime.utc(yy, 5, 1), what: '1 de mayo: marchas sindicales', origin: 'Cada año'),
      ],
    ];
    return [
      for (final d in out)
        if (!d.day.isBefore(today) && d.day.difference(today).inDays <= 60) d,
    ]..sort((a, b) => a.day.compareTo(b.day));
  }

  static TensionReport assess({
    required String home,
    required String homeName,
    required DateTime now,
    List<TensionPost> posts = const [],
    List<RailNotice> rail = const [],
    int? threat,
    List<DayWeather> weather = const [],
    List<WorldItem> press = const [],
    List<WorldItem> neighbours = const [],
    List<double> pastDailyCounts = const [],
  }) {
    final today = DateTime.utc(now.year, now.month, now.day);
    // Sin duplicados (la misma publicación sale en varias búsquedas).
    final seen = <String>{};
    final all = [
      for (final p in posts)
        if (seen.add(p.url)) p,
    ]..sort((a, b) => b.at.compareTo(a.at));
    final recent = [
      for (final p in all)
        if (now.difference(p.at) <= window && !p.at.isAfter(now.add(const Duration(hours: 1)))) p,
    ];
    final mobilizing = recent.where((p) => p.tags.contains('protest') || p.tags.contains('strike')).length;
    final violent = recent.where((p) => p.tags.contains('violence')).length;
    final triggers = recent.where((p) => p.tags.contains('trigger')).toList();
    final railStrikes = [
      for (final r in rail)
        if (r.strike) r,
    ];

    SourceRef ref(TensionPost p) => SourceRef(name: p.source, url: p.url, at: p.at);
    WorldItem? pressTheme(String theme) => press.where((i) => i.id.endsWith(':$theme')).firstOrNull;
    double lvl(WorldItem? i) => switch (i?.level) {
      WorldLevel.critical => 1,
      WorldLevel.high => 0.8,
      WorldLevel.elevated => 0.5,
      _ => 0,
    };

    // Fechas anunciadas (en redes y en el tren) y las de cada año.
    final announced = <DateTime, ({int n, Set<String> kinds})>{};
    void addDate(DateTime d, String kind) {
      final e = announced[d];
      announced[d] = (n: (e?.n ?? 0) + 1, kinds: {...?e?.kinds, kind});
    }

    for (final p in all) {
      for (final d in AnnouncedDates.extract(p.text, now)) {
        addDate(d.day, d.kind);
      }
    }
    for (final r in railStrikes) {
      for (final d in AnnouncedDates.extract('grève ${r.title} ${r.description}', now)) {
        addDate(d.day, 'huelga del tren');
      }
    }
    final dates = <TensionDate>[
      for (final e in announced.entries)
        if (e.value.n >= 2 || e.value.kinds.contains('huelga del tren'))
          TensionDate(
            day: e.key,
            what: '${(e.value.kinds.toList()..sort()).join(' y ')} anunciada',
            origin: e.value.kinds.contains('huelga del tren') ? 'Aviso del tren' : 'Anunciada',
            mentions: e.value.n,
          ),
      ...recurring(now),
    ]..sort((a, b) => a.day.compareTo(b.day));
    final soon = dates.where((d) => d.origin != 'Cada año' && d.day.difference(today).inDays <= 7).toList();

    // --- Factores ---------------------------------------------------------
    final grievanceItems = [pressTheme('cost'), pressTheme('pensions'), pressTheme('energy')].nonNulls.toList();
    final g = grievanceItems.isEmpty ? 0.0 : grievanceItems.map(lvl).reduce(max);

    final base = _median(pastDailyCounts);
    final ratio = base <= 0 ? (mobilizing >= 10 ? 2.0 : (mobilizing > 0 ? 1.0 : 0.0)) : mobilizing / base;
    var m = ((ratio - 1) / 2).clamp(0.0, 1.0) + (soon.isNotEmpty ? 0.3 : 0) + (railStrikes.isNotEmpty ? 0.3 : 0) + lvl(pressTheme('strikes')) * 0.3;
    m = m.clamp(0.0, 1.0);

    final share = mobilizing + violent == 0 ? 0.0 : violent / max(5, mobilizing + violent);
    final v = (share * 1.6 + lvl(pressTheme('unrest')) * 0.6).clamp(0.0, 1.0);

    final hardTrigger = triggers.any((p) => TensionWords.trigger.take(8).any(p.text.toLowerCase().contains));
    final t = hardTrigger ? 0.7 : (triggers.length >= 3 ? 0.4 : (triggers.isEmpty ? 0.0 : 0.2));

    final c = (neighbours.where((i) => i.level.index >= WorldLevel.elevated.index).length * 0.3).clamp(0.0, 1.0);
    final d = switch (threat) {
      4 => 0.9,
      3 => 0.5,
      2 => 0.2,
      _ => 0.0,
    };
    final next2 = weather.where((w) => !w.day.isBefore(today) && w.day.difference(today).inDays <= 2).toList();
    final hot = next2.any((w) => w.tmax >= 27);
    final wet = next2.isNotEmpty && next2.every((w) => w.rain >= 5);
    final w = hot ? 0.6 : (wet ? 0.0 : 0.2);

    final score = (0.25 * m + 0.25 * v + 0.15 * g + 0.15 * t + 0.1 * c + 0.05 * d + 0.05 * w).clamp(0.0, 1.0);
    final level = score < 0.12
        ? 0
        : score < 0.25
        ? 1
        : score < 0.4
        ? 2
        : score < 0.6
        ? 3
        : 4;

    // --- Escalera ---------------------------------------------------------
    final violentDays = {for (final p in all.where((p) => p.tags.contains('violence'))) DateTime.utc(p.at.year, p.at.month, p.at.day)};
    final stage = violentDays.length >= 2 && violent >= 6
        ? TensionStage.riots
        : (violent >= 3 && share >= 0.2) || lvl(pressTheme('unrest')) >= 0.8
        ? TensionStage.clashes
        : railStrikes.isNotEmpty || mobilizing >= 15 || soon.any((d) => d.day.difference(today).inDays <= 1)
        ? TensionStage.mobilized
        : soon.isNotEmpty || mobilizing >= 5
        ? TensionStage.calls
        : g >= 0.5
        ? TensionStage.grievance
        : TensionStage.calm;

    // --- Sitios -----------------------------------------------------------
    final places = <String, int>{};
    for (final p in recent) {
      for (final pl in TensionWords.placesIn(p.text)) {
        places[pl] = (places[pl] ?? 0) + 1;
      }
    }
    final topPlaces = Map.fromEntries(places.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));

    // --- Próximos siete días ---------------------------------------------
    final days = <TensionDay>[];
    for (var i = 0; i < 7; i++) {
      final day = today.add(Duration(days: i));
      var r = i <= 1 ? level * 0.8 : level * 0.5; // lo de hoy pesa más hoy y mañana
      final why = <String>[];
      for (final dd in dates.where((x) => x.day == day)) {
        r += dd.origin == 'Cada año' ? (day.month == 12 && day.day == 31 ? 3 : 1.5) : 1.5;
        why.add(dd.what);
      }
      final wd = day.weekday;
      if ((wd == DateTime.saturday || wd == DateTime.sunday) && level >= 2) {
        r += 0.4;
        why.add('fin de semana: más gente en la calle');
      }
      final wx = weather.where((x) => x.day == day).firstOrNull;
      if (wx != null && wx.tmax >= 27 && r > 0.5) {
        r += 0.5;
        why.add('calor (${wx.tmax.round()} °C)');
      }
      if (wx != null && wx.rain >= 8 && r > 0) {
        r -= 0.5;
        why.add('lluvia (${wx.rain.round()} mm): menos gente');
      }
      days.add(TensionDay(day: day, risk: r.round().clamp(0, 4), why: why));
    }

    // --- Factores para mostrar -------------------------------------------
    String n(int x, String one, String many) => '$x ${x == 1 ? one : many}';
    final factors = <TensionFactor>[
      TensionFactor(
        id: 'mobilization',
        label: 'Movilización',
        score: m,
        detail: [
          '${n(mobilizing, 'publicación', 'publicaciones')} sobre protestas o huelgas en 24 h'
              '${base > 0 ? ' (lo normal: ${base.round()})' : ''}.',
          if (railStrikes.isNotEmpty) 'El tren avisa de huelga: «${railStrikes.first.title}».',
          if (soon.isNotEmpty) 'Fechas anunciadas esta semana: ${soon.length}.',
        ].join(' '),
        theory:
            'Movilización de recursos (McCarthy y Zald, 1977): el malestar solo llega a la calle cuando alguien organiza: '
            'sindicatos, colectivos, convocatorias con fecha y sitio.',
        sources: [
          for (final p in recent.where((p) => p.tags.contains('protest') || p.tags.contains('strike')).take(3)) ref(p),
          for (final r in railStrikes.take(1)) SourceRef(name: 'SNCB vía iRail', url: r.url, at: r.at),
        ],
      ),
      TensionFactor(
        id: 'violence',
        label: 'Choques',
        score: v,
        detail: '${n(violent, 'publicación habla', 'publicaciones hablan')} de choques, gases o detenciones en 24 h '
            '(${(share * 100).round()} % de lo que se dice de protestas).',
        theory:
            'Identidad social y policía (Reicher y Stott): cuando la multitud percibe una actuación policial indiscriminada, '
            'se une contra la policía y los choques se extienden. Cuánto se habla de choques es la mejor señal temprana.',
        sources: [for (final p in recent.where((p) => p.tags.contains('violence')).take(3)) ref(p)],
      ),
      TensionFactor(
        id: 'trigger',
        label: 'Detonante',
        score: t,
        detail: triggers.isEmpty
            ? 'Ningún detonante claro en las últimas 24 h.'
            : hardTrigger
            ? 'Se habla de un hecho que suele encender la calle (una muerte en una intervención, un veredicto, un partido).'
            : '${n(triggers.length, 'publicación menciona', 'publicaciones mencionan')} un posible detonante (reforma, cumbre, partido).',
        theory:
            'Puntos de ignición (Waddington, 1989): los disturbios casi siempre arrancan de un incidente concreto que '
            'concentra un malestar que ya existía. Sin malestar previo, el incidente se apaga solo.',
        sources: [for (final p in triggers.take(3)) ref(p)],
      ),
      TensionFactor(
        id: 'grievance',
        label: 'Malestar',
        score: g,
        detail: grievanceItems.isEmpty
            ? 'La prensa no habla más de lo normal de precios, pensiones ni facturas.'
            : 'La prensa habla más de lo normal de ${[for (final i in grievanceItems) i.title.split(':').first.toLowerCase()].join(', ')}.',
        theory:
            'Privación relativa (Gurr, 1970): la gente protesta cuando lo que espera y lo que tiene se separan, no cuando '
            'es más pobre. Reformas de pensiones y subidas de precios abren esa brecha.',
        sources: [for (final i in grievanceItems) SourceRef(name: 'Prensa (GDELT)', url: i.url, at: i.at)],
      ),
      TensionFactor(
        id: 'contagion',
        label: 'Contagio',
        score: c,
        detail: c == 0 ? 'Calma en los países vecinos.' : 'Protestas o disturbios en países vecinos: ${[for (final i in neighbours.take(3)) i.place ?? i.title].join(', ')}.',
        theory:
            'Modelos de umbral (Granovetter, 1978): cada persona se suma si ve que otros se suman. Lo que pasa en Francia '
            'o Países Bajos baja el umbral aquí; en 2022 los disturbios del Mundial se dieron a la vez en los dos países.',
        sources: [for (final i in neighbours.take(2)) SourceRef(name: i.place ?? i.feed, url: i.url, at: i.at)],
      ),
      TensionFactor(
        id: 'threat',
        label: 'Amenaza oficial',
        score: d,
        detail: threat == null ? 'No se pudo leer el nivel de amenaza (OCAM).' : 'Nivel de amenaza terrorista $threat de 4 (OCAM).',
        theory:
            'Con nivel 3 o más hay más presencia policial y militar en estaciones y sitios concurridos, y los grandes '
            'actos tienen más controles: menos margen para el desorden, pero más cortes y esperas.',
        sources: const [SourceRef(name: 'OCAM / CUTA', url: ThreatSource.page)],
      ),
      TensionFactor(
        id: 'weather',
        label: 'Tiempo',
        score: w,
        detail: next2.isEmpty
            ? 'Sin previsión.'
            : 'Próximos días: máximas de ${next2.map((x) => x.tmax.round()).join(', ')} °C y ${next2.map((x) => x.rain.round()).join(', ')} mm de lluvia.',
        theory:
            'El calor aumenta la agresividad (hipótesis del calor, Anderson) y la lluvia reduce la asistencia a las '
            'protestas (Madestam y otros, 2013, con las marchas del Tea Party).',
        sources: const [SourceRef(name: 'Open-Meteo', url: 'https://open-meteo.com')],
      ),
    ]..sort((a, b) => b.score.compareTo(a.score));

    // --- Consejos ---------------------------------------------------------
    final hotDay = days.where((x) => x.risk >= 3).firstOrNull;
    final advice = <String>[
      if (stage.index >= TensionStage.clashes.index)
        'Evita ${topPlaces.isEmpty ? 'las zonas de las protestas' : topPlaces.keys.take(3).join(', ')} hoy y mañana; si te ves cerca, aléjate por calles laterales, no a contracorriente.',
      if (railStrikes.isNotEmpty) 'Huelga en el tren: busca alternativa o teletrabaja ese día.',
      if (hotDay != null) 'El día más delicado de la semana: ${_dayName(hotDay.day)} (${hotDay.why.isEmpty ? hotDay.label.toLowerCase() : hotDay.why.first}).',
      if (stage.index >= TensionStage.mobilized.index) 'Lleva el móvil cargado y acuerda con los tuyos dónde veros si cortan el metro o las calles.',
      if (stage == TensionStage.calm) 'Nada que hacer: la calle está tranquila.',
    ];

    final headline = switch (stage) {
      TensionStage.calm => 'Calle tranquila en $homeName',
      TensionStage.grievance => 'Hay malestar en $homeName, pero poca movilización',
      TensionStage.calls => 'Se están convocando protestas en $homeName',
      TensionStage.mobilized => 'Huelgas o marchas en marcha en $homeName',
      TensionStage.clashes => 'Se habla de choques en las protestas de $homeName',
      TensionStage.riots => 'Disturbios varios días seguidos en $homeName',
    };

    return TensionReport(
      source: 'osint',
      at: now,
      country: home,
      countryName: homeName,
      level: level,
      score: score,
      stage: stage,
      headline: headline,
      factors: factors,
      days: days,
      dates: dates,
      posts: [
        for (final p in all)
          if (p.tags.isNotEmpty) p,
      ].take(30).toList(),
      places: topPlaces,
      precedents: BrusselsPrecedents.matching(recent.map((p) => p.text), now).take(3).toList(),
      threatLevel: threat,
      advice: advice,
    );
  }

  static String _dayName(DateTime d) =>
      '${const ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'][d.weekday - 1]} ${d.day}';

  /// Lo que entra en el motor de impacto y en los avisos (solo con tensión).
  static WorldItem? item(TensionReport r) {
    if (r.level < 2) return null;
    return WorldItem(
      id: 'tension:${r.country}',
      feed: 'tension',
      hazard: WorldHazard.unrest,
      level: r.level >= 4 ? WorldLevel.critical : (r.level == 3 ? WorldLevel.high : WorldLevel.elevated),
      title: '${r.headline} · tensión ${r.levelLabel.toLowerCase()}',
      detail: '${r.stage.description} ${r.advice.isEmpty ? '' : r.advice.first}',
      place: r.countryName,
      at: r.at,
      layer: IntelLayer.social,
      country: r.country,
      claim: Claim.signal,
    );
  }
}
