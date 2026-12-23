import 'dart:convert';
import 'dart:math';

import 'package:xml/xml.dart';

import '../../../core/cbrn.dart';
import '../../../core/geo.dart';
import '../../../core/watch.dart';
import '../net.dart';
import '../part.dart';
import '../store.dart';
import 'sources.dart';

/// Una lectura tal como la da la red.
class RadReading {
  const RadReading({
    required this.id,
    required this.name,
    required this.lat,
    required this.lon,
    required this.nsv,
    required this.at,
    required this.country,
  });
  final String id;
  final String name;
  final double lat;
  final double lon;

  /// Nanosieverts por hora.
  final int nsv;
  final DateTime at;
  final String country;
}

/// Una red de estaciones: dónde se pide y cómo se lee.
class RadNetwork {
  const RadNetwork({required this.key, required this.label, required this.source, required this.uri, required this.parse});
  final String key;
  final String label;
  final IntelSource source;
  final Uri uri;
  final List<RadReading> Function(String body) parse;
}

/// Lectura pura de cada red.
abstract final class RadParse {
  static final telerad = RadNetwork(
    key: 'be',
    label: 'Telerad',
    source: CbrnSources.telerad,
    uri: Uri.parse(
      'https://services2.arcgis.com/u7PyKqO7hEPx3GAs/arcgis/rest/services/Station_WebProj2_1_PROD/FeatureServer/0/query'
      '?where=1%3D1&outFields=Id,Name,Location,Lat,Lon,Unite,Station_Value,Date_Time,StationType'
      '&returnGeometry=false&f=json',
    ),
    parse: parseTelerad,
  );
  static final bfs = RadNetwork(
    key: 'de',
    label: 'BfS',
    source: CbrnSources.bfs,
    uri: Uri.parse(
      'https://www.imis.bfs.de/ogc/opendata/ows?service=WFS&version=1.1.0&request=GetFeature'
      '&typeName=opendata:odlinfo_odl_1h_latest&outputFormat=application/json',
    ),
    parse: parseBfs,
  );
  static final stuk = RadNetwork(
    key: 'fi',
    label: 'STUK',
    source: CbrnSources.stuk,
    uri: Uri.parse(
      'https://opendata.fmi.fi/wfs?service=WFS&version=2.0.0&request=getFeature'
      '&storedquery_id=stuk::observations::external-radiation::latest::multipointcoverage',
    ),
    parse: parseStuk,
  );
  static final all = [telerad, bfs, stuk];

  /// Solo aire (tipo L) en microsieverts; las de agua (W) cuentan pulsos.
  static List<RadReading> parseTelerad(String body) => [
    for (final f in _list(_json(body), 'features'))
      if (f is Map)
        if (f['attributes'] case final Map a)
          if (a['StationType'] == 'L' && a['Unite'] == 'microSv/h')
            ?_reading(
              id: 'be:${a['Id']}',
              name: '${a['Location'] ?? a['Name'] ?? ''}',
              lat: a['Lat'],
              lon: a['Lon'],
              micro: a['Station_Value'],
              at: DateTime.tryParse('${a['Date_Time']}'.replaceFirst(' UTC', 'Z')),
              country: 'BE',
            ),
  ];

  static List<RadReading> parseBfs(String body) => [
    for (final f in _list(_json(body), 'features'))
      if (f is Map)
        if ((f['properties'], f['geometry']) case (final Map p, final Map g))
          if (g['coordinates'] case [final num lon, final num lat, ...])
            if (p['unit'] == 'µSv/h' && p['site_status'] == 1)
              ?_reading(
                id: 'de:${p['kenn']}',
                name: '${p['name'] ?? ''}',
                lat: lat,
                lon: lon,
                micro: p['value'],
                at: DateTime.tryParse('${p['end_measure']}'),
                country: 'DE',
              ),
  ];

