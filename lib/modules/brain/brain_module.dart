import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../../core/advice.dart';
import '../../core/ai.dart';
import '../../core/brain.dart';
import '../../core/central.dart';
import '../../core/countries.dart';
import '../../core/events.dart';
import '../../core/key_value_store.dart';
import '../../core/module.dart';
import '../../core/news.dart';
import '../../core/personal.dart';
import '../../core/situation.dart';
import '../../core/strategic_filter.dart';
import '../../core/translate.dart' show TranslationBook, TranslationVia;
import 'bus_model.dart';
import 'chain.dart';
import 'codec.dart';
import 'device.dart';
import 'net.dart';
import 'research.dart';
import 'rules.dart';
import 'seal.dart';
import 'sides.dart';
import 'tasks.dart';
import 'text.dart';

/// La inteligencia: elige lo que cabe en el móvil, lo instala con un botón y
/// trabaja sola por orden de importancia. Lo que enseña sale primero de las
/// reglas (al momento) y luego, si puede, de la IA. Nunca avisa ni pone
/// probabilidades.
class BrainModule implements SurvivalModule, CentralShare {
  BrainModule({
    KeyValueStore? store,
    DeviceProbe? device,
    BrainNet? net,
    Future<bool> Function()? unmetered,
    this._keys,
    Future<String> Function(String path)? loadAsset,
    this.every = const Duration(minutes: 3),
    this.gdeltGap = const Duration(seconds: 6),
  }) : _store = store ?? MemoryStore(),
       _device = device ?? PlatformDeviceProbe(),
       _net = net ?? HttpBrainNet(),
       _unmetered = unmetered ?? (() async => false),
       _loadAsset = loadAsset ?? rootBundle.loadString;

  final KeyValueStore _store;
  final DeviceProbe _device;
  final BrainNet _net;
  final Future<bool> Function() _unmetered;
  final Future<Map<String, String>> Function()? _keys;
  final Future<String> Function(String) _loadAsset;
  final Duration every;
  final Duration gdeltGap;

  static const storeKey = 'brain.v1';
  static const actorsAsset = 'assets/intel/actors.json';

  /// Mínimo entre dos análisis de la misma situación, si no sube de nivel.
  static const again = Duration(hours: 3);
  static const lowBattery = 20;

  @override
  String get id => 'brain';
  @override
  String get name => 'Inteligencia';
  @override
  String get description => 'Lee, compara versiones, busca y te lo explica, dentro del móvil.';
  @override
  EnergyCost get energyCost => EnergyCost.high;

  @override
  Future<Availability> checkAvailability() async => const Availability.ok();

  late ModuleContext _ctx;
  late Researcher _research;
  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _timer;
  bool _stopped = true;

  // Lo que se guarda.
  bool _on = false;
  bool _mobile = false;
  final _done = <String, ({SituationAnalysis a, String sig, DateTime at, int tier})>{};
  final _reviewed = <String>{};
  final _reports = <String>{};
  final _budget = SearchBudget();
  DateTime? _lastRun;
  int _read = 0;
  String _readDay = '';

  // Lo de ahora.
  DeviceFacts _facts = const DeviceFacts();
  BrainPlan _plan = const BrainPlan();
  bool _wifi = false;
  AiState? _ai;
  BrainState? _shown;
  String? _installError;
  DateTime? _retryAt;
  int _retries = 0;
  bool _requested = false;
  String? _requestedId;
  bool _busy = false;
  final _asks = <ResearchRequest>[];
  final _weakReports = <WeaknessReport>[];
  final _cache = <String, List<SourceClaim>>{};
  final _pages = <String, String>{};
  final _failedAt = <String, DateTime>{};
  DayDigest? _digest;
  String _digestKey = '';
  String _aiDigestKey = '';
  Map<String, ({List<String> wants, List<String> fears})> _actors = const {};

  Future<void> _saving = Future.value();

