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

/// Respuesta a una petición condicional.
class FeedReply {
  const FeedReply({this.body = const [], this.etag, this.modified, this.wire = 0, this.fresh = true});
  final List<int> body;
  final String? etag;
  final String? modified;

  /// Lo que viajó por la red (comprimido), en bytes.
  final int wire;

  /// false: «sin cambios».
  final bool fresh;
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

  /// Un feed con «¿ha cambiado desde…?»: si no hay nada nuevo, la web contesta
  /// 304 sin mandarlo. Sin validadores (o en pruebas) se baja entero. Si
  /// [enough] dice que ya basta con lo que ha llegado, se corta ahí.
  Future<FeedReply> conditional(Uri uri, {
    String? etag,
    String? modified,
    Duration timeout = const Duration(seconds: 8),
    bool Function(List<int> soFar)? enough,
  }) async {
    final b = await bytes(uri, accept: feedAccept);
    return FeedReply(body: b, wire: b.length);
  }

  static const feedAccept = 'application/rss+xml, application/atom+xml, application/xml;q=0.9, */*;q=0.5';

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

  /// Un solo cliente para el sondeo: las fuentes que comparten servidor
  /// reutilizan la conexión.
  HttpClient? _feeds;

  /// Tope por feed, comprimido y ya abierto.
  static const maxFeedWire = 1536 * 1024;
  static const maxFeedText = 6 * 1024 * 1024;

  @override
  Future<FeedReply> conditional(
    Uri uri, {
    String? etag,
    String? modified,
    Duration timeout = const Duration(seconds: 8),
    bool Function(List<int> soFar)? enough,
  }) async {
    WatchNet.guard(uri);
    final client = _feeds ??= HttpClient()
      ..userAgent = userAgent
      ..connectionTimeout = timeout
      ..idleTimeout = const Duration(seconds: 10)
      ..autoUncompress = false;
    HttpClientRequest? req;
    Future<FeedReply> go() async {
      final q = req = await client.getUrl(uri);
      q.headers
        // Con las mayúsculas de siempre: algunas webs rechazan las cabeceras
        // en minúsculas que pone Dart por defecto.
        ..set('User-Agent', userAgent, preserveHeaderCase: true)
        ..set('Accept', WatchNet.feedAccept, preserveHeaderCase: true)
        ..set('Accept-Encoding', 'gzip', preserveHeaderCase: true);
      if (etag != null) q.headers.set('If-None-Match', etag, preserveHeaderCase: true);
      if (modified != null) q.headers.set('If-Modified-Since', modified, preserveHeaderCase: true);
      final res = await q.close();
      if (res.redirects.isNotEmpty) WatchNet.guard(uri.resolveUri(res.redirects.last.location));
      if (res.statusCode == HttpStatus.notModified) {
        await res.drain<void>();
        return const FeedReply(fresh: false);
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        await res.drain<void>();
        throw WatchNetError('Error ${res.statusCode}', status: res.statusCode);
      }
      // Se abre según llega: si ya se ve algo conocido, no hace falta el resto.
      final text = _Capped(maxFeedText);
      ByteConversionSink? unzip;
      var wire = 0, checked = 0;
      // Los dos primeros bytes dicen si viene comprimido; hay webs que mandan
      // el primero suelto.
      List<int>? held = const [];
      await for (var chunk in res) {
        wire += chunk.length;
        if (held != null) {
          chunk = [...held, ...chunk];
          if (chunk.length < 2) {
            held = chunk;
            continue;
          }
          held = null;
          if (chunk[0] == 0x1f && chunk[1] == 0x8b) unzip = gzip.decoder.startChunkedConversion(text);
        }
        if (wire > maxFeedWire) throw const WatchNetError('Respuesta demasiado grande');
        unzip == null ? text.add(chunk) : unzip.add(chunk);
        if (enough != null && wire - checked >= 12 * 1024) {
          checked = wire;
          if (enough(text.bytes.toBytes())) {
            return FeedReply(
              body: text.bytes.takeBytes(),
              wire: wire,
              etag: res.headers.value(HttpHeaders.etagHeader),
              modified: res.headers.value(HttpHeaders.lastModifiedHeader),
            );
          }
        }
      }
      if (held != null) text.add(held);
      unzip?.close();
      return FeedReply(
        body: text.bytes.takeBytes(),
        wire: wire,
        etag: res.headers.value(HttpHeaders.etagHeader),
        modified: res.headers.value(HttpHeaders.lastModifiedHeader),
      );
    }

    try {
      return await go().timeout(timeout);
    } on TimeoutException {
      req?.abort();
      throw const WatchNetError('Tiempo agotado');
    } on SocketException catch (e) {
      throw WatchNetError('Sin conexión (${e.message})');
    } on HandshakeException {
      throw const WatchNetError('Fallo TLS');
    } on HttpException catch (e) {
      throw WatchNetError('Respuesta rota (${e.message})');
    } on FormatException {
      throw const WatchNetError('Respuesta rota');
    }
  }

