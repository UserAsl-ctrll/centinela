/// Lo que enseña «Hoy», ya pensado y sin pantalla: ¿tengo que hacer algo?,
/// qué no se ve, qué ha cambiado y el parte hablado. Puro: se prueba solo.
library;

import 'alert_prefs.dart';
import 'brain.dart';
import 'rings.dart';
import 'situation.dart';
import 'situation_theatres.dart';

/// La respuesta de la cabecera.
enum TodayAsk {
  /// Aún no ha llegado nada: no se puede contestar.
  waiting,

  /// No se ve ninguna capa (o lo último es viejo): tampoco se puede contestar.
  blind,
  nothing,
  prepare,
  act,
}

/// Frases compartidas por las pantallas, el mensaje a la familia y el resumen.
abstract final class SituationText {
  static String two(int n) => n.toString().padLeft(2, '0');

  static bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  /// «las 06:10», «las 06:10 de ayer», «las 06:10 del 21/12».
  static String clock(DateTime at, DateTime now) {
    final l = at.toLocal(), n = now.toLocal();
    final h = 'las ${two(l.hour)}:${two(l.minute)}';
    if (_sameDay(l, n)) return h;
    if (_sameDay(l, DateTime(n.year, n.month, n.day - 1))) return '$h de ayer';
    return '$h del ${l.day}/${l.month}';
  }

  /// «hace 5 min», «hace 3 h», «hace 2 d».
  static String ago(DateTime at, DateTime now) {
    final m = now.difference(at).inMinutes;
    if (m < 1) return 'ahora mismo';
    if (m < 60) return 'hace $m min';
    if (m < 48 * 60) return 'hace ${m ~/ 60} h';
    return 'hace ${m ~/ (24 * 60)} d';
  }

  /// La probabilidad como frecuencia, que se entiende mejor que un porcentaje.
  static String often(double p) {
    if (p < 0.01) return 'menos de 1 de cada 100 veces';
    if (p < 0.075) return 'alrededor de 1 de cada ${(1 / p).round()} veces';
    if (p >= 0.95) return 'casi siempre, aunque no es seguro';
    final n = (p * 10).round();
    return n == 1 ? 'alrededor de 1 de cada 10 veces' : 'unas $n de cada 10 veces';
  }

  static String percent(double p) => p > 0 && p < 0.01 ? 'menos del 1 %' : '${(p * 100).round()} %';

  /// Frente a lo normal.
  static String versusNormal(SituationOutlook o) {
    final base = 'Lo normal, sin señales especiales, es ${often(o.baseRate)}.';
    if (o.baseRate <= 0) return 'No tenemos con qué comparar lo normal.';
    final r = o.p / o.baseRate;
    if (r >= 1.25) return '$base Ahora es más probable que de costumbre.';
    if (r <= 0.8) return '$base Ahora es menos probable que de costumbre.';
    return '$base Ahora está como siempre.';
  }

  /// «en los próximos 7 días».
  static String horizon(Duration d) => d.inHours < 48
      ? 'en las próximas ${d.inHours} horas'
      : 'en los próximos ${d.inDays} días';

  static String origins(Situation s) {
    final n = s.origins.length;
    return n == 1 ? '1 origen' : '$n orígenes independientes';
  }

  static String trend(int t) => t > 0
      ? 'Va a más'
      : t < 0
      ? 'Va a menos'
      : 'Sin cambios';

  /// Cómo te toca, en una línea.
  static String touch(Situation s) =>
      s.impact.firstOrNull ??
      switch (s.reach) {
        2 => 'Pasa en tu país. Aún no sabemos si te afecta en el día a día.',
        1 when Theatres.ofSituation(s.id)?.core.any(Rings.of('BE').region.contains) ?? true => 'Pasa en Europa. No vemos que te afecte en el día a día.',
        1 => 'Pasa lejos, aunque puede llegar a Europa. No vemos que te afecte en el día a día.',
        _ => 'Pasa lejos. No vemos que te afecte en el día a día.',
      };