  @override
  Future<void> start(ModuleContext ctx) async {
    _ctx = ctx;
    _stopped = false;
    _research = Researcher(net: _net, budget: _budget, keys: _keys, gdeltGap: gdeltGap, clock: ctx.now);
    BrainRules.adviser = AdviceBook.forSituation;
    try {
      await AdviceBook.load(_loadAsset);
    } catch (_) {} // sin biblioteca, sin consejos: lo demás sigue
    await _load();
    await _loadActors();
    await _look();
    if (_stopped) return;
    _subs
      ..add(ctx.bus.on<BrainActivate>().listen((e) => unawaited(_activate(e))))
      ..add(ctx.bus.on<AiState>().listen(_onAi))
      ..add(ctx.bus.on<SituationBoard>().listen(_onBoard))
      ..add(ctx.bus.on<CoverageBoard>().listen((_) => _rulesDigest()))
      ..add(ctx.bus.on<PersonalState>().listen((_) => _rulesDigest()))
      ..add(ctx.bus.on<NewsBoard>().listen(_onNews))
      ..add(ctx.bus.on<WeaknessReport>().listen(_onReport))
      ..add(ctx.bus.on<ResearchRequest>().listen(_onAsk))
      ..add(ctx.bus.on<BatteryStatus>().listen((_) => _refresh()))
      ..add(ctx.bus.on<VigilTick>().listen((_) => unawaited(tick())));
    ctx.energyMode.addListener(_refresh);
    _ai = ctx.blackboard.latest<AiState>();
    // Lo que ya se había pensado, para no abrir en blanco.
    for (final d in _done.values) {
      ctx.bus.publish(d.a);
    }
    if (ctx.blackboard.latest<SituationBoard>() case final b?) _onBoard(b);
    if (ctx.blackboard.latest<NewsBoard>() case final n?) _onNews(n);
    _timer = Timer.periodic(every, (_) => unawaited(tick()));
    _ensure();
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    _timer?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    _ctx.energyMode.removeListener(_refresh);
    await _saving;
  }

  /// Público para tests: mira cómo está el móvil y sigue con lo pendiente.
  Future<void> tick() async {
    await _look();
    if (_stopped) return;
    _refresh();
  }

  void _refresh() {
    if (_stopped) return;
    _ensure();
    unawaited(_pump());
  }

  Future<void> _look() async {
    try {
      _facts = await _device.read().timeout(const Duration(seconds: 4));
    } catch (_) {}
    try {
      _wifi = await _unmetered().timeout(const Duration(seconds: 4));
    } catch (_) {
      _wifi = false;
    }
    _budget.maxBytes = _wifi ? 20 << 20 : 4 << 20;
  }

  // ── Encender ─────────────────────────────────────────────────────────

  Future<void> _activate(BrainActivate e) async {
    _on = e.on;
    _mobile = e.onMobileData;
    _installError = null;
    _retryAt = null;
    _retries = 0;
    _requested = false;
    unawaited(_save());
    await _look();
    // Si ya estaba bajando y esperando, que siga ya.
    for (final m in (_on ? _ai?.models : null)?.entries ?? const <MapEntry<String, AiModelState>>[]) {
      if (m.value.status != AiModelStatus.downloading) continue;
      _ctx.bus.publish(AiInstallRequest(source: id, at: _ctx.now(), modelId: m.key, anyNetwork: _mobile));
    }
    _refresh();
  }

  Set<String> get _installed => {
    for (final e in (_ai?.models ?? const <String, AiModelState>{}).entries)
      if (e.value.status == AiModelStatus.ready || e.value.status == AiModelStatus.working) e.key,
  };

  /// Solo cuenta el modelo que pasó la prueba (docs/INTELIGENCIA.md).
  bool get _hasWriter => _ai?.active[AiTask.intel] == BrainPlan.strong;
  bool get _ready => _on && (_ai?.supported ?? false) && _hasWriter;

  void _onAi(AiState s) {
    final had = _ready;
    _ai = s;
    if (_on) _ensure();
    if (_ready && !had) unawaited(_pump());
  }

  static String gb(int bytes) => bytes >= 1 << 30 ? '${(bytes / (1 << 30)).toStringAsFixed(1).replaceAll('.', ',')} GB' : '${(bytes / (1 << 20)).round()} MB';

