import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

import '../../core/channels.dart';
import '../../core/events.dart';
import '../../core/gazetteer.dart';
import '../../core/geoparse.dart';
import '../../core/key_value_store.dart';
import '../../core/module.dart';
import '../../core/sanctions.dart';
import '../../core/sealed_prefs.dart';
import '../../core/vault.dart';
import '../../core/translate.dart';
import 'catalog.dart';
import 'telegram_page.dart';

/// Dónde se guardan los mensajes para verlos sin conexión.
abstract class ChannelDisk {
  Future<List<int>?> read();
  Future<void> write(List<int> bytes);
}

/// En un archivo de la app, cifrado con la clave del móvil (lleva también
/// los mensajes de tus grupos privados). Sin almacén seguro, en claro.
class FileChannelDisk implements ChannelDisk {
  FileChannelDisk({Future<Vault?> Function()? vault}) : _vault = vault ?? DeviceVault.get;
  final Future<Vault?> Function() _vault;

  Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/channels/posts.json.gz');

  @override
  Future<List<int>?> read() async {
    final f = await _file();
    if (!await f.exists()) return null;
    final bytes = await f.readAsBytes();
    final head = bytes.length >= 4 ? String.fromCharCodes(bytes.take(4)) : '';
    if (!Vault.isSealed(head)) return bytes; // de antes del cifrado
    final plain = await (await _vault())?.open(utf8.decode(bytes));
    return plain == null ? null : base64Decode(plain);
  }

  @override
  Future<void> write(List<int> bytes) async {
    final f = await _file();
    await f.parent.create(recursive: true);
    final vault = await _vault();
    final out = vault == null ? bytes : utf8.encode(await vault.seal(base64Encode(bytes)));
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsBytes(out, flush: true);
    await tmp.rename(f.path);
  }
}

class MemoryChannelDisk implements ChannelDisk {
  List<int>? data;
  @override
  Future<List<int>?> read() async => data;
  @override
  Future<void> write(List<int> bytes) async => data = bytes;
}

/// Centro de inteligencia: lee los canales públicos de Telegram que sigues
/// (t.me/s/canal, sin cuenta), sitúa cada mensaje en el mapa por las
/// coordenadas o los lugares que nombra, lo traduce al español en el móvil y
/// avisa de los sitios de los que de pronto se habla mucho.
///
/// Gasto: por turnos de [perCycle] canales cada [tick]; cada canal, como mucho
/// cada [every] (en ahorro, cada hora). Pide solo lo nuevo (`?after=`), con
/// gzip: unos 10-30 KB por canal.
class ChannelsModule implements SurvivalModule {
  ChannelsModule({
    Future<String> Function(Uri uri)? fetch,
    ChannelDisk? disk,
    KeyValueStore? prefs,
    Future<Gazetteer?> Function()? gazetteer,
    this.translator,
    this.tick = const Duration(minutes: 1),
    this.every = const Duration(minutes: 15),
    this.perCycle = 8,
    this.parallel = 3,
    this.autoStart = true,
  }) : _fetch = fetch ?? _httpFetch,
       _disk = disk ?? FileChannelDisk(),
       _prefs = prefs ?? SealedPrefsStore.device,
       _loadGazetteer = gazetteer ?? _assetGazetteer;

  final Future<String> Function(Uri uri) _fetch;
  final ChannelDisk _disk;
  final KeyValueStore _prefs;
  final Future<Gazetteer?> Function() _loadGazetteer;
  final Translator? translator;
  final Duration tick;
  final Duration every;
  final int perCycle;
  final int parallel;
  final bool autoStart;

  static const keep = Duration(hours: 72);
  static const maxPosts = 1500;
  static const _configKey = 'channels.config.v1';

  @override
  String get id => 'channels';
  @override
  String get name => 'Canales OSINT';
  @override
  String get description => 'Canales públicos de Telegram de todas las partes, situados en el mapa';
  @override
  EnergyCost get energyCost => EnergyCost.medium;

