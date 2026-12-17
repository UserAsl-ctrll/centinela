import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'library.dart';

/// Pasar libros de un móvil a otro sin internet: uno los comparte por la wifi
/// (la de un refugio o el punto de acceso de uno de los dos) y el otro los
/// descarga con la dirección y un código de 6 cifras que se dicen en persona.
///
/// Es HTTP sin cifrar dentro de la red local: los libros son públicos, lo que
/// protege el código es que nadie más baje libros de tu móvil sin permiso.
/// La integridad la asegura la suma MD5 de cada ZIM, que se comprueba al
/// terminar ([BookLibrary.fetch]).
class BookShare {
  BookShare._(this._http, this._library, this.code);

  final HttpServer _http;
  final BookLibrary _library;

  /// Lo que hay que dictar al otro móvil.
  final String code;
  int get port => _http.port;

  /// Puerto por defecto (si está ocupado, el sistema da otro).
  static const defaultPort = 8790;
  static const _prefix = 'centinela';

  /// Peticiones con un código equivocado seguidas antes de cerrar.
  static const maxBadCodes = 20;
  var _bad = 0;

  /// Descargas empezadas desde aquí (para la interfaz).
  int served = 0;

  static Future<BookShare> start(BookLibrary library, {InternetAddress? address, int? port, String? code}) async {
    final where = address ?? InternetAddress.anyIPv4;
    HttpServer http;
    try {
      http = await HttpServer.bind(where, port ?? defaultPort);
    } on SocketException {
      http = await HttpServer.bind(where, 0);
    }
    final s = BookShare._(http, library, code ?? newCode());
    http.listen((r) => unawaited(s._handle(r)));
    return s;
  }

  static String newCode([Random? rng]) {
    final r = rng ?? Random.secure();
    return List.generate(6, (_) => r.nextInt(10)).join();
  }

  Future<void> close() => _http.close(force: true);

