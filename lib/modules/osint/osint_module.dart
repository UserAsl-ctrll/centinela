import 'dart:async';

import '../../core/events.dart';
import '../../core/geo.dart';
import '../../core/module.dart';
import 'codec.dart';
import 'delta.dart';
import 'feeds.dart';
import 'fetcher.dart';
import 'regional.dart';

/// Vigía mundial (OSINT): revisa fuentes abiertas de todo el mundo cada
/// poco, detecta lo que cambia y avisa antes de que llegue a las noticias.
///
/// Ideas tomadas de los mejores proyectos OSINT abiertos:
///  - Crucix: vueltas periódicas a todas las fuentes en paralelo, motor de
///    cambios entre vueltas y avisos FLASH / PRIORITY / ROUTINE.
///  - World Monitor: un índice único y explicable del estado del mundo.
///  - FOSS Warn / KDE Public Alerts: guardar lo último para verlo sin red.
///
/// Además mira lo regional alrededor de tu posición (avisos oficiales de tu
/// zona, terremotos cercanos y fuegos vistos por satélite): lo que te puede
/// afectar a ti. Ver [Regional].
///
/// Publica [WorldSnapshot] tras cada vuelta y [Alert] para lo importante:
/// el módulo de segundo plano lo convierte en notificación y la malla lo
/// reenvía al grupo si es rojo (útil si los demás no tienen cobertura).
class OsintModule implements SurvivalModule {
  OsintModule({
    JsonFetcher? fetcher,
    WorldStore? store,
    this.gdeltGap = const Duration(seconds: 6),
    this.retryWait = const Duration(seconds: 8),
    this.moveDelay = const Duration(seconds: 3),
    this.autoSchedule = true,
  }) : _fetcher = fetcher ?? HttpJsonFetcher(),
       _store = store ?? PrefsWorldStore();

  final JsonFetcher _fetcher;
  final WorldStore _store;

  /// GDELT pide 5 s entre llamadas.
  final Duration gdeltGap;

  /// Espera antes del segundo intento en fuentes que fallan a ratos (GDELT
  /// contesta 429 si hay mucha gente, EONET a veces no responde).
  final Duration retryWait;

  /// Espera tras la primera posición (o tras moverte lejos) antes de la
  /// vuelta: el GPS suele afinar en esos segundos.
  final Duration moveDelay;

  /// false en tests: las vueltas se lanzan a mano con [sweep].
  final bool autoSchedule;

  static const patrolEvery = Duration(minutes: 15);
  static const saverEvery = Duration(hours: 1);
  static const retryEvery = Duration(minutes: 5);

  /// El satélite pasa pocas veces al día: basta con bajar sus datos cada hora.
  static const firesEvery = Duration(hours: 1);

  /// Moverse más que esto lanza una vuelta para ver lo regional del sitio nuevo.
  static const movedKm = 25.0;

  /// Avisos oficiales nuevos que se bajan por vuelta como mucho.
  static const maxCapPerSweep = 40;

  /// Más avisos en una sola vuelta se resumen en uno.
  static const maxAlertsPerSweep = 3;

  static const feedNames = {
    'gdacs': 'GDACS · ONU y UE',
    'usgs': 'USGS · terremotos',
    'eonet': 'NASA EONET · satélite',
    'swpc': 'NOAA · clima espacial',
    'gdelt': 'GDELT · prensa mundial',
    'cap': 'Avisos oficiales de tu zona',
    'emsc': 'EMSC · terremotos cerca',
    'firms': 'NASA FIRMS · fuegos cerca',
  };

  ModuleContext? _ctx;
  Timer? _timer;
  bool _busy = false;
  bool _stopped = false;
  bool _offline = false;
  WorldMemory _mem = const WorldMemory();
  bool _moveQueued = false;
  bool _again = false;

  /// Avisos ya leídos (por id): solo se baja cada uno una vez. Null = no es
  /// un aviso real en vigor (prueba, cancelación).
  final _caps = <String, CapAlert?>{};
  String? _firesCsv;
  Uri? _firesUri;
  DateTime? _firesAt;
  final _subs = <StreamSubscription<dynamic>>[];

  @override
  String get id => 'osint';
  @override
  String get name => 'Vigía mundial';
  @override
  String get description => 'Lo que pasa en el mundo y lo que te afecta a ti: avisos oficiales de tu zona.';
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

    _subs
      ..add(ctx.bus.on<WorldRefresh>().listen((_) => unawaited(sweep())))
      ..add(ctx.bus.on<LocationFix>().listen(_onFix));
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

  /// Primera posición, o te has movido lejos: vuelta pronto para ver lo
  /// regional de donde estás (sin esperar a la siguiente patrulla).
  void _onFix(LocationFix f) {
    final before = _mem.place;
    if (before != null && Geo.distanceM(before, f.point) < movedKm * 1000) return;
    if (!autoSchedule || _stopped || _moveQueued) return;
    _moveQueued = true;
    if (_busy) {
      _again = true;
    } else {
      _scheduleIn(moveDelay);
    }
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
    _moveQueued = false;
    try {
      await _sweep(ctx);
    } finally {
      _busy = false;
      if (autoSchedule && !_stopped) {
        _scheduleIn(
          _again
              ? moveDelay
              : _offline
              ? retryEvery
              : _interval(ctx),
        );
      }
      _again = false;
    }
  }