  /// Lleva la instalación un paso adelante y dice cómo va.
  void _ensure() {
    if (_stopped || _busy) return;
    final ai = _ai;
    if (ai != null && !ai.supported) {
      return _say(BrainPhase.unsupported, 'Este móvil no puede con la inteligencia. Todo lo demás funciona igual, con reglas.');
    }
    final installed = _installed;
    _plan = BrainPlan.choose(_facts, installed: installed);
    // Si ya hay uno que escribe, vale aunque hoy se elegiría otro.
    if (!_on) {
      return _say(
        _plan.problem == null ? BrainPhase.off : BrainPhase.unsupported,
        _plan.problem ?? 'Actívala una vez y funciona sola, también sin conexión.',
        bytes: _plan.models.where((m) => !installed.contains(m.id)).fold(0, (s, m) => s + m.sizeBytes),
      );
    }
    if (_plan.problem case final p? when !_hasWriter) {
      return _say(p.startsWith('Falta espacio') ? BrainPhase.failed : BrainPhase.unsupported, p);
    }
    final missing = [
      for (final m in _plan.models)
        if (!installed.contains(m.id) && !(m.task != AiTask.search && _hasWriter)) m,
    ];
    if (missing.isEmpty) {
      _requested = false;
      if (!_hasWriter) {
        return _say(BrainPhase.ready, 'Activada en versión ligera: ordena y busca. Los análisis salen de reglas.', progress: 100);
      }
      final hold = _hold(urgent: false, asked: false);
      return hold == null
          ? _say(BrainPhase.ready, _lastRun == null ? 'Lista. Empieza en cuanto haya algo que leer.' : 'Al día.', progress: 100)
          : _say(BrainPhase.paused, hold, progress: 100);
    }
    if (ai == null) return _say(BrainPhase.preparing, 'Preparando…');

    // Descarga: el total de todo, no de cada pieza.
    final total = _plan.bytes;
    var got = 0.0;
    AiModelSpec? failing;
    var downloading = false;
    for (final m in _plan.models) {
      final st = ai.of(m.id);
      if (!missing.contains(m)) got += m.sizeBytes;
      if (st.status == AiModelStatus.downloading) {
        got += m.sizeBytes * st.progress / 100;
        downloading = true;
      }
      if (st.status == AiModelStatus.error && missing.contains(m)) {
        failing = m;
        _installError = st.error;
      }
    }
    final pct = total == 0 ? 0 : (got * 100 / total).floor().clamp(0, 99);
    final left = (total - got).round();
    if (downloading) {
      _requested = true;
      _retryAt = null;
      // La cola de descargas espera por algo (wifi, sitio, conexión): se dice.
      final waits = [
        for (final m in missing)
          if (ai.of(m.id).status == AiModelStatus.downloading) ?ai.of(m.id).note,
      ].firstOrNull;
      if (waits != null) return _say(BrainPhase.paused, '$waits Faltan ${gb(left)}.', progress: pct, bytes: total);
      return _say(BrainPhase.downloading, 'Descargando. Faltan ${gb(left)}.', progress: pct, bytes: total);
    }
    final now = _ctx.now();
    if (failing != null && _requested) {
      // Acaba de fallar: se reintenta sola, cada vez más espaciado.
      _requested = false;
      _retries++;
      _retryAt = now.add(Duration(minutes: const [1, 3, 10, 30][(_retries - 1).clamp(0, 3)]));
    }
    if (failing != null && _retryAt != null && now.isBefore(_retryAt!)) {
      return _say(BrainPhase.failed, plainError(_installError), progress: pct, bytes: total);
    }
    if (!_wifi && !_mobile) {
      return _say(BrainPhase.paused, 'Esperando al wifi para descargar ${gb(left)}.', progress: pct, bytes: total);
    }
    final want = failing ?? missing.first;
    if (_requested && failing == null && _requestedId == want.id) return; // pedida: aún no ha contestado
    _requested = true;
    _requestedId = want.id;
    _say(BrainPhase.downloading, 'Descargando. Faltan ${gb(left)}.', progress: pct, bytes: total);
    _ctx.bus.publish(AiInstallRequest(source: id, at: now, modelId: want.id, anyNetwork: _mobile));
  }

  /// El fallo, para una persona.
  static String plainError(String? e) {
    final t = (e ?? '').toLowerCase();
    if (RegExp('space|enospc|storage|espacio').hasMatch(t)) return 'No queda sitio en el móvil. Libera espacio: lo demás lo hace sola.';
    if (RegExp('socket|network|connection|timeout|host|unreachable|conex|resum').hasMatch(t)) {
      return 'Se cortó la descarga. Sigue sola por donde iba cuando haya conexión.';
    }
    if (RegExp('checksum|hash|sha|corrupt').hasMatch(t)) return 'Un archivo llegó dañado. Se vuelve a descargar solo.';
    return 'La descarga falló. Se vuelve a intentar sola en unos minutos.';
  }

  void _say(BrainPhase phase, String line, {int progress = 0, int bytes = 0}) {
    final s = BrainState(
      source: id,
      at: _ctx.now(),
      phase: phase,
      line: line,
      progress: progress,
      downloadBytes: bytes,
      lastRun: _lastRun,
      readToday: _today(_readDay) ? _read : 0,
      searchesToday: _today(_budget.day) ? _budget.queries : 0,
      analyses: _hasWriter || _plan.writer != null,
    );
    final o = _shown;
    if (o != null &&
        o.phase == s.phase &&
        o.line == s.line &&
        o.progress == s.progress &&
        o.downloadBytes == s.downloadBytes &&
        o.readToday == s.readToday &&
        o.searchesToday == s.searchesToday &&
        o.analyses == s.analyses &&
        o.lastRun == s.lastRun) {
      return;
    }
    _shown = s;
    _ctx.bus.publish(s);
  }

