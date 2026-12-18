import 'dart:math';

import '../../../core/events.dart';
import 'series.dart';

/// Descubridor de correlaciones: busca, entre TODAS las series, parejas en
/// las que una se adelanta a la otra, sin que nadie le diga cuáles mirar.
///
/// Método (las trampas clásicas, evitadas una a una):
///  1. Cambios, no niveles: se comparan los cambios diarios. Dos series que
///     simplemente suben con el tiempo parecen relacionadas sin estarlo
///     (correlación espuria por tendencia).
///  2. Escala robusta: cada cambio se divide por la MAD de la serie y se
///     recorta a ±4, para que un único día loco no fabrique una relación.
///  3. Factor común: todas las monedas se miden contra el euro; si el euro se
///     mueve, se mueven todas a la vez. A las monedas se les quita el
///     movimiento mediano del día antes de compararlas.
///  4. Retrasos: se prueban de 0 a [maxLag] días en ambos sentidos.
///  5. Comparaciones múltiples: con miles de parejas, cientos saldrían
///     «significativas» por azar. Cada pareja se corrige por los retrasos
///     probados (Bonferroni) y el conjunto por Benjamini–Hochberg (q < [fdr]).
///  6. Validación fuera de muestra: lo descubierto es solo «nuevo patrón».
///     Pasa a «confirmado» si vuelve a cumplirse con datos POSTERIORES al
///     descubrimiento, y a «descartado» si no.
abstract final class Discovery {
  static const maxLag = 14;

  /// Días que se miran.
  static const window = 180;

  /// Días comparados como mínimo (con menos, el azar manda).
  static const minOverlap = 40;

  /// Fuerza mínima: por debajo puede ser «significativo» pero no útil.
  static const minAbsR = 0.3;

  /// Tasa de falsos descubrimientos aceptada.
  static const fdr = 0.05;

  /// Datos nuevos necesarios para confirmar o descartar.
  static const minCheck = 30;

  /// Patrones que se guardan como mucho.
  static const maxLinks = 40;

  /// Cambio anómalo que activa un patrón confirmado (en unidades robustas).
  static const activeZ = 2.5;

  static double _median(List<double> v) {
    final s = [...v]..sort();
    final n = s.length;
    return n.isOdd ? s[n ~/ 2] : (s[n ~/ 2 - 1] + s[n ~/ 2]) / 2;
  }

  /// Cambios diarios en escala robusta, recortados a ±4.
  static List<double?> changes(List<double?> v) {
    final out = List<double?>.filled(v.length, null);
    final raw = <double>[];
    for (var i = 1; i < v.length; i++) {
      final a = v[i - 1], b = v[i];
      if (a != null && b != null) {
        out[i] = b - a;
        raw.add(b - a);
      }
    }
    if (raw.length < 10) return List<double?>.filled(v.length, null);
    final med = _median(raw);
    final mad = _median([for (final x in raw) (x - med).abs()]);
    final scale = 1.4826 * mad;
    if (scale <= 1e-12) return List<double?>.filled(v.length, null); // serie plana: nada que comparar
    return [for (final x in out) x == null ? null : ((x - med) / scale).clamp(-4.0, 4.0)];
  }

  /// Correlación de Pearson entre x[t] e y[t + lag].
  static ({double r, int n}) corr(List<double?> x, List<double?> y, int lag) {
    var n = 0;
    double sx = 0, sy = 0, sxx = 0, syy = 0, sxy = 0;
    for (var t = 0; t + lag < y.length && t < x.length; t++) {
      final a = x[t], b = y[t + lag];
      if (a == null || b == null) continue;
      n++;
      sx += a;
      sy += b;
      sxx += a * a;
      syy += b * b;
      sxy += a * b;
    }
    if (n < 3) return (r: 0, n: n);
    final cov = sxy - sx * sy / n;
    final vx = sxx - sx * sx / n, vy = syy - sy * sy / n;
    if (vx <= 0 || vy <= 0) return (r: 0, n: n);
    return (r: cov / sqrt(vx * vy), n: n);
  }

  /// p bilateral de una correlación (transformación de Fisher).
  static double pValue(double r, int n) {
    if (n < 4) return 1;
    final z = _atanh(r.clamp(-0.999999, 0.999999)) * sqrt(n - 3);
    return _erfc(z.abs() / sqrt2);
  }

  static double _atanh(double x) => 0.5 * log((1 + x) / (1 - x));

  /// Abramowitz y Stegun 7.1.26 (error < 1,5·10⁻⁷).
  static double _erfc(double x) {
    final t = 1 / (1 + 0.3275911 * x);
    final y =
        t * (0.254829592 + t * (-0.284496736 + t * (1.421413741 + t * (-1.453152027 + t * 1.061405429))));
    return y * exp(-x * x);
  }

  /// Series transformadas de los últimos [window] días hasta [today].
  static Map<String, List<double?>> prepare(SeriesBook book, int today) {
    final from = today - window;
    final out = <String, List<double?>>{};
    for (final id in book.data.keys) {
      out[id] = changes(book.aligned(id, from, today));
    }
    // Factor común de las monedas (todas medidas en euros).
    final fx = [for (final id in out.keys) if (id.startsWith('fx:')) id];
    if (fx.length >= 3) {
      for (var t = 0; t <= window; t++) {
        final day = [for (final id in fx) ?out[id]![t]];
        if (day.length < 3) continue;
        final m = _median(day);
        for (final id in fx) {
          final v = out[id]![t];
          if (v != null) out[id]![t] = v - m;
        }
      }
    }
    return out;
  }

  /// Dos series que no tiene sentido comparar (misma fuente y mismo país:
  /// son casi la misma medida).
  static bool _trivial(SeriesMeta a, SeriesMeta b) =>
      a.feed == b.feed && a.country != null && a.country == b.country;