  /// Por qué estamos así de seguros.
  static List<String> confidenceWhy(Situation s, {LayerCoverage? coverage}) {
    final kinds = s.kinds;
    final against = {for (final e in s.evidence) if (e.against) e.origin}.length;
    return [
      s.origins.isEmpty
          ? 'Todavía no hay ningún origen que lo sostenga.'
          : '${s.origins.length == 1 ? 'Lo sostiene 1 solo origen' : 'Lo sostienen ${s.origins.length} orígenes independientes'}'
                '${s.outlets.length > s.origins.length ? ' (lo repiten ${s.outlets.length} medios, pero copiar no confirma)' : ''}.',
      if (kinds.contains(EvidenceKind.official))
        'Hay una fuente oficial.'
      else if (Situation.corroborated(s.evidence))
        'Lo confirman pruebas de tipo distinto, ninguna oficial.'
      else if (kinds.isNotEmpty && kinds.every((k) => k.cheap))
        'Son solo palabras: nadie ha hecho nada que le cueste.'
      else
        'Falta una fuente oficial o un segundo origen de otro tipo.',
      if (against > 0) against == 1 ? '1 origen va en contra.' : '$against orígenes van en contra.',
      if (coverage != null && coverage.blind) 'Ahora esta capa va a ciegas: puede faltar lo más nuevo.',
    ];
  }
}

/// Lo que había en pantalla la última vez que miraste.
class TodaySeen {
  const TodaySeen({required this.at, this.situations = const {}});
  final DateTime at;

  /// Situación → (nivel, versión).
  final Map<String, (int, int)> situations;

  static TodaySeen of(SituationBoard? b, DateTime now, {TodaySeen? before}) => TodaySeen(
    at: now,
    situations: b == null
        ? (before?.situations ?? const {})
        : {for (final s in b.situations) s.id: (s.tier.index, s.version)},
  );

  Map<String, Object?> toJson() => {
    'at': at.millisecondsSinceEpoch,
    's': {
      for (final e in situations.entries) e.key: [e.value.$1, e.value.$2],
    },
  };

  static TodaySeen? fromJson(Object? raw) {
    if (raw is! Map || raw['at'] is! int) return null;
    final s = raw['s'];
    return TodaySeen(
      at: DateTime.fromMillisecondsSinceEpoch(raw['at'] as int, isUtc: true),
      situations: {
        if (s is Map)
          for (final e in s.entries)
            if (e.value case [final int tier, final int version]) '${e.key}': (tier, version),
      },
    );
  }
}

enum ChangeKind {
  fresh('Nueva'),
  up('Sube'),
  down('Baja'),
  updated('Novedades'),
  over('Se acabó'),
  corrected('Corrección');

  const ChangeKind(this.label);
  final String label;
}

class TodayChange {
  const TodayChange({required this.kind, required this.title, this.detail = '', this.situationId});
  final ChangeKind kind;
  final String title;
  final String detail;
  final String? situationId;
}

/// Una capa en la fila de «qué estamos mirando».
class LayerState {
  const LayerState({required this.domain, required this.open, this.blindSince, this.known = true});
  final SituationDomain domain;

  /// Situaciones abiertas que la tocan.
  final int open;
  final DateTime? blindSince;

  /// Sabemos si se está viendo o no.
  final bool known;
  bool get blind => blindSince != null;

  /// Se lee también sin color. Ir a ciegas se dice aunque haya algo abierto.
  String get label => blind
      ? (open > 0 ? 'A ciegas, $open abierta${open == 1 ? '' : 's'}' : 'A ciegas')
      : open > 0
      ? '$open abierta${open == 1 ? '' : 's'}'
      : known
      ? 'Viendo'
      : 'Sin datos';
}

class TodayModel {
  const TodayModel._({
    required this.board,
    required this.now,
    required this.prefs,
    required this.ask,
    required this.asking,
    required this.notices,
    required this.shown,
    required this.muted,
    required this.blind,
    required this.stale,
    required this.coverage,
    required this.layers,
    required this.changes,
    required this.seen,
  });

  /// Sin noticias del motor en este tiempo, lo que hay ya no sirve para decir
  /// «no pasa nada».
  static const staleAfter = Duration(hours: 3);

