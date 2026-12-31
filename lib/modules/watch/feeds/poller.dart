import 'dart:async';
import 'dart:math' as math;

import '../../../core/news.dart';
import '../../../core/sanctions.dart';
import '../../../core/situation.dart';
import '../../../core/strategic_filter.dart';
import '../../../core/watch.dart';
import '../net.dart';
import '../part.dart';
import '../store.dart';
import 'catalog.dart';
import 'scan.dart';

/// Lo que se recuerda de una fuente entre vueltas y entre arranques.
class FeedMemo {
  FeedMemo({this.etag, this.modified, this.next, this.last, this.fails = 0, this.stretch = 1, this.wire = 0});
  String? etag;
  String? modified;

  /// Cuándo toca otra vez (null: nunca se ha mirado).
  DateTime? next;
  DateTime? last;
  int fails;

  /// Cuánto se ha estirado su ritmo por no traer nada nuevo.
  double stretch;

  /// Lo que pesó la última vez, en bytes.
  int wire;

  Map<String, Object?> toJson() => {
    'e': ?etag,
    'm': ?modified,
    'n': ?next?.millisecondsSinceEpoch,
    'l': ?last?.millisecondsSinceEpoch,
    if (fails > 0) 'f': fails,
    if (stretch > 1) 's': double.parse(stretch.toStringAsFixed(2)),
    if (wire > 0) 'w': wire,
  };

  static FeedMemo from(Object? j) {
    if (j is! Map) return FeedMemo();
    DateTime? t(Object? v) => v is int ? DateTime.fromMillisecondsSinceEpoch(v, isUtc: true) : null;
    return FeedMemo(
      etag: j['e'] as String?,
      modified: j['m'] as String?,
      next: t(j['n']),
      last: t(j['l']),
      fails: (j['f'] as num?)?.toInt() ?? 0,
      stretch: (j['s'] as num?)?.toDouble() ?? 1,
      wire: (j['w'] as num?)?.toInt() ?? 0,
    );
  }
}

/// En qué condiciones se sondea: manda sobre el ritmo y el tope de datos.
enum FeedMode {
  /// Wifi y batería normal.
  normal(36, 1),

  /// Datos móviles.
  metered(15, 3),

  /// Batería baja: solo lo importante, y más despacio.
  saver(10, 6),

  /// La central: no gasta datos de nadie.
  server(4000, 1);

  const FeedMode(this.megabytes, this.slower);

  /// Tope de datos al día.
  final int megabytes;

  /// Cuánto se alarga el ritmo de lo que no es de primera fila.
  final int slower;
}

/// El sondeo: decide qué fuentes tocan, las lee pocas a la vez y con tope de
/// tiempo, y ajusta el ritmo de cada una a lo que trae.
///
/// - Petición condicional: si no hay nada nuevo, la web contesta «304» sin
///   mandar el feed.
/// - Si no trae novedades, se estira hasta el máximo de su nivel; si las trae,
///   vuelve a su ritmo. Si falla, espera cada vez el doble (hasta un día).
/// - Un tope de datos al día que se reparte por horas: si se va por encima, lo
///   que no es de primera fila espera.
class FeedPoller {
  FeedPoller({this.parallel = 12, this.timeout = const Duration(seconds: 8), this.maxEntries = 40});

  /// Fuentes a la vez.
  final int parallel;

  /// Tope por fuente, de principio a fin.
  final Duration timeout;
  final int maxEntries;

  static const _key = 'feeds';

  /// Lo que gasta una petición aunque no traiga nada: abrir la conexión
  /// cifrada y las cabeceras (medida típica, en bytes).
  static const overhead = 5 * 1024;

  /// Titulares de prensa que no pasan el filtro: se guardan solo mientras
  /// cuentan para agrupar.
  static const window = NewsDesk.window;

  final _memos = <String, FeedMemo>{};
  int _day = 0;
  int _spent = 0;
  DateTime? _quiet;
  WatchStore? _from;

  /// Bytes gastados hoy (con el coste de abrir conexiones).
  int get spentToday => _spent;
  FeedMemo? memo(String id) => _memos[id];

  /// La agenda ha cambiado por fuera (llegó la central): se vuelve a leer.
  void reload() => _from = null;

  void _load(WatchStore s) {
    if (identical(_from, s)) return;
    _from = s;
    _memos.clear();
    final j = s.part(_key);
    if (j is! Map) return;
    _day = (j['day'] as num?)?.toInt() ?? 0;
    _spent = (j['spent'] as num?)?.toInt() ?? 0;
    for (final e in ((j['f'] as Map?) ?? const {}).entries) {
      _memos['${e.key}'] = FeedMemo.from(e.value);
    }
  }

