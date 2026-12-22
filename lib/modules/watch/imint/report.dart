/// El informe IMINT cada 2 días (sección 11 de docs/IMINT.md): reúne los
/// hechos del periodo, se los pasa a la IA del móvil en JSON y, con su texto
/// validado (o con las reglas si no hay IA, falla o tarda), monta el
/// ImintReport para el cliente.
///
/// Los hechos que recibe la IA (ImintReportTextRequest.factsJson) son un
/// objeto con:
///  - «informe» (id) y «periodo» (desde, hasta, horas);
///  - «hechos»: mapa plano de números con claves legibles, los únicos que el
///    texto puede citar («cambios.importantes», «kamenka.obras.ha»,
///    «kamenka.cazas», «kamenka.cazas_delta»…);
///  - «zonas»: por zona, sus «cambios» (clave, sitio, lado, tipo, nivel,
///    nuevo, ha, confianza en %, desde, sensor, dónde y lo medido), sus sitios
///    «activas» (motivo, automática, hasta) y su «alta_resolucion» (imagen,
///    anterior, recuentos y diferencia, solo de análisis revisados; las
///    imágenes sin revisar van en «pendientes», sin recuentos);
///  - «salud» (sitios vigilados y sin datos, datos de hoy, gasto del mes);
///  - «limitaciones», «alternativas» y «creditos».
///
/// La respuesta que se espera (ImintReportTextResult.text) es un JSON con
/// «bluf» (dos o tres frases), «secciones» (lista de objetos con «titulo»,
/// «texto», «sitios» y «puntos») y «confianza» (baja, media o alta).
library;

import 'dart:convert';
import 'dart:math' as math;

import '../../../core/imint.dart';
import '../../../core/imint_report.dart';
import '../../../core/vhr.dart';

/// Un sitio tal como entra en el informe: qué es y cuándo se midió.
class ImintReportSite {
  const ImintReportSite({required this.site, this.scenes = 0, this.lastPass});
  final ImintSite site;

  /// Pasadas guardadas en su serie y la última medida (radar u óptico).
  final int scenes;
  final DateTime? lastPass;
}

/// Los hechos de un periodo, el texto por reglas y cómo se monta el informe.
class ImintReportDraft {
  ImintReportDraft._({
    required this.id,
    required this.at,
    required this.from,
    required this.facts,
    required this.json,
    required this.changeIds,
    required this.imageIds,
    required this.credits,
    required this.cap,
    required this.rulesBluf,
    required this.zoneSections,
    required this.health,
    required this.alternatives,
    required this.sites,
  });

  /// Un cambio sigue vigente si una pasada lo confirmó hace como mucho tanto.
  static const currentDays = 14;

  /// Un sitio está «sin datos» si su última pasada es más vieja.
  static const staleDays = 14;

  /// Cambios y sitios de alta resolución que entran como mucho.
  static const maxChanges = 16;
  static const maxVhrSites = 8;

  /// Títulos fijos de las dos últimas secciones.
  static const healthTitle = 'Estado del vigía';
  static const alternativesTitle = 'Otras explicaciones posibles';

  final String id;
  final DateTime at;
  final DateTime from;
  DateTime get to => at;

  /// Los números en los que se apoya (los únicos que el texto puede citar).
  final Map<String, num> facts;

  /// Lo que recibe la IA (ver la cabecera de este archivo).
  final Map<String, Object?> json;
  final List<String> changeIds;
  final List<String> imageIds;
  final List<String> credits;

  /// La confianza más alta que permiten los hechos.
  final ImintConfidence cap;

  /// El texto por reglas: BLUF y una sección por zona.
  final String rulesBluf;
  final List<ImintReportSection> zoneSections;

  /// Salud del vigía y explicaciones alternativas: van siempre al final.
  final ImintReportSection health;
  final ImintReportSection alternatives;

  /// Los sitios que salen en el informe.
  final List<ImintSite> sites;

