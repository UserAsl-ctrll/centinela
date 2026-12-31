import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpException;
import 'dart:isolate';

import '../../core/central.dart';
import '../../core/events.dart';
import '../../core/key_value_store.dart';
import '../../core/module.dart';
import '../../core/watch.dart' show WatchRefresh;
import 'net.dart';

/// Recoge lo que publica la central y se lo da a cada módulo.
///
/// - Al abrir la app sale al momento lo último recibido (está en el disco) y
///   enseguida lo nuevo.
/// - Cada [every] pregunta por la portada, que pesa menos de 1 kB. Solo si hay
///   algo nuevo baja el paquete.
/// - Si la central lleva más de [CentralState.patience] callada, los módulos
///   vuelven solos a leer las fuentes: cada uno sabe hasta cuándo descansa.
class CentralModule implements SurvivalModule {
  CentralModule({
    required this.shares,
    CentralNet? net,
    CentralDisk? disk,
    KeyValueStore? store,
    this.unmetered,
    this.every = const Duration(minutes: 5),
    this.gatePatience = const Duration(seconds: 12),
    this.autoStart = true,
  }) : _net = net ?? HttpCentralNet(),
       _disk = disk ?? MemoryCentralDisk(),
       _store = store ?? MemoryStore();

  /// En orden: quien recoge antes que quien analiza.
  final List<CentralShare> shares;
  final CentralNet _net;
  final CentralDisk _disk;
  final KeyValueStore _store;

  /// ¿Wifi? La memoria larga pesa y espera a él (salvo la primera vez).
  final Future<bool> Function()? unmetered;
  final Duration every;

  /// Lo que se espera a la central antes de que los módulos lean por su cuenta.
  final Duration gatePatience;
  final bool autoStart;

  static const storeKey = 'central.v1';

  /// Con datos móviles se pregunta menos.
  static const meteredEvery = Duration(minutes: 20);

  /// La memoria larga cambia poco.
  static const memoryEvery = Duration(hours: 12);

  @override
  String get id => 'central';
  @override
  String get name => 'Central';
  @override
  String get description => 'Lee, traduce y analiza las 24 h en un servidor y te lo deja listo.';
  @override
  EnergyCost get energyCost => EnergyCost.low;

  @override
  Future<Availability> checkAvailability() async => const Availability.ok();

  late ModuleContext _ctx;
  final _subs = <StreamSubscription<dynamic>>[];
  final _first = Completer<void>();
  Timer? _timer;
  bool _stopped = false;
  bool _on = true;
  Future<void>? _busy;

  CentralIndex? _index;
  DateTime? _made;
  DateTime? _memoryMade;
  CentralFile? _memoryFile;
  DateTime? _checkedAt;
  DateTime? _askedAt;
  String? _problem;

  /// Para los módulos que leen fuentes: esperan a la primera respuesta, pero
  /// nunca más de [gatePatience]. Si ha contestado y se está bajando el
  /// paquete, hasta [packPatience]: leerlo todo por su cuenta tarda más.
  Future<void> first() async {
    await _first.future.timeout(gatePatience, onTimeout: () {});
    if (!_first.isCompleted && _loading) {
      await _first.future.timeout(packPatience - gatePatience, onTimeout: () {});
    }
  }

  static const packPatience = Duration(seconds: 45);
  bool _loading = false;

  @override
  Future<void> start(ModuleContext ctx) async {
    _ctx = ctx;
    _stopped = false;
    try {
      final j = jsonDecode(await _store.read(storeKey).timeout(const Duration(seconds: 5)) ?? '{}');
      if (j is Map) _on = j['on'] != false;
    } catch (_) {
      // Sin nada guardado: encendida.
    }
    _subs
      ..add(ctx.bus.on<CentralRefresh>().listen((_) => unawaited(check())))
      ..add(ctx.bus.on<WatchRefresh>().listen((_) => unawaited(check())))
      ..add(ctx.bus.on<VigilTick>().listen((_) => unawaited(_tick())))
      ..add(ctx.bus.on<CentralSwitch>().listen((e) => unawaited(_switch(e.on))));
    _say();
    if (!autoStart) return;
    unawaited(_open());
    _timer = Timer.periodic(every, (_) => unawaited(_tick()));
  }

  /// Los demás módulos arrancan a la vez: lo guardado se les da en cuanto están.
  Future<void> _open() async {
    if (_on) {
      await restore();
      await check();
    }
    if (!_first.isCompleted) _first.complete();
  }

