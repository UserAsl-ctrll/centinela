import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Un vídeo que ha metido la persona.
class OwnVideo {
  const OwnVideo({required this.file, required this.title, required this.topic});
  final File file;
  final String title;

  /// Tema de las guías, para que salga donde toca.
  final String topic;

  String get name => file.uri.pathSegments.last;
  int get bytes => file.existsSync() ? file.lengthSync() : 0;
}

/// Los vídeos de la persona: se copian dentro de la app y se ven sin conexión.
/// No salen del móvil.
class OwnVideos extends ChangeNotifier {
  OwnVideos({Future<Directory> Function()? directory, Future<String?> Function()? pick})
    : _directory = directory ?? _default,
      pick = pick ?? _pickVideo;

  static final shared = OwnVideos().._start();

  static Future<Directory> _default() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/mis_videos').create(recursive: true);

  static Future<String?> _pickVideo() async =>
      (await FilePicker.pickFile(dialogTitle: 'Elige un vídeo', type: FileType.video))?.path;

  final Future<Directory> Function() _directory;

  /// Abre el selector del móvil; null si se cancela.
  final Future<String?> Function() pick;

  List<OwnVideo> _all = const [];
  List<OwnVideo> get all => _all;
  List<OwnVideo> of(String topic) => [
    for (final v in _all)
      if (v.topic == topic) v,
  ];

  void _start() => unawaited(load());

  Future<void>? _loading;
  Future<void> load() => _loading ??= _load();

  static const _index = 'lista.json';

  Future<void> _load() async {
    try {
      final dir = await _directory();
      final f = File('${dir.path}/$_index');
      if (!await f.exists()) return;
      _all = [
        for (final v in (jsonDecode(await f.readAsString()) as List).cast<Map<String, dynamic>>())
          if (File('${dir.path}/${v['fichero']}') case final file when file.existsSync())
            OwnVideo(file: file, title: v['titulo'] as String, topic: v['tema'] as String),
      ];
      notifyListeners();
    } on Object {
      // Sin carpeta (en pruebas) o lista dañada: se empieza de cero.
    }
  }

  Future<void> _save() async {
    final dir = await _directory();
    final tmp = File('${dir.path}/$_index.tmp');
    await tmp.writeAsString(
      jsonEncode([
        for (final v in _all) {'fichero': v.name, 'titulo': v.title, 'tema': v.topic},
      ]),
    );
    await tmp.rename('${dir.path}/$_index');
  }

  /// Copia el fichero dentro de la app. Lanza [FileSystemException] si no cabe.
  Future<OwnVideo> add(String path, {required String title, required String topic}) async {
    await load();
    final dir = await _directory();
    final base = path.split('/').last;
    final ext = base.contains('.') ? base.split('.').last.replaceAll(RegExp('[^A-Za-z0-9]'), '') : 'mp4';
    var n = _all.length + 1;
    while (File('${dir.path}/propio_$n.$ext').existsSync()) {
      n++;
    }
    final to = '${dir.path}/propio_$n.$ext';
    final from = File(path);
    try {
      await from.copy('$to.part');
    } on FileSystemException {
      final part = File('$to.part');
      if (await part.exists()) await part.delete();
      rethrow;
    }
    final v = OwnVideo(file: await File('$to.part').rename(to), title: title, topic: topic);
    _all = [..._all, v];
    await _save();
    notifyListeners();
    // El selector deja su propia copia en la caché: fuera, que ocupa el doble.
    if (path.contains('/cache/')) {
      try {
        await from.delete();
      } on FileSystemException {
        // La limpia Android.
      }
    }
    return v;
  }

  Future<void> remove(OwnVideo v) async {
    _all = [
      for (final x in _all)
        if (x.name != v.name) x,
    ];
    notifyListeners();
    await _save();
    if (await v.file.exists()) await v.file.delete();
  }
}
