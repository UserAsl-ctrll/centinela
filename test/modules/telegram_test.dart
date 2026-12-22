import 'dart:async';

import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/channels.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/key_value_store.dart';
import 'package:centinela/core/module.dart';
import 'package:centinela/modules/channels/channels_module.dart';
import 'package:centinela/modules/telegram/telegram_module.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// TDLib de mentira: responde como el de verdad a lo que usa el módulo.
class FakeTd implements TgLink {
  final _updates = StreamController<Map<String, dynamic>>.broadcast();
  final asked = <Map<String, dynamic>>[];
  String state = 'authorizationStateWaitTdlibParameters';
  bool password = true;
  final history = <int, List<Map<String, dynamic>>>{};

  void push(Map<String, dynamic> u) => _updates.add(u);
  void auth(String s, [Map<String, dynamic> extra = const {}]) {
    state = s;
    push({
      '@type': 'updateAuthorizationState',
      'authorization_state': {'@type': s, ...extra},
    });
  }

  @override
  Stream<Map<String, dynamic>> get updates => _updates.stream;

  @override
  Future<Map<String, dynamic>> invoke(Map<String, dynamic> r) async {
    asked.add(r);
    Map<String, dynamic> ok() => {'@type': 'ok'};
    Map<String, dynamic> err(String m) => {'@type': 'error', 'code': 400, 'message': m};
    switch (r['@type']) {
      case 'getOption':
        scheduleMicrotask(() => auth(state));
        return {'@type': 'optionValueString', 'value': '1.8.71'};
      case 'setTdlibParameters':
        scheduleMicrotask(() => auth('authorizationStateWaitPhoneNumber'));
        return ok();
      case 'setAuthenticationPhoneNumber':
        scheduleMicrotask(
          () => auth('authorizationStateWaitCode', {
            'code_info': {
              'type': {'@type': 'authenticationCodeTypeTelegramMessage', 'length': 5},
            },
          }),
        );
        return ok();
      case 'checkAuthenticationCode':
        if (r['code'] != '12345') return err('PHONE_CODE_INVALID');
        scheduleMicrotask(
          () => password
              ? auth('authorizationStateWaitPassword', {'password_hint': 'perro'})
              : auth('authorizationStateReady'),
        );
        return ok();
      case 'checkAuthenticationPassword':
        if (r['password'] != 'secreta') return err('PASSWORD_HASH_INVALID');
        scheduleMicrotask(() => auth('authorizationStateReady'));
        return ok();
      case 'getMe':
        return {'@type': 'user', 'first_name': 'Ana', 'last_name': ''};
      case 'loadChats':
        scheduleMicrotask(() {
          push({'@type': 'updateNewChat', 'chat': _chat(-1001234567890, 'Vecinos Kramatorsk', supergroup: true)});
          push({'@type': 'updateNewChat', 'chat': _chat(-555, 'Familia', supergroup: false)});
          push({'@type': 'updateNewChat', 'chat': _chat(42, 'Pepe', private: true)});
        });
        return ok();
      case 'getChatHistory':
        final from = r['from_message_id'] as int;
        final all = history[r['chat_id']] ?? const [];
        return {'@type': 'messages', 'messages': from == 0 ? all : const []};
      case 'logOut':
        scheduleMicrotask(() {
          auth('authorizationStateLoggingOut');
          auth('authorizationStateClosed');
          state = 'authorizationStateWaitTdlibParameters'; // un cliente nuevo empieza de cero
        });
        return ok();
    }
    return ok();
  }

  static Map<String, dynamic> _chat(int id, String title, {bool supergroup = false, bool private = false}) => {
    'id': id,
    'title': title,
    'type': private
        ? {'@type': 'chatTypePrivate', 'user_id': id}
        : supergroup
        ? {'@type': 'chatTypeSupergroup', 'supergroup_id': 1234567890, 'is_channel': false}
        : {'@type': 'chatTypeBasicGroup', 'basic_group_id': 555},
  };

  @override
  Future<void> close() async {}
}

Map<String, dynamic> msg(int chat, int id, DateTime at, String text, {bool photo = false}) => {
  '@type': 'message',
  'id': id,
  'chat_id': chat,
  'date': at.millisecondsSinceEpoch ~/ 1000,
  'content': photo
      ? {
          '@type': 'messagePhoto',
          'caption': {'@type': 'formattedText', 'text': text},
          'photo': {
            'minithumbnail': {'width': 40, 'height': 30, 'data': '/9j/4AAQ'},
          },
        }
      : {
          '@type': 'messageText',
          'text': {'@type': 'formattedText', 'text': text},
        },
};