  String get _dayKey => _ctx.now().toLocal().toIso8601String().substring(0, 10);
  bool _today(String d) => d == _dayKey;

  // ── Cuándo trabaja ───────────────────────────────────────────────────

  /// Por qué no puede trabajar ahora (null: puede). Lo urgente y lo que
  /// alguien espera solo se paran por batería, calor o ahorro.
  String? _hold({required bool urgent, required bool asked}) {
    final b = _ctx.blackboard.latest<BatteryStatus>();
    final charging = b?.charging ?? false;
    if (b != null && b.level < lowBattery && !charging) return 'Descansa: batería por debajo del $lowBattery %.';
    if (_facts.hot) return 'Descansa: el móvil está caliente.';
    if (_ctx.energyMode.value == EnergyMode.saver || (_facts.powerSave && !charging)) return 'Descansa: modo ahorro.';
    if (urgent || asked || charging || _wifi) return null;
    return 'Sigue cuando cargue o haya wifi. Lo urgente, siempre.';
  }

  PersonalProfile get _profile => _ctx.blackboard.latest<PersonalState>()?.profile ?? const PersonalProfile();
  SituationBoard? get _board => _ctx.blackboard.latest<SituationBoard>();
  String get _home => Countries.byCode(_board?.home ?? 'BE')?.name ?? 'tu país';

  // ── Lo que llega ─────────────────────────────────────────────────────

  static String sig(Situation s) =>
      '${s.tier.index}|${s.closed}|${(s.origins.toList()..sort()).join(',')}|${s.evidence.where((e) => e.against).length}|${s.evidence.where((e) => e.interested).length}';

  // ── La central ───────────────────────────────────────────────────────

  /// Lo que ha escrito la IA de la central, por situación.
  final _central = <String, SituationAnalysis>{};
  Map<String, DigestItem> _centralDay = const {};
  String _centralLine = '';
  DateTime? _centralAt;
  bool get _dayFromCentral => _centralDay.isNotEmpty && _centralAt != null && _ctx.now().difference(_centralAt!) < _centralFor;
  static const _centralFor = Duration(hours: 14);

  @override
  String get centralKey => id;

  @override
  Object? centralExport(DateTime now, {required bool memory}) {
    if (memory) return null;
    final d = _digest;
    return {
      'done': [
        for (final d in _done.values)
          if (d.a.byAi) BrainCodec.analysis(d.a),
      ],
      if (d != null && d.byAi) ...{
        'line': d.line,
        'day': [
          for (final h in d.happened)
            {'t': h.text, 'e': h.effect, 's': ?h.situationId, 'at': h.at.toIso8601String(), 'n': h.origins},
        ],
      },
    };
  }

  @override
  Future<void> centralImport(Object? json, DateTime made, {required bool memory}) async {
    if (memory || json is! Map || _stopped) return;
    _central.clear();
    for (final x in (json['done'] as List? ?? const [])) {
      final a = BrainCodec.asAnalysis(x, source: 'central');
      if (a != null) _central[a.situationId] = a;
    }
    _centralAt = made;
    _centralLine = '${json['line'] ?? ''}';
    _centralDay = {
      for (final h in (json['day'] as List? ?? const []))
        if (h is Map && h['s'] is String && DateTime.tryParse('${h['at']}') != null)
          h['s'] as String: DigestItem(
            text: '${h['t']}',
            effect: '${h['e'] ?? ''}',
            situationId: h['s'] as String,
            at: DateTime.parse('${h['at']}'),
            origins: (h['n'] as num?)?.toInt() ?? 0,
          ),
    };
    _digestKey = '';
    if (_board case final b?) _onBoard(b);
  }

  /// ¿Vale lo de la central para esta situación? Mientras sea de hoy y más
  /// nuevo que lo que haya pensado este móvil.
  SituationAnalysis? _fromCentral(String id) {
    final a = _central[id];
    if (a == null || _ctx.now().difference(a.at) > _centralFor) return null;
    final mine = _done[id];
    return mine != null && mine.a.byAi && mine.a.source == this.id && mine.a.at.isAfter(a.at) ? null : a;
  }

