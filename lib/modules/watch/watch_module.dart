import 'dart:async';
import 'dart:math';

import '../../core/events.dart';
import '../../core/module.dart';
import '../../core/translate.dart';
import '../../core/watch.dart';
import 'alerts.dart';
import 'common/chain.dart';
import 'net.dart';
import 'part.dart';
import 'store.dart';
import 'translate_step.dart';

/// Claves opcionales del usuario (Copernicus, Earthdata…). Las guarda la
/// app cifradas; aquí solo se leen.
abstract class WatchKeys {
  Future<Map<String, String>> read();
}

class NoWatchKeys implements WatchKeys {
  const NoWatchKeys();
  @override
  Future<Map<String, String>> read() async => const {};
}

/// El centro de inteligencia: recoge a tres velocidades, guarda, analiza
/// por partes y propone alertas. Funciona solo, sin servidor.
class WatchModule implements SurvivalModule {
  WatchModule({
    required this.parts,
    WatchNet? net,
    WatchDisk? disk,
    this.keys = const NoWatchKeys(),
    this.home = 'BE',
    this.tick = const Duration(minutes: 1),
    this.collectTimeout = const Duration(seconds: 90),
    this.saveEvery = const Duration(minutes: 10),
    this.parallel = 8,
    this.autoStart = true,
    Translator? translator,
  }) : net = net ?? HttpWatchNet(),
       disk = disk ?? MemoryWatchDisk(),
       translate = translator == null ? null : TranslateStep(translator);

  final List<WatchPart> parts;
  final WatchNet net;
  final WatchDisk disk;
  final WatchKeys keys;
  final String home;

  /// Cada cuánto mira qué recolectores tocan.
  final Duration tick;
  final Duration collectTimeout;
  final Duration saveEvery;

  /// Recolectores a la vez.
  final int parallel;

  /// false en pruebas: las vueltas se lanzan a mano con [cycle].
  final bool autoStart;

  /// Traducción al español en el móvil (null: sin traductor).
  final TranslateStep? translate;

  @override
  String get id => 'watch';
  @override
  String get name => 'Centro de inteligencia';
  @override
  String get description => 'Barrido mundial, flanco este, voces de todas las partes, casos y alertas';
  @override
  EnergyCost get energyCost => EnergyCost.medium;

  late ModuleContext _ctx;
  WatchStore store = WatchStore();
  late final AlertDesk desk = AlertDesk(
    store: store,
    publish: (e) => _ctx.bus.publish(e),
    source: id,
    render: translate == null ? null : (t) => _ctx.blackboard.latest<TranslationBook>()?.render(t).text ?? t,
  );
  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _timer;
  bool _running = false;
  DateTime? _saved;

  List<Collector> get collectors => [for (final p in parts) ...p.collectors];

  @override
  Future<Availability> checkAvailability() async => const Availability.ok();

  @override
  Future<void> start(ModuleContext ctx) async {
    _ctx = ctx;
    try {
      final b = await disk.read();
      if (b != null) store = WatchStore.decode(b);
    } catch (_) {}
    translate?.start(ctx, () => store);
    translate?.onIdle = save;
    _subs
      ..add(ctx.bus.on<WatchRefresh>().listen((e) => unawaited(cycle(force: true, full: e.full))))
      ..add(
        ctx.bus.on<WatchVigilance>().listen((e) {
          if (vigilant == e.on) return;
          vigilant = e.on;
          store.setPart('vigil', e.on);
          if (e.on) unawaited(cycle(force: true));
        }),
      )
      ..add(
        ctx.bus.on<IntelAlertFeedback>().listen(
          (e) => store.feedback.add((key: e.key, value: e.feedback, at: ctx.now())),
        ),
      );
    vigilant = store.part('vigil') == true;
    if (vigilant) ctx.bus.publish(WatchVigilance(source: id, at: ctx.now(), on: true));
    // Las partes que atienden el bus (pantallas, IA).
    for (final l in parts.whereType<WatchListener>()) {
      l.attach(WatchListenContext(bus: ctx.bus, readStore: () => store, net: net, now: ctx.now));
    }
    // Lo guardado, al momento (sin esperar a la red).
    await _analyze(const [], full: false);
    _publishHealth();
    if (autoStart) {
      _timer = Timer.periodic(tick, (_) => unawaited(cycle()));
      unawaited(Future<void>.delayed(const Duration(seconds: 2), cycle));
    }
  }

  bool get _saving => _ctx.energyMode.value == EnergyMode.saver;

  /// Modo vigilancia: lo rápido cada [vigilEvery].
  bool vigilant = false;
  static const vigilEvery = Duration(minutes: 5);

  /// Cuándo toca de nuevo: su ritmo, más espera si viene fallando.
  DateTime _due(Collector c) {
    final h = store.health[c.id];
    final last = h?.lastTry;
    if (last == null) return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    final back = h!.failures == 0 ? 1 : min(pow(2, h.failures).toInt(), 12);
    final every = vigilant && c.speed == Speed.fast ? vigilEvery : c.speed.every;
    final wait = every * back;
    return last.add(wait > const Duration(hours: 24) ? const Duration(hours: 24) : wait);
  }

