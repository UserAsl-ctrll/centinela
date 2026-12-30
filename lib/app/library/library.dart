import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/depot.dart';
import '../../core/zim.dart';
import 'zim_server.dart';

/// Un libro del catálogo de Saber (`assets/saber/biblioteca.json`).
class CatalogBook {
  const CatalogBook({
    required this.id,
    required this.title,
    required this.about,
    required this.topic,
    required this.lang,
    required this.mb,
    this.flavour,
    this.url,
  });

  /// Nombre del libro en Kiwix (y del archivo en el móvil: `<id>.zim`).
  final String id;
  final String title, about, topic, lang;

  /// Tamaño orientativo; el real lo da el servidor al descargar.
  final int mb;

  /// Variante en Kiwix ("nopic", "maxi"…), si el libro tiene varias.
  final String? flavour;

  /// Descarga directa; si falta, se busca la edición más reciente en el catálogo de Kiwix.
  final Uri? url;

  /// Ignora las entradas incompletas: un catálogo con campos nuevos sigue valiendo.
  static List<CatalogBook> parse(String json) {
    final out = <CatalogBook>[];
    for (final e in (jsonDecode(json) as Map)['books'] as List) {
      try {
        final m = (e as Map).cast<String, Object?>();
        final url = m['url'] == null ? null : Uri.parse(m['url']! as String);
        if (url != null && url.scheme != 'https') continue;
        out.add(
          CatalogBook(
            id: m['id']! as String,
            title: m['title']! as String,
            about: m['about']! as String,
            topic: m['topic']! as String,
            lang: m['lang']! as String,
            mb: (m['mb']! as num).toInt(),
            flavour: m['flavour'] as String?,
            url: url,
          ),
        );
      } on Object {
        continue;
      }
    }
    return out;
  }
}

/// Un libro guardado en el móvil.
class InstalledBook {
  const InstalledBook({
    required this.id,
    required this.file,
    required this.bytes,
    required this.title,
    this.description,
    this.language,
  });

  final String id;
  final File file;
  final int bytes;
  final String title;
  final String? description, language;
}

/// Una descarga en marcha o detenida (lo bajado sigue en `<id>.zim.part`).
class BookDownload {
  const BookDownload(this.book, this.job);
  final CatalogBook book;
  final DepotJob job;

  int get received => job.received;
  int? get total => job.size;
  bool get running => job.running;
  bool get checking => job.checking;
  String? get error => job.error;

  /// Por qué espera, si espera.
  String? get waiting => job.state == JobState.waiting ? job.note : null;
  double? get progress => job.value;
}

/// Los libros ZIM de Saber: los que hay en el móvil, las descargas y el servidor local
/// con el que el lector los abre. Todo vive en la carpeta de la app, en `biblioteca/`.
class BookLibrary extends ChangeNotifier {
  BookLibrary({Future<Directory> Function()? directory, Uri? kiwix, Depot? depot})
    : _directory = directory ?? _defaultDirectory,
      _own = depot == null && directory != null,
      _depot = depot ?? (directory == null ? Depot.shared : Depot()),
      _kiwix = kiwix ?? kiwixCatalog {
    _depot
      ..register(kind, DepotKind(resolve: _resolve, check: _check, finish: _finish))
      ..of(kind).addListener(notifyListeners);
  }

  /// La de la app. Vive aunque se cierre la pantalla: las descargas siguen.
  static final shared = BookLibrary();
  static const kind = 'libro';

  /// Catálogo OPDS oficial de Kiwix.
  static final kiwixCatalog = Uri.parse('https://library.kiwix.org/catalog/v2/entries');

  final Future<Directory> Function() _directory;
  final Depot _depot;
  final bool _own;
  final Uri _kiwix;

  var _books = <InstalledBook>[];
  final _indexes = <String, Future<ZimTitleIndex>>{};
  Future<void>? _loading;
  Future<ZimServer>? _server;

  List<InstalledBook> get books => List.unmodifiable(_books);
  BookDownload? download(String id) => switch (_depot.job('$kind:$id')) {
    final j? => _of(j),
    null => null,
  };
  Iterable<BookDownload> get downloads => [for (final j in _depot.jobs) if (j.kind == kind) _of(j)];