  @override
  Future<Uint8List> bytes(Uri uri, {String accept = '*/*', Map<String, String> headers = const {}}) =>
      _send('GET', uri, accept: accept, headers: headers);

  @override
  Future<Uint8List> post(Uri uri, {required List<int> body, Map<String, String> headers = const {}}) =>
      _send('POST', uri, headers: headers, body: body, accept: headers['Accept'] ?? '*/*');
}

/// Junta trozos hasta un tope.
class _Capped implements Sink<List<int>> {
  _Capped(this.max);
  final int max;
  final bytes = BytesBuilder(copy: false);

  @override
  void add(List<int> chunk) {
    if (bytes.length + chunk.length > max) throw const WatchNetError('Respuesta demasiado grande');
    bytes.add(chunk);
  }

  @override
  void close() {}
}

/// Lo que el sondeo acaba de bajar, para quien lea la misma dirección (las
/// voces por bloques, el flanco este…): no se baja dos veces.
class SharedNet extends WatchNet {
  SharedNet(this.inner, this.now);
  final WatchNet inner;
  final DateTime Function() now;

  /// Hasta cuándo vale lo bajado.
  static const keep = Duration(minutes: 40);
  static const maxKept = 60;

  final _asked = <String>{};
  final _kept = <String, ({DateTime at, Uint8List body})>{};

  /// Bajadas ahorradas (para el diagnóstico y las pruebas).
  int saved = 0;

  @override
  Future<Uint8List> bytes(Uri uri, {String accept = '*/*', Map<String, String> headers = const {}}) {
    WatchNet.guard(uri);
    final k = '$uri';
    if (headers.isEmpty) {
      if (_asked.length < 400) _asked.add(k);
      if (_kept[k] case final c? when now().difference(c.at) <= keep) {
        saved++;
        return Future.value(c.body);
      }
    }
    return inner.bytes(uri, accept: accept, headers: headers);
  }

  @override
  Future<FeedReply> conditional(
    Uri uri, {
    String? etag,
    String? modified,
    Duration timeout = const Duration(seconds: 8),
    bool Function(List<int> soFar)? enough,
  }) async {
    final k = '$uri';
    // Si alguien más lee esta dirección, hace falta entera.
    final shared = _asked.contains(k);
    final r = await inner.conditional(
      uri,
      etag: etag,
      modified: modified,
      timeout: timeout,
      enough: shared ? null : enough,
    );
    if (!shared) return r;
    if (r.fresh) {
      _kept.remove(k);
      _kept[k] = (at: now(), body: Uint8List.fromList(r.body));
      if (_kept.length > maxKept) _kept.remove(_kept.keys.first);
    } else if (_kept[k] case final c?) {
      _kept[k] = (at: now(), body: c.body);
    }
    return r;
  }

  @override
  Future<Uint8List> post(Uri uri, {required List<int> body, Map<String, String> headers = const {}}) =>
      inner.post(uri, body: body, headers: headers);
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
