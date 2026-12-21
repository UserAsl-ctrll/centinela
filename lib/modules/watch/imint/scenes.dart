/// Pasadas nuevas sobre un sitio: Sentinel-1 GRD (radar, modo IW con VV)
/// agrupado por pista, y Sentinel-2 L2A (óptico) solo si el centro del sitio
/// está despejado. Primero se mira el catálogo (JSON pequeño): sin pasadas
/// nuevas no se gasta nada más.
library;

import '../../../core/imagery.dart';
import '../../../core/imint.dart';
import '../net.dart';
import 'budget.dart';

/// Una pasada del satélite sobre un sitio. Puede juntar varias escenas del
/// catálogo del mismo paso (cortes seguidos del radar, teselas vecinas del
/// óptico): la que más cubre va primero y las demás rellenan los huecos.
class ImintPass {
  const ImintPass({
    required this.sensor,
    required this.at,
    required this.items,
    this.track,
    this.cover = 1,
    this.cloud,
    this.offset = true,
    this.vh = false,
  });

  /// Para volver a pintar una pasada medida (antes y después de un cambio).
  factory ImintPass.fromMeasure(SceneMeasure m) => ImintPass(
    sensor: m.sensor,
    at: m.at,
    items: [m.sceneId],
    track: m.track,
    offset: !m.at.isBefore(PlanetaryComputer.offsetSince),
    vh: m.aux.isNotEmpty,
  );

  final ImintSensor sensor;

  /// Hora de la pasada (UTC).
  final DateTime at;

  /// Ids de las escenas en el catálogo, la que más cubre primero.
  final List<String> items;

  /// Radar: «asc:88», «desc:131». Óptico: null.
  final String? track;

  /// Fracción del recuadro que cubren (0–1), según la huella del catálogo.
  final double cover;

  /// Óptico: nubes en toda la escena (%), del catálogo.
  final double? cloud;

  /// Óptico: lleva el desplazamiento de +1000 (procesado 04.00 o posterior).
  final bool offset;

  /// Radar: trae también VH.
  final bool vh;

  /// La escena que da nombre a la medida.
  String get id => items.first;

  /// La serie con la que se compara (igual que [SceneMeasure.seriesKey]).
  String get seriesKey => sensor == ImintSensor.s1 ? 's1:${track ?? '?'}' : 's2';

  String get collection => sensor == ImintSensor.s1 ? PlanetaryComputer.radarCollection : PlanetaryComputer.collection;

  /// «Radar · 2/12/2026», «Óptico · 15/12/2026».
  String get label => '${sensor == ImintSensor.s1 ? 'Radar' : 'Óptico'} · ${at.day}/${at.month}/${at.year}';

  /// «asc:88» a partir de `sat:orbit_state` y `sat:relative_orbit`.
  static String trackOf(String? orbit, int? relative) {
    final dir = switch (orbit) {
      'ascending' => 'asc',
      'descending' => 'desc',
      _ => '?',
    };
    return '$dir:${relative ?? '?'}';
  }

  Map<String, Object?> toJson() => {
    'sensor': sensor.name,
    'at': at.toUtc().toIso8601String(),
    'items': items,
    'track': ?track,
    'cover': double.parse(cover.toStringAsFixed(3)),
    'cloud': ?cloud,
    'offset': offset,
    if (vh) 'vh': true,
  };

  static ImintPass? fromJson(Object? j) {
    if (j is! Map) return null;
    final sensor = ImintSensor.values.where((s) => s.name == j['sensor']).firstOrNull;
    final at = DateTime.tryParse('${j['at']}');
    final items = [for (final i in (j['items'] as List? ?? const [])) '$i'];
    if (sensor == null || at == null || items.isEmpty) return null;
    return ImintPass(
      sensor: sensor,
      at: at,
      items: items,
      track: j['track'] as String?,
      cover: (j['cover'] as num?)?.toDouble() ?? 1,
      cloud: (j['cloud'] as num?)?.toDouble(),
      offset: j['offset'] != false,
      vh: j['vh'] == true,
    );
  }
}

/// Una pasada que no se mide, y por qué.
class ImintSkip {
  const ImintSkip(this.id, this.at, this.why, {this.retry = false});
  final String id;
  final DateTime at;
  final String why;