  void _save(WatchStore s, FeedCatalog all) {
    s.setPart(_key, {
      'day': _day,
      'spent': _spent,
      'f': {for (final e in _memos.entries) if (all.byId.containsKey('news:${e.key}')) e.key: e.value.toJson()},
    });
  }

  void _today(DateTime now) {
    final d = WatchStore.dayOf(now);
    if (d == _day) return;
    _day = d;
    _spent = 0;
  }

  /// ¿Va por encima de lo que toca a esta hora? Se deja gastar una quinta
  /// parte de golpe: la primera vuelta del día se lo lleva casi todo entero.
  bool _over(DateTime now, int cap) {
    final part = 0.2 + 0.8 * (now.hour * 60 + now.minute) / 1440;
    return _spent > cap * part;
  }

  /// El ritmo actual de una fuente.
  static Duration interval(FeedLevel level, FeedMemo m, {FeedMode mode = FeedMode.normal, bool vigilant = false}) {
    final base = level == FeedLevel.critical && vigilant ? const Duration(minutes: 5) : level.every;
    if (m.fails > 0) {
      final wait = base * math.pow(2, math.min(m.fails, 7)).toInt();
      return wait > const Duration(hours: 24) ? const Duration(hours: 24) : wait;
    }
    var t = base * (level == FeedLevel.critical && vigilant ? 1 : m.stretch);
    if (t > level.atMost) t = level.atMost;
    if (level != FeedLevel.critical) return t * mode.slower;
    // La primera fila también afloja, pero menos.
    return switch (mode) {
      FeedMode.normal || FeedMode.server => t,
      FeedMode.metered => vigilant ? t : t * 2,
      FeedMode.saver => t * (vigilant ? 2 : 4),
    };
  }

  /// Las que tocan ahora: las que más llevan esperando primero, alternando
  /// bloques para que ninguno se quede atrás.
  List<FeedSource> due(
    FeedCatalog all,
    WatchStore store,
    DateTime now, {
    required bool Function(FeedSource f) pick,
    FeedMode mode = FeedMode.normal,
    bool force = false,
    bool vigilant = false,
  }) {
    _load(store);
    _today(now);
    if (!force && _quiet != null && now.isBefore(_quiet!)) return const [];
    // En modo vigilancia (una crisis) se permite gastar el doble.
    final cap = mode.megabytes * 1024 * 1024 * (vigilant ? 2 : 1);
    final over = _over(now, cap);
    final byBloc = <Bloc, List<FeedSource>>{};
    for (final f in all.sources) {
      if (!pick(f)) continue;
      final m = _memos[f.id];
      final critical = f.level == FeedLevel.critical;
      if (!critical && over && (m?.next != null || _spent > cap * 0.9)) continue;
      // Con el tope del día gastado, hasta la primera fila baja a una por hora.
      if (critical && _spent > cap && m?.last != null && now.difference(m!.last!) < const Duration(hours: 1)) continue;
      if (mode == FeedMode.saver && f.level == FeedLevel.slow && m?.next != null) continue;
      final at = m?.next;
      final again = force && critical && (m?.last == null || now.difference(m!.last!) > const Duration(minutes: 2));
      if (at != null && at.isAfter(now) && !again) continue;
      (byBloc[f.bloc] ??= []).add(f);
    }
    // Cuánto lleva esperando, en veces su ritmo: así las lentas no se quedan
    // sin turno cuando los datos van justos. Las nunca leídas, delante.
    double overdue(FeedSource f) {
      final m = _memos[f.id];
      if (m?.next == null) return double.infinity;
      return now.difference(m!.next!).inSeconds / interval(f.level, m, mode: mode).inSeconds;
    }

    for (final l in byBloc.values) {
      l.sort((a, b) {
        final c = overdue(b).compareTo(overdue(a));
        return c != 0 ? c : a.level.index.compareTo(b.level.index);
      });
    }
    final out = <FeedSource>[];
    for (var i = 0; byBloc.values.any((l) => l.length > i); i++) {
      for (final l in byBloc.values) {
        if (i < l.length) out.add(l[i]);
      }
    }
    return out;
  }