  late ModuleContext _ctx;
  Gazetteer? _gaz;
  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _timer;
  bool _running = false;

  /// Los que sigues, en orden: los de serie que no has quitado y los tuyos.
  final _channels = <String, ChannelInfo>{};
  final _removed = <String>{};
  final _added = <String>[];
  final _posts = <String, ChannelPost>{};
  final _fetched = <String, DateTime>{};
  final _last = <String, int>{};

  List<ChannelPost> get posts => _sorted();
  List<ChannelInfo> get channels => _channels.values.toList();

  @override
  Future<Availability> checkAvailability() async => const Availability.ok();

  @override
  Future<void> start(ModuleContext ctx) async {
    _ctx = ctx;
    await _loadConfig();
    await _loadDisk();
    _publish();
    _subs
      ..add(ctx.bus.on<ChannelsRefresh>().listen((_) => unawaited(cycle(all: true))))
      ..add(ctx.bus.on<ChannelsEdit>().listen((e) => unawaited(_edit(e))))
      ..add(ctx.bus.on<TranslationState>().listen((s) => unawaited(_onTranslation(s))))
      ..add(ctx.bus.on<ChannelPostsIn>().listen((e) => unawaited(_incoming(e))));
    _target = translator?.target;
    _gaz = await _loadGazetteer();
    if (autoStart) {
      _timer = Timer.periodic(tick, (_) => unawaited(cycle()));
      unawaited(Future<void>.delayed(const Duration(seconds: 5), cycle));
    }
  }

  @override
  Future<void> stop() async {
    _timer?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
  }

  // ───────────────────────────────────────────────────────────── canales ──