  String get factsJson => jsonEncode(json);

  /// Valida lo que escribió la IA contra estos hechos.
  ImintReportText? validate(String raw) => ImintReports.validate(
    raw,
    facts: facts,
    cap: cap,
    context: [factsJson, ...ImintReports.limitations, ...ImintReports.alternatives],
    sites: sites,
  );

  /// El informe: con el texto validado de la IA si dejó algo, si no, con
  /// las reglas. La salud y las alternativas van siempre.
  ImintReport build({ImintReportText? text, String? by}) {
    final t = text != null && (text.bluf.isNotEmpty || text.sections.isNotEmpty) ? text : null;
    final who = by?.trim() ?? '';
    final fixed = {_fold(healthTitle), _fold(alternativesTitle)};
    final aiSections = [
      for (final s in t?.sections ?? const <ImintReportSection>[])
        if (!fixed.contains(_fold(s.title))) s,
    ];
    return ImintReport(
      id: id,
      at: at,
      from: from,
      to: to,
      bluf: t != null && t.bluf.isNotEmpty ? t.bluf : rulesBluf,
      sections: [...(aiSections.isNotEmpty ? aiSections : zoneSections), health, alternatives],
      confidence: t?.confidence ?? cap,
      by: t == null ? ImintReports.rulesBy : (who.isEmpty ? 'IA del móvil' : who),
      changeIds: changeIds,
      imageIds: imageIds,
      credits: credits,
      limitations: ImintReports.limitations,
      facts: facts,
    );
  }

  // ─────────────────────────────────────────────────────────── Hechos ──