  static BookDownload _of(DepotJob j) {
    final x = j.extra;
    String s(String k) => x[k] as String? ?? '';
    return BookDownload(
      CatalogBook(
        id: j.id.substring(kind.length + 1),
        title: j.title,
        about: s('about'),
        topic: s('topic'),
        lang: s('lang'),
        mb: x['mb'] as int? ?? 0,
        flavour: x['flavour'] as String?,
        url: j.urls.firstOrNull,
      ),
      j,
    );
  }
  InstalledBook? installed(String id) => _books.where((b) => b.id == id).firstOrNull;

  static Future<Directory> _defaultDirectory() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/biblioteca').create(recursive: true);

  /// Carga los libros guardados (una vez). Un archivo dañado se ignora.
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final dir = await _directory();
      final found = <InstalledBook>[];
      for (final f in dir.listSync().whereType<File>().where((f) => f.path.endsWith('.zim'))) {
        final book = await _describe(f);
        if (book != null) found.add(book);
      }
      final parts = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.zim.part'));
      for (final p in parts) {
        final id = _idOf(p.path.substring(0, p.path.length - 5));
        // A medias y sin apuntar en la cola: se ofrece «Reanudar».
        _depot.adopt(
          DepotJob(id: '$kind:$id', kind: kind, title: id, path: p.path.substring(0, p.path.length - 5))..received = p.lengthSync(),
        );
      }
      _books = found..sort(_byTitle);
      notifyListeners();
    } on Object {
      // Sin carpeta disponible (p. ej. en tests): sin libros.
    }
  }

  static int _byTitle(InstalledBook a, InstalledBook b) => a.title.toLowerCase().compareTo(b.title.toLowerCase());
  static String _idOf(String path) => path.split(Platform.pathSeparator).last.replaceAll(RegExp(r'\.zim$'), '');

  static Future<InstalledBook?> _describe(File f) async {
    try {
      final zim = await ZimArchive.openFile(f.path);
      try {
        final id = _idOf(f.path);
        final title = (await zim.metadata('Title'))?.trim();
        return InstalledBook(
          id: id,
          file: f,
          bytes: f.lengthSync(),
          title: title == null || title.isEmpty ? id : title,
          description: (await zim.metadata('Description'))?.trim(),
          language: await zim.metadata('Language'),
        );
      } finally {
        await zim.close();
      }
    } on Object {
      return null;
    }
  }

  // ------------------------------------------------------------------ lector
  /// Servidor local del lector (se arranca la primera vez).
  Future<ZimServer> server() => _server ??= ZimServer.start((id) async {
    final b = installed(id);
    return b == null ? null : ZimArchive.openFile(b.file.path);
  });

  /// Índice de títulos para buscar en un libro (se construye una vez, en otro isolate).
  Future<ZimTitleIndex> index(InstalledBook b) {
    final f = _indexes[b.id] ??= ZimTitleIndex.buildFromFile(b.file.path);
    f.then<void>((_) {}, onError: (Object _) => _indexes.remove(b.id)); // si falla, se reintenta luego
    return f;
  }

  @override
  void dispose() {
    _depot.of(kind).removeListener(notifyListeners);
    if (_own) _depot.dispose();
    _server?.then((s) => s.close());
    super.dispose();
  }

  // -------------------------------------------------------------- descargas
  /// Descarga (o reanuda) un libro por la cola común. No lanza: si no puede,
  /// el motivo queda en [BookDownload.error].
  Future<void> fetch(CatalogBook book, {bool anyNetwork = false}) async {
    final dir = await _directory();
    _depot.add(
      DepotJob(
        id: '$kind:${book.id}',
        kind: kind,
        title: book.title,
        path: '${dir.path}/${book.id}.zim',
        urls: [?book.url],
        // Orientativo: para saber si espera al wifi y si cabe.
        bytes: book.mb << 20,
        anyNetwork: anyNetwork || Depot.isLanHost(book.url?.host ?? ''),
        extra: {
          'about': book.about,
          'topic': book.topic,
          'lang': book.lang,
          'mb': book.mb,
          'flavour': ?book.flavour,
        },
      ),
    );
    await _depot.done('$kind:${book.id}');
  }

  Future<String?> _check(DepotJob j, File part) async {
    if (await _describe(part) == null) return 'El archivo descargado no es un libro válido. Vuelve a intentarlo.';
    // La suma MD5 del propio ZIM: si algo llegó cambiado (un corte, poca
    // memoria, alguien en medio de la wifi), se descarta.
    if (!await ZimArchive.verifyFile(part.path)) return 'El libro llegó dañado y se ha descartado. Vuelve a descargarlo.';
    return null;
  }

  Future<void> _finish(DepotJob j, File part) async {
    final id = _idOf(j.path);
    await forgetFile(id);
    final file = await part.rename(j.path);
    final installed = await _describe(file);
    if (installed == null) {
      await file.delete();
      throw const FormatException('El archivo descargado no es un libro válido. Vuelve a intentarlo.');
    }
    _books = [..._books.where((b) => b.id != id), installed]..sort(_byTitle);
  }

  /// Detiene la descarga; lo bajado se queda para reanudar.
  void cancel(String id) => _depot.pause('$kind:$id');

  /// Deja de esperar al wifi.
  void useMobileData(String id) => _depot.resume('$kind:$id', anyNetwork: true);

  /// Borra lo descargado a medias.
  Future<void> discard(String id) => _depot.drop('$kind:$id');

  /// Dirección de la edición más reciente en el catálogo de Kiwix (y su réplica principal).
  Future<List<Uri>> _resolve(DepotJob j, HttpClient client) async {
    final query = _kiwix.replace(queryParameters: {'name': _idOf(j.path), 'count': '20'});
    final res = await Depot.follow(client, query);
    if (res.statusCode != 200) {
      await res.drain<void>();
      throw HttpException('El catálogo de Kiwix respondió ${res.statusCode}.'); // se vuelve a intentar
    }
    final xml = await utf8.decodeStream(res.timeout(const Duration(seconds: 30)));
    final url = kiwixDownloadUrl(xml, j.extra['flavour'] as String?);
    if (url == null) throw const FormatException('Este libro ya no está en el catálogo de Kiwix.');
    return [url, if (url.host == 'lb.download.kiwix.org') url.replace(host: 'mirror.download.kiwix.org')];
  }

  /// Del Atom de Kiwix, el enlace .zim de la variante pedida (sin el ".meta4" de Metalink).
  @visibleForTesting
  static Uri? kiwixDownloadUrl(String xml, String? flavour) {
    for (final m in RegExp(r'<entry>([\s\S]*?)</entry>').allMatches(xml)) {
      final e = m[1]!;
      final f = RegExp(r'<flavour>([^<]*)</flavour>').firstMatch(e)?[1] ?? '';
      if (flavour != null && f != flavour) continue;
      final link = RegExp(r'<link\b[^>]*type="application/x-zim"[^>]*>').firstMatch(e)?[0];
      final href = link == null ? null : RegExp(r'href="([^"]+)"').firstMatch(link)?[1];
      if (href == null) continue;
      final url = Uri.parse(href.replaceAll('&amp;', '&').replaceFirst(RegExp(r'\.meta4$'), ''));
      if (url.scheme == 'https') return url;
    }
    return null;
  }

  // --------------------------------------------------- importar y borrar
  /// Copia un .zim elegido por el usuario (de otro móvil, de un pendrive…).
  Future<InstalledBook> import(String path) async {
    final src = File(path);
    final ok = await _describe(src);
    if (ok == null) throw const FormatException('Ese archivo no es un libro ZIM.');
    final dir = await _directory();
    final id = _idOf(path).replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    final file = File('${dir.path}/$id.zim');
    if (src.absolute.path != file.absolute.path) {
      await forgetFile(id);
      final tmp = File('${file.path}.tmp');
      await src.copy(tmp.path);
      await tmp.rename(file.path);
    }
    final book = (await _describe(file))!;
    _books = [..._books.where((b) => b.id != id), book]..sort(_byTitle);
    notifyListeners();
    return book;
  }

  Future<void> remove(InstalledBook b) async {
    _books = [..._books.where((x) => x.id != b.id)];
    notifyListeners();
    await forgetFile(b.id);
    if (await b.file.exists()) await b.file.delete();
  }

  /// Suelta el archivo de un libro (lector e índice) antes de sustituirlo o borrarlo.
  Future<void> forgetFile(String id) async {
    _indexes.remove(id);
    final s = await _server;
    await s?.forget(id);
  }
}

/// Para la interfaz: "1,2 GB", "640 MB".
String fmtSize(int bytes) => Depot.sizeLabel(bytes);
