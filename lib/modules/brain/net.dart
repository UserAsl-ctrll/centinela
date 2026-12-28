import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../core/sanctions.dart';

class BrainNetError implements Exception {
  const BrainNetError(this.message, {this.status});
  final String message;
  final int? status;
  @override
  String toString() => message;
}

/// La red del buscador: solo https, sin medios sancionados en la UE, sin
/// direcciones internas, con tope de tiempo y de tamaño.
abstract class BrainNet {
  /// [url] final tras las redirecciones, con su texto.
  Future<({String text, Uri url, int bytes})> get(Uri uri, {Map<String, String> headers = const {}, String accept = '*/*', int maxBytes = 1500000});

  /// Lanza si no se puede visitar.
  static void guard(Uri uri) {
    if (uri.scheme != 'https') throw const BrainNetError('Solo páginas seguras (https)');
    if (EuSanctions.isBlocked(uri)) throw BrainNetError('Fuente sancionada en la UE: ${uri.host}');
    final h = uri.host.toLowerCase();
    if (h.isEmpty || !h.contains('.') || h.endsWith('.local') || h.endsWith('.internal') || InternetAddress.tryParse(h.replaceAll(RegExp(r'[\[\]]'), '')) != null) {
      throw const BrainNetError('Dirección no permitida');
    }
  }
}

class HttpBrainNet implements BrainNet {
  HttpBrainNet({this.timeout = const Duration(seconds: 15)});
  final Duration timeout;

  /// Solo ASCII: Dart rechaza una cabecera con acentos.
  static const userAgent = 'Centinela/1.0 (app de preparacion ante crisis)';

  @override
  Future<({String text, Uri url, int bytes})> get(
    Uri uri, {
    Map<String, String> headers = const {},
    String accept = '*/*',
    int maxBytes = 1500000,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..userAgent = userAgent;
    try {
      var u = uri;
      for (var hop = 0; hop < 5; hop++) {
        BrainNet.guard(u);
        final req = await client.getUrl(u).timeout(timeout);
        req.followRedirects = false;
        req.headers.set(HttpHeaders.acceptHeader, accept);
        // Las claves solo van al servidor para el que son.
        if (u.host == uri.host) headers.forEach(req.headers.set);
        final res = await req.close().timeout(timeout);
        final to = res.headers.value(HttpHeaders.locationHeader);
        if (res.statusCode >= 300 && res.statusCode < 400 && to != null) {
          await res.drain<void>().timeout(timeout);
          u = u.resolve(to);
          continue;
        }
        if (res.statusCode != 200) {
          throw BrainNetError('Error ${res.statusCode}', status: res.statusCode);
        }
        final b = BytesBuilder(copy: false);
        await for (final chunk in res.timeout(timeout)) {
          b.add(chunk);
          if (b.length > maxBytes) break; // con el principio basta
        }
        final bytes = b.takeBytes();
        final latin = (res.headers.contentType?.charset ?? '').toLowerCase().startsWith('iso-8859');
        return (text: latin ? latin1.decode(bytes) : utf8.decode(bytes, allowMalformed: true), url: u, bytes: bytes.length);
      }
      throw const BrainNetError('Demasiadas redirecciones');
    } on TimeoutException {
      throw const BrainNetError('Tiempo agotado');
    } on SocketException {
      throw const BrainNetError('Sin conexión');
    } on HandshakeException {
      throw const BrainNetError('Conexión no segura');
    } finally {
      client.close(force: true);
    }
  }
}

/// robots.txt: lo que un sitio pide no leer, no se lee.
class Robots {
  Robots(this._rules);

  /// (permitir, patrón).
  final List<(bool, String)> _rules;

  static const token = 'centinela';

  static Robots parse(String txt) {
    final groups = <String, List<(bool, String)>>{};
    var agents = <String>[];
    var inRules = false;
    for (final raw in const LineSplitter().convert(txt.replaceAll('\u{feff}', ''))) {
      final line = raw.split('#').first.trim();
      final i = line.indexOf(':');
      if (i < 0) continue;
      final k = line.substring(0, i).trim().toLowerCase();
      final v = line.substring(i + 1).trim();
      if (k == 'user-agent') {
        if (inRules) {
          agents = [];
          inRules = false;
        }
        agents.add(v.toLowerCase());
        groups.putIfAbsent(v.toLowerCase(), () => []);
      } else if (k == 'allow' || k == 'disallow') {
        inRules = true;
        if (v.isEmpty) continue;
        for (final a in agents) {
          groups[a]!.add((k == 'allow', v));
        }
      }
    }
    return Robots(groups[token] ?? groups['*'] ?? const []);
  }

  static bool _match(String pattern, String path) {
    final end = pattern.endsWith(r'$');
    final p = end ? pattern.substring(0, pattern.length - 1) : pattern;
    return RegExp('^${p.split('*').map(RegExp.escape).join('.*')}${end ? r'$' : ''}').hasMatch(path);
  }

  /// Gana la regla más larga; a igualdad, permitir.
  bool allows(Uri uri) {
    final path = uri.hasQuery ? '${uri.path}?${uri.query}' : (uri.path.isEmpty ? '/' : uri.path);
    (bool, String)? best;
    for (final r in _rules) {
      if (!_match(r.$2, path)) continue;
      if (best == null || r.$2.length > best.$2.length || (r.$2.length == best.$2.length && r.$1)) best = r;
    }
    return best?.$1 ?? true;
  }
}
