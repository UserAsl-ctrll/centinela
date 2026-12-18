import 'dart:math';

import '../../core/countries.dart';
import '../../core/events.dart';

/// Lo que se mueve en semanas o meses y le importa a cualquier familia:
/// brotes de enfermedades (OMS), precio mundial de los alimentos (FAO) y la
/// tendencia de los ciberataques (CISA). Sin claves.

// ----------------------------------------------------------------- brotes --

abstract final class Outbreaks {
  static final uri = Uri.parse(
    'https://www.who.int/api/news/diseaseoutbreaknews'
    '?\$orderby=${Uri.encodeQueryComponent('PublicationDateAndTime desc')}&\$top=30',
  );

  static const page = 'https://www.who.int/emergencies/disease-outbreak-news';

  /// Enfermedades que, por gravedad o por ser nuevas, merecen nivel alto.
  static final _severe = RegExp(
    r'ebola|marburg|nipah|mers|avian influenza|h5n|h7n|novel|unknown|plague|smallpox|mpox.*clade i\b|sudan virus|lassa|crimean',
    caseSensitive: false,
  );

  /// Avisos de la OMS de los últimos [days] días.
  static List<WorldItem> parse(Object? json, DateTime now, {int days = 45}) {
    final list = (json is Map ? json['value'] : null) as List? ?? const [];
    final out = <WorldItem>[];
    for (final d in list.whereType<Map<dynamic, dynamic>>()) {
      final title = '${d['Title'] ?? d['TitleSuffix'] ?? ''}'.trim();
      final at = DateTime.tryParse('${d['PublicationDateAndTime'] ?? d['PublicationDate']}')?.toUtc();
      final slug = d['UrlName'];
      if (title.isEmpty || at == null || now.difference(at).inDays > days) continue;
      // "Marburg virus disease - Ethiopia": el país va al final.
      final parts = title.split(RegExp(r'\s[-–—]\s'));
      final where = parts.length > 1 ? parts.last.trim() : '';
      final country = Countries.byEnglishName(where);
      final severe = _severe.hasMatch(title);
      final recent = now.difference(at).inDays <= 14;
      out.add(
        WorldItem(
          id: 'who:${slug ?? title.hashCode}',
          feed: 'who',
          hazard: WorldHazard.other,
          level: severe && recent
              ? WorldLevel.high
              : severe || recent
              ? WorldLevel.elevated
              : WorldLevel.low,
          title: 'Brote: $title',
          detail:
              'Aviso oficial de la OMS (Disease Outbreak News): un brote confirmado o posible de importancia '
              'internacional. Lee el aviso para saber riesgo, transmisión y recomendaciones.',
          place: country?.name ?? (where.isEmpty ? null : where),
          point: country?.center,
          at: at,
          url: slug is String ? '$page/item/$slug' : page,
          layer: IntelLayer.social,
          country: country?.code,
        ),
      );
    }
    return out;
  }
}

// ---------------------------------------------------- virus respiratorios --

/// Gripe, VRS y covid en tu país: consultas al médico por síntomas de gripe
/// (ILI) por cada 100.000 habitantes, de la red de médicos centinela que cada
/// país manda al ECDC (ERVISS; en Bélgica, Sciensano). Las epidemias de cada
/// invierno nunca salen en los avisos de la OMS, que solo trae brotes de
/// importancia internacional: por eso hace falta esta fuente. Semanal, con una
/// o dos semanas de retraso. Sin claves.
abstract final class Respiratory {
  static final uri = Uri.parse(
    'https://raw.githubusercontent.com/EU-ECDC/Respiratory_viruses_weekly_data/main/data/ILIARIRates.csv',
  );
  static const page = 'https://erviss.org';

  /// Autoridad sanitaria de cada país, para leer su boletín.
  static const authority = {
    'BE': (name: 'Sciensano', url: 'https://www.sciensano.be'),
  };

  /// Semana ISO ("2026-W49") → su lunes (UTC).
  static DateTime? monday(String yearWeek) {
    final m = RegExp(r'^(\d{4})-W(\d{1,2})$').firstMatch(yearWeek.trim());
    if (m == null) return null;
    final y = int.parse(m.group(1)!), w = int.parse(m.group(2)!);
    final jan4 = DateTime.utc(y, 1, 4);
    return jan4.subtract(Duration(days: jan4.weekday - 1)).add(Duration(days: 7 * (w - 1)));
  }

  /// Consultas por síntomas de gripe (todas las edades) del país, por semana.
  static Map<String, double> parseCsv(String csv, String countryName) {
    final out = <String, double>{};
    for (final line in csv.split(RegExp(r'\r?\n'))) {
      final c = line.split(',');
      if (c.length < 6 || c[1] != countryName || c[3] != 'ILIconsultationrate' || c[4] != 'total') continue;
      final v = double.tryParse(c[5]);
      if (v != null && monday(c[2]) != null) out[c[2]] = v;
    }
    return out;
  }

