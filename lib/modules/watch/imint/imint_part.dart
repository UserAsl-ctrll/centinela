/// El vigía por satélite como parte del centro de inteligencia (sección 6 de
/// docs/IMINT.md): vigila solo, desde el móvil y sin cuentas, los sitios del
/// catálogo con Sentinel-1 (radar) y Sentinel-2 (óptico).
///
/// - Recolectores por lotes de unos 8 sitios, de prioridad 1 primero, cada
///   6 horas: miran el catálogo (JSON pequeño) y miden solo las pasadas
///   nuevas. La primera vez, la carga inicial va repartida: por pista, unas
///   6 pasadas de referencia entre 120 y 14 días antes y todas las de los
///   últimos 14 días, con un tope de pasadas por sitio y vuelta.
/// - Todo lo que se baja pasa por el tope diario de datos (25 MB con datos
///   móviles, 300 MB con wifi).
/// - Tras cada vuelta: detecta, une con lo conocido, avisa de lo nuevo o de
///   lo que sube de nivel, pide sola la explicación de la IA del móvil para
///   los cambios importantes y publica el tablero y su aporte al briefing.
/// - Atiende la pantalla: «explícame este cambio» (con la IA del móvil o la
///   segunda opinión) y guarda las explicaciones que llegan.
/// - Zonas activas (sección 11): fijadas por el usuario o automáticas 14 días
///   tras un cambio importante nuevo. Van primero en los lotes, miran el
///   catálogo en cada vuelta (6 h) sea cual sea su prioridad y, si son del
///   lado ruso o bielorruso, piden alta resolución (VhrCue) como mucho cada
///   12 h, y al momento si aparece un cambio importante nuevo.
/// - Sitios propios (id «user-…», como mucho 30): prioridad 2, solo a 10 m.
/// - Informe cada 48 h (y a demanda): reúne los hechos, pide el texto a la IA
///   del móvil, lo valida y, si no hay IA, falla o tarda más de 10 minutos,
///   lo escribe por reglas. Guarda los 20 últimos y avisa (P2) en la vuelta
///   siguiente.
/// - Recuentos a 10 m (count10m.dart): en los sitios con la señal «aviones
///   grandes» o «barcos», cada pasada nueva de los últimos 60 días se cuenta
///   dentro de su máscara de OpenStreetMap (masks.dart). Se guardan hasta 60
///   recuentos por sitio y clase; un cambio duradero (al menos max(3, 50 %)
///   frente a la mediana de la línea base, en 2 pasadas seguidas) es un
///   SiteChange de tipo «aviones grandes» o «barcos» que pasa por la mesa de
///   alertas como los demás. Con datos móviles solo se cuenta mientras quede
///   la mitad del tope diario: la medida por celdas va antes.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;

import '../../../core/ai.dart';
import '../../../core/events.dart';
import '../../../core/imagery.dart';
import '../../../core/imint.dart';
import '../../../core/imint_detect.dart';
import '../../../core/imint_report.dart';
import '../../../core/vhr.dart';
import '../../../core/watch.dart';
import '../cases/cases_part.dart' show AssetLoader;
import '../net.dart';
import '../part.dart';
import '../store.dart';
import 'budget.dart';
import 'count10m.dart';
import 'images.dart';
import 'masks.dart';
import 'measure.dart';
import 'report.dart';
import 'scenes.dart';
import 'tiles.dart';

class ImintPart implements WatchPart, WatchListener {
  ImintPart({
    AssetLoader? load,
    this.unmetered,
    this.batchSize = 8,
    this.maxPassesPerRound = 4,
    this.workFor = const Duration(seconds: 45),
    this.mobileCap = ImintBudget.defaultCap,
    this.wifiCap = defaultWifiCap,
    this.baselineTarget = 6,
    this.detectConfig = const ImintDetectConfig(),
    this.countConfig = const Count10mConfig(),
    this.countTiles = ImintCounter.defaultMaxTiles,
  }) : _load = load ?? rootBundle.loadString;

  /// 300 MB al día con una red sin medir (wifi o cable).
  static const defaultWifiCap = 300 * 1024 * 1024;

  /// Estado propio en el almacén del vigía.
  static const stateKey = 'imint';

  /// Pasadas guardadas por serie (un año de radar por órbita).
  static const keepPerSeries = 60;

  /// Escenas descartadas que se recuerdan por sitio (sin datos, nubes…).
  static const keepSkipped = 60;

  /// Los sitios que no son de prioridad 1 miran el catálogo cada 12 horas
  /// (una vuelta de cada dos): ahorra la mitad de las consultas.
  static const lookAgain = Duration(hours: 11);

  /// Una explicación automática que no salió se vuelve a intentar.
  static const retryExplain = Duration(hours: 6);

  /// Óptico en la carga inicial: puntos del centro que se miran como mucho.
  static const maxOpticalChecks = 16;

  /// Días de cambios que entran en el briefing.
  static const briefDays = 7;

  /// Dónde se guardan las medidas de un sitio (una parte por sitio).
  static String seriesPart(String siteId) => 'imint:serie:$siteId';

  /// Id de la petición de explicación: el del cambio y quién la escribe.
  static String requestId(String changeId, {required bool cloud}) => '$changeId#${cloud ? 'nube' : 'movil'}';

  /// El id del cambio de una petición (o el propio id, si no lleva marca).
  static String changeOf(String requestId) {
    final i = requestId.lastIndexOf('#');
    return i < 0 ? requestId : requestId.substring(0, i);
  }

  /// La clave de la alerta de un cambio.
  static String alertKey(String changeId) => 'imint:$changeId';

  /// La clave de la alerta de un informe.
  static String reportAlertKey(String reportId) => 'imint:informe:$reportId';

  /// Una zona activa automática dura tanto tras el cambio importante.
  static const activeFor = Duration(days: 14);

  /// Una zona activa del lado ruso o bielorruso pide alta resolución como
  /// mucho tan a menudo.
  static const cueEvery = Duration(hours: 12);

  /// Sitios propios como mucho (los añade el usuario; id «user-…»).
  static const maxUserSites = 30;

  /// Cada cuánto sale el informe, cuánto se espera a la IA y cuántos se
  /// guardan.
  static const reportEvery = Duration(hours: 48);
  static const reportWait = Duration(minutes: 10);
  static const keepReports = 20;

  /// Dónde se guardan los informes.
  static const reportsPart = 'imint:informes';

  /// Recuentos a 10 m: se cuentan las pasadas nuevas de los últimos
  /// [countDays] días (la ventana de los reflectores fijos), se guardan
  /// [keepCounts] por sitio y clase y van [chartCounts] en la serie del tablero.
  static const countDays = 60;
  static const keepCounts = 60;
  static const chartCounts = 30;

  /// Pasadas que esperan su recuento por sitio, como mucho.
  static const maxCountQueue = 12;

  /// Consultas a Overpass por lote y vuelta, como mucho (es un servicio
  /// comunitario: se reparten).
  static const maxOsmPerRound = 2;

  /// Una máscara de OSM vacía (sin plataformas o sin agua) se vuelve a pedir
  /// al cabo de tanto; la de reserva desde una pasada, como mucho tan a menudo.
  static const emptyMaskRefresh = Duration(days: 30);
  static const fallbackEvery = Duration(days: 7);

  /// Con datos móviles se cuenta solo mientras quede esta fracción del tope.
  static const countReserve = 0.5;

  /// Dónde se guardan los recuentos y las máscaras de un sitio.
  static String countsPart(String siteId) => 'imint:cuentas:$siteId';
  static String maskPart(String siteId, MaskKind kind) => 'imint:mascara:$siteId:${kind.name}';
  static String fallbackPart(String siteId) => 'imint:mascara:$siteId:agua-pasada';

  /// ¿Lo añadió el usuario?
  static bool isUserSite(String id) => id.startsWith('user-');

  /// ¿Se le puede buscar alta resolución? Solo del lado ruso o bielorruso y
  /// nunca los sitios propios.
  static bool vhrEligible(ImintSite s) =>
      !isUserSite(s.id) && (s.side == ImintSide.russia || s.side == ImintSide.belarus);

  final AssetLoader _load;

  /// ¿Va la conexión por una red sin medir? La da la app (wifi o cable).
  final Future<bool> Function()? unmetered;

  /// Sitios por recolector.
  final int batchSize;

  /// Pasadas que se miden como mucho por sitio y vuelta.
  final int maxPassesPerRound;

  /// Tiempo de trabajo de cada lote por vuelta (el módulo corta a los 90 s).
  final Duration workFor;

  /// Bytes al día con datos móviles y con wifi.
  final int mobileCap;
  final int wifiCap;

  /// Pasadas de referencia que se buscan por serie en la carga inicial.
  final int baselineTarget;
  final ImintDetectConfig detectConfig;

  /// Ajustes del recuento a 10 m y teselas por pasada como mucho.
  final Count10mConfig countConfig;
  final int countTiles;

  @override
  String get id => 'imint';

  @override
  List<Collector> get collectors => _collectors;

  /// Los sitios vigilados (los del catálogo y los propios), por prioridad.
  List<ImintSite> sites = const [];
  List<ImintSite> _catalog = const [];
  final _byId = <String, ImintSite>{};

  /// Los lotes: los sitios en zona activa primero.
  final _collectors = <_Batch>[];
  List<ImintSite> _order = const [];
  bool _catalogRead = false;
  String? _catalogNote;

  WatchStore? _from;
  Future<void>? _loading;

  final _state = <String, _SiteState>{};
  var _changes = <SiteChange>[];
  final _explained = <String, List<ImintExplanation>>{};
  final _asked = <String, DateTime>{};
  final _dirty = <String>{};
  int? _cap;

  /// Recuentos a 10 m: sitios con recuentos nuevos por evaluar, los ya
  /// leídos del almacén, si la red de esta vuelta es sin medir y cuántas
  /// consultas a Overpass le quedan al lote.
  final _countDirty = <String>{};
  final _countCache = <String, List<ObjectCount>>{};
  var _free = false;
  var _osmLeft = 0;

