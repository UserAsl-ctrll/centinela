import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// Dónde se guardan los vectores del buscador, para no recalcularlos en cada
/// arranque. Clave: la huella del texto ([SearchDoc.key]) y el modelo.
abstract class VectorCache {
  Future<Map<String, List<double>>> load(String modelId);
  Future<void> save(String modelId, Map<String, List<double>> vectors);
}

class MemoryVectorCache implements VectorCache {
  final _all = <String, Map<String, List<double>>>{};
  @override
  Future<Map<String, List<double>>> load(String modelId) async => Map.of(_all[modelId] ?? const {});
  @override
  Future<void> save(String modelId, Map<String, List<double>> vectors) async => _all[modelId] = Map.of(vectors);
}

/// En la carpeta de la app, en float32 (≈3 KB por documento).
class FileVectorCache implements VectorCache {
  /// Más que esto se recorta (lo más viejo fuera): titulares de hace meses no sirven.
  static const maxEntries = 6000;

  Future<File> _file(String modelId) async =>
      File('${(await getApplicationSupportDirectory()).path}/ai/vectores-$modelId.json');

  @override
  Future<Map<String, List<double>>> load(String modelId) async {
    try {
      final f = await _file(modelId);
      if (!await f.exists()) return {};
      final raw = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      return {
        for (final e in raw.entries)
          e.key: Float32List.view(base64Decode(e.value as String).buffer).toList(),
      };
    } catch (_) {
      return {}; // dañado: se recalcula
    }
  }

  @override
  Future<void> save(String modelId, Map<String, List<double>> vectors) async {
    final f = await _file(modelId);
    await f.parent.create(recursive: true);
    final keep = vectors.entries.toList();
    final from = keep.length > maxEntries ? keep.length - maxEntries : 0;
    final out = {
      for (final e in keep.skip(from)) e.key: base64Encode(Float32List.fromList(e.value).buffer.asUint8List()),
    };
    await f.writeAsString(jsonEncode(out));
  }
}