  /// Cobertura de puntos: una lista de posiciones con hora y otra de valores
  /// en el mismo orden.
  static List<RadReading> parseStuk(String body) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(body);
    } on XmlException {
      throw const WatchNetError('Respuesta no es XML');
    }
    List<double> nums(String name) => [
      for (final t in (doc.descendantElements.where((e) => e.localName == name).firstOrNull?.innerText ?? '').split(RegExp(r'\s+')))
        if (t.isNotEmpty) double.tryParse(t) ?? double.nan,
    ];
    final pos = nums('positions');
    final val = nums('doubleOrNilReasonTupleList');
    final n = pos.length ~/ 3;
    if (n == 0 || val.length < n) return const [];
    // Cuántos valores trae cada estación (tasa de dosis y su desviación).
    final width = val.length ~/ n;
    final names = [
      for (final l in doc.descendantElements.where((e) => e.localName == 'Location'))
        l.childElements
                .where((c) => c.localName == 'name' && (c.getAttribute('codeSpace') ?? '').endsWith('/name'))
                .firstOrNull
                ?.innerText
                .trim() ??
            '',
    ];
    return [
      for (var i = 0; i < n; i++)
        ?_reading(
          id: 'fi:${pos[i * 3]},${pos[i * 3 + 1]}',
          name: names.length == n && names[i].isNotEmpty ? names[i] : 'Finlandia',
          lat: pos[i * 3],
          lon: pos[i * 3 + 1],
          micro: val[i * width],
          at: pos[i * 3 + 2].isFinite
              ? DateTime.fromMillisecondsSinceEpoch((pos[i * 3 + 2] * 1000).round(), isUtc: true)
              : null,
          country: 'FI',
        ),
    ];
  }

  static RadReading? _reading({
    required String id,
    required String name,
    required Object? lat,
    required Object? lon,
    required Object? micro,
    required DateTime? at,
    required String country,
  }) {
    if (lat is! num || lon is! num || micro is! num || at == null) return null;
    // Cero o negativo es una estación que no mide: no es «sin radiación».
    if (!micro.isFinite || micro <= 0) return null;
    return RadReading(
      id: id,
      name: name,
      lat: lat.toDouble(),
      lon: lon.toDouble(),
      nsv: (micro * 1000).round(),
      at: at.toUtc(),
      country: country,
    );
  }

  static Object? _json(String body) {
    try {
      return jsonDecode(body);
    } on FormatException {
      throw const WatchNetError('Respuesta no es JSON');
    }
  }

  static List<Object?> _list(Object? j, String key) => j is Map && j[key] is List ? j[key] as List : const [];
}

/// Lo que se recuerda de cada estación: las últimas lecturas (para ver si la
/// subida dura) y muestras espaciadas de los últimos días (lo suyo de
/// siempre). Se guarda como JSON en el almacén del centro.
class RadMemory {
  RadMemory([Map<String, Object?>? json]) : json = json ?? {};

  /// `{at: última respuesta, s: {id: {n, la, lo, c, r: [[min, nSv]…], h: [nSv…], t, x}}}`
  final Map<String, Object?> json;

  static String partKey(String network) => 'cbrn:rad:$network';

  static RadMemory of(WatchStore s, String network) {
    final j = s.part(partKey(network));
    return RadMemory(j is Map ? {for (final e in j.entries) '${e.key}': e.value} : null);
  }

  /// Muestras espaciadas para la normalidad, y cuántas hacen falta (dos días).
  static const sampleEvery = Duration(hours: 6);
  static const keepSamples = 40;
  static const minSamples = 8;
  static const keepRecent = 6;

  /// Una estación suelta que lleva alta tres días tiene una normalidad nueva
  /// (obras, un aparato distinto): se vuelve a aprender. Las de un grupo
  /// confirmado, no.
  static const relearnAfter = Duration(hours: 72);

  DateTime? get at => DateTime.tryParse('${json['at']}');

  static int _min(DateTime t) => t.millisecondsSinceEpoch ~/ 60000;

