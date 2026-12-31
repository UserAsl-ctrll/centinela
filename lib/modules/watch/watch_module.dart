import 'dart:async';
import 'dart:convert';
import 'dart:math';

import '../../core/central.dart';
import '../../core/events.dart';
import '../../core/key_value_store.dart';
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
/// por partes y propone alertas. Con la central al día, parte de lo que ella
/// ya leyó; sin ella, lo lee todo él.
class WatchModule implements SurvivalModule, CentralShare {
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
    this.cycleCap = maxCycle,
    KeyValueStore? marks,
    Translator? translator,
    this.gate,
  }) : _net = net ?? HttpWatchNet(),
       disk = disk ?? MemoryWatchDisk(),
       marks = marks ?? MemoryStore(),
       translate = translator == null ? null : TranslateStep(translator);

  final List<WatchPart> parts;

  /// Lo que se espera antes de la primera vuelta: a que conteste la central.
  final Future<void> Function()? gate;
  final WatchNet _net;

  /// La red, compartiendo lo que ya bajó el sondeo.
  late final SharedNet net = SharedNet(_net, () => _ctx.now());
  final WatchDisk disk;

  /// Las marcas de «ya avisado», aparte del estado grande (que se guarda cada
  /// [saveEvery]): estas van al momento, para que un cierre no repita avisos.
  final KeyValueStore marks;
  static const _marksKey = 'watch.alerted.v1';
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
    onMark: _saveMarks,
    render: translate == null ? null : (t) => _ctx.blackboard.latest<TranslationBook>()?.render(t).text ?? t,
  );
  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _timer;
  bool _running = false;
  DateTime? _saved;

  /// Número de la vuelta en curso. Una vuelta que se pasó de [maxCycle] sigue
  /// viva por detrás (Dart no puede cortarla), pero ya no es la suya: ni
  /// publica, ni avisa, ni guarda encima de la nueva.
  int _gen = 0;

  /// Qué piezas del análisis fallan ahora (van en la salud).
  final _broken = <String, SourceHealth>{};

  List<Collector> get collectors => [for (final p in parts) ...p.collectors];

  @override
  Future<Availability> checkAvailability() async => const Availability.ok();

  @override
  Future<void> start(ModuleContext ctx) async {
    _ctx = ctx;
    try {
      final b = await disk.read();
      if (b != null) store = WatchStore.decode(b);
    } catch (e) {
      _trouble('memoria', e);
    }
    await _loadMarks();
    translate?.start(ctx, () => store);
    translate?.onIdle = save;
    _subs
      ..add(ctx.bus.on<VigilTick>().where((_) => autoStart && _open).listen((_) => unawaited(cycle())))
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
    _subs.add(ctx.bus.on<IntelAlert>().where((a) => a.source == id).listen(_remember));
    vigilant = store.part('vigil') == true;
    if (vigilant) ctx.bus.publish(WatchVigilance(source: id, at: ctx.now(), on: true));
    // Las partes que atienden el bus (pantallas, IA).
    for (final l in parts.whereType<WatchListener>()) {
      l.attach(WatchListenContext(bus: ctx.bus, readStore: () => store, net: net, now: ctx.now));
    }
    // Lo guardado, al momento (sin esperar a la red).
    await _analyze(const [], full: false, gen: _gen);
    _publishHealth();
    if (autoStart) {
      _open = gate == null;
      _timer = Timer.periodic(tick, (_) => unawaited(cycle()));
      unawaited(
        Future<void>.delayed(const Duration(seconds: 2), () async {
          // Android despierta la app nada más abrirla: tampoco ese latido se
          // adelanta a la central.
          await gate?.call();
          _open = true;
          await cycle();
        }),
      );
    }
  }

  /// Ya se puede leer por cuenta propia: la central ha contestado o tarda.
  bool _open = true;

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

  /// El tope que se aplica (más corto en pruebas).
  final Duration cycleCap;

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
    final gen = ++_gen;
    var worked = false;
    try {
      await _cycle(
        force: force,
        full: full,
        gen: gen,
        onWork: () {
          worked = true;
          _ctx.bus.publish(VigilWork(source: id, at: _ctx.now(), busy: true));
        },
      ).timeout(cycleCap);
      _broken.remove('vuelta');
    } on TimeoutException {
      _stuck++;
      _trouble('vuelta', 'La vuelta pasó de ${cycleCap.inMinutes} minutos y se cortó.');
    } finally {
      // La vieja, si sigue viva, deja de contar desde ya.
      if (_gen == gen) _gen++;
      _running = false;
      // Lo de la central que llegó con la vuelta ya acabando.
      if (_arrived.isNotEmpty) {
        _running = true;
        try {
          await _takeArrived(++_gen);
        } finally {
          _running = false;
        }
      }
      if (worked) _ctx.bus.publish(VigilWork(source: id, at: _ctx.now(), busy: false));
    }
  }

  Future<void> _cycle({
    required bool force,
    required bool full,
    required int gen,
    required void Function() onWork,
  }) async {
    final now = _ctx.now();
    final due = [
      for (final c in collectors)
        if (c is SelfTimed ? force || c.isDue(store, now, saving: _saving) : (force && (full || !c.heavy)) || !_due(c).isAfter(now))
          if (c is SelfTimed || !_saving || c.speed == Speed.fast || force)
            // Lo que la central acaba de leer bien no se vuelve a pedir.
            if (force || !(store.covered[c.id]?.isAfter(now) ?? false)) c,
    ];
    // Primero lo que da noticias; lo lento o pesado, al final.
    final order = {for (final (i, c) in due.indexed) c: i};
    // El sondeo de primera fila, delante; el del resto, detrás de lo rápido.
    int turn(Collector c) => c is SelfTimed && c.first ? 0 : 1;
    due.sort((a, b) {
      final t = turn(a).compareTo(turn(b));
      if (t != 0) return t;
      final h = (a.heavy ? 1 : 0).compareTo(b.heavy ? 1 : 0);
      if (h != 0) return h;
      final s = a.speed.index.compareTo(b.speed.index);
      return s != 0 ? s : order[a]!.compareTo(order[b]!);
    });
    if (due.isNotEmpty) onWork();
    final before = {for (final c in due) c.id: store.health[c.id]?.failures ?? 0};
    final k = due.isEmpty ? const <String, String>{} : await keys.read();
    final fresh = <Observation>[];
    final sw = Stopwatch()..start();
    var shown = false;
    for (var i = 0; i < due.length;) {
      // La primera fila va sola: lo que traiga se enseña sin esperar a nadie.
      final head = i == 0 && turn(due.first) == 0;
      final batch = due.sublist(i, head ? 1 : min(i + parallel, due.length));
      final got = await Future.wait([for (final c in batch) _collect(c, now, k, gen, force: force)]);
      i += batch.length;
      if (gen != _gen) return;
      for (final g in got) {
        fresh.addAll(store.add(g));
      }
      // Entre tanda y tanda entra lo de la central, y lo que ella acaba de
      // leer ya no se pide.
      if (_arrived.isNotEmpty) {
        await _takeArrived(gen);
        if (gen != _gen) return;
        if (!force) {
          final left = [
            for (final c in due.sublist(i))
              if ((c is! SelfTimed || c.isDue(store, now, saving: _saving)) && !(store.covered[c.id]?.isAfter(now) ?? false)) c,
          ];
          due
            ..removeRange(i, due.length)
            ..addAll(left);
        }
      }
      // Cómo van las fuentes, a medida que responden (no al final de todo).
      _publishHealth();
      // Lo que ya ha llegado se analiza y se enseña cada poco: con mala red la
      // vuelta entera tarda minutos, y antes no salía nada hasta el final (o
      // nunca, si pasaba de [maxCycle]).
      final patience = shown ? partialEvery : firstPartial;
      if (fresh.isNotEmpty && (head || sw.elapsed >= patience) && i < due.length) {
        shown = true;
        sw.reset();
        final part = [...fresh];
        fresh.clear();
        // Se enseña tal cual y se traduce por detrás: la traducción entra en
        // la pantalla en cuanto está, sin retrasar la noticia.
        await _analyze(part, full: false, gen: gen);
        if (gen != _gen) return;
        translate?.afterCycle();
        await save();
        if (gen != _gen) return;
      }
    }
    final ready = translate == null ? fresh : await translate!.fresh(fresh);
    if (gen != _gen) return;
    await _analyze(ready, full: full, gen: gen);
    if (gen != _gen) return;
    _forgiveOffline(due, before);
    store.prune(now);
    _publishHealth();
    translate?.afterCycle();
    if (_saved == null || now.difference(_saved!) >= saveEvery) {
      await save();
    }
  }

  /// Si en una vuelta no contesta nadie, lo que falta es internet: que las
  /// fuentes no carguen con la culpa. Antes, tras unas horas sin red, cada una
  /// esperaba hasta un día entero para volver a probar.
  void _forgiveOffline(List<Collector> due, Map<String, int> before) {
    if (due.length < 3 || due.any((c) => (store.health[c.id]?.failures ?? 0) == 0)) return;
    for (final c in due) {
      final h = store.health[c.id];
      if (h == null) continue;
      store.health[c.id] = SourceHealth(
        sourceId: h.sourceId,
        lastOk: h.lastOk,
        lastTry: h.lastTry,
        lastError: h.lastError,
        failures: min(before[c.id] ?? 0, 1),
        observations24h: h.observations24h,
        every: h.every,
      );
    }
  }

  Future<List<Observation>> _collect(Collector c, DateTime now, Map<String, String> k, int gen, {bool force = false}) async {
    final prev = store.health[c.id];
    try {
      final got = await c
          .collect(
            CollectContext(
              net: net,
              now: now,
              store: store,
              home: home,
              keys: k,
              saving: _saving,
              vigilant: vigilant,
              force: force,
            ),
          )
          .timeout(collectTimeout);
      if (gen != _gen) return const [];
      final day = now.subtract(const Duration(hours: 24));
      store.health[c.id] = SourceHealth(
        sourceId: c.id,
        lastOk: now,
        lastTry: now,
        failures: 0,
        observations24h: got.where((o) => o.at.isAfter(day)).length,
        every: c.speed.every,
      );
      return got;
    } catch (e) {
      if (gen != _gen) return const [];
      store.health[c.id] = SourceHealth(
        sourceId: c.id,
        lastOk: prev?.lastOk,
        lastTry: now,
        lastError: e is TimeoutException ? 'Tiempo agotado' : '$e',
        failures: (prev?.failures ?? 0) + 1,
        observations24h: prev?.observations24h ?? 0,
        every: c.speed.every,
      );
      return const [];
    }
  }

  /// Apunta que una pieza falla, para que se vea en la salud.
  void _trouble(String part, Object error) {
    final prev = _broken[part];
    _broken[part] = SourceHealth(
      sourceId: part,
      lastTry: _ctx.now(),
      lastOk: prev?.lastOk,
      lastError: '$error',
      failures: (prev?.failures ?? 0) + 1,
    );
  }

  Future<void> _analyze(List<Observation> fresh, {required bool full, required int gen}) async {
    final run = WatchRun(
      now: _ctx.now(),
      store: store,
      home: home,
      board: _ctx.blackboard,
      // Una vuelta caducada puede seguir calculando, pero no hablar.
      publish: (e) {
        if (gen == _gen) _ctx.bus.publish(e);
      },
      alert: (a) {
        if (gen == _gen) desk.propose(a);
      },
      fresh: fresh,
      full: full,
    );
    for (final p in parts) {
      if (gen != _gen) return;
      try {
        await p.analyze(run);
        _broken.remove(p.id);
      } catch (e) {
        // Una parte que falla no tumba a las demás, pero deja rastro.
        _trouble(p.id, e);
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
      parts: Map.of(_broken),
    ),
  );

  Future<void> save() async {
    try {
      translate?.persist();
      await disk.write(store.encode());
      _saved = _ctx.now();
      _broken.remove('guardar');
    } catch (e) {
      _trouble('guardar', e);
    }
  }

  // ── La central ───────────────────────────────────────────────────────

  static const _recentPart = 'recientes';
  static const _recentFor = Duration(hours: 30);

  /// Lo que se ha avisado hace poco, para repartirlo.
  void _remember(IntelAlert a) {
    final cut = _ctx.now().subtract(_recentFor);
    store.setPart(_recentPart, [
      for (final x in (store.part(_recentPart) as List? ?? const []))
        if (x is Map && x['k'] != a.key && (DateTime.tryParse('${x['at']}')?.isAfter(cut) ?? false)) x,
      AlertDesk.toJson(a),
    ]);
  }

  @override
  String get centralKey => id;

  @override
  Object? centralExport(DateTime now, {required bool memory}) => {
    ...store.toCentral(now, memory: memory),
    if (!memory) ...{
      'alertas': store.part(_recentPart) ?? const [],
      'es': translate?.share(now) ?? const [],
    },
  };

  /// Lo que ha llegado de la central con una vuelta en marcha.
  final _arrived = <({Map<Object?, Object?> json, DateTime made, bool memory, Completer<void> done})>[];

  /// Con una vuelta en marcha espera su turno: entra entre tanda y tanda (el
  /// almacén no se toca a medias), sin esperar a que acabe.
  @override
  Future<void> centralImport(Object? json, DateTime made, {required bool memory}) async {
    if (json is! Map) return;
    if (_running) {
      final done = Completer<void>();
      _arrived.add((json: json, made: made, memory: memory, done: done));
      return done.future;
    }
    _running = true;
    try {
      await _adopt(json, made, memory: memory, gen: ++_gen);
    } finally {
      _running = false;
    }
  }

  Future<void> _takeArrived(int gen) async {
    while (_arrived.isNotEmpty) {
      final x = _arrived.removeAt(0);
      try {
        await _adopt(x.json, x.made, memory: x.memory, gen: gen);
      } catch (e) {
        _trouble('central', e);
      } finally {
        x.done.complete();
      }
    }
  }

  Future<void> _adopt(Map<Object?, Object?> json, DateTime made, {required bool memory, required int gen}) async {
    final virgin = store.alerted.isEmpty;
    store.addCentral(json, made);
    if (memory) return;
    translate?.adopt(json['es']);
    translate?.fill(store);
    for (final p in parts.whereType<WatchReload>()) {
      p.reload();
    }
    await _analyze(const [], full: false, gen: gen);
    _publishHealth();
    // Lo que avisó la central pasa por el mostrador de este móvil, que es
    // quien decide si suena. Recién instalada, lo de ayer no se repite.
    final now = _ctx.now();
    final old = virgin ? const Duration(hours: 2) : const Duration(hours: 24);
    for (final x in (json['alertas'] as List? ?? const [])) {
      final a = AlertDesk.fromJson(x);
      if (a != null && now.difference(a.at) < old) desk.propose(a);
    }
    await save();
  }

  /// Rehace los tableros con lo que hay (p. ej. recién traducido).
  Future<void> reanalyze() async {
    if (_running) return;
    _running = true;
    final gen = ++_gen;
    try {
      for (final p in parts.whereType<WatchReload>()) {
        p.reload();
      }
      await _analyze(const [], full: false, gen: gen);
    } finally {
      _running = false;
    }
  }

  /// Escrituras en fila: la última marca es la que queda.
  Future<void> _marking = Future.value();

  void _saveMarks() {
    final json = jsonEncode({
      for (final e in store.alerted.entries) e.key: {'l': e.value.level, 'at': e.value.at.toIso8601String()},
    });
    _marking = _marking.then((_) async {
      // Primero que el mostrador lo reciba y lo guarde: si la app se cierra
      // justo aquí, es mejor repetir (él quita repetidos) que perder.
      await Future<void>.delayed(Duration.zero);
      try {
        await marks.write(_marksKey, json).timeout(const Duration(seconds: 5));
      } catch (e) {
        _trouble('marcas de avisos', e);
      }
    });
  }

  Future<void> _loadMarks() async {
    try {
      final raw = await marks.read(_marksKey).timeout(const Duration(seconds: 5));
      if (raw == null) return;
      for (final e in (jsonDecode(raw) as Map<String, dynamic>).entries) {
        final at = DateTime.tryParse('${(e.value as Map)['at']}');
        final level = ((e.value as Map)['l'] as num?)?.toInt() ?? 0;
        if (at == null || (store.alerted[e.key]?.level ?? -1) >= level) continue;
        store.alerted[e.key] = (level: level, at: at);
      }
    } catch (e) {
      _trouble('marcas de avisos', e);
    }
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
    await _marking;
    await translate?.stop();
  }
}
