import 'dart:async';

import '../../core/events.dart';
import '../../core/geo.dart';
import '../../core/module.dart';
import 'anomaly.dart';
import 'codec.dart';
import 'delta.dart';
import 'fetcher.dart';
import 'sources.dart';
import 'store.dart';

/// Vigía mundial (OSINT): revisa fuentes abiertas de todo el mundo, detecta
/// lo que cambia y avisa antes de que llegue a las noticias.
///
/// Piezas (cada una en su archivo, cambiables sin tocar las demás):
///  - Registro de fuentes ([IntelSource], `sources.dart`): qué se consulta,
///    con qué licencia y a qué ritmo.
///  - Lectura y normalización (`feeds.dart`): JSON de cada API → modelo
///    común de `core/intel.dart`.
///  - Motor de cambios e índice (`delta.dart`, idea de Crucix y World Monitor).
///  - Memoria sin conexión (`codec.dart`) e historia (`store.dart`).
///
/// Publica [WorldSnapshot] tras cada vuelta y [Alert] para lo importante:
/// el módulo de segundo plano lo convierte en notificación y la malla
/// reenvía los rojos al grupo.
class OsintModule implements SurvivalModule {
  OsintModule({
    JsonFetcher? fetcher,
    WorldStore? store,
    IntelStore? history,
    List<IntelSource>? sources,
    Duration gdeltGap = const Duration(seconds: 6),
    this.autoSchedule = true,
  }) : _fetcher = fetcher ?? HttpJsonFetcher(),
       _store = store ?? PrefsWorldStore(),
       _history = history ?? FileIntelStore.app(),
       sources = sources ?? defaultSources(gdeltGap: gdeltGap);

  final JsonFetcher _fetcher;
  final WorldStore _store;
  final IntelStore _history;

  /// Registro de fuentes, en el orden en que se enseñan.
  final List<IntelSource> sources;

  /// false en tests: las vueltas se lanzan a mano con [sweep].
  final bool autoSchedule;

  /// Ritmo del reloj: cada vuelta solo consulta las fuentes que tocan.
  static const patrolEvery = Duration(minutes: 15);
  static const saverEvery = Duration(hours: 1);
  static const retryEvery = Duration(minutes: 5);

  /// En modo Ahorro cada fuente se consulta 4 veces menos.
  static const saverFactor = 4;

  /// Cuánta historia se guarda (más de un año, para comparar con el mismo
  /// mes del año anterior).
  static const keepHistory = Duration(days: 400);

  /// Más avisos en una sola vuelta se resumen en uno.
  static const maxAlertsPerSweep = 3;

  ModuleContext? _ctx;
  Timer? _timer;
  bool _busy = false;
  bool _stopped = false;
  bool _offline = false;
  DateTime? _lastPrune;
  WorldMemory _mem = const WorldMemory();
  final _lastOk = <String, DateTime>{};
  final _status = <String, WorldFeedStatus>{};

  /// Línea base de cada indicador vigilado y su indicio, si se sale de lo normal.
  final _baselines = <String, WorldBaseline>{};
  final _signals = <String, WorldItem>{};
  final _subs = <StreamSubscription<dynamic>>[];

  @override
  String get id => 'osint';
  @override
  String get name => 'Vigía mundial';
  @override
  String get description => 'Desastres, clima espacial y tensión en todo el mundo, con aviso de lo nuevo.';
  @override
  EnergyCost get energyCost => EnergyCost.low;

  @override
  Future<Availability> checkAvailability() async => const Availability.ok();

  @override
  Future<void> start(ModuleContext ctx) async {
    _ctx = ctx;
    _stopped = false;
    try {
      _mem = WorldCodec.decode(await _store.read()) ?? const WorldMemory();
    } catch (_) {
      _mem = const WorldMemory();
    }
    for (final f in _mem.feeds) {
      _status[f.id] = f;
    }
    // Lo último guardado, al momento: sirve aunque no haya red.
    final cached = _mem.snapshot(ctx.now(), feeds: _feeds());
    if (cached != null) ctx.bus.publish(cached);

    _subs
      ..add(ctx.bus.on<WorldRefresh>().listen((_) => unawaited(sweep(force: true))))
      ..add(ctx.bus.on<WorldClearHistory>().listen((_) => unawaited(clearHistory())));
    ctx.energyMode.addListener(_onEnergyMode);
    if (autoSchedule) _scheduleIn(Duration.zero);
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    _timer?.cancel();
    _ctx?.energyMode.removeListener(_onEnergyMode);
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
  }

  bool _saver(ModuleContext ctx) => ctx.energyMode.value == EnergyMode.saver;

  Duration _interval(ModuleContext ctx) => _saver(ctx) ? saverEvery : patrolEvery;

  void _onEnergyMode() {
    final ctx = _ctx;
    if (ctx != null && autoSchedule && !_busy && !_stopped) _scheduleIn(_interval(ctx));
  }

