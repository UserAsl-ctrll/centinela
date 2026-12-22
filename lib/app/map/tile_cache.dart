import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/imagery.dart';

/// Descarga una tesela (inyectable: las pruebas y las capturas usan
/// teselas falsas).
typedef TileFetch = Future<Uint8List> Function(String url);

class TileError implements Exception {
  const TileError(this.message, {this.status});
  final String message;
  final int? status;
  @override
  String toString() => 'TileError($message${status == null ? '' : ', $status'})';
}

/// Caché de teselas en el disco del móvil, con límite de tamaño: lo ya
/// visto se ve sin red y no se gastan las cuotas gratuitas de nadie.
///
/// - Cada fuente dice cuánto se guarda ([TileSource.cacheFor]): el mosaico
///   de EOX meses, las escenas de Planetary Computer semanas, las capas de
///   servicios con clave 12 horas.
/// - Sin red, las de datos abiertos se enseñan aunque hayan caducado.
/// - El nombre de cada archivo es un resumen (SHA-1) de fuente/z/x/y: la
///   clave del usuario no queda escrita.
/// - Si pasa del límite, se borran las más antiguas hasta quedar en el 80 %.
class TileCache {
  TileCache({Future<Directory?> Function()? dir, this.maxBytes = defaultMax, TileFetch? fetch, DateTime Function()? clock})
    : _dirFn = dir ?? _defaultDir,
      fetch = fetch ?? httpFetch,
      clock = clock ?? DateTime.now;

  static const defaultMax = 200 << 20;

  /// La de la app. Las pruebas la cambian por una con teselas falsas.
  static TileCache shared = TileCache();

  final Future<Directory?> Function() _dirFn;
  int maxBytes;
  TileFetch fetch;
  final DateTime Function() clock;

  Future<Directory?>? _dir;
  final _inflight = <String, Future<Uint8List?>>{};
  final _pending = <Future<void>>{};

  /// Espera a que terminen de guardarse las teselas descargadas.
  Future<void> flush() => Future.wait(_pending.toList());

  /// Cómo va cada fuente en esta sesión (para decir por qué no se ve).
  final health = <String, TileHealth>{};

  /// Cambia cada vez que una fuente pasa de ir bien a fallar o al revés.
  final ValueNotifier<int> changed = ValueNotifier<int>(0);

  void _note(TileSource src, {Object? error}) {
    final h = health[src.id] ??= TileHealth();
    final wasBad = h.bad;
    if (error == null) {
      h.ok++;
    } else {
      h.fail++;
      h.status = error is TileError ? error.status : null;
    }
    if (h.bad != wasBad) changed.value++;
  }

  void resetHealth(String id) {
    if (health.remove(id) != null) changed.value++;
  }

  /// Por qué una fuente no se ve; null si va bien o aún no se sabe.
  ImageryIssue? issue(TileSource src) {
    final h = health[src.id];
    if (h == null || !h.bad) return null;
    return switch (h.status) {
      401 || 403 => ImageryIssue.badKey,
      null => ImageryIssue.offline,
      _ => ImageryIssue.server,
    };
  }
  int? _bytes;
  int _writes = 0;

  static Future<Directory?> _defaultDir() async {
    try {
      final d = Directory('${(await getApplicationCacheDirectory()).path}/teselas');
      await d.create(recursive: true);
      return d;
    } catch (_) {
      return null; // sin disco (pruebas): solo memoria
    }
  }

  Future<Directory?> get dir => _dir ??= _dirFn();

  static String fileName(String key) => sha1.convert(utf8.encode(key)).toString();

  Future<File?> _file(String key) async {
    final d = await dir;
    return d == null ? null : File('${d.path}/${fileName(key)}');
  }