  /// true: problema pasajero (servidor, demasiadas en una vuelta); se vuelve
  /// a mirar en la próxima. false: no vale (nubes, nieve, fuera).
  final bool retry;
}

/// Lo que hay de nuevo en un sitio.
class ImintFound {
  const ImintFound({this.radar = const [], this.optical = const [], this.tracks = const [], this.skipped = const []});

  /// Radar de las pistas elegidas, lo más antiguo primero.
  final List<ImintPass> radar;

  /// Óptico con el centro despejado, lo más antiguo primero.
  final List<ImintPass> optical;

  /// Pistas de radar elegidas («asc:88»…), como mucho [ImintScenes.maxTracks].
  final List<String> tracks;
  final List<ImintSkip> skipped;

  /// Todas las pasadas a medir, lo más antiguo primero.
  List<ImintPass> get all => [...radar, ...optical]..sort((a, b) => a.at.compareTo(b.at));
}

/// Busca en el catálogo STAC de Planetary Computer las pasadas sobre un sitio.
class ImintScenes {
  ImintScenes(this.net, {this.maxChecks = 6, this.maxPages = 3});
  final WatchNet net;

  /// Como mucho, cuántas pasadas ópticas se miran (nubes en el centro) por vuelta.
  final int maxChecks;

  /// Páginas del catálogo que se leen como mucho (200 escenas cada una).
  final int maxPages;

  /// Una pasada que cubre menos de esto del recuadro no se mide.
  static const minCover = 0.3;

  /// Pistas de radar que se siguen por sitio.
  static const maxTracks = 2;

  /// Óptico: fuera las escenas casi tapadas del todo (nubes en toda la escena).
  static const opticalFilter = 'eo:cloud_cover<=80';

  /// Pasadas de radar (Sentinel-1 GRD, IW, con VV) que tocan el recuadro.
  Future<List<ImintPass>> radarPasses(ImintSite site, DateTime from, DateTime to) async => passesFrom(
    await _features(
      PlanetaryComputer.boxItems(
        PlanetaryComputer.radarCollection,
        site.box,
        from,
        to,
        filter: PlanetaryComputer.radarFilter,
      ),
    ),
    site,
    ImintSensor.s1,
  );

  /// Pasadas ópticas (Sentinel-2 L2A) que tocan el recuadro.
  Future<List<ImintPass>> opticalPasses(ImintSite site, DateTime from, DateTime to) async => passesFrom(
    await _features(
      PlanetaryComputer.boxItems(PlanetaryComputer.collection, site.box, from, to, filter: opticalFilter),
    ),
    site,
    ImintSensor.s2,
  );

  /// Lo nuevo en el sitio entre [from] y [to]. [seen]: escenas ya medidas
  /// (conviene buscar desde unos días antes de la última medida: el
  /// catálogo a veces publica tarde). [tracks]: pistas que ya tienen serie;
  /// se mantienen y solo se completan hasta [maxTracks].
  Future<ImintFound> find(
    ImintSite site, {
    required DateTime from,
    required DateTime to,
    Set<String> seen = const {},
    Iterable<String> tracks = const [],
    bool radar = true,
    bool optical = true,
  }) async {
    bool fresh(ImintPass p) => !p.items.any(seen.contains);
    var r = <ImintPass>[];
    var chosen = <String>[];
    if (radar) {
      final all = await radarPasses(site, from, to);
      chosen = pickTracks(all, keep: tracks);
      r = [
        for (final p in all)
          if (chosen.contains(p.track) && fresh(p)) p,
      ];
    }
    final o = <ImintPass>[];
    final skipped = <ImintSkip>[];
    if (optical) {
      final candidates = [
        for (final p in await opticalPasses(site, from, to))
          if (fresh(p)) p,
      ]..sort((a, b) => b.at.compareTo(a.at));
      var checks = 0;
      for (final p in candidates) {
        if (checks >= maxChecks) {
          skipped.add(ImintSkip(p.id, p.at, 'sin mirar: demasiadas pasadas en esta vuelta', retry: true));
          continue;
        }
        checks++;
        try {
          final why = await centerProblem(site, p);
          if (why == null) {
            o.add(p);
          } else {
            skipped.add(ImintSkip(p.id, p.at, why));
          }
        } on ImintBudgetExceeded {
          rethrow;
        } on WatchNetError catch (e) {
          skipped.add(ImintSkip(p.id, p.at, 'no se pudieron mirar las nubes ($e)', retry: true));
        }
      }
    }
    r.sort((a, b) => a.at.compareTo(b.at));
    o.sort((a, b) => a.at.compareTo(b.at));
    return ImintFound(radar: r, optical: o, tracks: chosen, skipped: skipped);
  }

