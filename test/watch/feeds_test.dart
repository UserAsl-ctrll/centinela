import 'dart:io';

import 'package:centinela/core/key_value_store.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/news.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/core/watch.dart';
import 'package:centinela/modules/watch/feeds/catalog.dart';
import 'package:centinela/modules/watch/feeds/poller.dart';
import 'package:centinela/modules/watch/feeds/scan.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:centinela/modules/watch/news/news_part.dart';
import 'package:centinela/modules/watch/store.dart';
import 'package:centinela/modules/watch/watch_module.dart';
import 'package:flutter_test/flutter_test.dart';

var now = DateTime.utc(2026, 12, 23, 12);

FeedSource src(
  String id, {
  FeedLevel level = FeedLevel.critical,
  Bloc bloc = Bloc.euNato,
  WatchSourceKind kind = WatchSourceKind.media,
  Set<SituationDomain> layers = const {SituationDomain.political},
  bool newestFirst = false,
}) => FeedSource(
  id: id,
  name: id.toUpperCase(),
  url: 'https://$id.example/rss',
  web: 'https://$id.example',
  lang: 'en',
  bloc: bloc,
  kind: kind,
  level: level,
  layers: layers,
  newestFirst: newestFirst,
);

String rss(String id, List<String> titles, {int minutes = 10}) {
  final at = now.subtract(Duration(minutes: minutes)).toIso8601String();
  return '<rss><channel>${[
    for (final t in titles) '<item><title>$t</title><link>https://$id.example/${t.hashCode}</link><pubDate>$at</pubDate></item>',
  ].join()}</channel></rss>';
}

/// Una red con validadores: contesta 304 si le devuelven el suyo.
class TagNet extends WatchNet {
  TagNet(this.bodies);
  final Map<String, String> bodies;
  final asked = <({String url, String? etag})>[];
  int running = 0, most = 0;
  bool down = false;

  @override
  Future<FeedReply> conditional(
    Uri uri, {
    String? etag,
    String? modified,
    Duration timeout = const Duration(seconds: 8),
    bool Function(List<int> soFar)? enough,
  }) async {
    asked.add((url: '$uri', etag: etag));
    running++;
    if (running > most) most = running;
    await Future<void>.delayed(const Duration(milliseconds: 1));
    running--;
    final b = bodies['$uri'];
    if (down || b == null) throw const WatchNetError('Error 503', status: 503);
    final tag = '"${b.hashCode}"';
    if (etag == tag) return const FeedReply(fresh: false);
    return FeedReply(body: b.codeUnits, etag: tag, wire: b.length);
  }

  @override
  Future<Never> bytes(Uri uri, {String accept = '*/*', Map<String, String> headers = const {}}) =>
      throw const WatchNetError('sin red');
}

