import 'dart:convert';

import '../../core/countries.dart';
import '../../core/events.dart';
import 'anomaly.dart';

/// Alerta temprana: señales que suelen ir por delante de las noticias.
///
/// Todo son datos públicos y agregados, de grupos y países, nunca de personas:
///  - Evacuaciones de embajadas y avisos de viaje (Departamento de Estado de EE. UU.).
///  - Espacio aéreo declarado zona de conflicto (EASA, Unión Europea).
///  - Fallos informáticos que se están explotando de verdad (CISA, catálogo KEV).
///  - Lo que la gente busca en Wikipedia cuando tiene miedo (refugios, yodo…).
///  - Monedas que se hunden (tipos del BCE, vía Frankfurter).
///  - Lo que apuesta la gente con dinero sobre conflictos (Polymarket).
///
/// Lo que la fuente hace (evacuar, cerrar el cielo) pesa más que lo que se dice
/// (ver [SignalKind]). Nada de posiciones militares ni de seguimiento de nadie.
abstract final class Early {
  // ------------------------------------------------------------- embajadas --

  /// Avisos de viaje de todos los países (XML, ~1,5 MB: una vez cada pocas horas).
  static final stateUri = Uri.parse('https://cadataapi.state.gov/api/TravelAdvisories');

  /// "Belarus - Level 4: Do Not Travel" → 4.
  static int? _travelLevel(String title) => int.tryParse(RegExp(r'Level (\d)').firstMatch(title)?[1] ?? '');

  /// Nivel 4 y evacuaciones, y los de nivel 3 que han cambiado hace poco.
  static List<WorldItem> parseState(String xml, DateTime now) {
    final out = <WorldItem>[];
    for (final m in RegExp(r'<Rss>([\s\S]*?)</Rss>').allMatches(xml)) {
      final e = m[1]!;
      final fips = RegExp(r'<d\dp\d:string>([A-Z0-9]{2})</d\dp\d:string>').firstMatch(e)?[1];
      final title = _unescape(RegExp(r'<Title>([^<]*)</Title>').firstMatch(e)?[1] ?? '');
      final level = _travelLevel(title);
      final country = fips == null ? null : Countries.byFips(fips);
      if (level == null || country == null) continue;
      final published = DateTime.tryParse(RegExp(r'<Published>([^<]*)</Published>').firstMatch(e)?[1] ?? '');
      final updated = DateTime.tryParse(RegExp(r'<Updated>([^<]*)</Updated>').firstMatch(e)?[1] ?? '') ?? published;
      final at = (updated ?? now).toUtc();
      final summary = _unescape(RegExp(r'<Summary>([\s\S]*?)</Summary>').firstMatch(e)?[1] ?? '');
      // El apartado propio en negrita; una mención suelta ("se levantó la
      // salida ordenada") no cuenta.
      final ordered = RegExp(r'<b>\s*Ordered departure\s*</b>', caseSensitive: false).hasMatch(summary);
      final recent = now.difference(at) <= const Duration(days: 14);
      if (!ordered && level < 4 && !(level == 3 && recent)) continue;
      final url = RegExp(r'<Link>([^<]*)</Link>').firstMatch(e)?[1];
      final why = _reasons(summary);
      out.add(
        WorldItem(
          id: 'state:${country.code}${ordered ? ':od' : ''}',
          feed: 'state',
          hazard: WorldHazard.unrest,
          level: ordered
              ? WorldLevel.high
              : level == 4
              ? WorldLevel.elevated
              : WorldLevel.low,
          title: ordered
              ? 'EE. UU. evacúa a su personal de ${country.name}'
              : 'EE. UU.: ${level == 4 ? 'no viajar a' : 'replantearse viajar a'} ${country.name}',
          detail: [
            if (ordered) 'Ha ordenado salir al personal no esencial y a sus familias.',
            'Aviso de viaje de nivel $level de 4${why.isEmpty ? '' : ' por ${why.join(', ')}'}.',
          ].join(' '),
          place: country.name,
          point: country.center,
          url: url != null && url.startsWith('https://') ? url : null,
          at: at,
          country: country.code,
        ),
      );
    }
    return out;
  }

