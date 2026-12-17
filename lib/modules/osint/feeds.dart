import 'dart:math';

import '../../core/events.dart';
import '../../core/geo.dart';

/// Fuentes abiertas del mundo: dirección y lectura de cada una.
///
/// Todas son gratuitas y sin clave. Las lecturas son funciones puras
/// (JSON → [WorldItem]) para probarlas con respuestas guardadas.
/// Cualquier campo inesperado se ignora: una fuente que cambia de formato
/// no debe tumbar al resto.
abstract final class Feeds {
  // ------------------------------------------------------------- GDACS --
  // ONU + Comisión Europea. Mide si un desastre necesita ayuda
  // internacional: terremotos, ciclones, inundaciones, volcanes, sequías e
  // incendios con nivel verde, naranja o rojo. La variante MAP de la API ya
  // contesta 400; SEARCH es la que usa la propia web.

  static Uri gdacsUri(DateTime now) {
    String day(DateTime d) => d.toUtc().toIso8601String().substring(0, 10);
    return Uri.parse(
      'https://www.gdacs.org/gdacsapi/api/events/geteventlist/SEARCH'
      '?eventlist=EQ;TC;FL;VO;DR;WF&alertlevel=orange;red'
      '&fromdate=${day(now.subtract(const Duration(days: 10)))}&todate=${day(now)}',
    );
  }

  static List<WorldItem> parseGdacs(Object? json) {
    final out = <WorldItem>[];
    for (final f in _list(_map(json)?['features'])) {
      final p = _map(_map(f)?['properties']);
      if (p == null) continue;
      final current = p['iscurrent'];
      if (current == false || current == 'false') continue;
      final type = _str(p['eventtype'])?.toUpperCase();
      final id = p['eventid'];
      final at = _date(p['fromdate']);
      if (type == null || id == null || at == null) continue;
      final hazard = switch (type) {
        'EQ' => WorldHazard.earthquake,
        'TC' => WorldHazard.cyclone,
        'FL' => WorldHazard.flood,
        'VO' => WorldHazard.volcano,
        'DR' => WorldHazard.drought,
        'WF' => WorldHazard.wildfire,
        _ => null,
      };
      if (hazard == null) continue;
      final level = switch (_str(p['alertlevel'])?.toLowerCase()) {
        'red' => WorldLevel.critical,
        'orange' => WorldLevel.high,
        'green' => WorldLevel.low,
        _ => WorldLevel.low,
      };
      final country = _str(p['country']);
      final severity = _str(_map(p['severitydata'])?['severitytext']);
      out.add(
        WorldItem(
          id: 'gdacs:$type:$id',
          feed: 'gdacs',
          hazard: hazard,
          level: level,
          title: country == null ? hazardName(hazard) : '${hazardName(hazard)} · ${_short(country, 40)}',
          detail: [
            ?severity,
            switch (level) {
              WorldLevel.critical => 'Alerta roja de la ONU: probable necesidad de ayuda internacional.',
              WorldLevel.high => 'Alerta naranja de la ONU: impacto humanitario posible.',
              _ => 'Alerta verde de la ONU: impacto local.',
            },
          ].join(' '),
          place: country,
          point: _point(_map(f)?['geometry']),
          url: _str(_map(p['url'])?['report']),
          at: at,
        ),
      );
    }
    return out;
  }

  // -------------------------------------------------------------- USGS --
  // Servicio Geológico de EE. UU.: terremotos de magnitud 4,5 o más del
  // último día en todo el mundo, en minutos. Trae su propia alerta PAGER
  // (verde, amarilla, naranja, roja) y la marca de posible tsunami.

  static final usgsUri = Uri.parse('https://earthquake.usgs.gov/earthquakes/feed/v1.0/summary/4.5_day.geojson');