  /// Lee [list] sin pasar de [budget] en total. Lo que no dé tiempo sigue
  /// tocando y va en la vuelta siguiente.
  Future<List<Observation>> read(
    FeedCatalog all,
    List<FeedSource> list,
    WatchNet net,
    WatchStore store,
    DateTime now, {
    FeedMode mode = FeedMode.normal,
    bool vigilant = false,
    Duration budget = const Duration(seconds: 45),
  }) async {
    if (list.isEmpty) return const [];
    final sw = Stopwatch()..start();
    final out = <Observation>[];
    final failed = <FeedSource, Object>{};
    var ok = 0, next = 0;
    Future<void> worker() async {
      while (next < list.length && sw.elapsed < budget) {
        final f = list[next++];
        final m = _memos[f.id] ??= FeedMemo();
        try {
          final r = await net
              .conditional(
                Uri.parse(f.url),
                etag: m.etag,
                modified: m.modified,
                timeout: timeout,
                enough: (b) => _enough(f, b, store, now),
              )
              .timeout(timeout + const Duration(seconds: 1));
          _spent += r.wire + overhead;
          ok++;
          final text = r.fresh ? FeedScan.decode(r.body) : '';
          if (r.fresh && !text.contains('<')) throw const WatchNetError('No es un feed');
          final got = r.fresh ? parse(f, text, now, max: maxEntries) : const <Observation>[];
          final news = got.where((o) => store.observation(o.id) == null).length;
          out.addAll(got);
          m
            ..etag = r.fresh ? r.etag : m.etag
            ..modified = r.fresh ? r.modified : m.modified
            ..wire = r.fresh ? r.wire : m.wire
            ..fails = 0
            ..last = now
            ..stretch = news > 0 ? math.max(1, m.stretch * 0.6) : math.min(6, m.stretch * 1.4);
          m.next = now.add(_spread(f.id, interval(f.level, m, mode: mode, vigilant: vigilant)));
          _health(store, f, m, now, mode: mode, vigilant: vigilant, seen: news);
        } catch (e) {
          _spent += overhead;
          failed[f] = e;
        }
      }
    }

    await Future.wait([for (var i = 0; i < math.min(parallel, list.length); i++) worker()]);
    // Si no contesta nadie, lo que falta es internet: no se culpa a las webs.
    if (ok == 0 && failed.length >= 3) {
      _quiet = now.add(const Duration(minutes: 3));
      for (final f in failed.keys) {
        _health(store, f, _memos[f.id]!, now, mode: mode, vigilant: vigilant, error: failed[f], blame: false);
      }
      _save(store, all);
      throw const WatchNetError('No responde ningún medio');
    }
    _quiet = null;
    for (final e in failed.entries) {
      final m = _memos[e.key.id]!
        ..fails += 1
        ..last = now;
      m.next = now.add(interval(e.key.level, m, mode: mode, vigilant: vigilant));
      _health(store, e.key, m, now, mode: mode, vigilant: vigilant, error: e.value);
    }
    _save(store, all);
    return out;
  }

  /// ¿Basta con lo que ha llegado? Sí con el tope de entradas o, en los feeds
  /// que van de nuevo a viejo, tras tres seguidas que ya se tienen o que son
  /// demasiado viejas. Ahorra casi todo lo que pesan los que mandan el
  /// artículo entero.
  bool _enough(FeedSource f, List<int> body, WatchStore store, DateTime now) {
    if (!f.newestFirst) return false;
    final got = FeedScan.parse(FeedScan.decode(body), max: maxEntries, whole: true);
    if (got.length >= maxEntries) return true;
    var known = 0;
    for (final e in got) {
      final at = e.at;
      final old = at == null || now.difference(at) > window;
      known = old || store.observation(_idOf(f, e)) != null ? known + 1 : 0;
      if (known >= 3) return true;
    }
    return false;
  }

  static String _idOf(FeedSource f, FeedItem e) => stableId('n:${f.id}', e.link.isEmpty ? e.title : e.link);

  /// Un poco antes o después según la fuente, para que no toquen todas juntas.
  static Duration _spread(String id, Duration d) {
    final h = int.parse(stableId('', id).replaceAll(RegExp('[^0-9a-f]'), '').padLeft(4, '0').substring(0, 4), radix: 16);
    return d * (0.9 + 0.2 * (h % 1000) / 1000);
  }

  void _health(
    WatchStore store,
    FeedSource f,
    FeedMemo m,
    DateTime now, {
    required FeedMode mode,
    required bool vigilant,
    int seen = 0,
    Object? error,
    bool blame = true,
  }) {
    final prev = store.health[f.sourceId];
    store.health[f.sourceId] = SourceHealth(
      sourceId: f.sourceId,
      lastOk: error == null ? now : prev?.lastOk,
      lastTry: now,
      lastError: error == null
          ? null
          : error is TimeoutException
          ? 'Tiempo agotado'
          : '$error',
      failures: error == null ? 0 : (blame ? m.fails : prev?.failures ?? 0),
      observations24h: error == null && seen > 0 ? seen : prev?.observations24h ?? 0,
      // Su ritmo sin contar los fallos: así un fallo largo sí se nota.
      every: interval(f.level, FeedMemo(stretch: m.stretch), mode: mode, vigilant: vigilant),
    );
  }

