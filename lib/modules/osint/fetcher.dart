import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

/// Descarga JSON o texto (XML de los avisos, CSV del satélite). Interfaz
/// para poder probar el módulo sin red.
abstract class JsonFetcher {
  Future<Object?> get(Uri uri);
  Future<String> text(Uri uri);
}

/// Error de una fuente, con un texto corto para la interfaz.
class FeedError implements Exception {
  const FeedError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Con `dart:io`: sin dependencias nuevas.
class HttpJsonFetcher implements JsonFetcher {
  HttpJsonFetcher({this.timeout = const Duration(seconds: 25)});
  final Duration timeout;

  /// Más que esto no es una respuesta normal de ninguna fuente (el catálogo de
  /// CISA y los avisos de viaje rondan 1,5–2 MB).
  static const maxBytes = 8 << 20;

  @override
  Future<Object?> get(Uri uri) async {
    try {
      final body = await _fetch(uri, 'application/json');
      // 204 / vacío = la fuente no tiene nada que contar (EMSC sin terremotos).
      return body.trim().isEmpty ? null : jsonDecode(body);
    } on FormatException {
      throw const FeedError('Respuesta no válida');
    }
  }

  @override
  Future<String> text(Uri uri) => _fetch(uri, '*/*');

  Future<String> _fetch(Uri uri, String accept) async {
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..userAgent = 'Centinela (app de supervivencia; github.com/UserAsl-ctrll/centinela)';
    try {
      final req = await client.getUrl(uri).timeout(timeout);
      req.headers.set(HttpHeaders.acceptHeader, accept);
      final res = await req.close().timeout(timeout);
      if (res.statusCode == 204) {
        await res.drain<void>().catchError((_) {});
        return '';
      }
      if (res.statusCode != 200) {
        await res.drain<void>().catchError((_) {});
        throw FeedError('Error ${res.statusCode}');
      }
      final bytes = <int>[];
      await for (final chunk in res.timeout(timeout)) {
        bytes.addAll(chunk);
        if (bytes.length > maxBytes) throw const FeedError('Respuesta demasiado grande');
      }
      return utf8.decode(bytes, allowMalformed: true);
    } on SocketException {
      throw const FeedError('Sin conexión');
    } on HandshakeException {
      throw const FeedError('Conexión no segura');
    } on TimeoutException {
      throw const FeedError('No responde');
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

/// Otro dato del vigía en las preferencias, con su propia clave.
class PrefsKeyStore implements WorldStore {
  const PrefsKeyStore(this.key);
  final String key;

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