  Future<void> _loadConfig() async {
    try {
      final raw = await _prefs.read(_configKey);
      if (raw != null) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        _removed.addAll((j['remove'] as List? ?? const []).cast<String>());
        _added.addAll((j['add'] as List? ?? const []).cast<String>());
      }
    } catch (_) {}
    for (final c in ChannelCatalog.all) {
      if (!_removed.contains(c.id)) _channels[c.id] = c;
    }
    for (final a in _added) {
      _channels.putIfAbsent(a, () => _mine(a));
    }
  }

  static ChannelInfo _mine(String id) =>
      ChannelInfo(id: id, title: id, side: ChannelSide.mine, area: ChannelArea.world, note: 'Canal añadido por ti');

  Future<void> _saveConfig() => _prefs.write(_configKey, jsonEncode({'remove': _removed.toList(), 'add': _added}));

  Future<void> _edit(ChannelsEdit e) async {
    if (e.remove case final r?) {
      _channels.remove(r);
      _added.remove(r);
      if (ChannelCatalog.all.any((c) => c.id == r)) _removed.add(r);
      _posts.removeWhere((_, p) => p.channel == r);
      await _saveConfig();
      _publish();
    }
    if (e.add case final raw?) {
      final name = ChannelCatalog.parseName(raw);
      if (name == null) return;
      final known = _channels.keys.firstWhere((k) => k.toLowerCase() == name.toLowerCase(), orElse: () => '');
      if (known.isNotEmpty) return;
      _removed.remove(name);
      final base = ChannelCatalog.all.where((c) => c.id.toLowerCase() == name.toLowerCase()).firstOrNull;
      if (base == null) _added.add(name);
      _channels[base?.id ?? name] = base ?? _mine(name);
      await _saveConfig();
      _publish(loading: true);
      await _read(base?.id ?? name);
      _publish();
      await _save();
    }
  }

  // ──────────────────────────────────────────────────────────────── leer ──

  bool get _saving => _ctx.energyMode.value == EnergyMode.saver;

  /// Tope de una vuelta: si algo se cuelga (la traducción, el disco), se
  /// corta y la siguiente vuelta puede empezar en vez de quedarse parado.
  static const maxCycle = Duration(minutes: 5);

  /// Una vuelta: los canales a los que les toca (o todos, si se pide).
  Future<void> cycle({bool all = false}) async {
    if (_running) return;
    _running = true;
    try {
      await _cycle(all).timeout(maxCycle);
    } on TimeoutException {
      _publish();
    } finally {
      _running = false;
    }
  }

  Future<void> _cycle(bool all) async {
    final now = _ctx.now();
    final gap = _saving ? const Duration(hours: 1) : every;
    final due =
        _channels.keys
            .where((c) => !c.startsWith('tg:')) // los de tu cuenta llegan por TDLib
            .where((c) => all || _fetched[c] == null || now.difference(_fetched[c]!) >= gap)
            .toList()
          ..sort((a, b) => (_fetched[a] ?? DateTime(2000)).compareTo(_fetched[b] ?? DateTime(2000)));
    final batch = all ? due : due.take(_saving ? 3 : perCycle).toList();
    if (batch.isEmpty) return;
    _publish(loading: true);
    for (var i = 0; i < batch.length; i += parallel) {
      await Future.wait(batch.skip(i).take(parallel).map(_read));
    }
    await _translate();
    _prune(now);
    _publish();
    await _save();
  }

  Future<void> _read(String channel) async {
    final now = _ctx.now();
    _fetched[channel] = now;
    final info = _channels[channel];
    if (info == null) return;
    if (EuSanctions.isBlockedTelegram(channel)) {
      _channels[channel] = info.copyWith(ok: false, error: 'Medio con emisión prohibida en la UE', checkedAt: now);
      return;
    }
    try {
      final after = _last[channel];
      final page = TelegramPage.parse(
        await _fetch(Uri.parse('https://t.me/s/$channel${after == null ? '' : '?after=$after'}')),
      );
      if (page.title == null && page.posts.isEmpty) throw const _ChannelError('El canal no existe o no es público');
      var newest = info.lastPostAt;
      for (final r in page.posts) {
        if (newest == null || r.at.isAfter(newest)) newest = r.at;
        if (r.number > (_last[channel] ?? 0)) _last[channel] = r.number;
        if (_posts.containsKey(r.id) || now.difference(r.at) > keep) continue;
        _posts[r.id] = _locate(channel, r);
      }
      _channels[channel] = info.copyWith(
        title: info.side == ChannelSide.mine ? page.title : null,
        subscribers: page.subscribers,
        ok: true,
        checkedAt: now,
        lastPostAt: newest,
        posts: _posts.values.where((p) => p.channel == channel).length,
      );
    } catch (e) {
      _channels[channel] = info.copyWith(
        ok: false,
        error: e is _ChannelError ? e.message : 'Sin conexión',
        checkedAt: now,
      );
    }
  }

  /// Dónde pasó: coordenadas escritas o un lugar nombrado. Un mensaje que
  /// nombra más de tres sitios es un resumen: no se pone en un punto.
  ChannelPost _locate(String channel, RawPost r) => _place(
    ChannelPost(id: r.id, channel: channel, text: r.text, at: r.at, photo: r.photo, video: r.video, views: r.views),
  );

  ChannelPost _place(ChannelPost p) {
    GeoPoint? point;
    String? place;
    PlaceHow? how;
    final coords = GeoParse.find(p.text);
    if (coords.isNotEmpty) {
      point = coords.first.point;
      place = coords.first.raw;
      how = PlaceHow.coords;
    } else if (_gaz case final g?) {
      final hits = g.find(p.text);
      if (hits.isNotEmpty && hits.length <= 3) {
        final h = hits.first;
        point = h.point;
        place = h.name;
        how = h.region ? PlaceHow.region : PlaceHow.name;
      }
    }
    return p.placed(point: point, place: place, how: how);
  }

  /// Lo que llega por tu cuenta de Telegram.
  Future<void> _incoming(ChannelPostsIn e) async {
    for (final id in e.drop) {
      _channels.remove(id);
      _posts.removeWhere((_, p) => p.channel == id);
    }
    final now = _ctx.now();
    for (final c in e.channels) {
      _channels[c.id] = c.copyWith(posts: _posts.values.where((p) => p.channel == c.id).length);
    }
    var added = false;
    for (final p in e.posts) {
      if (_posts.containsKey(p.id) || now.difference(p.at) > keep || !_channels.containsKey(p.channel)) continue;
      _posts[p.id] = _place(p);
      added = true;
    }
    if (added) {
      for (final c in e.channels) {
        final mine = _posts.values.where((p) => p.channel == c.id).toList();
        _channels[c.id] = _channels[c.id]!.copyWith(
          posts: mine.length,
          lastPostAt: mine.isEmpty ? null : mine.map((p) => p.at).reduce((a, b) => a.isAfter(b) ? a : b),
        );
      }
    }
    _publish();
    if (added) {
      await _translate();
      _prune(now);
      _publish();
    }
    if (added || e.drop.isNotEmpty) await _save();
  }

  /// Al español, en el móvil: los más nuevos primero, unos cuantos por vuelta.
  /// Idioma al que estaban traducidos los mensajes.
  String? _target;

  /// Lo que se dedica a traducir en cada vuelta (lo nuevo primero).
  static const translateBudget = Duration(seconds: 90);

  bool _translating = false;

  Future<void> _translate({int max = 60, Duration budget = translateBudget}) async {
    final t = translator;
    if (t == null || _translating) return;
    _translating = true;
    try {
      await _translateSome(t, max, budget);
    } finally {
      _translating = false;
    }
  }

  Future<void> _translateSome(Translator t, int max, Duration budget) async {
    if (_target != null && _target != t.target) {
      // La persona ha cambiado de idioma: lo traducido al anterior ya no vale.
      for (final p in _posts.values.toList()) {
        if (p.textEs != null) _posts[p.id] = p.withSpanish(null);
      }
    }
    _target = t.target;
    final until = DateTime.now().add(budget);
    var n = 0;
    for (final p in _sorted()) {
      if (n >= max || DateTime.now().isAfter(until)) break;
      if (p.textEs != null) continue;
      n++;
      try {
        // want: el idioma del canal se baja solo aunque el centro no lo use.
        final e = await t.toSpanish(p.text, max: Translator.maxSummary, want: true);
        if (e != null) _posts[p.id] = p.withSpanish(e.es);
      } catch (_) {}
    }
  }

  /// Al cambiar el idioma o bajar un modelo: traducir ya, sin esperar a la vuelta.
  Future<void> _onTranslation(TranslationState s) async {
    final t = translator;
    if (t == null || _running) return;
    final retarget = _target != null && _target != t.target;
    final fresh = s.downloaded.difference(_models);
    _models = s.downloaded;
    if (!retarget && fresh.isEmpty) return;
    _running = true;
    try {
      // Con el idioma recién bajado, todo lo pendiente de una vez.
      await _translate(max: 1000, budget: const Duration(minutes: 4)).timeout(maxCycle);
      _publish();
      await _save();
    } catch (_) {
    } finally {
      _running = false;
    }
  }

  Set<String> _models = const {};

  void _prune(DateTime now) {
    _posts.removeWhere((_, p) => now.difference(p.at) > keep || !_channels.containsKey(p.channel));
    if (_posts.length > maxPosts) {
      for (final p in _sorted().skip(maxPosts)) {
        _posts.remove(p.id);
      }
    }
  }

  List<ChannelPost> _sorted() => _posts.values.toList()..sort((a, b) => b.at.compareTo(a.at));

  void _publish({bool loading = false}) {
    final now = _ctx.now();
    final posts = _sorted();
    _ctx.bus.publish(
      ChannelFeed(
        source: id,
        at: now,
        posts: posts.where((p) => now.difference(p.at) < const Duration(hours: 48)).take(500).toList(),
        channels: channels,
        hotspots: ChannelFeed.hotspotsOf(posts, now),
        loading: loading,
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────── disco ──

  Future<void> _save() async {
    try {
      final j = {
        'posts': [for (final p in _posts.values) p.toJson()],
        'last': _last,
        'fetched': {for (final e in _fetched.entries) e.key: e.value.millisecondsSinceEpoch},
        'info': {
          for (final c in _channels.values)
            c.id: {
              't': c.title,
              if (c.subscribers != null) 's': c.subscribers,
              if (c.ok != null) 'ok': c.ok,
              if (c.error != null) 'e': c.error,
              if (c.lastPostAt != null) 'lp': c.lastPostAt!.millisecondsSinceEpoch,
            },
        },
      };
      await _disk.write(gzip.encode(utf8.encode(jsonEncode(j))));
    } catch (_) {}
  }

  Future<void> _loadDisk() async {
    try {
      final b = await _disk.read();
      if (b == null) return;
      final j = jsonDecode(utf8.decode(gzip.decode(b))) as Map<String, dynamic>;
      // Los grupos de tu cuenta: se ven ya, antes de que conecte Telegram.
      (j['info'] as Map<String, dynamic>).forEach((k, v) {
        if (!k.startsWith('tg:')) return;
        _channels[k] = ChannelInfo(
          id: k,
          title: (v as Map<String, dynamic>)['t'] as String? ?? 'Grupo de Telegram',
          side: ChannelSide.account,
          area: ChannelArea.world,
          note: 'De tu cuenta',
        );
      });
      for (final p in (j['posts'] as List).cast<Map<String, dynamic>>()) {
        final post = ChannelPost.fromJson(p);
        if (_channels.containsKey(post.channel)) _posts[post.id] = post;
      }
      (j['last'] as Map<String, dynamic>).forEach((k, v) => _last[k] = v as int);
      (j['fetched'] as Map<String, dynamic>).forEach(
        (k, v) => _fetched[k] = DateTime.fromMillisecondsSinceEpoch(v as int, isUtc: true),
      );
      (j['info'] as Map<String, dynamic>).forEach((k, v) {
        final c = _channels[k];
        if (c == null) return;
        final m = v as Map<String, dynamic>;
        _channels[k] = c.copyWith(
          title: c.side == ChannelSide.mine || c.side == ChannelSide.account ? m['t'] as String? : null,
          subscribers: m['s'] as String?,
          ok: m['ok'] as bool?,
          error: m['e'] as String?,
          lastPostAt: m['lp'] == null ? null : DateTime.fromMillisecondsSinceEpoch(m['lp'] as int, isUtc: true),
          posts: _posts.values.where((p) => p.channel == k).length,
        );
      });
    } catch (_) {}
  }

  // ───────────────────────────────────────────────────────── por defecto ──

  static Future<Gazetteer?> _assetGazetteer() async {
    try {
      final data = await rootBundle.load('assets/intel/places.txt.gz');
      final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      return await Isolate.run(() => Gazetteer.parse(utf8.decode(gzip.decode(bytes))));
    } catch (_) {
      return null;
    }
  }

  static Future<String> _httpFetch(Uri uri) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..userAgent = 'Mozilla/5.0 (Linux; Android 14) Centinela/1.0';
    try {
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 20));
      // Un canal que no existe o no es público redirige a su ficha: se trata como error.
      req.followRedirects = false;
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode == 302 || res.statusCode == 404) {
        await res.drain<void>().catchError((_) {});
        throw const _ChannelError('El canal no existe o no es público');
      }
      if (res.statusCode != 200) {
        await res.drain<void>().catchError((_) {});
        throw _ChannelError('Telegram respondió ${res.statusCode}');
      }
      return await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 30));
    } on SocketException {
      throw const _ChannelError('Sin conexión');
    } on TimeoutException {
      throw const _ChannelError('No responde');
    } finally {
      client.close(force: true);
    }
  }
}

class _ChannelError implements Exception {
  const _ChannelError(this.message);
  final String message;
}