  /// Reúne los hechos de las [period] horas que acaban en [at].
  ///
  /// [seen] dice cuándo vio el vigía cada cambio por primera vez (sin dato,
  /// su inicio); [reportedImages], las imágenes que ya salieron en informes
  /// anteriores (las demás son nuevas).
  static ImintReportDraft compose({
    required String id,
    required DateTime at,
    required List<ImintReportSite> sites,
    required List<SiteChange> changes,
    Map<String, DateTime> seen = const {},
    List<ImintActiveZone> active = const [],
    VhrBoard? vhr,
    Set<String> reportedImages = const {},
    int usedToday = 0,
    int budgetToday = 0,
    Duration period = const Duration(hours: 48),
  }) {
    final from = at.subtract(period);
    final byId = {for (final s in sites) s.site.id: s};
    final keys = _siteKeys([for (final s in sites) s.site.id]);
    final activeBy = {
      for (final z in active)
        if (byId.containsKey(z.siteId)) z.siteId: z,
    };

    bool isNew(SiteChange c) {
      final t = seen[c.id] ?? c.since;
      return !t.isBefore(from) && !t.isAfter(at);
    }

    final current = [
      for (final c in changes)
        if (c.level != ChangeLevel.info && byId.containsKey(c.siteId) && at.difference(c.at).inDays <= currentDays) c,
    ]..sort(_byWeight);
    final info = changes
        .where((c) => c.level == ChangeLevel.info && byId.containsKey(c.siteId) && at.difference(c.at).inDays <= currentDays)
        .length;
    final listed = current.take(maxChanges).toList();
    final blind = [
      for (final s in sites)
        if (s.scenes == 0 || s.lastPass == null || at.difference(s.lastPass!).inDays > staleDays) s.site,
    ];

    // Alta resolución: solo cuentan los análisis revisados.
    final vhrSites = <_Vhr>[];
    if (vhr != null) {
      final board = vhr;
      final groups = <String, List<VhrImage>>{};
      for (final im in board.images) {
        if (byId.containsKey(im.siteId)) (groups[im.siteId] ??= []).add(im);
      }
      bool reviewed(VhrImage im) => board.analyses[im.id]?.reviewed ?? false;
      for (final e in groups.entries) {
        final list = e.value..sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
        final done = [for (final im in list) if (reviewed(im)) im];
        final fresh = [for (final im in list) if (!reportedImages.contains(im.id)) im];
        final pending = [for (final im in fresh) if (!reviewed(im)) im];
        // La última revisada se cita si es nueva o si el sitio está activo.
        final newest = done.lastOrNull;
        final last = newest != null && (fresh.contains(newest) || activeBy.containsKey(e.key)) ? newest : null;
        if (last == null && pending.isEmpty) continue;
        final prev = last != null && done.length > 1 ? done[done.length - 2] : null;
        vhrSites.add(
          _Vhr(
            site: byId[e.key]!.site,
            last: last,
            prev: prev,
            lastCounts: last == null ? const {} : board.analyses[last.id]!.counts,
            prevCounts: prev == null ? null : board.analyses[prev.id]!.counts,
            pending: pending,
            fresh: fresh.length,
          ),
        );
      }
      vhrSites.sort((a, b) {
        final c = (b.last == null ? 0 : 1).compareTo(a.last == null ? 0 : 1);
        return c != 0 ? c : a.site.id.compareTo(b.site.id);
      });
      if (vhrSites.length > maxVhrSites) vhrSites.removeRange(maxVhrSites, vhrSites.length);
    }

    // ── Hechos (números) ──
    final facts = <String, num>{
      'periodo.horas': period.inHours,
      'sitios.vigilados': sites.length,
      'sitios.propios': sites.where((s) => s.site.id.startsWith('user-')).length,
      'sitios.sin_datos': blind.length,
      'zonas.activas': activeBy.length,
      'cambios.vigentes': current.length,
      'cambios.importantes': current.where((c) => c.level == ChangeLevel.warning).length,
      'cambios.vigilar': current.where((c) => c.level == ChangeLevel.watch).length,
      'cambios.nuevos': current.where(isNew).length,
      'cambios.para_saber': info,
      if (current.isNotEmpty) 'cambios.confianza_max': _pct(current.map((c) => c.confidence).reduce(math.max)),
      'datos.hoy_mb': _mb(usedToday),
      if (budgetToday > 0) 'datos.tope_mb': _mb(budgetToday),
    };
    for (final z in ImintZone.values) {
      final inZone = [for (final c in current) if (byId[c.siteId]!.site.zone == z) c];
      final zk = 'zona.${ImintReports.zoneKey(z)}';
      final w = inZone.where((c) => c.level == ChangeLevel.warning).length;
      final v = inZone.length - w;
      final n = inZone.where(isNew).length;
      final a = activeBy.keys.where((k) => byId[k]!.site.zone == z).length;
      if (w > 0) facts['$zk.importantes'] = w;
      if (v > 0) facts['$zk.vigilar'] = v;
      if (n > 0) facts['$zk.nuevos'] = n;
      if (a > 0) facts['$zk.activas'] = a;
    }
    final changeKeys = <String, String>{};
    final taken = <String>{};
    for (final c in listed) {
      final base = '${keys[c.siteId]}.${ImintReports.kindKey(c.kind)}';
      var k = base;
      for (var i = 2; !taken.add(k); i++) {
        k = '${base}_$i';
      }
      changeKeys[c.id] = k;
      facts['$k.ha'] = _round1(c.areaHa);
      facts['$k.confianza'] = _pct(c.confidence);
      facts['$k.dias'] = math.max(0, at.difference(c.since).inDays);
    }
    if (vhr != null) {
      facts['alta.imagenes_nuevas'] = vhrSites.fold(0, (n, v) => n + v.fresh);
      facts['alta.revisadas'] = {for (final v in vhrSites) ...[?v.last?.id, ?v.prev?.id]}.length;
      facts['alta.sin_revisar'] = vhrSites.fold(0, (n, v) => n + v.pending.length);
      facts['alta.gasto_mes_usd'] = _round2(vhr.spentMonthUsd);
      if (vhr.capMonthUsd > 0) facts['alta.tope_mes_usd'] = _round2(vhr.capMonthUsd);
      for (final v in vhrSites) {
        if (v.last == null) continue;
        final sk = keys[v.site.id]!;
        for (final c in v.classes) {
          final n = v.lastCounts[c] ?? 0;
          facts['$sk.${ImintReports.classKey(c)}'] = n;
          final p = v.prevCounts;
          if (p != null) facts['$sk.${ImintReports.classKey(c)}_delta'] = n - (p[c] ?? 0);
        }
      }
    }

    // ── Imágenes y créditos ──
    final images = <VhrImage>[
      for (final v in vhrSites) ...[?v.last, ?v.prev, ...v.pending],
    ];
    final imageIds = {for (final im in images) im.id}.toList();
    final credits = {
      ImintReports.sentinelCredit(at.toUtc().year),
      for (final im in images) _credit(im),
    }.toList();

    // ── Lo que recibe la IA ──
    final zones = <Map<String, Object?>>[];
    for (final z in ImintZone.values) {
      final cs = [for (final c in listed) if (byId[c.siteId]!.site.zone == z) c];
      final az = [for (final a in activeBy.values) if (byId[a.siteId]!.site.zone == z) a];
      final vz = [for (final v in vhrSites) if (v.site.zone == z) v];
      if (cs.isEmpty && az.isEmpty && vz.isEmpty) continue;
      zones.add({
        'zona': z.label,
        'clave': ImintReports.zoneKey(z),
        if (cs.isNotEmpty)
          'cambios': [
            for (final c in cs)
              {
                'clave': changeKeys[c.id],
                'sitio': byId[c.siteId]!.site.name,
                'lado': byId[c.siteId]!.site.side.label,
                'tipo': c.kind.label,
                'que_puede_ser': c.kind.meaning,
                'nivel': c.level.label,
                'nuevo': isNew(c),
                'ha': _round1(c.areaHa),
                'confianza': _pct(c.confidence),
                'desde': _day(c.since),
                'ultima_pasada': _day(c.at),
                'sensor': c.sensor.label,
                'donde': ImintGrid.where(c.cells),
                'medido': c.summary,
              },
          ],
        if (az.isNotEmpty)
          'activas': [
            for (final a in az)
              {
                'sitio': byId[a.siteId]!.site.name,
                'motivo': a.reason,
                'automatica': a.auto,
                'hasta': ?_dayOrNull(a.until),
              },
          ],
        if (vz.isNotEmpty)
          'alta_resolucion': [
            for (final v in vz)
              {
                'sitio': v.site.name,
                'clave': keys[v.site.id],
                'imagen': ?_labelOrNull(v.last),
                'anterior': ?_labelOrNull(v.prev),
                if (v.last != null)
                  'recuentos': {for (final c in v.classes) ImintReports.classKey(c): v.lastCounts[c] ?? 0},
                if (v.last != null && v.prevCounts != null)
                  'diferencia': {
                    for (final c in v.classes) ImintReports.classKey(c): (v.lastCounts[c] ?? 0) - (v.prevCounts![c] ?? 0),
                  },
                if (v.last != null) 'revisado': true,
                'nuevas': v.fresh,
                if (v.pending.isNotEmpty) 'pendientes': [for (final im in v.pending) _label(im)],
              },
          ],
      });
    }
    final sortedFacts = {for (final k in (facts.keys.toList()..sort())) k: facts[k]!};
    final json = <String, Object?>{
      'informe': id,
      'periodo': {'desde': _stamp(from), 'hasta': _stamp(at), 'horas': period.inHours},
      'hechos': sortedFacts,
      'zonas': zones,
      'salud': {
        'sitios_vigilados': sites.length,
        'sin_datos': blind.length,
        if (blind.isNotEmpty) 'sitios_sin_datos': [for (final s in blind.take(10)) s.name],
        'datos_hoy_mb': _mb(usedToday),
        if (vhr != null) 'alta_gasto_mes_usd': _round2(vhr.spentMonthUsd),
      },
      'limitaciones': ImintReports.limitations,
      'alternativas': _alternatives(listed, vhrSites),
      'creditos': credits,
    };

    final rules = _Rules(
      period: period,
      sites: sites.length,
      users: facts['sitios.propios']!.toInt(),
      blind: blind,
      current: listed,
      byId: {for (final s in sites) s.site.id: s.site},
      active: activeBy,
      vhr: vhrSites,
      isNew: isNew,
      usedToday: usedToday,
      budgetToday: budgetToday,
      board: vhr,
    );
    final included = <String>{
      for (final c in listed) c.siteId,
      ...activeBy.keys,
      for (final v in vhrSites) v.site.id,
    };
    return ImintReportDraft._(
      id: id,
      at: at,
      from: from,
      facts: sortedFacts,
      json: json,
      changeIds: [for (final c in listed) c.id],
      imageIds: imageIds,
      credits: credits,
      cap: ImintReports.cap(sortedFacts),
      rulesBluf: rules.bluf(),
      zoneSections: rules.zones(),
      health: rules.health(),
      alternatives: ImintReportSection(
        title: alternativesTitle,
        text: 'Lo medido no dice por qué ha cambiado. Antes de sacar conclusiones hay que descartar:',
        bullets: _alternatives(listed, vhrSites),
      ),
      sites: [for (final s in sites) if (included.contains(s.site.id)) s.site],
    );
  }

