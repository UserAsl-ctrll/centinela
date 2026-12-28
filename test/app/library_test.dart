import 'dart:io';
import 'dart:typed_data';

import 'package:centinela/app/library/library.dart';
import 'package:centinela/app/library/zim_server.dart';
import 'package:centinela/core/zim.dart';
import 'package:flutter_test/flutter_test.dart';

const fixture = 'test/fixtures/saber_test.zim';

/// Servidor de descargas falso: sirve [body] en /libro.zim, con o sin "Range".
class FakeMirror {
  FakeMirror._(this.http, this.body, this.ranges);
  final HttpServer http;
  Uint8List body;
  bool ranges;
  final seen = <String?>[];

  static Future<FakeMirror> start(Uint8List body, {bool ranges = true}) async {
    final m = FakeMirror._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0), body, ranges);
    m.http.listen(m._handle);
    return m;
  }

  Uri url(String path) => Uri.parse('http://127.0.0.1:${http.port}$path');

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    if (req.uri.path == '/salto') {
      res
        ..statusCode = 302
        ..headers.set('location', '/libro.zim');
      return res.close();
    }
    if (req.uri.path != '/libro.zim') {
      res.statusCode = 404;
      return res.close();
    }
    final range = req.headers.value('range');
    seen.add(range);
    final from = ranges && range != null ? int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)![1]!) : 0;
    if (from >= body.length) {
      res.statusCode = 416;
      return res.close();
    }
    if (from > 0) {
      res.statusCode = 206;
      res.headers.set('content-range', 'bytes $from-${body.length - 1}/${body.length}');
    }
    res.contentLength = body.length - from;
    res.add(body.sublist(from));
    await res.close();
  }
}

CatalogBook book(Uri url) =>
    CatalogBook(id: 'prueba', title: 'Prueba', about: '', topic: 'Medicina', lang: 'es', mb: 1, url: url);