  /// Sitios propios, zonas activas y última petición de alta resolución.
  final _user = <String, ImintSite>{};
  final _active = <String, ImintActiveZone>{};
  final _cued = <String, DateTime>{};
  String? _userNote;

  /// Cuándo vio el vigía cada cambio por primera vez (para «nuevo»).
  final _seen = <String, DateTime>{};

  /// Informe: primera vuelta (ancla del calendario), último automático, el
  /// que espera a la IA y el que falta avisar.
  DateTime? _started;
  DateTime? _reportAuto;
  _Pending? _awaiting;
  String? _reportAlert;
  var _reports = <ImintReport>[];

  /// Lo último de la alta resolución y de la IA del móvil.
  VhrBoard? _vhr;
  AiState? _ai;

  WatchListenContext? _ctx;
  final _subs = <StreamSubscription<dynamic>>[];
  final _pending = <Future<void>>{};
  final _pictures = <String, _Pictures>{};

  // ─────────────────────────────────────────────────────── Carga ──

  /// Lee el catálogo (una vez) y lo guardado en [store].
  Future<void> load(WatchStore store) {
    final busy = _loading;
    if (busy != null && identical(_from, store)) return busy;
    _from = store;
    return _loading = _read(store);
  }

  Future<void> _read(WatchStore store) async {
    if (!_catalogRead) {
      _catalogRead = true;
      var list = const <ImintSite>[];
      try {
        final text = await _load(ImintCatalog.asset);
        list = text.trim().isEmpty ? const [] : ImintCatalog.parse(jsonDecode(text));
        _catalogNote = list.isEmpty ? 'El catálogo de sitios está vacío: el vigía por satélite no vigila nada.' : null;
      } catch (_) {
        _catalogNote = 'Falta el catálogo de sitios (${ImintCatalog.asset}): el vigía por satélite no vigila nada.';
      }
      _catalog = [for (final s in list) if (!isUserSite(s.id)) s];
    }
    try {
      _restore(store.part(stateKey));
    } catch (_) {
      // Estado ilegible: se empieza de cero (las series siguen en su sitio).
    }
    try {
      _reports = [
        for (final r in (store.part(reportsPart) as List? ?? const [])) ?ImintReport.fromJson(r),
      ]..sort((a, b) => b.at.compareTo(a.at));
    } catch (_) {
      _reports = [];
    }
    _reindex();
  }

  static int _bySite(ImintSite a, ImintSite b) {
    final p = a.priority.compareTo(b.priority);
    if (p != 0) return p;
    final z = a.zone.index.compareTo(b.zone.index);
    return z != 0 ? z : a.id.compareTo(b.id);
  }

  /// Rehace la lista de sitios (catálogo y propios) y los lotes.
  void _reindex() {
    sites = [..._catalog, ..._user.values]..sort(_bySite);
    _byId
      ..clear()
      ..addAll({for (final s in sites) s.id: s});
    _rebatch();
  }

  /// Los lotes: los sitios en zona activa primero y luego por prioridad. Los
  /// recolectores se conservan (su salud va por id); solo cambia qué sitios
  /// lleva cada uno.
  void _rebatch() {
    _order = [...sites]
      ..sort((a, b) {
        final x = _active.containsKey(a.id), y = _active.containsKey(b.id);
        if (x != y) return x ? -1 : 1;
        return _bySite(a, b);
      });
    final n = (_order.length + batchSize - 1) ~/ batchSize;
    while (_collectors.length < n) {
      _collectors.add(_Batch(this, _collectors.length + 1));
    }
    if (_collectors.length > n) _collectors.removeRange(n, _collectors.length);
  }

  /// Los sitios del lote [n] (desde 1).
  List<ImintSite> _batchSites(int n) {
    final i = (n - 1) * batchSize;
    if (i < 0 || i >= _order.length) return const [];
    return _order.sublist(i, math.min(_order.length, i + batchSize));
  }

  void _clear() {
    _state.clear();
    _changes = [];
    _countDirty.clear();
    _countCache.clear();
    _explained.clear();
    _asked.clear();
    _dirty.clear();
    _user.clear();
    _active.clear();
    _cued.clear();
    _seen.clear();
    _started = null;
    _reportAuto = null;
    _awaiting = null;
    _reportAlert = null;
    _userNote = null;
  }

  void _restore(Object? j) {
    _clear();
    if (j is! Map) return;
    for (final s in (j['user'] as List? ?? const [])) {
      if (ImintSite.fromJson(s) case final x? when isUserSite(x.id)) _user[x.id] = x;
    }
    _reindex();
    for (final e in ((j['sites'] as Map?) ?? const {}).entries) {
      if (_byId.containsKey('${e.key}')) _state['${e.key}'] = _SiteState.fromJson(e.value);
    }
    _changes = [
      for (final c in (j['changes'] as List? ?? const []))
        if (SiteChange.fromJson(c) case final x? when _byId.containsKey(x.siteId)) x,
    ];
    final ids = {for (final c in _changes) c.id};
    for (final e in ((j['explain'] as Map?) ?? const {}).entries) {
      if (!ids.contains('${e.key}')) continue;
      final list = [for (final x in (e.value as List? ?? const [])) ?ImintExplanation.fromJson(x)];
      if (list.isNotEmpty) _explained['${e.key}'] = list;
    }
    for (final e in ((j['asked'] as Map?) ?? const {}).entries) {
      final at = DateTime.tryParse('${e.value}');
      if (at != null && ids.contains('${e.key}')) _asked['${e.key}'] = at;
    }
    for (final d in (j['dirty'] as List? ?? const [])) {
      if (_byId.containsKey('$d')) _dirty.add('$d');
    }
    for (final d in (j['cdirty'] as List? ?? const [])) {
      if (_byId.containsKey('$d')) _countDirty.add('$d');
    }
    _cap = (j['cap'] as num?)?.toInt();
    for (final z in (j['active'] as List? ?? const [])) {
      if (ImintActiveZone.fromJson(z) case final x? when _byId.containsKey(x.siteId)) _active[x.siteId] = x;
    }
    DateTime? at(Object? v) => v == null ? null : DateTime.tryParse('$v');
    for (final e in ((j['cued'] as Map?) ?? const {}).entries) {
      if (at(e.value) case final t? when _byId.containsKey('${e.key}')) _cued['${e.key}'] = t;
    }
    for (final e in ((j['seen'] as Map?) ?? const {}).entries) {
      if (at(e.value) case final t? when ids.contains('${e.key}')) _seen['${e.key}'] = t;
    }
    _started = at(j['started']);
    _reportAuto = at(j['reportAuto']);
    _awaiting = _Pending.fromJson(j['pending']);
    _reportAlert = j['reportAlert'] as String?;
  }

  void _save(WatchStore store) => store.setPart(stateKey, {
    'v': 1,
    'sites': {for (final e in _state.entries) e.key: e.value.toJson()},
    'changes': [for (final c in _changes) c.toJson()],
    'explain': {
      for (final e in _explained.entries) e.key: [for (final x in e.value) x.toJson()],
    },
    'asked': {for (final e in _asked.entries) e.key: e.value.toUtc().toIso8601String()},
    if (_dirty.isNotEmpty) 'dirty': _dirty.toList(),
    if (_countDirty.isNotEmpty) 'cdirty': _countDirty.toList(),
    'cap': ?_cap,
    if (_user.isNotEmpty) 'user': [for (final s in _user.values) s.toJson()],
    if (_active.isNotEmpty) 'active': [for (final z in _active.values) z.toJson()],
    if (_cued.isNotEmpty) 'cued': {for (final e in _cued.entries) e.key: e.value.toUtc().toIso8601String()},
    if (_seen.isNotEmpty) 'seen': {for (final e in _seen.entries) e.key: e.value.toUtc().toIso8601String()},
    'started': ?_started?.toUtc().toIso8601String(),
    'reportAuto': ?_reportAuto?.toUtc().toIso8601String(),
    'pending': ?_awaiting?.toJson(),
    'reportAlert': ?_reportAlert,
  });

  void _saveReports(WatchStore store) => store.setPart(reportsPart, [for (final r in _reports) r.toJson()]);

  _SiteState _site(String id) => _state[id] ??= _SiteState();

  // ───────────────────────────────────────────────────── Medidas ──

  /// Las series guardadas de un sitio, por `seriesKey`, de la pasada más
  /// antigua a la más nueva.
  Map<String, List<SceneMeasure>> series(WatchStore store, String siteId) {
    final j = store.part(seriesPart(siteId));
    final out = <String, List<SceneMeasure>>{};
    if (j is! Map) return out;
    for (final e in j.entries) {
      final key = '${e.key}';
      final raw = e.value;
      final list = [
        if (raw is List)
          for (final m in raw) ?ImintSeriesCodec.decode(siteId, key, m),
      ]..sort((a, b) => a.at.compareTo(b.at));
      if (list.isNotEmpty) out[key] = list;
    }
    return out;
  }

  /// Guarda medidas de [site] (la misma escena sustituye a la anterior),
  /// como mucho [keepPerSeries] por serie, y apunta el sitio para analizarlo.
  void putMeasures(WatchStore store, ImintSite site, Iterable<SceneMeasure> list) {
    final old = store.part(seriesPart(site.id));
    final groups = <String, Map<String, Map<dynamic, dynamic>>>{};
    if (old is Map) {
      for (final e in old.entries) {
        final raw = e.value;
        if (raw is! List) continue;
        final g = groups['${e.key}'] = {};
        for (final m in raw) {
          if (m is Map && m['i'] is String) g[m['i'] as String] = m;
        }
      }
    }
    for (final m in list) {
      if (m.siteId != site.id) continue;
      (groups[m.seriesKey] ??= {})[m.sceneId] = ImintSeriesCodec.encode(m);
    }
    DateTime at(Map<dynamic, dynamic> m) => DateTime.tryParse('${m['t']}') ?? DateTime.utc(1970);
    final out = <String, Object?>{};
    var total = 0;
    DateTime? s1, s2;
    for (final e in groups.entries) {
      if (e.value.isEmpty) continue;
      final sorted = e.value.values.toList()..sort((a, b) => at(a).compareTo(at(b)));
      final kept = sorted.length > keepPerSeries ? sorted.sublist(sorted.length - keepPerSeries) : sorted;
      out[e.key] = kept;
      total += kept.length;
      final last = at(kept.last);
      if (e.key.startsWith('s1')) {
        if (s1 == null || last.isAfter(s1)) s1 = last;
      } else if (s2 == null || last.isAfter(s2)) {
        s2 = last;
      }
    }
    store.setPart(seriesPart(site.id), out);
    _site(site.id)
      ..scenes = total
      ..lastS1 = s1
      ..lastS2 = s2;
    _dirty.add(site.id);
  }

