import 'dart:async';

import '../../core/ai.dart';
import '../../core/events.dart';
import '../../core/module.dart';
import '../../core/news.dart';
import '../../core/situation.dart';
import '../../core/translate.dart';
import '../../core/watch.dart';
import '../../core/watch_dims.dart';
import '../../core/watch_east.dart';
import '../../core/watch_sweep.dart';
import '../../core/watch_voices.dart';
import 'store.dart';

/// Un texto que hace falta traducir.
class _Want {
  const _Want(this.text, {this.lang, this.obs, this.detect = false, this.summary = false});
  final String text;
  final String? lang;
  final String? obs;
  final bool detect;
  final bool summary;
}

/// La traducción dentro del centro: lo recién llegado antes de analizarlo
/// (con tope de tiempo, para no frenar la vuelta) y después, en segundo
/// plano, lo que se ve en pantalla y lo que quede pendiente.
class TranslateStep {
  TranslateStep(
    this.translator, {
    this.source = 'watch',
    this.freshLimit = 40,
    this.freshBudget = const Duration(seconds: 15),
    this.backlogLimit = 120,
    this.backlogBudget = const Duration(seconds: 90),
  });

  final Translator translator;
  final String source;
  final int freshLimit;
  final Duration freshBudget;
  final int backlogLimit;
  final Duration backlogBudget;

  late ModuleContext _ctx;
  late WatchStore Function() _store;
  final _subs = <StreamSubscription<dynamic>>[];
  bool _busy = false;
  int _version = 0;
  bool _dirty = true;
  int pending = 0;
  Set<String> _downloaded = const {};
  Map<String, int> _needed = const {};
  Future<void>? _running;

  /// Lo que está corriendo en segundo plano (para las pruebas).
  Future<void> get idle => _running ?? Future<void>.value();

  bool get _saver => _ctx.energyMode.value == EnergyMode.saver;

  void start(ModuleContext ctx, WatchStore Function() store) {
    _ctx = ctx;
    _store = store;
    translator.fallback ??= BusAiFallback(ctx, source: source);
    translator.onModels = () => unawaited(refreshModels());
    translator.onState = publishState;
    restore();
    _open = true;
    _subs
      ..add(ctx.bus.on<TranslationCommand>().listen((c) => unawaited(command(c))))
      ..add(ctx.bus.on<SituationBoard>().listen(_onBoard));
    _needed = _languages();
    translator.autoLangs = _auto(_needed);
    publishBook();
    unawaited(refreshModels());
  }

  Future<void> stop() async {
    _open = false;
    _soon?.cancel();
    _soon = null;
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    await translator.close();
  }

  void restore() {
    final s = _store();
    translator.prefs = TranslationPrefs.fromJson(s.part('translate_cfg'));
    translator.cache.load(s.part('translate'));
  }

  void persist() {
    final s = _store();
    s.setPart('translate_cfg', translator.prefs.toJson());
    s.setPart('translate', translator.cache.toJson());
  }

  /// Lo traducido hace poco, para repartirlo.
  List<Object?> share(DateTime now) => [
    for (final e in translator.cache.entries)
      if (now.difference(e.at) < const Duration(days: 4)) e.toJson(),
  ];

  /// Por tandas, con un traductor que sabe hacer muchas a la vez (la central).
  /// Devuelve cuántas ha hecho y cuántas quedan.
  Future<({int done, int left})> bulk(
    Future<List<String>> Function(List<String> texts) run, {
    required Duration budget,
    int size = 48,
  }) async {
    final sw = Stopwatch()..start();
    var done = 0;
    final refused = <String>{};
    for (;;) {
      final todo = <({String text, String lang})>[];
      for (final w in _wanted(_ctx.now(), rest: 3000)) {
        if (refused.contains(w.text)) continue;
        final lang = await translator.languageOf(w.text, declared: w.lang, detect: w.detect || w.lang == 'en');
        if (lang == null || lang == translator.target) {
          refused.add(w.text);
        } else {
          todo.add((text: w.text, lang: lang));
        }
      }
      if (todo.isEmpty || sw.elapsed > budget) {
        fill(_store());
        publishBook();
        return (done: done, left: todo.length);
      }
      for (var i = 0; i < todo.length && sw.elapsed <= budget; i += size) {
        final part = todo.skip(i).take(size).toList();
        final got = await run([for (final p in part) p.text]);
        for (final (k, p) in part.indexed) {
          if (k < got.length && translator.accept(p.text, p.lang, got[k]) != null) {
            done++;
          } else {
            refused.add(p.text);
          }
        }
      }
      fill(_store());
    }
  }

