import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:isolate';

import '../../core/central.dart';
import '../../core/countries.dart';
import '../../core/events.dart';
import '../../core/geo.dart';
import '../../core/module.dart';
import '../../core/personal.dart';
import '../../core/tension.dart';
import '../../core/translate.dart';
import '../../core/warning.dart';
import '../../core/track_record.dart';
import 'anomaly.dart';
import 'codec.dart';
import 'cycle.dart';
import 'delta.dart';
import 'actions.dart';
import 'early.dart';
import 'engine/casebook.dart';
import 'engine/discovery.dart';
import 'engine/home_sources.dart';
import 'engine/impact.dart';
import 'engine/recorders.dart';
import 'engine/series.dart';
import 'engine/tension.dart';
import 'feeds.dart';
import 'foresight.dart';
import 'warning.dart';
import 'night.dart';
import 'fetcher.dart';
import 'indicators.dart';
import 'military.dart';
import 'press.dart';
import 'regional.dart';
import 'risk.dart';
import 'share.dart';
import 'slow_world.dart';
import 'store.dart';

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
/// Publica [WorldSnapshot] tras cada vuelta y [Alert] para lo importante: el
/// módulo de segundo plano lo convierte en notificación. La malla reparte al
/// grupo los avisos oficiales de tu zona y lo grave cercano, y lo que llega
/// de otros ([MeshWorldItem]) entra aquí como un suceso más, marcado con
/// quién lo trajo: así quien no tiene cobertura también se entera.
class OsintModule implements SurvivalModule, CentralShare {
  OsintModule({
    JsonFetcher? fetcher,
    WorldStore? store,
    this.gdeltGap = const Duration(seconds: 6),
    this.retryWait = const Duration(seconds: 8),
    this.moveDelay = const Duration(seconds: 3),
    this.autoSchedule = true,
    this.earlyWarning = true,
    IntelStore? history,
    EngineStore? engineStore,
    WorldStore? personalStore,
    this.home = 'BE',
    this.worldEvery = Duration.zero,
    this.night,
    this.translator,
    this.gate,
  }) : _fetcher = fetcher ?? HttpJsonFetcher(),
       _store = store ?? PrefsWorldStore(),
       _history = history ?? FileIntelStore.app(),
       _engineStore = engineStore ?? FileEngineStore(),
       _personalStore = personalStore ?? const PrefsKeyStore('osint.personal.v1');

  /// Lo que se espera antes de la primera vuelta: a que conteste la central.
  final Future<void> Function()? gate;

  /// Mide la luz de noche de una imagen de satélite (sin ella, no se mira).
  final NightProbe? night;

  /// El traductor común (sin conexión): los avisos del Mundo salen en el
  /// idioma que elige la persona, como los canales y el centro.
  final Translator? translator;
  int _bookVersion = 0;

  /// Lo que se dedica a traducir tras cada vuelta.
  static const translateBudget = Duration(seconds: 60);

  /// Tu perfil (lo que vigilas y de qué dependes) y el historial de aciertos.
  /// Solo en el móvil.
  final WorldStore _personalStore;
  PersonalProfile _personal = const PersonalProfile();
  List<CountryCall> _forecasts = const [];

  /// Lo último leído para la tensión social (redes, tren, amenaza, tiempo).
  ({List<TensionPost> posts, List<RailNotice> rail, int? threat, List<DayWeather> weather})? _tensionRaw;
  int _tensionNotified = 0;

  /// Número de la vuelta en curso: una que se cortó por tardar sigue viva por
  /// detrás, pero ya no publica ni guarda.
  int _gen = 0;

  /// Último nivel avisado de cada ámbito que te importa (aviso combinado).
  final _notifiedDomain = <ImpactDomain, int>{};

  /// País donde vive el usuario (de momento, Bélgica).
  final String home;

  /// Capa mundial (GDACS, USGS, EONET, NOAA): se baja como mucho así de a
  /// menudo. Lo de cerca (avisos oficiales de tu zona, terremotos cercanos)
  /// va en cada vuelta de 15 min. Cero = en cada vuelta (tests).
  final Duration worldEvery;
  final _worldCache = <String, ({DateTime at, List<WorldItem> items})>{};

  /// Series diarias y patrones descubiertos (motor de correlaciones).
  final EngineStore _engineStore;
  SeriesBook _book = SeriesBook();
  List<DiscoveredLink> _links = const [];
  DateTime? _discoveredAt;
  bool _engineLoaded = false;

  /// Aviones en vuelo por zona y hora (para saber qué es lo normal).
  Map<String, Map<int, int>> _sky = {};

  /// Mapa de causas con lo aprendido de los patrones confirmados.
  Knowledge _knowledge = Knowledge.builtIn;

  /// Crisis pasadas reproducidas con el motor actual (se calcula una vez).
  List<CaseResult>? _calibration;

  /// Tendencias lentas de tu país (Eurostat).
  List<SlowTrend> _trends = const [];

  /// Prensa sobre conflicto en los países con señales cruzadas (hechos
  /// frente a palabras), cada 6 h como mucho y en segundo plano.
  final _press = <String, ({DateTime at, double ratio})>{};

  /// Señales previas a una guerra: prensa por dimensión, VIEWS y cuándo se
  /// encendió cada dimensión de cada país.
  var _warnPress = <WarningDim, Map<String, List<WarnArticle>>>{};
  var _views = <String, ViewsForecast>{};
  String? _viewsRun;
  var _warnSeen = <String, Map<WarningDim, DateTime>>{};
  bool _pressRunning = false;
  static const pressEvery = Duration(hours: 6);

  /// Índice de inestabilidad de cada país en las últimas 48 h (para el cambio en 24 h).
  final _riskHistory = <String, List<(DateTime, double)>>{};

  /// Fuentes que fallan seguido: se dejan en pausa un rato (como un
  /// cortacircuitos) en vez de insistir en cada vuelta.
  final _fails = <String, ({int n, DateTime until})>{};

  /// Fallos seguidos antes de la pausa, y pausa inicial (se duplica, hasta 1 h).
  static const breakerAfter = 3;
  static const breakerBase = Duration(minutes: 5);

  /// Tendencias del mundo (alimentos, ciberataques).
  final _globalTrends = <String, SlowTrend>{};

  /// Ciclo largo de las grandes potencias y de tu país (FMI y Banco Mundial).
  List<CycleCountry> _cycle = const [];

  /// Cada cuánto se buscan correlaciones nuevas entre todas las series.
  static const discoverEvery = Duration(hours: 12);

  /// La memoria de series se guarda como mucho así de a menudo.
  static const engineSaveEvery = Duration(hours: 1);
  DateTime? _engineSavedAt;

  /// Los temas de la prensa de tu país van en segundo plano (GDELT es lento).
  bool _homeRunning = false;
  DateTime? _homeFailedAt;
  String? _homeError;

  final JsonFetcher _fetcher;
  final WorldStore _store;

  /// Historial de indicadores (y de sucesos) en el móvil: con él se sabe qué
  /// es lo normal. Se puede borrar entero ([WorldClearHistory]).
  final IntelStore _history;

  /// El historial se guarda este tiempo.
  static const historyKeep = Duration(days: 90);

  /// Indicios de la última medida y cómo va cada indicador.
  List<WorldItem> _signals = const [];
  List<WorldBaseline> _baselines = const [];
  DateTime? _measuredAt;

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

  /// Fuentes de alerta temprana ([Early]): embajadas, espacio aéreo,
  /// ciberataques, Wikipedia, monedas y mercados de predicción.
  final bool earlyWarning;

  /// Cada cuánto se baja cada fuente lenta (sus datos cambian poco).
  static const earlyEvery = {
    'state': Duration(hours: 6),
    'easa': Duration(hours: 6),
    'kev': Duration(hours: 12),
    'wiki': Duration(hours: 12),
    'fx': Duration(hours: 12),
    'ioda': Duration(hours: 1),
    'poly': Duration(hours: 1),
    'home': Duration(hours: 12),
    'eurostat': Duration(hours: 24),
    'adsb': Duration(hours: 1),
    'sky': Duration(hours: 1),
    'ships': Duration(hours: 12),
    'power': Duration(hours: 6),
    'cycle': Duration(days: 7),
    'who': Duration(hours: 6),
    'resp': Duration(hours: 24),
    'tension': Duration(minutes: 30),
    'fao': Duration(hours: 24),
    'warn': Duration(hours: 6),
    'night': Duration(hours: 12),
    'views': Duration(hours: 24),
  };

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

  /// Lo que llega por la malla se muestra durante este tiempo (si nadie
  /// manda una versión nueva).
  static const relayedKeep = Duration(hours: 24);

