import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path_provider/path_provider.dart';

import '../../../core/countries.dart';
import '../../../core/events.dart';
import '../early.dart';
import '../foresight.dart';
import 'series.dart';

/// Convierte lo que devuelven las fuentes en series diarias para el motor.
abstract final class Recorders {
  /// Historia larga de monedas para arrancar (una sola vez).
  static Uri fxHistoryUri(DateTime now) {
    final from = now.subtract(const Duration(days: 200));
    final d = '${from.year}-${from.month.toString().padLeft(2, '0')}-${from.day.toString().padLeft(2, '0')}';
    return Uri.parse('https://api.frankfurter.dev/v1/$d..?base=EUR');
  }

  /// Logaritmo del tipo de cada moneda frente al euro, por día.
  static void fx(SeriesBook book, Object? json) {
    final rates = (json is Map ? json['rates'] : null) as Map? ?? const {};
    for (final e in rates.entries) {
      final day = DateTime.tryParse('${e.key}');
      if (day == null || e.value is! Map) continue;
      for (final c in Early.currencyCountry.entries) {
        final v = (e.value as Map)[c.key];
        if (v is! num || v <= 0) continue;
        final country = Countries.byCode(c.value);
        book.put(
          SeriesMeta(id: 'fx:${c.key}', label: 'Moneda de ${country?.name ?? c.key}', feed: 'fx', country: c.value),
          day,
          log(v.toDouble()),
        );
      }
    }
  }

  /// Vulnerabilidades explotadas añadidas cada día (ventana de 7 días).
  static void kev(SeriesBook book, Object? json, DateTime now) {
    final list = (json is Map ? json['vulnerabilities'] : null) as List? ?? const [];
    final added = [
      for (final v in list)
        if (v is Map) ?DateTime.tryParse('${v['dateAdded']}'),
    ];
    const m = SeriesMeta(id: 'kev:week', label: 'Ciberataques nuevos (7 días)', feed: 'kev');
    for (var i = 90; i >= 1; i--) {
      final end = now.subtract(Duration(days: i));
      final n = added.where((d) => !d.isAfter(end) && end.difference(d) < const Duration(days: 7)).length;
      book.put(m, end, n.toDouble());
    }
  }

  static void wiki(SeriesBook book, String lang, Map<DateTime, int> byDay) {
    final m = SeriesMeta(id: 'wiki:fear:$lang', label: 'Búsquedas de miedo en Wikipedia ($lang)', feed: 'wiki');
    book.putAll(m, {for (final e in byDay.entries) e.key: log(1 + e.value)});
  }

  /// Puntuación de los cortes de internet de hoy por país.
  static void ioda(SeriesBook book, Object? json, DateTime now) {
    final data = (json is Map ? json['data'] : null) as List? ?? const [];
    for (final d in data.whereType<Map<dynamic, dynamic>>()) {
      final score = ((d['scores'] as Map?)?['overall'] as num?)?.toDouble() ?? 0;
      final code = (d['entity'] as Map?)?['code'];
      final country = code is String ? Countries.byCode(code) : null;
      if (country == null) continue;
      book.put(
        SeriesMeta(id: 'ioda:${country.code}', label: 'Cortes de internet en ${country.name}', feed: 'ioda', country: country.code),
        now,
        log(1 + score),
        keepMax: true,
      );
    }
  }

  static void themes(SeriesBook book, String home, String id, String label, Map<DateTime, double> daily) {
    book.putAll(SeriesMeta(id: 'home:$home:$id', label: label, feed: 'home', country: home), daily);
  }

  /// Recuento diario de sucesos de cada tipo (en todo el mundo).
  static void events(SeriesBook book, List<WorldItem> items, DateTime now) {
    final counts = {for (final k in SignalKind.values) k: 0};
    for (final i in items) {
      final k = Foresight.kindOf(i);
      if (k != null) counts[k] = counts[k]! + 1;
    }
    for (final e in counts.entries) {
      book.put(SeriesMeta(id: 'evt:${e.key.name}', label: 'Sucesos: ${e.key.label}', feed: 'evt'), now, e.value.toDouble());
    }
  }
}

/// Dónde guarda el motor sus series y sus descubrimientos.
abstract class EngineStore {
  Future<String?> read();
  Future<void> write(String data);
  Future<void> clear();
}

class MemoryEngineStore implements EngineStore {
  String? data;
  @override
  Future<String?> read() async => data;
  @override
  Future<void> write(String data) async {
    this.data = data;
  }
  @override
  Future<void> clear() async {
    data = null;
  }
}

class FileEngineStore implements EngineStore {
  Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/intel/engine.json');

  @override
  Future<String?> read() async {
    final f = await _file();
    return await f.exists() ? f.readAsString() : null;
  }

  @override
  Future<void> write(String data) async {
    final f = await _file();
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(data, flush: true);
    await tmp.rename(f.path);
  }

  @override
  Future<void> clear() async {
    final f = await _file();
    if (await f.exists()) await f.delete();
  }
}

/// Lo que guarda el motor: series y patrones descubiertos.
abstract final class EngineCodec {
  static String encode(
    SeriesBook book,
    List<DiscoveredLink> links,
    DateTime? discoveredAt, {
    Map<String, Map<int, int>> sky = const {},
  }) => jsonEncode({
    'v': 1,
    'book': book.encode(),
    'links': [for (final l in links) l.toJson()],
    'at': ?discoveredAt?.millisecondsSinceEpoch,
    'sky': {
      for (final e in sky.entries) e.key: {for (final h in e.value.entries) '${h.key}': h.value},
    },
  });

  static ({SeriesBook book, List<DiscoveredLink> links, DateTime? at, Map<String, Map<int, int>> sky}) decode(String? raw) {
    try {
      final j = jsonDecode(raw!) as Map<String, dynamic>;
      return (
        book: SeriesBook.decode(j['book'] as String?),
        links: [for (final l in (j['links'] as List? ?? const [])) ?DiscoveredLink.fromJson(l)],
        at: j['at'] is int ? DateTime.fromMillisecondsSinceEpoch(j['at'] as int, isUtc: true) : null,
        sky: {
          for (final e in (j['sky'] as Map<String, dynamic>? ?? const {}).entries)
            e.key: {for (final h in (e.value as Map<String, dynamic>).entries) int.parse(h.key): (h.value as num).toInt()},
        },
      );
    } catch (_) {
      return (book: SeriesBook(), links: const <DiscoveredLink>[], at: null, sky: <String, Map<int, int>>{});
    }
  }
}
