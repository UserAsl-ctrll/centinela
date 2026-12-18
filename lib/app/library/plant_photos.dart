import 'dart:convert';
import 'dart:typed_data';

import '../../core/zim.dart';
import 'library.dart';

/// Una foto de una especie, con su autor y licencia (hay que citarlos).
class PlantPhoto {
  const PlantPhoto({required this.bytes, required this.author, required this.license, this.url});
  final Uint8List bytes;
  final String author;
  final String license;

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

  /// Abre el libro una vez; lo vuelve a abrir si se ha descargado de nuevo o se ha borrado.
  Future<_Pack?> _open() {
    final file = library.installed(bookId)?.file.path;
    if (file != _packFile) {
      final old = _pack;
      _pack = null;
      _cache.clear();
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