  static const feedNames = {
    'gdacs': 'GDACS · ONU y UE',
    'usgs': 'USGS · terremotos',
    'eonet': 'NASA EONET · satélite',
    'swpc': 'NOAA · clima espacial',
    'gdelt': 'GDELT · prensa mundial',
    'cap': 'Avisos oficiales de tu zona',
    'emsc': 'EMSC · terremotos cerca',
    'firms': 'NASA FIRMS · fuegos cerca',
    'state': 'EE. UU. · embajadas y avisos de viaje',
    'easa': 'EASA · espacio aéreo en conflicto',
    'kev': 'CISA · ciberataques en curso',
    'wiki': 'Wikipedia · lo que preocupa a la gente',
    'fx': 'BCE · monedas que se hunden',
    'ioda': 'IODA · cortes de internet',
    'poly': 'Polymarket · lo que se apuesta',
    'home': 'GDELT · prensa de tu país por temas',
    'eurostat': 'Eurostat · inflación y paro',
    'adsb': 'adsb.lol · actividad aérea militar (recuentos por zona)',
    'sky': 'adsb.lol · aerolíneas que dejan de volar a una zona',
    'ships': 'IMF PortWatch · barcos por estrechos y canales',
    'power': 'Energy-Charts · precio de la electricidad',
    'cycle': 'FMI y Banco Mundial · ciclo largo',
    'who': 'OMS · brotes de enfermedades',
    'resp': 'ECDC · gripe y virus respiratorios en tu país',
    'tension': 'Tensión social · redes abiertas, tren, amenaza y tiempo',
    'fao': 'FAO · precio mundial de los alimentos',
    'warn': 'GDELT · señales previas a una guerra, por dimensión',
    'night': 'NASA VIIRS · luces de noche de las capitales vigiladas',
    'views': 'VIEWS (Uppsala y PRIO) · pronóstico de conflicto armado',
  };

  /// Página de cada fuente, para cuando un dato no trae enlace propio.
  static const feedPages = {
    'gdacs': 'https://www.gdacs.org',
    'usgs': 'https://earthquake.usgs.gov',
    'eonet': 'https://eonet.gsfc.nasa.gov',
    'swpc': 'https://www.swpc.noaa.gov',
    'gdelt': 'https://www.gdeltproject.org',
    'emsc': 'https://www.emsc-csem.org',
    'firms': 'https://firms.modaps.eosdis.nasa.gov',
    'state': 'https://travel.state.gov/content/travel/en/traveladvisories/traveladvisories.html',
    'easa': 'https://www.easa.europa.eu/en/domains/air-operations/czibs',
    'kev': 'https://www.cisa.gov/known-exploited-vulnerabilities-catalog',
    'wiki': 'https://pageviews.wmcloud.org',
    'fx': 'https://www.ecb.europa.eu/stats/policy_and_exchange_rates/euro_reference_exchange_rates/html/index.en.html',
    'ioda': 'https://ioda.inetintel.cc.gatech.edu',
    'poly': 'https://polymarket.com',
    'home': 'https://www.gdeltproject.org',
    'eurostat': 'https://ec.europa.eu/eurostat',
    'adsb': 'https://adsb.lol',
    'sky': 'https://adsb.lol',
    'ships': 'https://portwatch.imf.org',
    'power': 'https://www.energy-charts.info',
    'cycle': 'https://www.imf.org/external/datamapper',
    'who': 'https://www.who.int/emergencies/disease-outbreak-news',
    'fao': 'https://www.fao.org/worldfoodsituation/foodpricesindex/en/',
    'warn': 'https://www.gdeltproject.org',
    'night': 'https://worldview.earthdata.nasa.gov',
    'views': 'https://viewsforecasting.org',
  };

  /// Lo último de cada fuente lenta: cuándo se bajó, qué dio y su línea base.
  final _early = <String, ({DateTime at, List<WorldItem> items, List<WorldBaseline> baselines})>{};
  int? _lastFamily;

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