  // ──────────────────────────────────────────────────── Recoger ──

  /// El tope del día según la red: con wifi, [wifiCap]; si no, [mobileCap].
  Future<int> _capNow() async {
    var free = false;
    final f = unmetered;
    if (f != null) {
      try {
        free = await f();
      } catch (_) {}
    }
    _free = free;
    return _cap = free ? wifiCap : mobileCap;
  }

  Future<void> _collect(List<ImintSite> batch, CollectContext c) async {
    await load(c.store);
    final store = c.store;
    final budget = ImintBudget(store, cap: await _capNow(), clock: () => c.now);
    if (budget.exhausted) {
      for (final s in batch) {
        _site(s.id).note = budget.message;
      }
      _save(store);
      return;
    }
    final net = budget.wrap(c.net);
    final clock = Stopwatch()..start();
    _osmLeft = maxOsmPerRound;
    // Primero las zonas activas y luego los que llevan más tiempo sin
    // mirarse: si el lote no da para todos, la próxima vuelta empieza por
    // los que quedaron.
    final order = [...batch]
      ..sort((a, b) {
        final x = isActive(a.id, c.now), y = isActive(b.id, c.now);
        if (x != y) return x ? -1 : 1;
        final ta = _state[a.id]?.tried, tb = _state[b.id]?.tried;
        if (ta != tb) {
          if (ta == null) return -1;
          if (tb == null) return 1;
          return ta.compareTo(tb);
        }
        return a.priority.compareTo(b.priority);
      });
    WatchNetError? failed;
    var ok = 0;
    for (final site in order) {
      if (clock.elapsed >= workFor) break;
      try {
        await _collectSite(site, net, store, c.now, clock);
        await _countSite(site, net, store, c.now, clock, budget);
        ok++;
      } on ImintBudgetExceeded catch (e) {
        _site(site.id).note = e.message;
        _save(store);
        return;
      } on WatchNetError catch (e) {
        _site(site.id).note = 'Planetary Computer no respondió ($e): se reintenta en la próxima vuelta.';
        failed = e;
      } catch (e) {
        _site(site.id).note = 'Fallo al medir ($e): se reintenta en la próxima vuelta.';
      }
      _save(store);
    }
    // Si no salió ningún sitio, que la salud del lote lo apunte.
    if (ok == 0 && failed != null) throw failed;
  }

  Future<void> _collectSite(ImintSite site, WatchNet net, WatchStore store, DateTime now, Stopwatch clock) async {
    final st = _site(site.id)..tried = now;
    if (st.queue.isEmpty) {
      final looked = st.looked;
      // Las zonas activas miran el catálogo en cada vuelta, sea cual sea su prioridad.
      final slow = site.priority > 1 && !isActive(site.id, now);
      if (st.loaded && slow && looked != null && now.difference(looked) < lookAgain) return;
      final plan = await _plan(site, st, store, net, now);
      st
        ..looked = now
        ..queue = plan;
      if (!st.loaded) st.planned = plan.length;
      if (plan.isEmpty) {
        st
          ..loaded = true
          ..note = st.scenes == 0 ? 'Sin pasadas útiles en los últimos ${detectConfig.baselineDays} días.' : null;
        return;
      }
    }
    final cut = now.subtract(Duration(days: detectConfig.baselineDays));
    st.queue.removeWhere((p) => p.at.isBefore(cut));
    final measurer = ImintMeasurer(net);
    var done = 0, useless = 0;
    while (st.queue.isNotEmpty && done + useless < maxPassesPerRound && clock.elapsed < workFor) {
      final p = st.queue.first;
      SceneMeasure? m;
      try {
        m = await measurer.measure(site, p);
      } on ImintBudgetExceeded {
        rethrow;
      } on WatchNetError catch (e) {
        // Un error del servidor con la misma pasada tres vueltas seguidas: se deja.
        if (e.status == null || ++st.fails < 3) rethrow;
        m = null;
      } catch (_) {
        m = null; // datos ilegibles: no se reintenta
      }
      st
        ..queue.removeAt(0)
        ..fails = 0;
      if (m == null || !_usable(m)) {
        st.skip(p.id);
        useless++;
      } else {
        putMeasures(store, site, [m]);
        done++;
        _queueCount(site, st, p, now);
      }
      _save(store);
    }
    if (st.queue.isEmpty) st.loaded = true;
    if (!st.loaded) {
      st.note = 'Carga inicial: ${st.planned - st.queue.length} de ${st.planned} pasadas medidas; sigue en la próxima vuelta.';
    } else if (st.queue.isNotEmpty) {
      st.note = 'Quedan ${st.queue.length} pasadas por medir en la próxima vuelta.';
    } else {
      st.note = done == 0 && useless > 0 ? 'Pasadas sin datos útiles (fuera del recuadro, nubes o nieve).' : null;
    }
  }

  bool _usable(SceneMeasure m) =>
      m.valid >= detectConfig.minValid &&
      (m.sensor == ImintSensor.s1 || (m.cloud <= detectConfig.maxCloud && m.snow <= detectConfig.maxSnow));

  /// Lo que se ve mejor en óptico: con alguna de estas señales, el sitio
  /// también se mide con Sentinel-2.
  static const opticalSignals = {
    ImintSignal.construction,
    ImintSignal.clearing,
    ImintSignal.aircraft,
    ImintSignal.flooding,
    ImintSignal.fire,
  };

  static bool _wantsOptical(ImintSite s) => s.signals.any(opticalSignals.contains);

  /// Qué medir en este sitio, lo más antiguo primero.
  Future<List<ImintPass>> _plan(ImintSite site, _SiteState st, WatchStore store, WatchNet net, DateTime now) async {
    final have = series(store, site.id);
    final seen = {
      for (final l in have.values)
        for (final m in l) m.sceneId,
      ...st.skipped,
    };
    final scenes = ImintScenes(net);
    final optical = _wantsOptical(site);
    final start = now.subtract(Duration(days: detectConfig.baselineDays));
    final recent = now.subtract(Duration(days: detectConfig.gapDays));
    if (!st.loaded) {
      // Carga inicial repartida.
      final found = await scenes.find(site, from: start, to: now, seen: seen, tracks: st.tracks, optical: false);
      st.tracks = found.tracks;
      final byKey = <String, List<ImintPass>>{};
      for (final p in found.radar) {
        (byKey[p.seriesKey] ??= []).add(p);
      }
      final out = <ImintPass>[
        for (final e in byKey.entries) ..._spread(e.value, have[e.key] ?? const [], start, recent),
        if (optical) ...await _opticalPlan(scenes, site, st, have['s2'] ?? const [], seen, start, recent, now),
      ];
      return out..sort((a, b) => a.at.compareTo(b.at));
    }
    // Solo lo nuevo: desde la última medida menos 10 días (el catálogo a
    // veces publica tarde).
    DateTime? last;
    for (final l in have.values) {
      if (last == null || l.last.at.isAfter(last)) last = l.last.at;
    }
    var from = (last ?? recent).subtract(const Duration(days: 10));
    if (from.isBefore(start)) from = start;
    final found = await scenes.find(site, from: from, to: now, seen: seen, tracks: st.tracks, optical: optical);
    st.tracks = found.tracks;
    for (final s in found.skipped) {
      if (!s.retry) st.skip(s.id);
    }
    return found.all;
  }

  /// Radar de una pista: las de referencia que falten, repartidas entre
  /// [start] y [recent], y todas las recientes.
  List<ImintPass> _spread(List<ImintPass> passes, List<SceneMeasure> have, DateTime start, DateTime recent) {
    final got = have.where((m) => !m.at.isBefore(start) && m.at.isBefore(recent)).length;
    return [
      ...spread([for (final p in passes) if (p.at.isBefore(recent)) p], baselineTarget - got, start, recent),
      for (final p in passes)
        if (!p.at.isBefore(recent)) p,
    ];
  }

  /// [n] pasadas repartidas en el tiempo entre [from] y [to]: la más cercana
  /// al centro de cada tramo. Lo más antiguo primero.
  static List<ImintPass> spread(List<ImintPass> passes, int n, DateTime from, DateTime to) {
    if (n <= 0 || passes.isEmpty) return const [];
    if (passes.length <= n) return [...passes]..sort((a, b) => a.at.compareTo(b.at));
    final step = to.difference(from) ~/ n;
    final left = [...passes];
    final out = <ImintPass>[];
    for (var k = 0; k < n && left.isNotEmpty; k++) {
      final target = from.add(step * k + step ~/ 2);
      int gap(ImintPass p) => p.at.difference(target).inSeconds.abs();
      left.sort((a, b) => gap(a).compareTo(gap(b)));
      out.add(left.removeAt(0));
    }
    return out..sort((a, b) => a.at.compareTo(b.at));
  }