  /// Mira la clase SCL justo en el centro del sitio (`/item/point`): null si
  /// está despejado; si no, por qué no vale la pena bajar la pasada.
  Future<String?> centerProblem(ImintSite site, ImintPass p) async {
    final double? v;
    try {
      v = PlanetaryComputer.pointValue(await net.json(PlanetaryComputer.point(p.id, site.lat, site.lon)));
    } on WatchNetError catch (e) {
      if (e.status == 404) return 'sin datos en el centro';
      rethrow;
    }
    final c = v?.round();
    if (c == null || c == 0) return 'sin datos en el centro';
    if (PlanetaryComputer.sclCloud.contains(c)) return 'nubes en el centro';
    if (c == PlanetaryComputer.sclSnow) return 'nieve en el centro';
    if (!PlanetaryComputer.sclUsable.contains(c)) return 'píxel defectuoso en el centro';
    return null;
  }

  /// Las pistas que se siguen: primero las de [keep] (ya tienen serie) y
  /// luego las que más cubren el sitio de media (a igualdad, las que más
  /// pasan), hasta [max].
  static List<String> pickTracks(Iterable<ImintPass> radar, {int max = maxTracks, Iterable<String> keep = const []}) {
    final chosen = <String>[];
    for (final t in keep) {
      if (chosen.length < max && !chosen.contains(t)) chosen.add(t);
    }
    final sum = <String, double>{};
    final count = <String, int>{};
    for (final p in radar) {
      final t = p.track;
      if (t == null) continue;
      sum[t] = (sum[t] ?? 0) + p.cover;
      count[t] = (count[t] ?? 0) + 1;
    }
    double mean(String t) => sum[t]! / count[t]!;
    final ranked = sum.keys.toList()
      ..sort((a, b) {
        final c = mean(b).compareTo(mean(a));
        if (c != 0) return c;
        final n = count[b]!.compareTo(count[a]!);
        return n != 0 ? n : a.compareTo(b);
      });
    for (final t in ranked) {
      if (chosen.length >= max) break;
      if (!chosen.contains(t)) chosen.add(t);
    }
    return chosen;
  }

  /// Las pasadas de unas escenas STAC: las agrupa por paso del satélite
  /// (misma pista y menos de 5 minutos entre ellas) y calcula cuánto cubren
  /// del recuadro con la huella de cada escena. Fuera las que cubren menos
  /// de [minCover]. Lo más antiguo primero.
  static List<ImintPass> passesFrom(List<Object?> features, ImintSite site, ImintSensor sensor) {
    final radar = sensor == ImintSensor.s1;
    final scenes = {
      for (final s in PlanetaryComputer.parse({'features': features})) s.id: s,
    };
    final items = <_Item>[];
    final ids = <String>{};
    for (final f in features) {
      if (f is! Map) continue;
      final s = scenes[f['id']];
      final id = s?.id;
      if (s == null || id == null || s.radar != radar || !ids.add(id)) continue;
      final p = f['properties'];
      final mode = p is Map ? p['sar:instrument_mode'] : null;
      if (radar && mode != null && mode != 'IW') continue;
      final pol = p is Map ? p['sar:polarizations'] : null;
      final vh = radar && (pol is! List || pol.map((e) => '$e'.toUpperCase()).contains('VH'));
      items.add(
        _Item(
          id: id,
          scene: s,
          at: s.at ?? s.day,
          track: radar ? ImintPass.trackOf(s.orbit, s.relOrbit) : null,
          rings: _rings(f['geometry']),
          vh: vh,
        ),
      );
    }
    items.sort((a, b) => a.at.compareTo(b.at));
    final groups = <List<_Item>>[];
    for (final it in items) {
      final g = groups
          .where((x) => x.first.track == it.track && it.at.difference(x.first.at).inMinutes.abs() <= 5)
          .firstOrNull;
      if (g != null) {
        g.add(it);
      } else {
        groups.add([it]);
      }
    }
    final samples = _samples(site);
    double share(bool Function(double lat, double lon) inside) =>
        samples.where((p) => inside(p.$1, p.$2)).length / samples.length;
    final out = <ImintPass>[];
    for (final g in groups) {
      final cover = {for (final it in g) it.id: share(it.contains)};
      final union = share((lat, lon) => g.any((it) => it.contains(lat, lon)));
      if (union < minCover) continue;
      final useful = g.where((it) => cover[it.id]! > 0).toList()
        ..sort((a, b) {
          final ca = a.contains(site.lat, site.lon) ? 1 : 0;
          final cb = b.contains(site.lat, site.lon) ? 1 : 0;
          if (ca != cb) return cb - ca;
          final c = cover[b.id]!.compareTo(cover[a.id]!);
          return c != 0 ? c : a.id.compareTo(b.id);
        });
      final best = useful.first;
      out.add(
        ImintPass(
          sensor: sensor,
          at: best.at,
          items: [for (final it in useful) it.id],
          track: best.track,
          cover: union,
          cloud: radar ? null : best.scene.cloud,
          offset: PlanetaryComputer.hasOffset(best.scene),
          vh: best.vh,
        ),
      );
    }
    return out;
  }