  void _scheduleIn(Duration d) {
    _timer?.cancel();
    _timer = Timer(d, () => unawaited(sweep()));
  }

  /// ¿Le toca a esta fuente? Un minuto de margen para que el reloj de
  /// 15 min no se salte por segundos una fuente de 15 min.
  bool _due(IntelSource s, DateTime now, bool saver) {
    final last = _lastOk[s.info.id];
    if (last == null) return true;
    final every = s.info.every * (saver ? saverFactor : 1);
    return now.difference(last) >= every - const Duration(minutes: 1);
  }

  /// Estado de las fuentes en el orden del registro, con su atribución.
  List<WorldFeedStatus> _feeds() => [
    for (final s in sources)
      if (_status[s.info.id] case final st?)
        WorldFeedStatus(
          id: st.id,
          name: s.info.name,
          ok: st.ok,
          count: st.count,
          error: st.error,
          attribution: s.info.attribution,
          layer: s.info.layer,
          checkedAt: st.checkedAt,
        ),
  ];

  /// Una vuelta. Sin [force] solo consulta las fuentes a las que les toca;
  /// con [force] (botón Actualizar), todas.
  Future<void> sweep({bool force = false}) async {
    final ctx = _ctx;
    if (ctx == null || _busy || _stopped) return;
    _busy = true;
    try {
      await _sweep(ctx, force);
    } finally {
      _busy = false;
      if (autoSchedule && !_stopped) _scheduleIn(_offline ? retryEvery : _interval(ctx));
    }
  }

  Future<void> _sweep(ModuleContext ctx, bool force) async {
    final now = ctx.now();
    final saver = _saver(ctx);
    final here = ctx.blackboard.latest<LocationFix>()?.point;
    final country = ctx.blackboard.latest<EmergencyInfo>()?.contact.countryCode;
    final sc = SourceContext(now: now, countryCode: country == null || country.isEmpty ? null : country, here: here);
    final due = [
      for (final s in sources)
        if (s.appliesTo(sc) && (force || _due(s, now, saver))) s,
    ];
    if (due.isEmpty) return;

    final results = <String, SourceResult>{};
    Future<void> run(IntelSource s) async {
      final id = s.info.id;
      try {
        final r = await s.fetch(_fetcher, sc);
        results[id] = r;
        _lastOk[id] = now;
        _status[id] = WorldFeedStatus(
          id: id,
          name: s.info.name,
          ok: r.warning == null,
          count: r.count ?? r.items.length,
          error: r.warning,
          checkedAt: now,
        );
      } catch (e) {
        final before = _status[id];
        _status[id] = before == null
            ? WorldFeedStatus(id: id, name: s.info.name, ok: false, error: FeedError.textOf(e), checkedAt: now)
            : before.withError(FeedError.textOf(e));
      }
    }

    // Todas a la vez: una fuente lenta o caída no frena a las demás.
    await Future.wait(due.map(run));
    if (_stopped) return;

    final feeds = _feeds();
    _offline = results.isEmpty;
    if (_offline) {
      // Sin red: se queda lo guardado, con el estado real de las fuentes.
      final cached = _mem.snapshot(now, feeds: feeds, nextCheckAt: now.add(retryEvery));
      if (cached != null) ctx.bus.publish(cached);
      return;
    }

    // Cada fuente aporta lo nuevo si ha contestado; si no tocaba, ha caído o
    // contestó a medias, sigue valiendo lo último que dio.
    final all = <WorldItem>[];
    for (final s in sources) {
      final r = results[s.info.id];
      if (r != null && !r.keepPreviousItems) {
        all.addAll(r.items);
      } else {
        all.addAll(_mem.items.where((i) => i.feed == s.info.id));
      }
    }
    var headlines = _mem.headlines;
    var pulse = _mem.pulse;
    for (final r in results.values) {
      if (r.headlines case final h?) headlines = h;
      if (r.hasPulse) pulse = r.pulse;
    }

    // Indicadores: primero a la historia, después cada uno frente a su línea
    // base. Un indicador fuera de lo normal es un indicio, no un hecho.
    await _quietly(() => _history.addPoints([for (final r in results.values) ...r.points]));
    for (final s in sources) {
      for (final p in results[s.info.id]?.points ?? const <IndicatorPoint>[]) {
        final ind = s.describe(p.indicatorId);
        if (ind == null || !ind.watch) continue;
        var past = const <IndicatorPoint>[];
        await _quietly(() async => past = await _history.points(ind.id, since: now.subtract(Anomaly.window)));
        final b = Anomaly.evaluate(ind, past, p);
        _baselines[ind.id] = b;
        final signal = Anomaly.signal(ind, b, now);
        if (signal == null) {
          _signals.remove(ind.id);
        } else {
          _signals[ind.id] = signal;
        }
      }
    }
    all.addAll(_signals.values);
    all.addAll(Anomaly.convergence([for (final i in all) if (i.claim == Claim.signal) i], now));

    final located = [
      for (final i in mergeDuplicates(all))
        here != null && i.point != null ? i.copyWith(distanceKm: Geo.distanceM(here, i.point!) / 1000) : i,
    ];

    final delta = WorldDelta.compute(current: located, previous: _mem.items, seen: _mem.seen, now: now);
    final items = [...delta.items]..sort(compareItems);
    final index = WorldIndex.score(items, pulse, now);

    ctx.bus.publish(
      WorldSnapshot(
        source: id,
        at: now,
        items: items,
        feeds: feeds,
        index: index,
        trend: WorldIndex.trend(index, _mem.index),
        checkedAt: now,
        headlines: headlines,
        pulse: pulse,
        calmed: delta.calmed,
        nextCheckAt: now.add(_interval(ctx)),
        baselines: _baselines.values.toList(),
      ),
    );
    _alert(ctx, items.where((i) => delta.alerting.contains(i.id)), now);

    final previous = {for (final i in _mem.items) i.id: i.level};
    _mem = WorldMemory(
      items: items,
      seen: delta.seen,
      index: index,
      headlines: headlines,
      pulse: pulse,
      feeds: feeds,
      checkedAt: now,
    );
    try {
      await _store.write(WorldCodec.encode(_mem));
    } catch (_) {
      /* sin poder guardar, sigue funcionando en memoria */
    }

    // Historia de sucesos: cada uno cuando aparece o cambia de nivel.
    await _quietly(() => _history.addItems([for (final i in items) if (previous[i.id] != i.level) i]));
    final pruned = _lastPrune;
    if (pruned == null || now.difference(pruned) > const Duration(days: 1)) {
      await _quietly(() => _history.prune(now.subtract(keepHistory)));
      _lastPrune = now;
    }
  }

