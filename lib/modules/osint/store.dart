import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../core/events.dart';
import 'codec.dart';

/// Historia de inteligencia en el móvil: cada versión de un suceso (cuando
/// aparece o cambia de nivel) y cada valor de cada indicador.
///
/// Es la base de los motores que vienen (líneas base, anomalías,
/// correlaciones, validación con crisis pasadas). Interfaz para poder
/// cambiar el formato (p. ej. a SQLite) sin tocar el módulo.
abstract class IntelStore {
  Future<void> addItems(List<WorldItem> items);
  Future<void> addPoints(List<IndicatorPoint> points);

  /// Versiones de sucesos recogidas desde [since] (todas si es null).
  Future<List<WorldItem>> items({DateTime? since});

  /// Serie de un indicador desde [since], de la más vieja a la más nueva.
  Future<List<IndicatorPoint>> points(String indicatorId, {DateTime? since});

  /// Borra lo anterior a [before] (por meses completos).
  Future<void> prune(DateTime before);

  /// Borra todo.
  Future<void> clear();
}

/// En memoria: para tests.
class MemoryIntelStore implements IntelStore {
  final itemLog = <WorldItem>[];
  final pointLog = <IndicatorPoint>[];

  @override
  Future<void> addItems(List<WorldItem> items) async => itemLog.addAll(items);

  @override
  Future<void> addPoints(List<IndicatorPoint> points) async => pointLog.addAll(points);

  @override
  Future<List<WorldItem>> items({DateTime? since}) async => [
    for (final i in itemLog)
      if (since == null || !(i.collectedAt ?? i.at).isBefore(since)) i,
  ];

  @override
  Future<List<IndicatorPoint>> points(String indicatorId, {DateTime? since}) async => [
    for (final p in pointLog)
      if (p.indicatorId == indicatorId && (since == null || !p.at.isBefore(since))) p,
  ]..sort((a, b) => a.at.compareTo(b.at));

  @override
  Future<void> prune(DateTime before) async {
    final cut = IntelFiles.month(before);
    itemLog.removeWhere((i) => IntelFiles.month(i.collectedAt ?? i.at).compareTo(cut) < 0);
    pointLog.removeWhere((p) => IntelFiles.month(p.at).compareTo(cut) < 0);
  }

  @override
  Future<void> clear() async {
    itemLog.clear();
    pointLog.clear();
  }
}

/// Nombres de archivo: `items-2026-12.jsonl`, `points-2026-12.jsonl`.
abstract final class IntelFiles {
  static final _name = RegExp(r'^(items|points)-(\d{4}-\d{2})\.jsonl$');

  static String month(DateTime d) {
    final u = d.toUtc();
    return '${u.year.toString().padLeft(4, '0')}-${u.month.toString().padLeft(2, '0')}';
  }

  /// (tipo, mes) de un nombre de archivo del almacén, o null si no lo es.
  static (String, String)? parse(String fileName) {
    final m = _name.firstMatch(fileName);
    return m == null ? null : (m.group(1)!, m.group(2)!);
  }
}

/// En archivos JSON Lines, uno por tipo y mes: añadir es barato (se escribe
/// al final), leer un periodo solo abre sus meses y podar es borrar
/// archivos. Una línea dañada se salta sin perder el resto.
class FileIntelStore implements IntelStore {
  FileIntelStore(Directory dir) : _locate = (() async => dir);

  /// En la carpeta de soporte de la app (`…/intel`). La carpeta se busca la
  /// primera vez que se usa, no al crear el almacén.
  FileIntelStore.app()
    : _locate = (() async => Directory('${(await getApplicationSupportDirectory()).path}/intel'));

  final Future<Directory> Function() _locate;
  Future<Directory>? _dir;

  Future<Directory> _root() => _dir ??= _locate();