  /// Pone en cada noticia la traducción que ya se tiene.
  void fill(WatchStore s) {
    if (translator.target != Translator.defaultTarget) return;
    for (final o in s.observations().where((o) => o.titleEs == null).toList()) {
      if (translator.cache.peek(o.title) case final e?) s.replace(o.withSpanish(title: e.es));
    }
  }

  /// Lo traducido por la central. Va en español: a otro idioma, traduce el móvil.
  void adopt(Object? json) {
    if (translator.target != Translator.defaultTarget || json is! List || json.isEmpty) return;
    translator.cache.addAll(json);
    publishBook();
  }

  /// De la prensa, lo que pasa el filtro o lo que él no puede leer.
  static bool _worth(Observation o) =>
      !o.tags.contains('news') || o.tags.contains('estrategica') || o.tags.contains('traducir');

  /// Traduce los títulos de lo recién llegado antes del análisis, para que
  /// las alertas y el briefing salgan ya en español. Lo que no cabe en el
  /// tope se queda para [backlog].
  Future<List<Observation>> fresh(List<Observation> list) async {
    if (!translator.prefs.enabled || list.isEmpty) return list;
    final limit = _saver ? 10 : freshLimit;
    final budget = _saver ? const Duration(seconds: 5) : freshBudget;
    final sw = Stopwatch()..start();
    final out = [...list];
    final order = [
      for (var i = 0; i < out.length; i++)
        if (out[i].sourceId != 'gdelt' && !out[i].translated && _worth(out[i])) i,
    ]..sort((a, b) => out[b].at.compareTo(out[a].at));
    var n = 0;
    for (final i in order) {
      if (n >= limit || sw.elapsed > budget) break;
      n++;
      final t = await _observation(out[i], summary: false);
      if (t != null) out[i] = t;
    }
    return out;
  }

  /// Después de la vuelta, sin esperar: lo que se ve y lo pendiente.
  void afterCycle() {
    if (_busy || !translator.prefs.enabled) {
      if (_dirty) publishBook();
      return;
    }
    _running = _rounds();
    unawaited(_running);
  }

  /// Lo que queda no espera a la vuelta siguiente (un cuarto de hora leyendo
  /// ruso): unas cuantas tandas seguidas, con un respiro.
  Future<void> _rounds() async {
    for (var k = 0; k < 4; k++) {
      final before = pending;
      await backlog();
      if (pending == 0 || _saver || !_open || (k > 0 && pending >= before)) return;
      await Future<void>.delayed(pause);
    }
  }

  /// Entre tanda y tanda.
  static const pause = Duration(seconds: 3);
  bool _open = false;
  Timer? _soon;

  /// Situaciones nuevas: se traducen en cuanto salen.
  void _onBoard(SituationBoard b) {
    final key = [for (final s in b.situations) '${s.id}${s.evidence.firstOrNull?.id}'].join('|');
    if (key == _seen) return;
    _seen = key;
    _soon ??= Timer(const Duration(seconds: 4), () {
      _soon = null;
      if (_open) afterCycle();
    });
  }

  String _seen = '';

