import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/channels.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/gazetteer.dart';
import 'package:centinela/core/key_value_store.dart';
import 'package:centinela/core/module.dart';
import 'package:centinela/core/translate.dart';
import 'package:centinela/modules/channels/catalog.dart';
import 'package:centinela/modules/channels/channels_module.dart';
import 'package:centinela/modules/channels/telegram_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Página real de t.me/s/kpszsu (Fuerza Aérea de Ucrania), 22-12-2026.
  final kpszsu = utf8.decode(gzip.decode(File('test/fixtures/telegram_kpszsu.html.gz').readAsBytesSync()));
  final gaz = Gazetteer.parse(utf8.decode(gzip.decode(File('assets/intel/places.txt.gz').readAsBytesSync())));

  group('TelegramPage', () {
    test('lee título, suscriptores y los 20 mensajes con su hora y foto', () {
      final p = TelegramPage.parse(kpszsu);
      expect(p.title, startsWith('Повітряні Сили'));
      expect(p.subscribers, '932K');
      expect(p.posts, hasLength(20));
      expect(p.posts.first.id, 'kpszsu/106963');
      expect(p.posts.last.number, 106982);
      expect(p.posts.every((x) => x.text.isNotEmpty && x.at.year == 2026), isTrue);
      expect(p.posts.where((x) => x.photo != null).every((x) => x.photo!.startsWith('https://')), isTrue);
    });

    test('una página sin canal no da mensajes', () {
      final p = TelegramPage.parse('<html><head><title>Telegram</title></head><body></body></html>');
      expect(p.posts, isEmpty);
    });
  });

  group('ChannelCatalog', () {
    test('entiende @canal, enlaces t.me y enlaces a un mensaje', () {
      expect(ChannelCatalog.parseName('@DeepStateUA'), 'DeepStateUA');
      expect(ChannelCatalog.parseName('https://t.me/rybar'), 'rybar');
      expect(ChannelCatalog.parseName('t.me/s/QudsNen/12345'), 'QudsNen');
      expect(ChannelCatalog.parseName('hola mundo'), isNull);
      expect(ChannelCatalog.parseName('@ab'), isNull);
    });

    test('los canales de serie tienen nombre válido, sin repetir', () {
      final ids = ChannelCatalog.all.map((c) => c.id.toLowerCase()).toList();
      expect(ids.toSet().length, ids.length);
      for (final c in ChannelCatalog.all) {
        expect(ChannelCatalog.parseName(c.id), c.id);
      }
    });
  });

  group('Focos', () {
    final now = DateTime.utc(2026, 12, 22, 12);
    ChannelPost post(String ch, int hoursAgo, {String place = 'Pokrovsk', double lat = 48.28}) => ChannelPost(
      id: '$ch/${hoursAgo * 7 + lat.round()}',
      channel: ch,
      text: 'x',
      at: now.subtract(Duration(hours: hoursAgo, minutes: 5)),
      point: GeoPoint(lat, 37.18),
      place: place,
      how: PlaceHow.name,
    );

    test('un sitio que de pronto nombran varios canales sale como foco', () {
      final posts = [
        post('a', 0), post('b', 1), post('c', 2), post('d', 3), //
        post('a', 20), // lo normal: casi nada antes
        post('a', 1, place: 'Kyiv', lat: 50.45), // un solo canal: no es foco
      ];
      final hot = ChannelFeed.hotspotsOf(posts, now);
      expect(hot.single.place, 'Pokrovsk');
      expect(hot.single.recent, 4);
      expect(hot.single.channels, 4);
      expect(hot.single.ratio, greaterThan(3));
    });

    test('un canal que repite el mismo sitio en la misma hora cuenta una vez', () {
      final posts = [for (var i = 0; i < 6; i++) post('a', 0)];
      expect(ChannelFeed.hotspotsOf(posts, now), isEmpty);
    });
  });

  group('ChannelsModule', () {
    late EventBus bus;
    late Blackboard board;
    final now = DateTime.utc(2026, 12, 22, 12);
    final asked = <Uri>[];

    Future<ChannelsModule> start({
      MemoryStore? prefs,
      MemoryChannelDisk? disk,
      Future<String> Function(Uri)? fetch,
      Translator? translator,
    }) async {
      bus = EventBus();
      board = Blackboard(bus);
      asked.clear();
      final m = ChannelsModule(
        fetch:
            fetch ??
            (u) async {
              asked.add(u);
              if (u.path == '/s/kpszsu') return kpszsu;
              throw const SocketException('sin red');
            },
        disk: disk ?? MemoryChannelDisk(),
        prefs: prefs ?? MemoryStore(),
        gazetteer: () async => gaz,
        autoStart: false,
        translator: translator,
      );
      await m.start(
        ModuleContext(bus: bus, blackboard: board, energyMode: ValueNotifier(EnergyMode.patrol), clock: () => now),
      );
      return m;
    }

    test('lee los canales, sitúa los mensajes y marca los canales caídos', () async {
      final m = await start();
      await m.cycle(all: true);
      await pumpEventQueue();
      final f = board.latest<ChannelFeed>()!;
      expect(f.loading, isFalse);
      expect(f.channels, hasLength(ChannelCatalog.all.length));
      expect(f.channel('kpszsu')!.ok, isTrue);
      expect(f.channel('kpszsu')!.subscribers, '932K');
      expect(f.channel('rybar')!.ok, isFalse);
      expect(f.channel('rybar')!.error, isNotEmpty);
      expect(f.posts.every((p) => p.channel == 'kpszsu'), isTrue);
      expect(f.posts, isNotEmpty);
      // La Fuerza Aérea nombra ciudades: buena parte cae en el mapa.
      final placed = f.posts.where((p) => p.point != null).toList();
      expect(placed, isNotEmpty);
      expect(placed.every((p) => p.place != null && p.how != null), isTrue);
    });

    test('los idiomas que terminan de bajar con el módulo ocupado se usan en cuanto acaba', () async {
      final e = _LateEngine();
      final disk = _SlowDisk();
      final t = Translator(engine: e);
      final m = await start(disk: disk, translator: t);
      final cycle = m.cycle(all: true);
      await disk.writing.future; // la vuelta sigue en marcha, guardando
      expect(board.latest<ChannelFeed>()!.posts.any((p) => p.textEs != null), isFalse);

      e.gate.complete(); // llegan los idiomas justo ahora
      await pumpEventQueue();
      bus.publish(TranslationState(source: 't', at: now, available: true, prefs: t.prefs, downloaded: const {'es', 'en', 'uk'}));
      await pumpEventQueue();
      disk.gate.complete();
      await cycle;
      await pumpEventQueue(times: 200);
      expect(board.latest<ChannelFeed>()!.posts.where((p) => p.textEs != null), isNotEmpty);
    });

    test('la segunda vuelta pide solo lo nuevo (?after=)', () async {
      final m = await start();
      await m.cycle(all: true);
      await m.cycle(all: true);
      final again = asked.where((u) => u.path == '/s/kpszsu').toList();
      expect(again.first.query, isEmpty);
      expect(again.last.queryParameters['after'], '106982');
    });

    test('añadir y quitar canales se guarda y se respeta al volver a abrir', () async {
      final prefs = MemoryStore();
      await start(prefs: prefs);
      bus.publish(ChannelsEdit(source: 't', at: now, add: 'https://t.me/kpszsu_copia'));
      bus.publish(ChannelsEdit(source: 't', at: now, remove: 'rybar'));
      await pumpEventQueue();
      await start(prefs: prefs);
      await pumpEventQueue();
      final ids = board.latest<ChannelFeed>()!.channels.map((c) => c.id).toList();
      expect(ids, contains('kpszsu_copia'));
      expect(ids, isNot(contains('rybar')));
      final mine = board.latest<ChannelFeed>()!.channel('kpszsu_copia')!;
      expect(mine.side, ChannelSide.mine);
    });

    test('los mensajes se guardan y se ven al abrir sin conexión', () async {
      final disk = MemoryChannelDisk();
      final m = await start(disk: disk);
      await m.cycle(all: true);
      final count = board.latest<ChannelFeed>()!.posts.length;
      await start(disk: disk, fetch: (_) async => throw const SocketException('sin red'));
      await pumpEventQueue();
      final f = board.latest<ChannelFeed>()!;
      expect(f.posts.length, count);
      expect(f.channel('kpszsu')!.subscribers, '932K');
    });
  });
}

/// Sin idiomas hasta que se abre [gate].
class _LateEngine implements TranslationEngine {
  final gate = Completer<void>();
  final _have = <String>{};
  @override
  Set<String> get supported => {'es', 'en', 'uk', 'ru'};
  @override
  Future<String?> identify(String text) async => 'uk';
  @override
  Future<bool> hasModel(String lang) async => _have.contains(lang);
  @override
  Future<bool> download(String lang, {bool wifiOnly = true}) async {
    await gate.future;
    _have.add(lang);
    return true;
  }

  @override
  Future<bool> remove(String lang) async => _have.remove(lang);
  @override
  Future<String> translate(String text, {required String from, required String to}) async => 'traducido $text';
  @override
  Future<void> close() async {}
}

class _SlowDisk extends MemoryChannelDisk {
  final writing = Completer<void>();
  final gate = Completer<void>();
  @override
  Future<void> write(List<int> bytes) async {
    if (!writing.isCompleted) writing.complete();
    await gate.future;
    await super.write(bytes);
  }
}