  /// Óptico en la carga inicial: las recientes despejadas en el centro y, en
  /// cada tramo de la referencia, la menos nublada que esté despejada.
  Future<List<ImintPass>> _opticalPlan(
    ImintScenes scenes,
    ImintSite site,
    _SiteState st,
    List<SceneMeasure> have,
    Set<String> seen,
    DateTime start,
    DateTime recent,
    DateTime now,
  ) async {
    final all = [
      for (final p in await scenes.opticalPasses(site, start, now))
        if (!p.items.any(seen.contains)) p,
    ];
    var checks = 0;
    Future<bool> clear(ImintPass p) async {
      checks++;
      try {
        final why = await scenes.centerProblem(site, p);
        if (why != null) st.skip(p.id);
        return why == null;
      } on ImintBudgetExceeded {
        rethrow;
      } on WatchNetError {
        return false; // se vuelve a mirar en otra vuelta
      }
    }

    final out = <ImintPass>[];
    final fresh = [for (final p in all) if (!p.at.isBefore(recent)) p]..sort((a, b) => b.at.compareTo(a.at));
    for (final p in fresh) {
      if (checks >= maxOpticalChecks) break;
      if (await clear(p)) out.add(p);
    }
    final need = baselineTarget - have.where((m) => !m.at.isBefore(start) && m.at.isBefore(recent)).length;
    if (need <= 0) return out;
    final step = recent.difference(start) ~/ need;
    for (var k = 0; k < need; k++) {
      final a = start.add(step * k);
      final b = k == need - 1 ? recent : start.add(step * (k + 1));
      final slot = [for (final p in all) if (!p.at.isBefore(a) && p.at.isBefore(b)) p]
        ..sort((x, y) => (x.cloud ?? 100).compareTo(y.cloud ?? 100));
      for (final p in slot.take(2)) {
        if (checks >= maxOpticalChecks) break;
        if (await clear(p)) {
          out.add(p);
          break;
        }
      }
    }
    return out;
  }

  // ───────────────────────────────────────────── Recuentos a 10 m ──

  /// Apunta una pasada recién medida para contarla (si el sitio cuenta algo y
  /// es de los últimos [countDays] días).
  void _queueCount(ImintSite site, _SiteState st, ImintPass p, DateTime now) {
    if (Count10m.classesFor(site).isEmpty || p.at.isBefore(now.subtract(const Duration(days: countDays)))) return;
    st.countQueue
      ..removeWhere((q) => q.id == p.id)
      ..add(p);
    if (st.countQueue.length > maxCountQueue) st.countQueue.removeRange(0, st.countQueue.length - maxCountQueue);
  }

  /// Cuenta las pasadas que esperan, lo más antiguo primero, mientras quede
  /// tiempo y (con datos móviles) la mitad del tope diario.
  Future<void> _countSite(
    ImintSite site,
    WatchNet net,
    WatchStore store,
    DateTime now,
    Stopwatch clock,
    ImintBudget budget,
  ) async {
    final classes = Count10m.classesFor(site);
    final st = _state[site.id];
    if (classes.isEmpty || st == null) return;
    st.countQueue.removeWhere((p) => p.at.isBefore(now.subtract(const Duration(days: countDays))));
    if (st.countQueue.isEmpty) return;
    bool short() => !_free && budget.left < budget.cap * countReserve;
    if (short()) {
      st.countNote =
          'Recuentos a 10 m en espera (${st.countQueue.length} pasadas): con datos móviles solo se cuenta mientras '
          'quede la mitad del tope diario.';
      return;
    }
    final counter = ImintCounter(net, cfg: countConfig, maxTiles: countTiles);
    final masks = <VhrClass, SiteMask?>{};
    final notes = <String>[];
    try {
      for (final cls in classes) {
        masks[cls] = await _mask(site, Count10m.maskFor(cls), net, store, now, st, notes);
      }
      while (st.countQueue.isNotEmpty && clock.elapsed < workFor && !short()) {
        final p = st.countQueue.first;
        var any = false;
        for (final cls in classes) {
          var mask = masks[cls];
          if (mask == null && cls == VhrClass.ship) {
            mask = masks[cls] = await _fallback(site, counter, p, store, now, st);
          }
          if (mask == null) continue;
          any = true;
          final r = await counter.count(site, p, mask, cls);
          final got = r.count;
          if (got != null) {
            putCount(store, site, got);
          } else if (r.skip case final why?) {
            notes.add('${p.label}: $why');
          }
        }
        // Sin ninguna máscara, la pasada espera (hasta $countDays días).
        if (!any) break;
        st
          ..countQueue.removeAt(0)
          ..countFails = 0;
        _save(store);
      }
    } on ImintBudgetExceeded {
      rethrow;
    } on WatchNetError catch (e) {
      // La misma pasada falla tres vueltas seguidas: se deja.
      if (++st.countFails >= 3 && st.countQueue.isNotEmpty) {
        st
          ..countQueue.removeAt(0)
          ..countFails = 0;
      }
      notes.add('Fallo al contar ($e): se reintenta en la próxima vuelta.');
    }
    st.countNote = notes.isEmpty ? null : notes.last;
    _save(store);
  }

  /// La máscara de OpenStreetMap de [kind] (la guardada si vale; si no, se
  /// pide a Overpass) o, para el agua, la de reserva sacada de una pasada.
  /// Null si no hay ninguna que sirva.
  Future<SiteMask?> _mask(
    ImintSite site,
    MaskKind kind,
    WatchNet net,
    WatchStore store,
    DateTime now,
    _SiteState st,
    List<String> notes,
  ) async {
    final grid = Count10m.gridOf(site);
    var osm = _storedMask(store, maskPart(site.id, kind), site, grid);
    final fresh = osm != null && now.difference(osm.at) < (osm.isEmpty ? emptyMaskRefresh : OsmMasks.refresh);
    final tried = st.maskTried[kind.name];
    if (!fresh && _osmLeft > 0 && (tried == null || now.difference(tried) >= OsmMasks.retry)) {
      _osmLeft--;
      st.maskTried[kind.name] = now;
      try {
        osm = await OsmMasks.fetch(net, site, kind, grid, now);
        store.setPart(maskPart(site.id, kind), osm.toJson());
      } on ImintBudgetExceeded {
        rethrow;
      } on WatchNetError catch (e) {
        notes.add('OpenStreetMap (Overpass) no respondió ($e): se reintenta mañana.');
      }
    }
    if (osm != null && !osm.isEmpty) return osm;
    if (kind == MaskKind.water) {
      final f = _storedMask(store, fallbackPart(site.id), site, grid);
      if (f != null) return f;
    }
    if (osm != null) {
      notes.add(
        kind == MaskKind.airfield
            ? 'OpenStreetMap no tiene plataformas, calles de rodaje ni pistas en el recuadro: no se cuentan aviones.'
            : 'OpenStreetMap no tiene agua en el recuadro: se saca de una pasada.',
      );
    } else if (notes.isEmpty) {
      notes.add('Sin máscara de ${kind.label} todavía: se pide a OpenStreetMap en la próxima vuelta.');
    }
    return null;
  }

  static SiteMask? _storedMask(WatchStore store, String key, ImintSite site, TileWindow grid) {
    final m = SiteMask.fromJson(site.id, store.part(key));
    return m != null && m.fits(grid) ? m : null;
  }

  /// Agua de reserva desde la pasada [p] (SCL o radar muy oscuro), como mucho
  /// cada [fallbackEvery].
  Future<SiteMask?> _fallback(
    ImintSite site,
    ImintCounter counter,
    ImintPass p,
    WatchStore store,
    DateTime now,
    _SiteState st,
  ) async {
    // Solo si OpenStreetMap ya se probó y no dio agua.
    if (st.maskTried[MaskKind.water.name] == null) return null;
    final tried = st.maskTried['pasada'];
    if (tried != null && now.difference(tried) < fallbackEvery) return null;
    st.maskTried['pasada'] = now;
    final m = await counter.waterFrom(site, p, now);
    if (m != null) store.setPart(fallbackPart(site.id), m.toJson());
    return m;
  }

  /// Los recuentos guardados de un sitio, del más antiguo al más nuevo.
  List<ObjectCount> countsOf(WatchStore store, String siteId) => _countCache[siteId] ??= [
    for (final j in (store.part(countsPart(siteId)) as List? ?? const [])) ?CountCodec.decode(siteId, j),
  ]..sort((a, b) => a.at.compareTo(b.at));

  /// Guarda un recuento (la misma escena y clase sustituye a la anterior),
  /// rehace los reflectores fijos de su serie, deja [keepCounts] por clase y
  /// apunta el sitio para buscar cambios.
  void putCount(WatchStore store, ImintSite site, ObjectCount c) {
    final list = [
      for (final x in countsOf(store, site.id))
        if (x.sceneId != c.sceneId || x.cls != c.cls) x,
      c,
    ];
    final marked = Count10m.markFixed(list, sideM: Count10m.sideM(site), cfg: countConfig);
    final kept = <ObjectCount>[];
    for (final cls in VhrClass.values) {
      final of = [for (final x in marked) if (x.cls == cls) x]..sort((a, b) => a.at.compareTo(b.at));
      kept.addAll(of.length > keepCounts ? of.sublist(of.length - keepCounts) : of);
    }
    kept.sort((a, b) => a.at.compareTo(b.at));
    store.setPart(countsPart(site.id), [for (final x in kept) CountCodec.encode(x)]);
    _countCache[site.id] = kept;
    _countDirty.add(site.id);
  }

  /// Los recuentos de un sitio para la pantalla y el informe.
  SiteCounts siteCounts(WatchStore store, ImintSite s, DateTime now) {
    final all = countsOf(store, s.id);
    final side = Count10m.sideM(s);
    final latest = <VhrClass, ObjectCount>{};
    final series = <VhrClass, List<ObjectCount>>{};
    final base = <VhrClass, double>{};
    for (final cls in Count10m.classesFor(s)) {
      final l = Count10m.latest(all, cls, sideM: side, cfg: countConfig);
      if (l == null) continue;
      latest[cls] = l;
      final of = [
        for (final c in all)
          if (c.cls == cls) c.copyWith(boxes: const []),
      ];
      series[cls] = of.length > chartCounts ? of.sublist(of.length - chartCounts) : of;
      if (Count10m.status(all, cls, now: now, cfg: countConfig).median case final m?) base[cls] = m;
    }
    return SiteCounts(siteId: s.id, latest: latest, series: series, baseline: base, note: _state[s.id]?.countNote);
  }