  /// Un aviso suelto (sin situación) sigue en portada este tiempo.
  static const noticeFor = Duration(hours: 3);

  /// Lo inmediato (batería crítica, un SOS del grupo) manda en portada un rato,
  /// no toda la mañana.
  static const immediateFor = Duration(minutes: 30);

  final SituationBoard? board;
  final DateTime now;
  final AlertPrefs? prefs;
  final TodayAsk ask;

  /// Situaciones que te piden algo, de más a menos.
  final List<Situation> asking;

  /// Avisos que piden algo y no tienen situación abierta.
  final List<AlertDelivery> notices;

  /// Situaciones abiertas de las capas que sigues (y las que piden algo).
  final List<Situation> shown;

  /// Abiertas en capas que no sigues: se dicen, no se esconden.
  final int muted;
  final List<LayerCoverage> blind;
  final bool stale;
  final List<LayerCoverage> coverage;
  final List<LayerState> layers;
  final List<TodayChange> changes;
  final TodaySeen? seen;

  /// ¿Te pide algo a ti? El nivel lo pone el motor, pero una emergencia
  /// oficial al otro lado del mundo no es una orden para tu casa.
  static bool asksYou(Situation s, String home) =>
      s.tier.index >= ActionTier.prepare.index &&
      (s.reach >= 2 ||
          s.places.contains(home) ||
          s.actions.isNotEmpty ||
          (s.places.isEmpty && s.tier.index >= ActionTier.act.index));

  /// [coverage]: qué capas se ven, si lo dice otra pieza mejor informada que
  /// el propio tablero de situaciones.
  factory TodayModel.of({
    SituationBoard? board,
    List<AlertDelivery> deliveries = const [],
    AlertPrefs? prefs,
    TodaySeen? seen,
    List<LayerCoverage>? coverage,
    required DateTime now,
  }) {
    final layers = coverage ?? board?.coverage ?? const <LayerCoverage>[];
    final home = board?.home ?? 'BE';
    final open = [
      for (final s in board?.situations ?? const <Situation>[])
        if (!s.closed) s,
    ];
    final asking = [for (final s in open) if (asksYou(s, home)) s]..sort((a, b) => b.tier.index - a.tier.index);
    // El último aviso de cada hecho: si se corrigió o se acabó, ya no pide nada.
    final last = <String, AlertDelivery>{};
    for (final d in deliveries) {
      final p = last[d.id];
      if (p == null || d.at.isAfter(p.at)) last[d.id] = d;
    }
    final notices = [
      for (final d in last.values)
        if (d.tier.index >= ActionTier.act.index &&
            (d.kind == DeliveryKind.fresh || d.kind == DeliveryKind.update) &&
            now.difference(d.at) < (d.immediate ? immediateFor : noticeFor) &&
            (d.situationId == null || board?.of(d.situationId!) == null))
          d,
    ]..sort((a, b) => b.at.compareTo(a.at));
    final blind = [for (final c in layers) if (c.blind) c];
    final stale = board != null && now.difference(board.at) > staleAfter;
    final urgent = notices.isNotEmpty || asking.any((s) => s.tier.index >= ActionTier.act.index);
    final ask = urgent
        ? TodayAsk.act
        : asking.isNotEmpty
        ? TodayAsk.prepare
        : board == null
        ? TodayAsk.waiting
        : stale || (layers.isNotEmpty && blind.length == layers.length)
        ? TodayAsk.blind
        : TodayAsk.nothing;
    final askingIds = {for (final s in asking) s.id};
    final shown = [
      ...asking,
      for (final s in open)
        if (!askingIds.contains(s.id) && (prefs?.follows(s) ?? true)) s,
    ];
    return TodayModel._(
      board: board,
      now: now,
      prefs: prefs,
      ask: ask,
      asking: asking,
      notices: notices,
      shown: shown,
      muted: open.length - shown.length,
      blind: blind,
      stale: stale,
      coverage: layers,
      layers: _layers(open, layers, prefs),
      changes: seen == null || board == null ? const [] : _changes(board, open, deliveries, seen),
      seen: seen,
    );
  }