  Future<void> _sweep(ModuleContext ctx) async {
    final now = ctx.now();
    final status = <String, WorldFeedStatus>{};
    final byFeed = <String, List<WorldItem>>{};

    Future<void> run(String id, Uri uri, List<WorldItem> Function(Object?) parse, {bool retry = false}) async {
      try {
        final items = parse(await (retry ? _getRetry(uri) : _fetcher.get(uri)));
        byFeed[id] = items;
        status[id] = WorldFeedStatus(id: id, name: feedNames[id]!, ok: true, count: items.length);
      } catch (e) {
        status[id] = WorldFeedStatus(id: id, name: feedNames[id]!, ok: false, error: _errorText(e));
      }
    }

    // GDELT es lento (10–15 s por llamada y pide pausas): va por su lado y
    // se añade al final; lo demás se publica en cuanto llega.
    final gdelt = _gdelt();
    final here = ctx.blackboard.latest<LocationFix>()?.point ?? _mem.place;

    // Todas a la vez: una fuente lenta o caída no frena a las demás.
    await Future.wait([
      run('gdacs', Feeds.gdacsUri(now), Feeds.parseGdacs),
      run('usgs', Feeds.usgsUri, Feeds.parseUsgs),
      run('eonet', Feeds.eonetUri, Feeds.parseEonet, retry: true),
      run('swpc', Feeds.swpcUri, (j) => Feeds.parseSwpc(j, now)),
      if (here != null) _regional(here, now, status, byFeed, run),
    ]);
    if (_stopped) return;

    final prevIndex = _mem.index;
    final firstRun = _mem.seen.isEmpty;
    var calmed = 0;
    final fast = [
      for (final id in feedNames.keys)
        if (id != 'gdelt') ?status[id],
    ];
    if (fast.any((f) => f.ok)) {
      // Primera foto: con lo último que se supo de GDELT.
      final lastGdelt = _mem.feeds.where((f) => f.id == 'gdelt').firstOrNull;
      calmed = await _publish(
        ctx,
        now,
        here,
        {...byFeed, 'gdelt': _keep('gdelt')},
        [...fast, ?lastGdelt],
        _mem.headlines,
        _mem.pulse,
        prevIndex: prevIndex,
        firstRun: firstRun,
      );
    }

    final (headlines, pulse, gdeltStatus) = await gdelt;
    if (_stopped) return;
    status['gdelt'] = gdeltStatus;
    final feeds = [for (final id in feedNames.keys) ?status[id]];
    _offline = feeds.every((f) => !f.ok);
    if (_offline) {
      // Sin red: se queda lo guardado, con el estado real de las fuentes.
      final cached = _mem.snapshot(now, feeds: feeds, nextCheckAt: now.add(retryEvery));
      if (cached != null) ctx.bus.publish(cached);
      return;
    }
    byFeed['gdelt'] = [?Feeds.pulseItem(pulse, now)];
    await _publish(
      ctx,
      now,
      here,
      byFeed,
      feeds,
      headlines,
      pulse,
      prevIndex: prevIndex,
      calmedBefore: calmed,
      firstRun: firstRun,
    );
  }

  /// Titulares y pulso de prensa: dos llamadas separadas (límite de la API).
  /// Si una falla vale la otra; la fuente solo sale caída si fallan las dos.
  Future<(List<WorldHeadline>, WorldPulse?, WorldFeedStatus)> _gdelt() async {
    var headlines = _mem.headlines;
    var pulse = _mem.pulse;
    final errors = <String>[];
    try {
      headlines = Feeds.parseGdeltHeadlines(await _getRetry(Feeds.gdeltHeadlinesUri())).take(15).toList();
    } catch (e) {
      errors.add(_errorText(e));
    }
    if (gdeltGap > Duration.zero) await Future<void>.delayed(gdeltGap);
    try {
      pulse = Feeds.pulseOf(Feeds.parseGdeltVolume(await _getRetry(Feeds.gdeltVolumeUri())));
    } catch (e) {
      errors.add(_errorText(e));
    }
    final status = WorldFeedStatus(
      id: 'gdelt',
      name: feedNames['gdelt']!,
      ok: errors.length < 2,
      count: headlines.length,
      error: errors.firstOrNull,
    );
    return (headlines, pulse, status);
  }

  /// Lo último que se supo de una fuente (para cuando falla).
  List<WorldItem> _keep(String feed) => [
    for (final i in _mem.items)
      if (i.feed == feed) i,
  ];

