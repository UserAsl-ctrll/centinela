import 'dart:math';

import '../../../core/events.dart';
import '../feeds.dart';

/// Temas de la vida diaria de tu país en la prensa local (GDELT).
class HomeTheme {
  const HomeTheme(this.id, this.label, this.terms, this.layer);
  final String id;
  final String label;

  /// Palabras en los idiomas del país, unidas con OR.
  final String terms;
  final IntelLayer layer;
}

/// Fuentes de tu país: qué se discute en su prensa (pensiones, huelgas,
/// migración, seguridad, coste de la vida, energía, leyes europeas) y sus
/// estadísticas oficiales (inflación y paro, de Eurostat). Sin claves.
abstract final class HomeSources {
  /// Bélgica: francés, neerlandés e inglés.
  static const themes = {
    'BE': [
      HomeTheme('pensions', 'pensiones', '(pension OR pensions OR pensioen OR retraite)', IntelLayer.economy),
      HomeTheme('strikes', 'huelgas y protestas', '(grève OR staking OR strike OR manifestation OR betoging)', IntelLayer.social),
      HomeTheme(
        'unrest',
        'altercados y disturbios',
        '(émeutes OR rellen OR affrontements OR "canon à eau" OR waterkanon OR lacrymogène OR traangas OR casseurs)',
        IntelLayer.social,
      ),
      HomeTheme('migration', 'migración y asilo', '(asile OR asiel OR asylum OR migrants OR migratie OR Fedasil)', IntelLayer.social),
      HomeTheme('security', 'terrorismo y amenaza', '(terrorisme OR terrorism OR OCAM OR attentat OR aanslag)', IntelLayer.security),
      HomeTheme('cost', 'coste de la vida', '(inflation OR inflatie OR koopkracht OR indexation OR indexering)', IntelLayer.economy),
      HomeTheme('energy', 'energía y facturas', '(électricité OR elektriciteit OR énergie OR energie OR gasprijs)', IntelLayer.energy),
      HomeTheme('pharma', 'medicamentos y escasez', '("pénurie de médicaments" OR geneesmiddelentekort OR "medicine shortage" OR médicaments OR geneesmiddelen)', IntelLayer.social),
      HomeTheme('epidemic', 'gripe y epidemias', '(grippe OR griep OR épidémie OR epidemie OR RSV OR VRS OR Sciensano)', IntelLayer.social),
      HomeTheme('food', 'alimentos y su precio', '("prix alimentaires" OR voedselprijzen OR "food prices" OR alimentation OR voeding)', IntelLayer.economy),
      HomeTheme(
        'eulaw',
        'leyes europeas',
        '("Parlement européen" OR "Europees Parlement" OR "European Parliament" OR directive OR richtlijn)',
        IntelLayer.geopolitics,
      ),
    ],
  };

  /// Nombre del país en la consulta de GDELT (`sourcecountry:`).
  static const gdeltCountry = {'BE': 'belgium'};

  static String _query(String home, HomeTheme t) => '${t.terms} sourcecountry:${gdeltCountry[home]}';

  /// Volumen diario del tema (porcentaje de la prensa del país) en 3 meses.
  static Uri themeUri(String home, HomeTheme t) => Uri.parse(
    'https://api.gdeltproject.org/api/v2/doc/doc?query=${Uri.encodeQueryComponent(_query(home, t))}'
    '&mode=TimelineVol&timespan=3months&format=json',
  );

  /// Los artículos más relevantes de los últimos 3 días (las fuentes).
  static Uri articlesUri(String home, HomeTheme t) => Uri.parse(
    'https://api.gdeltproject.org/api/v2/doc/doc?query=${Uri.encodeQueryComponent(_query(home, t))}'
    '&mode=ArtList&maxrecords=5&timespan=3d&sort=HybridRel&format=json',
  );

  /// Página para personas con la lista de artículos.
  static String articlesPage(String home, HomeTheme t) =>
      'https://api.gdeltproject.org/api/v2/doc/doc?query=${Uri.encodeQueryComponent(_query(home, t))}'
      '&mode=ArtList&timespan=3d&sort=HybridRel&format=html';

