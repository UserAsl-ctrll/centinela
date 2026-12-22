import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../core/sanctions.dart';

class WatchNetError implements Exception {
  const WatchNetError(this.message, {this.status});
  final String message;
  final int? status;
  @override
  String toString() => message;
}

/// La red del centro de inteligencia. Bloquea los dominios sancionados en
/// la UE antes de tocar la red.
abstract class WatchNet {
  Future<Uint8List> bytes(Uri uri, {String accept = '*/*', Map<String, String> headers = const {}});

  Future<String> text(Uri uri, {String accept = '*/*', Map<String, String> headers = const {}}) async =>
      utf8.decode(await bytes(uri, accept: accept, headers: headers), allowMalformed: true);

  Future<Object?> json(Uri uri, {Map<String, String> headers = const {}}) async {
    final t = await text(uri, accept: 'application/json', headers: headers);
    try {
      return jsonDecode(t);
    } on FormatException {
      throw const WatchNetError('Respuesta no es JSON');
    }
  }

  /// POST con cuerpo (OAuth, Process API…).
  Future<Uint8List> post(Uri uri, {required List<int> body, Map<String, String> headers = const {}}) =>
      throw const WatchNetError('POST no disponible');

  static void guard(Uri uri) {
    if (EuSanctions.isBlocked(uri)) throw WatchNetError('Fuente sancionada en la UE: ${uri.host}');
  }
}

class HttpWatchNet extends WatchNet {
  HttpWatchNet({this.timeout = const Duration(seconds: 25), this.maxBytes = 25 * 1024 * 1024});
  final Duration timeout;
  final int maxBytes;

  /// Solo ASCII: Dart rechaza una cabecera con acentos y la petición no sale
  /// (así estuvo el vigía sin datos hasta la v0.59).
  static const userAgent = 'Centinela/1.0 (app de preparacion ante crisis)';

  Future<Uint8List> _send(
    String method,
    Uri uri, {
    String accept = '*/*',
    Map<String, String> headers = const {},
    List<int>? body,
  }) async {
    WatchNet.guard(uri);
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..userAgent = userAgent;
    try {
      final req = await client.openUrl(method, uri).timeout(timeout);
      req.headers.set(HttpHeaders.acceptHeader, accept);
      headers.forEach(req.headers.set);
      if (body != null) req.add(body);
      final res = await req.close().timeout(timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        await res.drain<void>().catchError((_) {});
        throw WatchNetError('Error ${res.statusCode}', status: res.statusCode);
      }
      final b = BytesBuilder(copy: false);
      await for (final chunk in res.timeout(timeout)) {
        b.add(chunk);
        if (b.length > maxBytes) throw const WatchNetError('Respuesta demasiado grande');
      }
      return b.takeBytes();
    } on TimeoutException {
      throw const WatchNetError('Tiempo agotado');
    } on SocketException catch (e) {
      throw WatchNetError('Sin conexión (${e.message})');
    } on HandshakeException {
      throw const WatchNetError('Fallo TLS');
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<Uint8List> bytes(Uri uri, {String accept = '*/*', Map<String, String> headers = const {}}) =>
      _send('GET', uri, accept: accept, headers: headers);

  @override
  Future<Uint8List> post(Uri uri, {required List<int> body, Map<String, String> headers = const {}}) =>
      _send('POST', uri, headers: headers, body: body, accept: headers['Accept'] ?? '*/*');
}

/// Para pruebas: respuestas fijas por URL (o por prefijo).
class FakeWatchNet extends WatchNet {
  FakeWatchNet([Map<String, Object> responses = const {}]) : responses = Map.of(responses);

  /// Valor: String, lista de bytes, Map o List (se codifica a JSON) o una excepción.
  final Map<String, Object> responses;
  final requested = <Uri>[];

  Object? _find(Uri uri) {
    final u = uri.toString();
    if (responses.containsKey(u)) return responses[u];
    for (final e in responses.entries) {
      if (u.startsWith(e.key)) return e.value;
    }
    return null;
  }

  @override
  Future<Uint8List> bytes(Uri uri, {String accept = '*/*', Map<String, String> headers = const {}}) async {
    WatchNet.guard(uri);
    requested.add(uri);
    final r = _find(uri);
    return switch (r) {
      null => throw WatchNetError('Sin respuesta de prueba para $uri', status: 404),
      final Exception e => throw e,
      final String s => Uint8List.fromList(utf8.encode(s)),
      final List<int> b => Uint8List.fromList(b),
      _ => Uint8List.fromList(utf8.encode(jsonEncode(r))),
    };
  }

  @override
  Future<Uint8List> post(Uri uri, {required List<int> body, Map<String, String> headers = const {}}) =>
      bytes(uri, headers: headers);
}