  static List<WorldItem> parseUsgs(Object? json) {
    final out = <WorldItem>[];
    for (final f in _list(_map(json)?['features'])) {
      final fm = _map(f);
      final p = _map(fm?['properties']);
      final id = _str(fm?['id']);
      final mag = _num(p?['mag']);
      final ms = _num(p?['time']);
      if (p == null || id == null || mag == null || ms == null) continue;
      final tsunami = _num(p['tsunami']) == 1;
      var level = switch (_str(p['alert'])) {
        'red' => WorldLevel.critical,
        'orange' => WorldLevel.high,
        'yellow' => WorldLevel.elevated,
        _ =>
          mag >= 7
              ? WorldLevel.high
              : mag >= 6
              ? WorldLevel.elevated
              : WorldLevel.low,
      };
      if (tsunami && level.index < WorldLevel.elevated.index) level = WorldLevel.elevated;
      final magText = mag.toStringAsFixed(1).replaceAll('.', ',');
      out.add(
        WorldItem(
          id: 'usgs:$id',
          feed: 'usgs',
          hazard: tsunami ? WorldHazard.tsunami : WorldHazard.earthquake,
          level: level,
          title: 'Terremoto M$magText',
          detail: [
            if (tsunami) 'Zona marina: posible tsunami. Si estás en la costa, sigue a las autoridades locales.',
            if (mag >= 7) 'Muy fuerte: réplicas probables durante días.',
          ].join(' '),
          place: _str(p['place']),
          point: _point(fm?['geometry']),
          url: _str(p['url']),
          at: DateTime.fromMillisecondsSinceEpoch(ms.toInt(), isUtc: true),
        ),
      );
    }
    return out;
  }

  // ------------------------------------------------------------- EONET --
  // NASA: fenómenos naturales abiertos vistos desde satélite. Se piden
  // tormentas severas, volcanes e inundaciones (los incendios de EONET son
  // demasiados y pequeños; los grandes ya llegan por GDACS).

  static final eonetUri = Uri.parse(
    'https://eonet.gsfc.nasa.gov/api/v3/events?status=open&days=10&category=severeStorms,volcanoes,floods',
  );

  static List<WorldItem> parseEonet(Object? json) {
    final out = <WorldItem>[];
    for (final e in _list(_map(json)?['events'])) {
      final m = _map(e);
      final id = _str(m?['id']);
      final title = _str(m?['title']);
      final geos = _list(m?['geometry']);
      if (m == null || id == null || title == null || geos.isEmpty) continue;
      final last = _map(geos.last);
      final at = _date(last?['date']);
      if (at == null) continue;
      final cat = _str(_map(_list(m['categories']).firstOrNull)?['id']);
      final hazard = switch (cat) {
        'severeStorms' => WorldHazard.cyclone,
        'volcanoes' => WorldHazard.volcano,
        'floods' => WorldHazard.flood,
        _ => null,
      };
      if (hazard == null) continue;
      final kts = _num(last?['magnitudeValue']);
      final unit = _str(last?['magnitudeUnit']);
      final wind = unit == 'kts' ? kts : null;
      final level = wind == null
          ? WorldLevel.low
          : wind >= 96
          ? WorldLevel.high // huracán mayor (categoría 3 o más)
          : wind >= 64
          ? WorldLevel.elevated // huracán o tifón
          : WorldLevel.low;
      out.add(
        WorldItem(
          id: 'eonet:$id',
          feed: 'eonet',
          hazard: hazard,
          level: level,
          title: title,
          detail: wind == null ? 'Visto por satélite (NASA).' : 'Viento sostenido de ${(wind * 1.852).round()} km/h.',
          point: _point(last),
          url: _str(_map(_list(m['sources']).firstOrNull)?['url']) ?? _str(m['link']),
          at: at,
        ),
      );
    }
    return out;
  }

  // -------------------------------------------------------------- SWPC --
  // NOAA: clima espacial. Una tormenta geomagnética degrada el GPS, la radio
  // HF y puede tumbar redes eléctricas: justo lo que usa Centinela.

  static final swpcUri = Uri.parse('https://services.swpc.noaa.gov/products/noaa-scales.json');

  /// Escala NOAA (0–5) de `key` (G, R o S) en una entrada: '0' = ahora,
  /// '1'–'3' = previsión de los próximos días.
  static int swpcScale(Object? json, String key, [String entry = '0']) =>
      _num(_map(_map(_map(json)?[entry])?[key])?['Scale'])?.toInt() ?? 0;