  /// El día con las palabras de la central, si habla de lo mismo.
  DayDigest _withCentral(DayDigest d) {
    if (!_dayFromCentral) return d;
    final same = d.happened.isNotEmpty && d.happened.every((h) => _centralDay.containsKey(h.situationId));
    final first = _board?.situations.firstOrNull;
    final urgent = first != null && _urgent(first);
    return DayDigest(
      source: d.source,
      at: d.at,
      line: same && !urgent && _centralLine.isNotEmpty && !d.line.contains('ciegas') ? _centralLine : d.line,
      happened: [
        for (final h in d.happened)
          switch (_centralDay[h.situationId]) {
            // Si aquí se sabe algo más nuevo, manda lo de aquí.
            final c? when !c.at.isBefore(h.at) => DigestItem(text: c.text, effect: h.effect, situationId: h.situationId, at: h.at, origins: h.origins),
            _ => h,
          },
      ],
      advice: d.advice,
    );
  }

  void _onBoard(SituationBoard b) {
    final live = {for (final s in [...b.situations, ...b.weak, ...b.closed]) s.id};
    _done.removeWhere((k, _) => !live.contains(k));
    for (final s in b.situations) {
      if (_fromCentral(s.id) case final c?) {
        final had = _done[s.id];
        if (had == null || had.a.source != 'central' || had.a.at != c.at) {
          final a = BrainCodec.withAdvice(c, BrainRules.advice([s], _profile, _ctx.now()));
          _done[s.id] = (a: a, sig: sig(s), at: c.at, tier: s.tier.index);
          _ctx.bus.publish(a);
        } else {
          _freshAdvice(s, had);
        }
        continue;
      }
      final d = _done[s.id];
      // Lo pensado hace poco se queda aunque la IA esté apagada o arrancando
      // (la ficha dice que ha habido novedades).
      final keep = d != null && d.a.byAi && d.tier == s.tier.index && (_ready || _ctx.now().difference(d.at) < again);
      if (d != null && (keep || (d.a.byAi && d.tier == s.tier.index && d.sig == sig(s)))) {
        _freshAdvice(s, d);
        continue;
      }
      if (d != null && d.a.situationVersion == s.version && d.sig == sig(s)) continue;
      final a = BrainRules.analysis(s, _profile, _ctx.now(), interests: _interest);
      _done[s.id] = (a: a, sig: sig(s), at: _ctx.now(), tier: s.tier.index);
      _ctx.bus.publish(a);
    }
    _rulesDigest();
    unawaited(_pump());
  }

  /// El análisis vale, pero los consejos dependen de la hora y del perfil.
  void _freshAdvice(Situation s, ({SituationAnalysis a, String sig, DateTime at, int tier}) d) {
    final advice = BrainRules.advice([s], _profile, _ctx.now());
    if ([for (final x in advice) x.id].join('|') == [for (final x in d.a.advice) x.id].join('|')) return;
    final a = BrainCodec.withAdvice(d.a, advice);
    _done[s.id] = (a: a, sig: d.sig, at: d.at, tier: d.tier);
    _ctx.bus.publish(a);
  }

  /// Qué cambia el día: los asuntos que se enseñan, su nivel y el tramo
  /// (mañana, tarde o noche).
  String _keyOf(SituationBoard b) {
    final h = _ctx.now().toLocal().hour;
    final part = h < 6 ? 'n' : h < 14 ? 'm' : 't';
    return '$_dayKey$part|${[for (final s in BrainRules.today(b, _ctx.now())) '${s.id}:${s.tier.index}'].join(',')}|'
        '${_ctx.blackboard.latest<CoverageBoard>()?.line != null}';
  }

  void _rulesDigest() {
    final b = _board;
    if (b == null || _stopped) return;
    final key = _keyOf(b);
    if (_digest != null && _digest!.byAi && key == _digestKey) return;
    final d = _withCentral(BrainRules.digest(b, _profile, _ctx.now(), coverage: _ctx.blackboard.latest<CoverageBoard>()));
    final o = _digest;
    final same = o != null &&
        !o.byAi &&
        o.line == d.line &&
        [for (final h in o.happened) h.text].join() == [for (final h in d.happened) h.text].join() &&
        [for (final a in o.advice) a.id].join() == [for (final a in d.advice) a.id].join();
    _digestKey = key;
    if (same) return;
    _digest = d;
    _ctx.bus.publish(d);
  }