  Map<String, SiteCounts> _countBoard(WatchStore store, DateTime now) => {
    for (final s in sites)
      if (Count10m.classesFor(s).isNotEmpty) s.id: siteCounts(store, s, now),
  };

  /// Las celdas de la máscara de un sitio (para los cambios sin recuadros).
  List<int> _maskCells(WatchStore store, ImintSite s) {
    final grid = Count10m.gridOf(s);
    final cells = <int>{};
    for (final cls in Count10m.classesFor(s)) {
      final kind = Count10m.maskFor(cls);
      final m = _storedMask(store, maskPart(s.id, kind), s, grid) ??
          (kind == MaskKind.water ? _storedMask(store, fallbackPart(s.id), s, grid) : null);
      if (m != null) cells.addAll(m.cells);
    }
    return cells.toList()..sort();
  }

  // ──────────────────────────────────────────────────── Analizar ──

  @override
  Future<void> analyze(WatchRun run) async {
    await load(run.store);
    final now = run.now;
    _vhr = run.board.latest<VhrBoard>() ?? _vhr;
    _ai = run.board.latest<AiState>() ?? _ai;
    _started ??= now;
    var rebatch = _expire(now);
    final known = {for (final c in _changes) c.id: c};
    final fresh = <SiteChange>[];
    for (final id in _dirty.toList()) {
      final site = _byId[id];
      if (site == null) continue;
      final all = [for (final l in series(run.store, id).values) ...l];
      fresh.addAll(ImintDetector.detect(site, all, now: now, config: detectConfig));
    }
    _dirty.clear();
    for (final id in _countDirty.toList()) {
      final site = _byId[id];
      if (site == null) continue;
      fresh.addAll(
        Count10m.changes(
          site,
          countsOf(run.store, id),
          now: now,
          fallbackCells: _maskCells(run.store, site),
          cfg: countConfig,
        ),
      );
    }
    _countDirty.clear();
    _changes = [
      for (final c in ImintDetector.merge(_changes, fresh, now: now))
        if (_byId.containsKey(c.siteId)) c,
    ];
    final ids = {for (final c in _changes) c.id};
    _explained.removeWhere((k, _) => !ids.contains(k));
    _asked.removeWhere((k, _) => !ids.contains(k));
    _seen.removeWhere((k, _) => !ids.contains(k));
    for (final c in _changes) {
      // Lo que ya se conocía sin fecha (de antes de guardarla): su inicio.
      _seen.putIfAbsent(c.id, () => known.containsKey(c.id) ? c.since : now);
    }

    // Alertas: lo nuevo y lo que sube de nivel.
    final warnings = <SiteChange>[];
    for (final c in _changes) {
      if (c.level == ChangeLevel.info) continue;
      final prev = known[c.id];
      if (prev != null && prev.level.index >= c.level.index) continue;
      run.alert(alertFor(_byId[c.siteId]!, c, now, up: prev != null));
      if (c.level == ChangeLevel.warning) warnings.add(c);
    }

    // Un cambio importante nuevo activa su zona 14 días y, en el lado ruso o
    // bielorruso, pide alta resolución al momento (una vez por sitio).
    final cuedNow = <String>{};
    for (final c in warnings) {
      final s = _byId[c.siteId]!;
      rebatch = _autoActivate(s, c, now) || rebatch;
      if (vhrEligible(s) && cuedNow.add(s.id)) {
        _cued[s.id] = now;
        run.publish(VhrCue(source: 'watch', at: now, site: s, reason: cueReason(s, c), changeId: c.id));
      }
    }
    if (rebatch) _rebatch();
    _cueActive(run.publish, now);

    // La IA del móvil explica sola los cambios importantes.
    final ctx = _ctx;
    if (ctx != null) {
      for (final c in _changes) {
        if (c.level != ChangeLevel.warning) continue;
        if (_explained[c.id]?.any((x) => !x.cloud) ?? false) continue;
        final asked = _asked[c.id];
        if (asked != null && now.difference(asked) < retryExplain) continue;
        _asked[c.id] = now;
        _track(_explain(ctx, c, cloud: false, auto: true));
      }
    }

    // Informe: cada 48 h, o el que espera a la IA; su aviso, en la vuelta.
    _reportTick(run.store, run.publish, now);
    final ready = _reportAlert;
    if (ready != null) {
      _reportAlert = null;
      final r = _reports.where((x) => x.id == ready).firstOrNull;
      if (r != null) run.alert(reportAlertFor(r, now));
    }

    _save(run.store);
    run.publish(board(run.store, now));
    run.publish(BriefContribution(source: 'watch', at: now, part: id, items: brief(now)));
  }

  /// El tablero tal como está.
  ImintBoard board(WatchStore store, DateTime now) {
    final cap = _cap ?? mobileCap;
    final budget = ImintBudget(store, cap: cap, clock: () => now);
    final waiting = sites.where((s) => !(_state[s.id]?.loaded ?? false)).length;
    return ImintBoard(
      source: 'watch',
      at: now,
      sites: sites,
      status: {
        for (final s in sites)
          s.id: SiteStatus(
            siteId: s.id,
            lastS1: _state[s.id]?.lastS1,
            lastS2: _state[s.id]?.lastS2,
            scenes: _state[s.id]?.scenes ?? 0,
            note: _state[s.id]?.note,
          ),
      },
      changes: _changes,
      explanations: {for (final e in _explained.entries) e.key: List.unmodifiable(e.value)},
      usedToday: budget.used(now),
      budgetToday: cap,
      active: activeZones(now),
      lastReport: _reports.firstOrNull,
      counts: _countBoard(store, now),
      note:
          _catalogNote ??
          _userNote ??
          budget.note ??
          (waiting == 0
              ? null
              : 'Carga inicial: ${sites.length - waiting} de ${sites.length} sitios con su serie de referencia; '
                    'el resto se completa en las próximas vueltas (cada 6 horas).'),
    );
  }

  // ──────────────────────────────────────────────── Zonas activas ──

  /// Las zonas en seguimiento activo ahora: las fijadas primero.
  List<ImintActiveZone> activeZones(DateTime now) => [
    for (final z in _active.values)
      if (!_expired(z, now)) z,
  ]..sort((a, b) {
    if (a.auto != b.auto) return a.auto ? 1 : -1;
    final t = a.since.compareTo(b.since);
    return t != 0 ? t : a.siteId.compareTo(b.siteId);
  });

  /// ¿Está [siteId] en seguimiento activo?
  bool isActive(String siteId, DateTime now) {
    final z = _active[siteId];
    return z != null && !_expired(z, now);
  }

  static bool _expired(ImintActiveZone z, DateTime now) {
    final until = z.until;
    return z.auto && until != null && !now.isBefore(until);
  }

  /// Quita las automáticas caducadas (y las de sitios que ya no están).
  bool _expire(DateTime now) {
    final n = _active.length;
    _active.removeWhere((k, z) => _expired(z, now) || !_byId.containsKey(k));
    return _active.length != n;
  }

  /// Activa (o alarga) la zona de un cambio importante nuevo. Una fijada por
  /// el usuario se queda como está. True si la zona es nueva.
  bool _autoActivate(ImintSite s, SiteChange c, DateTime now) {
    final z = _active[s.id];
    if (z != null && !z.auto) return false;
    _active[s.id] = ImintActiveZone(
      siteId: s.id,
      since: z?.since ?? now,
      until: now.add(activeFor),
      auto: true,
      reason: 'Cambio importante: ${c.kind.label.toLowerCase()} desde el ${_day(c.since)}',
    );
    return z == null;
  }

  /// El motivo de la petición de alta resolución por un cambio importante.
  static String cueReason(ImintSite s, SiteChange c) => ImintDetector.isCount(c)
      ? 'Cambio importante en ${s.name}. ${c.summary} Confianza ${(c.confidence * 100).round()} %.'
      : 'Cambio importante en ${s.name}: ${c.kind.label.toLowerCase()} desde el ${_day(c.since)}, unas ${_ha(c.areaHa)} ha '
            '${ImintDetector.where(c.cells)} del recuadro (confianza ${(c.confidence * 100).round()} %).';

  /// Las zonas activas del lado ruso o bielorruso piden alta resolución como
  /// mucho cada [cueEvery].
  void _cueActive(void Function(AppEvent e) publish, DateTime now) {
    _cued.removeWhere((k, t) => !_byId.containsKey(k) || (!_active.containsKey(k) && now.difference(t) >= cueEvery));
    for (final z in activeZones(now)) {
      final s = _byId[z.siteId];
      if (s == null || !vhrEligible(s)) continue;
      final last = _cued[s.id];
      if (last != null && now.difference(last) < cueEvery) continue;
      _cued[s.id] = now;
      final c = _changes.where((x) => x.siteId == s.id && x.level != ChangeLevel.info).firstOrNull;
      final why = z.reason.trim().replaceAll(RegExp(r'[.\s]+$'), '');
      publish(
        VhrCue(
          source: 'watch',
          at: now,
          site: s,
          reason: 'Zona activa (${z.auto ? 'automática' : 'fijada'})${why.isEmpty ? '' : '. $why'}.',
          changeId: c?.id,
        ),
      );
    }
  }

  // ──────────────────────────────────────────────────────── Informe ──

  /// Los informes guardados, el más nuevo primero.
  List<ImintReport> get reports => List.unmodifiable(_reports);

