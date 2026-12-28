import 'dart:math';

import '../../core/events.dart';
import '../../core/situation.dart';
import '../../core/watch.dart' show SourceHealthReport;

/// Qué se está viendo de verdad, con la salud real de las fuentes. Sin datos
/// no hay calma: si una capa no llega al mínimo de fuentes durante un rato,
/// está a ciegas, y se distingue si falta internet, si fallan las fuentes o
/// si la app estuvo parada.
class CoverageLogic {
  CoverageLogic({required this._now});
  final DateTime Function() _now;

  final _seen = <String, _Pulse>{};
  final _low = <SituationDomain, DateTime>{};
  DateTime? _startedAt;

  /// Una capa tiene que llevar este rato por debajo del mínimo para darla por ciega.
  static const patience = Duration(minutes: 45);

  /// Sin respuesta de nadie durante este rato: falta internet.
  static const offlineAfter = Duration(minutes: 30);

  /// Sin ni siquiera intentarlo durante este rato: Android paró la app.
  static const asleepAfter = Duration(minutes: 150);

  /// Capas que miran las fuentes del Mundo (módulo `osint`).
  static const _world = <String, Set<SituationDomain>>{
    'gdacs': {SituationDomain.natural},
    'usgs': {SituationDomain.natural},
    'eonet': {SituationDomain.natural},
    'emsc': {SituationDomain.natural},
    'cap': {SituationDomain.natural},
    'firms': {SituationDomain.natural},
    'swpc': {SituationDomain.space},
    'state': {SituationDomain.political, SituationDomain.military},
    'easa': {SituationDomain.military},
    'adsb': {SituationDomain.military},
    'sky': {SituationDomain.military},
    'views': {SituationDomain.military},
    'warn': {SituationDomain.military, SituationDomain.political},
    'kev': {SituationDomain.cyber},
    'ioda': {SituationDomain.energy, SituationDomain.cyber},
    'power': {SituationDomain.energy},
    'fx': {SituationDomain.economic},
    'ships': {SituationDomain.economic},
    'fao': {SituationDomain.economic},
    'eurostat': {SituationDomain.economic},
    'who': {SituationDomain.health},
    'resp': {SituationDomain.health},
    'tension': {SituationDomain.social},
    'home': {SituationDomain.social},
    'gdelt': {SituationDomain.social},
  };

  /// Capas que mira un recolector del centro de inteligencia, por su id.
  static Set<SituationDomain> domainsOf(String id) {
    // Los consejos de viaje y los avisos de vuelo entran con la capa química y
    // nuclear, pero lo que ven es política y espacio aéreo.
    if (id.startsWith('cbrn-travel')) return const {SituationDomain.political};
    if (id == 'cbrn-easa' || id == 'cbrn-jwc') return const {SituationDomain.military};
    if (id == 'cbrn-who' || id == 'cbrn-ecdc') return const {SituationDomain.health, SituationDomain.cbrn};
    if (id.startsWith('cbrn')) return const {SituationDomain.cbrn};
    if (id.startsWith('imint')) return const {SituationDomain.military};
    if (id == 'east-ais') return const {SituationDomain.hybrid};
    if (id == 'east-gnss') return const {SituationDomain.hybrid, SituationDomain.military};
    if (id.startsWith('east')) return const {SituationDomain.military, SituationDomain.hybrid};
    if (id.startsWith('voice')) return const {SituationDomain.political};
    if (id.startsWith('news')) return const {SituationDomain.political, SituationDomain.social};
    if (id == 'gdelt-raw') return const {SituationDomain.social};
    if (id.startsWith('dims:cyber') || const {'dims:kev', 'dims:certeu', 'dims:ccb', 'dims:ransomware'}.contains(id)) {
      return const {SituationDomain.cyber};
    }
    return switch (id) {
      'dims:cloudflare' => const {SituationDomain.energy, SituationDomain.cyber},
      'dims:agsi' || 'dims:energycharts' => const {SituationDomain.energy},
      'dims:swpc' || 'dims:swpc-alerts' => const {SituationDomain.space},
      // Lo técnico, los mercados de apuestas y lo que no se conoce no cuenta
      // para ninguna capa: decir que se ve algo por ellos sería mentira.
      _ => const {},
    };
  }

  void onHealth(SourceHealthReport r) {
    final listed = {for (final s in r.sources) if (s.id.startsWith(_press)) s.id: s.layers};
    for (final e in r.health.entries) {
      final press = e.key.startsWith(_press);
      // Una fuente que ya no está en el catálogo no cuenta como caída.
      if (press && listed.isNotEmpty && !listed.containsKey(e.key)) {
        _seen.remove('centro:${e.key}');
        continue;
      }
      final own = listed[e.key];
      final d = own != null && own.isNotEmpty ? own : domainsOf(e.key);
      if (d.isEmpty) continue;
      _seen['centro:${e.key}'] = _Pulse(
        d,
        e.value.lastOk,
        e.value.lastTry,
        e.value.every ?? const Duration(hours: 1),
        press: press,
      );
    }
  }

  static const _press = 'news:';