  /// Calcula los cambios, publica la foto, avisa y guarda. Devuelve cuántos
  /// sucesos se han calmado.
  Future<int> _publish(
    ModuleContext ctx,
    DateTime now,
    GeoPoint? here,
    Map<String, List<WorldItem>> byFeed,
    List<WorldFeedStatus> feeds,
    List<WorldHeadline> headlines,
    WorldPulse? pulse, {
    required int? prevIndex,
    required bool firstRun,
    int calmedBefore = 0,
  }) async {
    // Una fuente caída no borra lo que ya se sabía de ella.
    final all = {...byFeed};
    for (final f in feeds.where((s) => !s.ok)) {
      all[f.id] = _keep(f.id);
    }

    final merged = mergeDuplicates([for (final list in all.values) ...list]);
    final located = [
      for (final i in merged)
        // Los avisos oficiales ya traen su distancia a la ZONA (0 = dentro).
        here != null && i.point != null && i.feed != 'cap'
            ? i.copyWith(distanceKm: Geo.distanceM(here, i.point!) / 1000)
            : i,
    ];

    final delta = WorldDelta.compute(
      current: located,
      previous: _mem.items,
      seen: _mem.seen,
      now: now,
      firstRun: firstRun,
    );
    final items = [...delta.items]..sort(compareItems);
    final index = WorldIndex.score(items, pulse, now);
    final calmed = calmedBefore + delta.calmed;

    ctx.bus.publish(
      WorldSnapshot(
        source: id,
        at: now,
        items: items,
        feeds: feeds,
        index: index,
        trend: WorldIndex.trend(index, prevIndex),
        checkedAt: now,
        headlines: headlines,
        pulse: pulse,
        calmed: calmed,
        nextCheckAt: now.add(_interval(ctx)),
        here: here,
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
      place: here,
    );
    try {
      await _store.write(WorldCodec.encode(_mem));
    } catch (_) {
      /* sin poder guardar, sigue funcionando en memoria */
    }
    return calmed;
  }

  /// Avisos oficiales, terremotos cercanos y fuegos alrededor de [here].
  Future<void> _regional(
    GeoPoint here,
    DateTime now,
    Map<String, WorldFeedStatus> status,
    Map<String, List<WorldItem>> byFeed,
    Future<void> Function(String, Uri, List<WorldItem> Function(Object?), {bool retry}) run,
  ) async {
    Future<void> cap() async {
      try {
        final ids = Regional.parseCapIds(await _fetcher.get(Regional.capAreaUri(here)));
        _caps.removeWhere((k, _) => !ids.contains(k));
        final missing = ids.where((i) => !_caps.containsKey(i)).take(maxCapPerSweep).toList();
        for (var i = 0; i < missing.length; i += 6) {
          await Future.wait([
            for (final id in missing.skip(i).take(6))
              _fetcher
                  .text(Regional.capAlertUri(id))
                  .then((xml) => _caps[id] = Regional.parseCap(xml))
                  .catchError((Object _) => null), // se reintenta en la próxima vuelta
          ]);
        }
        // Una zona puede tener el mismo aviso repetido (actualizaciones): el peor.
        final items = <String, WorldItem>{};
        for (final a in _caps.values.nonNulls) {
          final item = Regional.capItem(a, here, now);
          if (item == null) continue;
          final had = items[item.id];
          if (had == null || item.level.index > had.level.index) items[item.id] = item;
        }
        byFeed['cap'] = items.values.toList();
        status['cap'] = WorldFeedStatus(id: 'cap', name: feedNames['cap']!, ok: true, count: items.length);
      } catch (e) {
        status['cap'] = WorldFeedStatus(id: 'cap', name: feedNames['cap']!, ok: false, error: _errorText(e));
      }
    }

    Future<void> fires() async {
      final uri = Regional.firmsUri(here);
      if (uri == null) return; // sin fichero ligero para esta zona
      try {
        final at = _firesAt;
        if (_firesCsv == null || _firesUri != uri || at == null || now.difference(at) >= firesEvery) {
          _firesCsv = await _fetcher.text(uri);
          _firesUri = uri;
          _firesAt = now;
        }
        final items = Regional.parseFirms(_firesCsv!, here, now);
        byFeed['firms'] = items;
        status['firms'] = WorldFeedStatus(id: 'firms', name: feedNames['firms']!, ok: true, count: items.length);
      } catch (e) {
        status['firms'] = WorldFeedStatus(id: 'firms', name: feedNames['firms']!, ok: false, error: _errorText(e));
      }
    }

    await Future.wait([cap(), run('emsc', Regional.emscUri(here, now), (j) => Regional.parseEmsc(j, here)), fires()]);
  }

  /// Un segundo intento tras [retryWait] para fuentes que fallan a ratos.
  Future<Object?> _getRetry(Uri uri) async {
    try {
      return await _fetcher.get(uri);
    } on FeedError {
      if (_stopped) rethrow;
      if (retryWait > Duration.zero) await Future<void>.delayed(retryWait);
      return _fetcher.get(uri);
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
    final near = i.affectsYou
        ? ' en tu zona'
        : i.isNear
        ? ' a ${i.distanceKm!.round()} km de ti'
        : '';
    return '$prefix${i.title}$near';
  }

  static String _errorText(Object e) => e is FeedError ? e.message : 'Formato inesperado';
}