  void _reportTick(WatchStore store, void Function(AppEvent e) publish, DateTime now) {
    final p = _awaiting;
    if (p != null) {
      if (p.draft == null) {
        // Tras reiniciar, la petición se perdió con la IA: se vuelve a pedir.
        _request(store, publish, now, id: p.id, demand: p.demand);
      } else if (now.difference(p.at) >= reportWait) {
        // La IA no respondió a tiempo: reglas.
        _finish(store, publish, now, why: 'la IA del móvil no respondió en ${reportWait.inMinutes} minutos.');
      }
      return;
    }
    final anchor = _reportAuto ?? _started ?? now;
    if (sites.isEmpty || now.difference(anchor) < reportEvery) return;
    _reportAuto = now;
    _request(store, publish, now);
  }

  /// Reúne los hechos y pide el texto a la IA del móvil.
  void _request(WatchStore store, void Function(AppEvent e) publish, DateTime now, {String? id, bool demand = false}) {
    final draft = _draft(store, id ?? _reportId(now), now);
    _awaiting = _Pending(draft.id, now, demand: demand, draft: draft);
    if (_ai?.supported == false) {
      // Este móvil no puede con la IA: reglas al momento.
      _finish(store, publish, now, why: 'este móvil no puede ejecutar la IA local.');
      return;
    }
    _save(store);
    publish(ImintReportTextRequest(source: 'watch', at: now, id: draft.id, factsJson: draft.factsJson));
  }

  /// Monta el informe con el texto de la IA (validado) o con las reglas, lo
  /// guarda y lo publica. El aviso sale en la vuelta siguiente.
  void _finish(
    WatchStore store,
    void Function(AppEvent e) publish,
    DateTime now, {
    String? text,
    String? by,
    String? why,
  }) {
    final p = _awaiting;
    if (p == null) return;
    _awaiting = null;
    final draft = p.draft ?? _draft(store, p.id, now);
    final valid = text == null || text.trim().isEmpty ? null : draft.validate(text);
    final report = draft.build(
      text: valid,
      by: by,
      why: why ?? (valid == null && text != null ? 'la IA no devolvió el JSON pedido.' : null),
    );
    _reports = [
      report,
      for (final r in _reports)
        if (r.id != report.id) r,
    ];
    if (_reports.length > keepReports) _reports = _reports.sublist(0, keepReports);
    _reportAlert = report.id;
    _saveReports(store);
    _save(store);
    publish(ImintReportReady(source: 'watch', at: now, report: report));
    publish(board(store, now));
  }

  ImintReportDraft _draft(WatchStore store, String id, DateTime now) {
    final cap = _cap ?? mobileCap;
    return ImintReportDraft.compose(
      id: id,
      at: now,
      sites: [
        for (final s in sites)
          ImintReportSite(site: s, scenes: _state[s.id]?.scenes ?? 0, lastPass: _lastPass(_state[s.id])),
      ],
      changes: _changes,
      seen: _seen,
      active: activeZones(now),
      vhr: _vhr,
      reportedImages: {for (final r in _reports) ...r.imageIds},
      usedToday: ImintBudget(store, cap: cap, clock: () => now).used(now),
      budgetToday: cap,
      period: reportEvery,
      counts: _countBoard(store, now),
    );
  }

  static DateTime? _lastPass(_SiteState? st) {
    final a = st?.lastS1, b = st?.lastS2;
    if (a == null) return b;
    if (b == null) return a;
    return a.isAfter(b) ? a : b;
  }

  /// Id del informe: la hora UTC de la petición («20261223-1200»).
  String _reportId(DateTime now) {
    final u = now.toUtc();
    String two(int x) => x.toString().padLeft(2, '0');
    final base = '${u.year}${two(u.month)}${two(u.day)}-${two(u.hour)}${two(u.minute)}';
    var id = base;
    for (var i = 2; _reports.any((r) => r.id == id); i++) {
      id = '$base-$i';
    }
    return id;
  }

  /// El aviso de un informe listo: P2, de tipo «para saber».
  static IntelAlert reportAlertFor(ImintReport r, DateTime now) => IntelAlert(
    source: 'watch',
    at: now,
    key: reportAlertKey(r.id),
    priority: IntelPriority.p2,
    title: 'Informe IMINT listo',
    what: r.bluf,
    why: [
      'Periodo: del ${_stamp(r.from)} al ${_stamp(r.to)}.',
      r.by == ImintReports.rulesBy
          ? 'Escrito por reglas (sin IA), a partir de lo medido.'
          : 'Escrito por ${r.by} y validado contra lo medido.',
      'Confianza: ${r.confidence.label}.',
    ],
    meaning:
        'El análisis de cada 2 días del vigía por satélite: cambios medidos a 10 m, zonas en seguimiento activo y '
        'recuentos de alta resolución revisados. No dice intenciones: lo que se ve puede ser defensa, maniobras, '
        'señuelos o una exhibición.',
    actions: const ['Abre el vigía por satélite para leer el informe entero.'],
    dimension: Dimension.imagery,
    basis: [r.id],
    level: ChangeLevel.info.index,
  );

  /// La alerta de un cambio: qué, dónde, desde cuándo, qué significa y qué
  /// no se puede saber.
  static IntelAlert alertFor(ImintSite s, SiteChange c, DateTime now, {bool up = false}) {
    final passes = (c.measures['passes'] ?? 0).toInt();
    final baseline = (c.measures['baseline'] ?? 0).toInt();
    final track = c.track;
    final count = ImintDetector.isCount(c);
    return IntelAlert(
      source: 'watch',
      at: now,
      key: alertKey(c.id),
      priority: c.level == ChangeLevel.warning ? IntelPriority.p1 : IntelPriority.p2,
      originKeys: const {'satelite'},
      topic: 'military',
      title: up
          ? 'Sube a «${c.level.label.toLowerCase()}»: ${c.kind.label.toLowerCase()} en ${s.name}'
          : '${c.kind.label} en ${s.name}',
      what:
          '${s.name} (${s.kind.label.toLowerCase()}; ${s.zone.label}, lado ${s.side.label}). ${c.summary} '
          'Última pasada que lo confirma: ${_day(c.at)}.',
      why: [
        if (count)
          'Recuento automático a 10 m con ${c.sensor.label}: $passes pasadas seguidas fuera de lo normal frente a '
              '$baseline de referencia (hace falta una diferencia de al menos ${_num(c.measures['umbral'] ?? 3)}).'
        else
          'Medido con ${c.sensor.label}${track == null ? '' : ' (órbita ${_trackName(track)})'}: '
              '$passes pasadas recientes frente a $baseline de referencia, en ${c.cells.length} celdas de 64.',
        'Confianza de la medida: ${(c.confidence * 100).round()} %.',
        if (s.why.trim().isNotEmpty) 'Por qué se vigila: ${s.why.trim()}',
      ],
      meaning: count
          ? '${c.kind.meaning} ${ImintReports.countLimitation} Tampoco se ve lo que está en hangares, ni de quién es, '
                'ni para qué; un vehículo grande o una grúa nueva pueden dar el mismo eco.'
          : '${c.kind.meaning} Con imágenes de 10 m no se puede saber cuántos vehículos hay ni de qué tipo, qué unidad '
                'es ni con qué intención; también puede ser una obra civil, maniobras, la agricultura o el tiempo.',
      actions: const ['Abre el vigía por satélite para ver el antes y el después y la explicación.'],
      dimension: Dimension.imagery,
      basis: [c.id],
      url: s.sources.firstOrNull,
      level: c.level.index,
    );
  }

  /// Aporte al bloque del flanco este: los cambios importantes y para
  /// vigilar de los últimos días.
  List<BriefItem> brief(DateTime now) {
    final out = <BriefItem>[];
    for (final c in _changes) {
      if (c.level == ChangeLevel.info || now.difference(c.at).inDays > briefDays) continue;
      final s = _byId[c.siteId];
      if (s == null) continue;
      final warning = c.level == ChangeLevel.warning;
      out.add(
        BriefItem(
          section: BriefSection.eastFlank,
          text: ImintDetector.isCount(c)
              ? 'Satélite, ${s.name} (${s.zone.label}, lado ${s.side.label}): ${c.summary} '
                    '(${c.level.label.toLowerCase()}; recuento automático a 10 m, sin interpretar).'
              : 'Satélite, ${s.name} (${s.zone.label}, lado ${s.side.label}): ${c.kind.label.toLowerCase()} desde el '
                    '${_day(c.since)}, unas ${_ha(c.areaHa)} ha ${ImintDetector.where(c.cells)} del recuadro '
                    '(${c.level.label.toLowerCase()}; es lo medido, sin interpretar).',
          at: c.at,
          weight: warning ? 0.65 + 0.25 * c.confidence : 0.35 + 0.2 * c.confidence,
          basis: [c.id],
          url: s.sources.firstOrNull,
          bloc: Bloc.intl,
          confidence: c.confidence >= 0.8
              ? Confidence.high
              : (c.confidence >= 0.6 ? Confidence.moderate : Confidence.low),
        ),
      );
    }
    out.sort((a, b) => b.weight.compareTo(a.weight));
    return out.take(6).toList();
  }

  static String _day(DateTime d) {
    final u = d.toUtc();
    return '${u.day}/${u.month}/${u.year}';
  }

  static String _stamp(DateTime d) {
    final u = d.toUtc();
    String two(int x) => x.toString().padLeft(2, '0');
    return '${_day(u)} ${two(u.hour)}:${two(u.minute)} UTC';
  }

  static String _ha(double ha) => ha >= 20 ? '${(ha / 10).round() * 10}' : '${math.max(1, ha.round())}';

  static String _num(num x) => x == x.roundToDouble() ? '${x.round()}' : x.toStringAsFixed(1).replaceAll('.', ',');

  static String _trackName(String t) {
    final i = t.indexOf(':');
    if (i < 0) return t;
    final dir = switch (t.substring(0, i)) {
      'asc' => 'ascendente',
      'desc' => 'descendente',
      _ => '',
    };
    return '${dir.isEmpty ? '' : '$dir '}${t.substring(i + 1)}';
  }

  // ───────────────────────────────────────────── Bus (pantalla, IA) ──