void main() {
  setUp(() => now = DateTime.utc(2026, 12, 23, 12));

  group('catálogo', () {
    final all = FeedCatalog.parse(File(FeedCatalog.asset).readAsStringSync());

    test('entre 250 y 420 fuentes, sin repetir, todas legibles y ninguna sancionada', () {
      final raw = RegExp(r'^\{"id"', multiLine: true).allMatches(File(FeedCatalog.asset).readAsStringSync()).length;
      expect(all.sources, hasLength(raw), reason: 'no se salta ninguna por mal escrita');
      expect(all.sources.length, inInclusiveRange(250, 420));
      expect({for (final f in all.sources) f.id}, hasLength(all.sources.length));
      expect({for (final f in all.sources) f.url}, hasLength(all.sources.length));
      for (final f in all.sources) {
        expect(() => WatchNet.guard(Uri.parse(f.url)), returnsNormally);
        expect(f.layers, isNotEmpty, reason: f.id);
        expect(f.license, isNotEmpty, reason: f.id);
      }
    });

    test('cifradas, salvo las pocas webs oficiales que no lo ofrecen', () {
      final plain = {for (final f in all.sources) if (!f.url.startsWith('https://')) f.id};
      expect(plain.difference({'kremlin', 'gov-ru', 'ecns', 'wto'}), isEmpty);
    });

    test('todos los bloques están y ninguno pasa de la mitad', () {
      for (final b in Bloc.values) {
        final n = all.sources.where((f) => f.bloc == b).length;
        expect(n, inInclusiveRange(8, all.sources.length ~/ 2), reason: b.label);
      }
    });

    test('cada capa la miran varias, y en cada una hay fuentes de peso', () {
      for (final d in SituationDomain.values) {
        expect(all.sources.where((f) => f.layers.contains(d)).length, greaterThanOrEqualTo(3), reason: d.label);
      }
    });

    test('quien habla por un gobierno o una empresa lo lleva marcado, sea del bando que sea', () {
      for (final id in ['tass', 'kremlin', 'whitehouse', 'nato', 'eu-commission', 'armyinform', 'irna', 'cgtn', 'fcdo', 'talos']) {
        final f = all.byId['news:$id'];
        if (f != null) expect(f.stake, isNotNull, reason: id);
      }
      expect(all.sources.where((f) => f.kind == WatchSourceKind.company && f.stake == null), isEmpty);
    });

    test('una fuente mal escrita o sancionada no tumba a las demás', () {
      final c = FeedCatalog.parse(
        '{"items":[{"id":1},{"id":"rt","name":"x","url":"https://rt.com/rss","web":"https://rt.com","bloc":"russia","type":"media"},'
        '{"id":"a","name":"A","url":"https://a.example/rss","web":"https://a.example","bloc":"asia","type":"media","layers":["health"],"rel":"b","level":"slow"}]}',
      );
      expect(c.sources.single.id, 'a');
      expect(c.sources.single.specialist, isTrue);
    });
  });

  group('lector', () {
    test('RSS, Atom y RDF; con CDATA, entidades dobles y sin cerrar', () {
      final i = FeedScan.parse(
        '<rss><channel><title>Canal</title><item><title><![CDATA[Uno &amp; <b>dos</b>]]></title><link>https://x.org/1?a=1&amp;b=2</link>'
        '<description>&lt;p&gt;Hola&amp;nbsp;mundo&lt;/p&gt;</description><pubDate>Wed, 23 Dec 2026 12:00:00 +0100</pubDate></item>'
        '<item><title>Cortado',
      );
      expect(i.first.title, 'Uno & dos');
      expect(i.first.link, 'https://x.org/1?a=1&b=2');
      expect(i.first.summary, 'Hola mundo');
      expect(i.first.at, DateTime.utc(2026, 12, 23, 11));
      final a = FeedScan.parse(
        '<feed><title>F</title><entry><title type="html">Hola</title><link rel="self" href="https://x.org/s"/>'
        '<link rel="alternate" href="https://x.org/2"/><updated>2026-12-23T10:00:00Z</updated></entry></feed>',
      );
      expect(a.single.link, 'https://x.org/2');
      expect(a.single.at, DateTime.utc(2026, 12, 23, 10));
      final r = FeedScan.parse('<rdf:RDF><item rdf:about="x"><title>T</title><link>https://x.org/3</link><dc:date>2026-12-23T10:00:00+01:00</dc:date></item></rdf:RDF>');
      expect(r.single.at, DateTime.utc(2026, 12, 23, 9));
    });

    test('no confunde <items> con <item> ni el título de una foto con el de la noticia', () {
      final i = FeedScan.parse(
        '<items><rdf:li/></items><item><media:title>Foto</media:title><title>Noticia</title><link>https://x.org/1</link></item>',
      );
      expect(i.single.title, 'Noticia');
    });

    test('fechas raras: año con dos cifras', () {
      expect(FeedScan.date('Wed, 23 Dec 26 12:00:00 +0100'), DateTime.utc(2026, 12, 23, 11));
      expect(FeedScan.date('Dec 18, 2026 00:00:00-0600'), DateTime.utc(2026, 12, 18));
    });

    test('si lo nuevo va al final, no se queda fuera', () {
      final f = src('a');
      final items = [
        for (var i = 0; i < 100; i++)
          '<item><title>Titular de prueba $i</title><link>https://a.example/$i</link>'
              '<pubDate>${now.subtract(Duration(minutes: 1000 - i)).toIso8601String()}</pubDate></item>',
      ];
      final o = FeedPoller.parse(f, '<rss>${items.join()}</rss>', now);
      expect(o, hasLength(40));
      expect(o.first.title, 'Titular de prueba 99');
    });

    test('codificaciones antiguas', () {
      final head = '<?xml version="1.0" encoding="windows-1251"?><a>'.codeUnits;
      expect(FeedScan.decode([...head, 0xcc, 0xee, 0xf1, 0xea, 0xe2, 0xe0]), endsWith('Москва'));
      expect(FeedScan.decode([...'<?xml version="1.0" encoding="ISO-8859-1"?>'.codeUnits, 0xf1]), endsWith('ñ'));
    });

    test('un feed de medio mega se lee en nada: no se mira el artículo', () {
      final long = 'palabra ' * 2000;
      final xml = '<rss>${[for (var i = 0; i < 40; i++) '<item><title>Titular número $i</title><link>https://x.org/$i</link><content:encoded><![CDATA[$long]]></content:encoded></item>'].join()}</rss>';
      FeedScan.parse(xml);
      final sw = Stopwatch()..start();
      expect(FeedScan.parse(xml), hasLength(40));
      expect(sw.elapsedMilliseconds, lessThan(120));
    });
  });

  group('sondeo', () {
    Future<List<Observation>> round(FeedPoller p, FeedCatalog c, WatchNet net, WatchStore s, {FeedMode mode = FeedMode.normal}) async {
      final got = await p.read(c, p.due(c, s, now, pick: (_) => true, mode: mode), net, s, now, mode: mode);
      return s.add(got);
    }

    test('la segunda vez pregunta si ha cambiado, y si no trae nada se estira', () async {
      final c = FeedCatalog([src('a')]);
      final net = TagNet({'https://a.example/rss': rss('a', ['Missile strike hits port of Odesa'])});
      final p = FeedPoller();
      final s = WatchStore();
      expect(await round(p, c, net, s), hasLength(1));
      expect(p.due(c, s, now, pick: (_) => true), isEmpty, reason: 'no toca todavía');
      now = now.add(const Duration(minutes: 20));
      final spent = p.spentToday;
      expect(await round(p, c, net, s), isEmpty);
      expect(net.asked.last.etag, isNotNull);
      expect(p.spentToday - spent, FeedPoller.overhead, reason: 'un 304 solo cuesta abrir la conexión');
      expect(p.memo('a')!.stretch, greaterThan(1));
      expect(s.health['news:a']!.failures, 0);
    });

    test('doce a la vez como mucho, y alternando bloques', () async {
      final c = FeedCatalog([
        for (var i = 0; i < 30; i++) src('e$i'),
        for (var i = 0; i < 5; i++) src('c$i', bloc: Bloc.china),
      ]);
      final net = TagNet({for (final f in c.sources) f.url: rss(f.id, ['Titular de prueba de ${f.id}'])});
      final p = FeedPoller();
      final s = WatchStore();
      final order = p.due(c, s, now, pick: (_) => true);
      expect(order.take(10).where((f) => f.bloc == Bloc.china), hasLength(5));
      expect(await round(p, c, net, s), hasLength(35));
      expect(net.most, 12);
    });

    test('una que falla espera cada vez más; las demás siguen y su salud lo dice', () async {
      final c = FeedCatalog([src('a'), src('b')]);
      final net = TagNet({'https://a.example/rss': rss('a', ['Titular de prueba uno'])});
      final p = FeedPoller();
      final s = WatchStore();
      await round(p, c, net, s);
      final first = p.memo('b')!.next!.difference(now);
      now = p.memo('b')!.next!;
      await round(p, c, net, s);
      expect(p.memo('b')!.next!.difference(now), first * 2);
      expect(s.health['news:b']!.failures, 2);
      expect(s.health['news:b']!.lastError, contains('503'));
      expect(s.health['news:a']!.failures, 0);
    });

    test('sin internet no se culpa a las webs', () async {
      final c = FeedCatalog([for (var i = 0; i < 5; i++) src('a$i')]);
      final net = TagNet({})..down = true;
      final p = FeedPoller();
      final s = WatchStore();
      await expectLater(round(p, c, net, s), throwsA(isA<WatchNetError>()));
      expect(s.health['news:a0']!.failures, 0);
      expect(s.health['news:a0']!.lastTry, now, reason: 'consta que se intentó');
      expect(p.due(c, s, now, pick: (_) => true), isEmpty, reason: 'un respiro antes de insistir');
      now = now.add(const Duration(minutes: 4));
      expect(p.due(c, s, now, pick: (_) => true), hasLength(5));
    });

    test('con el tope de datos gastado solo sigue la primera fila, una vez por hora', () async {
      final c = FeedCatalog([src('a'), src('b', level: FeedLevel.normal)]);
      final s = WatchStore()
        ..setPart('feeds', {
          'day': WatchStore.dayOf(now),
          'spent': 40 * 1024 * 1024,
          'f': {
            for (final i in ['a', 'b'])
              i: {
                'n': now.subtract(const Duration(minutes: 1)).millisecondsSinceEpoch,
                'l': now.subtract(const Duration(minutes: 90)).millisecondsSinceEpoch,
              },
          },
        });
      final p = FeedPoller();
      expect(p.due(c, s, now, pick: (_) => true).map((f) => f.id), ['a']);
      // Al día siguiente se empieza de cero.
      now = now.add(const Duration(days: 1));
      expect(p.due(c, s, now, pick: (_) => true), hasLength(2));
    });

    test('con batería baja o datos móviles se afloja', () {
      Duration t(FeedLevel l, FeedMode m) => FeedPoller.interval(l, FeedMemo(), mode: m);
      for (final l in FeedLevel.values) {
        expect(t(l, FeedMode.metered), greaterThan(t(l, FeedMode.normal)));
        expect(t(l, FeedMode.saver), greaterThan(t(l, FeedMode.metered)));
      }
      expect(FeedPoller.interval(FeedLevel.critical, FeedMemo(), vigilant: true), const Duration(minutes: 5));
    });

    test('lo aprendido sobrevive a cerrar la app', () async {
      final c = FeedCatalog([src('a')]);
      final net = TagNet({'https://a.example/rss': rss('a', ['Titular de prueba uno'])});
      final s = WatchStore();
      await round(FeedPoller(), c, net, s);
      final again = WatchStore.decode(s.encode());
      final p = FeedPoller();
      expect(p.due(c, again, now, pick: (_) => true), isEmpty);
      expect(p.memo('a')!.etag, isNotNull);
      expect(p.spentToday, greaterThan(0));
    });

    test('un titular corriente dura dos días; uno estratégico, una semana', () {
      final s = WatchStore();
      final old = now.subtract(const Duration(days: 3));
      Observation o(String id, Set<String> tags) =>
          Observation(id: id, sourceId: 'news:a', at: old, title: id, dimension: Dimension.world, tags: tags);
      s
        ..add([o('x', const {'news'}), o('y', const {'news', FeedTags.strategic}), o('z', const {'east'})])
        ..prune(now);
      expect(s.observation('x'), isNull);
      expect(s.observation('y'), isNotNull);
      expect(s.observation('z'), isNotNull);
    });
  });

  group('red', () {
    late HttpServer server;
    late List<int> body;
    var hits = 0;
    setUp(() async {
      hits = 0;
      body = [];
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) async {
        hits++;
        r.response.headers.set('etag', '"v1"');
        if (r.headers.value('if-none-match') == '"v1"') {
          r.response.statusCode = 304;
        } else {
          r.response.headers.set('content-encoding', 'gzip');
          final z = gzip.encode(body);
          // El primer byte, suelto: así lo mandan algunas webs.
          r.response.add(z.sublist(0, 1));
          await r.response.flush();
          for (var i = 1; i < z.length; i += 8192) {
            r.response.add(z.sublist(i, i + 8192 > z.length ? z.length : i + 8192));
            await r.response.flush();
          }
        }
        await r.response.close();
      }, onError: (_) {});
    });
    tearDown(() => server.close(force: true));
    Uri at(String path) => Uri.parse('http://127.0.0.1:${server.port}/$path');

    test('descomprime, cuenta lo que viajó y entiende el 304', () async {
      body = ('<rss>${'<item><title>Titular</title></item>' * 200}</rss>').codeUnits;
      final net = HttpWatchNet();
      final r = await net.conditional(at('a'));
      expect(r.body, body);
      expect(r.wire, lessThan(body.length ~/ 5));
      final again = await net.conditional(at('a'), etag: r.etag);
      expect((again.fresh, again.wire), (false, 0));
      expect(hits, 2);
    });

    test('una bomba comprimida se corta', () async {
      body = List.filled(HttpWatchNet.maxFeedText + 10, 0x20);
      await expectLater(HttpWatchNet().conditional(at('a')), throwsA(isA<WatchNetError>()));
    });

    test('deja de leer en cuanto basta', () async {
      // Contenido que no se comprime, para que pese.
      var x = 7;
      body = [for (var i = 0; i < 600000; i++) 0x21 + (x = (x * 1103515245 + 12345) & 0x7fffffff) % 90];
      final r = await HttpWatchNet().conditional(at('a'), enough: (b) => b.length > 20000);
      expect(r.wire, lessThan(300000));
      expect(r.body.length, greaterThan(20000));
    });
  });

  test('lo que baja el sondeo no se vuelve a bajar para las voces', () async {
    final inner = FakeWatchNet({'https://a.example/rss': rss('a', ['Titular de prueba uno'])});
    final net = SharedNet(inner, () => now);
    final u = Uri.parse('https://a.example/rss');
    await net.text(u); // las voces la leen por primera vez
    await net.conditional(u); // luego el sondeo
    await net.text(u);
    expect((inner.requested.length, net.saved), (2, 1));
    now = now.add(const Duration(hours: 1));
    await net.text(u);
    expect(inner.requested, hasLength(3), reason: 'lo viejo no vale');
  });

  test('de punta a punta: la primera fila se enseña antes de leer el resto', () async {
    final c = FeedCatalog([
      src('a'),
      src('b', bloc: Bloc.russia),
      src('lenta', level: FeedLevel.normal, kind: WatchSourceKind.company, layers: const {SituationDomain.energy}),
    ]);
    final net = TagNet({
      'https://a.example/rss': rss('a', ['Drone strike damages Baltic Sea cable near Estonia']),
      'https://b.example/rss': rss('b', ['Estonia reports damage to undersea cable in Baltic Sea']),
      'https://lenta.example/rss': rss('lenta', ['Grid operator reports normal winter demand']),
    });
    final m = WatchModule(parts: [NewsPart(catalog: c)], net: net, marks: MemoryStore(), autoStart: false);
    final host = ModuleHost(modules: [m], clock: () => now);
    final boards = <NewsBoard>[];
    host.bus.on<NewsBoard>().listen(boards.add);
    await host.startAll();
    await m.cycle();
    await pumpEventQueue();
    final full = boards.where((b) => b.headlines > 0).toList();
    expect(full.first.headlines, 2, reason: 'primero la primera fila');
    expect(full.last.headlines, 3);
    expect((full.last.outletsOk, full.last.outletsTotal), (3, 3));
    final firm = full.last.stories.expand((s) => s.refs).firstWhere((r) => r.outlet == 'LENTA');
    expect(firm.statement, isTrue, reason: 'lo que dice una empresa es lo que dice, no un hecho');
    // Sin nada que toque, no se vuelve a preguntar.
    final n = net.asked.length;
    now = now.add(const Duration(minutes: 1));
    await m.cycle();
    expect(net.asked, hasLength(n));
    await host.dispose();
  });
}