  Future<void> _append(String kind, Map<String, List<String>> linesByMonth) async {
    if (linesByMonth.isEmpty) return;
    final dir = await _root();
    await dir.create(recursive: true);
    for (final e in linesByMonth.entries) {
      await File('${dir.path}/$kind-${e.key}.jsonl').writeAsString('${e.value.join('\n')}\n', mode: FileMode.append);
    }
  }

  Future<List<Map<String, dynamic>>> _read(String kind, DateTime? since) async {
    final dir = await _root();
    if (!await dir.exists()) return const [];
    final from = since == null ? null : IntelFiles.month(since);
    final files = <(String, File)>[];
    await for (final f in dir.list()) {
      if (f is! File) continue;
      final parsed = IntelFiles.parse(f.uri.pathSegments.last);
      if (parsed == null || parsed.$1 != kind) continue;
      if (from != null && parsed.$2.compareTo(from) < 0) continue;
      files.add((parsed.$2, f));
    }
    files.sort((a, b) => a.$1.compareTo(b.$1));
    final out = <Map<String, dynamic>>[];
    for (final (_, f) in files) {
      for (final line in await f.readAsLines()) {
        if (line.trim().isEmpty) continue;
        try {
          out.add(jsonDecode(line) as Map<String, dynamic>);
        } catch (_) {
          // Línea cortada (p. ej. el móvil se apagó escribiendo): se salta.
        }
      }
    }
    return out;
  }

  @override
  Future<void> addItems(List<WorldItem> items) async {
    final byMonth = <String, List<String>>{};
    for (final i in items) {
      byMonth.putIfAbsent(IntelFiles.month(i.collectedAt ?? i.at), () => []).add(jsonEncode(WorldCodec.itemToJson(i)));
    }
    await _append('items', byMonth);
  }

  @override
  Future<void> addPoints(List<IndicatorPoint> points) async {
    final byMonth = <String, List<String>>{};
    for (final p in points) {
      byMonth
          .putIfAbsent(IntelFiles.month(p.at), () => [])
          .add(
            jsonEncode({
              'id': p.indicatorId,
              'at': p.at.millisecondsSinceEpoch,
              'v': p.value,
              'src': p.sourceId,
              'c': p.collectedAt.millisecondsSinceEpoch,
            }),
          );
    }
    await _append('points', byMonth);
  }

  @override
  Future<List<WorldItem>> items({DateTime? since}) async {
    final out = <WorldItem>[];
    for (final j in await _read('items', since)) {
      try {
        final i = WorldCodec.itemFromJson(j);
        if (since == null || !(i.collectedAt ?? i.at).isBefore(since)) out.add(i);
      } catch (_) {
        // Formato desconocido: se salta.
      }
    }
    return out;
  }

  @override
  Future<List<IndicatorPoint>> points(String indicatorId, {DateTime? since}) async {
    final out = <IndicatorPoint>[];
    for (final j in await _read('points', since)) {
      if (j['id'] != indicatorId) continue;
      final at = j['at'];
      final v = j['v'];
      final c = j['c'];
      if (at is! int || v is! num || c is! int) continue;
      final p = IndicatorPoint(
        indicatorId: indicatorId,
        at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
        value: v.toDouble(),
        sourceId: j['src'] as String? ?? '',
        collectedAt: DateTime.fromMillisecondsSinceEpoch(c, isUtc: true),
      );
      if (since == null || !p.at.isBefore(since)) out.add(p);
    }
    return out..sort((a, b) => a.at.compareTo(b.at));
  }

  @override
  Future<void> prune(DateTime before) async {
    final dir = await _root();
    if (!await dir.exists()) return;
    final cut = IntelFiles.month(before);
    await for (final f in dir.list()) {
      if (f is! File) continue;
      final parsed = IntelFiles.parse(f.uri.pathSegments.last);
      if (parsed != null && parsed.$2.compareTo(cut) < 0) await f.delete();
    }
  }

  @override
  Future<void> clear() async {
    final dir = await _root();
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}