  @override
  void attach(WatchListenContext c) {
    _ctx = c;
    _track(load(c.store));
    _subs
      ..add(c.bus.on<ImintAsk>().listen((e) => _track(_ask(c, e))))
      ..add(c.bus.on<ImintExplainResult>().listen((e) => _track(_result(c, e))))
      ..add(c.bus.on<ImintActivate>().listen((e) => _track(_activate(c, e))))
      ..add(c.bus.on<ImintUserSite>().listen((e) => _track(_userSite(c, e))))
      ..add(c.bus.on<ImintReportNow>().listen((_) => _track(_reportNow(c))))
      ..add(c.bus.on<ImintReportTextResult>().listen((e) => _track(_reportText(c, e))))
      ..add(c.bus.on<VhrBoard>().listen((e) => _vhr = e))
      ..add(c.bus.on<AiState>().listen((e) => _ai = e));
  }

  @override
  Future<void> detach() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    _ctx = null;
  }

  /// Termina cuando no queda nada en marcha (imágenes, peticiones).
  Future<void> settled() async {
    while (_pending.isNotEmpty) {
      await Future.wait(_pending.toList());
    }
  }

  void _track(Future<void> f) {
    final g = f.then<void>((_) {}, onError: (Object _) {});
    _pending.add(g);
    unawaited(g.whenComplete(() => _pending.remove(g)));
  }

  Future<void> _ask(WatchListenContext ctx, ImintAsk e) async {
    await load(ctx.store);
    final c = _changes.where((x) => x.id == e.changeId).firstOrNull;
    if (c == null) {
      ctx.bus.publish(
        ImintExplainResult(
          source: 'watch',
          at: ctx.now(),
          id: requestId(e.changeId, cloud: e.cloud),
          failed: 'Ese cambio ya no está en la lista del vigía por satélite (lleva más de 60 días sin verse).',
        ),
      );
      return;
    }
    await _explain(ctx, c, cloud: e.cloud, auto: false);
  }

  /// Prepara el antes y el después y pide la explicación. Nunca lanza: si
  /// lo pidió la pantalla y falla, lo dice en un resultado con `failed`.
  Future<void> _explain(WatchListenContext ctx, SiteChange c, {required bool cloud, required bool auto}) async {
    final rid = requestId(c.id, cloud: cloud);
    try {
      final site = _byId[c.siteId];
      if (site == null) throw const _Problem('El sitio de este cambio ya no está en el catálogo.');
      final p = await _picturesOf(ctx, site, c);
      ctx.bus.publish(
        ImintExplainRequest(
          source: 'watch',
          at: ctx.now(),
          id: rid,
          site: site,
          change: c,
          before: p.before,
          after: p.after,
          beforeLabel: p.beforeLabel,
          afterLabel: p.afterLabel,
          cloud: cloud,
        ),
      );
    } catch (e) {
      if (auto) return; // se reintenta en unas horas
      ctx.bus.publish(ImintExplainResult(source: 'watch', at: ctx.now(), id: rid, failed: _why(e)));
    }
  }

  static String _why(Object e) => switch (e) {
    ImintBudgetExceeded(:final message) =>
      '$message Las imágenes de antes y después se podrán bajar mañana o con wifi.',
    WatchNetError() => 'No se pudieron bajar las imágenes de antes y después ($e). Prueba más tarde.',
    _Problem(:final message) => message,
    _ => 'No se pudieron preparar las imágenes de antes y después ($e).',
  };

  Future<_Pictures> _picturesOf(WatchListenContext ctx, ImintSite site, SiteChange c) async {
    final beforeId = c.beforeScene, afterId = c.afterScene;
    if (beforeId == null || afterId == null) {
      throw const _Problem('Este cambio no tiene pasadas de antes y después que enseñar.');
    }
    final key = '${c.siteId}|$beforeId|$afterId|${c.cells.join(',')}';
    final cached = _pictures[key];
    if (cached != null) return cached;
    final store = ctx.store;
    final list = series(store, site.id)[c.sensor == ImintSensor.s1 ? 's1:${c.track ?? '?'}' : 's2'] ?? const [];
    ImintPass pass(String scene, DateTime? at) {
      final m = list.where((m) => m.sceneId == scene).firstOrNull;
      if (m != null) return ImintPass.fromMeasure(m);
      if (at == null) throw const _Problem('Ya no quedan guardadas las pasadas de antes y después de este cambio.');
      return ImintPass(
        sensor: c.sensor,
        at: at,
        items: [scene],
        track: c.track,
        offset: !at.isBefore(PlanetaryComputer.offsetSince),
      );
    }

    final before = pass(beforeId, c.beforeAt), after = pass(afterId, c.afterAt);
    final budget = ImintBudget(store, cap: await _capNow(), clock: ctx.now);
    final imgs = await ImintImages(budget.wrap(ctx.net)).change(site, before, after, c.cells);
    final p = _Pictures(imgs.before, imgs.after, before.label, after.label);
    _pictures[key] = p;
    while (_pictures.length > 4) {
      _pictures.remove(_pictures.keys.first);
    }
    return p;
  }

  Future<void> _result(WatchListenContext ctx, ImintExplainResult r) async {
    final x = r.explanation;
    if (x == null) return;
    await load(ctx.store);
    final id = changeOf(r.id);
    if (!_changes.any((c) => c.id == id)) return;
    // Una del móvil y una de la nube: la nueva sustituye a la de su tipo.
    _explained[id] = [
      for (final old in _explained[id] ?? const <ImintExplanation>[])
        if (old.cloud != x.cloud) old,
      x,
    ]..sort((a, b) => (a.cloud ? 1 : 0).compareTo(b.cloud ? 1 : 0));
    final store = ctx.store;
    _save(store);
    ctx.bus.publish(board(store, ctx.now()));
  }

  /// Fijar o quitar una zona activa (la pantalla).
  Future<void> _activate(WatchListenContext ctx, ImintActivate e) async {
    await load(ctx.store);
    final now = ctx.now();
    if (e.active) {
      if (!_byId.containsKey(e.siteId)) return;
      final why = e.reason.trim();
      _active[e.siteId] = ImintActiveZone(
        siteId: e.siteId,
        since: isActive(e.siteId, now) ? _active[e.siteId]!.since : now,
        reason: why.isEmpty ? 'Fijada por el usuario' : why,
      );
    } else if (_active.remove(e.siteId) == null) {
      return;
    }
    _rebatch();
    _cueActive(ctx.bus.publish, now);
    final store = ctx.store;
    _save(store);
    ctx.bus.publish(board(store, now));
  }

  /// Añadir, cambiar o quitar un sitio propio (la pantalla pone zona y lado).
  Future<void> _userSite(WatchListenContext ctx, ImintUserSite e) async {
    await load(ctx.store);
    final store = ctx.store;
    final id = e.site.id;
    if (!isUserSite(id)) return;
    if (e.remove) {
      if (_user.remove(id) == null) return;
      _forget(store, id);
      _userNote = null;
    } else {
      final site = _asUser(e.site);
      final old = _user[id];
      if (site == null) {
        _userNote = 'Sitio propio no válido: revisa el nombre, las coordenadas y el tamaño del recuadro (hasta 25 km).';
      } else if (old == null && _user.length >= maxUserSites) {
        _userNote = 'Tope de $maxUserSites sitios propios: quita uno para añadir otro.';
      } else {
        // Si se mueve el recuadro, su serie ya no vale.
        if (old != null && (old.lat != site.lat || old.lon != site.lon || old.halfKm != site.halfKm)) _forget(store, id);
        _user[id] = site;
        _userNote = null;
      }
    }
    _reindex();
    _save(store);
    ctx.bus.publish(board(store, ctx.now()));
  }

  /// Un sitio propio tal como se vigila: validado y con prioridad 2.
  static ImintSite? _asUser(ImintSite s) {
    final ok = ImintCatalog.parse([s.toJson()]).firstOrNull;
    if (ok == null || !isUserSite(ok.id)) return null;
    return ImintSite(
      id: ok.id,
      name: ok.name.trim(),
      zone: ok.zone,
      side: ok.side,
      kind: ok.kind,
      lat: ok.lat,
      lon: ok.lon,
      halfKm: ok.halfKm,
      why: ok.why,
      sources: ok.sources,
      signals: ok.signals,
    );
  }

  /// Olvida lo medido y lo detectado de un sitio (su serie incluida).
  void _forget(WatchStore store, String id) {
    store
      ..setPart(seriesPart(id), null)
      ..setPart(countsPart(id), null)
      ..setPart(fallbackPart(id), null);
    for (final k in MaskKind.values) {
      store.setPart(maskPart(id, k), null);
    }
    _state.remove(id);
    _dirty.remove(id);
    _countDirty.remove(id);
    _countCache.remove(id);
    final gone = {
      for (final c in _changes)
        if (c.siteId == id) c.id,
    };
    _changes = [
      for (final c in _changes)
        if (c.siteId != id) c,
    ];
    _explained.removeWhere((k, _) => gone.contains(k));
    _asked.removeWhere((k, _) => gone.contains(k));
    _seen.removeWhere((k, _) => gone.contains(k));
    _active.remove(id);
    _cued.remove(id);
    _pictures.removeWhere((k, _) => k.startsWith('$id|'));
  }

  /// «Analizar ahora»: un informe fuera de calendario (uno a la vez).
  Future<void> _reportNow(WatchListenContext ctx) async {
    await load(ctx.store);
    final p = _awaiting;
    if (p != null && p.draft != null) return; // ya hay uno esperando a la IA
    // El que se perdió al reiniciar se pide ya, con su id.
    _request(ctx.store, ctx.bus.publish, ctx.now(), id: p?.id, demand: true);
  }

  /// El texto de la IA para el informe que espera.
  Future<void> _reportText(WatchListenContext ctx, ImintReportTextResult r) async {
    await load(ctx.store);
    final p = _awaiting;
    if (p == null || p.id != r.id) return;
    final failed = r.failed?.trim();
    if (failed != null && failed.isNotEmpty) {
      _finish(ctx.store, ctx.bus.publish, ctx.now(), why: _sentence(failed));
    } else {
      _finish(ctx.store, ctx.bus.publish, ctx.now(), text: r.text ?? '', by: r.by);
    }
  }

  /// [s] con minúscula inicial y punto final, para seguir a «por reglas:».
  static String _sentence(String s) {
    final t = s.trim();
    if (t.isEmpty) return t;
    final first = t.length > 1 && t[1] == t[1].toUpperCase() ? t[0] : t[0].toLowerCase();
    final body = '$first${t.substring(1)}';
    return RegExp(r'[.!?…]$').hasMatch(body) ? body : '$body.';
  }
}