  static int _week(String yw) => int.parse(yw.split('-W').last);
  static int _season(String yw) {
    final y = int.parse(yw.substring(0, 4));
    return _week(yw) >= 40 ? y : y - 1;
  }

  /// Misma semana en temporadas anteriores.
  static List<double> _sameWeekBefore(Map<String, double> s, String latest) {
    final w = _week(latest), season = _season(latest);
    final out = <double>[];
    for (var past = season - 1; past >= season - 8; past--) {
      final y = w >= 40 ? past : past + 1;
      final v = s['$y-W${w.toString().padLeft(2, '0')}'];
      if (v != null) out.add(v);
    }
    return out;
  }

  static double _median(List<double> xs) {
    final l = [...xs]..sort();
    final n = l.length;
    return n.isOdd ? l[n ~/ 2] : (l[n ~/ 2 - 1] + l[n ~/ 2]) / 2;
  }

  /// Lo que se compara: última semana, lo normal esa semana y hace dos semanas.
  static ({String week, double value, double normal, double highest, double? twoWeeksAgo})? _read(
    Map<String, double> s,
    DateTime now,
  ) {
    if (s.isEmpty) return null;
    final weeks = s.keys.toList()..sort((a, b) => monday(a)!.compareTo(monday(b)!));
    final latest = weeks.last;
    if (now.difference(monday(latest)!).inDays > 35) return null;
    final before = _sameWeekBefore(s, latest);
    if (before.length < 2) return null;
    final ago = monday(latest)!.subtract(const Duration(days: 14));
    double? two;
    for (final k in weeks) {
      if (monday(k) == ago) two = s[k];
    }
    return (
      week: latest,
      value: s[latest]!,
      normal: _median(before),
      highest: before.reduce(max),
      twoWeeksAgo: two,
    );
  }

  static String _n(double v) => v.round().toString();
  static String _x(double v) => v.toStringAsFixed(1).replaceAll('.', ',');

  /// Aviso cuando las consultas superan claramente lo normal para esa semana.
  static WorldItem? assess(String home, String name, Map<String, double> s, DateTime now) {
    final r = _read(s, now);
    if (r == null) return null;
    final ratio = r.value / r.normal;
    final rising = r.twoWeeksAgo != null && r.value > r.twoWeeksAgo! * 1.1;
    final record = r.value > r.highest;
    final WorldLevel level;
    if ((ratio >= 2 && rising) || r.value >= r.highest * 1.5) {
      level = WorldLevel.high;
    } else if (ratio >= 1.3 || (record && rising)) {
      level = WorldLevel.elevated;
    } else {
      return null;
    }
    final week = _week(r.week);
    final auth = authority[home];
    final country = Countries.byCode(home);
    return WorldItem(
      id: 'resp:$home',
      feed: 'resp',
      hazard: WorldHazard.other,
      level: level,
      title: 'Gripe y virus respiratorios en $name: ${_n(r.value)} consultas por cada 100.000 (semana $week)',
      detail: [
        'Es ${_x(ratio)} veces lo normal para esta semana en inviernos anteriores (${_n(r.normal)})'
            '${record ? ' y lo más alto para esta semana en los datos' : ''}.',
        if (r.twoWeeksAgo != null)
          rising ? 'Sube: hace dos semanas eran ${_n(r.twoWeeksAgo!)}.' : 'Hace dos semanas eran ${_n(r.twoWeeksAgo!)}.',
        'Son las consultas al médico por síntomas de gripe (red centinela del ECDC${auth == null ? '' : ' con ${auth.name}'}); '
            'llegan con una o dos semanas de retraso. Incluye gripe, VRS y covid.',
        'Qué hacer: quédate en casa con fiebre, ventila, lávate las manos y usa mascarilla si cuidas a mayores, '
            'bebés o enfermos. Si eres de riesgo, aún sirve vacunarse contra la gripe.',
      ].join(' '),
      place: name,
      point: country?.center,
      at: monday(r.week)!.add(const Duration(days: 6)),
      url: auth?.url ?? page,
      layer: IntelLayer.social,
      country: home,
      claim: Claim.signal,
    );
  }

  static SlowTrend? trend(String name, Map<String, double> s, DateTime now) {
    final r = _read(s, now);
    if (r == null) return null;
    return SlowTrend(
      id: 'resp',
      label: 'Consultas por síntomas de gripe en $name',
      value: r.value,
      unit: 'por 100.000',
      period: 'semana ${_week(r.week)}',
      before: r.normal,
      beforePeriod: 'lo normal esa semana',
      source: const SourceRef(name: 'ECDC · ERVISS', url: page),
    );
  }

  /// La serie, día a día (cada semana en su lunes), para el descubridor.
  static Map<DateTime, double> byDay(Map<String, double> s) => {
    for (final e in s.entries) monday(e.key)!: e.value,
  };
}

// ------------------------------------------------------------- alimentos --

