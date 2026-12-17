import 'dart:math';

import 'package:xml/xml.dart';

import '../../core/events.dart';
import '../../core/geo.dart';

/// Lo que te puede afectar a TI: fuentes regionales alrededor de tu posición.
///
/// - Avisos oficiales (CAP) del servidor público de alertas de KDE, que
///   reúne los de AEMET, MeteoAlarm, protección civil y servicios
///   meteorológicos de decenas de países, con la zona exacta de cada aviso.
/// - Terremotos pequeños y cercanos del EMSC (centro sismológico europeo),
///   que el listado mundial (M4,5+) no recoge.
/// - Focos de calor del satélite NOAA-20 (NASA FIRMS) a pocos km.
///
/// Todo gratis y sin clave. Lecturas puras para probarlas sin red.
abstract final class Regional {
  // ------------------------------------------------------------------ CAP --

  /// Margen alrededor de tu posición para pedir avisos (≈ 30 km).
  static const capMarginDeg = 0.25;

  /// Avisos cuya zona toca el recuadro de tu posición: lista de ids.
  static Uri capAreaUri(GeoPoint here) {
    final lonMargin = capMarginDeg / max(cos(here.lat * pi / 180), 0.2);
    String f(double v) => v.toStringAsFixed(3);
    return Uri.parse(
      'https://alerts.kde.org/alert/area'
      '?min_lat=${f(here.lat - capMarginDeg)}&max_lat=${f(here.lat + capMarginDeg)}'
      '&min_lon=${f(here.lon - lonMargin)}&max_lon=${f(here.lon + lonMargin)}',
    );
  }

  /// El aviso completo en CAP 1.2 (XML); redirige al fichero de la fuente.
  static Uri capAlertUri(String id) => Uri.parse('https://alerts.kde.org/alert/${Uri.encodeComponent(id)}');

  static List<String> parseCapIds(Object? json) => [
    for (final v in json is List ? json : const [])
      if (v is String && v.isNotEmpty && v.length < 100) v,
  ];

  /// Lee un aviso CAP. Null si no es un aviso real y en vigor de verdad
  /// (pruebas, ejercicios, cancelaciones) o si el XML no se entiende.
  static CapAlert? parseCap(String xml) {
    try {
      final root = XmlDocument.parse(xml).rootElement;
      if (root.localName != 'alert') return null;
      if (_text(root, 'status') != 'Actual') return null;
      final msgType = _text(root, 'msgType');
      if (msgType != 'Alert' && msgType != 'Update') return null;
      final infos = _kids(root, 'info').toList();
      if (infos.isEmpty) return null;
      XmlElement? lang(String prefix) =>
          infos.where((i) => (_text(i, 'language') ?? 'en-US').toLowerCase().startsWith(prefix)).firstOrNull;
      final info = lang('es') ?? lang('en') ?? infos.first;

      final areas = _kids(info, 'area').toList();
      final polygons = <List<GeoPoint>>[];
      final circles = <(GeoPoint, double)>[];
      for (final a in areas) {
        for (final p in _kids(a, 'polygon')) {
          final ring = _ring(p.innerText);
          if (ring.length >= 3) polygons.add(ring);
        }
        for (final c in _kids(a, 'circle')) {
          final circle = _circle(c.innerText);
          if (circle != null) circles.add(circle);
        }
      }
      String? param(String name) {
        for (final p in _kids(info, 'parameter')) {
          if ((_text(p, 'valueName') ?? '').toLowerCase().contains(name)) return _text(p, 'value');
        }
        return null;
      }

      final codes = [for (final c in _kids(info, 'eventCode')) ?_text(c, 'value')].join(' ');
      return CapAlert(
        identifier: _text(root, 'identifier') ?? '',
        sender: _text(root, 'sender') ?? '',
        senderName: _text(info, 'senderName'),
        event: _text(info, 'event') ?? 'Aviso',
        eventCode: codes,
        headline: _text(info, 'headline'),
        description: _text(info, 'description'),
        instruction: _text(info, 'instruction'),
        severity: _text(info, 'severity') ?? 'Unknown',
        colour: param('nivel') ?? param('awareness_level') ?? param('level'),
        sent: _date(_text(root, 'sent')),
        onset: _date(_text(info, 'onset')) ?? _date(_text(info, 'effective')),
        expires: _date(_text(info, 'expires')),
        web: _text(info, 'web'),
        areaDesc: areas.map((a) => _text(a, 'areaDesc')).nonNulls.join(', '),
        polygons: polygons,
        circles: circles,
      );
    } catch (_) {
      return null; // un aviso mal formado no tumba al resto
    }
  }