  static const _whyWords = {
    'armed conflict': 'conflicto armado',
    'terrorism': 'terrorismo',
    'unrest': 'disturbios',
    'crime': 'delincuencia',
    'kidnapping': 'secuestros',
    'wrongful detention': 'detenciones arbitrarias',
    'health care': 'sanidad limitada',
    'natural disaster': 'desastres naturales',
  };

  /// Motivos del aviso, de la primera frase ("due to … armed conflict and terrorism").
  static List<String> _reasons(String summary) {
    final first = summary.split(RegExp(r'</p>|\. ')).first.toLowerCase();
    return [
      for (final e in _whyWords.entries)
        if (first.contains(e.key)) e.value,
    ];
  }

  // ------------------------------------------------------------ cielo (EASA) --

  static final easaUri = Uri.parse('https://www.easa.europa.eu/en/domains/air-operations/czibs/feed.xml');

  /// Zonas que no son un país.
  static const _regions = {
    'persian gulf': (26.5, 52.0, 'el golfo Pérsico'),
    'gulf of oman': (24.5, 58.5, 'el golfo de Omán'),
    'middle east': (31.0, 40.0, 'Oriente Medio'),
    'black sea': (43.0, 34.0, 'el mar Negro'),
    'baltic': (57.0, 20.0, 'el Báltico'),
  };

  /// Boletines de zona de conflicto del último año (el más reciente, el de más peso).
  static List<WorldItem> parseEasa(String xml, DateTime now) {
    final out = <WorldItem>[];
    for (final m in RegExp(r'<item>([\s\S]*?)</item>').allMatches(xml)) {
      final e = m[1]!;
      final title = _unescape(RegExp(r'<title>([^<]*)</title>').firstMatch(e)?[1] ?? '').trim();
      final link = RegExp(r'<link>([^<]*)</link>').firstMatch(e)?[1]?.trim();
      final date = _rfc822(RegExp(r'<pubDate>([^<]*)</pubDate>').firstMatch(e)?[1] ?? '');
      if (title.isEmpty || link == null || date == null) continue;
      final age = now.difference(date);
      if (age > const Duration(days: 365)) continue;
      // "Airspace of the Russian Federation", "Iran and neighbouring airspace",
      // "Airspace of Egypt, North Sinai Governorate", "… – Tigray Region".
      final subject = title
          .replaceFirst(RegExp(r'^Airspace of (the )?', caseSensitive: false), '')
          .replaceFirst(RegExp(r' and neighbouring airspace$', caseSensitive: false), '')
          .split(RegExp(r' [–-] |, | \('))
          .first
          .trim();
      final country = Countries.byEnglishName(subject);
      final region = country == null
          ? _regions.entries.where((r) => subject.toLowerCase().contains(r.key)).firstOrNull?.value
          : null;
      final name = country?.name ?? region?.$3 ?? subject;
      out.add(
        WorldItem(
          id: 'easa:${link.split('/').last}',
          feed: 'easa',
          hazard: WorldHazard.unrest,
          level: age <= const Duration(days: 30) ? WorldLevel.high : WorldLevel.elevated,
          title: 'Espacio aéreo de riesgo: $name',
          detail:
              'La Agencia Europea de Seguridad Aérea avisa a las aerolíneas de un riesgo alto para '
              'la aviación civil por conflicto armado ($title).',
          place: name,
          point: country?.center ?? (region == null ? null : GeoPoint(region.$1, region.$2)),
          url: link.startsWith('https://') ? link : null,
          at: date,
          country: country?.code,
        ),
      );
    }
    return out;
  }

  // ----------------------------------------------------------- ciber (CISA) --