  /// Lo más importante primero: nivel, confianza, lo más reciente.
  static int _byWeight(SiteChange a, SiteChange b) {
    final l = b.level.index.compareTo(a.level.index);
    if (l != 0) return l;
    final c = b.confidence.compareTo(a.confidence);
    if (c != 0) return c;
    final t = b.at.compareTo(a.at);
    return t != 0 ? t : a.id.compareTo(b.id);
  }

  /// Clave de cada sitio; si dos chocan, con el id entero.
  static Map<String, String> _siteKeys(List<String> ids) {
    final count = <String, int>{};
    for (final id in ids) {
      final k = ImintReports.siteKey(id);
      count[k] = (count[k] ?? 0) + 1;
    }
    return {
      for (final id in ids)
        id: (count[ImintReports.siteKey(id)] ?? 0) > 1 ? ImintReports.siteKey(id, full: true) : ImintReports.siteKey(id),
    };
  }

  static List<String> _alternatives(List<SiteChange> changes, List<_Vhr> vhr) => [
    for (final k in {for (final c in changes) c.kind}) ImintReports.alternativeFor(k),
    if (vhr.any((v) => v.last != null))
      'Lo contado en alta resolución puede estar de paso, en reparación o ser un señuelo: un recuento es un instante.',
    ...ImintReports.alternatives,
  ];

