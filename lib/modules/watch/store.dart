import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/sanctions.dart';
import '../../core/watch.dart';

/// Lo que el centro de inteligencia recuerda entre arranques: observaciones
/// recientes (7 días), recuentos diarios para las líneas base (120 días), el
/// estado propio de cada parte, la salud de las fuentes y las alertas dadas.
///
/// En memoria y guardado comprimido en disco. Con estos topes cabe de sobra
/// (unos pocos MB); si un día hiciera falta más, se cambia por SQLite sin
/// tocar a quien lo usa.
class WatchStore {
  WatchStore({this.keepObservations = const Duration(days: 7), this.keepDays = 120, this.maxObservations = 30000});

  final Duration keepObservations;

  /// Lo que dura un titular corriente.
  static const keepPlainNews = Duration(hours: 48);
  final int keepDays;
  final int maxObservations;

  final _obs = <String, Observation>{};
  final _counts = <String, Map<int, double>>{};
  final _parts = <String, Object?>{};
  final health = <String, SourceHealth>{};

  /// Alertas dadas: clave → nivel y cuándo.
  final alerted = <String, ({int level, DateTime at})>{};

  /// Tus valoraciones de alertas (post-mortem).
  final feedback = <({String key, AlertFeedback value, DateTime at})>[];

  static int dayOf(DateTime t) => DateTime.utc(t.year, t.month, t.day).millisecondsSinceEpoch ~/ 86400000;

  int get length => _obs.length;

  /// Añade y devuelve solo las nuevas (por id).
  List<Observation> add(Iterable<Observation> list) {
    final fresh = <Observation>[];
    for (final o in list) {
      if (_obs.containsKey(o.id)) continue;
      _obs[o.id] = o;
      fresh.add(o);
    }
    return fresh;
  }

  Observation? observation(String id) => _obs[id];

  /// Sustituye una observación que ya está (p. ej. con su traducción).
  void replace(Observation o) {
    if (_obs.containsKey(o.id)) _obs[o.id] = o;
  }

  Iterable<Observation> observations({DateTime? since, Dimension? dimension, String? sourceId, String? tag}) =>
      _obs.values.where(
        (o) =>
            (since == null || !o.at.isBefore(since)) &&
            (dimension == null || o.dimension == dimension) &&
            (sourceId == null || o.sourceId == sourceId) &&
            (tag == null || o.tags.contains(tag)),
      );

  /// Suma a un recuento diario (p. ej. `gdelt:FR:14`).
  void bump(String key, DateTime at, [num by = 1]) {
    final d = (_counts[key] ??= {});
    final day = dayOf(at);
    d[day] = (d[day] ?? 0) + by;
  }

  /// Fija el valor de un día (si [keepMax], se queda el mayor).
  void put(String key, DateTime at, num value, {bool keepMax = false}) {
    final d = (_counts[key] ??= {});
    final day = dayOf(at);
    final v = value.toDouble();
    d[day] = keepMax && d[day] != null && d[day]! > v ? d[day]! : v;
  }

  /// Valores día a día entre [from] y [to] (incluidos); null = sin dato.
  List<double?> daily(String key, DateTime from, DateTime to) {
    final d = _counts[key];
    final a = dayOf(from), b = dayOf(to);
    return [for (var i = a; i <= b; i++) d?[i]];
  }

  Iterable<String> countKeys(String prefix) => _counts.keys.where((k) => k.startsWith(prefix));

  /// Estado propio de cada parte (JSON), para que persista lo suyo.
  Object? part(String id) => _parts[id];
  void setPart(String id, Object? json) => _parts[id] = json;

  void prune(DateTime now) {
    final cut = now.subtract(keepObservations);
    // Un titular que no pasó el filtro solo sirve para agrupar lo de ahora:
    // con cientos de fuentes, guardarlos una semana no cabría.
    final short = now.subtract(keepPlainNews);
    _obs.removeWhere(
      (_, o) => o.at.isBefore(cut) || (o.at.isBefore(short) && o.tags.contains('news') && !o.tags.contains('estrategica')),
    );
    if (_obs.length > maxObservations) {
      final sorted = _obs.values.toList()..sort((a, b) => a.at.compareTo(b.at));
      for (final o in sorted.take(_obs.length - maxObservations)) {
        _obs.remove(o.id);
      }
    }
    final oldest = dayOf(now) - keepDays;
    for (final d in _counts.values) {
      d.removeWhere((day, _) => day < oldest);
    }
    _counts.removeWhere((_, d) => d.isEmpty);
    alerted.removeWhere((_, a) => now.difference(a.at).inDays > 30);
    feedback.removeWhere((f) => now.difference(f.at).inDays > 365);
  }