  static final kevUri = Uri.parse('https://www.cisa.gov/sites/default/files/feeds/known_exploited_vulnerabilities.json');

  static const kevIndicator = Indicator(
    id: 'cisa.kev_week',
    name: 'Fallos informáticos explotados añadidos en 7 días',
    layer: IntelLayer.infrastructure,
    unit: '',
    minChange: 4,
  );

  /// Cuántos fallos explotados se han añadido esta semana frente a las anteriores
  /// (la historia sale del propio catálogo, sin esperar días). Solo si se sale de lo normal.
  static ({WorldBaseline baseline, WorldItem? signal}) parseKev(Object? json, DateTime now) {
    final list = (json is Map ? json['vulnerabilities'] : null) as List? ?? const [];
    final added = [
      for (final v in list)
        if (v is Map) ?DateTime.tryParse('${v['dateAdded']}'),
    ];
    final points = <IndicatorPoint>[];
    // Ventanas de 7 días hacia atrás, una por día (60 días).
    for (var i = 60; i >= 0; i--) {
      final end = now.subtract(Duration(days: i));
      final n = added.where((d) => !d.isAfter(end) && end.difference(d) < const Duration(days: 7)).length;
      points.add(
        IndicatorPoint(indicatorId: kevIndicator.id, at: end, value: n.toDouble(), sourceId: 'kev', collectedAt: now),
      );
    }
    final b = Anomaly.evaluate(kevIndicator, points, points.last);
    final s = Anomaly.signal(kevIndicator, b, now);
    return (
      baseline: b,
      signal: s == null
          ? null
          : WorldItem(
              id: 'kev:week',
              feed: 'kev',
              hazard: WorldHazard.signal,
              level: s.level,
              title: 'Más ciberataques de lo normal: ${Anomaly.fmt(b.latest!)} fallos explotados nuevos en 7 días',
              detail:
                  '${s.detail} Suele anunciar campañas contra empresas y servicios: '
                  'ten copias de lo importante y algo de efectivo por si fallan los pagos.',
              url: 'https://www.cisa.gov/known-exploited-vulnerabilities-catalog',
              at: now,
              layer: IntelLayer.infrastructure,
              claim: Claim.signal,
              verification: Verification.provisional,
            ),
    );
  }

  // ------------------------------------------------------ miedo (Wikipedia) --

  /// Artículos que la gente lee cuando teme una guerra o una catástrofe.
  static const fearArticles = {
    'es': ['Refugio_antiaéreo', 'Yoduro_de_potasio', 'Guerra_nuclear', 'Tercera_Guerra_Mundial', 'Ley_marcial'],
    'en': ['Fallout_shelter', 'Potassium_iodide', 'Nuclear_warfare', 'World_War_III', 'Martial_law'],
  };

  static Uri wikiUri(String lang, String article, DateTime now) {
    String d(DateTime t) =>
        '${t.year}${t.month.toString().padLeft(2, '0')}${t.day.toString().padLeft(2, '0')}';
    final end = now.subtract(const Duration(days: 1));
    final start = end.subtract(const Duration(days: 62));
    return Uri.parse(
      'https://wikimedia.org/api/rest_v1/metrics/pageviews/per-article/$lang.wikipedia/all-access/user/'
      '${Uri.encodeComponent(article)}/daily/${d(start)}/${d(end)}',
    );
  }

  static Indicator fearIndicator(String lang) => Indicator(
    id: 'wiki.fear.$lang',
    name: lang == 'es' ? 'Lecturas de miedo en Wikipedia en español' : 'Lecturas de miedo en Wikipedia en inglés',
    layer: IntelLayer.social,
    unit: 'lecturas/día',
    // Unas decenas de lecturas más no son nada; el inglés mueve diez veces más.
    minChange: lang == 'es' ? 100 : 1000,
  );