  /// Tope de una vuelta. Si algo se cuelga (una llamada al sistema que no
  /// vuelve), la vuelta se da por perdida y la siguiente puede empezar: una
  /// sola vuelta colgada dejaba antes el vigía parado hasta reiniciar la app.
  static const maxCycle = Duration(minutes: 12);

  /// Cada cuánto se analiza lo llegado mientras la vuelta sigue.
  static const partialEvery = Duration(seconds: 20);

  /// Y lo primero, casi al momento.
  static const firstPartial = Duration(seconds: 3);

  /// Vueltas cortadas por [maxCycle] desde que arrancó (para el diagnóstico).
  int get stuckCycles => _stuck;
  var _stuck = 0;

  /// Una vuelta: recoge lo que toque, analiza y guarda.
  Future<void> cycle({bool force = false, bool full = false}) async {
    if (_running) return;
    _running = true;
    try {
      await _cycle(force: force, full: full).timeout(maxCycle);
    } on TimeoutException {
      _stuck++;
    } finally {
      _running = false;
    }
  }

  Future<void> _cycle({required bool force, required bool full}) async {
    final now = _ctx.now();
    final due = [
      for (final c in collectors)
        if ((force && (full || !c.heavy)) || !_due(c).isAfter(now))
          if (!_saving || c.speed == Speed.fast || force) c,
    ];
    // Primero lo que da noticias; lo lento o pesado, al final.
    final order = {for (final (i, c) in due.indexed) c: i};
    due.sort((a, b) {
      final h = (a.heavy ? 1 : 0).compareTo(b.heavy ? 1 : 0);
      if (h != 0) return h;
      final s = a.speed.index.compareTo(b.speed.index);
      return s != 0 ? s : order[a]!.compareTo(order[b]!);
    });
    final k = due.isEmpty ? const <String, String>{} : await keys.read();
    final fresh = <Observation>[];
    final sw = Stopwatch()..start();
    var shown = false;
    for (var i = 0; i < due.length; i += parallel) {
      final batch = due.sublist(i, min(i + parallel, due.length));
      final got = await Future.wait([for (final c in batch) _collect(c, now, k)]);
      for (final g in got) {
        fresh.addAll(store.add(g));
      }
      // Cómo van las fuentes, a medida que responden (no al final de todo).
      _publishHealth();
      // Lo que ya ha llegado se analiza y se enseña cada poco: con mala red la
      // vuelta entera tarda minutos, y antes no salía nada hasta el final (o
      // nunca, si pasaba de [maxCycle]).
      final patience = shown ? partialEvery : firstPartial;
      if (fresh.isNotEmpty && sw.elapsed >= patience && i + parallel < due.length) {
        shown = true;
        sw.reset();
        final part = [...fresh];
        fresh.clear();
        // Se enseña tal cual y se traduce por detrás: la traducción entra en
        // la pantalla en cuanto está, sin retrasar la noticia.
        await _analyze(part, full: false);
        translate?.afterCycle();
        await save();
      }
    }
    final ready = translate == null ? fresh : await translate!.fresh(fresh);
    await _analyze(ready, full: full);
    store.prune(now);
    _publishHealth();
    translate?.afterCycle();
    if (_saved == null || now.difference(_saved!) >= saveEvery) {
      await save();
    }
  }

  Future<List<Observation>> _collect(Collector c, DateTime now, Map<String, String> k) async {
    final prev = store.health[c.id];
    try {
      final got = await c
          .collect(CollectContext(net: net, now: now, store: store, home: home, keys: k))
          .timeout(collectTimeout);
      final day = now.subtract(const Duration(hours: 24));
      store.health[c.id] = SourceHealth(
        sourceId: c.id,
        lastOk: now,
        lastTry: now,
        failures: 0,
        observations24h: got.where((o) => o.at.isAfter(day)).length,
      );
      return got;
    } catch (e) {
      store.health[c.id] = SourceHealth(
        sourceId: c.id,
        lastOk: prev?.lastOk,
        lastTry: now,
        lastError: e is TimeoutException ? 'Tiempo agotado' : '$e',
        failures: (prev?.failures ?? 0) + 1,
        observations24h: prev?.observations24h ?? 0,
      );
      return const [];
    }
  }

  Future<void> _analyze(List<Observation> fresh, {required bool full}) async {
    final run = WatchRun(
      now: _ctx.now(),
      store: store,
      home: home,
      board: _ctx.blackboard,
      publish: _ctx.bus.publish,
      alert: (a) => desk.propose(a),
      fresh: fresh,
      full: full,
    );
    for (final p in parts) {
      try {
        await p.analyze(run);
      } catch (_) {
        // Una parte que falla no tumba a las demás.
      }
    }
  }

  void _publishHealth() => _ctx.bus.publish(
    SourceHealthReport(
      source: id,
      at: _ctx.now(),
      sources: [for (final c in collectors) ...c.sources],
      health: Map.of(store.health),
      notes: {for (final e in SourceRoutes.read(store).entries) e.key: e.value.describe()},
    ),
  );

  Future<void> save() async {
    try {
      translate?.persist();
      await disk.write(store.encode());
      _saved = _ctx.now();
    } catch (_) {}
  }

  @override
  Future<void> stop() async {
    _timer?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    for (final l in parts.whereType<WatchListener>()) {
      await l.detach();
    }
    await save();
    await translate?.stop();
  }
}