  void update(List<RadReading> readings, DateTime now, {Set<String> locked = const {}}) {
    final old = json['s'] is Map ? json['s'] as Map : const {};
    final next = <String, Object?>{};
    for (final r in readings) {
      final prev = old[r.id];
      final recent = <List<int>>[
        if (prev is Map)
          for (final p in (prev['r'] as List? ?? const []))
            if (p case [final num m, final num v]) [m.toInt(), v.toInt()],
      ];
      var samples = <int>[
        if (prev is Map)
          for (final v in (prev['h'] as List? ?? const []))
            if (v is num) v.toInt(),
      ];
      var last = prev is Map ? (prev['t'] as num?)?.toInt() : null;
      var highSince = prev is Map ? (prev['x'] as num?)?.toInt() : null;
      final m = _min(r.at);
      if (recent.isEmpty || m > recent.last[0]) {
        recent.add([m, r.nsv]);
        while (recent.length > keepRecent) {
          recent.removeAt(0);
        }
        final high = r.nsv >= RadRules.limit(RadRules.usual(samples), samples);
        highSince = high ? (highSince ?? m) : null;
        if (high && !locked.contains(r.id) && m - highSince! >= relearnAfter.inMinutes) {
          samples = [];
          highSince = null;
          last = null;
        }
        // Lo que se sale de lo suyo no entra en lo normal.
        if (highSince == null && (last == null || m - last >= sampleEvery.inMinutes)) {
          samples.add(r.nsv);
          last = m;
          if (samples.length > keepSamples) samples.removeAt(0);
        }
      }
      next[r.id] = {
        'n': r.name,
        'la': r.lat,
        'lo': r.lon,
        'c': r.country,
        'r': recent,
        'h': samples,
        't': ?last,
        'x': ?highSince,
      };
    }
    // Una estación que hoy no sale se conserva unos días: puede volver.
    for (final e in old.entries) {
      final v = e.value;
      if (next.containsKey(e.key) || v is! Map) continue;
      final rec = v['r'];
      if (rec is List && rec.isNotEmpty && rec.last is List) {
        final m = (rec.last as List).first;
        if (m is num && _min(now) - m < const Duration(days: 10).inMinutes) next['${e.key}'] = v;
      }
    }
    json['at'] = now.toUtc().toIso8601String();
    json['s'] = next;
  }

  List<RadTrack> tracks(String label) {
    final s = json['s'];
    if (s is! Map) return const [];
    final out = <RadTrack>[];
    for (final e in s.entries) {
      final v = e.value;
      if (v is! Map) continue;
      final recent = [
        for (final p in (v['r'] as List? ?? const []))
          if (p case [final num m, final num x])
            (at: DateTime.fromMillisecondsSinceEpoch(m.toInt() * 60000, isUtc: true), nsv: x.toInt()),
      ];
      final la = v['la'], lo = v['lo'];
      if (recent.isEmpty || la is! num || lo is! num) continue;
      out.add(
        RadTrack(
          id: '${e.key}',
          network: label,
          name: '${v['n'] ?? ''}',
          country: '${v['c'] ?? ''}',
          point: GeoPoint(la.toDouble(), lo.toDouble()),
          recent: recent,
          samples: [
            for (final x in (v['h'] as List? ?? const []))
              if (x is num) x.toInt(),
          ],
        ),
      );
    }
    return out;
  }
}

/// Una estación con su historia corta.
class RadTrack {
  RadTrack({
    required this.id,
    required this.network,
    required this.name,
    required this.country,
    required this.point,
    required this.recent,
    required this.samples,
  });
  final String id;
  final String network;
  final String name;
  final String country;
  final GeoPoint point;

  /// De la más vieja a la más nueva.
  final List<({DateTime at, int nsv})> recent;
  final List<int> samples;

  late final int? usual = RadRules.usual(samples);
  late final int limit = RadRules.limit(usual, samples);
  int get nsv => recent.last.nsv;
  DateTime get at => recent.last.at;
  bool get high => nsv >= limit;
  bool fresh(DateTime now) => now.difference(at) <= RadRules.maxAge;

  /// Desde cuándo está alta sin bajar (null: no lo está).
  DateTime? get highSince {
    DateTime? s;
    for (final r in recent.reversed) {
      if (r.nsv < limit) break;
      s = r.at;
    }
    return s;
  }

  /// Al menos dos lecturas seguidas, separadas casi una hora o más.
  bool get persistent {
    final s = highSince;
    return s != null && at.difference(s) >= RadRules.minSpan;
  }

  RadStation station(GeoPoint? here) => RadStation(
    id: id,
    network: network,
    name: name,
    country: country,
    lat: point.lat,
    lon: point.lon,
    nsv: nsv,
    at: at,
    usual: usual,
    limit: usual == null ? null : limit,
    high: high,
    km: here == null ? null : Geo.distanceM(here, point) / 1000,
  );
}