  static List<LayerState> _layers(List<Situation> open, List<LayerCoverage> coverage, AlertPrefs? prefs) {
    final by = {for (final c in coverage) c.domain: c};
    final out = [
      for (final d in SituationDomain.values)
        LayerState(
          domain: d,
          open: open.where((s) => s.domain == d || s.also.contains(d)).length,
          blindSince: by[d]?.blindSince,
          known: by.containsKey(d),
        ),
    ];
    // Primero lo que pide atención: algo abierto, a ciegas, lo que sigues.
    int rank(LayerState l) => l.open > 0
        ? 0
        : l.blind
        ? 1
        : prefs?.layers.contains(l.domain) ?? false
        ? 2
        : l.known
        ? 3
        : 4;
    final order = {for (final (i, l) in out.indexed) l: i};
    out.sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : order[a]! - order[b]!);
    return out;
  }

  static List<TodayChange> _changes(
    SituationBoard board,
    List<Situation> open,
    List<AlertDelivery> deliveries,
    TodaySeen seen,
  ) {
    final out = <TodayChange>[];
    for (final s in open) {
      final was = seen.situations[s.id];
      if (was == null) {
        out.add(TodayChange(kind: ChangeKind.fresh, title: s.title, detail: s.tier.label, situationId: s.id));
      } else if (s.tier.index != was.$1) {
        final from = ActionTier.values[was.$1.clamp(0, ActionTier.values.length - 1)];
        out.add(
          TodayChange(
            kind: s.tier.index > was.$1 ? ChangeKind.up : ChangeKind.down,
            title: s.title,
            detail: 'de «${from.label}» a «${s.tier.label}»',
            situationId: s.id,
          ),
        );
      } else if (s.version > was.$2) {
        out.add(TodayChange(kind: ChangeKind.updated, title: s.title, situationId: s.id));
      }
    }
    for (final s in board.closed) {
      if (seen.situations.containsKey(s.id)) {
        out.add(TodayChange(kind: ChangeKind.over, title: s.title, situationId: s.id));
      }
    }
    final ids = <String>{};
    for (final d in deliveries) {
      if (!d.at.isAfter(seen.at) || !ids.add(d.id)) continue;
      if (d.kind == DeliveryKind.correction) {
        out.add(TodayChange(kind: ChangeKind.corrected, title: d.title, detail: d.body, situationId: d.situationId));
      } else if (d.kind == DeliveryKind.allClear && !out.any((c) => c.situationId != null && c.situationId == d.situationId)) {
        out.add(TodayChange(kind: ChangeKind.over, title: d.title, situationId: d.situationId));
      }
    }
    return out;
  }

  /// No todo se ve (o no se sabe): la calma lleva siempre su condición.
  bool get partial => stale || blind.isNotEmpty || coverage.isEmpty;

  /// Una sola frase grande.
  String get headline => switch (ask) {
    TodayAsk.waiting => 'Aún no sabemos si tienes que hacer algo',
    TodayAsk.blind => 'Vamos a ciegas: no podemos decirte si pasa algo',
    TodayAsk.nothing => partial ? 'Por lo que vemos, hoy no tienes que hacer nada' : 'Hoy no tienes que hacer nada',
    TodayAsk.prepare => asking.length == 1 ? 'Conviene preparar una cosa' : 'Conviene preparar ${asking.length} cosas',
    TodayAsk.act => 'Haz esto ahora',
  };

  /// Qué hacer, justo debajo, cuando hay algo que hacer.
  List<String> get steps {
    if (notices.isNotEmpty && (asking.isEmpty || asking.first.tier.index < ActionTier.act.index)) {
      return [notices.first.body];
    }
    if (asking.isEmpty) return const [];
    if (ask == TodayAsk.prepare) {
      return [for (final s in asking.take(3)) s.actions.firstOrNull ?? s.title];
    }
    final s = asking.first;
    if (s.actions.isNotEmpty) return s.actions.take(3).toList();
    return [
      s.tier == ActionTier.official
          ? 'Sigue las instrucciones de las autoridades: BE-Alert, radio y televisión públicas.'
          : 'Abre la situación y mira qué pasa antes de salir o moverte.',
    ];
  }

  /// Qué se está mirando, en una línea.
  String get watching {
    final b = board;
    if (b == null) return 'Centinela está leyendo sus fuentes por primera vez. Tarda unos minutos.';
    final at = SituationText.ago(b.at, now);
    if (stale) return 'Lo último que sabemos es de $at. Desde entonces no ha llegado nada: no lo tomes como calma.';
    if (coverage.isEmpty) return 'No sabemos qué capas se están viendo ahora mismo. Última vuelta, $at.';
    final ok = coverage.length - blind.length;
    return 'Vemos $ok de ${coverage.length} capas. Última vuelta, $at.';
  }

  /// Qué capas van a ciegas, desde cuándo, y qué significa.
  String? get blindText {
    if (blind.isEmpty) return null;
    final list = [
      for (final c in blind.take(4)) '${c.domain.label}, desde ${SituationText.clock(c.blindSince!, now)}',
      if (blind.length > 4) 'y ${blind.length - 4} capas más',
    ];
    return '${list.join('; ')}. Que ahí no salga nada no significa que esté en calma.';
  }

  /// El parte hablado: entre 30 y 60 segundos.
  List<String> spoken({String Function(String)? es, String? line}) {
    String t(String s) => es?.call(s) ?? s;
    String end(String s) => RegExp(r'[.!?]$').hasMatch(s) ? s : '$s.';
    final out = <String>[end(line ?? headline)];
    if (ask == TodayAsk.act || ask == TodayAsk.prepare) {
      for (final s in steps.take(2)) {
        out.add(end(s));
      }
    }
    out.add(watching);
    if (blind.isNotEmpty) {
      out.add(
        'A ciegas: ${[for (final c in blind.take(3)) c.domain.label.toLowerCase()].join(', ')}. '
        'Que ahí no salga nada no significa que esté en calma.',
      );
    }
    if (board != null) {
      if (shown.isEmpty) {
        out.add('No hay ninguna situación abierta en lo que sigues.');
      } else {
        out.add(shown.length == 1 ? 'Hay una situación abierta.' : 'Hay ${shown.length} situaciones abiertas.');
        for (final s in shown.take(3)) {
          out.add('${end(t(s.title))} ${SituationText.trend(s.trend)}. ${end(SituationText.touch(s))}');
        }
      }
      if (board!.weak.isNotEmpty) {
        out.add('Además hay ${board!.weak.length} señales débiles sin confirmar, que no piden nada.');
      }
    }
    return _cap(out, 140);
  }

  /// Recorta por frases enteras: unas 140 palabras son un minuto escaso.
  static List<String> _cap(List<String> parts, int words) {
    var n = 0;
    final out = <String>[];
    for (final p in parts) {
      n += p.split(RegExp(r'\s+')).length;
      if (n > words && out.isNotEmpty) break;
      out.add(p);
    }
    return out;
  }
}