  static String _credit(VhrImage im) {
    final c = im.credit.trim();
    if (c.isNotEmpty) return c;
    return 'Imagen © ${im.provider.trim().isEmpty ? 'proveedor de alta resolución' : im.provider.trim()} '
        '${im.capturedAt.toUtc().year}';
  }

  static String _label(VhrImage im) {
    final who = im.provider.trim().isEmpty ? 'Alta resolución' : im.provider.trim();
    return '$who${im.sar ? ' (radar)' : ''} · ${(im.gsdM * 100).round()} cm · ${_stamp(im.capturedAt)}';
  }

  static String? _labelOrNull(VhrImage? im) => im == null ? null : _label(im);
  static String? _dayOrNull(DateTime? d) => d == null ? null : _day(d);

  static int _pct(double x) => (x * 100).round();
  static double _round1(double x) => double.parse(x.toStringAsFixed(1));
  static double _round2(double x) => double.parse(x.toStringAsFixed(2));
  static double _mb(int bytes) => _round1(bytes / (1024 * 1024));

  static String _day(DateTime d) {
    final u = d.toUtc();
    return '${u.day}/${u.month}/${u.year}';
  }

  static String _stamp(DateTime d) {
    final u = d.toUtc();
    String two(int x) => x.toString().padLeft(2, '0');
    return '${_day(u)} ${two(u.hour)}:${two(u.minute)} UTC';
  }

