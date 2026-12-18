import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/brief.dart';
import '../../core/events.dart';
import '../../core/precedents.dart';
import '../../core/rings.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'world_future.dart' show LikelihoodMeter, likelihoodTone;
import 'world_screen.dart' show fmtAgo, levelName, toneOf;

IconData domainIcon(ImpactDomain d) => switch (d) {
  ImpactDomain.security => Icons.shield_outlined,
  ImpactDomain.energy => Icons.local_fire_department_outlined,
  ImpactDomain.prices => Icons.shopping_cart_outlined,
  ImpactDomain.jobs => Icons.work_outline_rounded,
  ImpactDomain.pensions => Icons.elderly_rounded,
  ImpactDomain.laws => Icons.gavel_rounded,
  ImpactDomain.migration => Icons.groups_outlined,
  ImpactDomain.health => Icons.medication_outlined,
  ImpactDomain.infrastructure => Icons.train_outlined,
};

Tone impactTone(HomeImpact i) => switch (i.level) {
  3 => Tone.red,
  2 => Tone.amber,
  1 => Tone.blue,
  _ => Tone.neutral,
};

/// Abre un enlace de una fuente fuera de la app.
Future<void> openSource(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return;
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    /* sin navegador: no pasa nada */
  }
}

// --------------------------------------------------------------- fuentes --

/// Lista de fuentes: nombre, hora, fiabilidad (A–E) y enlace al original.
class SourcesList extends StatelessWidget {
  const SourcesList({super.key, required this.sources, required this.now, this.title = 'FUENTES'});
  final List<SourceRef> sources;
  final DateTime now;
  final String title;

  @override
  Widget build(BuildContext context) {
    // La misma fuente con el mismo enlace, una vez.
    final seen = <String>{};
    final list = [
      for (final s in sources)
        if (seen.add('${s.name}|${s.url}')) s,
    ];
    if (list.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Txt.caption),
        for (final s in list)
          InkWell(
            onTap: s.url == null ? null : () => openSource(s.url!),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(s.url == null ? Icons.description_outlined : Icons.open_in_new_rounded, size: 16, color: Ui.inkSoft),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.name, style: Txt.body.copyWith(fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text(
                          [
                            if (s.at case final at?) fmtAgo(at, now),
                            if (s.verification case final v?) 'fiabilidad ${v.letter} · ${v.label.toLowerCase()}',
                            if (s.url case final u?) Uri.tryParse(u)?.host ?? '',
                          ].where((t) => t.isNotEmpty).join(' · '),
                          style: Txt.bodySoft.copyWith(fontSize: 12),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  // Copia en el Internet Archive, por si el original desaparece (método Bellingcat).
                  if (s.url case final u?)
                    IconButton(
                      tooltip: 'Copia archivada',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.inventory_2_outlined, size: 16, color: Ui.inkSoft),
                      onPressed: () => openSource('https://web.archive.org/web/$u'),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------- impacto --

/// "Qué significa para Bélgica": cómo lo que pasa en el mundo puede llegar a
/// la vida de quien vive en tu país, ámbito por ámbito.
class HomeImpactSection extends StatelessWidget {
  const HomeImpactSection({super.key, required this.snapshot, required this.now});
  final WorldSnapshot snapshot;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final home = snapshot.home;
    if (home == null || snapshot.impacts.isEmpty) return const SizedBox.shrink();
    final active = [
      for (final i in snapshot.impacts)
        if (i.level > 0) i,
    ];
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: TagPill(icon: Icons.home_outlined, label: 'Impacto en ${home.name}', tone: Tone.blue),
          ),
          const SizedBox(height: 4),
          Text(
            active.isEmpty
                ? 'Nada de lo que pasa ahora llega con fuerza a ${home.name}. Así de expuesto está el país:'
                : 'Cómo lo que pasa fuera puede llegar a tu vida, y por qué camino.',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
          const SizedBox(height: 4),
          for (final i in active.isEmpty ? snapshot.impacts.take(3) : active.take(6))
            _ImpactRow(impact: i, home: home.name, now: now, calm: active.isEmpty),
        ],
      ),
    );
  }
}

class _ImpactRow extends StatelessWidget {
  const _ImpactRow({required this.impact, required this.home, required this.now, required this.calm});
  final HomeImpact impact;
  final String home;
  final DateTime now;
  final bool calm;