/// Un grupo de vecinas altas, antes de decidir si cuenta.
class RadGroup {
  RadGroup(this.tracks);
  final List<RadTrack> tracks;

  late final GeoPoint center = GeoPoint(
    tracks.map((t) => t.point.lat).reduce((a, b) => a + b) / tracks.length,
    tracks.map((t) => t.point.lon).reduce((a, b) => a + b) / tracks.length,
  );
  String get key => RadRules.placeKey(center);
}

enum RadVerdict {
  confirmed,

  /// Ha llovido hace poco: la lluvia arrastra radón y sube el gamma sola.
  rain,

  /// No sabemos si ha llovido: no se afirma nada.
  rainUnknown,

  /// Más de media red sube a la vez: parece un cambio de cálculo o un fallo.
  networkWide,
}

/// Las reglas, sin red ni disco.
///
/// Las cifras son criterio propio y prudente (no hay un umbral oficial
/// publicado para esto): mejor callar una subida pequeña que asustar por una
/// tormenta.
abstract final class RadRules {
  /// Una lectura más vieja que esto no dice cómo está ahora.
  static const maxAge = Duration(hours: 4);
  static const minSpan = Duration(minutes: 50);

  /// Vecinas: a menos de esto una de otra.
  static const neighbourKm = 50.0;
  static const minStations = 3;

  /// Lo que se considera «cerca de ti».
  static const nearKm = 150.0;

  /// Si la estación viva más cercana está más lejos que esto, no hablamos de
  /// tu zona.
  static const blindKm = 60.0;

  /// Sin historia, solo cuenta algo muy por encima de lo natural.
  static const absoluteLimit = 600;

  static const rainMm = 0.2;

  static int? usual(List<int> samples) => samples.length < RadMemory.minSamples ? null : median(samples);

  static int median(List<int> v) {
    final s = [...v]..sort();
    return s.length.isOdd ? s[s.length ~/ 2] : ((s[s.length ~/ 2 - 1] + s[s.length ~/ 2]) / 2).round();
  }

  /// Límite propio de la estación: su mediana más un margen que respeta lo
  /// que ella misma suele moverse.
  static int limit(int? usual, List<int> samples) {
    if (usual == null) return absoluteLimit;
    final mad = median([for (final x in samples) (x - usual).abs()]);
    return usual + [40, (usual * 0.5).round(), (5 * 1.4826 * mad).round()].reduce(max);
  }

  static String placeKey(GeoPoint p) => '${(p.lat * 2).round() / 2},${(p.lon * 2).round() / 2}';

  /// Grupos de tres o más vecinas, con lectura reciente y altas dos veces
  /// seguidas.
  static List<RadGroup> groups(List<RadTrack> tracks, DateTime now) {
    final left = [for (final t in tracks) if (t.fresh(now) && t.high && t.persistent) t];
    final out = <RadGroup>[];
    while (left.isNotEmpty) {
      final g = [left.removeLast()];
      for (var i = 0; i < g.length; i++) {
        left.removeWhere((t) {
          final near = Geo.distanceM(g[i].point, t.point) <= neighbourKm * 1000;
          if (near) g.add(t);
          return near;
        });
      }
      if (g.length >= minStations) out.add(RadGroup(g));
    }
    return out;
  }

  /// Redes en las que más de la mitad sube a la vez.
  static Set<String> suspicious(List<RadTrack> tracks, DateTime now) {
    final n = <String, int>{}, up = <String, int>{};
    for (final t in tracks) {
      if (!t.fresh(now)) continue;
      n[t.network] = (n[t.network] ?? 0) + 1;
      if (t.high) up[t.network] = (up[t.network] ?? 0) + 1;
    }
    return {for (final e in up.entries) if (n[e.key]! >= 20 && e.value * 2 > n[e.key]!) e.key};
  }