  /// Busca parejas nuevas. Devuelve las que superan la corrección, de más
  /// fuerte a más débil.
  static List<DiscoveredLink> discover(SeriesBook book, DateTime now) {
    final today = SeriesBook.dayOf(now);
    final z = prepare(book, today);
    final ids = [
      for (final e in z.entries)
        if (e.value.whereType<double>().length >= minOverlap) e.key,
    ]..sort();
    final tests = 2 * maxLag + 1;
    final cands = <({String a, String b, int lag, double r, int n, double p})>[];
    for (var i = 0; i < ids.length; i++) {
      for (var j = i + 1; j < ids.length; j++) {
        final ma = book.meta[ids[i]]!, mb = book.meta[ids[j]]!;
        if (_trivial(ma, mb)) continue;
        ({String a, String b, int lag, double r, int n})? best;
        for (var lag = 0; lag <= maxLag; lag++) {
          for (final (lead, follow) in [(ids[i], ids[j]), if (lag > 0) (ids[j], ids[i])]) {
            final c = corr(z[lead]!, z[follow]!, lag);
            if (c.n < minOverlap) continue;
            if (best == null || c.r.abs() > best.r.abs()) {
              best = (a: lead, b: follow, lag: lag, r: c.r, n: c.n);
            }
          }
        }
        if (best == null || best.r.abs() < minAbsR) {
          // Cuenta igual para la corrección: se probó.
          cands.add((a: ids[i], b: ids[j], lag: 0, r: 0, n: 0, p: 1));
          continue;
        }
        final p = min(1.0, pValue(best.r, best.n) * tests);
        cands.add((a: best.a, b: best.b, lag: best.lag, r: best.r, n: best.n, p: p));
      }
    }
    // Benjamini–Hochberg.
    final m = cands.length;
    if (m == 0) return const [];
    final order = [...cands]..sort((x, y) => x.p.compareTo(y.p));
    var cutoff = -1;
    for (var k = 0; k < m; k++) {
      if (order[k].p <= (k + 1) / m * fdr) cutoff = k;
    }
    final out = <DiscoveredLink>[];
    for (var k = 0; k <= cutoff; k++) {
      final c = order[k];
      if (c.n == 0) continue;
      out.add(
        DiscoveredLink(
          a: c.a,
          b: c.b,
          aLabel: book.meta[c.a]!.label,
          bLabel: book.meta[c.b]!.label,
          lagDays: c.lag,
          r: c.r,
          n: c.n,
          q: min(1.0, c.p * m / (k + 1)),
          discoveredAt: now,
        ),
      );
    }
    out.sort((x, y) => y.r.abs().compareTo(x.r.abs()));
    return out;
  }

  /// Junta lo ya sabido con lo nuevo y valida lo sabido con datos posteriores
  /// a su descubrimiento. Marca como activos los confirmados cuya serie guía
  /// acaba de moverse de forma anómala.
  static List<DiscoveredLink> update(
    List<DiscoveredLink> known,
    List<DiscoveredLink> fresh,
    SeriesBook book,
    DateTime now,
  ) {
    final today = SeriesBook.dayOf(now);
    final byKey = {for (final l in known) l.key: l};
    for (final f in fresh) {
      byKey.putIfAbsent(f.key, () => f); // lo viejo conserva su fecha: así se puede validar
    }
    final out = <DiscoveredLink>[];
    for (final l in byKey.values) {
      if (!book.data.containsKey(l.a) || !book.data.containsKey(l.b)) continue;
      final from = SeriesBook.dayOf(l.discoveredAt);
      var link = l;
      if (today - from >= minCheck) {
        final x = changes(book.aligned(l.a, from, today));
        final y = changes(book.aligned(l.b, from, today));
        final c = corr(x, y, l.lagDays);
        if (c.n >= minCheck) {
          final p = pValue(c.r, c.n);
          final same = c.r.sign == l.r.sign;
          final status = same && p < 0.05
              ? PatternStatus.confirmed
              : (!same || p > 0.2)
              ? PatternStatus.refuted
              : l.status;
          link = l.copyWith(status: status, checkedR: c.r, checkedN: c.n);
        }
      }
      // ¿La guía se acaba de mover? (últimos 3 días)
      final recent = changes(book.aligned(l.a, today - window, today));
      final last = recent.sublist(max(0, recent.length - 3)).whereType<double>();
      final active = link.status == PatternStatus.confirmed && last.any((v) => v.abs() >= activeZ);
      // Lo descartado se olvida a los dos meses.
      if (link.status == PatternStatus.refuted && now.difference(l.discoveredAt).inDays > 60) continue;
      out.add(link.copyWith(activeNow: active));
    }
    out.sort((x, y) {
      final s = _rank(x).compareTo(_rank(y));
      return s != 0 ? s : y.r.abs().compareTo(x.r.abs());
    });
    return out.take(maxLinks).toList();
  }

  static int _rank(DiscoveredLink l) => l.activeNow
      ? 0
      : switch (l.status) {
          PatternStatus.confirmed => 1,
          PatternStatus.fresh => 2,
          PatternStatus.refuted => 3,
        };

  /// La frase para personas: «Cuando sube X, Y suele subir 5 días después».
  static String sentence(DiscoveredLink l) {
    final dir = l.r > 0 ? 'suele moverse en el mismo sentido' : 'suele moverse en sentido contrario';
    final when = l.lagDays == 0 ? 'el mismo día' : l.lagDays == 1 ? 'al día siguiente' : '${l.lagDays} días después';
    return 'Cuando cambia «${l.aLabel}», «${l.bLabel}» $dir $when.';
  }
}