  /// Serie diaria (media del día) de una respuesta TimelineVol.
  static Map<DateTime, double> parseDaily(Object? json) {
    final series = (json is Map ? json['timeline'] : null) as List? ?? const [];
    if (series.isEmpty) return const {};
    final sums = <DateTime, (double, int)>{};
    for (final d in ((series.first as Map?)?['data'] as List? ?? const [])) {
      if (d is! Map) continue;
      final s = '${d['date']}';
      final v = d['value'];
      if (s.length < 8 || v is! num) continue;
      final day = DateTime.utc(int.parse(s.substring(0, 4)), int.parse(s.substring(4, 6)), int.parse(s.substring(6, 8)));
      final had = sums[day] ?? (0.0, 0);
      sums[day] = (had.$1 + v.toDouble(), had.$2 + 1);
    }
    return {for (final e in sums.entries) e.key: e.value.$1 / e.value.$2};
  }

  /// ¿Se dispara el tema? Media de los últimos 3 días completos frente a la
  /// mediana de antes (escala robusta). Null = normal o sin datos.
  static ({double ratio, double z})? spike(Map<DateTime, double> daily, DateTime now) {
    final today = DateTime.utc(now.year, now.month, now.day);
    final days = daily.keys.where((d) => d.isBefore(today)).toList()..sort();
    if (days.length < 33) return null;
    final recent = days.sublist(days.length - 3).map((d) => daily[d]!).toList();
    final base = days.sublist(0, days.length - 3).map((d) => daily[d]!).toList()..sort();
    final med = base[base.length ~/ 2];
    final dev = [for (final v in base) (v - med).abs()]..sort();
    final scale = max(1.4826 * dev[dev.length ~/ 2], med * 0.1);
    if (scale <= 0 || med <= 0) return null;
    final mean = recent.reduce((a, b) => a + b) / recent.length;
    return (ratio: mean / med, z: (mean - med) / scale);
  }

  static WorldItem? themeItem(
    String home,
    String homeName,
    HomeTheme t,
    Map<DateTime, double> daily,
    List<WorldHeadline> articles,
    DateTime now,
  ) {
    final s = spike(daily, now);
    if (s == null || s.z < 3 || s.ratio < 1.5) return null;
    final x = s.ratio.toStringAsFixed(1).replaceAll('.', ',');
    return WorldItem(
      id: 'home:$home:${t.id}',
      feed: 'home',
      hazard: WorldHazard.signal,
      level: s.z >= 6 ? WorldLevel.high : WorldLevel.elevated,
      title: 'La prensa de $homeName habla de ${t.label} ×$x de lo normal',
      detail:
          'Media de los últimos 3 días frente a lo normal de los 3 meses anteriores (GDELT, prensa del país en '
          'sus idiomas). Un pico así suele ir antes de decisiones, huelgas o cambios: mira los artículos.',
      at: now,
      url: articlesPage(home, t),
      layer: t.layer,
      verification: Verification.unverified,
      claim: Claim.signal,
      country: home,
      refs: [
        for (final a in articles) SourceRef(name: a.domain ?? 'Prensa', url: a.url, at: a.at),
      ],
    );
  }

  static List<WorldHeadline> parseArticles(Object? json) => Feeds.parseGdeltHeadlines(json);

  // ------------------------------------------------------------ Eurostat --

  /// Eurostat (oficial, sin clave): inflación interanual (IPCA) y paro mensual.
  static Uri hicpUri(String home) => Uri.parse(
    'https://ec.europa.eu/eurostat/api/dissemination/statistics/1.0/data/prc_hicp_manr'
    '?geo=$home&coicop=CP00&lastTimePeriod=13&format=JSON&lang=EN',
  );

  static Uri unempUri(String home) => Uri.parse(
    'https://ec.europa.eu/eurostat/api/dissemination/statistics/1.0/data/une_rt_m'
    '?geo=$home&s_adj=SA&age=TOTAL&sex=T&unit=PC_ACT&lastTimePeriod=13&format=JSON&lang=EN',
  );