  Map<String, Object?> toJson() => {
    'v': 1,
    'obs': [for (final o in _obs.values) o.toJson()],
    'counts': {
      for (final e in _counts.entries) e.key: {for (final d in e.value.entries) '${d.key}': d.value},
    },
    'parts': _parts,
    'health': {
      for (final h in health.values)
        h.sourceId: {
          'ok': h.lastOk?.toIso8601String(),
          'try': h.lastTry?.toIso8601String(),
          'err': h.lastError,
          'f': h.failures,
          'n': h.observations24h,
          'e': ?h.every?.inMinutes,
        },
    },
    'alerted': {
      for (final e in alerted.entries) e.key: {'l': e.value.level, 'at': e.value.at.toIso8601String()},
    },
    'feedback': [
      for (final f in feedback) {'k': f.key, 'v': f.value.name, 'at': f.at.toIso8601String()},
    ],
  };

  static WatchStore fromJson(Object? j, {WatchStore? into}) {
    final s = into ?? WatchStore();
    if (j is! Map) return s;
    for (final o in (j['obs'] as List? ?? const [])) {
      if (Observation.fromJson(o) case final x?) s._obs[x.id] = x;
    }
    for (final e in ((j['counts'] as Map?) ?? const {}).entries) {
      final m = <int, double>{};
      for (final d in ((e.value as Map?) ?? const {}).entries) {
        final day = int.tryParse('${d.key}');
        if (day != null && d.value is num) m[day] = (d.value as num).toDouble();
      }
      s._counts['${e.key}'] = m;
    }
    for (final e in ((j['parts'] as Map?) ?? const {}).entries) {
      s._parts['${e.key}'] = e.value;
    }
    for (final e in ((j['health'] as Map?) ?? const {}).entries) {
      final h = e.value;
      if (h is! Map) continue;
      s.health['${e.key}'] = SourceHealth(
        sourceId: '${e.key}',
        lastOk: DateTime.tryParse('${h['ok']}'),
        lastTry: DateTime.tryParse('${h['try']}'),
        lastError: h['err'] as String?,
        failures: (h['f'] as num?)?.toInt() ?? 0,
        observations24h: (h['n'] as num?)?.toInt() ?? 0,
        every: h['e'] is num ? Duration(minutes: (h['e'] as num).toInt()) : null,
      );
    }
    for (final e in ((j['alerted'] as Map?) ?? const {}).entries) {
      final a = e.value;
      final at = a is Map ? DateTime.tryParse('${a['at']}') : null;
      if (a is Map && at != null) s.alerted['${e.key}'] = (level: (a['l'] as num?)?.toInt() ?? 0, at: at);
    }
    for (final f in (j['feedback'] as List? ?? const [])) {
      if (f is! Map) continue;
      final v = AlertFeedback.values.where((x) => x.name == f['v']).firstOrNull;
      final at = DateTime.tryParse('${f['at']}');
      if (v != null && at != null) s.feedback.add((key: '${f['k']}', value: v, at: at));
    }
    return s;
  }

  // ── La central ───────────────────────────────────────────────────────

  /// Lo de cada parte que sale de fuentes públicas y vale para cualquiera. Lo
  /// de la persona (vigilancia, sitios propios, el resumen ya avisado) no.
  static bool _public(String part) =>
      const {'feeds', 'sweep', 'sweep.slices', 'dims', 'east', 'cases', 'routes', 'route-titles', 'gdelt-domains'}.contains(part) ||
      part.startsWith('cbrn:');

  /// Lo normal de cada estación de radiación: pesa y cambia poco.
  static bool _long(String part) => part.startsWith('cbrn:rad:') && part != 'cbrn:rad:locked';