  Future<void> backlog() async {
    if (_busy) return;
    _busy = true;
    try {
      final now = _ctx.now();
      translator.cache.prune(now);
      _needed = _languages();
      translator.autoLangs = _auto(_needed);
      final wants = _wanted(now);
      final limit = _saver ? 20 : backlogLimit;
      final budget = _saver ? const Duration(seconds: 20) : backlogBudget;
      final sw = Stopwatch()..start();
      var n = 0;
      for (final w in wants) {
        if (n >= limit || sw.elapsed > budget) break;
        n++;
        try {
          final o = w.obs == null ? null : _store().observation(w.obs!);
          if (o != null && !w.summary) {
            await _observation(o, summary: o.summary.length > 20 && o.sourceId != 'gdelt');
          } else {
            final e = await translator.toSpanish(
              w.text,
              lang: w.lang,
              detect: w.detect || w.lang == 'en',
              max: w.summary ? Translator.maxSummary : Translator.maxTitle,
            );
            if (e != null) _dirty = true;
          }
        } catch (_) {
          // Una traducción que falla no para las demás.
        }
      }
      pending = wants.length - n;
      _translatedSome = _dirty;
    } finally {
      _busy = false;
      publishBook();
      publishState();
      // Lo recién traducido, al disco: al reabrir sale ya traducido.
      if (_translatedSome) unawaited(onIdle?.call() ?? Future<void>.value());
      _translatedSome = false;
    }
  }

  /// Guarda el estado al acabar de traducir (lo pone el módulo).
  Future<void> Function()? onIdle;
  bool _translatedSome = false;

  Future<Observation?> _observation(Observation o, {required bool summary}) async {
    final e = o.titleEs != null ? null : await translator.toSpanish(o.title, lang: o.lang, detect: o.lang == 'en' || o.sourceId == 'gdelt');
    TranslationEntry? m;
    if (summary && o.summaryEs == null) {
      m = await translator.toSpanish(o.summary, lang: e?.lang ?? o.lang, detect: e == null && o.lang == 'en', max: Translator.maxSummary);
    }
    if (e == null && m == null) return null;
    _dirty = true;
    final u = o.withSpanish(title: e?.es, summary: m?.es);
    _store().replace(u);
    return u;
  }