/// Un lote de sitios: un recolector lento.
class _Batch implements Collector {
  _Batch(this.part, this.n);
  final ImintPart part;
  final int n;

  /// Los sitios del lote ahora (cambian con las zonas activas y los propios).
  List<ImintSite> get sites => part._batchSites(n);

  @override
  String get id => 'imint:$n';

  @override
  Speed get speed => Speed.heavy;

  @override
  bool get heavy => true;

  @override
  List<IntelSource> get sources => [
    IntelSource(
      id: id,
      name:
          'Vigía por satélite, lote $n (${sites.take(3).map((s) => s.name).join(', ')}'
          '${sites.length > 3 ? '…' : ''})',
      bloc: Bloc.euNato,
      kind: WatchSourceKind.sensor,
      reliability: Reliability.b,
      url: PlanetaryComputer.page,
      license: 'Copernicus Sentinel (datos libres) · Microsoft Planetary Computer',
    ),
  ];

  /// Mide y guarda; no da observaciones (el análisis va en la parte).
  @override
  Future<List<Observation>> collect(CollectContext c) async {
    await part.load(c.store);
    await part._collect(sites, c);
    return const [];
  }
}

/// El informe que espera el texto de la IA.
class _Pending {
  _Pending(this.id, this.at, {this.demand = false, this.draft});
  final String id;

  /// Cuándo se pidió (cuenta el tiempo de espera).
  final DateTime at;

  /// Lo pidió el usuario («Analizar ahora»).
  final bool demand;

  /// Solo en memoria: tras reiniciar se vuelven a reunir los hechos y se pide otra vez.
  final ImintReportDraft? draft;

  Map<String, Object?> toJson() => {'id': id, 'at': at.toUtc().toIso8601String(), if (demand) 'demand': true};

  static _Pending? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String) return null;
    final at = DateTime.tryParse('${j['at']}');
    if (at == null) return null;
    return _Pending(j['id'] as String, at, demand: j['demand'] == true);
  }
}

/// Lo que se recuerda de cada sitio.
class _SiteState {
  _SiteState();

  factory _SiteState.fromJson(Object? j) {
    final s = _SiteState();
    if (j is! Map) return s;
    DateTime? at(Object? v) => v == null ? null : DateTime.tryParse('$v');
    return s
      ..lastS1 = at(j['s1'])
      ..lastS2 = at(j['s2'])
      ..tried = at(j['try'])
      ..looked = at(j['look'])
      ..scenes = (j['n'] as num?)?.toInt() ?? 0
      ..note = j['note'] as String?
      ..tracks = [for (final t in (j['tracks'] as List? ?? const [])) '$t']
      ..skipped = [for (final t in (j['skip'] as List? ?? const [])) '$t']
      ..queue = [for (final p in (j['queue'] as List? ?? const [])) ?ImintPass.fromJson(p)]
      ..loaded = j['ok'] == true
      ..planned = (j['plan'] as num?)?.toInt() ?? 0
      ..fails = (j['fails'] as num?)?.toInt() ?? 0
      ..countQueue = [for (final p in (j['cq'] as List? ?? const [])) ?ImintPass.fromJson(p)]
      ..countFails = (j['cfails'] as num?)?.toInt() ?? 0
      ..countNote = j['cnote'] as String?
      ..maskTried = {for (final e in ((j['mtry'] as Map?) ?? const {}).entries) '${e.key}': ?at(e.value)};
  }

  DateTime? lastS1;
  DateTime? lastS2;

  /// Última vez que se intentó y última que se miró el catálogo.
  DateTime? tried;
  DateTime? looked;
  int scenes = 0;
  String? note;

  /// Pistas de radar que se siguen.
  List<String> tracks = [];

  /// Escenas que no se vuelven a mirar (sin datos, nubes en el centro…).
  List<String> skipped = [];

  /// Pasadas por medir, lo más antiguo primero.
  List<ImintPass> queue = [];

  /// Carga inicial hecha.
  bool loaded = false;

  /// Pasadas de la carga inicial.
  int planned = 0;

  /// Errores del servidor seguidos con la primera pasada de la cola.
  int fails = 0;

  /// Recuentos a 10 m: pasadas medidas que esperan su recuento, fallos
  /// seguidos con la primera, por qué no se contó la última y cuándo se pidió
  /// cada máscara (a Overpass, por tipo, y la de reserva desde una pasada).
  List<ImintPass> countQueue = [];
  int countFails = 0;
  String? countNote;
  Map<String, DateTime> maskTried = {};

  void skip(String id) {
    skipped
      ..remove(id)
      ..add(id);
    if (skipped.length > ImintPart.keepSkipped) skipped.removeRange(0, skipped.length - ImintPart.keepSkipped);
  }

  Map<String, Object?> toJson() => {
    's1': ?lastS1?.toUtc().toIso8601String(),
    's2': ?lastS2?.toUtc().toIso8601String(),
    'try': ?tried?.toUtc().toIso8601String(),
    'look': ?looked?.toUtc().toIso8601String(),
    'n': scenes,
    'note': ?note,
    if (tracks.isNotEmpty) 'tracks': tracks,
    if (skipped.isNotEmpty) 'skip': skipped,
    if (queue.isNotEmpty) 'queue': [for (final p in queue) p.toJson()],
    if (loaded) 'ok': true,
    if (planned > 0) 'plan': planned,
    if (fails > 0) 'fails': fails,
    if (countQueue.isNotEmpty) 'cq': [for (final p in countQueue) p.toJson()],
    if (countFails > 0) 'cfails': countFails,
    'cnote': ?countNote,
    if (maskTried.isNotEmpty) 'mtry': {for (final e in maskTried.entries) e.key: e.value.toUtc().toIso8601String()},
  };
}

/// Antes y después de un cambio, listos para la IA.
class _Pictures {
  const _Pictures(this.before, this.after, this.beforeLabel, this.afterLabel);
  final Uint8List before;
  final Uint8List after;
  final String beforeLabel;
  final String afterLabel;
}

/// Un motivo para no poder explicar un cambio, dicho para el usuario.
class _Problem implements Exception {
  const _Problem(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Las medidas en el almacén del vigía, en JSON compacto: cada canal de una
/// pasada son 64 enteros de 16 bits en base64 (unos 600 bytes por pasada, en
/// vez de 1,5 KB con los números en texto). El sitio y el sensor salen de
/// dónde se guarda (la parte del sitio y la `seriesKey`).
abstract final class ImintSeriesCodec {
  /// Celda sin datos.
  static const _gap = -32768;

  /// Escala de main, bright y aux: radar en centésimas de dB y diezmilésimas
  /// de fracción; óptico en diezmilésimas.
  static List<double> scales(ImintSensor s) =>
      s == ImintSensor.s1 ? const [100, 10000, 100] : const [10000, 10000, 10000];

  static String pack(List<double?> v, double scale) {
    if (v.isEmpty) return '';
    final b = ByteData(v.length * 2);
    for (var i = 0; i < v.length; i++) {
      final x = v[i];
      final q = x == null || !x.isFinite ? _gap : math.max(-32767, math.min(32767, (x * scale).round()));
      b.setInt16(i * 2, q, Endian.little);
    }
    return base64Encode(b.buffer.asUint8List());
  }

  static List<double?> unpack(Object? s, double scale) {
    if (s is! String || s.isEmpty) return const [];
    final bytes = base64Decode(s);
    final b = ByteData.sublistView(bytes);
    final out = <double?>[];
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      final q = b.getInt16(i, Endian.little);
      out.add(q == _gap ? null : q / scale);
    }
    return out;
  }

  static Map<String, Object?> encode(SceneMeasure m) {
    final k = scales(m.sensor);
    return {
      'i': m.sceneId,
      't': m.at.toUtc().toIso8601String(),
      'v': (m.valid * 1000).round(),
      if (m.cloud > 0) 'c': (m.cloud * 1000).round(),
      if (m.snow > 0) 'n': (m.snow * 1000).round(),
      'm': pack(m.main, k[0]),
      if (m.bright.isNotEmpty) 'b': pack(m.bright, k[1]),
      if (m.aux.isNotEmpty) 'a': pack(m.aux, k[2]),
    };
  }

  /// La medida guardada en la serie [seriesKey] del sitio [siteId].
  static SceneMeasure? decode(String siteId, String seriesKey, Object? j) {
    if (j is! Map || j['i'] is! String) return null;
    final at = DateTime.tryParse('${j['t']}');
    if (at == null) return null;
    final radar = seriesKey.startsWith('s1');
    final sensor = radar ? ImintSensor.s1 : ImintSensor.s2;
    final k = scales(sensor);
    final track = radar && seriesKey.length > 3 ? seriesKey.substring(3) : null;
    try {
      return SceneMeasure(
        siteId: siteId,
        sceneId: j['i'] as String,
        at: at,
        sensor: sensor,
        track: track == '?' ? null : track,
        valid: ((j['v'] as num?) ?? 1000) / 1000,
        cloud: ((j['c'] as num?) ?? 0) / 1000,
        snow: ((j['n'] as num?) ?? 0) / 1000,
        main: unpack(j['m'], k[0]),
        bright: unpack(j['b'], k[1]),
        aux: unpack(j['a'], k[2]),
      );
    } on FormatException {
      return null;
    }
  }
}