  static String _fold(String s) {
    const from = 'áàäâéèëêíìïîóòöôúùüûñç';
    const to = 'aaaaeeeeiiiioooouuuunc';
    final b = StringBuffer();
    for (final ch in s.toLowerCase().trim().split('')) {
      final i = from.indexOf(ch);
      b.write(i < 0 ? ch : to[i]);
    }
    return b.toString();
  }
}

/// La alta resolución de un sitio en el informe.
class _Vhr {
  _Vhr({
    required this.site,
    required this.last,
    required this.prev,
    required this.lastCounts,
    required this.prevCounts,
    required this.pending,
    required this.fresh,
  });
  final ImintSite site;

  /// Última imagen revisada que se cita (y la revisada anterior).
  final VhrImage? last;
  final VhrImage? prev;
  final Map<VhrClass, int> lastCounts;
  final Map<VhrClass, int>? prevCounts;

  /// Imágenes nuevas sin revisar: no cuentan.
  final List<VhrImage> pending;

  /// Imágenes nuevas de este sitio (revisadas o no).
  final int fresh;

  /// Las clases que se citan, en el orden de VhrClass.
  List<VhrClass> get classes => [
    for (final c in VhrClass.values)
      if ((lastCounts[c] ?? 0) > 0 || (prevCounts?[c] ?? 0) > 0) c,
  ];
}

/// El texto por reglas: frases claras en español a partir de los hechos.
class _Rules {
  _Rules({
    required this.period,
    required this.sites,
    required this.users,
    required this.blind,
    required this.current,
    required this.byId,
    required this.active,
    required this.vhr,
    required this.isNew,
    required this.usedToday,
    required this.budgetToday,
    required this.board,
  });
  final Duration period;
  final int sites;
  final int users;
  final List<ImintSite> blind;
  final List<SiteChange> current;
  final Map<String, ImintSite> byId;
  final Map<String, ImintActiveZone> active;
  final List<_Vhr> vhr;
  final bool Function(SiteChange c) isNew;
  final int usedToday;
  final int budgetToday;
  final VhrBoard? board;

  List<SiteChange> get _warnings => [for (final c in current) if (c.level == ChangeLevel.warning) c];
  List<SiteChange> get _watch => [for (final c in current) if (c.level == ChangeLevel.watch) c];