/// Índice de precios de los alimentos de la FAO (mensual). El enlace al CSV
/// cambia cada mes: se busca en la página.
abstract final class FoodPrices {
  static final pageUri = Uri.parse('https://www.fao.org/worldfoodsituation/foodpricesindex/en/');
  static const page = 'https://www.fao.org/worldfoodsituation/foodpricesindex/en/';

  /// Primer enlace a un CSV del índice en la página.
  static Uri? csvLink(String html) {
    final m = RegExp(r'''href=["']([^"']+\.csv)["']''', caseSensitive: false).allMatches(html);
    for (final x in m) {
      final href = x.group(1)!;
      if (!href.toLowerCase().contains('price')) continue;
      return pageUri.resolve(href);
    }
    return null;
  }

  /// Mes ("2026-10") → índice general. Acepta fechas "2026-10", "2026-10-01" o "10/2026".
  static Map<String, double> parseCsv(String csv) {
    final out = <String, double>{};
    for (final line in csv.split(RegExp(r'\r?\n'))) {
      final cols = line.split(',');
      if (cols.length < 2) continue;
      final d = cols[0].trim().replaceAll('"', '');
      final v = double.tryParse(cols[1].trim().replaceAll('"', ''));
      if (v == null) continue;
      String? key;
      final iso = RegExp(r'^(\d{4})-(\d{1,2})').firstMatch(d);
      final us = RegExp(r'^(\d{1,2})/(?:\d{1,2}/)?(\d{4})$').firstMatch(d);
      if (iso != null) {
        key = '${iso.group(1)}-${iso.group(2)!.padLeft(2, '0')}';
      } else if (us != null) {
        key = '${us.group(2)}-${us.group(1)!.padLeft(2, '0')}';
      }
      if (key != null) out[key] = v;
    }
    return out;
  }

  /// Señal si la media de los 3 últimos meses supera en un 15 % la del mismo
  /// periodo de hace un año (en 2022, tras la invasión de Ucrania, rozó el 30 %).
  static WorldItem? assess(Map<String, double> series, DateTime now) {
    final months = series.keys.toList()..sort();
    if (months.length < 15) return null;
    double avg(List<String> ks) => ks.map((k) => series[k]!).reduce((a, b) => a + b) / ks.length;
    final n = months.length;
    final recent = avg(months.sublist(n - 3));
    final year = avg(months.sublist(n - 15, n - 12));
    final change = recent / year - 1;
    if (change < 0.15) return null;
    return WorldItem(
      id: 'fao:ffpi',
      feed: 'fao',
      hazard: WorldHazard.signal,
      level: change >= 0.3 ? WorldLevel.high : WorldLevel.elevated,
      title: 'Suben los alimentos en el mundo: +${(change * 100).round()} % en un año (índice FAO)',
      detail:
          'Media de los tres últimos meses (${recent.toStringAsFixed(1).replaceAll('.', ',')} puntos) frente a los mismos '
          'meses de hace un año. Cereales, aceites, lácteos, carne y azúcar: llega a la cesta de la compra en meses y '
          'golpea más a los países que importan comida.',
      at: now,
      url: page,
      layer: IntelLayer.economy,
      claim: Claim.signal,
    );
  }

  static SlowTrend? trend(Map<String, double> series) {
    final months = series.keys.toList()..sort();
    if (months.length < 13) return null;
    return SlowTrend(
      id: 'food',
      label: 'Precio mundial de los alimentos (índice FAO)',
      value: series[months.last]!,
      unit: 'puntos',
      period: months.last,
      before: series[months[months.length - 13]],
      beforePeriod: months[months.length - 13],
      source: const SourceRef(name: 'FAO', url: page),
    );
  }
}

// ------------------------------------------------------------ ciberataques --

abstract final class CyberTrend {
  /// Fallos explotados nuevos en los últimos 12 meses frente a los 12
  /// anteriores (catálogo KEV de CISA): ¿se está normalizando la oleada?
  static SlowTrend? fromKev(Object? json, DateTime now) {
    final list = (json is Map ? json['vulnerabilities'] : null) as List? ?? const [];
    var last = 0, before = 0;
    for (final v in list.whereType<Map<dynamic, dynamic>>()) {
      final d = DateTime.tryParse('${v['dateAdded']}');
      if (d == null) continue;
      final age = now.difference(d).inDays;
      if (age < 0) continue;
      if (age < 365) {
        last++;
      } else if (age < 730) {
        before++;
      }
    }
    if (last + before == 0) return null;
    return SlowTrend(
      id: 'cyber',
      label: 'Fallos informáticos explotados nuevos (mundo)',
      value: last.toDouble(),
      unit: 'fallos',
      period: 'últimos 12 meses',
      before: before.toDouble(),
      beforePeriod: '12 meses anteriores',
      source: const SourceRef(name: 'CISA · KEV', url: 'https://www.cisa.gov/known-exploited-vulnerabilities-catalog'),
    );
  }
}