  /// Capas que se miden con aparatos (sismógrafos, radiación, sol, red
  /// eléctrica). Que la prensa responda no tapa que falten los sensores.
  static const measured = {
    SituationDomain.natural,
    SituationDomain.cbrn,
    SituationDomain.space,
    SituationDomain.energy,
  };

  /// Cuántas tienen que responder. Con pocas, un tercio. Con cientos, pedir un
  /// tercio diría «a ciegas» viendo decenas: basta con unas cuantas, hasta 12.
  static int needed(int expected) =>
      expected <= 12 ? max(1, (expected / 3).ceil()) : min(12, 4 + ((expected - 12) / 10).ceil());

  void onWorld(WorldSnapshot s) {
    // Lo guardado, sin ninguna respuesta nueva: el intento es de ahora, aunque
    // la última vez buena sea la de antes.
    final failedNow = s.fromCache && s.feeds.isNotEmpty && s.feeds.every((f) => !f.ok);
    final tried = failedNow ? s.at : s.checkedAt;
    for (final f in s.feeds) {
      final d = _world[f.id];
      if (d == null) continue;
      final prev = _seen['mundo:${f.id}'];
      final ok = f.ok ? _later(prev?.ok, s.checkedAt) : prev?.ok;
      _seen['mundo:${f.id}'] = _Pulse(d, ok, _later(prev?.tried, tried), const Duration(hours: 1));
    }
  }

  static DateTime? _later(DateTime? a, DateTime? b) => a == null || (b != null && b.isAfter(a)) ? b : a;

  CoverageBoard evaluate() {
    final now = _now();
    _startedAt ??= now;
    DateTime? lastOk, lastTry;
    for (final p in _seen.values) {
      lastOk = _later(lastOk, p.ok);
      lastTry = _later(lastTry, p.tried);
    }
    final since = lastOk ?? _startedAt!;
    final asleep = now.difference(lastTry ?? _startedAt!) > asleepAfter;
    // Varias lo han intentado después de la última respuesta y ninguna llegó.
    final failing = _seen.values.where((p) => p.tried != null && p.tried!.isAfter(since)).length;
    final offline = !asleep && failing >= 3 && now.difference(since) >= offlineAfter;

    final layers = <LayerCoverage>[];
    final causes = <SituationDomain, BlindCause>{};
    for (final d in SituationDomain.values) {
      var mine = [for (final p in _seen.values) if (p.domains.contains(d)) p];
      if (measured.contains(d) && mine.any((p) => !p.press)) mine = [for (final p in mine) if (!p.press) p];
      if (mine.isEmpty && !CoverageBoard.keyLayers.contains(d)) continue; // esa capa aún no existe
      final alive = mine.where((p) => p.fresh(now, stretch: !asleep)).length;
      final expected = max(mine.length, 1);
      final enough = alive >= needed(expected);
      DateTime? newest;
      for (final p in mine) {
        newest = _later(newest, p.ok);
      }
      if (enough) {
        _low.remove(d);
      } else {
        // Si no responde ninguna, desde la última vez que respondió alguna.
        _low[d] ??= alive == 0 ? (newest ?? _startedAt!) : now;
      }
      final low = _low[d];
      final DateTime? blindSince;
      if (offline) {
        blindSince = low != null && low.isBefore(since) ? low : since;
        causes[d] = BlindCause.offline;
      } else if (low != null && now.difference(low) >= patience) {
        blindSince = low;
        causes[d] = asleep ? BlindCause.asleep : BlindCause.broken;
      } else {
        blindSince = null;
      }
      layers.add(LayerCoverage(domain: d, expected: expected, alive: offline ? 0 : alive, blindSince: blindSince));
    }
    return CoverageBoard(
      source: 'desk',
      at: now,
      layers: layers,
      online: !offline,
      offlineSince: offline ? since : null,
      causes: causes,
    );
  }

  Map<String, Object?> toJson() => {for (final e in _low.entries) e.key.name: e.value.toIso8601String()};

  void load(Object? j) {
    if (j is! Map) return;
    for (final d in SituationDomain.values) {
      if (DateTime.tryParse('${j[d.name]}') case final t?) _low[d] ??= t;
    }
  }
}

class _Pulse {
  const _Pulse(this.domains, this.ok, this.tried, this.every, {this.press = false});

  /// Un medio o comunicado del catálogo, no un aparato ni un registro.
  final bool press;
  final Set<SituationDomain> domains;
  final DateTime? ok;
  final DateTime? tried;

  /// Cada cuánto se espera algo de ella.
  final Duration every;

  /// Sigue viva si respondió en las tres últimas veces que tocaba.
  ///
  /// Con cientos de medios y un tope de datos, uno que respondió bien puede
  /// tardar horas en volver a leerse, y no está caído. Con [stretch] se le da
  /// ese margen mientras su último intento saliera bien. Si la app estuvo
  /// parada no: entonces no miraba nadie.
  bool fresh(DateTime now, {bool stretch = true}) {
    final last = ok;
    if (last == null) return false;
    var margin = every * 3 + const Duration(minutes: 5);
    if (press && stretch && !(tried?.isAfter(last) ?? false) && margin < queued) margin = queued;
    return now.difference(last) <= margin;
  }

  static const queued = Duration(hours: 8);
}