/// El resumen de la mañana, escrito desde las situaciones (no desde titulares).
abstract final class MorningText {
  static String of(SituationBoard b, DateTime now, {AlertPrefs? prefs, String Function(String)? es}) {
    final m = TodayModel.of(board: b, prefs: prefs, now: now);
    String t(String s) => es?.call(s) ?? s;
    final first = m.shown.firstOrNull;
    return [
      '${m.headline}.',
      if (first != null)
        m.shown.length == 1
            ? 'Hay una situación abierta: ${t(first.title)}.'
            : 'Hay ${m.shown.length} situaciones abiertas. La principal: ${t(first.title)}.'
      else if (m.ask != TodayAsk.blind)
        'No hay situaciones abiertas en lo que sigues.',
      if (m.blind.isNotEmpty)
        'A ciegas: ${[for (final c in m.blind.take(3)) c.domain.label.toLowerCase()].join(', ')}'
            '${m.blind.length > 3 ? ' y ${m.blind.length - 3} más' : ''}.',
      if (m.stale) 'Los datos son de ${SituationText.ago(b.at, now)}.',
    ].join(' ');
  }
}

/// Lo que cabe en la primera pantalla: una frase, qué ha pasado, qué amenaza y
/// qué conviene hacer. Usa el resumen y las amenazas de la inteligencia si los
/// hay; si no, lo saca de las situaciones abiertas. Nunca se inventa nada para
/// llenar el hueco: si no hay o no se sabe, se dice.
class Glance {
  const Glance._({
    required this.line,
    required this.happened,
    required this.threats,
    required this.advice,
    required this.noNews,
    required this.noThreats,
    required this.noAdvice,
  });

