import 'dart:async';
import 'dart:convert';
import 'dart:math';

import '../../core/channels.dart';
import '../../core/key_value_store.dart';
import '../../core/module.dart';
import '../../core/sealed_prefs.dart';

/// Conexión con TDLib, la librería oficial de Telegram para clientes: se le
/// mandan peticiones JSON y se reciben sus actualizaciones. Las pruebas usan
/// una falsa; la real está en `tdlib_link.dart`.
abstract class TgLink {
  /// Actualizaciones de TDLib (`updateAuthorizationState`, `updateNewMessage`…).
  Stream<Map<String, dynamic>> get updates;

  /// Una petición y su respuesta (un objeto `error` si falla).
  Future<Map<String, dynamic>> invoke(Map<String, dynamic> request);

  Future<void> close();
}

/// Abre TDLib. Null: esta versión de la app no lleva TDLib.
typedef TgConnect = Future<TgLink> Function();

/// Tu cuenta de Telegram, para leer también los grupos y canales privados en
/// los que ya estás. Inicia sesión como cualquier app de Telegram (número,
/// código y, si la tienes, contraseña) y **solo lee**: no envía mensajes, no
/// marca nada como leído ni se pone «en línea». La sesión queda cifrada en el
/// móvil; «Cerrar sesión» la borra.
///
/// Los mensajes de los grupos que elijas van al centro de inteligencia
/// ([ChannelPostsIn]), que los sitúa en el mapa y los traduce como los demás.
class TelegramModule implements SurvivalModule {
  TelegramModule({
    this.connect,
    KeyValueStore? prefs,
    required this.dir,
    this.appVersion = '1.0',
    this.historyPerChat = 40,
    this.flushEvery = const Duration(seconds: 2),
  }) : _prefs = prefs ?? SealedPrefsStore.device;

  final TgConnect? connect;
  final KeyValueStore _prefs;

  /// Carpeta de la base de datos de TDLib (la sesión y la caché).
  final Future<String> Function() dir;
  final String appVersion;
  final int historyPerChat;
  final Duration flushEvery;

  static const _apiKey = 'tg.api.v1';
  static const _followKey = 'tg.follow.v1';
  static const _dbKey = 'tg.dbkey.v1';

  @override
  String get id => 'telegram';
  @override
  String get name => 'Tu cuenta de Telegram';
  @override
  String get description => 'Lee los grupos y canales de tu cuenta, también privados, para el centro de inteligencia';
  @override
  EnergyCost get energyCost => EnergyCost.low;

  late ModuleContext _ctx;
  final _subs = <StreamSubscription<dynamic>>[];
  TgLink? _link;
  StreamSubscription<Map<String, dynamic>>? _updates;

  TgStep _step = TgStep.busy;
  String? _error;
  String? _hint;
  String? _me;
  (int, String)? _api;
  final _follow = <int>{};
  final _chats = <int, ({String title, String kind, DateTime? lastAt, bool supergroup})>{};
  final _pending = <ChannelPost>[];
  Timer? _flush;
  bool _wantsOut = false;

  TgStep get step => _step;

  @override
  Future<Availability> checkAvailability() async => const Availability.ok();

  @override
  Future<void> start(ModuleContext ctx) async {
    _ctx = ctx;
    _subs.add(ctx.bus.on<TgAction>().listen((a) => unawaited(_act(a))));
    if (connect == null) return _set(TgStep.unavailable);
    await _loadConfig();
    if (_api == null) return _set(TgStep.needsApi);
    await _open();
  }