  @override
  Widget build(BuildContext context) {
    final tone = impactTone(impact);
    final top = impact.chains.firstOrNull;
    return InkWell(
      onTap: () => ImpactSheet.show(context, impact, home, now),
      child: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconSquare(icon: domainIcon(impact.domain), color: tone.bg, iconColor: tone.fg, size: 32),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(impact.domain.label, style: Txt.label.copyWith(fontSize: 14))),
                      if (!calm) Text(impact.levelLabel, style: Txt.caption.copyWith(color: tone.fg, letterSpacing: 0)),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    calm || top == null ? impact.exposure : 'Por: ${top.origin} → ${top.steps.length > 1 ? top.steps[1].label : top.steps.first.label}',
                    style: Txt.bodySoft.copyWith(fontSize: 12),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Un ámbito entero: nivel, confianza, cada camino causal con su porqué y su
/// retraso, por qué tu país es sensible, y todas las fuentes.
class ImpactSheet extends StatelessWidget {
  const ImpactSheet({super.key, required this.impact, required this.home, required this.now});
  final HomeImpact impact;
  final String home;
  final DateTime now;

  static Future<void> show(BuildContext context, HomeImpact impact, String home, DateTime now) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Ui.bg,
    builder: (_) => ImpactSheet(impact: impact, home: home, now: now),
  );

  @override
  Widget build(BuildContext context) {
    final tone = likelihoodTone(impact.likelihood);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          Text('${impact.domain.label} en $home', style: Txt.headline.copyWith(fontSize: 22)),
          const SizedBox(height: 8),
          Row(
            children: [
              Text('Impacto ${impact.levelLabel.toLowerCase()} · ${impact.likelihood.label.toLowerCase()}', style: Txt.label.copyWith(color: tone.fg)),
              const SizedBox(width: 12),
              Expanded(child: LikelihoodMeter(likelihood: impact.likelihood, color: tone.fg, track: Ui.track)),
            ],
          ),
          const SizedBox(height: 16),
          if (impact.chains.isEmpty)
            Text('Ahora mismo ninguna señal del mundo llega hasta aquí.', style: Txt.bodySoft)
          else ...[
            Text('POR QUÉ TE PUEDE AFECTAR', style: Txt.caption),
            const SizedBox(height: 8),
            for (final c in impact.chains) ...[_ChainCard(chain: c, now: now), const SizedBox(height: Ui.gap)],
          ],
          const SizedBox(height: 4),
          Text('POR QUÉ $home ES SENSIBLE AQUÍ'.toUpperCase(), style: Txt.caption),
          const SizedBox(height: 4),
          Text(impact.exposure, style: Txt.body),
          const SizedBox(height: 8),
          SourcesList(sources: impact.exposureSources, now: now, title: 'DE DÓNDE SALE'),
          const SizedBox(height: 16),
          Text(
            'Cómo se calcula: cada señal entra en un mapa de causas ("esto empuja a aquello") con una fuerza y un retraso '
            'típico por eslabón; al llegar aquí se multiplica por lo expuesto que está $home. Varias causas independientes '
            'se suman sin pasar del 100 %, y "muy probable" exige al menos dos. Es una valoración, no una certeza: '
            'decides tú.',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _ChainCard extends StatelessWidget {
  const _ChainCard({required this.chain, required this.now});
  final ImpactChain chain;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(chain.origin, style: Txt.label),
          const SizedBox(height: 8),
          for (final (n, s) in chain.steps.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Column(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        margin: const EdgeInsets.only(top: 4),
                        decoration: BoxDecoration(
                          color: n == chain.steps.length - 1 ? Tone.red.fg : Ui.inkSoft,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.label, style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                        if (s.lag.isNotEmpty) Text('Retraso típico: ${s.lag}', style: Txt.bodySoft.copyWith(fontSize: 12)),
                        if (s.learned)
                          Text('Eslabón aprendido por la máquina', style: Txt.bodySoft.copyWith(fontSize: 12, color: Tone.violet.fg)),
                        if (s.why.isNotEmpty) Text(s.why, style: Txt.bodySoft.copyWith(fontSize: 12)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          SourcesList(sources: chain.sources, now: now),
        ],
      ),
    );
  }
}

// --------------------------------------------------------------- patrones --

Tone linkTone(DiscoveredLink l) => l.activeNow
    ? Tone.red
    : switch (l.status) {
        PatternStatus.confirmed => Tone.green,
        PatternStatus.fresh => Tone.violet,
        PatternStatus.refuted => Tone.neutral,
      };

String linkSentence(DiscoveredLink l) {
  final dir = l.r > 0 ? 'suele moverse en el mismo sentido' : 'suele moverse en sentido contrario';
  final when = l.lagDays == 0
      ? 'el mismo día'
      : l.lagDays == 1
      ? 'al día siguiente'
      : '${l.lagDays} días después';
  return 'Cuando cambia «${l.aLabel}», «${l.bLabel}» $dir $when.';
}

String _pct(double r) => '${(r.abs() * 100).round()} %';

/// Lo que la máquina ha visto sola: series que se mueven juntas.
class DiscoveriesSection extends StatelessWidget {
  const DiscoveriesSection({super.key, required this.snapshot, required this.now});
  final WorldSnapshot snapshot;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final links = [
      for (final l in snapshot.discoveries)
        if (l.status != PatternStatus.refuted) l,
    ];
    return SurfaceCard(
      onTap: () => DiscoverySheet.show(context, snapshot.discoveries, now),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CardHeader(tag: TagPill(icon: Icons.hub_outlined, label: 'Patrones que ha visto la máquina', tone: Tone.violet)),
          const SizedBox(height: 4),
          if (links.isEmpty)
            Text(
              'Aprendiendo. Cruza cada día todas las series que vigila (monedas, apagones, temas de la prensa, búsquedas, '
              'sucesos) buscando unas que se adelanten a otras. Necesita unas semanas de datos.',
              style: Txt.bodySoft.copyWith(fontSize: 12),
            )
          else
            for (final l in links.take(4))
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(l.activeNow ? Icons.bolt_rounded : Icons.timeline_rounded, size: 18, color: linkTone(l).fg),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(linkSentence(l), style: Txt.body),
                          Text(
                            [
                              l.activeNow ? 'Activo ahora' : l.status.label,
                              'fuerza ${_pct(l.r)}',
                              '${l.n} días',
                              l.explanation == null ? 'sin explicar' : 'explicado',
                            ].join(' · '),
                            style: Txt.bodySoft.copyWith(fontSize: 12, color: linkTone(l).fg),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class DiscoverySheet extends StatelessWidget {
  const DiscoverySheet({super.key, required this.links, required this.now});
  final List<DiscoveredLink> links;
  final DateTime now;

  static Future<void> show(BuildContext context, List<DiscoveredLink> links, DateTime now) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Ui.bg,
    builder: (_) => DiscoverySheet(links: links, now: now),
  );

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          Text('Patrones descubiertos', style: Txt.headline.copyWith(fontSize: 22)),
          const SizedBox(height: 8),
          Text(
            'Nadie le ha dicho a la máquina qué mirar: compara todas las series entre sí, con retrasos de 0 a 14 días, '
            'y se queda solo con lo que sobrevive a una corrección por haber probado miles de parejas. Un patrón nuevo '
            'puede ser casualidad: pasa a "confirmado" solo si vuelve a cumplirse con datos posteriores, y a '
            '"descartado" si no. Correlación no es causa: cuando el mapa de causas lo explica, se dice por dónde.',
            style: Txt.bodySoft,
          ),
          const SizedBox(height: 16),
          if (links.isEmpty) Text('Todavía no hay datos suficientes.', style: Txt.body),
          for (final l in links)
            Padding(
              padding: const EdgeInsets.only(bottom: Ui.gap),
              child: SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TagPill(
                      icon: l.activeNow ? Icons.bolt_rounded : Icons.timeline_rounded,
                      label: l.activeNow ? 'Activo ahora: puede repetirse' : l.status.label,
                      tone: linkTone(l),
                    ),
                    const SizedBox(height: 8),
                    Text(linkSentence(l), style: Txt.label),
                    const SizedBox(height: 6),
                    Text(
                      'Fuerza ${_pct(l.r)} en ${l.n} días · probabilidad de casualidad corregida: '
                      '${l.q < 0.001 ? '< 0,1 %' : '${(l.q * 100).toStringAsFixed(1).replaceAll('.', ',')} %'} · '
                      'visto ${fmtAgo(l.discoveredAt, now)}',
                      style: Txt.bodySoft.copyWith(fontSize: 12),
                    ),
                    if (l.checkedR case final cr?)
                      Text(
                        'Con datos nuevos (${l.checkedN} días): fuerza ${_pct(cr)}${cr.sign == l.r.sign ? '' : ' en sentido contrario'}.',
                        style: Txt.bodySoft.copyWith(fontSize: 12),
                      ),
                    const SizedBox(height: 6),
                    Text(
                      l.explanation == null
                          ? 'Sin explicar todavía: la máquina lo ve, falta saber por qué. Puede ser una relación que nadie ha '
                                'descrito o una coincidencia.'
                          : 'Lo explicaría: ${l.explanation}',
                      style: Txt.body.copyWith(fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ----------------------------------------------------------- calibración --

String leadText(CaseResult c) {
  final d = c.leadDays;
  if (d == null) return 'No lo vio venir';
  if (d > 0) return 'Avisó $d días antes';
  if (d == 0) return 'Avisó el mismo día';
  return 'Avisó ${-d} días después';
}

Tone leadTone(CaseResult c) {
  final d = c.leadDays;
  if (d == null || d < 0) return Tone.red;
  if (d < 3) return Tone.amber;
  return Tone.green;
}

/// "¿Cómo de fiable es?": el motor actual, reproducido en crisis pasadas.
class CalibrationSection extends StatelessWidget {
  const CalibrationSection({super.key, required this.cases, required this.now});
  final List<CaseResult> cases;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      onTap: () => CalibrationSheet.show(context, cases, now),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CardHeader(tag: TagPill(icon: Icons.history_rounded, label: 'Probado con crisis pasadas', tone: Tone.green)),
          const SizedBox(height: 4),
          Text(
            'El motor de hoy, con las señales que habría visto en sus fechas reales. Aciertos y fallos.',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
          for (final c in cases)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                children: [
                  Expanded(child: Text(c.historical ? '${c.title} · reconstruido' : c.title, style: Txt.body)),
                  const SizedBox(width: 8),
                  Text(leadText(c), style: Txt.caption.copyWith(color: leadTone(c).fg, letterSpacing: 0)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class CalibrationSheet extends StatelessWidget {
  const CalibrationSheet({super.key, required this.cases, required this.now});
  final List<CaseResult> cases;
  final DateTime now;

  static Future<void> show(BuildContext context, List<CaseResult> cases, DateTime now) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Ui.bg,
    builder: (_) => CalibrationSheet(cases: cases, now: now),
  );

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          Text('Probado con crisis pasadas', style: Txt.headline.copyWith(fontSize: 22)),
          const SizedBox(height: 8),
          Text(
            'Cada caso se reproduce día a día con el motor actual y solo con señales de fuentes que Centinela vigila de '
            'verdad, en sus fechas reales. Son pruebas permanentes: si un cambio empeora un resultado, la app no se publica.',
            style: Txt.bodySoft,
          ),
          const SizedBox(height: 16),
          for (final c in cases)
            Padding(
              padding: const EdgeInsets.only(bottom: Ui.gap),
              child: SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TagPill(icon: Icons.flag_outlined, label: leadText(c), tone: leadTone(c)),
                    const SizedBox(height: 8),
                    Text(c.title, style: Txt.label),
                    const SizedBox(height: 4),
                    Text(c.event, style: Txt.bodySoft.copyWith(fontSize: 12)),
                    if (c.historical)
                      Text(
                        'Anterior a Centinela: la señal se reconstruye de fuentes históricas.',
                        style: Txt.bodySoft.copyWith(fontSize: 12, color: Tone.violet.fg),
                      ),
                    if (c.peakLikelihood case final p?)
                      Text('Confianza máxima: ${p.label.toLowerCase()}', style: Txt.bodySoft.copyWith(fontSize: 12)),
                    if (c.homeDomains.isNotEmpty)
                      Text(
                        'El día antes marcaba en tu país: ${c.homeDomains.map((d) => d.label.toLowerCase()).join(', ')}.',
                        style: Txt.bodySoft.copyWith(fontSize: 12),
                      ),
                    const SizedBox(height: 8),
                    Text(c.lesson, style: Txt.body.copyWith(fontSize: 13)),
                    const SizedBox(height: 8),
                    SourcesList(sources: c.sources, now: now, title: 'SEÑALES Y SUS FUENTES'),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------ tendencias lentas --

String _fmt(double v, String unit) {
  final s = v.abs() >= 1000
      ? v.round().toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]}.')
      : v.toStringAsFixed(1).replaceAll('.', ',');
  return unit == '%' ? '$s %' : unit.isEmpty ? s : '$s $unit';
}

/// Lo que cambia en años: población, envejecimiento, asilo, precios, paro.
class TrendsCard extends StatelessWidget {
  const TrendsCard({super.key, required this.trends, required this.home, required this.now});
  final List<SlowTrend> trends;
  final String home;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(tag: TagPill(icon: Icons.show_chart_rounded, label: 'Tendencias de $home', tone: Tone.blue)),
          const SizedBox(height: 4),
          Text('Lo que cambia despacio: contexto, no alarma. Datos oficiales de Eurostat.', style: Txt.bodySoft.copyWith(fontSize: 12)),
          for (final t in trends)
            InkWell(
              onTap: t.source?.url == null ? null : () => openSource(t.source!.url!),
              child: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(t.label, style: Txt.body)),
                        Text(_fmt(t.value, t.unit), style: Txt.label.copyWith(fontSize: 14)),
                      ],
                    ),
                    Text(
                      [t.period, if (t.before case final b?) 'antes ${_fmt(b, t.unit)} (${t.beforePeriod})'].join(' · '),
                      style: Txt.bodySoft.copyWith(fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- informe --

/// El informe completo, con la conclusión primero y fuentes numeradas: lo que
/// leerá la IA local, y lo que puedes copiar y compartir.
class BriefCard extends StatelessWidget {
  const BriefCard({super.key, required this.snapshot});
  final WorldSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final brief = IntelBrief.build(snapshot);
    return SurfaceCard(
      onTap: () => BriefSheet.show(context, brief),
      child: Row(
        children: [
          IconSquare(icon: Icons.description_outlined, color: Tone.neutral.bg, iconColor: Tone.neutral.fg, size: 34),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Informe completo', style: Txt.label.copyWith(fontSize: 14)),
                Text(brief.bluf, style: Txt.bodySoft.copyWith(fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: Ui.inkSoft),
        ],
      ),
    );
  }
}

class BriefSheet extends StatelessWidget {
  const BriefSheet({super.key, required this.brief});
  final IntelBrief brief;

  static Future<void> show(BuildContext context, IntelBrief brief) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Ui.bg,
    builder: (_) => BriefSheet(brief: brief),
  );

  @override
  Widget build(BuildContext context) {
    final text = brief.toText();
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          Row(
            children: [
              Expanded(child: Text('Informe', style: Txt.headline.copyWith(fontSize: 22))),
              TextButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: text));
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Informe copiado')));
                },
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text('Copiar'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SelectableText(text, style: Txt.body.copyWith(fontSize: 13, height: 1.45)),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ capas --

/// Lo que pasa en tres capas: cerca de ti, tu región (Europa) y el mundo.
/// Cada una con lo peor que hay, cuántos sucesos y el más grave.
class RingsCard extends StatelessWidget {
  const RingsCard({super.key, required this.snapshot, required this.now, required this.onItem});
  final WorldSnapshot snapshot;
  final DateTime now;
  final void Function(WorldItem) onItem;

  @override
  Widget build(BuildContext context) {
    final home = snapshot.home!;
    final cfg = Rings.of(home.code);
    final by = {for (final r in Ring.values) r: <WorldItem>[]};
    for (final i in snapshot.items) {
      by[Rings.ringOf(i, home.code, here: snapshot.here)]!.add(i);
    }
    String name(Ring r) => switch (r) {
      Ring.near => cfg.homeIsNear ? 'Cerca de ti · ${home.name}' : 'Cerca de ti',
      Ring.region => cfg.regionName,
      Ring.world => 'Mundo',
    };
    String every(Ring r) => r == Ring.near ? 'cada 15 min' : 'cada hora';
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CardHeader(tag: TagPill(icon: Icons.layers_outlined, label: 'Por capas', tone: Tone.neutral)),
          for (final r in Ring.values) () {
            final list = by[r]!..sort((a, b) => b.level.index - a.level.index);
            final top = list.firstOrNull;
            final tone = top == null ? Tone.green : toneOf(top.level);
            return InkWell(
              onTap: top == null ? null : () => onItem(top),
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      margin: const EdgeInsets.only(top: 5, right: 10),
                      decoration: BoxDecoration(color: tone.fg, shape: BoxShape.circle),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text(name(r), style: Txt.label.copyWith(fontSize: 14))),
                              Text(
                                top == null ? 'En calma' : '${list.length} · ${levelName(top.level).toLowerCase()}',
                                style: Txt.caption.copyWith(color: tone.fg, letterSpacing: 0),
                              ),
                            ],
                          ),
                          Text(
                            top == null ? 'Nada activo · se revisa ${every(r)}' : '${top.title} · se revisa ${every(r)}',
                            style: Txt.bodySoft.copyWith(fontSize: 12),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }(),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ ciclo largo --

/// Las grandes potencias y tu país en ciclo largo: cuántas señales de
/// desgaste tienen (deuda, déficit, peso en el mundo, natalidad,
/// envejecimiento, cañones o mantequilla).
class CycleCard extends StatelessWidget {
  const CycleCard({super.key, required this.countries, required this.now});
  final List<CycleCountry> countries;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      onTap: () => CycleSheet.show(context, countries, now),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CardHeader(tag: TagPill(icon: Icons.public_rounded, label: 'Ciclo largo', tone: Tone.violet)),
          const SizedBox(height: 4),
          Text(
            'Con cuánto margen llega cada uno a los próximos años. Años, no días: contexto para leer todo lo demás.',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
          for (final c in countries)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                children: [
                  Expanded(child: Text(c.name, style: Txt.body)),
                  Text(
                    '${c.stress} de ${c.checks.length} señales de desgaste',
                    style: Txt.caption.copyWith(
                      letterSpacing: 0,
                      color: c.stress >= 4
                          ? Tone.red.fg
                          : c.stress >= 2
                          ? Tone.amber.fg
                          : Tone.green.fg,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class CycleSheet extends StatelessWidget {
  const CycleSheet({super.key, required this.countries, required this.now});
  final List<CycleCountry> countries;
  final DateTime now;

  static Future<void> show(BuildContext context, List<CycleCountry> countries, DateTime now) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Ui.bg,
    builder: (_) => CycleSheet(countries: countries, now: now),
  );

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          Text('Ciclo largo', style: Txt.headline.copyWith(fontSize: 22)),
          const SizedBox(height: 8),
          Text(
            'Datos oficiales del FMI y del Banco Mundial. Ninguna señal por sí sola dice nada; juntas dicen cuánto margen '
            'tiene un país para resistir una crisis, y por qué sus gobiernos toman las decisiones que toman.',
            style: Txt.bodySoft,
          ),
          const SizedBox(height: 16),
          for (final c in countries)
            Padding(
              padding: const EdgeInsets.only(bottom: Ui.gap),
              child: SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${c.name} · ${c.stress} de ${c.checks.length}', style: Txt.label),
                    for (final k in c.checks)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              k.stressed ? Icons.warning_amber_rounded : Icons.check_circle_outline_rounded,
                              size: 16,
                              color: k.stressed ? Tone.amber.fg : Tone.green.fg,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(k.label, style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                                  Text(k.value, style: Txt.bodySoft.copyWith(fontSize: 12)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          Text('LECCIONES DE LA HISTORIA', style: Txt.caption),
          for (final l in Precedents.lessons)
            InkWell(
              onTap: () => openSource(l.url),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.title, style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                    Text(l.text, style: Txt.bodySoft.copyWith(fontSize: 12)),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          SourcesList(
            sources: const [
              SourceRef(name: 'FMI · World Economic Outlook', url: 'https://www.imf.org/external/datamapper'),
              SourceRef(name: 'Banco Mundial · indicadores', url: 'https://data.worldbank.org'),
            ],
            now: now,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------- inestabilidad --

/// Países más inestables ahora, con su puntuación (0–100) y el cambio en 24 h.
class RiskCard extends StatelessWidget {
  const RiskCard({super.key, required this.risk, required this.items, required this.now, required this.onItem});
  final List<CountryRisk> risk;
  final List<WorldItem> items;
  final DateTime now;
  final void Function(WorldItem) onItem;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CardHeader(tag: TagPill(icon: Icons.leaderboard_outlined, label: 'Inestabilidad por país', tone: Tone.red)),
          const SizedBox(height: 4),
          Text('De 0 a 100, sumando hechos de las últimas semanas. Toca un país para ver de qué sale.',
              style: Txt.bodySoft.copyWith(fontSize: 12)),
          for (final r in risk.take(8))
            InkWell(
              onTap: () => RiskSheet.show(context, r, items, now, onItem),
              child: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  children: [
                    SizedBox(
                      width: 34,
                      child: Text(r.score.round().toString(), style: Txt.label.copyWith(fontSize: 16, color: _tone(r).fg)),
                    ),
                    Expanded(child: Text('${r.name} · ${r.band.toLowerCase()}', style: Txt.body)),
                    if (r.delta case final d? when d.abs() >= 1)
                      Text(
                        '${d > 0 ? '▲' : '▼'} ${d.abs().round()} en 24 h',
                        style: Txt.caption.copyWith(letterSpacing: 0, color: d > 0 ? Tone.red.fg : Tone.green.fg),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  static Tone _tone(CountryRisk r) => r.score >= 70
      ? Tone.red
      : r.score >= 45
      ? Tone.amber
      : r.score >= 25
      ? Tone.blue
      : Tone.neutral;
}

class RiskSheet extends StatelessWidget {
  const RiskSheet({super.key, required this.risk, required this.items, required this.now, required this.onItem});
  final CountryRisk risk;
  final List<WorldItem> items;
  final DateTime now;
  final void Function(WorldItem) onItem;

  static Future<void> show(BuildContext context, CountryRisk r, List<WorldItem> items, DateTime now, void Function(WorldItem) onItem) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Ui.bg,
        builder: (_) => RiskSheet(risk: r, items: items, now: now, onItem: onItem),
      );

  @override
  Widget build(BuildContext context) {
    final byId = {for (final i in items) i.id: i};
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          Text('${risk.name}: ${risk.score.round()} de 100', style: Txt.headline.copyWith(fontSize: 22)),
          const SizedBox(height: 4),
          Text(
            '${risk.band}${risk.delta == null ? '' : ' · ${risk.delta! >= 0 ? '+' : '−'}${risk.delta!.abs().round()} en 24 h'}',
            style: Txt.bodySoft,
          ),
          const SizedBox(height: 16),
          Text('DE QUÉ SALE', style: Txt.caption),
          for (final p in risk.parts)
            InkWell(
              onTap: byId[p.itemId] == null ? null : () => onItem(byId[p.itemId]!),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    SizedBox(width: 40, child: Text('+${p.points.round()}', style: Txt.label)),
                    Expanded(
                      child: Text(
                        byId[p.itemId]?.title ?? p.label,
                        style: Txt.body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 12),
          Text(
            'Fórmula a la vista: aviso de no viajar 25; evacuación 25; cielo cerrado o vaciándose, actividad aérea militar '
            'o apagón 15; barcos que evitan la zona, moneda hundida o desastre grave 10; apuestas 5; prensa sobre conflicto '
            'hasta 10; señales cruzadas probables 10. Por gravedad del suceso; lo crónico cuenta la mitad. Tope 100.',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
        ],
      ),
    );
  }
}