  String bluf() {
    final b = StringBuffer('En las últimas ${period.inHours} h ');
    final w = _warnings, v = _watch;
    if (current.isEmpty) {
      if (sites > 0 && blind.length >= sites) {
        b.write('el vigía no tiene datos recientes de ninguno de los $sites sitios: todavía no se puede decir nada.');
      } else if (blind.isEmpty) {
        b.write('no hay cambios importantes ni para vigilar en los $sites sitios vigilados a 10 m.');
      } else {
        b.write(
          'no hay cambios importantes ni para vigilar en los ${sites - blind.length} sitios con datos recientes; '
          '${_count(blind.length, 'sitio no tiene', 'sitios no tienen')} datos recientes y de ellos no se puede decir nada.',
        );
      }
    } else {
      final zones = [
        for (final z in ImintZone.values)
          if (current.any((c) => byId[c.siteId]!.zone == z)) z.label,
      ];
      final what = _and([
        if (w.isNotEmpty) _count(w.length, 'cambio importante', 'cambios importantes'),
        if (v.isNotEmpty) _count(v.length, 'cambio para vigilar', 'cambios para vigilar'),
      ]);
      b.write(
        'el vigía a 10 m tiene $what en ${zones.length == 1 ? zones.single : '${zones.length} zonas (${zones.join('; ')})'}.',
      );
      final top = current.first;
      final s = byId[top.siteId]!;
      b.write(
        ' Lo más destacado: ${top.kind.label.toLowerCase()} en ${s.name}, unas ${_ha(top.areaHa)} ha desde el '
        '${ImintReportDraft._day(top.since)} (confianza del ${ImintReportDraft._pct(top.confidence)} %).',
      );
      final fresh = current.where(isNew).length;
      if (fresh > 0) b.write(' ${fresh == 1 ? '1 es nuevo' : '$fresh son nuevos'} en este periodo.');
    }
    if (active.isNotEmpty) {
      b.write(' En seguimiento activo: ${_count(active.length, 'sitio', 'sitios')}.');
    }
    final shown = vhr.where((x) => x.last != null).firstOrNull;
    if (shown != null) {
      final delta = shown.prevCounts == null ? '' : ' (${_deltas(shown)} frente a la imagen anterior)';
      b.write(' Alta resolución revisada: ${_counts(shown)} en ${shown.site.name}$delta.');
    }
    final pending = vhr.fold(0, (n, x) => n + x.pending.length);
    if (pending > 0) {
      b.write(
        ' ${pending == 1 ? '1 imagen nueva de alta resolución espera' : '$pending imágenes nuevas de alta resolución esperan'} '
        'la revisión del analista.',
      );
    }
    if (current.isNotEmpty && blind.isNotEmpty) {
      b.write(' ${_count(blind.length, 'sitio sin', 'sitios sin')} datos recientes.');
    }
    return b.toString();
  }

  List<ImintReportSection> zones() {
    final out = <ImintReportSection>[];
    for (final z in ImintZone.values) {
      final cs = [for (final c in current) if (byId[c.siteId]!.zone == z) c];
      final az = [for (final a in active.values) if (byId[a.siteId]!.zone == z) a];
      final vz = [for (final v in vhr) if (v.site.zone == z) v];
      if (cs.isEmpty && az.isEmpty && vz.isEmpty) continue;
      final w = cs.where((c) => c.level == ChangeLevel.warning).length;
      final parts = [
        if (w > 0) _count(w, 'cambio importante', 'cambios importantes'),
        if (cs.length - w > 0) _count(cs.length - w, 'cambio para vigilar', 'cambios para vigilar'),
        if (az.isNotEmpty) _count(az.length, 'sitio en seguimiento activo', 'sitios en seguimiento activo'),
        if (vz.isNotEmpty) _count(vz.length, 'sitio con alta resolución', 'sitios con alta resolución'),
      ];
      final bullets = <String>[
        for (final c in cs)
          '${byId[c.siteId]!.name}: ${c.kind.label.toLowerCase()} ${ImintGrid.where(c.cells)} del recuadro desde el '
              '${ImintReportDraft._day(c.since)}, unas ${_ha(c.areaHa)} ha (${c.level.label.toLowerCase()}, confianza '
              '${ImintReportDraft._pct(c.confidence)} %${isNew(c) ? ', nuevo en este periodo' : ''}).',
        for (final a in az)
          '${byId[a.siteId]!.name}: en seguimiento activo${a.auto && a.until != null ? ' hasta el ${ImintReportDraft._day(a.until!)}' : ''}'
              '${_reason(a.reason).isEmpty ? '' : ' (${_reason(a.reason)})'}.',
        for (final v in vz) ..._vhrLines(v),
      ];
      out.add(
        ImintReportSection(
          title: z.label,
          text: '${_and(parts)}.',
          siteIds: {for (final c in cs) c.siteId, for (final a in az) a.siteId, for (final v in vz) v.site.id}.toList(),
          bullets: bullets,
        ),
      );
    }
    return out;
  }

