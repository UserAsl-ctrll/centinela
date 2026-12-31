import 'dart:isolate';

import 'package:flutter/services.dart' show rootBundle;

import '../../../core/countries.dart';
import '../../../core/news.dart';
import '../../../core/strategic_filter.dart';
import '../../../core/watch.dart';
import '../feeds/catalog.dart';
import '../feeds/poller.dart';
import '../part.dart';

/// Noticias y comunicados en vivo: sondea el catálogo de fuentes, agrupa lo
/// que cuentan en sucesos y los ordena. Una noticia es una prueba, no un
/// producto: ni avisa ni entra en el resumen del día por su cuenta. Alimenta
/// al motor de situaciones, que junta orígenes y capas y decide.
class NewsPart implements WatchPart, WatchReload {
  NewsPart({this._catalog, Future<String> Function(String asset)? load, this.unmetered, FeedPoller? poller, this.mode})
    : _loadText = load ?? rootBundle.loadString,
      poller = poller ?? FeedPoller();

  /// ¿Wifi? Con datos móviles se gasta menos de la mitad.
  final Future<bool> Function()? unmetered;
  final FeedPoller poller;

  /// Fijo en la central; en el móvil, según la batería y la red.
  final FeedMode? mode;

  @override
  void reload() {
    poller.reload();
    _made = null;
  }
  final Future<String> Function(String asset) _loadText;
  FeedCatalog? _catalog;
  Future<FeedCatalog>? _loading;

  Future<FeedCatalog> _load() async {
    if (_catalog case final c?) return c;
    try {
      return await (_loading ??= _read());
    } catch (_) {
      _loading = null; // la próxima vuelta lo intenta de nuevo
      rethrow;
    }
  }

  Future<FeedCatalog> _read() async =>
      _catalog = FeedCatalog.parse(await _loadText(FeedCatalog.asset).timeout(const Duration(seconds: 10)));

  /// Los que se enseñan siempre, y el tope contando los estratégicos.
  static const shownStories = 60;
  static const maxStories = 1500;

  /// Titulares que se agrupan de una vez, los más nuevos.
  static const maxHeadlines = 6000;

  /// Si no llega nada, cada cuánto se rehace el tablero.
  static const refreshEvery = Duration(minutes: 5);
  DateTime? _made;

  @override
  String get id => 'news';

  @override
  late final List<Collector> collectors = [
    FeedSweep(first: true, poller: poller, load: _load, unmetered: unmetered, mode: mode),
    FeedSweep(first: false, poller: poller, load: _load, unmetered: unmetered, mode: mode),
  ];

  /// Un titular del almacén como lo lee el motor.
  static NewsRef refOf(Observation o, FeedSource? f) => NewsRef(
    id: o.id,
    outlet: f?.name ?? o.sourceId,
    title: o.title,
    summary: o.shownSummary,
    url: o.url,
    at: o.at,
    lang: o.lang,
    bloc: f?.bloc ?? Bloc.intl,
    titleEs: o.titleEs,
    kind: f?.kind ?? WatchSourceKind.media,
    stake: f?.stake,
    owner: f?.owner,
    layers: f?.layers ?? const {},
  );

  @override
  Future<void> analyze(WatchRun run) async {
    final news = run.fresh.any((o) => o.tags.contains('news'));
    if (!news && !run.full && _made != null && run.now.difference(_made!).abs() < refreshEvery) return;
    final all = await _load();
    var found = run.store.observations(since: run.now.subtract(NewsDesk.window), tag: 'news').toList();
    if (found.length > maxHeadlines) {
      found.sort((a, b) => b.at.compareTo(a.at));
      found = found.sublist(0, maxHeadlines);
    }
    final refs = [for (final o in found) refOf(o, all.byId[o.sourceId])];
    // Se enseñan los más importantes, y además todos los que pasan el filtro
    // geoestratégico: lo estratégico raro no puede perderse por ir el último.
    final ranked = await _rank(refs, run.now, run.home);
    final stories = [
      for (final (i, s) in ranked.indexed)
        if (i < shownStories || _strategic(s)) s,
    ];
    _made = run.now;
    run.publish(
      NewsBoard(
        source: 'watch',
        at: run.now,
        stories: stories,
        home: Countries.byCode(run.home)?.name ?? run.home,
        headlines: refs.length,
        outletsOk: [
          for (final f in all.sources)
            if (run.store.health[f.sourceId] case final h? when h.fresh(run.now, _patience(h))) f,
        ].length,
        outletsTotal: all.sources.length,
      ),
    );
  }

  /// Con muchos titulares, agrupar va aparte para no trabar la pantalla.
  static Future<List<NewsStory>> _rank(List<NewsRef> refs, DateTime now, String home) async =>
      refs.length < 800 ? rank(refs, now, home) : await Isolate.run(() => rank(refs, now, home));

  static List<NewsStory> rank(List<NewsRef> refs, DateTime now, String home) =>
      NewsDesk.stories(refs, now, home: home, max: maxStories, keep: _strategic);

  static Duration _patience(SourceHealth h) {
    final t = (h.every ?? const Duration(hours: 1)) * 3;
    return t < const Duration(hours: 8) ? const Duration(hours: 8) : t;
  }

  static bool _strategic(NewsStory s) => s.refs.any((r) => StrategicFilter.judgeBoth(r.title, r.titleEs).kept);
}
