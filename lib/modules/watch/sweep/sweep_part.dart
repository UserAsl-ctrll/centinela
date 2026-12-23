import '../../../core/ai.dart';
import '../../../core/countries.dart';
import '../../../core/watch.dart';
import '../../../core/watch_ai.dart';
import '../../../core/watch_sweep.dart';
import '../net.dart';
import '../part.dart';
import '../store.dart';
import 'bursts.dart';
import 'gdelt_raw.dart';

/// GDELT como fuente: codificación automática de la prensa mundial. Útil
/// para ver volúmenes y tendencias; puede duplicar o malinterpretar
/// noticias concretas (fiabilidad C, credibilidad 3).
const gdeltSource = IntelSource(
  id: 'gdelt',
  name: 'GDELT 2.0 (eventos de la prensa mundial)',
  bloc: Bloc.intl,
  kind: WatchSourceKind.osint,
  reliability: Reliability.c,
  url: 'https://www.gdeltproject.org',
  license: 'Uso libre citando a GDELT',
);

/// Raíces CAMEO que se cuentan y vigilan.
const watchedRoots = {'13', '14', '15', '17', '18', '19', '20'};

/// Lee rebanadas de 15 minutos, cuenta por país × tipo y guarda las
/// observaciones relevantes. Compartido por los dos recolectores para no
/// leer dos veces la misma rebanada.
class GdeltIngestor {
  final _busy = <String>{};

  static const stateKey = 'sweep.slices';

  Set<String> _done(WatchStore s) {
    final v = s.part(stateKey);
    return v is List ? {for (final x in v) '$x'} : <String>{};
  }

  void _markDone(WatchStore s, String stamp, DateTime now) {
    final cut = GdeltRaw.stamp(now.subtract(const Duration(days: 3)));
    final done = _done(s)
      ..add(stamp)
      ..removeWhere((x) => x.compareTo(cut) < 0);
    s.setPart(stateKey, done.toList()..sort());
  }

  bool ingested(WatchStore s, DateTime slice) => _done(s).contains(GdeltRaw.stamp(GdeltRaw.floor(slice)));

  /// Lee una rebanada; null si ya estaba leída o la están leyendo.
  Future<List<Observation>?> ingest(CollectContext c, Uri uri, DateTime slice) async {
    final stamp = GdeltRaw.stamp(GdeltRaw.floor(slice));
    final s = c.store;
    if (_done(s).contains(stamp) || !_busy.add(stamp)) return null;
    try {
      final rows = GdeltRaw.parseZip(await c.net.bytes(uri, accept: 'application/zip'));
      final obs = count(s, rows, slice);
      _markDone(s, stamp, c.now);
      return obs;
    } finally {
      _busy.remove(stamp);
    }
  }

  /// Suma los recuentos del día y devuelve las observaciones que merecen
  /// guardarse (una por enlace y tipo).
  static List<Observation> count(WatchStore s, List<GdeltRow> rows, DateTime slice) {
    s.bump('gdelt:_slices', slice);
    final best = <String, GdeltRow>{};
    for (final r in rows) {
      final iso = r.iso;
      s.bump('gdelt:_all:all', slice);
      if (watchedRoots.contains(r.root)) s.bump('gdelt:_all:${r.root}', slice);
      if (r.code == '145') s.bump('gdelt:_all:145', slice);
      if (iso == null) continue;
      s.bump('gdelt:$iso:all', slice);
      if (!watchedRoots.contains(r.root)) continue;
      s.bump('gdelt:$iso:${r.root}', slice);
      if (r.code == '145') s.bump('gdelt:$iso:145', slice);
      if (!keep(r)) continue;
      final k = '${r.url}|${r.code == '145' ? '145' : r.root}';
      final prev = best[k];
      if (prev == null || r.mentions > prev.mentions) best[k] = r;
    }
    return [for (final r in best.values) observation(r, slice)];
  }