  /// Suma por día de las lecturas de los artículos de un idioma.
  static Map<DateTime, int> parseWikiViews(Object? json) {
    final out = <DateTime, int>{};
    final items = (json is Map ? json['items'] : null) as List? ?? const [];
    for (final i in items.whereType<Map<dynamic, dynamic>>()) {
      final ts = '${i['timestamp']}';
      final views = i['views'];
      if (ts.length < 8 || views is! num) continue;
      final day = DateTime.utc(int.parse(ts.substring(0, 4)), int.parse(ts.substring(4, 6)), int.parse(ts.substring(6, 8)));
      out[day] = (out[day] ?? 0) + views.toInt();
    }
    return out;
  }

  /// El último día frente a los 60 anteriores. Un indicio, nunca un hecho.
  static ({WorldBaseline baseline, WorldItem? signal}) fearSignal(String lang, Map<DateTime, int> byDay, DateTime now) {
    final ind = fearIndicator(lang);
    final days = byDay.keys.toList()..sort();
    final points = [
      for (final d in days)
        IndicatorPoint(indicatorId: ind.id, at: d, value: byDay[d]!.toDouble(), sourceId: 'wiki', collectedAt: now),
    ];
    if (points.isEmpty) {
      return (
        baseline: WorldBaseline(indicatorId: ind.id, name: ind.name, unit: ind.unit, points: 0, needed: Anomaly.minPoints),
        signal: null,
      );
    }
    final b = Anomaly.evaluate(ind, points, points.last);
    final s = Anomaly.signal(ind, b, now);
    final words = (fearArticles[lang] ?? const []).map((a) => a.replaceAll('_', ' ').toLowerCase()).take(3).join(', ');
    return (
      baseline: b,
      signal: s == null
          ? null
          : WorldItem(
              id: 'wiki:fear:$lang',
              feed: 'wiki',
              hazard: WorldHazard.signal,
              level: s.level,
              title: 'Más gente de lo normal lee sobre $words…',
              detail:
                  '${Anomaly.fmt(b.latest!)} lecturas ayer; lo habitual es ${Anomaly.fmt(b.median!)}. '
                  'La gente suele informarse así antes de que algo llegue a las noticias, pero también tras '
                  'una película o un rumor: es un indicio, no un hecho.',
              at: now,
              layer: IntelLayer.social,
              claim: Claim.signal,
              verification: Verification.provisional,
            ),
    );
  }

  // ----------------------------------------------------------------- monedas --

  /// Tipos de referencia del BCE de los últimos 10 días (Frankfurter los sirve en JSON).
  static Uri fxUri(DateTime now) {
    final from = now.subtract(const Duration(days: 12));
    final d = '${from.year}-${from.month.toString().padLeft(2, '0')}-${from.day.toString().padLeft(2, '0')}';
    return Uri.parse('https://api.frankfurter.dev/v1/$d..?base=EUR');
  }

  /// País de cada moneda que publica el BCE (las de varios países, al de más peso).
  static const currencyCountry = {
    'USD': 'US', 'JPY': 'JP', 'BGN': 'BG', 'CZK': 'CZ', 'DKK': 'DK', 'GBP': 'GB', 'HUF': 'HU',
    'PLN': 'PL', 'RON': 'RO', 'SEK': 'SE', 'CHF': 'CH', 'ISK': 'IS', 'NOK': 'NO', 'TRY': 'TR',
    'AUD': 'AU', 'BRL': 'BR', 'CAD': 'CA', 'CNY': 'CN', 'HKD': 'HK', 'IDR': 'ID', 'ILS': 'IL',
    'INR': 'IN', 'KRW': 'KR', 'MXN': 'MX', 'MYR': 'MY', 'NZD': 'NZ', 'PHP': 'PH', 'SGD': 'SG',
    'THB': 'TH', 'ZAR': 'ZA',
  };

