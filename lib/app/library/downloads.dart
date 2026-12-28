import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart' as hashing;
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'library.dart' show BookLibrary;

/// Un fichero que se puede bajar y tener en el móvil (un vídeo, un PDF).
class OfflineItem {
  const OfflineItem({required this.name, required this.url, this.sha256, this.bytes = 0});

  /// Nombre en el móvil, con extensión.
  final String name;
  final Uri url;
  final String? sha256;
  final int bytes;
}

class ItemProgress {
  int received = 0;
  int? total;
  bool running = true;
  bool checking = false;
  String? error;
  bool _stop = false;
  double? get value => total == null || total == 0 ? null : (received / total!).clamp(0, 1);
}

/// Descargas sueltas de Supervivencia (vídeos y PDF): se reanudan si se
/// cortan y se comprueba su huella antes de darlas por buenas.
class OfflineShelf extends ChangeNotifier {
  OfflineShelf({Future<Directory> Function()? directory, HttpClient Function()? client})
    : _directory = directory ?? _default,
      _client = client ?? HttpClient.new;

  static final shared = OfflineShelf();

  static Future<Directory> _default() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/saber').create(recursive: true);

  final Future<Directory> Function() _directory;
  final HttpClient Function() _client;
  final _have = <String, File>{};
  final _busy = <String, ItemProgress>{};
  Future<void>? _loading;

  File? file(String name) => _have[name];
  ItemProgress? progress(String name) => _busy[name];
  int get bytes => _have.values.fold(0, (s, f) => s + (f.existsSync() ? f.lengthSync() : 0));
  int get count => _have.length;

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      for (final f in (await _directory()).listSync().whereType<File>()) {
        final name = f.uri.pathSegments.last;
        if (name.endsWith('.part')) {
          _busy[name.substring(0, name.length - 5)] = ItemProgress()
            ..running = false
            ..received = f.lengthSync();
        } else {
          _have[name] = f;
        }
      }
      notifyListeners();
    } on Object {
      // Sin carpeta (en pruebas): nada guardado.
    }
  }

  Future<void> fetch(OfflineItem item) async {
    if (_busy[item.name]?.running ?? false) return;
    final p = _busy[item.name] = ItemProgress();
    notifyListeners();
    final client = _client()..connectionTimeout = const Duration(seconds: 20);
    try {
      final dir = await _directory();
      final part = File('${dir.path}/${item.name}.part');
      var from = await part.exists() ? await part.length() : 0;
      if (item.bytes > 0 && from > item.bytes) {
        await part.delete();
        from = 0;
      }
      if (item.bytes == 0 || from < item.bytes) {
        final res = await BookLibrary.follow(client, item.url, from: from);
        if (res.statusCode == HttpStatus.ok) {
          from = 0;
        } else if (res.statusCode != HttpStatus.partialContent) {
          await res.drain<void>();
          throw FormatException('El servidor respondió ${res.statusCode}. Prueba más tarde.');
        }
        p
          ..received = from
          ..total = res.contentLength >= 0 ? from + res.contentLength : (item.bytes > 0 ? item.bytes : null);
        final sink = part.openWrite(mode: from == 0 ? FileMode.write : FileMode.append);
        var shown = DateTime.now();
        try {
          await for (final chunk in res.timeout(const Duration(seconds: 60))) {
            if (p._stop) throw const _Stopped();
            sink.add(chunk);
            p.received += chunk.length;
            if (DateTime.now().difference(shown).inMilliseconds > 250) {
              shown = DateTime.now();
              notifyListeners();
            }
          }
        } finally {
          await sink.close();
        }
        if (p.total != null && p.received != p.total) throw TimeoutException('incompleto');
      }
      if (item.sha256 case final want?) {
        p.checking = true;
        notifyListeners();
        final got = await hashing.sha256.bind(part.openRead()).first;
        if ('$got' != want) {
          await part.delete();
          throw const FormatException('El fichero llegó distinto del original y se ha descartado.');
        }
      }
      _have[item.name] = await part.rename('${dir.path}/${item.name}');
      _busy.remove(item.name);
    } on _Stopped {
      p.running = false;
    } on Object catch (e) {
      p
        ..running = false
        ..checking = false
        ..error = switch (e) {
          FormatException(:final message) => message,
          SocketException() || HandshakeException() => 'Sin conexión. Lo bajado se guarda.',
          TimeoutException() => 'La descarga se ha cortado. Lo bajado se guarda.',
          FileSystemException() => 'No queda espacio en el móvil.',
          _ => 'No se pudo descargar.',
        };
    } finally {
      client.close(force: true);
    }
    notifyListeners();
  }

  void stop(String name) => _busy[name]?._stop = true;

  Future<void> remove(String name) async {
    final f = _have.remove(name);
    _busy.remove(name)?._stop = true;
    notifyListeners();
    if (f != null && await f.exists()) await f.delete();
    final part = File('${(await _directory()).path}/$name.part');
    if (await part.exists()) await part.delete();
  }
}

class _Stopped implements Exception {
  const _Stopped();
}