  /// Avisos que trajo la malla, por id, con cuándo llegaron.
  final _relayed = <String, ({WorldItem item, DateTime at})>{};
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
      _mem = WorldCodec.decode(await _store.read().timeout(readPatience)) ?? const WorldMemory();
    } catch (_) {
      _mem = const WorldMemory();
    }
    // Lo último guardado, al momento: sirve aunque no haya red.
    final cached = _mem.snapshot(ctx.now());
    if (cached != null) ctx.bus.publish(cached);
    for (final i in _mem.items.where((i) => i.relayed)) {
      _relayed[i.id] = (item: i, at: ctx.now());
    }
    _signals = [
      for (final i in _mem.items)
        if (i.claim != Claim.fact) i,
    ];
    unawaited(_quietly(() => _history.prune(ctx.now().subtract(historyKeep))));
    if (earlyWarning) await _quietly(() => _loadEngine().timeout(readPatience));
    await _quietly(() => _loadPersonal().timeout(readPatience));
    _publishPersonal(ctx);

    _subs
      // Con la pantalla apagada el temporizador se para: al despertar, si ya
      // tocaba, se mira.
      ..add(
        ctx.bus.on<VigilTick>().listen((_) {
          final due = _dueAt;
          if (autoSchedule && due != null && !ctx.now().isBefore(due)) unawaited(sweep());
        }),
      )
      ..add(ctx.bus.on<WorldRefresh>().listen((_) => unawaited(sweep())))
      ..add(ctx.bus.on<MeshWorldItem>().listen((e) => unawaited(_onRelayed(ctx, e))))
      ..add(ctx.bus.on<WorldClearHistory>().listen((_) => unawaited(_clearHistory(ctx))))
      ..add(ctx.bus.on<LocationFix>().listen(_onFix))
      ..add(ctx.bus.on<PersonalProfileChanged>().listen((e) => unawaited(_onProfile(ctx, e.profile))))
      ..add(
        ctx.bus.on<WhatIfRequest>().listen(
          (e) => ctx.bus.publish(
            WhatIfResult(
              source: id,
              at: ctx.now(),
              scenario: e.scenario,
              strength: e.strength,
              impacts: Impact.simulateMany(
                e.scenario.node.isNotEmpty ? [(node: e.scenario.node, label: e.scenario.label)] : _countryStarts(e.scenario.id),
                e.strength,
                home,
                knowledge: _knowledge,
                personal: _personal,
              ),
            ),
          ),
        ),
      );
    ctx.energyMode.addListener(_onEnergyMode);
    if (!autoSchedule) return;
    if (gate case final wait?) {
      unawaited(wait().whenComplete(() {
        if (!_stopped && _timer == null) _scheduleIn(Duration.zero);
      }));
    } else {
      _scheduleIn(Duration.zero);
    }
  }

  // ── La central ───────────────────────────────────────────────────────

  /// Hasta cuándo descansa cada fuente porque la central la acaba de leer.
  final _covered = <String, DateTime>{};
  bool _rests(String id, DateTime now) => _covered[id]?.isAfter(now) ?? false;

  @override
  String get centralKey => id;

  @override
  Object? centralExport(DateTime now, {required bool memory}) => memory
      ? {'engine': EngineCodec.encode(_book, _links, _discoveredAt, sky: _sky)}
      : WorldShare(
          world: {for (final e in _worldCache.entries) e.key: (at: e.value.at, items: e.value.items, baselines: const [])},
          slow: _early,
          headlines: _mem.headlines,
          pulse: _mem.pulse,
          press: _press,
          warnPress: _warnPress,
          views: _views,
          viewsRun: _viewsRun,
          trends: _trends,
          globalTrends: _globalTrends,
          cycle: _cycle,
        ).toJson();

  /// Guarda lo de la central y da una vuelta: las cuentas (tu zona, lo que te
  /// afecta) se hacen aquí, con lo suyo y lo tuyo.
  @override
  Future<void> centralImport(Object? json, DateTime made, {required bool memory}) async {
    final ctx = _ctx;
    if (ctx == null || json is! Map) return;
    if (memory) {
      final d = EngineCodec.decode(json['engine'] as String?);
      _book.addAll(d.book);
      _sky.addAll(d.sky);
      if (d.links.isNotEmpty) {
        _links = d.links;
        _discoveredAt = d.at;
        _knowledge = Knowledge.builtIn.withLearned(_links, _book, home);
      }
      return;
    }
    final s = WorldShare.fromJson(json);
    final until = made.add(CentralState.patience);
    for (final e in s.world.entries) {
      if (_worldCache[e.key]?.at.isAfter(e.value.at) ?? false) continue;
      _worldCache[e.key] = (at: e.value.at, items: e.value.items);
      _covered[e.key] = until;
    }
    for (final e in s.slow.entries) {
      if (_early[e.key]?.at.isAfter(e.value.at) ?? false) continue;
      _early[e.key] = e.value;
      _covered[e.key] = until;
    }
    if (s.pulse != null || s.headlines.isNotEmpty) {
      _covered['gdelt'] = until;
      _centralPress = (headlines: s.headlines, pulse: s.pulse);
    }
    _press.addAll(s.press);
    if (s.warnPress.isNotEmpty) _warnPress = s.warnPress;
    if (s.views.isNotEmpty) {
      _views = s.views;
      _viewsRun = s.viewsRun;
    }
    if (s.trends.isNotEmpty) _trends = s.trends;
    _globalTrends.addAll(s.globalTrends);
    if (s.cycle.isNotEmpty) _cycle = s.cycle;
    if (_busy) {
      _again = true;
    } else {
      unawaited(sweep());
    }
  }

  ({List<WorldHeadline> headlines, WorldPulse? pulse})? _centralPress;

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

  DateTime? _dueAt;

  void _scheduleIn(Duration d) {
    _timer?.cancel();
    _dueAt = _ctx?.now().add(d);
    _timer = Timer(d, () => unawaited(sweep()));
  }

  /// Tope de una vuelta al mundo (en pruebas reales tarda menos de 2 min).
  /// Sin él, una vuelta colgada dejaba el Mundo sin actualizar para siempre,
  /// porque la siguiente solo se programa al acabar la anterior.
  static const maxSweep = Duration(minutes: 6);

  /// Lo que se espera a leer lo guardado al arrancar.
  static const readPatience = Duration(seconds: 10);

  /// Una vuelta completa a todas las fuentes. Pública para tests y para el
  /// botón "Actualizar".
  Future<void> sweep() async {
    final ctx = _ctx;
    if (ctx == null || _busy || _stopped) return;
    _busy = true;
    _moveQueued = false;
    final gen = ++_gen;
    ctx.bus.publish(VigilWork(source: id, at: ctx.now(), busy: true));
    try {
      await _sweep(ctx, gen).timeout(maxSweep);
      await _translateWorld(ctx).timeout(translateBudget * 2);
    } on TimeoutException {
      // Colgada: se da por perdida y se programa la siguiente igualmente.
      _trouble(ctx, 'La vuelta tardó demasiado y se cortó.');
    } catch (e) {
      // Un fallo inesperado (un dato raro de una fuente) no puede dejar el
      // Mundo en «Buscando» sin explicación: se dice y se reintenta pronto.
      _offline = true;
      _trouble(ctx, '$e');
    } finally {
      if (_gen == gen) _gen++;
      _busy = false;
      ctx.bus.publish(VigilWork(source: id, at: ctx.now(), busy: false));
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

  /// Qué falló en la última vuelta (lo enseña la pantalla mientras no hay foto).
  void _trouble(ModuleContext ctx, String why) {
    if (!_stopped) ctx.bus.publish(WorldTrouble(source: id, at: ctx.now(), why: why));
  }

  /// Traduce lo que enseña el Mundo al idioma elegido. Va a la caché común,
  /// que cualquier pantalla pinta con TrText (y el original a un toque).
  Future<void> _translateWorld(ModuleContext ctx) async {
    final t = translator;
    if (t == null || !t.prefs.enabled) return;
    final texts = {
      for (final i in _mem.items.take(80)) i.title,
      for (final h in _mem.headlines) h.title,
    };
    final until = DateTime.now().add(translateBudget);
    var any = false;
    for (final s in texts) {
      if (_stopped || DateTime.now().isAfter(until)) break;
      try {
        if (await t.toSpanish(s, want: true) != null) any = true;
      } catch (_) {}
    }
    if (any && !_stopped) {
      ctx.bus.publish(TranslationBook(source: id, at: ctx.now(), cache: t.cache, version: ++_bookVersion));
    }
  }

  Future<void> _sweep(ModuleContext ctx, int gen) async {
    bool over() => _stopped || gen != _gen;
    final now = ctx.now();
    final status = <String, WorldFeedStatus>{};
    final byFeed = <String, List<WorldItem>>{};

    Future<void> run(String id, Uri uri, List<WorldItem> Function(Object?) parse, {bool retry = false, bool world = false}) async {
      final cached = _worldCache[id];
      if (world && cached != null && (now.difference(cached.at) < worldEvery || _rests(id, now))) {
        byFeed[id] = cached.items;
        status[id] = WorldFeedStatus(id: id, name: feedNames[id]!, ok: true, count: cached.items.length);
        return;
      }
      try {
        final items = parse(await (retry ? _getRetry(uri) : _fetcher.get(uri)));
        if (world) _worldCache[id] = (at: now, items: items);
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

    final prevIndex = _mem.index;
    // Primera vuelta propia aunque ya haya llegado algo por la malla: lo de
    // las fuentes se toma como punto de partida, sin avisar de todo a la vez.
    final firstRun = _mem.seen.keys.every(_relayed.containsKey);
    final never = _mem.feeds.isEmpty;

    // Todas a la vez: una fuente lenta o caída no frena a las demás.
    final slow = earlyWarning ? _earlyWarning(now, status, byFeed) : Future<void>.value();
    final world = [
      run('gdacs', Feeds.gdacsUri(now), Feeds.parseGdacs, world: true),
      run('usgs', Feeds.usgsUri, Feeds.parseUsgs, world: true),
      run('eonet', Feeds.eonetUri, Feeds.parseEonet, retry: true, world: true),
      run('swpc', Feeds.swpcUri, (j) => Feeds.parseSwpc(j, now), world: true),
    ];
    final near = here == null ? Future<void>.value() : _regional(here, now, status, byFeed, run);
    if (never && firstRun) {
      // Nunca hubo foto: la primera sale con lo que responda en 8 segundos,
      // sin esperar a lo lento ni a lo de tu zona. Antes el Mundo se quedaba
      // minutos en «Buscando» (y con mala red, para siempre).
      await Future.wait(world).timeout(const Duration(seconds: 8), onTimeout: () => const []);
      if (over()) return;
      if (status.values.any((f) => f.ok)) {
        // Solo un avance: ni avisa ni cuenta como visto, eso lo decide la
        // vuelta completa (que ya trae lo de tu zona).
        final before = _mem;
        await _publish(ctx, now, here, {...byFeed}, [...status.values], const [], null, prevIndex: prevIndex, firstRun: true, preview: true);
        _mem = before;
      }
    }
    await Future.wait([...world, near]);
    if (over()) return;
    await slow;
    if (over()) return;
    if (earlyWarning) await _engineStep(now, byFeed);
    if (over()) return;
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
    if (over()) return;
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
    if (_centralPress case final c? when _rests('gdelt', _ctx?.now() ?? DateTime.now())) {
      return (c.headlines, c.pulse, WorldFeedStatus(id: 'gdelt', name: feedNames['gdelt']!, ok: true, count: c.headlines.length));
    }
    var headlines = _mem.headlines;
    var pulse = _mem.pulse;
    final errors = <String>[];
    try {
      headlines = Feeds.parseGdeltHeadlines(await _getRetry(Feeds.gdeltHeadlinesUri())).take(15).toList();
    } on FeedError catch (e) {
      // GDELT corta con 429 si el centro le ha preguntado hace nada (misma IP):
      // un último intento con más pausa, para no quedarse con los titulares
      // de la vuelta anterior.
      if ('$e'.contains('429') && retryWait > Duration.zero && !_stopped) {
        await Future<void>.delayed(retryWait * 4);
        try {
          headlines = Feeds.parseGdeltHeadlines(await _fetcher.get(Feeds.gdeltHeadlinesUri())).take(15).toList();
        } catch (e2) {
          errors.add(_errorText(e2));
        }
      } else {
        errors.add(_errorText(e));
      }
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

  /// Mide los indicadores, los guarda y compara con lo normal. Sin poder
  /// guardar (sin disco), simplemente no hay indicios.
  Future<void> _measure(DateTime now, List<WorldItem> items, Set<String> okFeeds) async {
    if (_measuredAt == now) return; // una medida por vuelta (se publica dos veces)
    _measuredAt = now;
    final points = [
      for (final ind in Indicators.all)
        if (okFeeds.contains(Indicators.feedOf(ind)))
          IndicatorPoint(
            indicatorId: ind.id,
            at: now,
            value: Indicators.measure(ind, items),
            sourceId: Indicators.feedOf(ind),
            collectedAt: now,
          ),
    ];
    if (points.isEmpty) return;
    await _quietly(() => _history.addPoints(points));
    final baselines = <WorldBaseline>[];
    final signals = <WorldItem>[];
    for (final p in points) {
      final ind = Indicators.all.firstWhere((i) => i.id == p.indicatorId);
      final history = await _quietly(() => _history.points(ind.id, since: now.subtract(Anomaly.window)));
      final b = Anomaly.evaluate(ind, history ?? [p], p);
      baselines.add(b);
      if (Anomaly.signal(ind, b, now) case final s?) signals.add(s);
    }
    _baselines = baselines;
    _signals = [...signals, ...Anomaly.convergence(signals, now)];
  }

  Future<T?> _quietly<T>(Future<T> Function() f) async {
    try {
      return await f();
    } catch (_) {
      return null;
    }
  }

  /// Borra el historial de inteligencia: indicadores, sucesos vistos y la
  /// última foto. Lo siguiente se aprende de cero.
  Future<void> _clearHistory(ModuleContext ctx) async {
    await _quietly(_history.clear);
    await _quietly(_engineStore.clear);
    _book = SeriesBook();
    _links = const [];
    _discoveredAt = null;
    _sky = {};
    _knowledge = Knowledge.builtIn;
    _mem = const WorldMemory();
    _signals = const [];
    _baselines = const [];
    _relayed.clear();
    await _quietly(() => _store.write(WorldCodec.encode(_mem)));
    ctx.bus.publish(WorldHistoryCleared(source: id, at: ctx.now()));
  }

  /// Lo último que se supo de una fuente (para cuando falla). Lo traído por
  /// la malla va aparte ([_relayedItems]).
  List<WorldItem> _keep(String feed) => [
    for (final i in _mem.items)
      if (i.feed == feed && !i.relayed) i,
  ];

  /// Lo traído por la malla que sigue vigente y que este móvil no tiene ya
  /// de su propia fuente.
  List<WorldItem> _relayedItems(DateTime now, Iterable<WorldItem> own) {
    _relayed.removeWhere((_, r) => now.difference(r.at) > relayedKeep);
    final ownIds = {for (final i in own) i.id};
    return [
      for (final r in _relayed.values)
        if (!ownIds.contains(r.item.id)) r.item.copyWith(verification: Indicators.verificationOf(r.item.feed)),
    ];
  }

  /// Llega un aviso de otro móvil: se añade y se avisa al momento, sin
  /// esperar a la siguiente vuelta (que sin cobertura no traería nada).
  Future<void> _onRelayed(ModuleContext ctx, MeshWorldItem e) async {
    final i = e.item;
    if (_mem.items.any((m) => m.id == i.id && !m.relayed)) return; // ya lo tengo de la fuente
    final before = _relayed[i.id];
    if (before != null && before.item.level.index >= i.level.index) return;
    _relayed[i.id] = (item: i, at: ctx.now());
    if (_busy || _stopped) return; // entra en la vuelta en curso
    await _publish(
      ctx,
      ctx.now(),
      ctx.blackboard.latest<LocationFix>()?.point ?? _mem.place,
      {for (final f in _mem.feeds) f.id: _keep(f.id)},
      _mem.feeds,
      _mem.headlines,
      _mem.pulse,
      prevIndex: _mem.index,
      firstRun: false, // lo que llega por la malla siempre es nuevo para mí
      checkedAt: _mem.checkedAt,
    );
  }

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
    DateTime? checkedAt,
    bool preview = false,
  }) async {
    // Una fuente caída no borra lo que ya se sabía de ella.
    final all = {...byFeed};
    for (final f in feeds.where((s) => !s.ok)) {
      all[f.id] = _keep(f.id);
    }
    final own = [
      for (final list in all.values)
        for (final i in list)
          i.copyWith(verification: Indicators.verificationOf(i.feed), layer: Indicators.layerOf(i)),
    ];
    // Lo que se sale de lo normal, con las fuentes que respondieron esta vez
    // (al llegar algo por la malla no se mide: no hay vuelta nueva).
    if (checkedAt == null && !preview) await _measure(now, own, {for (final f in feeds) if (f.ok) f.id});

    final merged = [...mergeDuplicates([...own, ..._relayedItems(now, own)]), ..._signals];
    final located = [
      for (final i in merged)
        // Los avisos oficiales ya traen su distancia a la ZONA (0 = dentro);
        // los que llegan por la malla, solo su punto.
        here != null && i.point != null && (i.feed != 'cap' || i.relayed)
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
    final pressNow = {
      for (final e in _press.entries)
        if (now.difference(e.value.at) < const Duration(hours: 24)) e.key: e.value.ratio,
    };
    final sets = Foresight.evaluate(items, now, here: here, press: pressNow);
    final risk = Risk.evaluate(items, sets, now, press: pressNow, dayAgo: _riskDayAgo(now));
    for (final r in risk) {
      (_riskHistory[r.code] ??= []).add((now, r.score));
    }
    for (final h in _riskHistory.values) {
      h.removeWhere((e) => now.difference(e.$1) > const Duration(hours: 48));
    }
    if (earlyWarning) _measurePress(sets, now);
    final family = Foresight.family(items, sets);
    final tension = _assessTension(items, now);
    final impacts = Impact.evaluate(
      [...items, ?(tension == null ? null : Tension.item(tension))],
      sets,
      home,
      now,
      knowledge: _knowledge,
      feedName: (f) => feedNames[f] ?? f,
      personal: _personal,
    );
    final warning = Warning.assess(
      now: now,
      items: items,
      sets: sets,
      press: _warnPress,
      book: _book,
      cycle: _cycle,
      views: _views,
      seen: _warnSeen,
      viewsRun: _viewsRun,
      extra: NightWatch.indicators(_book, now),
      source: id,
    );
    _warnSeen = Warning.updateSeen(_warnSeen, warning, now);
    _forecasts = TrackRecord.update(_forecasts, sets, now);
    final calibration = _calibration ??= Backtest.runAll(home: home);
    final calmed = calmedBefore + delta.calmed;

    ctx.bus.publish(
      WorldSnapshot(
        source: id,
        at: now,
        items: items,
        feeds: feeds,
        index: index,
        trend: WorldIndex.trend(index, prevIndex),
        checkedAt: checkedAt ?? now,
        headlines: headlines,
        pulse: pulse,
        calmed: calmed,
        nextCheckAt: now.add(_interval(ctx)),
        here: here,
        baselines: [..._baselines, for (final e in _early.values) ...e.baselines],
        hypotheses: sets,
        family: family,
        impacts: impacts,
        discoveries: _links,
        home: (code: home, name: Countries.byCode(home)?.name ?? home),
        calibration: calibration,
        trends: [..._trends, ..._globalTrends.values],
        cycle: _cycle,
        risk: risk,
      ),
    );
    ctx.bus.publish(warning);
    if (preview) return calmed;
    // Primero el suceso concreto y luego el nivel de tu familia que sale de
    // él: el mostrador los junta y manda el más concreto.
    _alert(ctx, items.where((i) => delta.alerting.contains(i.id)), now);
    _familyAlert(ctx, family, items, sets, now);
    _personalAlert(ctx, impacts, now);
    if (tension != null) {
      ctx.bus.publish(tension);
      _tensionAlert(ctx, tension, now);
    }
    _publishPersonal(ctx);
    await _quietly(_savePersonal);

    _mem = WorldMemory(
      items: items,
      seen: delta.seen,
      index: index,
      headlines: headlines,
      pulse: pulse,
      feeds: feeds,
      checkedAt: checkedAt ?? now,
      place: here,
    );
    try {
      await _store.write(WorldCodec.encode(_mem));
    } catch (_) {
      /* sin poder guardar, sigue funcionando en memoria */
    }
    return calmed;
  }

  /// La puntuación de cada país hace unas 24 h (la más cercana con 20–30 h).
  Map<String, double> _riskDayAgo(DateTime now) {
    final out = <String, double>{};
    for (final e in _riskHistory.entries) {
      (DateTime, double)? best;
      for (final p in e.value) {
        final age = now.difference(p.$1);
        if (age < const Duration(hours: 20) || age > const Duration(hours: 30)) continue;
        if (best == null || (age - const Duration(hours: 24)).abs() < (now.difference(best.$1) - const Duration(hours: 24)).abs()) {
          best = p;
        }
      }
      if (best != null) out[e.key] = best.$2;
    }
    return out;
  }

  /// Mide en segundo plano la prensa sobre los países con señales cruzadas
  /// (como mucho 5 por vez); entra en la vuelta siguiente.
  void _measurePress(List<WorldHypothesisSet> sets, DateTime now) {
    if (_pressRunning || _stopped || _rests('gdelt', now)) return;
    final todo = [
      for (final s in sets)
        if (_press[s.country] == null || now.difference(_press[s.country]!.at) >= pressEvery) s.country,
    ].take(5).toList();
    if (todo.isEmpty) return;
    _pressRunning = true;
    unawaited(() async {
      try {
        for (final cc in todo) {
          if (_stopped) return;
          final english = Countries.byCode(cc)?.english;
          if (english == null) continue;
          try {
            if (gdeltGap > Duration.zero) await Future<void>.delayed(gdeltGap);
            final r = Press.ratio(await _fetcher.get(Press.uri(english)), now);
            if (r != null) _press[cc] = (at: now, ratio: r);
          } catch (_) {
            // Sin prensa no hay lectura de palabras; los hechos siguen valiendo.
          }
        }
      } finally {
        _pressRunning = false;
      }
    }());
  }

  /// Temas de la prensa de tu país (pensiones, huelgas, migración…): volumen
  /// de 3 meses, pico frente a lo normal y, si hay pico, los artículos.
  Future<void> _loadHome(DateTime now) async {
    final items = <WorldItem>[];
    final name = Countries.byCode(home)?.name ?? home;
    var ok = 0;
    String? error;
    for (final t in HomeSources.themes[home]!) {
      if (_stopped) return;
      try {
        if (gdeltGap > Duration.zero) await Future<void>.delayed(gdeltGap);
        final daily = HomeSources.parseDaily(await _fetcher.get(HomeSources.themeUri(home, t)));
        if (daily.isEmpty) continue;
        ok++;
        Recorders.themes(_book, home, t.id, 'Prensa de $name: ${t.label}', daily);
        final spike = HomeSources.spike(daily, now);
        if (spike == null || spike.z < 3 || spike.ratio < 1.5) continue;
        var articles = const <WorldHeadline>[];
        try {
          if (gdeltGap > Duration.zero) await Future<void>.delayed(gdeltGap);
          articles = HomeSources.parseArticles(await _fetcher.get(HomeSources.articlesUri(home, t)));
        } catch (_) {
          // El pico vale aunque no lleguen los artículos.
        }
        items.addAll([?HomeSources.themeItem(home, name, t, daily, articles, now)]);
      } catch (e) {
        error = _errorText(e);
      }
    }
    if (ok == 0) {
      _homeFailedAt = now;
      _homeError = error ?? 'Sin datos';
      return;
    }
    _homeError = null;
    _early['home'] = (at: now, items: items, baselines: const <WorldBaseline>[]);
  }

  /// Motor de correlaciones: apunta las series del día, busca relaciones
  /// nuevas cada [discoverEvery] (en otro hilo) y valida las ya vistas.
  Future<void> _engineStep(DateTime now, Map<String, List<WorldItem>> byFeed) async {
    Recorders.events(_book, [for (final l in byFeed.values) ...l], now);
    _book.prune(now);
    var changed = false;
    if (_discoveredAt == null || now.difference(_discoveredAt!) >= discoverEvery) {
      final fresh = await _quietly(() => _discoverApart(_book, now)) ?? const <DiscoveredLink>[];
      final updated = Discovery.update(_links, fresh, _book, now);
      _links = [
        for (final l in updated)
          if (Impact.explain(l, _book, home) case final why?) l.copyWith(explanation: why) else l,
      ];
      _discoveredAt = now;
      _knowledge = Knowledge.builtIn.withLearned(_links, _book, home);
      changed = true;
    }
    if (changed || _engineSavedAt == null || now.difference(_engineSavedAt!) >= engineSaveEvery) {
      _engineSavedAt = now;
      await _quietly(() => _engineStore.write(EngineCodec.encode(_book, _links, _discoveredAt, sky: _sky)));
    }
  }

  /// Estática: así el cierre que viaja al otro hilo solo lleva las series.
  static Future<List<DiscoveredLink>> _discoverApart(SeriesBook book, DateTime now) =>
      Isolate.run(() => Discovery.discover(book, now));

  Future<void> _loadEngine() async {
    if (_engineLoaded) return;
    _engineLoaded = true;
    final d = EngineCodec.decode(await _quietly<String?>(_engineStore.read));
    _book = d.book;
    _links = d.links;
    _discoveredAt = d.at;
    _sky = d.sky;
    _knowledge = Knowledge.builtIn.withLearned(_links, _book, home);
  }

  /// Fuentes lentas de alerta temprana: cada una a su ritmo ([earlyEvery]); entre
  /// medias se reutiliza lo último. Una que falla no frena a las demás.
  Future<void> _earlyWarning(
    DateTime now,
    Map<String, WorldFeedStatus> status,
    Map<String, List<WorldItem>> byFeed,
  ) async {
    Future<void> one(String id, Future<({List<WorldItem> items, List<WorldBaseline> baselines})> Function() load) async {
      final cached = _early[id];
      if (cached != null && (now.difference(cached.at) < earlyEvery[id]! || _rests(id, now))) {
        byFeed[id] = cached.items;
        status[id] = WorldFeedStatus(id: id, name: feedNames[id]!, ok: true, count: cached.items.length);
        return;
      }
      final fail = _fails[id];
      if (fail != null && now.isBefore(fail.until)) {
        status[id] = WorldFeedStatus(id: id, name: feedNames[id]!, ok: false, error: 'En pausa tras ${fail.n} fallos seguidos');
        return;
      }
      try {
        final r = await load();
        _fails.remove(id);
        _early[id] = (at: now, items: r.items, baselines: r.baselines);
        byFeed[id] = r.items;
        status[id] = WorldFeedStatus(id: id, name: feedNames[id]!, ok: true, count: r.items.length);
      } catch (e) {
        // Sin conexión no es culpa de la fuente: no cuenta para la pausa.
        if (e is! FeedError || e.message != 'Sin conexión') {
          final n = (fail?.n ?? 0) + 1;
          final pause = n < breakerAfter
              ? Duration.zero
              : breakerBase * (1 << min(n - breakerAfter, 4));
          _fails[id] = (n: n, until: now.add(pause > const Duration(hours: 1) ? const Duration(hours: 1) : pause));
        }
        status[id] = WorldFeedStatus(id: id, name: feedNames[id]!, ok: false, error: _errorText(e));
      }
    }

    // Prensa de tu país: en segundo plano; entra en la vuelta siguiente.
    final cachedHome = _early['home'];
    if (cachedHome != null) {
      byFeed['home'] = cachedHome.items;
      status['home'] = WorldFeedStatus(id: 'home', name: feedNames['home']!, ok: true, count: cachedHome.items.length);
    } else if (_homeError != null) {
      status['home'] = WorldFeedStatus(id: 'home', name: feedNames['home']!, ok: false, error: _homeError);
    }
    final homeStale = cachedHome == null || now.difference(cachedHome.at) >= earlyEvery['home']!;
    final homeRetry = _homeFailedAt == null || now.difference(_homeFailedAt!) >= const Duration(hours: 1);
    if (homeStale && homeRetry && !_rests('home', now) && !_homeRunning && HomeSources.themes.containsKey(home)) {
      _homeRunning = true;
      unawaited(_loadHome(now).whenComplete(() => _homeRunning = false));
    }

    await Future.wait([
      one('state', () async => (items: Early.parseState(await _fetcher.text(Early.stateUri), now), baselines: const <WorldBaseline>[])),
      one('easa', () async => (items: Early.parseEasa(await _fetcher.text(Early.easaUri), now), baselines: const <WorldBaseline>[])),
      one('kev', () async {
        final json = await _fetcher.get(Early.kevUri);
        Recorders.kev(_book, json, now);
        if (CyberTrend.fromKev(json, now) case final t?) _globalTrends['cyber'] = t;
        final r = Early.parseKev(json, now);
        return (items: [?r.signal], baselines: [r.baseline]);
      }),
      one('wiki', () async {
        final items = <WorldItem>[];
        final baselines = <WorldBaseline>[];
        for (final MapEntry(key: lang, value: articles) in Early.fearArticles.entries) {
          final byDay = <DateTime, int>{};
          for (final a in articles) {
            try {
              for (final e in Early.parseWikiViews(await _fetcher.get(Early.wikiUri(lang, a, now))).entries) {
                byDay[e.key] = (byDay[e.key] ?? 0) + e.value;
              }
            } on FeedError {
              // Un artículo renombrado no deja sin el resto.
            }
          }
          if (byDay.isEmpty) throw const FeedError('Sin datos');
          Recorders.wiki(_book, lang, byDay);
          final r = Early.fearSignal(lang, byDay, now);
          baselines.add(r.baseline);
          items.addAll([?r.signal]);
        }
        return (items: items, baselines: baselines);
      }),
      one('fx', () async {
        if (_book.lastDay('fx:USD') == null) {
          try {
            Recorders.fx(_book, await _fetcher.get(Recorders.fxHistoryUri(now)));
          } on FeedError {
            // Sin historia larga: se irá formando día a día.
          }
        }
        final json = await _fetcher.get(Early.fxUri(now));
        Recorders.fx(_book, json);
        return (items: Early.parseFx(json, now), baselines: const <WorldBaseline>[]);
      }),
      one('ioda', () async {
        final json = await _fetcher.get(Early.iodaUri(now));
        Recorders.ioda(_book, json, now);
        return (items: Early.parseIoda(json, now), baselines: const <WorldBaseline>[]);
      }),
      one('adsb', () async {
        final counts = MilitaryAir.count(await _fetcher.get(MilitaryAir.uri));
        return (items: MilitaryAir.assess(_book, counts, now), baselines: const <WorldBaseline>[]);
      }),
      one('sky', () async {
        final items = <WorldItem>[];
        var ok = 0;
        for (final a in Skies.areas) {
          if (_stopped) break;
          try {
            if (gdeltGap > Duration.zero) await Future<void>.delayed(const Duration(seconds: 1));
            final n = Skies.count(await _fetcher.get(Skies.uri(a)));
            ok++;
            final normal = Skies.normal(_sky[a.id] ?? const {}, now);
            Skies.remember(_sky, a.id, now, n);
            items.addAll([?Skies.assess(a, n, normal, now)]);
          } on FeedError {
            // Una zona que falla no deja sin las demás.
          }
        }
        if (ok == 0) throw const FeedError('Sin datos');
        return (items: items, baselines: const <WorldBaseline>[]);
      }),
      one('ships', () async {
        final data = Ships.parse(await _fetcher.get(Ships.uri(now)));
        if (data.isEmpty) throw const FeedError('Sin datos');
        Ships.record(_book, data);
        return (items: Ships.assess(data, now), baselines: const <WorldBaseline>[]);
      }),
      if (Power.uri(home, now) case final powerUri?)
        one('power', () async {
          final daily = Power.parse(await _fetcher.get(powerUri));
          if (daily.isEmpty) throw const FeedError('Sin datos');
          _book.putAll(SeriesMeta(id: 'power:$home', label: 'Precio de la electricidad', feed: 'power', country: home), daily);
          final name = Countries.byCode(home)?.name ?? home;
          return (items: [?Power.assess(home, name, daily, now)], baselines: const <WorldBaseline>[]);
        }),
      one('who', () async => (items: Outbreaks.parse(await _fetcher.get(Outbreaks.uri), now), baselines: const <WorldBaseline>[])),
      if (BlueskySource.queries.containsKey(home) || _personal.watchers.isNotEmpty)
        one('tension', () async {
          _tensionRaw = await _fetchTension(now);
          return (items: const <WorldItem>[], baselines: const <WorldBaseline>[]);
        }),
      if (Countries.byCode(home) case final c?)
        one('resp', () async {
          final series = Respiratory.parseCsv(await _fetcher.text(Respiratory.uri), c.english);
          if (series.isEmpty) throw const FeedError('Sin datos de tu país');
          _book.putAll(SeriesMeta(id: 'ili:$home', label: 'Consultas por gripe', feed: 'resp', country: home), Respiratory.byDay(series));
          if (Respiratory.trend(c.name, series, now) case final t?) _globalTrends['resp'] = t;
          return (items: [?Respiratory.assess(home, c.name, series, now)], baselines: const <WorldBaseline>[]);
        }),
      one('fao', () async {
        final link = FoodPrices.csvLink(await _fetcher.text(FoodPrices.pageUri));
        if (link == null) throw const FeedError('Sin enlace al índice');
        final series = FoodPrices.parseCsv(await _fetcher.text(link));
        if (series.isEmpty) throw const FeedError('Sin datos');
        if (FoodPrices.trend(series) case final t?) _globalTrends['food'] = t;
        return (items: [?FoodPrices.assess(series, now)], baselines: const <WorldBaseline>[]);
      }),
      one('warn', () async {
        final got = <WarningDim, Map<String, List<WarnArticle>>>{};
        for (final d in WarningQueries.byDim.keys) {
          if (_stopped) break;
          try {
            if (got.isNotEmpty && gdeltGap > Duration.zero) await Future<void>.delayed(gdeltGap);
            final m = WarningQueries.mentions(await _fetcher.get(WarningQueries.uri(d)));
            Warning.record(_book, d, m, now);
            got[d] = m;
          } on FeedError {
            // Una dimensión que falla no deja sin las demás.
          }
        }
        if (got.isEmpty) throw const FeedError('Sin datos');
        _warnPress = got;
        return (items: const <WorldItem>[], baselines: const <WorldBaseline>[]);
      }),
      if (night case final probe?)
        one('night', () async {
          var got = 0;
          var asked = 0;
          for (final cc in NightWatch.targets(_ctx?.blackboard.latest<WarningBoard>(), home)) {
            if (_stopped) break;
            for (final ago in NightWatch.missing(_book, cc, now)) {
              // El histórico, por tandas: no alarga la vuelta.
              if (_stopped || asked++ >= NightWatch.perSweep) break;
              final v = await probe.brightness(NightWatch.image(cc, now, ago: ago));
              if (v == null) continue; // sin pasada o vacía: ese día no cuenta
              NightWatch.record(_book, cc, now, v, ago: ago);
              got++;
            }
            if (NightWatch.missing(_book, cc, now).length < NightWatch.nights) got++;
          }
          if (got == 0) throw const FeedError('Sin imágenes de anoche');
          return (items: const <WorldItem>[], baselines: const <WorldBaseline>[]);
        }),
      one('views', () async {
        for (final c in ViewsSource.candidates(now)) {
          try {
            var json = await _fetcher.get(ViewsSource.uri(c.run, c.year, c.month));
            final all = <String, ViewsForecast>{...ViewsSource.parse(json)};
            for (var page = 0; page < 3; page++) {
              final next = ViewsSource.nextPage(json);
              if (next == null) break;
              json = await _fetcher.get(Uri.parse(next));
              all.addAll(ViewsSource.parse(json));
            }
            if (all.isEmpty) continue;
            _views = all;
            _viewsRun = c.run;
            return (items: const <WorldItem>[], baselines: const <WorldBaseline>[]);
          } on FeedError {
            // Esa edición aún no existe: la anterior.
          }
        }
        throw const FeedError('Sin pronóstico publicado');
      }),
      one('cycle', () async {
        final iso = Cycle.countries(home);
        Future<Map<String, Map<int, double>>> imf(String ind) async {
          try {
            return Cycle.parseImf(await _fetcher.get(Cycle.imfUri(ind)), ind, now);
          } on FeedError {
            return const {};
          }
        }

        Future<Map<String, Map<int, double>>> wb(String ind) async {
          try {
            return Cycle.parseWb(await _fetcher.get(Cycle.wbUri(ind, iso.values, now)));
          } on FeedError {
            return const {};
          }
        }

        final debt = await imf('GGXWDG_NGDP');
        final deficit = await imf('GGXCNL_NGDP');
        final share = await imf('PPPSH');
        final fertility = await wb('SP.DYN.TFRT.IN');
        final oldAge = await wb('SP.POP.DPND.OL');
        final military = await wb('MS.MIL.XPND.GD.ZS');
        final health = await wb('SH.XPD.GHED.GD.ZS');
        if (debt.isEmpty && fertility.isEmpty) throw const FeedError('Sin datos');
        _cycle = [
          for (final e in iso.entries)
            Cycle.assess(
              e.key,
              e.value,
              debt: debt,
              deficit: deficit,
              share: share,
              fertility: fertility,
              oldAge: oldAge,
              military: military,
              health: health,
            ),
        ]..sort((a, b) => a.code == home ? -1 : b.code == home ? 1 : b.stress.compareTo(a.stress));
        return (items: const <WorldItem>[], baselines: const <WorldBaseline>[]);
      }),
      one('eurostat', () async {
        final name = Countries.byCode(home)?.name ?? home;
        Future<Map<String, double>> stat(Uri uri) async {
          try {
            return HomeSources.parseJsonStat(await _fetcher.get(uri));
          } on FeedError {
            return const {};
          }
        }

        final hicp = await stat(HomeSources.hicpUri(home));
        final unemp = await stat(HomeSources.unempUri(home));
        final asylum = await stat(HomeSources.asylumUri(home));
        final population = await stat(HomeSources.populationUri(home));
        final oldAge = await stat(HomeSources.oldAgeUri(home));
        if (hicp.isEmpty && unemp.isEmpty && asylum.isEmpty) throw const FeedError('Sin datos');
        _trends = [
          ?SlowSources.trend('population', 'Población', 'personas', HomeSources.eurostatPage['population']!, population),
          ?SlowSources.trend(
            'oldage',
            'Mayores de 65 por cada 100 personas en edad de trabajar',
            '',
            HomeSources.eurostatPage['oldage']!,
            oldAge,
          ),
          ?SlowSources.trend('asylum', 'Primeras peticiones de asilo', 'personas', HomeSources.eurostatPage['asylum']!, asylum, sumYear: true),
          ?SlowSources.trend('hicp', 'Inflación', '%', HomeSources.eurostatPage['hicp']!, hicp),
          ?SlowSources.trend('unemp', 'Paro', '%', HomeSources.eurostatPage['unemp']!, unemp),
        ];
        return (
          items: [
            ?HomeSources.hicpItem(home, name, hicp, now),
            ?HomeSources.unempItem(home, name, unemp, now),
            ?SlowSources.asylumItem(home, name, asylum, now),
          ],
          baselines: const <WorldBaseline>[],
        );
      }),
      one('poly', () async => (items: Early.parsePolymarket(await _fetcher.get(Early.polymarketUri), now), baselines: const <WorldBaseline>[])),
    ]);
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

  /// Avisa cuando el nivel de alerta familiar sube (no cada vez que se calcula).
  /// El último nivel se guarda ([_savePersonal]): si subió con la app cerrada,
  /// avisa al reabrirla. Antes la primera vuelta solo tomaba nota y callaba.
  void _familyAlert(ModuleContext ctx, FamilyAlert f, List<WorldItem> items, List<WorldHypothesisSet> sets, DateTime now) {
    final before = _lastFamily;
    _lastFamily = f.level;
    if (before == null || f.level <= before || f.level < 2) return;
    // En qué se apoya: un aviso oficial de tu zona, o señales de países de
    // alrededor (y entonces, cuántas fuentes distintas que no sean prensa).
    final yours = [
      for (final i in items)
        if (i.claim == Claim.fact && (i.affectsYou || (i.isNear && i.level.index >= WorldLevel.high.index))) i,
    ];
    final signals = {
      if (yours.isEmpty)
        for (final s in sets)
          if ((s.distanceKm ?? double.infinity) <= 2500)
            for (final e in s.evidence)
              if (!_wordFeeds.contains(e.feed)) e.feed,
    };
    ctx.bus.publish(
      Alert(
        source: id,
        at: now,
        ruleId: 'family:${f.level}',
        level: f.level >= 4
            ? AlertLevel.critical
            : f.level == 3
            ? AlertLevel.warning
            : AlertLevel.info,
        title: 'Nivel de alerta ${f.level}: ${f.label}',
        body: '${f.reasons.first} Qué hacer: ${f.actions.first}',
        why: f.reasons,
        official: yours.any((i) => officialFeeds.contains(i.feed)),
        authority: yours.any((i) => i.feed == 'cap' && i.affectsYou),
        origins: max(1, signals.length),
        originKeys: yours.isEmpty ? signals : {for (final i in yours) i.feed},
        refs: [for (final i in yours) i.id],
        country: home,
        topic: yours.isEmpty ? 'military' : _topicOf(yours.first),
        reach: 2,
      ),
    );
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
        if (personalTier(i, _personal, saving: ctx.energyMode.value == EnergyMode.saver) case final t when t != WorldTier.routine) (i, t),
    ]..sort((a, b) => a.$2 != b.$2 ? a.$2.index - b.$2.index : compareItems(a.$1, b.$1));

    // Lo urgente sale siempre, uno a uno; el tope solo agrupa lo demás.
    final flash = hot.where((h) => h.$2 == WorldTier.flash).length;
    final shown = max(maxAlertsPerSweep, flash);
    for (final (i, tier) in hot.take(shown)) {
      ctx.bus.publish(
        Alert(
          source: id,
          at: now,
          ruleId: 'world:${i.isNear ? 'near:' : ''}${i.id}',
          level: tier == WorldTier.flash ? AlertLevel.critical : AlertLevel.warning,
          title: alertTitle(i),
          body: [
            ?i.place,
            if (i.detail.isNotEmpty) i.detail,
            if (i.via case final via?) 'Llegó por la malla: $via',
          ].join(' · '),
          why: [
            '${feedNames[i.feed] ?? i.feed}: ${i.verification.label.toLowerCase()}',
            for (final r in i.refs.take(3)) r.name,
          ],
          // Un hecho dicho por quien tiene autoridad para decirlo. Un indicio
          // o una previsión, por oficial que sea la fuente, no lo es.
          official: i.claim == Claim.fact && officialFeeds.contains(i.feed),
          authority: i.claim == Claim.fact && i.feed == 'cap' && (i.affectsYou || i.relayed),
          originKeys: {i.feed == 'home' ? 'gdelt' : i.feed},
          refs: [i.id, ?i.url],
          country: i.country ?? Countries.mentionedIn('${i.title} ${i.place ?? ''}').firstOrNull?.code,
          topic: _topicOf(i),
          reach: i.affectsYou || i.country == home ? 2 : (i.isNear ? 1 : 0),
          wordsOnly: _wordFeeds.contains(i.feed),
        ),
      );
    }
    if (hot.length > shown) {
      final more = hot.length - shown;
      ctx.bus.publish(
        Alert(
          source: id,
          at: now,
          ruleId: 'world:more',
          level: AlertLevel.warning,
          title: more == 1 ? 'Y 1 aviso más en el mundo' : 'Y $more avisos más en el mundo',
          body: 'Ábrelos en Más, Mundo.',
          why: [for (final (i, _) in hot.skip(shown).take(5)) alertTitle(i)],
          official: hot.skip(shown).any((e) => e.$1.claim == Claim.fact && officialFeeds.contains(e.$1.feed)),
          originKeys: const {'varios'},
        ),
      );
    }
  }

  /// Fuentes con autoridad sobre lo que dicen (organismos públicos y redes
  /// científicas oficiales). La prensa, las apuestas y las medidas propias, no.
  static const officialFeeds = {'gdacs', 'usgs', 'emsc', 'swpc', 'cap', 'state', 'easa', 'kev', 'who', 'resp'};

  /// Lo que solo mide lo que se dice o se busca.
  static const _wordFeeds = {'gdelt', 'home', 'poly', 'wiki', 'warn', 'tension'};

  static String _topicOf(WorldItem i) => switch (i.feed) {
    'state' || 'easa' || 'adsb' || 'sky' || 'night' || 'views' || 'warn' => 'military',
    'kev' => 'cyber',
    'ioda' || 'power' => 'energy',
    'who' || 'resp' => 'health',
    'swpc' => 'space',
    'fx' || 'ships' || 'fao' || 'eurostat' || 'poly' => 'economic',
    'gdelt' || 'home' || 'tension' => 'social',
    _ => i.hazard == WorldHazard.unrest ? 'social' : 'natural',
  };

  /// El nivel de aviso según lo que vigilas: lo de tus países sube a aviso
  /// normal; con «solo lo mío», lo de fuera que no es crítico ni cercano
  /// se queda en la pestaña. Lo crítico avisa siempre.
  /// En modo ahorro (batería baja) se aplica «solo lo mío» aunque no lo hayas
  /// pedido, si tienes perfil: cada notificación gasta.
  static WorldTier personalTier(WorldItem i, PersonalProfile p, {bool saving = false}) {
    final t = WorldTier.of(i);
    final quiet = p.onlyMine || (saving && !p.isEmpty);
    final mine = i.country != null && p.countries.contains(i.country);
    if (mine && t == WorldTier.routine && i.change != WorldChange.none && i.level.index >= WorldLevel.elevated.index) {
      return WorldTier.priority;
    }
    if (quiet && t == WorldTier.priority && !mine && !i.isNear) return WorldTier.routine;
    return t;
  }

  /// Un solo aviso cuando varias señales distintas apuntan a un ámbito que te
  /// importa, con la explicación, en vez de un aviso por señal.
  void _personalAlert(ModuleContext ctx, List<HomeImpact> impacts, DateTime now) {
    if (_personal.isEmpty) return;
    final cares = _personal.caresAbout;
    final risks = _personal.atRisk(impacts);
    for (final imp in impacts) {
      if (!cares.contains(imp.domain)) continue;
      final before = _notifiedDomain[imp.domain] ?? 0;
      if (imp.level < 2 || imp.chains.length < 2) {
        if (imp.level < before) _notifiedDomain[imp.domain] = imp.level;
        continue;
      }
      if (imp.level <= before) continue;
      _notifiedDomain[imp.domain] = imp.level;
      final origins = [for (final c in imp.chains.take(3)) c.origin];
      final first = imp.chains.first;
      ctx.bus.publish(
        Alert(
          source: id,
          at: now,
          ruleId: 'personal:${imp.domain.name}',
          level: imp.level >= 3 ? AlertLevel.critical : AlertLevel.warning,
          title: '${imp.domain.label}: ${origins.length} señales apuntan a lo mismo',
          body: [
            '${origins.join(' · ')}.',
            'Cómo te llega: ${[for (final st in first.steps) st.label].join(' → ')}.',
            if (imp.personal.isNotEmpty) 'Te toca más porque: ${imp.personal.join(', ').toLowerCase()}.',
            for (final r in risks.where((r) => r.impact.domain == imp.domain).take(2))
              '${r.point.service.label} en riesgo: ${r.point.service.backup}',
            '${imp.likelihood.label} que lo notes.',
          ].join(' '),
          // Es una deducción de Centinela a partir de hechos, no un hecho: no
          // cuenta como confirmada por muchas señales que junte.
          why: ['Deducido por Centinela a partir de: ${origins.join(', ')}.'],
          originKeys: const {'centinela-impacto'},
          refs: ['impacto:${imp.domain.name}'],
          country: home,
          topic: 'economic',
          reach: 2,
        ),
      );
    }
  }

  /// Lo que enciende una escalada en un país en el mapa de causas: cada papel
  /// que tiene (proveedor de energía, Golfo, frontera este, socio comercial…),
  /// con su etiqueta. «Cualquier país» solo si no tiene ningún papel concreto.
  List<({String node, String? label})> _countryStarts(String scenarioId) {
    if (!scenarioId.startsWith('country:')) return const [];
    final code = scenarioId.substring(8);
    final name = Countries.byCode(code)?.name ?? code;
    final out = <({String node, String? label})>[];
    final seen = <String>{};
    ({String node, String? label})? general;
    for (final e in _knowledge.entries) {
      if (!e.kinds.contains('evacuation') || !_knowledge.hasRole(e.role, code, home)) continue;
      final start = (node: e.node, label: e.label.replaceAll('{c}', name));
      if (e.role == 'any') {
        general ??= start;
      } else if (seen.add(e.node)) {
        out.add(start);
      }
    }
    return out.isNotEmpty ? out : [?general];
  }

  /// Vecinos cuyo malestar se contagia (Granovetter: el umbral baja si ves
  /// que al lado ya se movilizan).
  static const _neighbours = {
    'BE': {'FR', 'NL', 'DE', 'LU'},
  };

  Future<({List<TensionPost> posts, List<RailNotice> rail, int? threat, List<DayWeather> weather})> _fetchTension(
    DateTime now,
  ) async {
    final posts = <TensionPost>[];
    var answered = 0;
    for (final q in BlueskySource.queries[home] ?? const <String>[]) {
      try {
        posts.addAll(BlueskySource.parseSearch(await _fetcher.get(BlueskySource.searchUri(q))));
        answered++;
      } catch (_) {
        // Una búsqueda que falla no tumba las demás.
      }
    }
    for (final w in _personal.watchers) {
      final name = w.split(':').last;
      try {
        if (w.startsWith('tg:')) {
          posts.addAll(TelegramSource.parse(await _fetcher.text(TelegramSource.uri(name)), name));
        } else {
          posts.addAll(BlueskySource.parseAuthor(await _fetcher.get(BlueskySource.authorUri(name)), name));
        }
        answered++;
      } catch (_) {
        // Canal privado, borrado o mal escrito: se ignora.
      }
    }
    Future<T?> soft<T>(Future<T> Function() f) async {
      try {
        return await f();
      } catch (_) {
        return null;
      }
    }

    final be = home == 'BE';
    final rail = be ? await soft(() async => RailSource.parse(await _fetcher.get(RailSource.uri))) : null;
    final threat = be ? await soft(() async => ThreatSource.parse(await _fetcher.text(ThreatSource.uri))) : null;
    final center = Countries.byCode(home)?.center;
    final weather = center == null ? null : await soft(() async => WeatherSource.parse(await _fetcher.get(WeatherSource.uri(center))));
    if (answered == 0 && rail == null && weather == null) throw const FeedError('Sin respuesta de redes, tren ni tiempo');
    return (posts: posts, rail: rail ?? const <RailNotice>[], threat: threat, weather: weather ?? const <DayWeather>[]);
  }

  TensionReport? _assessTension(List<WorldItem> items, DateTime now) {
    final raw = _tensionRaw;
    if (raw == null) return null;
    final near = _neighbours[home] ?? const <String>{};
    final seen = <String>{};
    final mobilizing = [
      for (final p in raw.posts)
        if (seen.add(p.url) &&
            now.difference(p.at) <= Tension.window &&
            (p.tags.contains('protest') || p.tags.contains('strike')))
          p,
    ].length;
    final id = 'bsky:protest:$home';
    final today = SeriesBook.dayOf(now);
    final past = [for (final v in _book.aligned(id, today - 14, today - 1)) ?v];
    _book.put(SeriesMeta(id: id, label: 'Publicaciones sobre protestas y huelgas', feed: 'tension', country: home), now, mobilizing.toDouble(), keepMax: true);
    return Tension.assess(
      home: home,
      homeName: Countries.byCode(home)?.name ?? home,
      now: now,
      posts: raw.posts,
      rail: raw.rail,
      threat: raw.threat,
      weather: raw.weather,
      press: _early['home']?.items ?? const <WorldItem>[],
      neighbours: [
        for (final i in items)
          if (near.contains(i.country) && i.hazard == WorldHazard.unrest) i,
      ],
      pastDailyCounts: past,
    );
  }

  /// Aviso cuando la tensión sube a alta o muy alta (una vez por subida).
  void _tensionAlert(ModuleContext ctx, TensionReport r, DateTime now) {
    if (r.level < _tensionNotified) _tensionNotified = r.level;
    if (r.level < 3 || r.level <= _tensionNotified) return;
    _tensionNotified = r.level;
    final rail = _tensionRaw?.rail.any((n) => n.strike) ?? false;
    ctx.bus.publish(
      Alert(
        source: id,
        at: now,
        ruleId: 'tension:${r.country}',
        level: r.level >= 4 ? AlertLevel.critical : AlertLevel.warning,
        title: '${r.headline} (tensión ${r.levelLabel.toLowerCase()})',
        body: [r.stage.description, ...r.advice.take(2)].join(' '),
        why: [for (final f in r.factors.take(4)) '${f.label}: ${f.detail}'],
        // Redes abiertas y prensa: palabras. Solo deja de serlo si el tren lo
        // confirma con avisos de huelga o protesta.
        wordsOnly: !rail,
        originKeys: {'redes', if (rail) 'ferrocarril'},
        country: r.country,
        topic: 'social',
        reach: 2,
      ),
    );
  }

  Future<void> _onProfile(ModuleContext ctx, PersonalProfile p) async {
    _personal = p;
    _notifiedDomain.clear();
    _publishPersonal(ctx);
    await _quietly(_savePersonal);
    unawaited(sweep());
  }

  void _publishPersonal(ModuleContext ctx) =>
      ctx.bus.publish(PersonalState(source: id, at: ctx.now(), profile: _personal, forecasts: _forecasts));

  Future<void> _loadPersonal() async {
    try {
      final j = jsonDecode((await _personalStore.read())!) as Map<String, dynamic>;
      _personal = PersonalProfile.fromJson(j['profile']);
      _forecasts = [for (final f in (j['forecasts'] as List? ?? const [])) ?CountryCall.fromJson(f)];
      for (final e in (j['notified'] as Map<String, dynamic>? ?? const {}).entries) {
        for (final d in ImpactDomain.values) {
          if (d.name == e.key) _notifiedDomain[d] = (e.value as num).toInt();
        }
      }
      _lastFamily = (j['family'] as num?)?.toInt();
      _tensionNotified = (j['tension'] as num?)?.toInt() ?? 0;
    } catch (_) {
      // Nada guardado aún.
    }
  }

  Future<void> _savePersonal() => _personalStore.write(
    jsonEncode({
      'profile': _personal.toJson(),
      'forecasts': [for (final f in _forecasts) f.toJson()],
      'notified': {for (final e in _notifiedDomain.entries) e.key.name: e.value},
      'family': ?_lastFamily,
      'tension': _tensionNotified,
    }),
  );

  static String alertTitle(WorldItem i) {
    final prefix = [
      if (i.claim != Claim.fact) '${i.claim.label}: ',
      if (i.change == WorldChange.escalated) 'Empeora: ',
    ].join();
    final near = i.affectsYou
        ? ' en tu zona'
        : i.isNear
        ? ' a ${i.distanceKm!.round()} km de ti'
        : '';
    return '$prefix${i.title}$near';
  }

  static String _errorText(Object e) => e is FeedError ? e.message : 'Formato inesperado';
}