  void _onNews(NewsBoard n) {
    for (final st in n.stories) {
      for (final r in st.refs.take(3)) {
        final rid = 'n:${r.id}';
        if (_reports.contains(rid) || _weakReports.length >= 12 || _weakReports.any((w) => w.id == rid)) continue;
        final text = '${r.title}. ${r.summary}';
        if (!BrainRules.weakness.hasMatch(NewsDesk.fold(text)) || StrategicFilter.judge(r.title).gate == StrategicGate.drop) continue;
        _weakReports.add(WeaknessReport(source: id, at: r.at, id: rid, title: r.title, text: r.summary, outlet: r.outlet, url: r.url, lang: r.lang));
      }
    }
    unawaited(_pump());
  }

  void _onReport(WeaknessReport r) {
    if (r.source == id || _reports.contains(r.id) || _weakReports.any((w) => w.id == r.id)) return;
    _weakReports.insert(0, r);
    if (!_ready) {
      // Sin IA: lo que digan las reglas, ya.
      final p = BrainTasks.weaknessByRule(r, _ctx.now());
      if (p != null) _ctx.bus.publish(p);
    }
    unawaited(_pump());
  }

  void _onAsk(ResearchRequest r) {
    _asks.add(r);
    _ctx.bus.publish(ResearchResult(source: id, at: _ctx.now(), id: r.id, question: r.question, working: true));
    unawaited(_pump());
  }

  // ── El trabajo ───────────────────────────────────────────────────────

  BrainChain _chain({bool asked = false, bool urgent = false}) => BrainChain(
    BusModel(
      _ctx,
      asked: asked,
      hold: () => _stopped ? 'Parada.' : _hold(urgent: urgent, asked: asked),
      canGroup: () => _ai?.active[AiTask.search] != null,
    ),
    interests: _interest,
    cache: _cache,
  );

  void _working(String line) => _say(BrainPhase.working, line, progress: 100);

  static bool _urgent(Situation s) => s.tier.index >= ActionTier.act.index;

  Situation? _nextSituation({required bool urgent}) {
    final now = _ctx.now();
    for (final s in _board?.situations ?? const <Situation>[]) {
      if (_urgent(s) != urgent) continue;
      if (_failedAt[s.id] case final t? when now.difference(t) < const Duration(minutes: 30)) continue;
      if (_fromCentral(s.id) != null) continue; // ya está pensada
      final d = _done[s.id];
      if (d == null || !d.a.byAi) return s;
      if (d.sig != sig(s) && (d.tier < s.tier.index || now.difference(d.at) >= again)) return s;
    }
    return null;
  }

  /// Un trabajo cada vez, siempre el más importante de los que se pueden
  /// hacer ahora.
  Future<void> _pump() async {
    if (_busy || _stopped) return;
    _busy = true;
    var did = false;
    try {
      while (!_stopped) {
        if (_asks.isNotEmpty) {
          final r = _asks.removeAt(0);
          await _ask(r);
          did = true;
          continue;
        }
        if (!_ready) break;
        final urgentOk = _hold(urgent: true, asked: false) == null;
        if (!urgentOk) break;
        final hot = _nextSituation(urgent: true);
        if (hot != null) {
          await _analyse(hot, urgent: true);
          did = true;
          continue;
        }
        final b = _board;
        final urgentDay = b != null && BrainRules.today(b, _ctx.now()).any(_urgent);
        if (_hold(urgent: false, asked: false) != null && !urgentDay) break;
        if (b != null && !_dayFromCentral && _digestKey != _aiDigestKey && (_digest?.happened.isNotEmpty ?? false)) {
          await _writeDigest(b, urgent: urgentDay);
          did = true;
          continue;
        }
        if (_hold(urgent: false, asked: false) != null) break;
        final s = _nextSituation(urgent: false);
        if (s != null) {
          await _analyse(s);
          did = true;
          continue;
        }
        if (_weakReports.isNotEmpty) {
          await _weakness(_weakReports.removeAt(0));
          did = true;
          continue;
        }
        final w = (b?.weak ?? const <Situation>[]).where((x) => !_reviewed.contains(x.id)).firstOrNull;
        if (w != null) {
          await _signal(w);
          did = true;
          continue;
        }
        break;
      }
    } finally {
      _busy = false;
      if (!_stopped) {
        if (did) {
          _lastRun = _ctx.now();
          unawaited(_save());
        }
        _ensure();
      }
    }
  }

  /// Solo vale lo que ha traducido una IA: el traductor pequeño del móvil se
  /// equivoca más que la IA leyendo el original.
  String? _spanish(String text) => switch (_ctx.blackboard.latest<TranslationBook>()?.of(text)) {
    final e? when e.via == TranslationVia.ai && !e.doubtful => e.es,
    _ => null,
  };