  /// Un aviso como suceso del mundo, medido desde tu posición. Null si ya
  /// ha caducado.
  static WorldItem? capItem(CapAlert a, GeoPoint? here, DateTime now) {
    final expires = a.expires;
    if (expires != null && !expires.isAfter(now)) return null;
    final hazard = capHazard('${a.event} ${a.eventCode}');
    final level = capLevel(a.severity, a.colour);
    final km = here == null ? null : a.distanceKm(here);
    final when = [
      if (a.onset case final o? when o.isAfter(now)) 'Desde ${fmtLocal(o)}',
      if (expires != null) 'hasta ${fmtLocal(expires)}',
    ].join(' ');
    final text = [?a.description, ?a.instruction].join(' ');
    // Mismo aviso aunque la fuente lo reemita (sube de amarillo a naranja,
    // cambia el texto): misma fuente, zona, tipo y día de inicio.
    final day = (a.onset ?? a.sent ?? now).toUtc().toIso8601String().substring(0, 10);
    return WorldItem(
      id: 'cap:${_hash('${a.sender}|${a.areaDesc}|${hazard.name}|$day')}',
      feed: 'cap',
      hazard: hazard,
      level: level,
      title: _short(a.event, 70),
      detail: [
        if (when.isNotEmpty) '${when[0].toUpperCase()}${when.substring(1)}.',
        _short(text, 320),
        if (a.senderName != null) '(${a.senderName})',
      ].where((s) => s.isNotEmpty).join(' '),
      place: a.areaDesc.isEmpty ? null : _short(a.areaDesc, 60),
      point: a.center,
      url: a.web != null && a.web!.startsWith('http') ? a.web : null,
      at: a.onset ?? a.sent ?? now,
      distanceKm: km,
    );
  }

  /// Gravedad CAP → nivel. El color oficial (amarillo, naranja, rojo)
  /// manda si viene, porque es lo que la gente conoce.
  static WorldLevel capLevel(String severity, String? colour) {
    final c = (colour ?? '').toLowerCase();
    if (c.contains('rojo') || c.contains('red')) return WorldLevel.critical;
    if (c.contains('naranja') || c.contains('orange')) return WorldLevel.high;
    if (c.contains('amarillo') || c.contains('yellow')) return WorldLevel.elevated;
    return switch (severity) {
      'Extreme' => WorldLevel.critical,
      'Severe' => WorldLevel.high,
      'Moderate' => WorldLevel.elevated,
      _ => WorldLevel.low,
    };
  }

  /// Tipo de amenaza por palabras del aviso (español e inglés).
  static WorldHazard capHazard(String text) {
    final t = text.toLowerCase();
    bool has(List<String> words) => words.any(t.contains);
    if (has(['tsunami', 'maremoto'])) return WorldHazard.tsunami;
    if (has(['terremoto', 'earthquake', 'sism'])) return WorldHazard.earthquake;
    if (has(['volc'])) return WorldHazard.volcano;
    if (has(['incendio', 'forest fire', 'wildfire', 'fire danger', 'fire weather'])) return WorldHazard.wildfire;
    if (has(['huracán', 'hurricane', 'ciclón', 'cyclone', 'typhoon'])) return WorldHazard.cyclone;
    if (has(['inunda', 'flood', 'crecida', 'avenida'])) return WorldHazard.flood;
    if (has(['nev', 'nieve', 'snow', 'hielo', 'ice', 'helada', 'frost', 'alud', 'avalanch', 'deshielo'])) {
      return WorldHazard.snow;
    }
    if (has(['mínima', 'minima', 'frío', 'frio', 'cold', 'low temperature', 'low-temperature'])) {
      return WorldHazard.cold;
    }
    if (has(['máxima', 'maxima', 'calor', 'heat', 'high temperature', 'high-temperature'])) return WorldHazard.heat;
    if (has(['tormenta', 'thunder', 'lluvia', 'precipita', 'rain', 'granizo', 'hail'])) return WorldHazard.storm;
    if (has(['viento', 'wind', 'galerna', 'tornado', 'gale'])) return WorldHazard.wind;
    return WorldHazard.other;
  }

  // ----------------------------------------------------------------- EMSC --

