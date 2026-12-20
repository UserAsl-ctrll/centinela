import 'dart:math';

import '../../core/countries.dart';
import '../../core/events.dart';
import '../../core/warning.dart';
import 'engine/series.dart';
import 'foresight.dart';

typedef WarnArticle = ({String title, String url});

/// Qué se busca en la prensa mundial (GDELT, en inglés: la que más cubre)
/// para cada dimensión que no tiene un dato directo. Frases concretas, no
/// palabras sueltas: "recalls ambassador" dice más que "tension".
abstract final class WarningQueries {
  static const byDim = <WarningDim, String>{
    WarningDim.diplomatic:
        '("expels ambassador" OR "recalls ambassador" OR ultimatum OR "severs diplomatic" OR "talks collapse" OR "embassy evacuation")',
    WarningDim.military:
        '(mobilization OR reservists OR conscription OR "troop buildup" OR "military drills" OR "massing troops")',
    WarningDim.social: '("panic buying" OR hoarding OR "fuel shortage" OR "bank run" OR "stockpiling food")',
    WarningDim.information: '(propaganda OR "false flag" OR provocation OR "staged attack" OR disinformation)',
    WarningDim.legal: '("martial law" OR "state of emergency" OR "emergency powers" OR curfew OR "media blackout")',
    WarningDim.logistics:
        '("ammunition production" OR "field hospitals" OR "blood donations" OR "fuel reserves" OR "military logistics")',
    WarningDim.alliances: '("defense pact" OR "mutual defense" OR "military alliance" OR "security guarantee" OR "arms deal")',
    WarningDim.internal: '(crackdown OR "mass arrests" OR coup OR "political prisoners" OR "internet shutdown")',
  };

  static Uri uri(WarningDim d) => Uri.parse(
    'https://api.gdeltproject.org/api/v2/doc/doc?query='
    '${Uri.encodeQueryComponent('${byDim[d]} sourcelang:english')}'
    '&mode=ArtList&maxrecords=250&timespan=7d&sort=DateDesc&format=json',
  );

  /// Los titulares dicen más "Russian troops" que "Russia": gentilicios de
  /// los países que más salen en estas noticias.
  static const demonyms = <String, String>{
    'russian': 'RU', 'ukrainian': 'UA', 'iranian': 'IR', 'israeli': 'IL', 'chinese': 'CN', 'taiwanese': 'TW',
    'american': 'US', 'british': 'GB', 'french': 'FR', 'german': 'DE', 'polish': 'PL', 'belarusian': 'BY',
    'syrian': 'SY', 'lebanese': 'LB', 'iraqi': 'IQ', 'turkish': 'TR', 'pakistani': 'PK', 'indian': 'IN',
    'venezuelan': 'VE', 'serbian': 'RS', 'georgian': 'GE', 'armenian': 'AM', 'azerbaijani': 'AZ',
    'sudanese': 'SD', 'ethiopian': 'ET', 'eritrean': 'ER', 'somali': 'SO', 'yemeni': 'YE', 'saudi': 'SA',
    'egyptian': 'EG', 'libyan': 'LY', 'malian': 'ML', 'nigerian': 'NG', 'congolese': 'CD', 'rwandan': 'RW',
    'afghan': 'AF', 'japanese': 'JP', 'korean': 'KR', 'filipino': 'PH', 'philippine': 'PH', 'vietnamese': 'VN',
    'mexican': 'MX', 'colombian': 'CO', 'moldovan': 'MD', 'lithuanian': 'LT', 'latvian': 'LV', 'estonian': 'EE',
    'finnish': 'FI', 'belgian': 'BE', 'spanish': 'ES', 'italian': 'IT', 'greek': 'GR', 'kosovar': 'XK',
  };

  /// Países que nombra un titular (por nombre o gentilicio), sin repetir.
  /// "North Korean" va a Corea del Norte, no a la del Sur.
  static Set<String> countriesIn(String title) {
    final out = {for (final c in Countries.mentionedIn(title)) c.code};
    final t = ' ${title.toLowerCase().replaceAll(RegExp(r"[^a-z ]"), ' ')} ';
    for (final e in demonyms.entries) {
      if (t.contains(' ${e.key} ') || t.contains(' ${e.key}s ')) out.add(e.value);
    }
    if (t.contains(' north korean')) {
      out
        ..add('KP')
        ..remove(t.contains(' south korea') ? '' : 'KR');
    }
    return out;
  }