  /// Lo que hace falta traducir, primero lo que se ve.
  List<_Want> _wanted(DateTime now, {int rest = 400}) {
    final store = _store();
    final b = _ctx.blackboard;
    final cache = translator.cache;
    final out = <String, _Want>{};
    final byTitle = <String, Observation>{};
    final recent = store.observations(since: now.subtract(const Duration(days: 7))).where((o) => o.sourceId != 'gdelt');
    for (final o in recent) {
      byTitle[o.title] = o;
    }
    void add(String text, {String? lang, String? obs, bool detect = false, bool summary = false}) {
      final t = text.trim();
      if (t.length < 3 || out.containsKey(t) || cache.peek(t) != null) return;
      final o = obs != null ? store.observation(obs) : byTitle[t];
      if (o != null && !summary && o.titleEs != null) return;
      out[t] = _Want(t, lang: lang ?? o?.lang, obs: summary ? null : o?.id, detect: detect, summary: summary);
    }

    // 0) Las situaciones: lo que ha pasado y lo que dice cada parte. Es lo que
    // se lee en la portada y en las fichas, así que va lo primero, y sus
    // idiomas (ruso, ucraniano, chino…) se bajan los primeros.
    final board = b.latest<SituationBoard>();
    for (final s in board?.situations ?? const <Situation>[]) {
      for (final e in s.events) {
        final l = Langs.canon(e.lang);
        if (l != null && l != translator.target) translator.want(l);
        add(e.title, lang: e.lang, detect: true);
      }
    }
    for (final mine in [true, false]) {
      for (final s in board?.situations ?? const <Situation>[]) {
        for (final e in s.evidence.where((e) => e.interested == mine).take(12)) {
          final l = Langs.canon(e.lang);
          if (mine && l != null && l != translator.target) translator.want(l);
          add(e.title, lang: e.lang);
        }
      }
    }
    // 1) Lo que se ve en pantalla: primero, las noticias de Hoy. Sus idiomas
    // (francés, neerlandés…) se bajan aunque sean pocos titulares.
    for (final (i, s) in (b.latest<NewsBoard>()?.stories ?? const <NewsStory>[]).indexed) {
      for (final r in s.refs.take(i < 15 ? 8 : 2)) {
        final l = Langs.canon(r.lang);
        if (l != null && l != translator.target) translator.want(l);
        add(r.title, lang: r.lang, obs: r.id);
        if (i < 12 && r.summary.length > 20) add(r.summary, lang: r.lang, summary: true);
      }
    }
    for (final i in b.latest<EastFlankBoard>()?.incidents ?? const <EastIncident>[]) {
      add(i.title, obs: i.id);
    }
    for (final t in b.latest<VoicesBoard>()?.topics ?? const <VoiceTopic>[]) {
      for (final s in t.slots) {
        for (final it in s.items) {
          add(it.title, lang: it.lang);
          if (it.summary.length > 20) add(it.summary, lang: it.lang, summary: true);
        }
      }
    }
    final sweep = b.latest<GlobalSweep>();
    for (final o in sweep?.offRadar ?? const <OffRadarItem>[]) {
      add(o.title, detect: true);
    }
    for (final a in sweep?.anomalies ?? const <SweepAnomaly>[]) {
      for (final r in a.refs.take(5)) {
        add(r.title, detect: true);
      }
    }
    for (final d in b.latest<DimensionsBoard>()?.boards.values ?? const <DimensionBoard>[]) {
      for (final it in d.items) {
        add(it.title, obs: it.id);
        if (it.detail.length > 20) add(it.detail, lang: store.observation(it.id)?.lang, summary: true);
      }
    }
    // 2) Lo que llegó y no se ha traducido (lo más nuevo antes).
    // De la prensa, solo lo que pasa el filtro: traducir miles de titulares al
    // día gastaría la batería para nada.
    final others = recent.where((o) => !o.translated && _worth(o) && Langs.canon(o.lang) != 'es').toList()..sort((a, b) => b.at.compareTo(a.at));
    for (final o in others.take(rest)) {
      add(o.title, lang: o.lang, obs: o.id);
    }
    return out.values.toList();
  }

  /// Idiomas de las fuentes en 7 días → cuántas noticias (sin el español).
  Map<String, int> _languages() {
    final now = _ctx.now();
    final m = <String, int>{};
    for (final o in _store().observations(since: now.subtract(const Duration(days: 7)))) {
      if (o.sourceId == 'gdelt') continue;
      final l = Langs.canon(o.lang);
      if (l == null || l == 'es') continue;
      m[l] = (m[l] ?? 0) + 1;
    }
    for (final e in translator.cache.entries) {
      m.putIfAbsent(e.lang, () => 1);
    }
    return m;
  }

  /// Los que se descargan solos: español, inglés y los más usados.
  Set<String> _auto(Map<String, int> needed) {
    final e = translator.engine;
    if (e == null) return const {};
    final top = (needed.entries.map((x) => MapEntry(Langs.viaCroatian.contains(x.key) ? 'hr' : x.key, x.value)).where((x) => x.key != 'en' && e.supported.contains(x.key)).toList()
          ..sort((a, b) => b.value.compareTo(a.value)))
        .map((x) => x.key)
        .toSet()
        .take(translator.prefs.maxAuto - 2);
    return {'es', 'en', ...top};
  }

  Future<void> refreshModels() async {
    final e = translator.engine;
    if (e == null) {
      publishState();
      return;
    }
    final have = <String>{};
    for (final l in e.supported) {
      try {
        if (await e.hasModel(l)) have.add(l);
      } catch (_) {}
    }
    _downloaded = have;
    publishState();
  }

