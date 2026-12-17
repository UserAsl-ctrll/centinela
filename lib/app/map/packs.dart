import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/geo.dart';
import 'world_map.dart';

/// Un paquete regional instalado.
class InstalledPack {
  InstalledPack(this.file, this.map, this.bytes);
  final File file;
  final WorldMap map;
  final int bytes;
  PackInfo get info => map.info!;
}

/// Paquetes regionales (.cwp) guardados en la carpeta de la app.
/// Se instalan una vez, con internet o desde un archivo, y luego funcionan
/// sin conexión. Los genera tool/trailpack.
class PackLibrary extends ChangeNotifier {
  PackLibrary({Future<Directory> Function()? directory}) : _directory = directory ?? _defaultDirectory;

  final Future<Directory> Function() _directory;
  var _packs = <InstalledPack>[];
  Future<void>? _loading;

  /// Tope de tamaño: un paquete de 2°×2° denso ronda los 25 MB.
  static const maxBytes = 64 << 20;

  List<InstalledPack> get packs => List.unmodifiable(_packs);
  List<WorldMap> get maps => [for (final p in _packs) p.map];

  static Future<Directory> _defaultDirectory() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/packs').create(recursive: true);

  /// Carga los instalados (una vez). Un archivo dañado se ignora.
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final dir = await _directory();
      final found = <InstalledPack>[];
      for (final f in dir.listSync().whereType<File>().where((f) => f.path.endsWith('.cwp'))) {
        try {
          final bytes = await f.readAsBytes();
          final map = WorldMap.parse(bytes);
          if (map.info != null) found.add(InstalledPack(f, map, bytes.length));
        } on Object {
          // Archivo a medias o de otra versión: no impide abrir el resto.
        }
      }
      found.sort((a, b) => a.info.name.compareTo(b.info.name));
      _packs = found;
      notifyListeners();
    } on Object {
      // Sin carpeta disponible (p. ej. en tests): sin paquetes.
    }
  }

  /// Comprueba e instala un paquete. Si ya hay uno con el mismo nombre, lo sustituye.
  /// Lanza [FormatException] con un mensaje para el usuario si no vale.
  Future<InstalledPack> install(Uint8List bytes) async {
    if (bytes.length > maxBytes) throw const FormatException('El archivo es demasiado grande (máx. 64 MB).');
    // Decodificarlo entero lleva un momento: fuera del hilo de la interfaz.
    await Isolate.run(() => WorldMap.parse(bytes).checkAll());
    final map = WorldMap.parse(bytes);
    final info = map.info;
    if (info == null) throw const FormatException('Es un mapa del mundo, no un paquete de zona (.cwp).');
    await load();
    final dir = await _directory();
    final slug = info.name.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
    final file = File('${dir.path}/${slug.isEmpty ? 'zona' : slug}.cwp');
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(file.path); // nunca deja un paquete a medio escribir
    final pack = InstalledPack(file, map, bytes.length);
    _packs = [..._packs.where((p) => p.file.path != file.path && p.info.name != info.name), pack]
      ..sort((a, b) => a.info.name.compareTo(b.info.name));
    notifyListeners();
    return pack;
  }

  Future<void> remove(InstalledPack pack) async {
    _packs = [..._packs.where((p) => p != pack)];
    notifyListeners();
    if (await pack.file.exists()) await pack.file.delete();
  }

  /// Paquetes que cubren [p].
  Iterable<InstalledPack> covering(GeoPoint p) => _packs.where((x) => x.info.covers(p));

  /// Descarga un paquete por HTTPS (solo hace falta internet en este momento).
  static Future<Uint8List> download(Uri url, {void Function(int received, int? total)? progress}) async {
    if (url.scheme != 'https') throw const FormatException('El enlace debe empezar por https://');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final res = await (await client.getUrl(url)).close();
      if (res.statusCode != 200) throw FormatException('El servidor respondió ${res.statusCode}.');
      final total = res.contentLength > 0 ? res.contentLength : null;
      if ((total ?? 0) > maxBytes) throw const FormatException('El archivo es demasiado grande (máx. 64 MB).');
      final out = BytesBuilder(copy: false);
      await for (final chunk in res.timeout(const Duration(seconds: 60))) {
        out.add(chunk);
        if (out.length > maxBytes) throw const FormatException('El archivo es demasiado grande (máx. 64 MB).');
        progress?.call(out.length, total);
      }
      return out.takeBytes();
    } on SocketException {
      throw const FormatException('Sin conexión. Descarga los paquetes antes de salir.');
    } on TimeoutException {
      throw const FormatException('La descarga se ha cortado. Inténtalo de nuevo.');
    } finally {
      client.close(force: true);
    }
  }
}
