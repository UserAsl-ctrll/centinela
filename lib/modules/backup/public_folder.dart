import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';

/// Lo que la copia necesita del sistema. Aparte, para poder probarla.
abstract class BackupDevice {
  /// Guarda en Descargas/Centinela y deja las [keep] últimas. Devuelve dónde.
  Future<String> save(String name, List<int> bytes, {required int keep});

  /// Deja elegir un fichero (null: no eligió ninguno).
  Future<List<int>?> pick();

  /// Vuelve a abrir la app, para que cada parte lea lo recuperado.
  Future<bool> restart();
}

class PublicFolder implements BackupDevice {
  static const _channel = MethodChannel('centinela/backup');

  @override
  Future<String> save(String name, List<int> bytes, {required int keep}) async =>
      await _channel
          .invokeMethod<String>('save', {'name': name, 'bytes': Uint8List.fromList(bytes), 'keep': keep})
          .timeout(const Duration(seconds: 30)) ??
      'Descargas/Centinela';

  @override
  Future<List<int>?> pick() async => (await FilePicker.pickFile(dialogTitle: 'Elige la copia de Centinela'))?.readAsBytes();

  @override
  Future<bool> restart() async {
    try {
      return await _channel.invokeMethod<bool>('restart').timeout(const Duration(seconds: 5)) ?? false;
    } catch (_) {
      return false;
    }
  }
}