  /// Solo lo que tiene eco (≥2 fuentes o muchas menciones) y es un hecho o
  /// una amenaza con mucho eco.
  static bool keep(GdeltRow r) {
    if (!watchedRoots.contains(r.root)) return false;
    final echo = r.sources >= 2 || r.mentions >= 8;
    if (r.root == '13' || r.root == '15') return echo && r.mentions >= 10;
    return echo;
  }

  static Observation observation(GdeltRow r, DateTime slice) {
    final iso = r.iso!;
    final riot = r.code == '145';
    return Observation(
      id: stableId('gdelt', '${r.url}|${riot ? '145' : r.root}'),
      sourceId: gdeltSource.id,
      at: r.added ?? slice,
      title: GdeltRaw.titleFromUrl(r.url),
      summary: r.place,
      url: r.url,
      dimension: iso == 'BE' ? Dimension.belgium : Dimension.world,
      countries: {iso},
      tags: {'cameo:${r.root}', 'cameo:${r.code}', if (riot) 'cameo:145'},
      values: {'goldstein': r.goldstein, 'tone': r.tone, 'mentions': r.mentions, 'sources': r.sources},
      lat: r.lat,
      lon: r.lon,
    );
  }
}

/// La rebanada más reciente, una vez por hora.
class GdeltLatest implements Collector {
  GdeltLatest(this.ingestor);
  final GdeltIngestor ingestor;

  @override
  String get id => 'gdelt-raw';
  @override
  List<IntelSource> get sources => const [gdeltSource];
  @override
  Speed get speed => Speed.medium;
  @override
  bool get heavy => false;

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final text = await c.net.text(GdeltRaw.lastUpdate, accept: 'text/plain');
    final uri = GdeltRaw.exportFrom(text);
    if (uri == null) throw const WatchNetError('lastupdate.txt sin fichero de eventos');
    final slice = GdeltRaw.sliceOf(uri.toString()) ?? GdeltRaw.floor(c.now);
    return await ingestor.ingest(c, uri, slice) ?? const [];
  }
}

/// En vuelta completa (cada 6 h), recupera hasta [max] rebanadas perdidas
/// de las últimas 2 horas.
class GdeltCatchUp implements Collector {
  GdeltCatchUp(this.ingestor, {this.max = 8});
  final GdeltIngestor ingestor;
  final int max;

  @override
  String get id => 'gdelt-raw-catchup';
  @override
  List<IntelSource> get sources => const [gdeltSource];
  @override
  Speed get speed => Speed.heavy;
  @override
  bool get heavy => true;

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final last = GdeltRaw.floor(c.now.subtract(const Duration(minutes: 15)));
    final out = <Observation>[];
    var ok = 0, tried = 0;
    for (var i = 0; i < max; i++) {
      final t = last.subtract(Duration(minutes: 15 * i));
      if (ingestor.ingested(c.store, t)) continue;
      tried++;
      try {
        final got = await ingestor.ingest(c, GdeltRaw.slice(t), t);
        if (got != null) out.addAll(got);
        ok++;
      } on WatchNetError {
        // Esa rebanada aún no existe o falló: la siguiente.
      }
    }
    if (tried > 0 && ok == 0) throw const WatchNetError('Ninguna rebanada disponible');
    return out;
  }
}

/// El barrido mundial: picos por país × tipo, lo que no sale en titulares,
/// relevancia para Bélgica, alertas y aporte al briefing.
class SweepPart implements WatchPart {
  SweepPart() : _ingestor = GdeltIngestor();
  final GdeltIngestor _ingestor;

  static const stateKey = 'sweep';
  static const maxOffRadar = 3;

  @override
  String get id => 'sweep';

  @override
  List<Collector> get collectors => [GdeltLatest(_ingestor), GdeltCatchUp(_ingestor)];

  /// Parecidos por significado de las noticias de cada anomalía (si hay
  /// modelo de búsqueda): para enseñar historias distintas y no la misma
  /// contada por cinco medios.
  final links = SemanticLinks();
  final _asked = <String>{};
  String? _pending;
  DateTime? _pendingAt;
  DateTime? _retryAt;