  Future<void> command(TranslationCommand c) async {
    final waited = translator.prefs.wifiOnly;
    translator.prefs = translator.prefs.copyWith(enabled: c.enabled, wifiOnly: c.wifiOnly, auto: c.auto);
    if (waited && c.wifiOnly == false) {
      // Lo que esperaba al Wi-Fi, ya con datos.
      for (final l in translator.downloading.toList()) {
        translator.requestDownload(l, wifiOnly: false, onDone: translator.onModels, again: true);
      }
    }
    final t = c.target;
    final retarget = t != null && t != translator.target;
    if (retarget) translator.retarget(t);
    final d = c.download ?? (retarget ? translator.target : null);
    if (d != null) {
      for (final l in {d, translator.target, if (d != 'en') 'en'}) {
        if (!_downloaded.contains(l)) translator.requestDownload(l, onDone: translator.onModels);
      }
    }
    final r = c.remove;
    if (r != null) await translator.removeModel(r);
    if (c.clear || retarget) {
      translator.cache.clear();
      final store = _store();
      for (final o in store.observations().where((o) => o.translated).toList()) {
        final j = o.toJson()
          ..remove('te')
          ..remove('me');
        final plain = Observation.fromJson(j);
        if (plain != null) store.replace(plain);
      }
      _dirty = true;
    }
    persist();
    publishState();
    if (r != null || c.refresh || d != null) await refreshModels();
    publishBook();
    if ((c.enabled ?? false) || c.clear || retarget) afterCycle();
  }

  void publishBook() {
    _dirty = false;
    _ctx.bus.publish(TranslationBook(source: source, at: _ctx.now(), cache: translator.cache, version: ++_version));
  }

  void publishState() {
    final e = translator.engine;
    _ctx.bus.publish(
      TranslationState(
        source: source,
        at: _ctx.now(),
        available: e != null,
        prefs: translator.prefs,
        supported: e?.supported ?? const {},
        downloaded: _downloaded,
        downloading: {...translator.downloading},
        failed: {...translator.failed},
        needed: {...translator.wanted, ..._needed},
        saved: translator.cache.length,
        doubtful: translator.cache.entries.where((x) => x.doubtful).length,
        pending: pending,
        fallback: translator.fallback?.available ?? false,
        reason: e == null ? 'Este dispositivo no tiene el traductor de Google ML Kit (solo Android e iOS de 64 bits).' : null,
      ),
    );
  }
}

/// Respaldo por el bus: pide la traducción a la IA local y espera.
class BusAiFallback implements TranslationFallback {
  BusAiFallback(this.ctx, {this.source = 'watch'});
  final ModuleContext ctx;
  final String source;
  bool _answered = false;
  DateTime? _deadUntil;
  int _n = 0;

  @override
  bool get available {
    final dead = _deadUntil;
    if (dead != null && ctx.now().isBefore(dead)) return false;
    final s = ctx.blackboard.latest<AiState>();
    return s != null && s.supported && s.active.containsKey(AiTask.intel);
  }

  @override
  Future<String?> translate(String text, String lang) async {
    final id = 'tr:${ctx.now().microsecondsSinceEpoch}:${_n++}';
    final got = Completer<AiTranslateResult>();
    final sub = ctx.bus.on<AiTranslateResult>().listen((r) {
      if (r.id == id && !got.isCompleted) got.complete(r);
    });
    ctx.bus.publish(AiTranslateRequest(source: source, at: ctx.now(), id: id, text: text, lang: lang));
    try {
      final r = await got.future.timeout(Duration(seconds: _answered ? 120 : 45));
      _answered = true;
      final t = r.text;
      return t == null ? null : AiTranslatePrompt.read(t, text);
    } on TimeoutException {
      // Nadie contesta (sin modelo o sin quien atienda): no insistir en un rato.
      if (!_answered) _deadUntil = ctx.now().add(const Duration(hours: 6));
      return null;
    } finally {
      await sub.cancel();
    }
  }
}