  Future<List<Object?>> _features(Uri first) async {
    final out = <Object?>[];
    var url = first;
    for (var page = 0; page < maxPages; page++) {
      final j = await net.json(url);
      final f = j is Map ? j['features'] : null;
      if (f is List) out.addAll(f);
      final next = _next(j);
      if (next == null) break;
      url = next;
    }
    return out;
  }

  /// La página siguiente del catálogo (solo si es del propio catálogo).
  static Uri? _next(Object? j) {
    final links = j is Map ? j['links'] : null;
    if (links is! List) return null;
    for (final l in links) {
      if (l is! Map || l['rel'] != 'next' || l['href'] is! String) continue;
      if ('${l['method'] ?? 'GET'}'.toUpperCase() != 'GET') continue;
      final href = l['href'] as String;
      if (!href.startsWith('${PlanetaryComputer.api}/stac/')) continue;
      return Uri.tryParse(href);
    }
    return null;
  }

  /// Puntos de muestra: el centro de cada celda de [ImintGrid] (lat, lon).
  static List<(double, double)> _samples(ImintSite site) {
    final (s, w, n, e) = site.box;
    const k = ImintGrid.n;
    return [
      for (var r = 0; r < k; r++)
        for (var c = 0; c < k; c++) (n - (r + 0.5) * (n - s) / k, w + (c + 0.5) * (e - w) / k),
    ];
  }

  /// Anillos exteriores de la huella (lon, lat), de un Polygon o MultiPolygon.
  static List<List<(double, double)>> _rings(Object? g) {
    if (g is! Map) return const [];
    final c = g['coordinates'];
    if (c is! List) return const [];
    List<(double, double)> ring(Object? r) => [
      if (r is List)
        for (final p in r)
          if (p is List && p.length >= 2 && p[0] is num && p[1] is num)
            ((p[0] as num).toDouble(), (p[1] as num).toDouble()),
    ];
    return switch (g['type']) {
      'Polygon' when c.isNotEmpty => [ring(c.first)],
      'MultiPolygon' => [
        for (final poly in c)
          if (poly is List && poly.isNotEmpty) ring(poly.first),
      ],
      _ => const [],
    };
  }
}

class _Item {
  _Item({required this.id, required this.scene, required this.at, required this.track, required this.rings, required this.vh});
  final String id;
  final SatScene scene;
  final DateTime at;
  final String? track;

  /// Huella (lon, lat); vacía si el catálogo no la trae (se da por cubierto).
  final List<List<(double, double)>> rings;
  final bool vh;

  bool contains(double lat, double lon) => rings.isEmpty || rings.any((r) => _inRing(r, lon, lat));

  static bool _inRing(List<(double, double)> ring, double x, double y) {
    var inside = false;
    for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      final (xi, yi) = ring[i];
      final (xj, yj) = ring[j];
      if ((yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi) inside = !inside;
    }
    return inside;
  }
}