  /// Radio de búsqueda de terremotos cercanos (grados ≈ 330 km).
  static const emscRadiusDeg = 3.0;

  static Uri emscUri(GeoPoint here, DateTime now) {
    final since = now.toUtc().subtract(const Duration(days: 3)).toIso8601String().substring(0, 19);
    return Uri.parse(
      'https://www.seismicportal.eu/fdsnws/event/1/query?format=json'
      '&lat=${here.lat.toStringAsFixed(3)}&lon=${here.lon.toStringAsFixed(3)}'
      '&maxradius=$emscRadiusDeg&minmag=2.5&starttime=$since&limit=50&orderby=time',
    );
  }

  static List<WorldItem> parseEmsc(Object? json, GeoPoint here) {
    final out = <WorldItem>[];
    final features = json is Map ? json['features'] : null;
    for (final f in features is List ? features : const []) {
      if (f is! Map) continue;
      final p = f['properties'];
      if (p is! Map) continue;
      final mag = _num(p['mag']);
      final lat = _num(p['lat']);
      final lon = _num(p['lon']);
      final at = _date(p['time'] is String ? p['time'] as String : null);
      final unid = p['unid'] is String ? p['unid'] as String : (f['id'] is String ? f['id'] as String : null);
      if (mag == null || lat == null || lon == null || at == null || unid == null) continue;
      final point = GeoPoint(lat, lon);
      final km = Geo.distanceM(here, point) / 1000;
      final level = quakeLevel(mag, km);
      final depth = _num(p['depth']);
      final region = p['flynn_region'] is String ? _title(p['flynn_region'] as String) : null;
      out.add(
        WorldItem(
          id: 'emsc:$unid',
          feed: 'emsc',
          hazard: WorldHazard.earthquake,
          level: level,
          title: 'Terremoto M${mag.toStringAsFixed(1).replaceAll('.', ',')}',
          detail: [if (depth != null) 'Profundidad ${depth.round()} km.', _felt(mag)].join(' '),
          place: region,
          point: point,
          url: 'https://www.seismicportal.eu/eventdetails.html?unid=${Uri.encodeComponent(unid)}',
          at: at,
          distanceKm: km,
        ),
      );
    }
    return out;
  }

  /// Nivel de un terremoto según lo que puede notarse donde estás.
  static WorldLevel quakeLevel(double mag, double km) {
    if (mag >= 6.5 && km <= 150) return WorldLevel.critical;
    if ((mag >= 4.5 && km <= 150) || (mag >= 5.5 && km <= 300)) return WorldLevel.high;
    if ((mag >= 3.5 && km <= 100) || (mag >= 4.5 && km <= 300)) return WorldLevel.elevated;
    return WorldLevel.low;
  }

  static String _felt(double mag) => mag < 3
      ? 'Casi nunca se nota.'
      : mag < 4
      ? 'Puede notarse cerca del epicentro; sin daños.'
      : mag < 5
      ? 'Se nota en la zona; daños leves posibles en construcciones débiles.'
      : 'Puede causar daños. Aléjate de fachadas y revisa grietas, gas y agua.';

  // ---------------------------------------------------------------- FIRMS --

  /// Focos de calor a más de esta distancia no se muestran.
  static const fireKm = 30.0;

  /// Ficheros de las últimas 24 h por región (NOAA-20 VIIRS, sin clave).
  /// Se omite el de África del norte y central: pesa más de 4 MB.
  static const _fireRegions = <(String, double, double, double, double)>[
    // (nombre, latMin, latMax, lonMin, lonMax)
    ('Europe', 25, 72, -27, 45),
    ('Canada', 49, 84, -141, -52),
    ('Alaska', 51, 72, -180, -129),
    ('USA_contiguous_and_Hawaii', 24, 50, -125, -66),
    ('USA_contiguous_and_Hawaii', 18, 23, -161, -154),
    ('Central_America', 7, 33, -118, -58),
    ('South_America', -56, 13, -82, -34),
    ('Southern_Africa', -35, -10, 10, 42),
    ('South_Asia', 5, 38, 60, 98),
    ('SouthEast_Asia', -11, 28, 92, 142),
    ('Australia_NewZealand', -48, -9, 110, 180),
    ('Russia_Asia', 35, 82, 45, 180),
  ];