  Future<void> _analyse(Situation s, {bool urgent = false}) async {
    _working('Comparando versiones: ${_cut(s.title)}');
    final now = _ctx.now();
    final before = sig(s);
    final plain = BrainRules.analysis(s, _profile, now, interests: _interest);
    try {
      final chain = _chain(urgent: urgent);
      List<SourceNote> read() => BrainRules.notes(s, board: _ctx.blackboard.latest<NewsBoard>(), pages: _pages, spanish: _spanish);
      final notes = read().where((n) => BrainRules.fits(n, s)).toList();
      // Con wifi: se abren hasta tres páginas de las que solo hay titular.
      if (_wifi) {
        for (final n in BrainChain.pick(notes, 8).where((n) => n.body.length < 120 && n.url != null).take(3)) {
          if (await _research.reader.read(n.url!) case final t?) _pages[n.id] = t;
        }
        if (_pages.length > 200) _pages.clear();
      }
      final all = read();
      final mine = all.where((n) => BrainRules.fits(n, s)).toList();
      final full = mine.isEmpty ? all : mine;
      // Lo serio, además, se busca fuera.
      var found = const <SourceNote>[];
      if (_wifi && s.tier.index >= ActionTier.prepare.index && _budget.queries < _budget.maxQueries ~/ 2) {
        final plan = (await _research.plan(s.title, chain)).take(2).toList();
        final known = {for (final n in full) n.url};
        found = [for (final n in (await _research.gather(s.title, plan)).notes) if (!known.contains(n.url)) n].take(4).toList();
      }
      final a = await chain.analyse(
        situation: s,
        notes: [...full, ...found],
        plain: plain,
        home: _home,
        at: _ctx.now(),
        found: [for (final n in found) Researcher.evidence(n)],
      );
      _countRead(full.length + found.length);
      if (a == null) {
        _failedAt[s.id] = now;
        return;
      }
      _done[s.id] = (a: a, sig: before, at: now, tier: s.tier.index);
      _failedAt.remove(s.id);
      // Cada uno cuesta minutos: a disco ya, no al acabar la cola.
      unawaited(_save());
      _ctx.bus.publish(a);
    } catch (e) {
      _failedAt[s.id] = now;
    }
  }

  Future<void> _writeDigest(SituationBoard b, {bool urgent = false}) async {
    final key = _digestKey;
    final plain = _digest!;
    _working('Preparando el resumen del día');
    try {
      final d = await BrainTasks.digest(_chain(urgent: urgent), plain, BrainRules.today(b, _ctx.now()), _home, _ctx.now());
      _aiDigestKey = key;
      if (d.byAi && key == _digestKey) {
        _digest = d;
        _ctx.bus.publish(d);
      }
    } catch (_) {
      _aiDigestKey = key; // esta vez se queda el de las reglas
    }
  }

  Future<void> _weakness(WeaknessReport r) async {
    _reports.add(r.id);
    _working('Leyendo un informe: ${_cut(r.title)}');
    try {
      var x = r;
      if (_wifi && r.text.length < 200 && r.url != null) {
        if (await _research.reader.read(r.url!) case final t?) {
          x = WeaknessReport(source: r.source, at: r.at, id: r.id, title: r.title, text: t, outlet: r.outlet, url: r.url, lang: r.lang, kind: r.kind, domain: r.domain, countries: r.countries);
        }
      }
      final p = await BrainTasks.weakness(_chain(), x, _ctx.now());
      _countRead(1);
      if (p != null) _ctx.bus.publish(p);
    } catch (_) {}
  }

  Future<void> _signal(Situation s) async {
    _reviewed.add(s.id);
    _working('Mirando una señal débil');
    try {
      final v = await BrainTasks.signal(_chain(), s, _ctx.now());
      _countRead(1);
      if (v != null) _ctx.bus.publish(v);
    } catch (_) {}
  }

