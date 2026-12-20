import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// Los vectores del buscador, ya normalizados (longitud 1): así el parecido
/// es un producto escalar, sin raíces. Clave: la huella del texto
/// ([SearchDoc.key]).
///
/// Búsqueda exacta por fuerza bruta: con unos miles de fichas y 768
/// dimensiones son ~2 millones de multiplicaciones, menos de 5 ms en un
/// móvil. Un índice aproximado (HNSW) solo compensa a partir de ~50 000
/// vectores, y pierde resultados; aquí no hace falta.
class VectorStore {
  final _v = <String, Float32List>{};

  int get length => _v.length;
  bool has(String key) => _v.containsKey(key);
  Iterable<String> get keys => _v.keys;
  Map<String, Float32List> get all => _v;

  void put(String key, List<double> raw) => _v[key] = normalize(raw);

  void removeWhere(bool Function(String key) test) => _v.removeWhere((k, _) => test(k));

  static Float32List normalize(List<double> raw) {
    var n = 0.0;
    for (final x in raw) {
      n += x * x;
    }
    final out = Float32List(raw.length);
    if (n == 0) return out;
    final inv = 1 / sqrt(n);
    for (var i = 0; i < raw.length; i++) {
      out[i] = raw[i] * inv;
    }
    return out;
  }

  static double dot(Float32List a, Float32List b) {
    var s = 0.0;
    final n = min(a.length, b.length);
    for (var i = 0; i < n; i++) {
      s += a[i] * b[i];
    }
    return s;
  }

  /// Los [limit] más parecidos a [query] (ya normalizado) entre [among].
  List<({String key, double similarity})> top(
    Float32List query,
    Iterable<String> among, {
    int limit = 30,
    double min = 0.35,
  }) {
    final out = <({String key, double similarity})>[];
    for (final k in among) {
      final v = _v[k];
      if (v == null) continue;
      final s = dot(query, v);
      if (s >= min) out.add((key: k, similarity: s));
    }
    out.sort((a, b) => b.similarity.compareTo(a.similarity));
    return out.take(limit).toList();
  }
}

/// Dónde se guardan los vectores para no recalcularlos en cada arranque.
abstract class VectorCache {
  Future<Map<String, List<double>>> load(String modelId);
  Future<void> save(String modelId, Map<String, List<double>> vectors);
}

class MemoryVectorCache implements VectorCache {
  final _all = <String, Map<String, List<double>>>{};
  int saves = 0;
  @override
  Future<Map<String, List<double>>> load(String modelId) async => Map.of(_all[modelId] ?? const {});
  @override
  Future<void> save(String modelId, Map<String, List<double>> vectors) async {
    saves++;
    _all[modelId] = Map.of(vectors);
  }
}

/// En la carpeta de la app, binario: por entrada, largo de la clave (u16),
/// la clave en UTF-8, dimensiones (u16) y los float32. ≈3 KB por ficha; se
/// lee en milisegundos (el JSON de la 0.42 se migra solo).
class FileVectorCache implements VectorCache {
  /// Más que esto se recorta (lo más viejo fuera).
  static const maxEntries = 8000;

  Future<String> _dir() async => '${(await getApplicationSupportDirectory()).path}/ai';

  @override
  Future<Map<String, List<double>>> load(String modelId) async {
    try {
      final dir = await _dir();
      final bin = File('$dir/vectores-$modelId.bin');
      if (await bin.exists()) return decode(await bin.readAsBytes());
      final json = File('$dir/vectores-$modelId.json');
      if (await json.exists()) {
        final raw = jsonDecode(await json.readAsString()) as Map<String, dynamic>;
        await json.delete();
        return {
          for (final e in raw.entries) e.key: Float32List.view(base64Decode(e.value as String).buffer).toList(),
        };
      }
    } catch (_) {}
    return {}; // dañado o nuevo: se recalcula por detrás
  }

  @override
  Future<void> save(String modelId, Map<String, List<double>> vectors) async {
    final dir = Directory(await _dir());
    await dir.create(recursive: true);
    final tmp = File('${dir.path}/vectores-$modelId.bin.tmp');
    await tmp.writeAsBytes(encode(vectors), flush: true);
    await tmp.rename('${dir.path}/vectores-$modelId.bin');
  }

  static Uint8List encode(Map<String, List<double>> vectors) {
    final entries = vectors.entries.toList();
    final keep = entries.skip(max(0, entries.length - maxEntries));
    final b = BytesBuilder(copy: false);
    final head = ByteData(4)..setUint32(0, keep.length, Endian.little);
    b.add(head.buffer.asUint8List());
    for (final e in keep) {
      final k = utf8.encode(e.key);
      final h = ByteData(4)
        ..setUint16(0, k.length, Endian.little)
        ..setUint16(2, e.value.length, Endian.little);
      b
        ..add(h.buffer.asUint8List())
        ..add(k)
        ..add(Float32List.fromList(e.value).buffer.asUint8List());
    }
    return b.takeBytes();
  }

  static Map<String, List<double>> decode(Uint8List bytes) {
    final d = ByteData.sublistView(bytes);
    final n = d.getUint32(0, Endian.little);
    var o = 4;
    final out = <String, List<double>>{};
    for (var i = 0; i < n; i++) {
      final kl = d.getUint16(o, Endian.little);
      final dims = d.getUint16(o + 2, Endian.little);
      o += 4;
      final key = utf8.decode(bytes.sublist(o, o + kl));
      o += kl;
      final v = Float32List(dims);
      for (var j = 0; j < dims; j++) {
        v[j] = d.getFloat32(o + j * 4, Endian.little);
      }
      o += dims * 4;
      out[key] = v;
    }
    return out;
  }
}