void main() {
  final zimBytes = File(fixture).readAsBytesSync();
  late Directory dir;
  late BookLibrary lib;
  late FakeMirror mirror;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('biblioteca');
    lib = BookLibrary(directory: () async => dir);
    mirror = await FakeMirror.start(zimBytes);
  });
  tearDown(() async {
    lib.dispose();
    await mirror.http.close(force: true);
    await dir.delete(recursive: true);
  });

  group('servidor local', () {
    late ZimServer server;
    setUp(() async => server = await ZimServer.start((id) async => id == 'b' ? ZimArchive.openFile(fixture) : null));
    tearDown(() => server.close());

    Future<HttpClientResponse> get(String path) async {
      final c = HttpClient();
      final req = await c.getUrl(Uri.parse('http://127.0.0.1:${server.port}$path'))
        ..followRedirects = false;
      return req.close();
    }

    test('lo grande se manda a trozos y desde donde se pida (vídeos)', () async {
      final zim = await ZimArchive.openFile(fixture);
      final small = await ZimServer.start((_) => ZimArchive.openFile(fixture), big: 0);
      addTearDown(small.close);
      addTearDown(zim.close);
      final e = (await zim.find(zim.articleNamespace, 'docs/manual.pdf'))!;
      final all = await zim.content(e);
      final raw = await zim.raw(e);
      if (raw != null) expect(await zim.slice(raw.offset, raw.length), all);
      final c = HttpClient();
      addTearDown(c.close);
      final req = await c.getUrl(small.page('b', ZimServer.articlePath(zim, 'docs/manual.pdf')));
      if (raw != null) req.headers.set(HttpHeaders.rangeHeader, 'bytes=5-14');
      final res = await req.close();
      final body = [for (final p in await res.toList()) ...p];
      if (raw != null) {
        expect(res.statusCode, 206);
        expect(res.headers.value(HttpHeaders.contentRangeHeader), 'bytes 5-14/${all.length}');
        expect(body, all.sublist(5, 15));
      } else {
        expect(body, all);
      }
    });

    test('la portada y los alias redirigen a su ruta real', () async {
      final home = await get('/b');
      expect(home.statusCode, 302);
      expect(home.headers.value('location'), '/b/Inicio');
      final alias = await get('/b/Quemadura');
      expect(alias.headers.value('location'), '/b/Quemaduras');
    });

    test('sirve páginas con su tipo, y 404 en español', () async {
      final page = await get('/b/Quemaduras');
      expect(page.statusCode, 200);
      expect(page.headers.contentType!.mimeType, 'text/html');
      expect(await page.transform(const SystemEncoding().decoder).join(), contains('20 minutos'));
      expect((await get('/b/img/punto.png')).headers.contentType!.mimeType, 'image/png');
      final missing = await get('/b/No_existe');
      expect(missing.statusCode, 404);
      expect(await missing.transform(const SystemEncoding().decoder).join(), contains('no está en el libro'));
      expect((await get('/otro/Inicio')).statusCode, 404);
    });

    test('distingue los PDF antes de abrirlos', () async {
      final pdf = await server.entryFor(server.page('b', 'docs/manual.pdf'));
      expect(pdf!.entry.mime, 'application/pdf');
      expect((await server.entryFor(server.page('b')))!.entry.path, 'Inicio');
      expect(await server.entryFor(Uri.parse('https://example.org/b/Inicio')), isNull);
    });
  });

  test('descarga, comprueba e instala el libro', () async {
    await lib.fetch(book(mirror.url('/salto'))); // con una redirección por medio
    expect(lib.download('prueba'), isNull);
    final b = lib.installed('prueba')!;
    expect(b.title, 'Biblioteca de prueba');
    expect(b.bytes, zimBytes.length);
    expect(File('${dir.path}/prueba.zim.part').existsSync(), isFalse);
  });

  test('reanuda donde se quedó (Range)', () async {
    File('${dir.path}/prueba.zim.part').writeAsBytesSync(zimBytes.sublist(0, 10000));
    await lib.fetch(book(mirror.url('/salto')));
    expect(mirror.seen, ['bytes=10000-']);
    expect(File('${dir.path}/prueba.zim').readAsBytesSync(), zimBytes);
  });

  test('si el servidor no sabe reanudar, empieza de cero', () async {
    mirror.ranges = false;
    File('${dir.path}/prueba.zim.part').writeAsBytesSync(List.filled(500, 1));
    await lib.fetch(book(mirror.url('/libro.zim')));
    expect(File('${dir.path}/prueba.zim').readAsBytesSync(), zimBytes);
  });

  test('los errores quedan para la interfaz, sin romper nada', () async {
    await lib.fetch(book(mirror.url('/no')));
    expect(lib.download('prueba')!.error, 'El servidor respondió 404.');
    expect(lib.download('prueba')!.running, isFalse);

    mirror.body = Uint8List.fromList(List.filled(3000, 9)); // no es un ZIM
    await lib.fetch(book(mirror.url('/libro.zim')));
    expect(lib.download('prueba')!.error, contains('no es un libro válido'));
    expect(lib.books, isEmpty);
    expect(dir.listSync(), isEmpty);
  });

  test('al abrir, encuentra los libros y las descargas a medias', () async {
    File(fixture).copySync('${dir.path}/medicina.zim');
    File('${dir.path}/agua.zim.part').writeAsBytesSync([1, 2, 3]);
    File('${dir.path}/roto.zim').writeAsBytesSync([1, 2, 3]);
    await lib.load();
    expect(lib.books.map((b) => b.id), ['medicina']);
    expect(lib.download('agua')!.received, 3);
    expect(lib.download('agua')!.running, isFalse);
    await lib.discard('agua');
    expect(File('${dir.path}/agua.zim.part').existsSync(), isFalse);
  });

  test('importar y borrar', () async {
    final b = await lib.import(fixture);
    expect(b.id, 'saber_test');
    expect(File('${dir.path}/saber_test.zim').existsSync(), isTrue);
    expect(() => lib.import('pubspec.yaml'), throwsFormatException);
    final s = await lib.server();
    expect((await s.entryFor(s.page('saber_test')))!.entry.path, 'Inicio');
    await lib.remove(b);
    expect(lib.books, isEmpty);
    expect(File('${dir.path}/saber_test.zim').existsSync(), isFalse);
  });

  test('busca en un libro instalado', () async {
    final b = await lib.import(fixture);
    final index = await lib.index(b);
    expect(index.search('agua').first.path, 'Agua_potable');
  });

  test('elige la variante pedida en el catálogo de Kiwix', () {
    const xml = '''<feed>
<entry><name>wikipedia_es_medicine</name><flavour>maxi</flavour>
<link rel="http://opds-spec.org/acquisition/open-access" type="application/x-zim" length="468835328"
 href="https://lb.download.kiwix.org/zim/wikipedia/wikipedia_es_medicine_maxi_2026-10.zim.meta4" /></entry>
<entry><name>wikipedia_es_medicine</name><flavour>nopic</flavour>
<link rel="http://opds-spec.org/acquisition/open-access" type="application/x-zim" length="171179008"
 href="https://lb.download.kiwix.org/zim/wikipedia/wikipedia_es_medicine_nopic_2026-10.zim.meta4" /></entry>
</feed>''';
    expect(
      BookLibrary.kiwixDownloadUrl(xml, 'nopic').toString(),
      'https://lb.download.kiwix.org/zim/wikipedia/wikipedia_es_medicine_nopic_2026-10.zim',
    );
    expect(BookLibrary.kiwixDownloadUrl(xml, null)!.path, endsWith('maxi_2026-10.zim'));
    expect(BookLibrary.kiwixDownloadUrl(xml, 'mini'), isNull);
  });

  test('el catálogo de la app se lee entero y solo con https', () {
    final books = CatalogBook.parse(File('assets/saber/biblioteca.json').readAsStringSync());
    expect(books.length, greaterThanOrEqualTo(10));
    expect(books.map((b) => b.id).toSet().length, books.length);
    expect(books.where((b) => b.url != null).every((b) => b.url!.scheme == 'https'), isTrue);
    expect(books.map((b) => b.topic).toSet(), containsAll(['Medicina', 'Agua y comida', 'Cultivo', 'Supervivencia']));
  });
}
