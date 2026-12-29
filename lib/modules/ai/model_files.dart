import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show Listenable;
import 'package:path_provider/path_provider.dart';

import '../../core/depot.dart';
import 'runtime.dart';

/// Un archivo de modelo, con la versión exacta y su huella.
class ModelFile {
  const ModelFile({required this.id, required this.title, required this.name, required this.url, required this.sha256, required this.bytes});
  final String id;
  final String title;
  final String name;
  final Uri url;
  final String sha256;
  final int bytes;
}

/// Los modelos, en su carpeta. Bajan por la cola común ([Depot]) y no por el
/// paquete de IA: aquel dejaba la descarga en manos de un trabajo que Android
/// corta a los nueve minutos y que solo se reanudaba tres veces, así que 2,6 GB
/// con una conexión normal no llegaban nunca.
class ModelFiles {
  ModelFiles({Depot? depot, Future<Directory> Function()? directory})
    : depot = depot ?? Depot.shared,
      _directory = directory ?? _default {
    this.depot.register(kind, const DepotKind());
  }

  static const kind = 'modelo';
  final Depot depot;
  final Future<Directory> Function() _directory;

  static Future<Directory> _default() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/modelos').create(recursive: true);

  static String jobId(String id) => '$kind:$id';
  DepotJob? job(String id) => depot.job(jobId(id));

  Future<String> _path(ModelFile m) async => '${(await _directory()).path}/${m.name}';

  /// El archivo, si está entero. Solo se llama así tras comprobar su huella.
  Future<File?> file(ModelFile m) async {
    final f = File(await _path(m));
    return await f.exists() && await f.length() == m.bytes ? f : null;
  }

  /// Baja [m]. Emite el progreso (0–100) y también cuando cambia lo que
  /// espera. Termina al llegar; falla solo si de verdad no puede seguir.
  Stream<int> fetch(ModelFile m) {
    late final StreamController<int> out;
    void tell() {
      if (!out.isClosed) out.add(((job(m.id)?.value ?? 0) * 100).floor().clamp(0, 99));
    }

    out = StreamController<int>(
      onListen: () async {
        final changes = depot.of(kind)..addListener(tell);
        try {
          final path = await _path(m);
          depot.add(
            DepotJob(id: jobId(m.id), kind: kind, title: m.title, path: path, urls: [m.url], sha256: m.sha256, bytes: m.bytes),
          );
          // Parada por la persona no es terminar: se espera a que la siga.
          while (!await depot.done(jobId(m.id))) {
            if (await file(m) != null) break;
            final j = job(m.id);
            if (j == null) throw const AiDropped();
            if (j.error case final e?) throw FormatException(e);
            await _change(changes);
          }
          out.add(100);
        } on Object catch (e, st) {
          out.addError(e, st);
        } finally {
          changes.removeListener(tell);
          await out.close();
        }
      },
    );
    return out.stream;
  }

  static Future<void> _change(Listenable l) {
    final c = Completer<void>();
    void once() {
      if (!c.isCompleted) c.complete();
      l.removeListener(once);
    }

    l.addListener(once);
    return c.future;
  }

  Future<void> remove(ModelFile m) async {
    await depot.drop(jobId(m.id));
    final f = File(await _path(m));
    if (await f.exists()) await f.delete();
  }
}
