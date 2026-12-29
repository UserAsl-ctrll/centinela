import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/depot.dart';

/// Un fichero que se puede bajar y tener en el móvil (un vídeo, un PDF).
class OfflineItem {
  const OfflineItem({required this.name, required this.title, required this.url, this.sha256, this.bytes = 0});

  /// Nombre en el móvil, con extensión.
  final String name;

  /// Cómo se llama para una persona.
  final String title;
  final Uri url;
  final String? sha256;
  final int bytes;
}

/// Lo descargado de Supervivencia (vídeos y PDF). Bajan por la cola común
/// ([Depot]): si se cortan siguen solos, y se comprueba su huella antes de
/// darlos por buenos.
class OfflineShelf extends ChangeNotifier {
  OfflineShelf({Future<Directory> Function()? directory, Depot? depot})
    : _directory = directory ?? _default,
      _depot = depot ?? (directory == null ? Depot.shared : Depot()) {
    _depot
      ..register(kind, DepotKind(finish: _finish))
      ..of(kind).addListener(notifyListeners);
  }

  static final shared = OfflineShelf();
  static const kind = 'saber';

  static Future<Directory> _default() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/saber').create(recursive: true);

  final Future<Directory> Function() _directory;
  final Depot _depot;
  final _have = <String, File>{};
  Future<void>? _loading;

  static String _id(String name) => '$kind:$name';
  File? file(String name) => _have[name];
  DepotJob? progress(String name) => _depot.job(_id(name));
  int get bytes => _have.values.fold(0, (s, f) => s + (f.existsSync() ? f.lengthSync() : 0));
  int get count => _have.length;

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      for (final f in (await _directory()).listSync().whereType<File>()) {
        final name = f.uri.pathSegments.last;
        if (!name.endsWith('.part')) _have[name] = f;
      }
      notifyListeners();
    } on Object {
      // Sin carpeta (en pruebas): nada guardado.
    }
  }

  Future<void> _finish(DepotJob j, File part) async => _have[j.path.split('/').last] = await part.rename(j.path);

  /// La pide. Termina cuando llega, o si se para o no puede seguir.
  Future<void> fetch(OfflineItem item, {bool anyNetwork = false}) async {
    if (_have.containsKey(item.name)) return;
    final dir = await _directory();
    _depot.add(
      DepotJob(
        id: _id(item.name),
        kind: kind,
        title: item.title,
        path: '${dir.path}/${item.name}',
        urls: [item.url],
        sha256: item.sha256,
        bytes: item.bytes,
        anyNetwork: anyNetwork,
      ),
    );
    await _depot.done(_id(item.name));
  }

  void stop(String name) => _depot.pause(_id(name));

  /// Deja de esperar al wifi.
  void useMobileData(String name) => _depot.resume(_id(name), anyNetwork: true);

  Future<void> remove(String name) async {
    final f = _have.remove(name);
    await _depot.drop(_id(name));
    notifyListeners();
    if (f != null && await f.exists()) await f.delete();
  }
}