  /// Lo que la central reparte. [memory]: los recuentos largos (lo normal).
  Map<String, Object?> toCentral(DateTime now, {required bool memory}) {
    final kept = {for (final o in _obs.values) if (!EuSanctions.mayShare(o.url)) o.sourceId};
    return memory
      ? {
          'counts': {
            for (final e in _counts.entries) e.key: {for (final d in e.value.entries) '${d.key}': d.value},
          },
          'parts': {
            for (final e in _parts.entries)
              if (_long(e.key)) e.key: e.value,
          },
        }
      : {
          'obs': [
            for (final o in _obs.values)
              if (EuSanctions.mayShare(o.url)) o.toJson(),
          ],
          'parts': {
            for (final e in _parts.entries)
              if (_public(e.key) && !_long(e.key)) e.key: e.value,
          },
          // Los recuentos de hoy y ayer: lo demás va en la memoria.
          'counts': {
            for (final e in _counts.entries)
              if ({for (final d in e.value.entries) if (d.key >= dayOf(now) - 1) '${d.key}': d.value} case final m when m.isNotEmpty) e.key: m,
          },
          // Lo que no se reparte no cuenta como leído: lo lee cada móvil.
          'health': {...(toJson()['health']! as Map)}..removeWhere((k, _) => kept.contains('$k'.split(':').last) || kept.contains(k)),
        };
  }

  /// Suma lo de la central. De cada fuente se queda con quien la leyó bien más
  /// tarde: la que falla allí se sigue leyendo desde aquí.
  void addCentral(Object? j, DateTime made, {Duration rest = const Duration(minutes: 45)}) {
    if (j is! Map) return;
    final got = fromJson({'obs': j['obs'], 'counts': j['counts'], 'health': j['health']});
    for (final o in got._obs.values) {
      final had = _obs[o.id];
      _obs[o.id] = had != null && had.titleEs != null && o.titleEs == null ? had : o;
    }
    for (final e in got._counts.entries) {
      final mine = _counts[e.key] ??= {};
      for (final d in e.value.entries) {
        mine[d.key] = max(mine[d.key] ?? 0, d.value);
      }
    }
    for (final h in got.health.values) {
      final ok = h.lastOk, had = health[h.sourceId]?.lastOk;
      if (ok == null || h.failures > 0 || (had != null && !ok.isAfter(had))) continue;
      health[h.sourceId] = h;
      covered[h.sourceId] = made.add(rest);
    }
    final parts = j['parts'];
    if (parts is! Map) return;
    for (final e in parts.entries) {
      final id = '${e.key}';
      if (!_public(id)) continue;
      _parts[id] = id == 'feeds' ? _feeds(e.value, made.add(rest)) : e.value;
    }
  }

  /// Hasta cuándo se fía cada recolector de lo que trajo la central.
  final covered = <String, DateTime>{};

  /// La agenda del sondeo: lo que leyó bien la central descansa hasta [until].
  /// Lo que allí falla conserva la agenda del móvil.
  Object? _feeds(Object? theirs, DateTime until) {
    final mine = _parts['feeds'];
    if (theirs is! Map || theirs['f'] is! Map) return mine;
    final f = {if (mine is Map && mine['f'] is Map) ...(mine['f'] as Map)};
    for (final e in (theirs['f'] as Map).entries) {
      final m = e.value;
      if (m is! Map || m['f'] is num || m['l'] is! int) continue;
      final next = max((m['n'] as num?)?.toInt() ?? 0, until.millisecondsSinceEpoch);
      f['${e.key}'] = {'l': m['l'], 'n': next, 'w': ?m['w'], 's': ?m['s']};
    }
    return {'day': mine is Map ? mine['day'] ?? 0 : 0, 'spent': mine is Map ? mine['spent'] ?? 0 : 0, 'f': f};
  }

  /// Comprimido (gzip): las observaciones son texto muy repetitivo.
  List<int> encode() => gzip.encode(utf8.encode(jsonEncode(toJson())));

  static WatchStore decode(List<int> bytes) {
    try {
      return fromJson(jsonDecode(utf8.decode(GZipDecoder().decodeBytes(bytes))));
    } catch (_) {
      return WatchStore();
    }
  }
}

/// Dónde se guarda el estado.
abstract class WatchDisk {
  Future<List<int>?> read();
  Future<void> write(List<int> bytes);
}

class MemoryWatchDisk implements WatchDisk {
  List<int>? data;
  @override
  Future<List<int>?> read() async => data;
  @override
  Future<void> write(List<int> bytes) async => data = bytes;
}

class FileWatchDisk implements WatchDisk {
  Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/watch/estado.json.gz');

  @override
  Future<List<int>?> read() async {
    final f = await _file();
    return await f.exists() ? f.readAsBytes() : null;
  }

  @override
  Future<void> write(List<int> bytes) async {
    final f = await _file();
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(f.path);
  }
}