  @override
  Future<void> stop() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    _flush?.cancel();
    await _updates?.cancel();
    await _link?.close();
    _link = null;
  }

  // ────────────────────────────────────────────────────────── configuración ──

  Future<void> _loadConfig() async {
    try {
      final api = await _prefs.read(_apiKey);
      if (api != null) {
        final j = jsonDecode(api) as Map<String, dynamic>;
        _api = (j['id'] as int, j['hash'] as String);
      }
      final f = await _prefs.read(_followKey);
      if (f != null) _follow.addAll((jsonDecode(f) as List).cast<int>());
    } catch (_) {}
  }

  Future<String> _databaseKey() async {
    final saved = await _prefs.read(_dbKey);
    if (saved != null) return saved;
    final r = Random.secure();
    final key = base64Encode(List<int>.generate(32, (_) => r.nextInt(256)));
    await _prefs.write(_dbKey, key);
    return key;
  }

  Future<void> _saveFollow() => _prefs.write(_followKey, jsonEncode(_follow.toList()));

  // ─────────────────────────────────────────────────────────────── TDLib ──

  Future<void> _open() async {
    _set(TgStep.busy);
    try {
      final link = await connect!();
      _link = link;
      _updates = link.updates.listen(_onUpdate);
      // Cualquier petición arranca TDLib y hace llegar su estado.
      unawaited(link.invoke({'@type': 'getOption', 'name': 'version'}));
    } catch (e) {
      _set(TgStep.unavailable, error: 'No se ha podido abrir Telegram en este móvil');
    }
  }

  Future<Map<String, dynamic>?> _call(Map<String, dynamic> request) async {
    final link = _link;
    if (link == null) return null;
    final r = await link.invoke(request);
    if (r['@type'] == 'error') {
      _error = _explain(r['message'] as String? ?? '');
      _publish();
      return null;
    }
    return r;
  }

  void _onUpdate(Map<String, dynamic> u) {
    switch (u['@type']) {
      case 'updateAuthorizationState':
        unawaited(_onAuth(u['authorization_state'] as Map<String, dynamic>));
      case 'updateNewChat':
        _addChat(u['chat'] as Map<String, dynamic>);
      case 'updateChatTitle':
        final id = _int(u['chat_id']);
        final c = _chats[id];
        if (c != null) {
          _chats[id] = (title: u['title'] as String, kind: c.kind, lastAt: c.lastAt, supergroup: c.supergroup);
          _publishSoon();
        }
      case 'updateChatLastMessage':
        final id = _int(u['chat_id']);
        final c = _chats[id];
        final m = u['last_message'] as Map<String, dynamic>?;
        if (c != null && m != null) {
          _chats[id] = (title: c.title, kind: c.kind, lastAt: _date(m['date']), supergroup: c.supergroup);
        }
      case 'updateNewMessage':
        final m = u['message'] as Map<String, dynamic>;
        if (_follow.contains(_int(m['chat_id']))) {
          final p = _post(m);
          if (p != null) {
            _pending.add(p);
            _publishSoon();
          }
        }
    }
  }

  Future<void> _onAuth(Map<String, dynamic> s) async {
    _hint = null;
    switch (s['@type']) {
      case 'authorizationStateWaitTdlibParameters':
        final (apiId, apiHash) = _api!;
        final base = await dir();
        await _call({
          '@type': 'setTdlibParameters',
          'use_test_dc': false,
          'database_directory': '$base/db',
          'files_directory': '$base/files',
          'database_encryption_key': await _databaseKey(),
          'use_file_database': false,
          'use_chat_info_database': true,
          'use_message_database': true,
          'use_secret_chats': false,
          'api_id': apiId,
          'api_hash': apiHash,
          'system_language_code': 'es',
          'device_model': 'Centinela',
          'system_version': '',
          'application_version': appVersion,
        });
      case 'authorizationStateWaitPhoneNumber':
        _set(TgStep.needsPhone);
      case 'authorizationStateWaitCode':
        final info = s['code_info'] as Map<String, dynamic>?;
        _hint = switch ((info?['type'] as Map<String, dynamic>?)?['@type']) {
          'authenticationCodeTypeTelegramMessage' => 'Te ha llegado a la app de Telegram, en el chat «Telegram».',
          'authenticationCodeTypeSms' ||
          'authenticationCodeTypeSmsWord' ||
          'authenticationCodeTypeSmsPhrase' => 'Te ha llegado por SMS.',
          'authenticationCodeTypeCall' || 'authenticationCodeTypeFlashCall' => 'Te llamarán con el código.',
          'authenticationCodeTypeFragment' => 'Está en fragment.com (número anónimo).',
          _ => 'Mira la app de Telegram o tus SMS.',
        };
        _set(TgStep.needsCode);
      case 'authorizationStateWaitPassword':
        final h = s['password_hint'] as String?;
        _hint = h == null || h.isEmpty ? null : 'Pista: $h';
        _set(TgStep.needsPassword);
      case 'authorizationStateReady':
        _error = null;
        _set(TgStep.ready);
        await _ready();
      case 'authorizationStateWaitRegistration':
        _set(TgStep.blocked, error: 'Este número no tiene cuenta de Telegram. Créala en la app de Telegram.');
      case 'authorizationStateWaitEmailAddress' || 'authorizationStateWaitEmailCode':
        _set(TgStep.blocked, error: 'Telegram pide configurar un correo. Hazlo en su app y vuelve a intentarlo.');
      case 'authorizationStateWaitOtherDeviceConfirmation':
        _set(TgStep.blocked, error: 'Telegram pide confirmarlo desde otro dispositivo.');
      case 'authorizationStateLoggingOut' || 'authorizationStateClosing':
        _set(TgStep.busy);
      case 'authorizationStateClosed':
        await _updates?.cancel();
        _updates = null;
        _link = null;
        _chats.clear();
        _me = null;
        if (_wantsOut) {
          _wantsOut = false;
          _ctx.bus.publish(ChannelPostsIn(source: id, at: _ctx.now(), drop: [for (final c in _follow) 'tg:$c']));
          _follow.clear();
          await _saveFollow();
        }
        if (_api == null) {
          _set(TgStep.needsApi);
        } else {
          await _open();
        }
    }
  }

  Future<void> _ready() async {
    final me = await _call({'@type': 'getMe'});
    if (me != null) _me = [me['first_name'], me['last_name']].whereType<String>().where((s) => s.isNotEmpty).join(' ');
    // Carga la lista de chats: llegan uno a uno como updateNewChat.
    await _call({
      '@type': 'loadChats',
      'chat_list': {'@type': 'chatListMain'},
      'limit': 200,
    });
    _publish();
    _publishChannels();
    for (final c in _follow.toList()) {
      await _history(c);
    }
  }

  void _addChat(Map<String, dynamic> c) {
    final type = c['type'] as Map<String, dynamic>? ?? const {};
    final kind = switch (type['@type']) {
      'chatTypeBasicGroup' => 'Grupo',
      'chatTypeSupergroup' => type['is_channel'] == true ? 'Canal' : 'Supergrupo',
      _ => null, // chats privados y secretos: no se leen
    };
    if (kind == null) return;
    final last = c['last_message'] as Map<String, dynamic>?;
    _chats[_int(c['id'])] = (
      title: c['title'] as String? ?? '',
      kind: kind,
      lastAt: last == null ? null : _date(last['date']),
      supergroup: type['@type'] == 'chatTypeSupergroup',
    );
    _publishSoon();
  }

  /// Los últimos mensajes de un grupo (TDLib puede dar pocos por petición).
  Future<void> _history(int chat) async {
    var from = 0;
    final got = <ChannelPost>[];
    for (var i = 0; i < 4 && got.length < historyPerChat; i++) {
      final r = await _call({
        '@type': 'getChatHistory',
        'chat_id': chat,
        'from_message_id': from,
        'offset': 0,
        'limit': historyPerChat - got.length,
        'only_local': false,
      });
      final list = (r?['messages'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
      if (list.isEmpty) break;
      for (final m in list) {
        final p = _post(m);
        if (p != null) got.add(p);
      }
      from = _int(list.last['id']);
    }
    _pending.addAll(got);
    _publishSoon();
  }

  /// Un mensaje de TDLib como [ChannelPost]: texto o pie de foto/vídeo.
  ChannelPost? _post(Map<String, dynamic> m) {
    final chat = _int(m['chat_id']);
    final msg = _int(m['id']);
    final c = m['content'] as Map<String, dynamic>? ?? const {};
    final type = c['@type'] as String?;
    final text = switch (type) {
      'messageText' => (c['text'] as Map<String, dynamic>?)?['text'],
      'messagePhoto' ||
      'messageVideo' ||
      'messageAnimation' ||
      'messageDocument' ||
      'messageAudio' => (c['caption'] as Map<String, dynamic>?)?['text'],
      _ => null,
    };
    if (text is! String || text.trim().isEmpty) return null;
    final media = c['photo'] ?? c['video'] ?? c['animation'];
    final thumb = media is Map<String, dynamic> ? media['minithumbnail'] as Map<String, dynamic>? : null;
    final views = (m['interaction_info'] as Map<String, dynamic>?)?['view_count'];
    final info = _chats[chat];
    return ChannelPost(
      id: 'tg:$chat/$msg',
      channel: 'tg:$chat',
      text: text.trim(),
      at: _date(m['date']),
      // La miniatura borrosa que manda Telegram dentro del mensaje (~40 px).
      photo: thumb?['data'] is String ? 'data:image/jpeg;base64,${thumb!['data']}' : null,
      video: type == 'messageVideo' || type == 'messageAnimation',
      views: views is int && views > 0 ? _views(views) : null,
      link: info != null && info.supergroup ? 'https://t.me/c/${-chat - 1000000000000}/${msg >> 20}' : null,
    );
  }

  // ───────────────────────────────────────────────────────── lo que pides ──

  Future<void> _act(TgAction a) async {
    _error = null;
    switch (a.what) {
      case TgDo.setApi:
        final apiId = int.tryParse(a.value?.trim() ?? '');
        final hash = a.value2?.trim() ?? '';
        if (apiId == null || !RegExp(r'^[0-9a-f]{32}$').hasMatch(hash)) {
          _error = 'El api_id es un número y el api_hash, 32 letras y cifras (0-9, a-f).';
          _publish();
          return;
        }
        _api = (apiId, hash);
        await _prefs.write(_apiKey, jsonEncode({'id': apiId, 'hash': hash}));
        if (connect == null) return _set(TgStep.unavailable);
        await _link?.close();
        await _open();
      case TgDo.phone:
        final phone = (a.value ?? '').replaceAll(RegExp(r'[\s\-()]'), '').replaceFirst(RegExp(r'^00'), '+');
        if (!RegExp(r'^\+\d{7,15}$').hasMatch(phone)) {
          _error = 'Escribe el número con el prefijo del país, por ejemplo +34 600 000 000.';
          _publish();
          return;
        }
        _set(TgStep.busy);
        final ok = await _call({'@type': 'setAuthenticationPhoneNumber', 'phone_number': phone});
        if (ok == null) _set(TgStep.needsPhone, error: _error);
      case TgDo.code:
        _set(TgStep.busy);
        final ok = await _call({'@type': 'checkAuthenticationCode', 'code': (a.value ?? '').trim()});
        if (ok == null) _set(TgStep.needsCode, error: _error, hint: _hint);
      case TgDo.password:
        _set(TgStep.busy);
        final ok = await _call({'@type': 'checkAuthenticationPassword', 'password': a.value ?? ''});
        if (ok == null) _set(TgStep.needsPassword, error: _error, hint: _hint);
      case TgDo.follow:
        final chat = int.tryParse(a.value ?? '');
        if (chat == null || !_follow.add(chat)) return;
        await _saveFollow();
        _publish();
        _publishChannels();
        await _history(chat);
      case TgDo.unfollow:
        final chat = int.tryParse(a.value ?? '');
        if (chat == null || !_follow.remove(chat)) return;
        await _saveFollow();
        _publish();
        _ctx.bus.publish(ChannelPostsIn(source: id, at: _ctx.now(), drop: ['tg:$chat']));
      case TgDo.logout:
        if (_link == null) return;
        _wantsOut = true;
        _set(TgStep.busy);
        await _call({'@type': 'logOut'});
      case TgDo.forgetApi:
        await _prefs.write(_apiKey, null);
        _api = null;
        if (_link != null && _step == TgStep.ready) {
          _wantsOut = true;
          await _call({'@type': 'logOut'});
        } else {
          await _updates?.cancel();
          await _link?.close();
          _link = null;
          _set(connect == null ? TgStep.unavailable : TgStep.needsApi);
        }
    }
  }

  // ─────────────────────────────────────────────────────────── publicar ──

  void _set(TgStep step, {String? error, String? hint}) {
    _step = step;
    if (error != null) _error = error;
    if (hint != null) _hint = hint;
    _publish();
  }

  void _publishSoon() {
    _flush ??= Timer(flushEvery, () {
      _flush = null;
      _publish();
      if (_pending.isNotEmpty) {
        _ctx.bus.publish(ChannelPostsIn(source: id, at: _ctx.now(), posts: List.of(_pending), channels: _infos()));
        _pending.clear();
      }
    });
  }

  List<ChannelInfo> _infos() => [
    for (final c in _follow)
      ChannelInfo(
        id: 'tg:$c',
        title: _chats[c]?.title ?? 'Grupo de Telegram',
        side: ChannelSide.account,
        area: ChannelArea.world,
        note: '${_chats[c]?.kind ?? 'Grupo'} de tu cuenta',
        ok: _step == TgStep.ready,
        checkedAt: _ctx.now(),
      ),
  ];

  void _publishChannels() => _ctx.bus.publish(ChannelPostsIn(source: id, at: _ctx.now(), channels: _infos()));

  void _publish() {
    final chats =
        [
          for (final e in _chats.entries)
            TgChat(
              id: e.key,
              title: e.value.title,
              kind: e.value.kind,
              following: _follow.contains(e.key),
              lastAt: e.value.lastAt,
            ),
        ]..sort((a, b) {
          if (a.following != b.following) return a.following ? -1 : 1;
          return (b.lastAt ?? DateTime(2000)).compareTo(a.lastAt ?? DateTime(2000));
        });
    _ctx.bus.publish(
      TgState(source: id, at: _ctx.now(), step: _step, error: _error, hint: _hint, me: _me, chats: chats),
    );
  }

  // ──────────────────────────────────────────────────────────── ayudas ──

  static int _int(Object? v) => v is int ? v : int.tryParse('$v') ?? 0;

  static DateTime _date(Object? unix) => DateTime.fromMillisecondsSinceEpoch(_int(unix) * 1000, isUtc: true);

  static String _views(int n) => n >= 1000000
      ? '${(n / 1000000).toStringAsFixed(1)}M'
      : n >= 1000
      ? '${(n / 1000).toStringAsFixed(1)}K'
      : '$n';

  /// Los errores de Telegram, en palabras.
  static String _explain(String m) => switch (m) {
    final s when s.contains('PHONE_NUMBER_INVALID') => 'Ese número no vale. Ponlo con el prefijo del país (+34…).',
    final s when s.contains('PHONE_NUMBER_BANNED') => 'Telegram ha bloqueado ese número.',
    final s when s.contains('PHONE_CODE_INVALID') => 'Código incorrecto.',
    final s when s.contains('PHONE_CODE_EXPIRED') => 'El código ha caducado. Vuelve a pedirlo.',
    final s when s.contains('PASSWORD_HASH_INVALID') => 'Contraseña incorrecta.',
    final s when s.contains('API_ID_INVALID') || s.contains('API_ID_PUBLISHED_FLOOD') =>
      'El api_id o el api_hash no valen. Cópialos otra vez de my.telegram.org.',
    final s when s.contains('FLOOD_WAIT') || s.contains('Too Many Requests') =>
      'Telegram pide esperar antes de volver a intentarlo.',
    final s when s.contains('Network') || s.contains('network') => 'Sin conexión con Telegram.',
    _ => 'Telegram respondió: $m',
  };
}