  /// Noticias de la semana por país (el que nombra el titular).
  static Map<String, List<WarnArticle>> mentions(Object? json) {
    final out = <String, List<WarnArticle>>{};
    final arts = json is Map ? json['articles'] : null;
    if (arts is! List) return out;
    final seen = <String>{};
    for (final a in arts) {
      if (a is! Map) continue;
      final title = '${a['title'] ?? ''}'.trim();
      final url = '${a['url'] ?? ''}';
      if (title.isEmpty || !seen.add(title.toLowerCase())) continue; // la misma noticia en 20 medios cuenta una
      for (final cc in countriesIn(title)) {
        (out[cc] ??= []).add((title: title, url: url));
      }
    }
    return out;
  }
}

/// El segundo modelo: VIEWS (Uppsala y PRIO), pronóstico mensual de
/// conflicto armado por país, medido y publicado (CC BY-SA 4.0).
abstract final class ViewsSource {
  static const page = 'https://viewsforecasting.org';
  static const models = ['fatalities004', 'fatalities003'];

  /// Ediciones a probar, de la más nueva a la más vieja: se nombran por el
  /// último mes con datos y salen unas semanas después.
  static List<({String run, int year, int month})> candidates(DateTime now) => [
    for (var back = 1; back <= 4; back++)
      for (final m in models)
        if (DateTime.utc(now.year, now.month - back) case final d)
          (
            run: '${m}_${d.year}_${d.month.toString().padLeft(2, '0')}_t01',
            year: DateTime.utc(d.year, d.month + 1).year,
            month: DateTime.utc(d.year, d.month + 1).month,
          ),
  ];

  static Uri uri(String run, int year, int month) {
    final mm = month.toString().padLeft(2, '0');
    return Uri.parse(
      'https://api.viewsforecasting.org/$run/cm/sb?date_start=$year-$mm-01&date_end=$year-$mm-28&pagesize=300',
    );
  }

  static String? nextPage(Object? json) => json is Map && json['next_page'] is String && (json['next_page'] as String).isNotEmpty
      ? json['next_page'] as String
      : null;

  /// Por país (ISO2): probabilidad y muertes previstas.
  static Map<String, ViewsForecast> parse(Object? json) {
    final rows = json is Map ? json['data'] : null;
    if (rows is! List) return const {};
    final out = <String, ViewsForecast>{};
    for (final r in rows) {
      if (r is! Map || r['main_dich'] is! num) continue;
      final name = '${r['name'] ?? ''}';
      final c = Countries.byEnglishName(name) ?? Countries.byEnglishName(name.split('(').first.trim());
      if (c == null) continue;
      out[c.code] = ViewsForecast(
        probability: (r['main_dich'] as num).toDouble(),
        fatalities: (r['main_mean'] as num?)?.toDouble() ?? 0,
        year: (r['year'] as num?)?.toInt() ?? 0,
        month: (r['month'] as num?)?.toInt() ?? 0,
      );
    }
    return out;
  }
}

/// Junta todo en el tablero.
abstract final class Warning {
  /// Noticias mínimas en la semana para que una dimensión cuente.
  static const minArticles = 4;

  /// Sin historia aún (primeros días): hace falta más.
  static const firstDays = 8;

  static const maxCountries = 40;

  /// De cada señal del vigía, a qué dimensión pertenece.
  static WarningDim? dimOf(SignalKind k) => switch (k) {
    SignalKind.evacuation || SignalKind.travelBan => WarningDim.diplomatic,
    SignalKind.airspace || SignalKind.militaryAir => WarningDim.military,
    SignalKind.currency => WarningDim.economic,
    SignalKind.blackout => WarningDim.internal,
    SignalKind.shipping => WarningDim.logistics,
    _ => null,
  };

  static String seriesId(WarningDim d, String cc) => 'iw:${d.name}:$cc';

  /// Lo normal de las 4 semanas anteriores (mediana), si hay al menos 7 días.
  static double? baseline(SeriesBook book, WarningDim d, String cc, DateTime now) {
    final today = SeriesBook.dayOf(now);
    final v = book.aligned(seriesId(d, cc), today - 28, today - 1).whereType<double>().toList()..sort();
    if (v.length < 7) return null;
    return max(1.0, v[v.length ~/ 2]);
  }

  /// Guarda el recuento de hoy de cada dimensión y país (para la línea base).
  static void record(SeriesBook book, WarningDim d, Map<String, List<WarnArticle>> byCountry, DateTime now) {
    for (final e in byCountry.entries) {
      book.put(
        SeriesMeta(id: seriesId(d, e.key), label: 'Noticias: ${d.label}', feed: 'warn', country: e.key),
        now,
        e.value.length.toDouble(),
        keepMax: true,
      );
    }
  }