  final String line;
  final List<DigestItem> happened;
  final List<Threat> threats;

  /// De más a menos urgente, sin repetidos ni caducados.
  final List<Advice> advice;

  /// Qué decir si no hay nada en cada parte.
  final String noNews;
  final String noThreats;
  final String noAdvice;

  /// Un resumen más viejo que esto ya no habla de hoy.
  static const digestFor = Duration(hours: 6);
  static const newsFor = Duration(hours: 24);

  factory Glance.of(TodayModel m, {DayDigest? digest, ThreatBoard? threats}) {
    final d = digest != null && m.now.difference(digest.at) <= digestFor ? digest : null;
    final t = threats != null && m.now.difference(threats.at) <= digestFor ? threats.threats : threatsOf(m);
    // Si hay algo que hacer ya, o no se ve nada, manda eso y no el resumen.
    final own = m.ask == TodayAsk.act || m.ask == TodayAsk.blind || m.ask == TodayAsk.waiting;
    final fromDigest = d != null && d.happened.isNotEmpty;
    return Glance._(
      line: d == null || own || d.line.trim().isEmpty ? m.headline : d.line,
      happened: fromDigest ? d.happened : _happened(m),
      threats: t,
      advice: _advice(m, d, t),
      noNews: switch (m.ask) {
        TodayAsk.waiting => 'Aún no lo sabemos.',
        TodayAsk.blind => 'Vigilando a ciegas: no sabemos qué ha pasado.',
        _ => m.partial ? 'Nada nuevo en lo que vemos.' : 'Nada nuevo en las últimas 24 horas.',
      },
      noThreats: switch (m.ask) {
        TodayAsk.waiting => 'Aún no lo sabemos.',
        TodayAsk.blind => 'Vigilando a ciegas: puede haberlas y no verlas.',
        _ => m.partial ? 'Ninguna en lo que vemos.' : 'Ninguna abierta ahora.',
      },
      noAdvice: switch (m.ask) {
        TodayAsk.waiting => 'Aún no hay nada que recomendarte.',
        TodayAsk.blind => 'Hasta que volvamos a ver, sigue BE-Alert y la radio pública.',
        TodayAsk.act => 'Primero, lo de arriba.',
        _ => 'Nada por hoy. Sigue con tu día.',
      },
    );
  }

  /// Lo último de cada situación, contado por alguien que no sea parte y que
  /// sea más que palabras.
  static List<DigestItem> _happened(TodayModel m) {
    final out = <DigestItem>[];
    final seen = <String>{};
    for (final s in m.shown) {
      if (s.events.firstOrNull case final x?) {
        if (seen.add(x.title.toLowerCase())) {
          out.add(DigestItem(text: x.title, effect: SituationText.touch(s), situationId: s.id, at: x.at, origins: x.origins));
        }
        if (out.length == 5) break;
        continue;
      }
      final e = s.evidence
          .where((e) => !e.against && !e.interested && !e.kind.cheap && m.now.difference(e.at) <= newsFor)
          .firstOrNull;
      if (e == null || !seen.add(e.title.toLowerCase())) continue;
      out.add(
        DigestItem(text: e.title, effect: SituationText.touch(s), situationId: s.id, at: e.at, origins: s.origins.length),
      );
      if (out.length == 5) break;
    }
    return out;
  }

  static List<Threat> threatsOf(TodayModel m) => [for (final s in m.shown) threatOf(s)];