  static Uri asylumUri(String home) => Uri.parse(
    'https://ec.europa.eu/eurostat/api/dissemination/statistics/1.0/data/migr_asyappctzm'
    '?geo=$home&citizen=TOTAL&sex=T&age=TOTAL&applicant=FRST&unit=PER&lastTimePeriod=24&format=JSON&lang=EN',
  );

  static Uri populationUri(String home) => Uri.parse(
    'https://ec.europa.eu/eurostat/api/dissemination/statistics/1.0/data/demo_gind'
    '?geo=$home&indic_de=JAN&lastTimePeriod=11&format=JSON&lang=EN',
  );

  static Uri oldAgeUri(String home) => Uri.parse(
    'https://ec.europa.eu/eurostat/api/dissemination/statistics/1.0/data/demo_pjanind'
    '?geo=$home&indic_de=OLDDEP1&lastTimePeriod=11&format=JSON&lang=EN',
  );

  static const eurostatPage = {
    'asylum': 'https://ec.europa.eu/eurostat/databrowser/view/migr_asyappctzm/default/table',
    'population': 'https://ec.europa.eu/eurostat/databrowser/view/demo_gind/default/table',
    'oldage': 'https://ec.europa.eu/eurostat/databrowser/view/demo_pjanind/default/table',
    'hicp': 'https://ec.europa.eu/eurostat/databrowser/view/prc_hicp_manr/default/table',
    'unemp': 'https://ec.europa.eu/eurostat/databrowser/view/une_rt_m/default/table',
  };

  /// Serie temporal de una respuesta JSON-stat 2.0 con un solo valor por mes
  /// (el resto de dimensiones filtradas a uno). Mes "2026-10" → valor.
  static Map<String, double> parseJsonStat(Object? json) {
    if (json is! Map) return const {};
    final ids = (json['id'] as List?)?.map((e) => '$e').toList() ?? const <String>[];
    final sizes = (json['size'] as List?)?.whereType<num>().map((e) => e.toInt()).toList() ?? const <int>[];
    final t = ids.indexOf('time');
    if (t < 0 || sizes.length != ids.length) return const {};
    var stride = 1;
    for (var i = t + 1; i < sizes.length; i++) {
      stride *= sizes[i];
    }
    final index = ((json['dimension'] as Map?)?['time'] as Map?)?['category']?['index'];
    if (index is! Map) return const {};
    final values = json['value'];
    double? at(int k) {
      final v = values is Map ? values['$k'] : (values is List && k < values.length ? values[k] : null);
      return v is num ? v.toDouble() : null;
    }

    final out = <String, double>{};
    for (final e in index.entries) {
      final pos = e.value;
      if (pos is! int) continue;
      final v = at(pos * stride);
      if (v != null) out['${e.key}'] = v;
    }
    return out;
  }

  static String _monthName(String ym) {
    const m = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
    final p = ym.split('-');
    final i = p.length == 2 ? int.tryParse(p[1]) : null;
    return i == null || i < 1 || i > 12 ? ym : '${m[i - 1]} de ${p[0]}';
  }

  /// Señal si la inflación es alta (≥ 4 %) o sube rápido (≥ 1 punto en 3 meses).
  static WorldItem? hicpItem(String home, String homeName, Map<String, double> series, DateTime now) {
    final months = series.keys.toList()..sort();
    if (months.length < 4) return null;
    final last = series[months.last]!;
    final before = series[months[months.length - 4]]!;
    final rise = last - before;
    if (last < 4 && rise < 1) return null;
    final v = last.toStringAsFixed(1).replaceAll('.', ',');
    return WorldItem(
      id: 'eurostat:$home:hicp',
      feed: 'eurostat',
      hazard: WorldHazard.signal,
      level: last >= 6 || rise >= 2 ? WorldLevel.high : WorldLevel.elevated,
      title: 'Inflación en $homeName: $v % (${_monthName(months.last)})',
      detail:
          'Índice armonizado de precios, variación interanual. Hace tres meses: '
          '${before.toStringAsFixed(1).replaceAll('.', ',')} %.',
      at: now,
      url: eurostatPage['hicp'],
      layer: IntelLayer.economy,
      claim: Claim.fact,
      country: home,
    );
  }

