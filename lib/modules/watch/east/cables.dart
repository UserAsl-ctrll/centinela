import 'dart:math';

import '../../../core/watch.dart';
import '../part.dart';

/// Un cable o gasoducto submarino (trazado APROXIMADO, por tramos).
class Seabed {
  const Seabed(this.id, this.name, this.kind, this.path);
  final String id;
  final String name;
  final String kind;

  /// Puntos (lat, lon) del trazado.
  final List<(double, double)> path;
}

/// Barcos casi parados encima de cables del golfo de Finlandia (datos AIS
/// abiertos de Digitraffic, Finlandia).
///
/// Un barco que echa el ancla o se queda a la deriva horas sobre un cable,
/// fuera de puerto, es el patrón de los daños de 2023–2025 (Balticconnector,
/// Estlink 2). Son objetos, no personas: no se guarda ni nombre ni
/// identificador del barco (solo una huella temporal para medir cuánto
/// lleva ahí, que se borra a las 48 h).
class CablesCollector implements Collector {
  static const source = IntelSource(
    id: 'east-ais',
    name: 'Barcos sobre cables (Centinela con AIS de Digitraffic)',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.sensor,
    reliability: Reliability.b,
    url: 'https://www.digitraffic.fi/en/marine-traffic/',
    country: 'FI',
    license: 'Digitraffic (Fintraffic), datos abiertos',
  );

  /// Trazados aproximados (dominio público: mapas de los operadores).
  static const lines = [
    Seabed('balticconnector', 'Balticconnector', 'gasoducto', [(60.05, 24.05), (59.75, 24.10), (59.36, 24.05)]),
    Seabed('estlink1', 'Estlink 1', 'cable eléctrico', [(60.17, 24.55), (59.80, 24.55), (59.42, 24.55)]),
    Seabed('estlink2', 'Estlink 2', 'cable eléctrico', [(60.30, 25.85), (59.95, 26.20), (59.55, 26.50)]),
    Seabed('clion1', 'C-Lion1 (Helsinki–Rostock)', 'cable de datos', [(60.10, 24.90), (59.85, 23.80), (59.55, 22.40), (59.10, 21.20)]),
    Seabed('eesf2', 'Cables de datos Helsinki–Tallin', 'cable de datos', [(60.15, 24.95), (59.80, 24.85), (59.45, 24.75)]),
  ];

  /// Distancia máxima al trazado para contar como "encima" (km).
  static const corridorKm = 3.0;

  /// Por debajo de esto, casi parado (nudos).
  static const slowKnots = 1.5;

  /// Horas encima para que cuente.
  static const minHours = 3;

  static final uri = Uri.parse('https://meri.digitraffic.fi/api/ais/v1/locations?latitude=59.8&longitude=25.0&radius=90');

  @override
  String get id => source.id;
  @override
  Speed get speed => Speed.medium;
  @override
  bool get heavy => false;
  @override
  List<IntelSource> get sources => const [source];

  static double _km((double, double) a, (double, double) b) {
    const r = 6371.0;
    final dLat = (b.$1 - a.$1) * pi / 180, dLon = (b.$2 - a.$2) * pi / 180;
    final h = pow(sin(dLat / 2), 2) + cos(a.$1 * pi / 180) * cos(b.$1 * pi / 180) * pow(sin(dLon / 2), 2);
    return 2 * r * asin(sqrt(h));
  }

  /// Distancia de un punto a un tramo (km), en plano local (vale a esta escala).
  static double distanceKm((double, double) p, (double, double) a, (double, double) b) {
    final k = cos(p.$1 * pi / 180);
    final ax = (a.$2 - p.$2) * k, ay = a.$1 - p.$1, bx = (b.$2 - p.$2) * k, by = b.$1 - p.$1;
    final dx = bx - ax, dy = by - ay;
    final len2 = dx * dx + dy * dy;
    final t = len2 == 0 ? 0.0 : min(1.0, max(0.0, -(ax * dx + ay * dy) / len2));
    final cx = ax + t * dx, cy = ay + t * dy;
    return _km((0, 0), (cy, cx));
  }

