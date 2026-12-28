import 'dart:math' as math;

import '../../core/events.dart';
import '../../core/forecast.dart';
import '../../core/watch_east.dart';
import 'resolver.dart';

/// El libro: apunta, no repite, resuelve al vencer y guarda. Sin bus ni disco.
class BookLogic {
  /// Lo mínimo del plazo que hay que haber visto para decir «no pasó».
  static const minCoverage = 0.9;

  /// Lo que se espera a que alguien resuelva lo que la app no puede.
  static const patience = Duration(days: 14);

  /// Tope de lo guardado; se va lo resuelto más viejo.
  static const maxKept = 1500;

  final _all = <String, Forecast>{};

  /// Días en que respondió cada fuente.
  final _seen = <String, Set<int>>{};

  /// Del más nuevo al más viejo.
  List<Forecast> get all => _all.values.toList()
    ..sort((a, b) {
      final d = b.createdAt.compareTo(a.createdAt);
      return d != 0 ? d : a.id.compareTo(b.id);
    });

  Forecast? of(String id) => _all[id];
  bool hasOpen(String series) => _all.values.any((f) => f.open && (f.id == series || f.id.startsWith('$series@')));

  /// Apunta o actualiza. Lo cerrado no se toca. true: ha cambiado algo.
  bool register(RegisterForecast r) {
    final had = _all[r.id];
    if (had != null && !had.open) return false;
    if (r.full case final w? when had == null) {
      _all[r.id] = _safe(w);
      return true;
    }
    final p = r.probability;
    var f =
        had ??
        Forecast(
          id: r.id,
          question: r.question,
          criterion: r.criterion,
          refClass: r.refClass,
          createdAt: r.at,
          resolveBy: r.resolveBy,
          history: const [],
          baseRate: _prob(r.baseRate),
          word: r.word,
          rule: r.rule,
          known: r.known,
          emitter: r.emitter.isEmpty ? r.source : r.emitter,
        );
    // Un plazo que ya pasó no es un pronóstico, salvo que venga resuelto.
    if (had == null && !r.resolveBy.isAfter(r.at) && r.outcome == null && !r.voided) return false;
    var changed = had == null;
    if (_prob(p) case final q? when !r.at.isAfter(f.resolveBy) && (!f.calibrated || (f.latest - q).abs() >= 0.01)) {
      final h = [...f.history, (at: r.at, p: q)];
      f = f.copyWith(history: h.length > 60 ? h.sublist(h.length - 60) : h);
      changed = true;
    }
    if (r.outcome != null) {
      f = f.copyWith(outcome: r.outcome, resolvedAt: r.at);
      changed = true;
    } else if (r.voided) {
      f = f.copyWith(voided: true, voidReason: r.voidReason ?? 'No se pudo comprobar.', resolvedAt: r.at);
      changed = true;
    }
    if (changed) _all[r.id] = f;
    return changed;
  }

  /// Un número que no es una probabilidad no entra.
  static double? _prob(double? p) => p == null || p.isNaN || p < 0 || p > 1 ? null : p;

  static Forecast _safe(Forecast f) => f.copyWith(
    history: [
      for (final h in f.history)
        if (_prob(h.p) != null) h,
    ],
  );

  bool resolve(String id, bool? happened, DateTime now, {String? evidence}) {
    final f = _all[id];
    if (f == null || !f.open) return false;
    _all[id] = happened == null
        ? f.copyWith(voided: true, voidReason: evidence ?? 'Anulado por ti.', resolvedAt: now)
        : f.copyWith(outcome: happened, resolvedAt: now, evidence: evidence);
    return true;
  }

  /// Ese día la fuente respondió.
  void saw(String feed, DateTime at) => (_seen[feed] ??= {}).add(Resolver.dayOf(at));

  bool onWorld(WorldSnapshot w) {
    if (w.fromCache) return false;
    for (final s in w.feeds) {
      if (s.ok) saw(s.id, w.checkedAt);
    }
    var changed = false;
    for (final f in all.where((f) => f.open)) {
      if (Resolver.happened(f, w) case final e?) changed = resolve(f.id, true, w.at, evidence: e) || changed;
    }
    return changed;
  }

  bool onEast(EastFlankBoard b) {
    var changed = false;
    for (final f in all.where((f) => f.open)) {
      if (Resolver.happenedEast(f, b) case final e?) changed = resolve(f.id, true, b.at, evidence: e) || changed;
    }
    return changed;
  }

  /// Cierra lo vencido: «no pasó» solo si se estuvo mirando; si no, se anula.
  bool settle(DateTime now) {
    var changed = false;
    for (final f in all.where((f) => f.open && now.isAfter(f.resolveBy))) {
      final r = f.rule;
      final late = now.difference(f.resolveBy);
      if (r != null && r.automatic) {
        // Un día de margen: la fuente puede contar hoy lo de ayer.
        if (late < const Duration(days: 1)) continue;
        final c = Resolver.coverage(f, _seen[r.feed] ?? const {}, r.memoryDays);
        changed = c >= minCoverage
            ? resolve(f.id, false, now, evidence: 'La fuente respondió y no apareció nada en el plazo.')
            : resolve(
                f.id,
                null,
                now,
                evidence: 'Solo se pudo mirar el ${(c * 100).floor()} % del plazo: no se sabe si pasó.',
              );
      } else if (late > patience) {
        changed = resolve(f.id, null, now, evidence: 'Venció y nadie pudo comprobarlo.');
      }
    }
    final cut = Resolver.dayOf(now) - 800;
    for (final d in _seen.values) {
      d.removeWhere((x) => x < cut);
    }
    if (_all.length > maxKept) {
      final old = [for (final f in all.reversed) if (!f.open) f.id];
      old.take(math.min(old.length, _all.length - maxKept)).forEach(_all.remove);
    }
    return changed;
  }

  Map<String, Object?> toJson() => {
    'v': 1,
    'all': [for (final f in _all.values) f.toJson()],
    'seen': {for (final e in _seen.entries) e.key: e.value.toList()},
  };

  /// Suma lo guardado a lo que ya haya llegado; lo guardado manda.
  void load(Object? j) {
    if (j is! Map) throw const FormatException('libro ilegible');
    for (final x in (j['all'] as List? ?? const [])) {
      if (Forecast.fromJson(x) case final f?) _all[f.id] = f;
    }
    for (final e in ((j['seen'] as Map?) ?? const {}).entries) {
      (_seen['${e.key}'] ??= {}).addAll([
        for (final d in (e.value as List? ?? const []))
          if (d is int) d,
      ]);
    }
  }
}