void main() {
  final now = DateTime.utc(2026, 12, 22, 12);
  late EventBus bus;
  late Blackboard board;
  late FakeTd td;
  late MemoryStore prefs;

  Future<TelegramModule> start({TgConnect? connect, bool fresh = true}) async {
    bus = EventBus();
    board = Blackboard(bus);
    if (fresh) {
      td = FakeTd();
      prefs = MemoryStore();
    }
    final m = TelegramModule(
      connect: connect ?? () async => td,
      prefs: prefs,
      dir: () async => '/tmp/tg',
      flushEvery: Duration.zero,
    );
    await m.start(
      ModuleContext(bus: bus, blackboard: board, energyMode: ValueNotifier(EnergyMode.patrol), clock: () => now),
    );
    await pumpEventQueue();
    return m;
  }

  TgState state() => board.latest<TgState>()!;
  Future<void> act(TgDo what, [String? v, String? v2]) async {
    bus.publish(TgAction(source: 't', at: now, what: what, value: v, value2: v2));
    await pumpEventQueue();
  }

  test('sin TDLib en la app lo dice y no hace nada más', () async {
    final bus = EventBus();
    final board = Blackboard(bus);
    await TelegramModule(
      prefs: MemoryStore(),
      dir: () async => '/tmp',
    ).start(ModuleContext(bus: bus, blackboard: board, energyMode: ValueNotifier(EnergyMode.patrol)));
    await pumpEventQueue();
    expect(board.latest<TgState>()!.step, TgStep.unavailable);
  });

  test('inicio de sesión completo: clave, número, código, contraseña', () async {
    await start();
    expect(state().step, TgStep.needsApi);

    await act(TgDo.setApi, '12', 'no-es-un-hash');
    expect(state().error, contains('api_hash'));

    await act(TgDo.setApi, '123456', '0123456789abcdef0123456789abcdef');
    expect(state().step, TgStep.needsPhone);
    final params = td.asked.firstWhere((r) => r['@type'] == 'setTdlibParameters');
    expect(params['api_id'], 123456);
    expect(params['database_encryption_key'], isA<String>());
    expect(params['use_secret_chats'], isFalse);

    await act(TgDo.phone, '600 000');
    expect(state().error, contains('prefijo'));
    await act(TgDo.phone, '+34 600 000 000');
    expect(state().step, TgStep.needsCode);
    expect(state().hint, contains('app de Telegram'));
    expect(td.asked.last['phone_number'], '+34600000000');

    await act(TgDo.code, '00000');
    expect(state().step, TgStep.needsCode);
    expect(state().error, 'Código incorrecto.');

    await act(TgDo.code, '12345');
    expect(state().step, TgStep.needsPassword);
    expect(state().hint, 'Pista: perro');

    await act(TgDo.password, 'secreta');
    expect(state().step, TgStep.ready);
    expect(state().me, 'Ana');
    // Solo grupos y canales: los chats con personas no salen.
    expect(state().chats.map((c) => c.title), unorderedEquals(['Vecinos Kramatorsk', 'Familia']));
    // Nunca escribe ni marca como leído.
    expect(td.asked.map((r) => r['@type']), isNot(anyOf(contains('sendMessage'), contains('viewMessages'))));
  });

  test('sigue un grupo: trae su historia y los mensajes nuevos al centro', () async {
    await start();
    td.password = false;
    td.history[-1001234567890] = [
      msg(
        -1001234567890,
        3 << 20,
        now.subtract(const Duration(minutes: 10)),
        'Explosiones cerca de la estación',
        photo: true,
      ),
      msg(-1001234567890, 2 << 20, now.subtract(const Duration(hours: 1)), 'Todo tranquilo'),
    ];
    final got = <ChannelPostsIn>[];
    bus.on<ChannelPostsIn>().listen(got.add);
    await act(TgDo.setApi, '123456', '0123456789abcdef0123456789abcdef');
    await act(TgDo.phone, '+34600000000');
    await act(TgDo.code, '12345');
    expect(state().step, TgStep.ready);

    await act(TgDo.follow, '-1001234567890');
    await pumpEventQueue();
    final posts = [for (final e in got) ...e.posts];
    expect(posts.map((p) => p.text), ['Explosiones cerca de la estación', 'Todo tranquilo']);
    final first = posts.first;
    expect(first.channel, 'tg:-1001234567890');
    expect(first.private, isTrue);
    expect(first.link, 'https://t.me/c/1234567890/3');
    expect(first.photo, startsWith('data:image/jpeg;base64,'));
    expect(got.last.channels.single.title, 'Vecinos Kramatorsk');
    expect(got.last.channels.single.side, ChannelSide.account);
    expect(state().chats.first.following, isTrue);

    // Uno nuevo en el grupo seguido llega; uno de un grupo no seguido, no.
    got.clear();
    td.push({'@type': 'updateNewMessage', 'message': msg(-1001234567890, 4 << 20, now, 'Sirenas')});
    td.push({'@type': 'updateNewMessage', 'message': msg(-555, 9, now, 'Comida el domingo')});
    await pumpEventQueue();
    expect([for (final e in got) ...e.posts].map((p) => p.text), ['Sirenas']);

    // Dejar de seguir borra sus mensajes del centro.
    await act(TgDo.unfollow, '-1001234567890');
    expect(got.last.drop, ['tg:-1001234567890']);
  });

  test('la sesión y los grupos elegidos se recuerdan; cerrar sesión lo borra todo', () async {
    await start();
    td.password = false;
    await act(TgDo.setApi, '123456', '0123456789abcdef0123456789abcdef');
    await act(TgDo.phone, '+34600000000');
    await act(TgDo.code, '12345');
    await act(TgDo.follow, '-555');

    // Al volver a abrir la app, TDLib ya tiene la sesión: entra directo.
    td.state = 'authorizationStateReady';
    await start(fresh: false);
    expect(state().step, TgStep.ready);
    expect(state().chats.firstWhere((c) => c.id == -555).following, isTrue);

    final got = <ChannelPostsIn>[];
    bus.on<ChannelPostsIn>().listen(got.add);
    await act(TgDo.logout);
    expect(got.any((e) => e.drop.contains('tg:-555')), isTrue);
    expect(await prefs.read('tg.follow.v1'), '[]');
  });

  test('el centro sitúa en el mapa los mensajes de tu cuenta y los guarda', () async {
    final bus = EventBus();
    final board = Blackboard(bus);
    final disk = MemoryChannelDisk();
    final channels = ChannelsModule(
      fetch: (_) async => throw Exception('sin red'),
      disk: disk,
      prefs: MemoryStore(),
      gazetteer: () async => null,
      autoStart: false,
    );
    await channels.start(
      ModuleContext(bus: bus, blackboard: board, energyMode: ValueNotifier(EnergyMode.patrol), clock: () => now),
    );
    const info = ChannelInfo(
      id: 'tg:-555',
      title: 'Familia',
      side: ChannelSide.account,
      area: ChannelArea.world,
      note: '',
    );
    bus.publish(
      ChannelPostsIn(
        source: 'telegram',
        at: now,
        channels: [info],
        posts: [
          ChannelPost(id: 'tg:-555/1', channel: 'tg:-555', text: 'Estamos en 48.5123, 37.9456', at: now),
          ChannelPost(id: 'tg:-555/2', channel: 'tg:-555', text: 'Vale', at: now),
        ],
      ),
    );
    await pumpEventQueue();
    final f = board.latest<ChannelFeed>()!;
    final placed = f.posts.firstWhere((p) => p.id == 'tg:-555/1');
    expect(placed.point!.lat, closeTo(48.5123, 1e-6));
    expect(placed.how, PlaceHow.coords);
    expect(placed.url, isNull, reason: 'un grupo básico no tiene enlace');
    expect(f.channel('tg:-555')!.posts, 2);

    // Nunca se piden por t.me.
    await channels.cycle(all: true);
    expect(board.latest<ChannelFeed>()!.channel('tg:-555')!.error, isNull);

    // Al reabrir sin conexión siguen ahí; al dejar de seguir, se borran.
    final bus2 = EventBus();
    final board2 = Blackboard(bus2);
    await ChannelsModule(
      fetch: (_) async => throw Exception('sin red'),
      disk: disk,
      prefs: MemoryStore(),
      gazetteer: () async => null,
      autoStart: false,
    ).start(
      ModuleContext(bus: bus2, blackboard: board2, energyMode: ValueNotifier(EnergyMode.patrol), clock: () => now),
    );
    await pumpEventQueue();
    expect(board2.latest<ChannelFeed>()!.posts.where((p) => p.private), hasLength(2));
    bus2.publish(ChannelPostsIn(source: 'telegram', at: now, drop: ['tg:-555']));
    await pumpEventQueue();
    expect(board2.latest<ChannelFeed>()!.posts.where((p) => p.private), isEmpty);
  });
}