  /// La historia ayuda pero no es imprescindible: sin disco o sin permiso,
  /// el vigía sigue funcionando (y avisando) sin ella.
  static Future<void> _quietly(Future<void> Function() f) async {
    try {
      await f();
    } catch (_) {
      /* sin historia */
    }
  }

  /// Borra la historia y la memoria del vigía, y vuelve a empezar desde una
  /// línea base nueva (sin avisar de lo que ya estaba).
  Future<void> clearHistory() async {
    final ctx = _ctx;
    if (ctx == null) return;
    try {
      await _history.clear();
    } catch (_) {
      /* nada que borrar */
    }
    _mem = const WorldMemory();
    _lastOk.clear();
    _status.clear();
    _baselines.clear();
    _signals.clear();
    try {
      await _store.write(WorldCodec.encode(_mem));
    } catch (_) {
      /* ídem */
    }
    ctx.bus.publish(WorldHistoryCleared(source: id, at: ctx.now()));
    await sweep(force: true);
  }

  /// Notifica lo nuevo o lo que empeora según su prioridad (FLASH = crítica,
  /// PRIORITY = aviso; ROUTINE no notifica).
  void _alert(ModuleContext ctx, Iterable<WorldItem> changed, DateTime now) {
    final hot = [
      for (final i in changed)
        if (WorldTier.of(i) != WorldTier.routine) (i, WorldTier.of(i)),
    ]..sort((a, b) => a.$2 != b.$2 ? a.$2.index - b.$2.index : compareItems(a.$1, b.$1));

    for (final (i, tier) in hot.take(maxAlertsPerSweep)) {
      ctx.bus.publish(
        Alert(
          source: id,
          at: now,
          ruleId: 'world:${i.isNear ? 'near:' : ''}${i.id}',
          level: tier == WorldTier.flash ? AlertLevel.critical : AlertLevel.warning,
          title: alertTitle(i),
          body: [?i.place, if (i.detail.isNotEmpty) i.detail].join(' · '),
        ),
      );
    }
    if (hot.length > maxAlertsPerSweep) {
      final more = hot.length - maxAlertsPerSweep;
      ctx.bus.publish(
        Alert(
          source: id,
          at: now,
          ruleId: 'world:more',
          level: AlertLevel.warning,
          title: more == 1 ? 'Y 1 aviso más en el mundo' : 'Y $more avisos más en el mundo',
          body: 'Ábrelos en la pestaña Mundo.',
        ),
      );
    }
  }

  /// Título del aviso. Una previsión o un indicio lo dicen delante, para no
  /// confundirlos con un hecho.
  static String alertTitle(WorldItem i) {
    final prefix = i.change == WorldChange.escalated ? 'Empeora: ' : '';
    final kind = i.claim == Claim.fact ? '' : '${i.claim.label}: ';
    final near = i.isNear ? ' a ${i.distanceKm!.round()} km de ti' : '';
    return '$prefix$kind${i.title}$near';
  }
}