  /// Direcciones de este móvil en la red local, para dictarlas ("192.168.43.1:8790").
  Future<List<String>> addresses() async {
    final out = <String>[];
    for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
      for (final a in i.addresses) {
        if (!a.isLoopback && isLanHost(a.address)) out.add('${a.address}:$port');
      }
    }
    return out;
  }

  /// Comparación en tiempo constante (no da pistas de cuántas cifras acierta).
  bool _codeOk(String? c) {
    if (c == null || c.length != code.length) return false;
    var diff = 0;
    for (var i = 0; i < c.length; i++) {
      diff |= c.codeUnitAt(i) ^ code.codeUnitAt(i);
    }
    return diff == 0;
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      final segs = req.uri.pathSegments;
      if (req.method != 'GET' || segs.length < 2 || segs[0] != _prefix || segs[1] != 'libros') {
        res.statusCode = HttpStatus.notFound;
        return;
      }
      if (!_codeOk(req.uri.queryParameters['c'])) {
        res.statusCode = HttpStatus.forbidden;
        if (++_bad >= maxBadCodes) unawaited(close()); // alguien probando códigos
        return;
      }
      _bad = 0;
      if (segs.length == 2) {
        res.headers.contentType = ContentType.json;
        res.write(
          jsonEncode([
            for (final b in _library.books) {'id': b.id, 'title': b.title, 'bytes': b.bytes, 'lang': b.language},
          ]),
        );
        return;
      }
      final name = segs[2];
      final book = name.endsWith('.zim') ? _library.installed(name.substring(0, name.length - 4)) : null;
      if (segs.length != 3 || book == null || !await book.file.exists()) {
        res.statusCode = HttpStatus.notFound;
        return;
      }
      served++;
      await _sendFile(req, book.file);
    } on Object {
      res.statusCode = HttpStatus.internalServerError;
    } finally {
      await res.close().catchError((_) {});
    }
  }

  /// El archivo, o desde un byte si piden "Range: bytes=N-" (para reanudar).
  static Future<void> _sendFile(HttpRequest req, File f) async {
    final res = req.response;
    final length = await f.length();
    var from = 0;
    final range = req.headers.value(HttpHeaders.rangeHeader);
    final m = range == null ? null : RegExp(r'^bytes=(\d+)-$').firstMatch(range);
    if (m != null) {
      from = int.parse(m[1]!);
      if (from >= length) {
        res
          ..statusCode = HttpStatus.requestedRangeNotSatisfiable
          ..headers.set(HttpHeaders.contentRangeHeader, 'bytes */$length');
        return;
      }
      res
        ..statusCode = HttpStatus.partialContent
        ..headers.set(HttpHeaders.contentRangeHeader, 'bytes $from-${length - 1}/$length');
    }
    res.headers
      ..contentType = ContentType('application', 'octet-stream')
      ..set(HttpHeaders.acceptRangesHeader, 'bytes');
    res.contentLength = length - from;
    await res.addStream(f.openRead(from));
  }

  /// Direcciones privadas (10/8, 172.16/12, 192.168/16, 169.254/16 y la
  /// propia del móvil): solo con ellas se permite HTTP sin cifrar.
  static bool isLanHost(String host) {
    final p = host.split('.');
    if (p.length != 4) return false;
    final n = p.map(int.tryParse).toList();
    if (n.any((x) => x == null || x < 0 || x > 255)) return false;
    final a = n[0]!, b = n[1]!;
    return a == 10 || a == 127 || (a == 172 && b >= 16 && b <= 31) || (a == 192 && b == 168) || (a == 169 && b == 254);
  }

  /// "192.168.43.1:8790" (lo que dicta el otro) → dirección base. Null si no
  /// es una dirección de la red local.
  static Uri? peerBase(String typed) {
    var t = typed.trim();
    if (t.isEmpty) return null;
    if (!t.contains(':')) t = '$t:$defaultPort';
    final uri = Uri.tryParse('http://$t');
    if (uri == null || !isLanHost(uri.host) || !uri.hasPort) return null;
    return Uri(scheme: 'http', host: uri.host, port: uri.port);
  }

  /// Libros que ofrece el otro móvil.
  static Future<List<PeerBook>> list(Uri base, String code, {HttpClient Function()? client}) async {
    final c = (client ?? HttpClient.new)()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await c.getUrl(base.replace(path: '/$_prefix/libros', queryParameters: {'c': code}));
      final res = await req.close().timeout(const Duration(seconds: 15));
      if (res.statusCode == HttpStatus.forbidden) {
        await res.drain<void>();
        throw const FormatException('El código no es correcto.');
      }
      if (res.statusCode != HttpStatus.ok) {
        await res.drain<void>();
        throw FormatException('El otro móvil respondió ${res.statusCode}.');
      }
      final json = jsonDecode(await utf8.decodeStream(res)) as List;
      return [
        for (final e in json.cast<Map<String, dynamic>>())
          if (e['id'] case final String id when RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(id))
            PeerBook(
              id: id,
              title: e['title'] as String? ?? id,
              bytes: (e['bytes'] as num?)?.toInt() ?? 0,
              url: base.replace(path: '/$_prefix/libros/$id.zim', queryParameters: {'c': code}),
            ),
      ];
    } finally {
      c.close(force: true);
    }
  }
}

/// Un libro que ofrece otro móvil.
class PeerBook {
  const PeerBook({required this.id, required this.title, required this.bytes, required this.url});
  final String id, title;
  final int bytes;
  final Uri url;

  /// Para descargarlo como cualquier otro libro (reanuda y comprueba la suma).
  CatalogBook get asCatalog => CatalogBook(
    id: id,
    title: title,
    about: 'Copiado de otro móvil del grupo.',
    topic: 'Del grupo',
    lang: '',
    mb: (bytes / (1 << 20)).ceil(),
    url: url,
  );
}