  /// Monedas que han perdido un 5 % o más frente al euro en los días de la serie.
  static List<WorldItem> parseFx(Object? json, DateTime now) {
    final rates = (json is Map ? json['rates'] : null) as Map? ?? const {};
    final days = rates.keys.map((k) => '$k').toList()..sort();
    if (days.length < 2) return const [];
    final first = rates[days.first] as Map? ?? const {};
    final last = rates[days.last] as Map? ?? const {};
    final at = DateTime.tryParse(days.last)?.toUtc() ?? now;
    final out = <WorldItem>[];
    for (final e in currencyCountry.entries) {
      final a = first[e.key], b = last[e.key];
      if (a is! num || b is! num || a <= 0) continue;
      // Más unidades por euro = la moneda vale menos.
      final drop = 1 - a / b;
      if (drop < 0.05) continue;
      final country = Countries.byCode(e.value);
      final pct = (drop * 100).round();
      out.add(
        WorldItem(
          id: 'fx:${e.key}',
          feed: 'fx',
          hazard: WorldHazard.other,
          level: drop >= 0.2
              ? WorldLevel.critical
              : drop >= 0.1
              ? WorldLevel.high
              : WorldLevel.elevated,
          title: 'Se hunde la moneda de ${country?.name ?? e.key}: −$pct % en ${days.length} días',
          detail:
              '${e.key} frente al euro, tipo de referencia del BCE. Las caídas fuertes suelen ir con '
              'inflación, falta de productos importados y gente sacando su dinero del país.',
          place: country?.name,
          point: country?.center,
          at: at,
          layer: IntelLayer.economy,
          country: country?.code,
        ),
      );
    }
    return out;
  }

  // ------------------------------------------------------ cortes de internet --

  /// Cortes de internet por país de las últimas 24 h (IODA, Georgia Tech: sondeo
  /// activo, rutas BGP y tráfico de fondo). Sin clave.
  static Uri iodaUri(DateTime now) {
    final until = now.millisecondsSinceEpoch ~/ 1000;
    return Uri.parse(
      'https://api.ioda.inetintel.cc.gatech.edu/v2/outages/summary'
      '?from=${until - 86400}&until=$until&entityType=country&limit=40',
    );
  }

  /// Puntuación de IODA a partir de la cual un corte cuenta (las de un país
  /// entero incomunicado van por millones; las de un proveedor, por miles).
  static const iodaElevated = 1e5;
  static const iodaHigh = 1e6;

  static List<WorldItem> parseIoda(Object? json, DateTime now) {
    final data = (json is Map ? json['data'] : null) as List? ?? const [];
    final out = <WorldItem>[];
    for (final d in data.whereType<Map<dynamic, dynamic>>()) {
      final score = ((d['scores'] as Map?)?['overall'] as num?)?.toDouble() ?? 0;
      final code = (d['entity'] as Map?)?['code'];
      if (score < iodaElevated || code is! String) continue;
      final country = Countries.byCode(code);
      if (country == null) continue;
      final events = (d['event_cnt'] as num?)?.toInt() ?? 1;
      out.add(
        WorldItem(
          id: 'ioda:${country.code}',
          feed: 'ioda',
          hazard: WorldHazard.other,
          level: score >= iodaHigh ? WorldLevel.high : WorldLevel.elevated,
          title: 'Se cae internet en ${country.name}',
          detail:
              '${events == 1 ? 'Un corte' : '$events cortes'} en las últimas 24 h, medidos desde fuera del país. '
              'Puede ser un apagón, un cable cortado o un corte ordenado por el gobierno: IODA no sabe cuál.',
          place: country.name,
          point: country.center,
          url: 'https://ioda.inetintel.cc.gatech.edu/country/${country.code}',
          at: now,
          layer: IntelLayer.infrastructure,
          verification: Verification.provisional,
          country: country.code,
        ),
      );
    }
    return out;
  }

  // --------------------------------------------------- mercados de predicción --

  static final polymarketUri = Uri.parse(
    'https://gamma-api.polymarket.com/events?closed=false&tag_slug=geopolitics&order=volume&ascending=false&limit=60',
  );