  Future<void> _ask(ResearchRequest r) async {
    ResearchResult fail(String why) => ResearchResult(source: id, at: _ctx.now(), id: r.id, question: r.question, failed: why);
    final canAi = _ready && _hold(urgent: false, asked: true) == null;
    if (_on) _working('Buscando: ${_cut(r.question)}');
    void planned(List<String> q) => _ctx.bus.publish(
      ResearchResult(source: id, at: _ctx.now(), id: r.id, question: r.question, queries: q, working: true),
    );
    try {
      final news = _ctx.blackboard.latest<NewsBoard>();
      ResearchResult out;
      try {
        out = await _research.answer(r, chain: canAi ? _chain(asked: true) : null, news: news, board: _board, onPlan: planned);
      } catch (_) {
        // Si la IA falla a medias, se enseña lo encontrado sin ella.
        out = await _research.answer(r, news: news, board: _board);
      }
      _countRead(out.evidence.length);
      _ctx.bus.publish(out);
    } catch (_) {
      _ctx.bus.publish(fail('No se pudo buscar. Prueba otra vez en un momento.'));
    }
  }

  void _countRead(int n) {
    if (!_today(_readDay)) {
      _readDay = _dayKey;
      _read = 0;
    }
    _read += n;
  }

  static String _cut(String t) => t.length <= 60 ? t : '${t.substring(0, 57).trimRight()}…';

  // ── Qué gana cada parte ──────────────────────────────────────────────

  Future<void> _loadActors() async {
    try {
      final j = jsonDecode(await _loadAsset(actorsAsset).timeout(const Duration(seconds: 5)));
      _actors = parseActors(j);
    } catch (_) {}
  }

  static Map<String, ({List<String> wants, List<String> fears})> parseActors(Object? j) {
    List<String> l(Object? x) => [if (x is List) for (final v in x) '$v'];
    return {
      if (j is Map && j['actors'] is List)
        for (final a in j['actors'] as List)
          if (a is Map) '${a['id']}': (wants: l(a['wants']), fears: l(a['fears'])),
    };
  }

  String _interest(String side, String about) => interest(_actors, side, about);

  /// Lo que busca o teme esa parte y más tiene que ver con el asunto. Sale de
  /// fichas escritas a mano, igual para todos.
  static String interest(Map<String, ({List<String> wants, List<String> fears})> actors, String side, String about) {
    final a = actors[Sides.codes[side]];
    if (a == null) return '';
    final w = NewsDesk.words(about);
    String best(List<String> l) {
      if (l.isEmpty) return '';
      int hit(String t) => NewsDesk.words(t).where(w.contains).length;
      return l.reduce((x, y) => hit(y) > hit(x) ? y : x);
    }

    final want = best(a.wants), fear = best(a.fears);
    return BrainText.neutral([
      if (want.isNotEmpty) 'Busca: ${BrainText.dot(BrainText.lowerFirst(want))}',
      if (fear.isNotEmpty) 'Teme: ${BrainText.dot(BrainText.lowerFirst(fear))}',
    ].join(' '));
  }

  // ── Guardar ──────────────────────────────────────────────────────────

  Future<void> _load() async {
    try {
      final raw = await _store.read(storeKey).timeout(const Duration(seconds: 5));
      final j = raw == null ? null : jsonDecode(raw);
      if (j is! Map) return;
      _on = j['on'] == true;
      _mobile = j['mobile'] == true;
      _lastRun = DateTime.tryParse('${j['last']}');
      _read = (j['read'] as num?)?.toInt() ?? 0;
      _readDay = '${j['readDay'] ?? ''}';
      _budget.load(j['budget']);
      _reviewed.addAll([for (final x in (j['rev'] as List? ?? const [])) '$x']);
      _reports.addAll([for (final x in (j['rep'] as List? ?? const [])) '$x']);
      for (final d in (j['done'] as List? ?? const [])) {
        if (d is! Map) continue;
        final a = BrainCodec.asAnalysis(d['a']);
        final at = DateTime.tryParse('${d['at']}');
        if (a != null && at != null) _done[a.situationId] = (a: a, sig: '${d['sig']}', at: at, tier: (d['tier'] as num?)?.toInt() ?? 0);
      }
    } catch (_) {}
  }

  static List<String> _tail(Set<String> s, int n) => s.skip(s.length > n ? s.length - n : 0).toList();

  Future<void> _save() {
    final body = jsonEncode({
      'on': _on,
      'mobile': _mobile,
      'last': _lastRun?.toIso8601String(),
      'read': _read,
      'readDay': _readDay,
      'budget': _budget.toJson(),
      'rev': _tail(_reviewed, 300),
      'rep': _tail(_reports, 300),
      'done': [
        for (final d in _done.values.where((d) => d.a.byAi).take(20))
          {'a': BrainCodec.analysis(d.a), 'sig': d.sig, 'at': d.at.toIso8601String(), 'tier': d.tier},
      ],
    });
    return _saving = _saving.then((_) => _store.write(storeKey, body)).catchError((_) {});
  }
}
