import 'dart:convert';
import 'dart:typed_data';

import '../../core/zim.dart';
import 'library.dart';

/// Una foto de una especie, con su autor y licencia (hay que citarlos).
class PlantPhoto {
  const PlantPhoto({required this.bytes, required this.author, required this.license, this.url, this.part});
  final Uint8List bytes;
  final String author;
  final String license;

  /// Qué enseña, si es la foto de una parte: «flores», «fruto», «hojas»…
  final String? part;

  /// Ficha del archivo en Wikimedia Commons.
  final String? url;

  String get credit => '$author · $license';
}

/// Fotos de las plantas y setas de Saber. Vienen en un libro ZIM de la biblioteca
/// (`centinela_plantas_fotos`, generado por tool/saber/build_fotos.py): se descarga una vez y
/// funciona sin conexión. Sin el libro, no hay fotos y la ficha ofrece descargarlo.
class PlantPhotos {
  PlantPhotos(this.library);
  final BookLibrary library;

  /// La de esa biblioteca, compartida por toda la app: el libro se abre una vez y las fotos leídas
  /// se reutilizan entre la lista y las fichas.
  factory PlantPhotos.of(BookLibrary library) => _shared[library] ??= PlantPhotos(library);
  static final _shared = Expando<PlantPhotos>();

  static const bookId = 'centinela_plantas_fotos';

  /// Fotos leídas hace poco (la lista de Saber las pide al desplazarse).
  static const keep = 80;

  Future<_Pack?>? _pack;
  String? _packFile;
  final _cache = <String, PlantPhoto?>{};
  final _parts = <String, Future<List<PlantPhoto>>>{};

  bool get installed => library.installed(bookId) != null;

  /// La foto de una especie por su clave ([Plant.photoKey]); null si no hay libro o foto.
  Future<PlantPhoto?> photo(String key) async {
    final pack = await _open();
    if (pack == null) return null;
    if (_cache.containsKey(key)) {
      final hit = _cache.remove(key);
      return _cache[key] = hit; // al final: usada hace poco
    }
    PlantPhoto? out;
    final credit = pack.credits[key];
    if (credit != null) {
      try {
        final e = await pack.zim.find(pack.zim.articleNamespace, 'fotos/$key.webp');
        if (e != null) {
          out = PlantPhoto(
            bytes: await pack.zim.content(await pack.zim.resolve(e)),
            author: credit['autor'] as String? ?? '',
            license: credit['licencia'] as String? ?? '',
            url: credit['url'] as String?,
          );
        }
      } catch (_) {
        out = null; // una foto dañada no rompe la ficha
      }
    }
    _cache[key] = out;
    while (_cache.length > keep) {
      _cache.remove(_cache.keys.first);
    }
    return out;
  }

  /// Fotos de partes de la especie (flores, fruto, hojas…), elegidas a mano en las especies que lo
  /// necesitan para reconocerlas; vacío si no hay.
  Future<List<PlantPhoto>> parts(String key) {
    final hit = _parts.remove(key);
    final out = _parts[key] = hit ?? _readParts(key); // al final: usada hace poco
    while (_parts.length > 12) {
      _parts.remove(_parts.keys.first);
    }
    return out;
  }

  Future<List<PlantPhoto>> _readParts(String key) async {
    final pack = await _open();
    final extra = pack?.credits[key]?['extra'];
    if (pack == null || extra is! List) return const [];
    final out = <PlantPhoto>[];
    for (final x in extra.whereType<Map<Object?, Object?>>()) {
      try {
        final e = await pack.zim.find(pack.zim.articleNamespace, x['ruta'] as String? ?? '');
        if (e == null) continue;
        out.add(
          PlantPhoto(
            bytes: await pack.zim.content(await pack.zim.resolve(e)),
            author: x['autor'] as String? ?? '',
            license: x['licencia'] as String? ?? '',
            url: x['url'] as String?,
            part: x['parte'] as String?,
          ),
        );
      } catch (_) {
        // una foto dañada no rompe la ficha
      }
    }
    return out;
  }

  /// Abre el libro una vez; lo vuelve a abrir si se ha descargado de nuevo o se ha borrado.
  Future<_Pack?> _open() {
    final file = library.installed(bookId)?.file.path;
    if (file != _packFile) {
      final old = _pack;
      _pack = null;
      _cache.clear();
      _parts.clear();
      old?.then((p) => p?.zim.close()).ignore();
      _packFile = file;
    }
    if (file == null) return Future.value();
    return _pack ??= _load(file).then<_Pack?>(
      (p) => p,
      onError: (Object _) {
        _pack = null; // se reintenta en la próxima foto
        return null;
      },
    );
  }

  static Future<_Pack> _load(String file) async {
    final zim = await ZimArchive.openFile(file);
    final e = await zim.find(zim.articleNamespace, 'fotos.json');
    final credits = e == null
        ? const <String, Map<String, Object?>>{}
        : (jsonDecode(utf8.decode(await zim.content(await zim.resolve(e)))) as Map).map(
            (k, v) => MapEntry(k as String, (v as Map).cast<String, Object?>()),
          );
    return _Pack(zim, credits);
  }

  Future<void> close() async {
    final p = await _pack;
    _pack = null;
    await p?.zim.close();
  }
}

class _Pack {
  _Pack(this.zim, this.credits);
  final ZimArchive zim;
  final Map<String, Map<String, Object?>> credits;
}