  List<String> _vhrLines(_Vhr v) {
    final last = v.last, prev = v.prev;
    return [
      if (last != null)
        '${v.site.name}, alta resolución del ${ImintReportDraft._day(last.capturedAt)} (${_who(last)}), revisada: '
            '${_counts(v)}${prev == null ? '' : '; frente a la del ${ImintReportDraft._day(prev.capturedAt)}: ${_deltas(v)}'}.',
      for (final im in v.pending)
        '${v.site.name}: imagen nueva del ${ImintReportDraft._day(im.capturedAt)} (${_who(im)}) pendiente de revisión; '
            'sus recuentos no cuentan todavía.',
    ];
  }

  ImintReportSection health() {
    final mb = ImintReportDraft._mb(usedToday);
    final b = StringBuffer(
      '${_count(sites, 'sitio vigilado', 'sitios vigilados')} a 10 m'
      '${users > 0 ? ' (${users == 1 ? '1 propio' : '$users propios'})' : ''}; '
      '${blind.isEmpty ? 'todos con datos recientes' : '${blind.length} sin datos recientes'}. '
      'Datos usados hoy: ${_num(mb)}${budgetToday > 0 ? ' de ${_num(ImintReportDraft._mb(budgetToday))}' : ''} MB.',
    );
    final vb = board;
    if (vb != null) {
      b.write(
        ' Alta resolución este mes: ${_num(ImintReportDraft._round2(vb.spentMonthUsd))}'
        '${vb.capMonthUsd > 0 ? ' de ${_num(ImintReportDraft._round2(vb.capMonthUsd))}' : ''} USD.',
      );
    }
    return ImintReportSection(
      title: ImintReportDraft.healthTitle,
      text: b.toString(),
      siteIds: [for (final s in blind.take(10)) s.id],
      bullets: [
        if (blind.isNotEmpty)
          'Sin datos recientes: ${blind.take(10).map((s) => s.name).join(', ')}'
              '${blind.length > 10 ? ' y ${blind.length - 10} más' : ''}.',
      ],
    );
  }

  static String _who(VhrImage im) {
    final who = im.provider.trim().isEmpty ? 'proveedor sin nombre' : im.provider.trim();
    return '$who, ${(im.gsdM * 100).round()} cm${im.sar ? ', radar' : ''}';
  }

  static String _counts(_Vhr v) => _and([for (final c in v.classes) _cls(c, v.lastCounts[c] ?? 0)]);

  static String _deltas(_Vhr v) {
    final p = v.prevCounts ?? const <VhrClass, int>{};
    final out = [
      for (final c in v.classes)
        if ((v.lastCounts[c] ?? 0) - (p[c] ?? 0) case final d when d != 0) '${d > 0 ? '+' : '-'}${_cls(c, d.abs())}',
    ];
    return out.isEmpty ? 'los mismos recuentos' : _and(out);
  }

  static String _cls(VhrClass c, int n) {
    final (one, many) = switch (c) {
      VhrClass.fighter => ('caza', 'cazas'),
      VhrClass.largeAircraft => ('avión grande', 'aviones grandes'),
      VhrClass.helicopter => ('helicóptero', 'helicópteros'),
      VhrClass.vehicle => ('vehículo', 'vehículos'),
      VhrClass.armored => ('blindado', 'blindados'),
      VhrClass.ship => ('barco', 'barcos'),
      VhrClass.other => ('otro objeto', 'otros objetos'),
    };
    return '$n ${n == 1 ? one : many}';
  }

  static String _reason(String r) => r.trim().replaceAll(RegExp(r'[.\s]+$'), '');

  static String _ha(double ha) => ha >= 20 ? '${(ha / 10).round() * 10}' : '${math.max(1, ha.round())}';

  static String _num(num x) => x == x.roundToDouble() ? '${x.round()}' : x.toString().replaceAll('.', ',');

  static String _count(int n, String one, String many) => '$n ${n == 1 ? one : many}';

  static String _and(List<String> parts) {
    if (parts.isEmpty) return '';
    if (parts.length == 1) return parts.single;
    return '${parts.sublist(0, parts.length - 1).join(', ')} y ${parts.last}';
  }
}
