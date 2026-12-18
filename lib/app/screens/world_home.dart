import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/events.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'world_future.dart' show LikelihoodMeter, likelihoodTone;
import 'world_screen.dart' show fmtAgo;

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
            tag: TagPill(icon: Icons.home_outlined, label: 'Qué significa para ${home.name}', tone: Tone.blue),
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
                    calm || top == null ? impact.exposure : 'Por: ${top.origin} → ${top.steps.length > 1 ? top.steps[1].label.toLowerCase() : top.steps.first.label.toLowerCase()}',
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
