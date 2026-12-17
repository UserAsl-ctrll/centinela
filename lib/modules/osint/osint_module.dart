import 'dart:async';

import '../../core/events.dart';
import '../../core/geo.dart';
import '../../core/module.dart';
import 'codec.dart';
import 'delta.dart';
import 'feeds.dart';
import 'fetcher.dart';

/// Vigía mundial (OSINT): revisa fuentes abiertas de todo el mundo cada
/// poco, detecta lo que cambia y avisa antes de que llegue a las noticias.
///
/// Ideas tomadas de los mejores proyectos OSINT abiertos:
///  - Crucix: vueltas periódicas a todas las fuentes en paralelo, motor de
///    cambios entre vueltas y avisos FLASH / PRIORITY / ROUTINE.
///  - World Monitor: un índice único y explicable del estado del mundo.
///  - FOSS Warn / KDE Public Alerts: guardar lo último para verlo sin red.
///
/// Publica [WorldSnapshot] tras cada vuelta y [Alert] para lo importante:
/// el módulo de segundo plano lo convierte en notificación y la malla lo
/// reenvía al grupo si es rojo (útil si los demás no tienen cobertura).
class OsintModule implements SurvivalModule {
  OsintModule({
    JsonFetcher? fetcher,
    WorldStore? store,
    this.gdeltGap = const Duration(seconds: 6),
    this.autoSchedule = true,
  }) : _fetcher = fetcher ?? HttpJsonFetcher(),
       _store = store ?? PrefsWorldStore();

  final JsonFetcher _fetcher;
  final WorldStore _store;

  /// GDELT pide 5 s entre llamadas.
  final Duration gdeltGap;

  /// false en tests: las vueltas se lanzan a mano con [sweep].
  final bool autoSchedule;

  static const patrolEvery = Duration(minutes: 15);
  static const saverEvery = Duration(hours: 1);
  static const retryEvery = Duration(minutes: 5);

  /// Más avisos en una sola vuelta se resumen en uno.
  static const maxAlertsPerSweep = 3;

  static const feedNames = {
    'gdacs': 'GDACS · ONU y UE',
    'usgs': 'USGS · terremotos',
    'eonet': 'NASA EONET · satélite',
    'swpc': 'NOAA · clima espacial',
    'gdelt': 'GDELT · prensa mundial',
  };

  ModuleContext? _ctx;
  Timer? _timer;
  bool _busy = false;
  bool _stopped = false;
  bool _offline = false;
  WorldMemory _mem = const WorldMemory();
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
    // Lo último guardado, al momento: sirve aunque no haya red.
    final cached = _mem.snapshot(ctx.now());
    if (cached != null) ctx.bus.publish(cached);

    _subs.add(ctx.bus.on<WorldRefresh>().listen((_) => unawaited(sweep())));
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

  Duration _interval(ModuleContext ctx) => ctx.energyMode.value == EnergyMode.saver ? saverEvery : patrolEvery;

  void _onEnergyMode() {
    final ctx = _ctx;
    if (ctx != null && autoSchedule && !_busy && !_stopped) _scheduleIn(_interval(ctx));
  }

  void _scheduleIn(Duration d) {
    _timer?.cancel();
    _timer = Timer(d, () => unawaited(sweep()));
  }

  /// Una vuelta completa a todas las fuentes. Pública para tests y para el
  /// botón "Actualizar".
  Future<void> sweep() async {
    final ctx = _ctx;
    if (ctx == null || _busy || _stopped) return;
    _busy = true;
    try {
      await _sweep(ctx);
    } finally {
      _busy = false;
      if (autoSchedule && !_stopped) _scheduleIn(_offline ? retryEvery : _interval(ctx));
    }
  }

  Future<void> _sweep(ModuleContext ctx) async {
    final now = ctx.now();
    final status = <String, WorldFeedStatus>{};
    final byFeed = <String, List<WorldItem>>{};

    Future<void> run(String id, Uri uri, List<WorldItem> Function(Object?) parse) async {
      try {
        final items = parse(await _fetcher.get(uri));
        byFeed[id] = items;
        status[id] = WorldFeedStatus(id: id, name: feedNames[id]!, ok: true, count: items.length);
      } catch (e) {
        status[id] = WorldFeedStatus(id: id, name: feedNames[id]!, ok: false, error: _errorText(e));
      }
    }

    // Todas a la vez: una fuente lenta o caída no frena a las demás.
    await Future.wait([
      run('gdacs', Feeds.gdacsUri(now), Feeds.parseGdacs),
      run('usgs', Feeds.usgsUri, Feeds.parseUsgs),
      run('eonet', Feeds.eonetUri, Feeds.parseEonet),
      run('swpc', Feeds.swpcUri, (j) => Feeds.parseSwpc(j, now)),
    ]);

    // GDELT: dos llamadas separadas (límite de la API).
    var headlines = _mem.headlines;
    var pulse = _mem.pulse;
    String? gdeltError;
    try {
      headlines = Feeds.parseGdeltHeadlines(await _fetcher.get(Feeds.gdeltHeadlinesUri())).take(15).toList();
    } catch (e) {
      gdeltError = _errorText(e);
    }
    if (gdeltGap > Duration.zero) await Future<void>.delayed(gdeltGap);
    try {
      pulse = Feeds.pulseOf(Feeds.parseGdeltVolume(await _fetcher.get(Feeds.gdeltVolumeUri())));
    } catch (e) {
      gdeltError ??= _errorText(e);
    }
    status['gdelt'] = WorldFeedStatus(
      id: 'gdelt',
      name: feedNames['gdelt']!,
      ok: gdeltError == null,
      count: headlines.length,
      error: gdeltError,
    );
    if (Feeds.pulseItem(pulse, now) case final p?) byFeed['gdelt'] = [p];

    if (_stopped) return;
    final feeds = [for (final id in feedNames.keys) ?status[id]];
    _offline = feeds.every((f) => !f.ok);
    if (_offline) {
      // Sin red: se queda lo guardado, con el estado real de las fuentes.
      final cached = _mem.snapshot(now, feeds: feeds, nextCheckAt: now.add(retryEvery));
      if (cached != null) ctx.bus.publish(cached);
      return;
    }

    // Una fuente caída no borra lo que ya se sabía de ella.
    for (final f in feeds.where((f) => !f.ok)) {
      byFeed[f.id] = [for (final i in _mem.items) if (i.feed == f.id) i];
    }

    final here = ctx.blackboard.latest<LocationFix>()?.point;
    final merged = mergeDuplicates([for (final list in byFeed.values) ...list]);
    final located = [
      for (final i in merged)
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
      ),
    );
    _alert(ctx, items.where((i) => delta.alerting.contains(i.id)), now);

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

  static String alertTitle(WorldItem i) {
    final prefix = i.change == WorldChange.escalated ? 'Empeora: ' : '';
    final near = i.isNear ? ' a ${i.distanceKm!.round()} km de ti' : '';
    return '$prefix${i.title}$near';
  }

  static String _errorText(Object e) => e is FeedError ? e.message : 'Formato inesperado';
}
