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
