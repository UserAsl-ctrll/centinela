import 'package:shared_preferences/shared_preferences.dart';

/// Almacenamiento clave → texto (semilla de identidad de la malla,
/// contactos, mensajes, camino, puntos…). Inyectable para los tests.
abstract class KeyValueStore {
  Future<String?> read(String key);

  /// null borra la clave.
  Future<void> write(String key, String? value);
}

class PrefsStore implements KeyValueStore {
  @override
  Future<String?> read(String key) async => (await SharedPreferences.getInstance()).getString(key);

  @override
  Future<void> write(String key, String? value) async {
    final p = await SharedPreferences.getInstance();
    value == null ? await p.remove(key) : await p.setString(key, value);
  }
}

/// En memoria: para tests y simulaciones.
class MemoryStore implements KeyValueStore {
  final data = <String, String>{};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String? value) async {
    if (value == null) {
      data.remove(key);
    } else {
      data[key] = value;
    }
  }
}