  /// Una situación vista como amenaza, mientras no haya un tablero propio.
  static Threat threatOf(Situation s) => Threat(
    id: 'de:${s.id}',
    title: s.title,
    domain: s.domain,
    severity: _severity(s),
    stage: s.tier.index >= ActionTier.act.index
        ? ThreatStage.active
        : s.tier == ActionTier.prepare || s.trend > 0
        ? ThreatStage.building
        : ThreatStage.horizon,
    why: [if (s.summary.isNotEmpty) s.summary, ...SituationText.confidenceWhy(s)],
    outlook: s.outlook,
    confidence: s.confidence,
    advice: _fromActions(s),
    evidence: s.evidence,
    situationId: s.id,
    firstAt: s.firstAt,
    updatedAt: s.updatedAt,
    reach: s.reach,
  );

  /// Cuánto daño te haría si pasa: lo dice el tipo de problema y lo cerca que
  /// está, y nunca menos de lo que ya pide su nivel. No es lo probable que es.
  static int _severity(Situation s) {
    final kind = switch (s.domain) {
      SituationDomain.military || SituationDomain.cbrn => 3,
      SituationDomain.hybrid ||
      SituationDomain.cyber ||
      SituationDomain.energy ||
      SituationDomain.health ||
      SituationDomain.natural => 2,
      SituationDomain.political || SituationDomain.social || SituationDomain.economic || SituationDomain.space => 1,
    };
    final near = s.reach == 0 && kind > 1 ? kind - 1 : kind;
    final asked = switch (s.tier) {
      ActionTier.watch => 1,
      ActionTier.prepare => 2,
      ActionTier.act || ActionTier.official => 3,
    };
    return near > asked ? near : asked;
  }

  static List<Advice> _fromActions(Situation s) => [
    for (final a in s.actions)
      Advice(
        id: '${s.id}:$a',
        text: a,
        why: s.title,
        urgency: s.tier.index >= ActionTier.act.index ? AdviceUrgency.now : AdviceUrgency.today,
        until: s.validUntil,
        situationId: s.id,
      ),
  ];

  static List<Advice> _advice(TodayModel m, DayDigest? d, List<Threat> threats) {
    final act = m.ask == TodayAsk.act;
    final all = <Advice>[
      ...?d?.advice,
      // Con algo que hacer ya, sus pasos van arriba, en grande: no se repiten.
      // El resumen ya contó con las situaciones que había: de ahí solo se suma
      // lo urgente y lo que haya cambiado después.
      for (final s in m.asking)
        if ((!act || s != m.asking.first) &&
            (d == null || d.advice.isEmpty || s.tier.index >= ActionTier.act.index || s.updatedAt.isAfter(d.at)))
          ..._fromActions(s),
      for (final t in threats)
        if (!act || t.situationId == null || t.situationId != m.asking.firstOrNull?.id) ...t.advice,
    ];
    final ids = <String>{};
    final texts = <String>{};
    final out = [
      for (final a in all)
        if ((a.until == null || a.until!.isAfter(m.now)) && ids.add(a.id) && texts.add(a.text.trim().toLowerCase())) a,
    ];
    // Orden estable: a igual urgencia, el que venía antes.
    return [
      for (final u in AdviceUrgency.values)
        for (final a in out)
          if (a.urgency == u) a,
    ];
  }
}

/// Las palabras de las amenazas, iguales en todas las pantallas.
abstract final class ThreatText {
  static String severity(int s) => switch (s) {
    <= 1 => 'Molestia',
    2 => 'Serio',
    _ => 'Grave',
  };

  /// «20 % en 30 días»; vacío si no hay cifra honesta.
  static String likely(SituationOutlook? o) {
    if (o == null) return '';
    final h = o.horizon;
    return '${SituationText.percent(o.p)} en ${h.inHours < 48 ? '${h.inHours} horas' : '${h.inDays} días'}';
  }

  /// Dónde te pilla. Lo del mar Rojo no pasa en Europa: puede llegarte.
  static String reach(Threat t) => switch (t.reach) {
    2 => 'En tu país',
    1 when t.situationId != null && _inEurope(Theatres.ofSituation(t.situationId!)) => 'En Europa',
    1 => 'Puede afectar a Europa',
    _ => 'Lejos',
  };

  static bool _inEurope(Theatre? t) => t == null || t.core.any(Rings.of('BE').region.contains);
}