  /// Null si tu zona no tiene fichero regional ligero.
  static Uri? firmsUri(GeoPoint here) {
    for (final (name, la0, la1, lo0, lo1) in _fireRegions) {
      if (here.lat >= la0 && here.lat <= la1 && here.lon >= lo0 && here.lon <= lo1) {
        return Uri.parse(
          'https://firms.modaps.eosdis.nasa.gov/data/active_fire/noaa-20-viirs-c2/csv/J1_VIIRS_C2_${name}_24h.csv',
        );
      }
    }
    return null;
  }

  /// Focos a menos de [fireKm], agrupados (un incendio da varios focos).
  static List<WorldItem> parseFirms(String csv, GeoPoint here, DateTime now) {
    final lines = csv.split('\n');
    if (lines.isEmpty) return const [];
    final head = lines.first.trim().split(',');
    final iLat = head.indexOf('latitude');
    final iLon = head.indexOf('longitude');
    final iDate = head.indexOf('acq_date');
    final iTime = head.indexOf('acq_time');
    final iConf = head.indexOf('confidence');
    final iFrp = head.indexOf('frp');
    if (iLat < 0 || iLon < 0) return const [];

    final spots = <({GeoPoint p, double km, double frp, DateTime? at})>[];
    for (final line in lines.skip(1)) {
      final c = line.trim().split(',');
      if (c.length < head.length) continue;
      if (iConf >= 0 && c[iConf].trim().toLowerCase().startsWith('l')) continue; // baja confianza
      final lat = double.tryParse(c[iLat]);
      final lon = double.tryParse(c[iLon]);
      if (lat == null || lon == null) continue;
      final p = GeoPoint(lat, lon);
      final km = Geo.distanceM(here, p) / 1000;
      if (km > fireKm) continue;
      DateTime? at;
      if (iDate >= 0 && iTime >= 0) {
        final t = c[iTime].trim().padLeft(4, '0');
        at = DateTime.tryParse('${c[iDate].trim()}T${t.substring(0, 2)}:${t.substring(2, 4)}:00Z');
      }
      spots.add((p: p, km: km, frp: iFrp >= 0 ? double.tryParse(c[iFrp]) ?? 0 : 0, at: at));
    }
    spots.sort((a, b) => a.km.compareTo(b.km));

    // Grupos de focos a menos de 3 km del primero del grupo.
    final groups = <List<({GeoPoint p, double km, double frp, DateTime? at})>>[];
    for (final s in spots) {
      final g = groups.where((g) => Geo.distanceM(g.first.p, s.p) < 3000).firstOrNull;
      g == null ? groups.add([s]) : g.add(s);
    }

    return [
      for (final g in groups)
        () {
          final first = g.first;
          final frp = g.map((s) => s.frp).reduce(max);
          final at = g.map((s) => s.at).nonNulls.fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
          final strong = g.length >= 2 || frp >= 15;
          final n = g.length;
          return WorldItem(
            id: 'firms:${(first.p.lat * 20).round()}:${(first.p.lon * 20).round()}',
            feed: 'firms',
            hazard: WorldHazard.wildfire,
            level: first.km <= 10 && strong ? WorldLevel.elevated : WorldLevel.low,
            title: 'Posible fuego (satélite)',
            detail:
                '${n == 1 ? '1 foco de calor' : '$n focos de calor'} visto${n == 1 ? '' : 's'} desde satélite '
                'en las últimas 24 h. Puede ser un incendio, una quema agrícola o calor de una industria: '
                'confírmalo antes de actuar.',
            place: 'A ${first.km < 1 ? 'menos de 1' : first.km.round()} km de ti',
            point: first.p,
            url: 'https://firms.modaps.eosdis.nasa.gov/map/#d:24hrs;@${first.p.lon},${first.p.lat},11z',
            at: at ?? now,
            distanceKm: first.km,
          );
        }(),
    ];
  }

  // -------------------------------------------------------------- comunes --

  /// "sáb 19/12 12:00" en hora local del teléfono.
  static String fmtLocal(DateTime t) {
    final l = t.toLocal();
    const days = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
    String two(int v) => v.toString().padLeft(2, '0');
    return '${days[l.weekday - 1]} ${l.day}/${l.month} ${two(l.hour)}:${two(l.minute)}';
  }

  static Iterable<XmlElement> _kids(XmlElement e, String name) => e.childElements.where((c) => c.localName == name);

  static String? _text(XmlElement e, String name) {
    final t = _kids(e, name).firstOrNull?.innerText.trim();
    return t == null || t.isEmpty ? null : t;
  }