  static final _conflict = RegExp(
    r'\b(invade|invasion|military|strike|strikes|war|attack|clash|blockade|nuclear|ceasefire|missile|troops|annex)',
    caseSensitive: false,
  );

  /// Mercados sobre conflictos con dinero de verdad detrás: lo que dan por
  /// probable, o lo que se ha movido mucho en una semana. Previsión, no hecho.
  static List<WorldItem> parsePolymarket(Object? json, DateTime now) {
    final out = <WorldItem>[];
    for (final ev in (json is List ? json : const []).whereType<Map<dynamic, dynamic>>()) {
      for (final m in (ev['markets'] as List? ?? const []).whereType<Map<dynamic, dynamic>>()) {
        final q = '${m['question'] ?? ''}';
        if (m['closed'] == true || !_conflict.hasMatch(q)) continue;
        final price = _yesPrice(m['outcomePrices']);
        final volume = double.tryParse('${m['volume']}') ?? 0;
        final moved = (m['oneWeekPriceChange'] as num?)?.toDouble() ?? 0;
        if (price == null || volume < 1e6) continue;
        if (price < 0.25 && moved.abs() < 0.10) continue;
        final countries = Countries.mentionedIn(q);
        final main = countries.where((c) => c.code != 'US').firstOrNull ?? countries.firstOrNull;
        final pct = (price * 100).round();
        final change = (moved * 100).round();
        out.add(
          WorldItem(
            id: 'poly:${m['id'] ?? q.hashCode}',
            feed: 'poly',
            hazard: WorldHazard.unrest,
            level: price >= 0.5
                ? WorldLevel.high
                : price >= 0.25
                ? WorldLevel.elevated
                : WorldLevel.low,
            title: '«$q» $pct %${change == 0 ? '' : ' (${change > 0 ? '+' : ''}$change en 7 días)'}',
            detail:
                'Lo que paga la gente que apuesta dinero en Polymarket, no lo que dice una fuente oficial. '
                'Con poco dinero en juego puede equivocarse mucho.',
            place: main?.name,
            point: main?.center,
            url: ev['slug'] is String ? 'https://polymarket.com/event/${ev['slug']}' : null,
            at: now,
            layer: IntelLayer.geopolitics,
            claim: Claim.forecast,
            verification: Verification.unverified,
            country: main?.code,
          ),
        );
      }
    }
    return out;
  }

  /// `outcomePrices` llega como texto JSON: "[\"0.15\", \"0.85\"]" (Sí, No).
  static double? _yesPrice(Object? raw) {
    try {
      final l = raw is String ? jsonDecode(raw) : raw;
      if (l is List && l.isNotEmpty) return double.tryParse('${l.first}');
    } catch (_) {}
    return null;
  }

  // ------------------------------------------------------------------ comunes --

  static String _unescape(String s) => s
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');

  static const _months = {
    'Jan': 1, 'Feb': 2, 'Mar': 3, 'Apr': 4, 'May': 5, 'Jun': 6,
    'Jul': 7, 'Aug': 8, 'Sep': 9, 'Oct': 10, 'Nov': 11, 'Dec': 12,
  };

  /// "Wed, 30 Sep 2026 00:00:00 +0300" → UTC.
  static DateTime? _rfc822(String s) {
    final m = RegExp(r'(\d{1,2}) (\w{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2}) ([+-])(\d{2})(\d{2})').firstMatch(s);
    final month = m == null ? null : _months[m[2]];
    if (m == null || month == null) return null;
    final local = DateTime.utc(int.parse(m[3]!), month, int.parse(m[1]!), int.parse(m[4]!), int.parse(m[5]!), int.parse(m[6]!));
    final offset = Duration(hours: int.parse(m[8]!), minutes: int.parse(m[9]!));
    return m[7] == '+' ? local.subtract(offset) : local.add(offset);
  }
}