  /// [mm]: lluvia de las últimas cuatro horas en la zona (null: no se sabe).
  static RadVerdict judge(RadGroup g, {required double? mm, Set<String> suspicious = const {}}) {
    if (g.tracks.every((t) => suspicious.contains(t.network))) return RadVerdict.networkWide;
    if (mm != null && mm < rainMm) return RadVerdict.confirmed;
    // La lluvia no explica cuatro veces lo normal y 300 nSv/h de más.
    final strong = [
      for (final t in g.tracks)
        if (t.usual case final u? when t.nsv >= u * 4 && t.nsv - u >= 300) t,
    ];
    if (strong.length >= minStations) return RadVerdict.confirmed;
    return mm == null ? RadVerdict.rainUnknown : RadVerdict.rain;
  }
}

/// Recoge una red. No guarda observaciones (serían miles al día): pone al día
/// la memoria de estaciones.
class RadiationCollector implements Collector {
  RadiationCollector(this.network);
  final RadNetwork network;

  @override
  String get id => network.source.id;
  @override
  List<IntelSource> get sources => [network.source];
  @override
  Speed get speed => Speed.medium;
  @override
  bool get heavy => false;

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final readings = network.parse(await c.net.text(network.uri, accept: 'application/json, text/xml, */*'));
    final live = [for (final r in readings) if (c.now.difference(r.at) <= RadRules.maxAge) r];
    // Responder con lecturas viejas o vacías es no responder.
    if (live.isEmpty) throw const WatchNetError('Sin lecturas recientes');
    final mem = RadMemory.of(c.store, network.key)..update(readings, c.now, locked: lockedIn(c.store));
    c.store.setPart(RadMemory.partKey(network.key), mem.json);
    return const [];
  }

  static const lockedKey = 'cbrn:rad:locked';

  /// Estaciones de grupos confirmados: no se les cambia la normalidad.
  static Set<String> lockedIn(WatchStore s) => {for (final x in (s.part(lockedKey) as List? ?? const [])) '$x'};
}

/// La lluvia de las últimas horas, solo donde un grupo de estaciones ha
/// subido (sin candidatos no gasta datos).
class RainCollector implements Collector {
  static const wantKey = 'cbrn:rain:want';
  static const gotKey = 'cbrn:rain:got';
  static const validFor = Duration(minutes: 100);

  @override
  String get id => CbrnSources.rain.id;
  @override
  List<IntelSource> get sources => const [CbrnSources.rain];
  @override
  Speed get speed => Speed.fast;
  @override
  bool get heavy => false;

  static Uri uri(GeoPoint p) => Uri.https('api.open-meteo.com', '/v1/forecast', {
    'latitude': p.lat.toStringAsFixed(2),
    'longitude': p.lon.toStringAsFixed(2),
    'hourly': 'precipitation',
    'past_hours': '4',
    'forecast_hours': '1',
    'timezone': 'UTC',
  });

  /// Milímetros sumados; null si falta algún dato (mejor no saber que
  /// suponer que estaba seco).
  static double? parse(Object? j) {
    final h = j is Map ? j['hourly'] : null;
    final v = h is Map ? h['precipitation'] : null;
    if (v is! List || v.length < 4 || v.any((x) => x is! num)) return null;
    return v.cast<num>().fold<double>(0, (a, b) => a + b);
  }

  static double? known(WatchStore s, String key, DateTime now) {
    final g = s.part(gotKey);
    final e = g is Map ? g[key] : null;
    if (e is! Map) return null;
    final at = DateTime.tryParse('${e['at']}');
    if (at == null || now.difference(at) > validFor) return null;
    return (e['mm'] as num?)?.toDouble();
  }

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final want = c.store.part(wantKey);
    if (want is! Map || want.isEmpty) return const [];
    final got = <String, Object?>{};
    WatchNetError? failed;
    for (final e in want.entries.take(5)) {
      if (e.value case [final num lat, final num lon]) {
        try {
          final mm = parse(await c.net.json(uri(GeoPoint(lat.toDouble(), lon.toDouble()))));
          if (mm != null) got['${e.key}'] = {'mm': mm, 'at': c.now.toUtc().toIso8601String()};
        } on WatchNetError catch (x) {
          failed = x;
        }
      }
    }
    c.store.setPart(gotKey, got);
    if (got.isEmpty && failed != null) throw failed;
    return const [];
  }
}