  /// "lat,lon lat,lon ..." (orden CAP: latitud primero).
  static List<GeoPoint> _ring(String s) => [
    for (final pair in s.trim().split(RegExp(r'\s+')))
      if (pair.split(',') case [final a, final b])
        if ((double.tryParse(a), double.tryParse(b)) case (final lat?, final lon?)) GeoPoint(lat, lon),
  ];

  /// "lat,lon radioKm".
  static (GeoPoint, double)? _circle(String s) {
    final parts = s.trim().split(RegExp(r'\s+'));
    if (parts.length != 2) return null;
    final c = _ring(parts[0]);
    final r = double.tryParse(parts[1]);
    return c.length == 1 && r != null ? (c.first, r) : null;
  }

  static DateTime? _date(String? s) => s == null ? null : DateTime.tryParse(s)?.toUtc();

  static double? _num(Object? v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);

  static String _short(String s, int max) => s.length <= max ? s : '${s.substring(0, max - 1).trimRight()}…';

  /// "STRAIT OF GIBRALTAR" → "Strait of Gibraltar".
  static String _title(String s) {
    const small = {'of', 'the', 'and', 'de', 'del', 'la'};
    final words = s.toLowerCase().split(' ');
    return [
      for (var i = 0; i < words.length; i++)
        if (i > 0 && small.contains(words[i]) || words[i].isEmpty)
          words[i]
        else
          '${words[i][0].toUpperCase()}${words[i].substring(1)}',
    ].join(' ');
  }

  /// FNV-1a de 32 bits: id corto y estable entre ejecuciones.
  static String _hash(String s) {
    var h = 0x811c9dc5;
    for (final c in s.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xffffffff;
    }
    return h.toRadixString(36);
  }
}

/// Un aviso oficial (CAP 1.2), ya reducido a lo que se usa.
class CapAlert {
  const CapAlert({
    required this.identifier,
    required this.sender,
    required this.event,
    required this.severity,
    required this.areaDesc,
    this.eventCode = '',
    this.senderName,
    this.headline,
    this.description,
    this.instruction,
    this.colour,
    this.sent,
    this.onset,
    this.expires,
    this.web,
    this.polygons = const [],
    this.circles = const [],
  });

  final String identifier;
  final String sender;
  final String? senderName;
  final String event;
  final String eventCode;
  final String? headline;
  final String? description;
  final String? instruction;

  /// Extreme, Severe, Moderate, Minor o Unknown.
  final String severity;

  /// Color oficial si la fuente lo da (AEMET, MeteoAlarm).
  final String? colour;
  final DateTime? sent;
  final DateTime? onset;
  final DateTime? expires;
  final String? web;
  final String areaDesc;
  final List<List<GeoPoint>> polygons;
  final List<(GeoPoint, double)> circles;

  bool get hasArea => polygons.isNotEmpty || circles.isNotEmpty;

  /// Centro aproximado de la zona (para el mapa).
  GeoPoint? get center {
    if (polygons.isNotEmpty) {
      final ring = polygons.first;
      final lat = ring.map((p) => p.lat).reduce((a, b) => a + b) / ring.length;
      final lon = ring.map((p) => p.lon).reduce((a, b) => a + b) / ring.length;
      return GeoPoint(lat, lon);
    }
    return circles.isEmpty ? null : circles.first.$1;
  }

  /// 0 si estás dentro de la zona; si no, km hasta su borde (aprox. por
  /// vértices). Null si el aviso no trae zona.
  double? distanceKm(GeoPoint here) {
    if (!hasArea) return null;
    var best = double.infinity;
    for (final ring in polygons) {
      if (contains(ring, here)) return 0;
      for (final v in ring) {
        best = min(best, Geo.distanceM(here, v) / 1000);
      }
    }
    for (final (c, r) in circles) {
      final d = Geo.distanceM(here, c) / 1000;
      if (d <= r) return 0;
      best = min(best, d - r);
    }
    return best;
  }

  /// Punto dentro de polígono (rayo horizontal).
  static bool contains(List<GeoPoint> ring, GeoPoint p) {
    var inside = false;
    for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      final a = ring[i];
      final b = ring[j];
      if ((a.lat > p.lat) != (b.lat > p.lat) && p.lon < (b.lon - a.lon) * (p.lat - a.lat) / (b.lat - a.lat) + a.lon) {
        inside = !inside;
      }
    }
    return inside;
  }
}