  /// Mismo suceso por significado (coseno) o por palabras (Jaccard).
  static const sameStory = 0.8;
  static const sameStoryWords = 0.5;

  void _absorb(WatchRun run) {
    final p = _pending;
    if (p == null) return;
    for (final r in run.board.recent<AiGroupResult>()) {
      if (r.purpose != id || r.requestId != p) continue;
      if (r.failed != null) {
        _retryAt = run.now.add(const Duration(minutes: 30));
        _asked.clear();
      } else {
        if (links.modelId != null && r.modelId != links.modelId) _asked.clear();
        links.absorb(r);
      }
      _pending = null;
      return;
    }
    if (run.now.difference(_pendingAt!) > const Duration(minutes: 30)) {
      _pending = null;
      _asked.clear();
    }
  }

  void _request(WatchRun run, List<Observation> wanted) {
    final keys = {for (final o in wanted) o.id};
    links.retain(keys);
    _asked.retainWhere(keys.contains);
    final st = run.board.latest<AiState>();
    if (st == null || !st.supported || st.active[AiTask.search] == null) return;
    if (_pending != null || (_retryAt != null && run.now.isBefore(_retryAt!))) return;
    if (!wanted.any((o) => !links.has(o.id) && !_asked.contains(o.id))) return;
    final req = stableId('aig', '$id|${run.now.toIso8601String()}|${wanted.length}');
    _pending = req;
    _pendingAt = run.now;
    _asked.addAll(keys);
    run.publish(
      AiGroupRequest(
        source: 'watch',
        at: run.now,
        id: req,
        purpose: id,
        items: [for (final o in wanted) (key: o.id, text: o.summary.isEmpty ? o.title : '${o.title} (${o.summary})')],
        known: links.keys.toSet(),
        minSimilarity: 0.7,
      ),
    );
  }

  /// Una noticia por historia: las que cuentan lo mismo se juntan y queda
  /// la primera (la más citada).
  static List<Observation> stories(List<Observation> obs, SemanticLinks? links) {
    final toks = {for (final o in obs) o.id: Bursts.tokens('${o.title} ${o.summary}')};
    bool same(String a, String b) {
      if (links != null && links.has(a) && links.has(b)) return links.sim(a, b) >= sameStory;
      return SemanticGroups.jaccard(toks[a]!, toks[b]!) >= sameStoryWords;
    }

    final byId = {for (final o in obs) o.id: o};
    return [for (final g in SemanticGroups.group([for (final o in obs) o.id], same)) byId[g.first]!];
  }

  @override
  Future<void> analyze(WatchRun run) async {
    _absorb(run);
    final wanted = <Observation>[];
    final sweep = assess(run.store, run.now, links: links.isEmpty ? null : links, wanted: wanted);
    _request(run, wanted);
    run.publish(sweep);
    run.publish(BriefContribution(source: 'watch', at: run.now, part: id, items: brief(sweep, run.now)));
    for (final a in alerts(sweep, run.now)) {
      run.alert(a);
    }
  }