  /// De un feed a observaciones: titular, entradilla corta y enlace.
  static List<Observation> parse(FeedSource f, String text, DateTime now, {int max = 40}) {
    final out = <Observation>[];
    // La última puede venir cortada: no se adivina lo que falta.
    final all = FeedScan.parse(text, max: f.newestFirst ? max : 500, whole: true);
    // Unas webs ponen lo nuevo al final: se ordena antes de recortar.
    if (!f.newestFirst) {
      final old = DateTime.utc(1970);
      all.sort((a, b) => (b.at ?? old).compareTo(a.at ?? old));
    }
    for (final e in all.take(max)) {
      final at = e.at;
      if (at == null || now.difference(at) > window || e.title.length < 12) continue;
      final link = e.link.isEmpty ? null : e.link;
      if (EuSanctions.isBlockedUrl(link)) continue;
      final v = StrategicFilter.judge(e.title);
      out.add(
        Observation(
          id: _idOf(f, e),
          sourceId: f.sourceId,
          at: at.isAfter(now) ? now : at,
          title: e.title,
          // La entradilla solo se guarda si la noticia interesa: con miles de
          // titulares, es lo que más ocupa.
          summary: v.gate == StrategicGate.drop ? '' : e.summary,
          url: link,
          lang: f.lang,
          dimension: Dimension.world,
          countries: {if (f.country == 'BE' && !f.specialist) 'BE'},
          tags: {
            'news',
            if (v.gate != StrategicGate.drop) FeedTags.strategic,
            if (!StrategicFilter.languages.contains(f.lang)) FeedTags.translate,
            if (f.layers.length == 1 && f.layers.first == SituationDomain.cyber && f.kind == WatchSourceKind.media) 'cyberpress',
          },
        ),
      );
    }
    return out;
  }
}

abstract final class FeedTags {
  /// Pasó el filtro geoestratégico (o quedó en señal débil).
  static const strategic = 'estrategica';

  /// En un idioma que el filtro no lee: hay que traducirlo para juzgarlo.
  static const translate = 'traducir';
}

/// Una pasada del sondeo como recolector del centro. Hay dos: la primera fila,
/// que va antes que nada para tener algo que enseñar en segundos, y el resto.
class FeedSweep implements SelfTimed {
  FeedSweep({required this.first, required this.poller, required this.load, this.unmetered, this.mode});

  /// Fijo (la central); null: según la batería y la red.
  final FeedMode? mode;
  @override
  final bool first;
  final FeedPoller poller;
  final Future<FeedCatalog> Function() load;

  /// ¿Wifi? Sin saberlo, se cuenta como datos móviles solo si la app lo dice.
  final Future<bool> Function()? unmetered;
  FeedCatalog _all = FeedCatalog.empty;

  @override
  String get id => first ? 'feeds:primera' : 'feeds:resto';
  @override
  Speed get speed => first ? Speed.fast : Speed.medium;
  @override
  bool get heavy => false;
  @override
  List<IntelSource> get sources => [for (final f in _all.sources) if (_mine(f)) f.source];

  bool _mine(FeedSource f) => (f.level == FeedLevel.critical) == first;

  Future<FeedMode> _mode(bool saving) async {
    if (mode case final m?) return m;
    if (saving) return FeedMode.saver;
    final u = unmetered;
    if (u == null) return FeedMode.normal;
    final free = await u().timeout(const Duration(seconds: 2), onTimeout: () => false);
    return free ? FeedMode.normal : FeedMode.metered;
  }

  @override
  bool isDue(WatchStore store, DateTime now, {required bool saving}) =>
      _all.sources.isEmpty || poller.due(_all, store, now, pick: _mine, mode: mode ?? (saving ? FeedMode.saver : FeedMode.normal)).isNotEmpty;

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    _all = await load();
    // Las que ya no están en el catálogo dejan de contar.
    c.store.health.removeWhere((k, _) => k.startsWith('news:') && !_all.byId.containsKey(k));
    final how = await _mode(c.saving);
    final list = poller.due(_all, c.store, c.now, pick: _mine, mode: how, force: c.force, vigilant: c.vigilant);
    return poller.read(
      _all,
      list,
      c.net,
      c.store,
      c.now,
      mode: how,
      vigilant: c.vigilant,
      budget: Duration(seconds: mode == FeedMode.server ? 80 : (first ? 14 : 45)),
    );
  }
}