  static List<WorldItem> parseSwpc(Object? json, DateTime now) {
    final root = _map(json);
    if (root == null) return const [];
    int scale(Object? entry, String key) => _num(_map(_map(entry)?[key])?['Scale'])?.toInt() ?? 0;
    final out = <WorldItem>[];
    final current = root['0'];

    final g = scale(current, 'G');
    if (g >= 1) {
      out.add(
        WorldItem(
          id: 'swpc:G',
          feed: 'swpc',
          hazard: WorldHazard.space,
          level: _levelOf(g, elevatedFrom: 2),
          title: 'Tormenta geomagnética G$g',
          detail: g >= 3
              ? 'El GPS puede fallar o desviarse y la radio HF cortarse. Ten a mano mapa y brújula.'
              : 'Efectos leves en GPS y radio HF; auroras más al sur de lo normal.',
          at: now,
          url: 'https://www.swpc.noaa.gov/noaa-scales-explanation',
        ),
      );
    }

    // Previsión de los próximos días: avisa antes de que llegue.
    var gMax = 0;
    for (final k in ['1', '2', '3']) {
      final v = scale(root[k], 'G');
      if (v > gMax) gMax = v;
    }
    if (gMax >= 3 && gMax > g) {
      out.add(
        WorldItem(
          id: 'swpc:Gf',
          feed: 'swpc',
          hazard: WorldHazard.space,
          level: _levelOf(gMax, elevatedFrom: 2),
          title: 'Tormenta geomagnética G$gMax en los próximos días',
          claim: Claim.forecast,
          detail: 'NOAA la espera en los próximos 3 días: el GPS y la radio pueden fallar. Descarga mapas y carga baterías.',
          at: now,
          url: 'https://www.swpc.noaa.gov/products/3-day-forecast',
        ),
      );
    }

    final r = scale(current, 'R');
    if (r >= 3) {
      out.add(
        WorldItem(
          id: 'swpc:R',
          feed: 'swpc',
          hazard: WorldHazard.space,
          level: _levelOf(r, elevatedFrom: 3),
          title: 'Apagón de radio R$r',
          detail: 'Erupción solar: la radio HF se corta en la cara de día de la Tierra.',
          at: now,
          url: 'https://www.swpc.noaa.gov/noaa-scales-explanation',
        ),
      );
    }

    final s = scale(current, 'S');
    if (s >= 3) {
      out.add(
        WorldItem(
          id: 'swpc:S',
          feed: 'swpc',
          hazard: WorldHazard.space,
          level: _levelOf(s, elevatedFrom: 3),
          title: 'Tormenta de radiación solar S$s',
          detail: 'Riesgo para satélites y vuelos polares; la radio HF en zonas polares falla.',
          at: now,
          url: 'https://www.swpc.noaa.gov/noaa-scales-explanation',
        ),
      );
    }
    return out;
  }

  /// Escala NOAA 1–5 → nivel común.
  static WorldLevel _levelOf(int scale, {required int elevatedFrom}) => scale >= 4
      ? WorldLevel.critical
      : scale >= 3
      ? WorldLevel.high
      : scale >= elevatedFrom
      ? WorldLevel.elevated
      : WorldLevel.low;

  // ------------------------------------------------------------- GDELT --
  // Toda la prensa del mundo en 65 idiomas, cada 15 minutos. Dos consultas
  // (la API pide 5 s entre llamadas): titulares en español de las últimas
  // horas y el volumen de noticias de conflicto de 3 días para detectar picos.

  static const _crisisTerms = '(war OR attack OR explosion OR missile OR invasion OR nuclear OR evacuation)';

  static Uri gdeltHeadlinesUri() => Uri.parse(
    'https://api.gdeltproject.org/api/v2/doc/doc?query=${Uri.encodeQueryComponent('$_crisisTerms sourcelang:spanish')}'
    '&mode=ArtList&maxrecords=25&timespan=6h&sort=HybridRel&format=json',
  );

  static Uri gdeltVolumeUri() => Uri.parse(
    'https://api.gdeltproject.org/api/v2/doc/doc?query=${Uri.encodeQueryComponent(_crisisTerms)}'
    '&mode=TimelineVol&timespan=3d&format=json',
  );

  static List<WorldHeadline> parseGdeltHeadlines(Object? json) {
    final seen = <String>{};
    final out = <WorldHeadline>[];
    for (final a in _list(_map(json)?['articles'])) {
      final m = _map(a);
      final title = _str(m?['title'])?.trim();
      final url = _str(m?['url']);
      final at = _gdeltDate(_str(m?['seendate']));
      if (title == null || title.isEmpty || url == null || at == null) continue;
      // El mismo teletipo sale en decenas de medios: uno basta.
      if (!seen.add(headlineKey(title))) continue;
      out.add(
        WorldHeadline(
          title: title,
          url: url,
          at: at,
          domain: _str(m?['domain']),
          country: _str(m?['sourcecountry']),
        ),
      );
    }
    return out;
  }

