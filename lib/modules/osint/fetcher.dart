import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

/// Descarga JSON. Interfaz para poder probar el módulo sin red.
abstract class JsonFetcher {
  Future<Object?> get(Uri uri);
}

/// Error de una fuente, con un texto corto para la interfaz.
class FeedError implements Exception {
  const FeedError(this.message);
  final String message;

  /// Texto corto para cualquier error de una fuente.
  static String textOf(Object e) => e is FeedError ? e.message : 'Formato inesperado';

  @override
  String toString() => message;
}

/// Con `dart:io`: sin dependencias nuevas.
class HttpJsonFetcher implements JsonFetcher {
  HttpJsonFetcher({this.timeout = const Duration(seconds: 25)});
  final Duration timeout;

  @override
  Future<Object?> get(Uri uri) async {
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..userAgent = 'Centinela (app de supervivencia; github.com/UserAsl-ctrll/centinela)';
    try {
      final req = await client.getUrl(uri).timeout(timeout);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final res = await req.close().timeout(timeout);
      final body = await res.transform(utf8.decoder).join().timeout(timeout);
      // 204: la consulta es válida pero no hay nada (p. ej. ningún sismo cerca).
      if (res.statusCode == 204 || (res.statusCode == 200 && body.trim().isEmpty)) return null;
      if (res.statusCode != 200) throw FeedError('Error ${res.statusCode}');
      return jsonDecode(body);
    } on SocketException {
      throw const FeedError('Sin conexión');
    } on HandshakeException {
      throw const FeedError('Conexión no segura');
    } on TimeoutException {
      throw const FeedError('No responde');
    } on FormatException {
      throw const FeedError('Respuesta no válida');
    } on HttpException {
      throw const FeedError('Error de red');
    } finally {
      client.close(force: true);
    }
  }
}

/// Dónde se guarda la última foto del mundo, para verla sin conexión.
abstract class WorldStore {
  Future<String?> read();
  Future<void> write(String data);
}

class PrefsWorldStore implements WorldStore {
  static const key = 'osint.memory.v1';

  @override
  Future<String?> read() async => (await SharedPreferences.getInstance()).getString(key);

  @override
  Future<void> write(String data) async {
    await (await SharedPreferences.getInstance()).setString(key, data);
  }
}

class MemoryWorldStore implements WorldStore {
  String? data;

  @override
  Future<String?> read() async => data;

  @override
  Future<void> write(String data) async {
    this.data = data;
  }
}
