import 'dart:convert';

import '../../core/events.dart';
import 'delta.dart';
import 'foresight.dart';

/// Lo que el módulo recuerda entre vueltas (y entre reinicios de la app):
/// la última foto buena y todo lo ya visto.
class WorldMemory {
  const WorldMemory({
    this.items = const [],
    this.seen = const {},
    this.index,
    this.headlines = const [],
    this.pulse,
    this.feeds = const [],
    this.checkedAt,
    this.place,
  });

  final List<WorldItem> items;
  final Map<String, SeenItem> seen;
  final int? index;
  final List<WorldHeadline> headlines;
  final WorldPulse? pulse;
  final List<WorldFeedStatus> feeds;

  /// Null = nunca se ha completado una vuelta.
  final DateTime? checkedAt;

  /// Última posición con la que se miró lo regional (sirve sin GPS).
  final GeoPoint? place;

  /// Foto guardada para mostrar sin conexión (null si no hay ninguna).
  WorldSnapshot? snapshot(DateTime now, {List<WorldFeedStatus>? feeds, DateTime? nextCheckAt}) {
    final checked = checkedAt;
    if (checked == null) return null;
    final sets = Foresight.evaluate(items, now, here: place);
    return WorldSnapshot(
      source: 'osint',
      at: now,
      items: items,
      feeds: feeds ?? this.feeds,
      index: index ?? 0,
      trend: WorldTrend.steady,
      checkedAt: checked,
      headlines: headlines,
      pulse: pulse,
      fromCache: true,
      nextCheckAt: nextCheckAt,
      here: place,
      hypotheses: sets,
      family: Foresight.family(items, sets),
    );
  }
}

/// JSON compacto de [WorldMemory]. Cualquier error al leer = empezar de cero.
abstract final class WorldCodec {
  static const version = 1;

  static String encode(WorldMemory m) => jsonEncode({
    'v': version,
    'checkedAt': m.checkedAt?.millisecondsSinceEpoch,
    'index': m.index,
    if (m.place case final p?) 'here': [p.lat, p.lon],
    'items': [for (final i in m.items) itemToJson(i)],
    'seen': {
      for (final e in m.seen.entries)
        e.key: [
          e.value.level.index,
          e.value.firstSeen.millisecondsSinceEpoch,
          e.value.lastSeen.millisecondsSinceEpoch,
          e.value.baseline ? 1 : 0,
          e.value.escalatedAt?.millisecondsSinceEpoch,
        ],
    },
    'headlines': [
      for (final h in m.headlines)
        {'ti': h.title, 'url': h.url, 'at': h.at.millisecondsSinceEpoch, 'dom': h.domain, 'cty': h.country},
    ],
    if (m.pulse case final p?) 'pulse': {'r': p.ratio, 'lv': p.level.index, 'bars': p.bars},
    'feeds': [
      for (final f in m.feeds) {'id': f.id, 'name': f.name, 'ok': f.ok, 'n': f.count, 'err': f.error},
    ],
  });

  static WorldMemory? decode(String? data) {
    if (data == null) return null;
    try {
      final j = jsonDecode(data) as Map<String, dynamic>;
      if (j['v'] != version) return null;
      final pulse = j['pulse'] as Map<String, dynamic>?;
      final here = j['here'] as List?;
      return WorldMemory(
        place: here == null ? null : GeoPoint((here[0] as num).toDouble(), (here[1] as num).toDouble()),
        checkedAt: _time(j['checkedAt']),
        index: j['index'] as int?,
        items: [for (final i in j['items'] as List) itemFromJson(i as Map<String, dynamic>)],
        seen: {for (final e in (j['seen'] as Map<String, dynamic>).entries) e.key: _seen(e.value as List)},
        headlines: [
          for (final h in j['headlines'] as List)
            WorldHeadline(
              title: (h as Map<String, dynamic>)['ti'] as String,
              url: h['url'] as String,
              at: _time(h['at'])!,
              domain: h['dom'] as String?,
              country: h['cty'] as String?,
            ),
        ],
        pulse: pulse == null
            ? null
            : WorldPulse(
                ratio: (pulse['r'] as num).toDouble(),
                level: WorldLevel.values[pulse['lv'] as int],
                bars: [for (final b in pulse['bars'] as List) (b as num?)?.toDouble()],
              ),
        feeds: [
          for (final f in j['feeds'] as List)
            WorldFeedStatus(
              id: (f as Map<String, dynamic>)['id'] as String,
              name: f['name'] as String,
              ok: f['ok'] as bool,
              count: f['n'] as int,
              error: f['err'] as String?,
            ),
        ],
      );
    } catch (_) {
      return null; // formato viejo o dañado: se empieza de cero
    }
  }

  static T? _byName<T extends Enum>(List<T> values, Object? name) {
    for (final v in values) {
      if (v.name == name) return v;
    }
    return null;
  }

  static DateTime? _time(Object? ms) => ms is int ? DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true) : null;

  static SeenItem _seen(List v) => SeenItem(
    WorldLevel.values[v[0] as int],
    firstSeen: _time(v[1])!,
    lastSeen: _time(v[2])!,
    baseline: v[3] == 1,
    escalatedAt: _time(v[4]),
  );

  /// Un suceso a JSON (también lo usa el historial).
  static Map<String, Object?> itemToJson(WorldItem i) => {
    'id': i.id,
    'feed': i.feed,
    'hz': i.hazard.name,
    'lv': i.level.index,
    'ti': i.title,
    'de': i.detail,
    'pl': i.place,
    'lat': i.point?.lat,
    'lon': i.point?.lon,
    'url': i.url,
    'at': i.at.millisecondsSinceEpoch,
    'ch': i.change.index,
    'km': i.distanceKm,
    if (i.via != null) 'via': i.via,
    if (i.layer != IntelLayer.environment) 'ly': i.layer.name,
    if (i.verification != Verification.confirmed) 'vf': i.verification.name,
    if (i.claim != Claim.fact) 'cl': i.claim.name,
    if (i.country != null) 'cc': i.country,
    if (i.refs.isNotEmpty) 'rf': [for (final r in i.refs) r.toJson()],
  };

  /// Lee un suceso; lo que falta (memorias de versiones viejas) toma su valor por defecto.
  static WorldItem itemFromJson(Map<String, dynamic> j) {
    final lat = (j['lat'] as num?)?.toDouble();
    final lon = (j['lon'] as num?)?.toDouble();
    return WorldItem(
      id: j['id'] as String,
      feed: j['feed'] as String,
      hazard: WorldHazard.values.byName(j['hz'] as String),
      level: WorldLevel.values[j['lv'] as int],
      title: j['ti'] as String,
      detail: j['de'] as String? ?? '',
      place: j['pl'] as String?,
      point: lat == null || lon == null ? null : GeoPoint(lat, lon),
      url: j['url'] as String?,
      at: DateTime.fromMillisecondsSinceEpoch(j['at'] as int, isUtc: true),
      change: WorldChange.values[j['ch'] as int],
      distanceKm: (j['km'] as num?)?.toDouble(),
      via: j['via'] as String?,
      layer: _byName(IntelLayer.values, j['ly']) ?? IntelLayer.environment,
      verification: _byName(Verification.values, j['vf']) ?? Verification.confirmed,
      claim: _byName(Claim.values, j['cl']) ?? Claim.fact,
      country: j['cc'] as String?,
      refs: [for (final r in (j['rf'] as List? ?? const [])) ?SourceRef.fromJson(r)],
    );
  }
}