  /// Huella de un titular para quitar repetidos: minúsculas, sin cifras ni
  /// signos, primeras 60 letras (idea de `contentHash` de Crucix).
  static String headlineKey(String title) {
    final t = title
        .toLowerCase()
        .replaceAll(RegExp(r'\d+'), 'n')
        .replaceAll(RegExp(r'[^\p{L}n ]', unicode: true), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return t.length > 60 ? t.substring(0, 60) : t;
  }

  /// Serie de volumen (porcentaje de toda la prensa, cada 15 min).
  static List<double> parseGdeltVolume(Object? json) {
    final series = _list(_map(json)?['timeline']);
    if (series.isEmpty) return const [];
    return [
      for (final d in _list(_map(series.first)?['data']))
        ?_num(_map(d)?['value']),
    ];
  }

  /// Pico de cobertura: media de las últimas 2 h frente a la mediana de los
  /// tres días (sin las últimas 12 h). El último tramo va incompleto y se
  /// descarta. Null si faltan datos.
  static WorldPulse? pulseOf(List<double> values) {
    if (values.length < 40) return null;
    final v = values.sublist(0, values.length - 1);
    final recent = v.sublist(v.length - 8);
    final base = [...v.sublist(0, v.length - 48 > 8 ? v.length - 48 : 8)]..sort();
    final median = base[base.length ~/ 2];
    if (median <= 0) return null;
    final ratio = recent.reduce((a, b) => a + b) / recent.length / median;
    final level = ratio >= 2.5
        ? WorldLevel.critical
        : ratio >= 1.8
        ? WorldLevel.high
        : ratio >= 1.35
        ? WorldLevel.elevated
        : WorldLevel.low;
    // 12 barras de 6 h: los 3 días en tramos iguales.
    const n = 12;
    final step = v.length / n;
    final bars = <double?>[];
    for (var i = 0; i < n; i++) {
      final part = v.sublist((i * step).floor(), min(((i + 1) * step).floor(), v.length));
      bars.add(part.isEmpty ? null : part.reduce((a, b) => a + b) / part.length);
    }
    return WorldPulse(ratio: ratio, level: level, bars: bars);
  }

  /// El pulso como suceso de la lista, solo si se sale de lo normal.
  static WorldItem? pulseItem(WorldPulse? p, DateTime now) {
    if (p == null || p.level == WorldLevel.low) return null;
    final x = p.ratio.toStringAsFixed(1).replaceAll('.', ',');
    return WorldItem(
      id: 'gdelt:pulse',
      feed: 'gdelt',
      hazard: WorldHazard.unrest,
      level: p.level,
      layer: IntelLayer.geopolitics,
      claim: Claim.signal,
      verification: Verification.provisional,
      title: 'Pico de noticias de conflicto ×$x',
      detail:
          'La prensa mundial habla de guerra, ataques y evacuaciones $x veces más de lo normal. '
          'Suele adelantarse a los avisos oficiales: revisa los titulares.',
      at: now,
      url: 'https://api.gdeltproject.org/api/v2/doc/doc?query=${Uri.encodeQueryComponent(_crisisTerms)}&mode=ArtList&timespan=6h',
    );
  }

  // -------------------------------------------------------- MeteoAlarm --
  // Avisos meteorológicos oficiales de cada país europeo (AEMET en España),
  // en formato CAP. Nivel de aviso: 2 amarillo, 3 naranja, 4 rojo.

  /// Nombre del feed de cada país (código ISO → `feeds-<nombre>`). Comprobado:
  /// `spain`; el resto sigue el mismo patrón de MeteoAlarm.
  static const meteoalarmFeeds = {
    'es': 'spain',
    'pt': 'portugal',
    'fr': 'france',
    'be': 'belgium',
    'nl': 'netherlands',
    'lu': 'luxembourg',
    'de': 'germany',
    'at': 'austria',
    'ch': 'switzerland',
    'it': 'italy',
    'ie': 'ireland',
    'dk': 'denmark',
    'se': 'sweden',
    'no': 'norway',
    'fi': 'finland',
    'pl': 'poland',
    'gr': 'greece',
  };

  static Uri? meteoalarmUri(String countryCode) {
    final slug = meteoalarmFeeds[countryCode.toLowerCase()];
    return slug == null ? null : Uri.parse('https://feeds.meteoalarm.org/api/v1/warnings/feeds-$slug');
  }

  /// Avisos en vigor. Los naranjas y rojos salen como sucesos; los amarillos
  /// solo se cuentan (son decenas por país). El id es estable entre
  /// actualizaciones del mismo aviso: país, zona, tipo y día de inicio.
  static ({List<WorldItem> items, int yellow}) parseMeteoalarm(Object? json, String countryCode, DateTime now) {
    final cc = countryCode.toLowerCase();
    final items = <String, WorldItem>{};
    var yellow = 0;
    final yellowKeys = <String>{};
    for (final w in _list(_map(json)?['warnings'])) {
      final alert = _map(_map(w)?['alert']);
      if (alert == null) continue;
      if (_str(alert['msgType']) == 'Cancel' || (_str(alert['status']) ?? 'Actual') != 'Actual') continue;
      final infos = [for (final i in _list(alert['info'])) ?_map(i)];
      if (infos.isEmpty) continue;
      final info = infos.firstWhere((i) => (_str(i['language']) ?? '').startsWith('es'), orElse: () => infos.first);
      final expires = _date(info['expires']);
      if (expires != null && expires.isBefore(now)) continue;
      final onset = _date(info['onset']) ?? _date(info['effective']) ?? _date(alert['sent']);
      if (onset == null) continue;

      int? param(String name) {
        for (final p in _list(info['parameter'])) {
          final m = _map(p);
          if (_str(m?['valueName']) == name) return int.tryParse((_str(m?['value']) ?? '').split(';').first.trim());
        }
        return null;
      }

      final awareness = param('awareness_level');
      final type = param('awareness_type') ?? 0;
      if (awareness == null || awareness < 2) continue;
      final area = _map(_list(info['area']).firstOrNull);
      final areaName = _str(area?['areaDesc']);
      String? emma;
      for (final g in _list(area?['geocode'])) {
        if (_str(_map(g)?['valueName']) == 'EMMA_ID') emma = _str(_map(g)?['value']);
      }
      final key = '$cc:${emma ?? areaName ?? '?'}:$type:${onset.toIso8601String().substring(0, 10)}';
      if (awareness == 2) {
        if (yellowKeys.add(key)) yellow++;
        continue;
      }
      final level = awareness >= 4 ? WorldLevel.critical : WorldLevel.high;
      final hazard = switch (type) {
        5 => WorldHazard.heat,
        7 || 10 || 12 || 13 => WorldHazard.flood,
        8 => WorldHazard.wildfire,
        _ => WorldHazard.storm,
      };
      final color = awareness >= 4 ? 'rojo' : 'naranja';
      final item = WorldItem(
        id: 'meteoalarm:$key',
        feed: 'meteoalarm',
        hazard: hazard,
        level: level,
        title: 'Aviso $color · ${_short(_str(info['event']) ?? hazardName(hazard), 60)}',
        detail: _short(
          [?_str(info['instruction']), ?_str(info['description'])].join(' ').replaceAll(RegExp(r'\s+'), ' ').trim(),
          280,
        ),
        place: areaName,
        url: _str(info['web']),
        at: onset,
        layer: IntelLayer.local,
        claim: onset.isAfter(now) ? Claim.forecast : Claim.fact,
      );
      // El mismo aviso puede venir varias veces (versiones): manda el más grave.
      final prev = items[item.id];
      if (prev == null || prev.level.index < item.level.index) items[item.id] = item;
    }
    return (items: items.values.toList(), yellow: yellow);
  }

  // -------------------------------------------------------------- EMSC --
  // Centro Sismológico Euromediterráneo: sismos en minutos, también los
  // pequeños, alrededor de tu posición. Licencia CC-BY 4.0.

  static Uri emscUri(GeoPoint here, DateTime now, {double radiusDeg = 6}) {
    final start = now.subtract(const Duration(days: 3)).toUtc().toIso8601String().substring(0, 19);
    return Uri.parse(
      'https://www.seismicportal.eu/fdsnws/event/1/query?format=json'
      '&latitude=${here.lat.toStringAsFixed(3)}&longitude=${here.lon.toStringAsFixed(3)}'
      '&maxradius=$radiusDeg&minmagnitude=2.5&starttime=$start&orderby=time&limit=60',
    );
  }

  /// Sismos cercanos. Un M4 a menos de 100 km se nota: sube a medio.
  static List<WorldItem> parseEmsc(Object? json, GeoPoint? here) {
    final out = <WorldItem>[];
    for (final f in _list(_map(json)?['features'])) {
      final raw = _map(_map(f)?['properties']);
      if (raw == null) continue;
      // La especificación escribe algunos campos con mayúscula (Lat, Mag…).
      final p = {for (final e in raw.entries) e.key.toLowerCase(): e.value};
      final id = _str(p['unid']) ?? _str(p['source_id']);
      final mag = _num(p['mag']);
      final lat = _num(p['lat']);
      final lon = _num(p['lon']);
      final at = _date(p['time']);
      if (id == null || mag == null || lat == null || lon == null || at == null) continue;
      final point = GeoPoint(lat, lon);
      final km = here == null ? null : Geo.distanceM(here, point) / 1000;
      var level = mag >= 6
          ? WorldLevel.high
          : mag >= 5
          ? WorldLevel.elevated
          : WorldLevel.low;
      if (level == WorldLevel.low && mag >= 4 && km != null && km < 100) level = WorldLevel.elevated;
      out.add(
        WorldItem(
          id: 'emsc:$id',
          feed: 'emsc',
          hazard: WorldHazard.earthquake,
          level: level,
          title: 'Terremoto M${mag.toStringAsFixed(1).replaceAll('.', ',')}',
          detail: 'Datos de las primeras horas: la magnitud y el lugar pueden revisarse.',
          place: _titleCase(_str(p['flynn_region'])),
          point: point,
          url: 'https://www.emsc-csem.org/Earthquake_information/earthquake.php?id=$id',
          at: at,
          layer: IntelLayer.local,
          verification: Verification.provisional,
        ),
      );
    }
    return out;
  }

  /// "SOUTHERN SPAIN" → "Southern Spain".
  static String? _titleCase(String? s) => s
      ?.toLowerCase()
      .split(' ')
      .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');

  // ----------------------------------------------------------- comunes --

  static String hazardName(WorldHazard h) => switch (h) {
    WorldHazard.earthquake => 'Terremoto',
    WorldHazard.tsunami => 'Tsunami',
    WorldHazard.cyclone => 'Ciclón tropical',
    WorldHazard.flood => 'Inundación',
    WorldHazard.volcano => 'Volcán',
    WorldHazard.wildfire => 'Incendio forestal',
    WorldHazard.drought => 'Sequía',
    WorldHazard.storm => 'Temporal',
    WorldHazard.heat => 'Calor extremo',
    WorldHazard.space => 'Clima espacial',
    WorldHazard.unrest => 'Tensión',
    WorldHazard.signal => 'Fuera de lo normal',
  };

  static Map<String, Object?>? _map(Object? v) => v is Map ? v.cast<String, Object?>() : null;
  static List<Object?> _list(Object? v) => v is List ? v : const [];
  static String? _str(Object? v) => v is String && v.isNotEmpty ? v : null;
  static double? _num(Object? v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);

  static String _short(String s, int max) => s.length <= max ? s : '${s.substring(0, max - 1)}…';

  /// ISO 8601; sin zona se toma como UTC (GDACS manda "2026-12-16T08:30:00").
  static DateTime? _date(Object? v) {
    final s = _str(v);
    if (s == null) return null;
    final hasZone = RegExp(r'(Z|[+-]\d\d:?\d\d)$').hasMatch(s);
    return DateTime.tryParse(hasZone ? s : '${s}Z')?.toUtc();
  }

  /// GDELT: "20261217T081500Z".
  static DateTime? _gdeltDate(String? s) {
    if (s == null || s.length < 15) return null;
    return DateTime.tryParse('${s.substring(0, 8)}T${s.substring(9, 15)}Z');
  }

  /// Punto GeoJSON ([lon, lat]) o geometría de EONET con `coordinates`.
  static GeoPoint? _point(Object? geometry) {
    final g = _map(geometry);
    if (g == null || (g['type'] != null && g['type'] != 'Point')) return null;
    final c = _list(g['coordinates']);
    if (c.length < 2) return null;
    final lon = _num(c[0]);
    final lat = _num(c[1]);
    if (lat == null || lon == null || lat.abs() > 90 || lon.abs() > 180) return null;
    return GeoPoint(lat, lon);
  }
}