  /// Señal si el paro sube medio punto o más en 3 meses.
  static WorldItem? unempItem(String home, String homeName, Map<String, double> series, DateTime now) {
    final months = series.keys.toList()..sort();
    if (months.length < 4) return null;
    final last = series[months.last]!;
    final before = series[months[months.length - 4]]!;
    if (last - before < 0.5) return null;
    final v = last.toStringAsFixed(1).replaceAll('.', ',');
    return WorldItem(
      id: 'eurostat:$home:unemp',
      feed: 'eurostat',
      hazard: WorldHazard.signal,
      level: last - before >= 1 ? WorldLevel.high : WorldLevel.elevated,
      title: 'Sube el paro en $homeName: $v % (${_monthName(months.last)})',
      detail:
          'Tasa de paro desestacionalizada. Hace tres meses: '
          '${before.toStringAsFixed(1).replaceAll('.', ',')} %.',
      at: now,
      url: eurostatPage['unemp'],
      layer: IntelLayer.economy,
      claim: Claim.fact,
      country: home,
    );
  }
}

/// Tendencias lentas y asilo (Eurostat).
abstract final class SlowSources {
  /// Peticiones de asilo de los últimos 3 meses frente a los mismos meses de
  /// hace un año: +30 % o más es señal.
  static WorldItem? asylumItem(String home, String homeName, Map<String, double> series, DateTime now) {
    final months = series.keys.toList()..sort();
    if (months.length < 15) return null;
    double sum(int from, int to) => [for (var i = from; i < to; i++) series[months[i]]!].fold(0.0, (a, b) => a + b);
    final n = months.length;
    final recent = sum(n - 3, n);
    final year = sum(n - 15, n - 12);
    if (year <= 0) return null;
    final change = recent / year - 1;
    if (change < 0.3) return null;
    return WorldItem(
      id: 'eurostat:$home:asylum',
      feed: 'eurostat',
      hazard: WorldHazard.signal,
      level: change >= 0.6 ? WorldLevel.high : WorldLevel.elevated,
      title: 'Más peticiones de asilo en $homeName: +${(change * 100).round()} % en 3 meses',
      detail:
          'Primeras peticiones de los últimos 3 meses (${recent.round()}) frente a los mismos meses de hace un año '
          '(${year.round()}). Fuente: Eurostat.',
      at: now,
      url: HomeSources.eurostatPage['asylum'],
      layer: IntelLayer.social,
      country: home,
    );
  }

  /// Último valor frente al primero de la serie (años o meses).
  static SlowTrend? trend(
    String id,
    String label,
    String unit,
    String page,
    Map<String, double> series, {
    bool sumYear = false,
  }) {
    final keys = series.keys.toList()..sort();
    if (keys.length < 2) return null;
    if (sumYear) {
      // Suma de los últimos 12 meses frente a los 12 anteriores.
      if (keys.length < 24) return null;
      double sum(int from, int to) => [for (var i = from; i < to; i++) series[keys[i]]!].fold(0.0, (a, b) => a + b);
      final n = keys.length;
      return SlowTrend(
        id: id,
        label: label,
        value: sum(n - 12, n),
        unit: unit,
        period: '12 meses hasta ${keys.last}',
        before: sum(n - 24, n - 12),
        beforePeriod: '12 meses anteriores',
        source: SourceRef(name: 'Eurostat', url: page),
      );
    }
    return SlowTrend(
      id: id,
      label: label,
      value: series[keys.last]!,
      unit: unit,
      period: keys.last,
      before: series[keys.first],
      beforePeriod: keys.first,
      source: SourceRef(name: 'Eurostat', url: page),
    );
  }
}
