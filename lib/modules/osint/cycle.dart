import '../../core/countries.dart';
import '../../core/events.dart';

/// Ciclo largo (años, no días): señales de desgaste de las grandes potencias y
/// de tu país, al estilo de lo que miran los historiadores de imperios (Ray
/// Dalio y otros): deuda, déficit, peso en la economía mundial, natalidad,
/// envejecimiento y "cañones o mantequilla".
///
/// No predice fechas. Dice qué países llegan a los próximos años con menos
/// margen, que es lo que condiciona sus decisiones (y sus tentaciones).
/// Fuentes oficiales y sin clave: FMI (World Economic Outlook) y Banco Mundial.
abstract final class Cycle {
  /// ISO 3166 alfa-3 para el FMI y el Banco Mundial.
  static const powers = {'US': 'USA', 'CN': 'CHN', 'DE': 'DEU', 'RU': 'RUS', 'IN': 'IND'};

  static Map<String, String> countries(String home) => {
    ...powers,
    if (_iso3[home] case final h?) home: h,
  };

  static const _iso3 = {'BE': 'BEL', 'US': 'USA', 'FR': 'FRA', 'NL': 'NLD', 'DE': 'DEU', 'ES': 'ESP', 'IT': 'ITA'};

  static Uri imfUri(String indicator) => Uri.parse('https://www.imf.org/external/datamapper/api/v1/$indicator');

  static Uri wbUri(String indicator, Iterable<String> iso3, DateTime now) => Uri.parse(
    'https://api.worldbank.org/v2/country/${iso3.join(';')}/indicator/$indicator'
    '?format=json&date=${now.year - 26}:${now.year}&per_page=1000',
  );

  static const imfPage = 'https://www.imf.org/external/datamapper';
  static const wbPage = 'https://data.worldbank.org';

  /// FMI: indicador → país (alfa-3) → año → valor. Sin años futuros
  /// (el FMI publica previsiones).
  static Map<String, Map<int, double>> parseImf(Object? json, String indicator, DateTime now) {
    final values = ((json is Map ? json['values'] : null) as Map?)?[indicator];
    if (values is! Map) return const {};
    return {
      for (final e in values.entries)
        if (e.value is Map)
          '${e.key}': {
            for (final y in (e.value as Map).entries)
              if (int.tryParse('${y.key}') case final year? when year <= now.year && y.value is num)
                year: (y.value as num).toDouble(),
          },
    };
  }

  /// Banco Mundial: [metadatos, [ {countryiso3code, date, value} ]].
  static Map<String, Map<int, double>> parseWb(Object? json) {
    if (json is! List || json.length < 2 || json[1] is! List) return const {};
    final out = <String, Map<int, double>>{};
    for (final r in (json[1] as List).whereType<Map<dynamic, dynamic>>()) {
      final c = r['countryiso3code'], y = int.tryParse('${r['date']}'), v = r['value'];
      if (c is! String || y == null || v is! num) continue;
      out.putIfAbsent(c, () => {})[y] = v.toDouble();
    }
    return out;
  }

  static (int, double)? _last(Map<int, double>? s) {
    if (s == null || s.isEmpty) return null;
    final y = s.keys.reduce((a, b) => a > b ? a : b);
    return (y, s[y]!);
  }

  /// El valor más cercano a [year] (hacia atrás), para comparar.
  static (int, double)? _at(Map<int, double>? s, int year) {
    if (s == null) return null;
    for (var y = year; y >= year - 3; y--) {
      if (s[y] case final v?) return (y, v);
    }
    return null;
  }

  static String _n(double v, [int digits = 0]) => v.toStringAsFixed(digits).replaceAll('.', ',');

  /// Las seis señales de un país (las que tienen datos).
  static CycleCountry assess(
    String iso2,
    String iso3, {
    required Map<String, Map<int, double>> debt,
    required Map<String, Map<int, double>> deficit,
    required Map<String, Map<int, double>> share,
    required Map<String, Map<int, double>> fertility,
    required Map<String, Map<int, double>> oldAge,
    required Map<String, Map<int, double>> military,
    required Map<String, Map<int, double>> health,
  }) {
    const imf = SourceRef(name: 'FMI · World Economic Outlook', url: imfPage);
    const wb = SourceRef(name: 'Banco Mundial', url: wbPage);
    final checks = <CycleCheck>[];

    if (_last(debt[iso3]) case (final y, final v)) {
      final before = _at(debt[iso3], y - 10);
      checks.add(
        CycleCheck(
          label: 'Deuda pública',
          value: '${_n(v)} % del PIB en $y${before == null ? '' : '; ${_n(before.$2)} % en ${before.$1}'}',
          stressed: v > 90 && (before == null || v > before.$2),
          source: imf,
        ),
      );
    }
    if (_last(deficit[iso3]) case (final y, final v)) {
      checks.add(
        CycleCheck(
          label: 'Cuentas públicas',
          value: v < 0 ? 'déficit del ${_n(-v, 1)} % del PIB en $y' : 'superávit del ${_n(v, 1)} % del PIB en $y',
          stressed: v < -3,
          source: imf,
        ),
      );
    }
    if (_last(share[iso3]) case (final y, final v)) {
      final before = _at(share[iso3], y - 20);
      final delta = before == null ? 0.0 : v - before.$2;
      checks.add(
        CycleCheck(
          label: 'Peso en la economía mundial',
          value: '${_n(v, 1)} % en $y${before == null ? '' : '; ${_n(before.$2, 1)} % en ${before.$1}'}',
          stressed: delta < -1,
          source: imf,
        ),
      );
    }
    if (_last(fertility[iso3]) case (final y, final v)) {
      checks.add(
        CycleCheck(
          label: 'Natalidad',
          value: '${_n(v, 2)} hijos por mujer en $y (2,1 mantiene la población)',
          stressed: v < 1.6,
          source: wb,
        ),
      );
    }
    if (_last(oldAge[iso3]) case (final y, final v)) {
      final before = _at(oldAge[iso3], y - 10);
      checks.add(
        CycleCheck(
          label: 'Envejecimiento',
          value: '${_n(v)} mayores de 65 por cada 100 en edad de trabajar en $y'
              '${before == null ? '' : '; ${_n(before.$2)} en ${before.$1}'}',
          stressed: v > 30 && (before == null || v > before.$2),
          source: wb,
        ),
      );
    }
    final mil = _last(military[iso3]), hea = _last(health[iso3]);
    if (mil != null && hea != null) {
      final milBefore = _at(military[iso3], mil.$1 - 10), heaBefore = _at(health[iso3], hea.$1 - 10);
      final up = milBefore != null && mil.$2 > milBefore.$2;
      final down = heaBefore != null && hea.$2 < heaBefore.$2;
      checks.add(
        CycleCheck(
          label: 'Cañones o mantequilla',
          value: 'defensa ${_n(mil.$2, 1)} % del PIB (${mil.$1})${milBefore == null ? '' : ', ${up ? 'sube' : 'no sube'} en 10 años'}; '
              'sanidad pública ${_n(hea.$2, 1)} % (${hea.$1})${heaBefore == null ? '' : ', ${down ? 'baja' : 'no baja'}'}',
          stressed: up && down,
          source: wb,
        ),
      );
    }
    return CycleCountry(code: iso2, name: Countries.byCode(iso2)?.name ?? iso2, checks: checks);
  }
}