  /// Lo último que se recibió, del disco.
  Future<void> restore() async {
    try {
      final index = CentralIndex.parse(utf8.decode(await _disk.read(CentralIndex.fileName) ?? const []));
      if (index == null || _ctx.now().difference(index.made) > const Duration(days: 2)) return;
      for (final (file, memory) in [(index.memory, true), (index.now, false)]) {
        final bytes = await _disk.read(memory ? 'memoria' : 'ahora');
        if (bytes == null) continue;
        await _give(bytes, file, memory: memory);
        if (memory) {
          _memoryMade = file.made;
          _memoryFile = file;
        } else {
          _made = file.made;
        }
      }
      _index = index;
      _say();
    } catch (_) {
      // Lo guardado no vale: se baja entero.
    }
  }

  Future<void> _tick() async {
    if (!_on || _stopped) return;
    final last = _askedAt;
    if (last != null && _ctx.now().difference(last) < every ~/ 2) return;
    if (last != null && _ctx.now().difference(last) < meteredEvery && !await _free()) return;
    await check();
  }

  Future<bool> _free() async {
    try {
      return await (unmetered?.call() ?? Future.value(true)).timeout(const Duration(seconds: 3));
    } catch (_) {
      return false;
    }
  }

  /// Pregunta y, si hay algo nuevo, lo baja y lo reparte. Una a la vez.
  Future<void> check() => _busy ??= _check().whenComplete(() => _busy = null);

  Future<void> _check() async {
    if (!_on || _stopped) return;
    _askedAt = _ctx.now();
    // Que el móvil no se duerma a mitad.
    _ctx.bus.publish(VigilWork(source: id, at: _ctx.now(), busy: true));
    try {
      final index = CentralIndex.parse(utf8.decode(await _net.get(CentralIndex.fileName, maxBytes: 64 << 10)));
      if (index == null) throw const FormatException('La central ha contestado algo que no se entiende.');
      _checkedAt = _ctx.now();
      _problem = null;
      // Un paquete de ayer mandado otra vez no sustituye al de hoy.
      if (_made != null && !index.now.made.isAfter(_made!)) return;
      _say(busy: true);
      final wantsMemory =
          _memoryMade == null || (index.memory.made.difference(_memoryMade!) >= memoryEvery && await _free());
      _loading = true;
      final file = index.pick(_made);
      final b = await _net.get(file.name, maxBytes: 20 << 20);
      await _give(b, file, memory: false);
      await _disk.write('ahora', b);
      _made = index.now.made;
      _index = index;
      // Lo que se guarda es lo que se bajó: al abrir se lee con su huella.
      Future<void> note() => _disk.write(
        CentralIndex.fileName,
        utf8.encode(jsonEncode({...index.toJson(), 'ahora': file.toJson(), 'memoria': ?_memoryFile?.toJson()})),
      );
      await note();
      // Ya hay qué leer: los históricos, que no corren prisa, después.
      if (!_first.isCompleted) _first.complete();
      if (wantsMemory) {
        final m = await _net.get(index.memory.name, maxBytes: 20 << 20);
        await _give(m, index.memory, memory: true);
        await _disk.write('memoria', m);
        _memoryMade = index.memory.made;
        _memoryFile = index.memory;
        await note();
      }
    } on FormatException catch (e) {
      _problem = e.message;
    } on HttpException catch (e) {
      _problem = e.message;
    } catch (e) {
      _problem = '$e';
    } finally {
      _loading = false;
      _ctx.bus.publish(VigilWork(source: id, at: _ctx.now(), busy: false));
      _say();
    }
  }

  Future<void> _give(List<int> bytes, CentralFile file, {required bool memory}) async {
    // Abrir y leer un paquete de varios MB, fuera del hilo de la pantalla.
    final sha = file.sha256;
    final parts = bytes.length < 200 << 10 ? CentralPack.open(bytes, sha256: sha) : await _openApart(bytes, sha);
    for (final s in shares) {
      final j = parts[s.centralKey];
      if (j == null) continue;
      try {
        await s.centralImport(j, file.made, memory: memory);
      } catch (_) {
        // Un módulo que no lo entiende sigue leyendo por su cuenta.
      }
    }
  }

  static Future<Map<String, Object?>> _openApart(List<int> bytes, String sha) =>
      Isolate.run(() => CentralPack.open(bytes, sha256: sha));

  Future<void> _switch(bool on) async {
    if (_on == on) return;
    _on = on;
    _say();
    try {
      await _store.write(storeKey, jsonEncode({'on': on}));
    } catch (_) {}
    if (on) {
      _made = null;
      await check();
    }
  }

  void _say({bool busy = false}) {
    if (_stopped) return;
    final i = _index;
    _ctx.bus.publish(
      CentralState(
        source: id,
        at: _ctx.now(),
        on: _on,
        made: _made,
        checkedAt: _checkedAt,
        sourcesOk: i?.sourcesOk ?? 0,
        sourcesTotal: i?.sourcesTotal ?? 0,
        headlines: i?.headlines ?? 0,
        byAi: i?.byAi ?? false,
        problem: _problem,
        busy: busy,
      ),
    );
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    _timer?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    if (!_first.isCompleted) _first.complete();
  }
}