  /// El cable bajo un punto, si lo hay.
  static Seabed? over(double lat, double lon) {
    for (final s in lines) {
      for (var i = 0; i + 1 < s.path.length; i++) {
        if (distanceKm((lat, lon), s.path[i], s.path[i + 1]) <= corridorKm) return s;
      }
    }
    return null;
  }

  /// Barcos casi parados sobre un cable en esta respuesta: (huella, cable).
  /// Los amarrados (estado AIS 5) no cuentan: eso es puerto.
  static List<({String key, Seabed line})> slowOver(Object? json) {
    final feats = (json is Map ? json['features'] : null) as List? ?? const [];
    final out = <({String key, Seabed line})>[];
    for (final f in feats.whereType<Map<dynamic, dynamic>>()) {
      final g = f['geometry'];
      final p = f['properties'];
      if (g is! Map || p is! Map) continue;
      final c = g['coordinates'];
      if (c is! List || c.length < 2 || c[0] is! num || c[1] is! num) continue;
      final sog = p['sog'];
      if (sog is! num || sog > slowKnots || p['navStat'] == 5) continue;
      final line = over((c[1] as num).toDouble(), (c[0] as num).toDouble());
      if (line == null) continue;
      out.add((key: stableId('v', '${p['mmsi'] ?? f['mmsi']}'), line: line));
    }
    return out;
  }

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final json = await c.net.json(uri, headers: const {'Digitraffic-User': 'Centinela/1.0', 'Accept-Encoding': 'gzip'});
    final now = c.now;
    // Huella → (cable, primera vez visto). Se olvida a las 48 h.
    final raw = c.store.part('east-ais');
    final seen = <String, ({String line, DateTime since})>{};
    if (raw is Map) {
      for (final e in raw.entries) {
        final v = e.value;
        final t = v is Map ? DateTime.tryParse('${v['t']}') : null;
        if (v is Map && t != null) seen['${e.key}'] = (line: '${v['l']}', since: t);
      }
    }
    final current = slowOver(json);
    final keep = <String, ({String line, DateTime since})>{};
    for (final v in current) {
      final prev = seen[v.key];
      keep[v.key] = (line: v.line.id, since: prev != null && prev.line == v.line.id ? prev.since : now);
    }
    keep.removeWhere((_, v) => now.difference(v.since).inHours > 48);
    c.store.setPart('east-ais', {
      for (final e in keep.entries) e.key: {'l': e.value.line, 't': e.value.since.toIso8601String()},
    });
    final out = <Observation>[];
    for (final s in lines) {
      final long = keep.values.where((v) => v.line == s.id && now.difference(v.since).inHours >= minHours).toList();
      if (long.isEmpty) continue;
      final hours = long.map((v) => now.difference(v.since).inHours).reduce(max);
      out.add(
        Observation(
          id: 'east-ais:${s.id}:${WatchDayKey.of(now)}',
          sourceId: id,
          at: now,
          title:
              '${long.length == 1 ? 'Un barco casi parado' : '${long.length} barcos casi parados'} sobre ${s.name} '
              '(${s.kind}) desde hace $hours h',
          summary:
              'Fuera de puerto, a menos de ${corridorKm.toStringAsFixed(0)} km del trazado aproximado y a menos de '
              '$slowKnots nudos. Puede ser fondeo por tiempo o espera; es también el patrón de los daños a cables '
              'de 2023–2025.',
          dimension: Dimension.eastFlank,
          countries: const {'FI', 'EE'},
          tags: {'seabed', 'cable:${s.id}', 'cable'},
          values: {'ships': long.length, 'hours': hours},
          url: 'https://www.digitraffic.fi/en/marine-traffic/',
        ),
      );
    }
    return out;
  }
}

/// Día (UTC) como texto corto, para ids estables por día.
abstract final class WatchDayKey {
  static String of(DateTime t) {
    final u = t.toUtc();
    return '${u.year}${u.month.toString().padLeft(2, '0')}${u.day.toString().padLeft(2, '0')}';
  }
}