  static WarningIndicator? fromPress(WarningDim d, List<WarnArticle> arts, double? base) {
    final n = arts.length;
    if (n < minArticles) return null;
    if (base == null ? n < firstDays : n < 2 * base) return null;
    final strong = base == null ? n >= 20 : n >= 4 * base;
    return WarningIndicator(
      dim: d,
      label: '$n noticias esta semana${base == null ? '' : ' (lo normal, ~${base.round()})'}',
      detail: arts.first.title,
      url: arts.first.url,
      strong: strong,
    );
  }

  static WarningBoard assess({
    required DateTime now,
    required List<WorldItem> items,
    required List<WorldHypothesisSet> sets,
    required Map<WarningDim, Map<String, List<WarnArticle>>> press,
    required SeriesBook book,
    List<CycleCountry> cycle = const [],
    Map<String, ViewsForecast> views = const {},
    Map<String, Map<WarningDim, DateTime>> seen = const {},
    String? viewsRun,
    Map<String, WarningIndicator> extra = const {},
    String source = 'osint',
  }) {
    final byCountry = <String, List<WarningIndicator>>{};
    void add(String cc, WarningIndicator i) => (byCountry[cc] ??= []).add(i);

    // Hechos del vigía.
    for (final i in items) {
      final k = Foresight.kindOf(i);
      final d = k == null ? null : dimOf(k);
      final cc = i.country;
      if (d == null || cc == null) continue;
      add(
        cc,
        WarningIndicator(
          dim: d,
          label: i.title,
          detail: i.detail,
          url: i.url,
          strong: k == SignalKind.evacuation || k == SignalKind.militaryAir || k == SignalKind.airspace,
        ),
      );
    }
    // Hechos por delante de la prensa: así se preparan las sorpresas.
    for (final s in sets) {
      if (s.reading == PressReading.silence) {
        add(
          s.country,
          const WarningIndicator(
            dim: WarningDim.information,
            label: 'Los hechos van por delante de la prensa',
            detail: 'Varias acciones y casi nadie habla de ellas.',
          ),
        );
      }
    }
    // Prensa mundial por dimensión, frente a lo normal de cada país.
    for (final MapEntry(key: d, value: countries) in press.entries) {
      for (final MapEntry(key: cc, value: arts) in countries.entries) {
        if (fromPress(d, arts, baseline(book, d, cc, now)) case final i?) add(cc, i);
      }
    }
    // Desgaste largo (deuda, déficit, peso en el mundo…).
    for (final c in cycle) {
      if (c.stress >= 3) {
        add(
          c.code,
          WarningIndicator(
            dim: WarningDim.economic,
            label: 'Desgaste largo: ${c.stress} de ${c.checks.length} indicadores en tensión',
            detail: c.checks.where((x) => x.stressed).map((x) => x.label).join(', '),
          ),
        );
      }
    }
    // Lo que llega de otros sensores (luces de noche…).
    for (final MapEntry(key: cc, value: i) in extra.entries) {
      add(cc, i);
    }
    // La estructura, según VIEWS.
    for (final MapEntry(key: cc, value: v) in views.entries) {
      if (v.probability >= 0.5) {
        add(
          cc,
          WarningIndicator(
            dim: WarningDim.structural,
            label: 'VIEWS: ${(v.probability * 100).round()} % de conflicto armado en ${_month(v.month)}',
            detail: '~${v.fatalities.round()} muertes previstas en el mes (modelo, no recuento).',
            url: ViewsSource.page,
            strong: v.probability >= 0.9,
          ),
        );
      }
    }

    final out = [
      for (final MapEntry(key: cc, value: list) in byCountry.entries)
        WarningCountry(
          code: cc,
          name: Countries.byCode(cc)?.name ?? cc,
          indicators: list,
          views: views[cc],
          firstSeen: seen[cc] ?? const {},
        ),
    ]..sort((a, b) {
        final l = b.level.index - a.level.index;
        if (l != 0) return l;
        final n = b.dims.length - a.dims.length;
        if (n != 0) return n;
        return (b.views?.probability ?? 0).compareTo(a.views?.probability ?? 0);
      });
    return WarningBoard(source: source, at: now, countries: out.take(maxCountries).toList(), viewsRun: viewsRun);
  }

  /// Actualiza cuándo se encendió cada dimensión de cada país; las que se
  /// apagan se olvidan.
  static Map<String, Map<WarningDim, DateTime>> updateSeen(
    Map<String, Map<WarningDim, DateTime>> before,
    WarningBoard board,
    DateTime now,
  ) => {
    for (final c in board.countries)
      c.code: {for (final d in c.dims) d: before[c.code]?[d] ?? now},
  };

  static String _month(int m) =>
      const ['', 'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'][m < 0 || m > 12 ? 0 : m];
}