  /// Calcula el barrido con lo que hay en el almacén (puro: se prueba solo).
  /// [links]: parecidos por significado ya recibidos; [wanted] se llena con
  /// las noticias de las anomalías (para pedir sus parecidos).
  static GlobalSweep assess(WatchStore s, DateTime at, {SemanticLinks? links, List<Observation>? wanted}) {
    // Las rebanadas de GDELT van en UTC: los días también.
    final now = at.toUtc();
    final state = _State.read(s);
    final today = WatchStore.dayOf(now);
    final slicesToday = (s.daily('gdelt:_slices', now, now).first ?? 0).round();
    // Con pocas rebanadas hoy (madrugada UTC), se evalúa ayer.
    final day = slicesToday >= 4 ? now : now.subtract(const Duration(days: 1));
    final slices = s.daily('gdelt:_slices', day, day).first ?? 0;
    final sliceHist = s.daily('gdelt:_slices', day.subtract(const Duration(days: Bursts.window)), day.subtract(const Duration(days: 1)));
    final historyDays = sliceHist.where((v) => v != null && v > 0).length;
    final lastSlice = _lastSlice(s);
    if (slices <= 0) {
      return GlobalSweep(source: 'watch', at: now, slicesToday: slicesToday, lastSlice: lastSlice, historyDays: historyDays);
    }
    final weekdays = [
      for (var i = Bursts.window; i >= 1; i--) day.subtract(Duration(days: i)).weekday,
    ];
    final globalAll = s.daily('gdelt:_all:all', day, day).first ?? 0;
    final dayObs = s
        .observations(since: DateTime.utc(day.year, day.month, day.day))
        .where((o) => o.sourceId == gdeltSource.id && WatchStore.dayOf(o.at) == WatchStore.dayOf(day))
        .toList();

    List<double?> rates(String key) {
      final v = s.daily(key, day.subtract(const Duration(days: Bursts.window)), day.subtract(const Duration(days: 1)));
      return [
        for (var i = 0; i < v.length; i++)
          if (sliceHist[i] case final sl? when sl > 0) (v[i] ?? 0) / sl else null,
      ];
    }

    final anomalies = <SweepAnomaly>[];
    final countries = <String>{};
    for (final key in s.countKeys('gdelt:')) {
      final parts = key.split(':');
      if (parts.length != 3 || parts[1].startsWith('_') || parts[2] == 'all') continue;
      final iso = parts[1];
      final kind = SweepKind.ofCode(parts[2]);
      if (kind == null) continue;
      final count = s.daily(key, day, day).first ?? 0;
      if (count <= 0) continue;
      countries.add(iso);
      if (count < Bursts.minCount) continue;
      final total = s.daily('gdelt:$iso:all', day, day).first ?? 0;
      final globalKind = s.daily('gdelt:_all:${kind.code}', day, day).first ?? 0;
      final prior = globalAll > 0 ? globalKind / globalAll * total / slices : null;
      final e = Bursts.expect(
        rates: rates(key),
        weekdays: weekdays,
        weekday: day.weekday,
        slices: slices,
        priorRate: prior,
      );
      final eTotal = Bursts.expect(rates: rates('gdelt:$iso:all'), weekdays: weekdays, weekday: day.weekday, slices: slices);
      final expected = e.historyDays >= 3 ? Bursts.damp(e.expected, total: total, expectedTotal: eTotal.expected) : e.expected;
      final z = (count - expected) / e.sigma;
      final lvl = Bursts.level(z, count, coldStart: e.coldStart);
      if (lvl == 0) continue;
      final tag = 'cameo:${kind.code}';
      final mine = dayObs.where((o) => o.countries.contains(iso) && o.tags.contains(tag)).toList()
        ..sort((a, b) => (b.values['mentions'] ?? 0).compareTo(a.values['mentions'] ?? 0));
      final domains = {for (final o in mine) GdeltRaw.domain(o.url ?? '')}..remove('');
      if (domains.length < 2) continue;
      final toks = {for (final o in mine.take(20)) ...Bursts.tokens('${o.title} ${o.summary}')};
      final nov = Bursts.novelty(toks, state.tokens[iso] ?? const {}, today);
      final top = mine.take(20).toList();
      wanted?.addAll(top);
      final since = state.since[_key(iso, kind)] ?? now;
      anomalies.add(
        SweepAnomaly(
          country: iso,
          name: Countries.byCode(iso)?.name ?? iso,
          kind: kind,
          count: count.round(),
          expected: expected,
          z: z,
          level: lvl,
          relevance: Bursts.relevance(kind: kind, iso: iso, novelty: nov, domains: domains.length),
          domains: domains.length,
          coldStart: e.coldStart,
          trend: [
            ...rates(key).skip(Bursts.window - 13),
            count / slices,
          ],
          refs: [
            for (final o in stories(top, links).take(5))
              SweepRef(
                title: o.title,
                url: o.url ?? '',
                domain: GdeltRaw.domain(o.url ?? ''),
                at: o.at,
                place: o.summary.isEmpty ? null : o.summary,
                mentions: (o.values['mentions'] ?? 0).toInt(),
              ),
          ],
          since: since,
        ),
      );
    }
    // Un disturbio ya cuenta como protesta: si están los dos, queda el más grave.
    anomalies.removeWhere(
      (a) => a.kind == SweepKind.protest && anomalies.any((b) => b.country == a.country && b.kind == SweepKind.riot),
    );
    anomalies.sort((a, b) => (b.relevance * b.level).compareTo(a.relevance * a.level));

    final offRadar = _offRadar(dayObs, state, today, {for (final a in anomalies.take(5)) _key(a.country, a.kind)});

    // Memoria: desde cuándo, palabras vistas, lo ya enseñado.
    state.since
      ..removeWhere((k, _) => !anomalies.any((a) => _key(a.country, a.kind) == k))
      ..addAll({for (final a in anomalies) _key(a.country, a.kind): a.since ?? now});
    for (final o in dayObs) {
      for (final iso in o.countries) {
        final m = state.tokens[iso] ??= {};
        for (final t in Bursts.tokens('${o.title} ${o.summary}')) {
          m[t] = today;
        }
      }
    }
    for (final m in state.tokens.values) {
      m.removeWhere((_, d) => d < today - 30);
      if (m.length > 600) {
        final keep = (m.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(600);
        final kept = {for (final e in keep) e.key: e.value};
        m
          ..clear()
          ..addAll(kept);
      }
    }
    if (state.offDay != today) {
      state.offDay = today;
      state.offShown.clear();
    }
    state.offShown.addAll(offRadar.map((o) => o.title));
    state.write(s);

    return GlobalSweep(
      source: 'watch',
      at: now,
      anomalies: anomalies,
      offRadar: offRadar,
      slicesToday: slicesToday,
      lastSlice: lastSlice,
      historyDays: historyDays,
      countries: countries.length,
    );
  }

  static String _key(String iso, SweepKind k) => '$iso:${k.code}';

  static DateTime? _lastSlice(WatchStore s) {
    final v = s.part(GdeltIngestor.stateKey);
    if (v is! List || v.isEmpty) return null;
    return GdeltRaw.parseStamp('${v.last}');
  }

  /// Grupos de noticias nuevas (país × tipo) con poco volumen todavía y
  /// casi todo nuevo: como mucho [maxOffRadar] al día.
  static List<OffRadarItem> _offRadar(List<Observation> dayObs, _State state, int today, Set<String> already) {
    final groups = <String, List<Observation>>{};
    for (final o in dayObs) {
      final kind = _kindOf(o);
      if (kind == null || o.countries.isEmpty) continue;
      (groups[_key(o.countries.first, kind)] ??= []).add(o);
    }
    final cands = <OffRadarItem>[];
    for (final MapEntry(key: k, value: list) in groups.entries) {
      if (already.contains(k)) continue;
      final iso = k.split(':').first;
      final kind = SweepKind.ofCode(k.split(':').last)!;
      final domains = {for (final o in list) GdeltRaw.domain(o.url ?? '')}..remove('');
      if (domains.length < 2 || domains.length > 12) continue;
      final toks = {for (final o in list) ...Bursts.tokens('${o.title} ${o.summary}')};
      final nov = Bursts.novelty(toks, state.tokens[iso] ?? const {}, today);
      if (nov < 0.6) continue;
      list.sort((a, b) => (b.values['mentions'] ?? 0).compareTo(a.values['mentions'] ?? 0));
      final top = list.first;
      final name = Countries.byCode(iso)?.name ?? iso;
      cands.add(
        OffRadarItem(
          title: top.title,
          country: iso,
          name: name,
          kind: kind,
          why:
              '${kind.label} en $name${top.summary.isEmpty ? '' : ' (${top.summary})'}: '
              '${domains.length} medios distintos y el ${(nov * 100).round()} % de lo que cuentan no había salido en 30 días.',
          novelty: nov,
          relevance: Bursts.relevance(kind: kind, iso: iso, novelty: nov, domains: domains.length),
          url: top.url,
          domains: domains.length,
        ),
      );
    }
    cands.sort((a, b) => (b.relevance * b.novelty).compareTo(a.relevance * a.novelty));
    final shown = state.offDay == today ? state.offShown : <String>{};
    final again = cands.where((c) => shown.contains(c.title)).toList();
    final budget = maxOffRadar - shown.length;
    final fresh = cands.where((c) => !shown.contains(c.title)).take(budget < 0 ? 0 : budget);
    return [...again, ...fresh].take(maxOffRadar).toList();
  }

  static SweepKind? _kindOf(Observation o) {
    if (o.tags.contains('cameo:145')) return SweepKind.riot;
    for (final k in SweepKind.values) {
      if (k != SweepKind.riot && o.tags.contains('cameo:${k.code}')) return k;
    }
    return null;
  }

  // ─────────────────────────────────────────────────────────── Salidas ──

  static List<BriefItem> brief(GlobalSweep s, DateTime now) => [
    for (final a in s.anomalies.where((a) => a.relevance >= 0.5).take(3))
      BriefItem(
        section: a.country == 'BE' || Bursts.neighbours.contains(a.country) ? BriefSection.belgium : BriefSection.changes,
        text:
            '${a.kind.label} en ${a.name}: ${a.count} sucesos hoy frente a ~${a.expected.round()} normales '
            '(${a.levelLabel.toLowerCase()}, ${a.domains} medios).',
        at: now,
        weight: (a.relevance * (0.6 + 0.15 * a.level)).clamp(0.0, 1.0).toDouble(),
        basis: [a.key],
        url: a.refs.firstOrNull?.url,
      ),
    for (final o in s.offRadar)
      BriefItem(
        section: BriefSection.offRadar,
        text: '${o.title}. ${o.why}',
        at: now,
        weight: (0.4 + 0.5 * o.relevance).clamp(0.0, 1.0).toDouble(),
        url: o.url,
      ),
    if (s.anomalies.where((a) => a.level >= 2 && a.relevance >= 0.6).firstOrNull case final a?)
      BriefItem(
        section: BriefSection.essentials,
        text: '${a.kind.label} fuera de lo normal en ${a.name} (${a.count} sucesos, ~${a.expected.round()} normales).',
        at: now,
        weight: a.relevance,
        basis: [a.key],
        url: a.refs.firstOrNull?.url,
      ),
  ];

  /// Reglas deterministas:
  /// - P0: disturbios, asaltos, combates o violencia masiva fuertes (nivel ≥2)
  ///   en Bélgica o un país vecino, contados por ≥3 medios.
  /// - P1: cualquier pico (z mayor que 3) con ≥2 medios y relevancia ≥0,5.
  static List<IntelAlert> alerts(GlobalSweep s, DateTime now) {
    final out = <IntelAlert>[];
    for (final a in s.anomalies) {
      final near = a.country == 'BE' || Bursts.neighbours.contains(a.country);
      final violent = {SweepKind.riot, SweepKind.assault, SweepKind.fight, SweepKind.massViolence}.contains(a.kind);
      final IntelPriority p;
      if (near && violent && a.level >= 2 && a.domains >= 3) {
        p = IntelPriority.p0;
      } else if (a.relevance >= 0.5 && a.domains >= 2) {
        p = IntelPriority.p1;
      } else {
        continue;
      }
      out.add(
        IntelAlert(
          source: 'watch',
          at: now,
          key: a.key,
          priority: p,
          level: a.level,
          // GDELT lee la prensa del mundo con un programa: muchos medios
          // suyos siguen siendo un solo origen.
          originKeys: const {'gdelt'},
          country: a.country,
          topic: _topic(a.kind),
          reach: a.country == 'BE' ? 2 : (near ? 1 : null),
          dimension: a.country == 'BE' ? Dimension.belgium : Dimension.world,
          title: '${a.kind.label} fuera de lo normal en ${a.name}',
          what:
              '${a.count} sucesos de este tipo hoy frente a ~${a.expected.round()} normales para las mismas horas '
              '(${a.levelLabel.toLowerCase()}).',
          why: [
            'GDELT (prensa mundial codificada automáticamente), ${admiralty(Reliability.c, Credibility.possible)}: '
                'puede duplicar o malinterpretar noticias sueltas; cuenta el volumen.',
            'Pico z = ${a.z.toStringAsFixed(1)} sobre la línea base del país'
                '${a.coldStart ? ' (aún con poca historia: umbral más exigente)' : ''}.',
            '${a.domains} medios distintos lo cuentan.',
          ],
          meaning: _meaning(a, near),
          actions: _actions(a, near),
          basis: [for (final r in a.refs) r.url],
          url: a.refs.firstOrNull?.url,
        ),
      );
    }
    return out;
  }

  static String _topic(SweepKind k) => switch (k) {
    SweepKind.posture || SweepKind.fight || SweepKind.massViolence => 'military',
    SweepKind.coerce => 'political',
    _ => 'social',
  };

  static String _meaning(SweepAnomaly a, bool near) {
    if (a.country == 'BE') return 'Pasa en Bélgica: puede afectar a tus desplazamientos, transporte y servicios.';
    if (near) {
      return 'País vecino: posibles cortes en trenes y carreteras hacia ${a.name} y riesgo de contagio a Bélgica en los próximos días.';
    }
    if (a.kind == SweepKind.fight || a.kind == SweepKind.massViolence || a.kind == SweepKind.posture) {
      return 'Escalada fuera de lo normal: mira si afecta a energía, rutas o a la OTAN.';
    }
    return 'Algo se mueve fuera de lo normal; puede no salir aún en los medios belgas.';
  }

  static List<String> _actions(SweepAnomaly a, bool near) => [
    if (near || a.country == 'BE') ...[
      'Revisa tus viajes o trayectos a ${a.name} de los próximos días.',
      'Evita las zonas de manifestación y sigue a las autoridades locales.',
    ],
    'Abre las noticias que lo sostienen y comprueba quién lo cuenta.',
  ];
}

/// Memoria propia del barrido.
class _State {
  _State({required this.tokens, required this.since, required this.offDay, required this.offShown});

  /// Palabras vistas por país y último día en que se vieron.
  final Map<String, Map<String, int>> tokens;

  /// Desde cuándo está anómalo cada país × tipo.
  final Map<String, DateTime> since;
  int offDay;
  final Set<String> offShown;

  static _State read(WatchStore s) {
    final j = s.part(SweepPart.stateKey);
    final m = j is Map ? j : const {};
    return _State(
      tokens: {
        for (final e in ((m['tok'] as Map?) ?? const {}).entries)
          '${e.key}': {
            for (final t in ((e.value as Map?) ?? const {}).entries)
              if (t.value is num) '${t.key}': (t.value as num).toInt(),
          },
      },
      since: {
        for (final e in ((m['since'] as Map?) ?? const {}).entries)
          '${e.key}': ?DateTime.tryParse('${e.value}'),
      },
      offDay: (m['offDay'] as num?)?.toInt() ?? 0,
      offShown: {for (final x in (m['offShown'] as List? ?? const [])) '$x'},
    );
  }

  void write(WatchStore s) => s.setPart(SweepPart.stateKey, {
    'tok': tokens,
    'since': {for (final e in since.entries) e.key: e.value.toIso8601String()},
    'offDay': offDay,
    'offShown': offShown.toList(),
  });
}