  /// Lo guardado; null si no está o caducó (salvo con [stale]).
  Future<Uint8List?> read(String key, {Duration? ttl, bool stale = false}) async {
    try {
      final f = await _file(key);
      if (f == null || !await f.exists()) return null;
      if (ttl != null && !stale && clock().difference(await f.lastModified()) > ttl) return null;
      return await f.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String key, Uint8List bytes) async {
    try {
      final f = await _file(key);
      if (f == null) return;
      _bytes ??= await size();
      await f.writeAsBytes(bytes);
      await f.setLastModified(clock());
      _bytes = _bytes! + bytes.length;
      if (_bytes! > maxBytes || ++_writes % 200 == 0) await trim();
    } catch (_) {
      // Disco lleno o sin permiso: se sigue sin caché.
    }
  }

  /// Bytes ocupados.
  Future<int> size() async {
    final d = await dir;
    if (d == null || !await d.exists()) return 0;
    var total = 0;
    await for (final e in d.list()) {
      if (e is File) total += await e.length();
    }
    return total;
  }

  /// Si se pasa del límite, borra las más antiguas hasta el 80 %.
  Future<void> trim() async {
    final d = await dir;
    if (d == null || !await d.exists()) return;
    final files = <(File, int, DateTime)>[];
    await for (final e in d.list()) {
      if (e is File) {
        final st = await e.stat();
        files.add((e, st.size, st.modified));
      }
    }
    var total = files.fold<int>(0, (a, f) => a + f.$2);
    if (total > maxBytes) {
      final goal = maxBytes * 8 ~/ 10;
      files.sort((a, b) => a.$3.compareTo(b.$3));
      for (final f in files) {
        if (total <= goal) break;
        try {
          await f.$1.delete();
          total -= f.$2;
        } catch (_) {}
      }
    }
    _bytes = total;
  }

  Future<void> clear() async {
    final d = await dir;
    if (d != null && await d.exists()) {
      await for (final e in d.list()) {
        try {
          await e.delete();
        } catch (_) {}
      }
    }
    _bytes = 0;
  }

  /// La tesela: disco → red. Sin red, lo guardado aunque haya caducado si la
  /// fuente lo permite. Con [offlineOnly], solo el disco (para el fondo del
  /// zoom anterior mientras carga el nuevo).
  Future<Uint8List?> tile(TileSource src, int z, int x, int y, {bool offlineOnly = false}) {
    final key = src.cacheKey(z, x, y);
    final flight = '${offlineOnly ? 'o' : 'n'}:${src.template.hashCode}:$key';
    // Ojo: la llave se quita en un bloque; si la función devolviera el
    // futuro quitado, whenComplete se esperaría a sí mismo para siempre.
    return _inflight[flight] ??= _tile(src, key, src.url(z, x, y), offlineOnly).whenComplete(() {
      _inflight.remove(flight);
    });
  }

  Future<Uint8List?> _tile(TileSource src, String key, String url, bool offlineOnly) async {
    final ttl = src.cacheFor;
    if (ttl != null) {
      final hit = await read(key, ttl: ttl);
      if (hit != null) return hit;
    }
    if (offlineOnly) return ttl != null && src.keepStale ? read(key, stale: true) : null;
    try {
      final b = await fetch(url);
      if (!looksValid(src, b)) throw const TileError('el servidor no devolvió una tesela');
      _note(src);
      if (ttl != null) {
        final w = write(key, b);
        _pending.add(w);
        unawaited(
          w.whenComplete(() {
            _pending.remove(w);
          }),
        );
      }
      return b;
    } catch (e) {
      // Fuera de la escena (404) no es un fallo de la fuente.
      if (!(e is TileError && e.status == 404)) _note(src, error: e);
      if (ttl != null && src.keepStale) {
        final old = await read(key, stale: true);
        if (old != null) return old;
      }
      rethrow;
    }
  }

  /// Lo que espera la fuente: imagen, o tesela vectorial.
  static bool looksValid(TileSource src, Uint8List b) => src.vector ? looksLikeMvt(b) : looksLikeImage(b);

  /// Protobuf de una tesela vectorial (vacía en mitad del mar), con o sin gzip.
  static bool looksLikeMvt(Uint8List b) => b.isEmpty || b[0] == 0x1A || (b.length > 2 && b[0] == 0x1F && b[1] == 0x8B);

  /// PNG, JPEG, WebP o GIF (no un error en JSON o XML).
  static bool looksLikeImage(Uint8List b) {
    if (b.length < 8) return false;
    if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return true;
    if (b[0] == 0xFF && b[1] == 0xD8) return true;
    if (b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46) return true;
    return b.length > 12 && b[0] == 0x52 && b[1] == 0x49 && b[8] == 0x57 && b[9] == 0x45;
  }

  static HttpClient? _http;

  static HttpClient get _client {
    final c = _http;
    if (c != null) return c;
    final n = HttpClient();
    try {
      n
        ..connectionTimeout = const Duration(seconds: 15)
        ..maxConnectionsPerHost = 6;
    } catch (_) {
      // El cliente falso de las pruebas no tiene estos ajustes.
    }
    return _http = n;
  }

  static const userAgent = 'Centinela/1.0 (mapas sin conexion)'; // solo ASCII: con acentos la petición no sale

  static Future<Uint8List> httpFetch(String url) async {
    final req = await _client.getUrl(Uri.parse(url));
    req.headers.add(HttpHeaders.userAgentHeader, userAgent);
    final res = await req.close().timeout(const Duration(seconds: 30));
    if (res.statusCode == 204) {
      await res.drain<void>();
      return Uint8List(0); // tesela vacía
    }
    if (res.statusCode != 200) {
      await res.drain<void>();
      throw TileError('HTTP ${res.statusCode}', status: res.statusCode);
    }
    final b = BytesBuilder(copy: false);
    await for (final chunk in res.timeout(const Duration(seconds: 30))) {
      b.add(chunk);
    }
    return b.takeBytes();
  }
}

/// Peticiones de una fuente en esta sesión.
class TileHealth {
  int ok = 0;
  int fail = 0;
  int? status;

  /// Falla siempre (al menos 4 veces y ninguna bien).
  bool get bad => fail >= 4 && ok == 0;
}

/// Una tesela como imagen de Flutter, pasando por [TileCache].
@immutable
class TileImage extends ImageProvider<TileImage> {
  const TileImage(this.src, this.z, this.x, this.y, {this.offlineOnly = false, this.cache});
  final TileSource src;
  final int z;
  final int x;
  final int y;
  final bool offlineOnly;
  final TileCache? cache;

  @override
  Future<TileImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture<TileImage>(this);

  @override
  ImageStreamCompleter loadImage(TileImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1, debugLabel: src.cacheKey(z, x, y));

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final b = await (cache ?? TileCache.shared).tile(src, z, x, y, offlineOnly: offlineOnly);
    if (b == null || b.isEmpty) throw const TileError('tesela no guardada');
    return decode(await ui.ImmutableBuffer.fromUint8List(b));
  }

  @override
  bool operator ==(Object other) =>
      other is TileImage &&
      other.src.template == src.template &&
      other.z == z &&
      other.x == x &&
      other.y == y &&
      other.offlineOnly == offlineOnly;

  @override
  int get hashCode => Object.hash(src.template, z, x, y, offlineOnly);
}
