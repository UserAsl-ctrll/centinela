import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../core/zim.dart';

/// Servidor HTTP local (solo 127.0.0.1) que sirve las páginas de los libros ZIM al
/// navegador integrado: `http://127.0.0.1:puerto/libro/ruta`. Así los enlaces, imágenes
/// y estilos de cada libro funcionan tal cual, sin reescribir el HTML.
class ZimServer {
  ZimServer._(this._http, this._open, this._big);

  final HttpServer _http;
  final int _big;

  /// Abre el libro con ese id (nombre del archivo sin .zim), o null si no existe.
  final Future<ZimArchive?> Function(String id) _open;
  final _books = <String, Future<ZimArchive?>>{};

  int get port => _http.port;

  /// [big]: a partir de cuántos bytes se manda a trozos (un vídeo entero no
  /// cabe en memoria).
  static Future<ZimServer> start(Future<ZimArchive?> Function(String id) open, {int big = 2 << 20}) async {
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final s = ZimServer._(http, open, big);
    http.listen(s._handle);
    return s;
  }

  /// Dirección de una página; sin ruta, la portada del libro.
  Uri page(String book, [String? path]) =>
      Uri(scheme: 'http', host: '127.0.0.1', port: port, pathSegments: [book, ...?path?.split('/')]);

  /// Ruta de un artículo tal como la pide el navegador (en ZIM antiguos lleva el espacio de nombres).
  static String articlePath(ZimArchive zim, String path) => zim.newNamespaceScheme ? path : 'A/$path';

  Future<ZimArchive?> book(String id) => _books.putIfAbsent(id, () => _open(id));

  /// Cierra un libro (antes de borrarlo).
  Future<void> forget(String id) async {
    final z = await _books.remove(id);
    await z?.close();
  }

  Future<void> close() async {
    await _http.close(force: true);
    for (final z in _books.values) {
      await (await z)?.close();
    }
    _books.clear();
  }

  /// Lo que sirve esta dirección, ya resuelto (siguiendo redirecciones); null si no existe.
  /// El lector lo usa para saber si un enlace lleva a un PDF antes de abrirlo.
  Future<({ZimArchive zim, ZimEntry entry})?> entryFor(Uri uri) async {
    if (uri.host != '127.0.0.1' || uri.port != port) return null;
    final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segs.isEmpty) return null;
    final zim = await book(segs.first);
    if (zim == null) return null;
    final e = await _locate(zim, segs.skip(1).toList());
    return e == null ? null : (zim: zim, entry: await zim.resolve(e));
  }

  /// La entrada de una ruta dentro del libro (sin ruta, la portada), sin resolver.
  static Future<ZimEntry?> _locate(ZimArchive zim, List<String> rest) {
    if (rest.isEmpty) return zim.mainEntry();
    // Esquema nuevo: todo en "C". Antiguo: el primer tramo es el espacio de nombres (A, I, -…).
    final (ns, path) = zim.newNamespaceScheme || rest.first.length != 1
        ? (zim.articleNamespace, rest.join('/'))
        : (rest.first, rest.skip(1).join('/'));
    return zim.find(ns, path);
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      final segs = req.uri.pathSegments.where((s) => s.isNotEmpty).toList();
      if (segs.isEmpty) return await _fail(res, 404, 'Falta el libro.');
      final zim = await book(segs.first);
      if (zim == null) return await _fail(res, 404, 'Este libro no está en el móvil.');
      final rest = segs.skip(1).toList();
      final e = await _locate(zim, rest);
      if (e == null) {
        return await _fail(res, 404, rest.isEmpty ? 'El libro no tiene portada.' : 'Esta página no está en el libro.');
      }
      // La portada y los alias redirigen a su ruta real: así los enlaces relativos de la página funcionan.
      if (rest.isEmpty || e.isRedirect) return await _redirect(res, segs.first, zim, await zim.resolve(e));
      if (await zim.raw(e) case final r? when r.length > _big) return await _stream(req, zim, e, r);
      final bytes = await zim.content(e);
      res.headers
        ..contentType = ContentType.parse(e.mime ?? 'application/octet-stream')
        ..set(HttpHeaders.cacheControlHeader, 'max-age=86400');
      res.contentLength = bytes.length;
      if (req.method != 'HEAD') res.add(bytes);
      await res.close();
    } catch (err) {
      await _fail(res, 500, 'No se pudo leer: $err');
    }
  }

  static const _chunk = 1 << 19;

  /// Un vídeo o un fichero grande, por trozos y desde donde lo pida el
  /// reproductor (cabecera Range), que es como se salta de un minuto a otro.
  static Future<void> _stream(HttpRequest req, ZimArchive zim, ZimEntry e, ({int offset, int length}) at) async {
    final res = req.response;
    var from = 0, to = at.length - 1;
    final m = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(req.headers.value(HttpHeaders.rangeHeader) ?? '');
    if (m != null) {
      final a = int.tryParse(m[1]!), b = int.tryParse(m[2]!);
      if (a == null && b != null) {
        from = (at.length - b).clamp(0, at.length);
      } else {
        from = a ?? 0;
        if (b != null && b < to) to = b;
      }
      if (from > to) {
        res.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        res.headers.set(HttpHeaders.contentRangeHeader, 'bytes */${at.length}');
        return res.close().then((_) {});
      }
      res.statusCode = HttpStatus.partialContent;
      res.headers.set(HttpHeaders.contentRangeHeader, 'bytes $from-$to/${at.length}');
    }
    res.headers
      ..contentType = ContentType.parse(e.mime ?? 'application/octet-stream')
      ..set(HttpHeaders.acceptRangesHeader, 'bytes');
    res.contentLength = to - from + 1;
    if (req.method != 'HEAD') {
      Stream<List<int>> parts() async* {
        for (var p = from; p <= to; p += _chunk) {
          yield await zim.slice(at.offset + p, (to - p + 1).clamp(0, _chunk));
        }
      }

      await res.addStream(parts());
    }
    await res.close();
  }

  Future<void> _redirect(HttpResponse res, String id, ZimArchive zim, ZimEntry target) async {
    final path = zim.newNamespaceScheme ? target.path : '${target.namespace}/${target.path}';
    res.statusCode = HttpStatus.found;
    res.headers.set(HttpHeaders.locationHeader, '/${Uri(pathSegments: [id, ...path.split('/')])}');
    await res.close();
  }

  static Future<void> _fail(HttpResponse res, int code, String msg) async {
    try {
      res.statusCode = code;
      res.headers.contentType = ContentType.html;
      res.add(
        utf8.encode(
          '<!DOCTYPE html><meta charset="utf-8"><meta name="viewport" content="width=device-width">'
          '<body style="font-family:sans-serif;padding:24px;color:#555">${const HtmlEscape().convert(msg)}</body>',
        ),
      );
      await res.close();
    } catch (_) {
      // la conexión ya se cerró
    }
  }
}
