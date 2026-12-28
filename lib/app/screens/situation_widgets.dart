import 'package:material_ui/material_ui.dart';

import '../../core/sanctions.dart';
import '../../core/situation.dart';
import '../../core/today.dart';
import '../translate/translations.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'world_home.dart' show openSource;

/// Piezas comunes de «Hoy», la ficha de situación y la lista completa.

IconData domainLook(SituationDomain d) => switch (d) {
  SituationDomain.military => Icons.shield_outlined,
  SituationDomain.hybrid => Icons.cable_rounded,
  SituationDomain.cyber => Icons.bug_report_outlined,
  SituationDomain.political => Icons.account_balance_outlined,
  SituationDomain.social => Icons.groups_outlined,
  SituationDomain.economic => Icons.local_shipping_outlined,
  SituationDomain.energy => Icons.bolt_rounded,
  SituationDomain.cbrn => Icons.science_outlined,
  SituationDomain.health => Icons.medical_services_outlined,
  SituationDomain.natural => Icons.flood_outlined,
  SituationDomain.space => Icons.satellite_alt_rounded,
};

/// El nombre corto, para la fila de capas.
String domainShort(SituationDomain d) => switch (d) {
  SituationDomain.hybrid => 'Sabotaje',
  SituationDomain.cyber => 'Ciber',
  SituationDomain.political => 'Política',
  SituationDomain.economic => 'Suministro',
  SituationDomain.energy => 'Energía',
  SituationDomain.cbrn => 'Química y nuclear',
  SituationDomain.natural => 'Natural',
  _ => d.label,
};

Tone tierTone(ActionTier t) => switch (t) {
  ActionTier.watch => Tone.neutral,
  ActionTier.prepare => Tone.amber,
  ActionTier.act || ActionTier.official => Tone.red,
};

IconData tierIcon(ActionTier t) => switch (t) {
  ActionTier.watch => Icons.visibility_outlined,
  ActionTier.prepare => Icons.checklist_rounded,
  ActionTier.act => Icons.priority_high_rounded,
  ActionTier.official => Icons.campaign_outlined,
};

IconData trendIcon(int t) => t > 0
    ? Icons.north_east_rounded
    : t < 0
    ? Icons.south_east_rounded
    : Icons.east_rounded;

/// El nivel: icono de color y el nombre en tinta (el color solo no informa).
class TierPill extends StatelessWidget {
  const TierPill(this.tier, {super.key});
  final ActionTier tier;

  @override
  Widget build(BuildContext context) => IconPill(icon: tierIcon(tier), text: tier.label, tone: tierTone(tier));
}

class IconPill extends StatelessWidget {
  const IconPill({super.key, required this.icon, required this.text, required this.tone});
  final IconData icon;
  final String text;
  final Tone tone;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
    decoration: BoxDecoration(color: tone.bg, borderRadius: BorderRadius.circular(99)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: tone.fg),
        const SizedBox(width: 5),
        Flexible(child: Text(text, style: Txt.label.copyWith(fontWeight: FontWeight.w600))),
      ],
    ),
  );
}

/// Un dato pequeño con su icono (tendencia, orígenes, hora).
class Fact extends StatelessWidget {
  const Fact({super.key, required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Icon(icon, size: 14, color: Ui.inkSoft),
      ),
      const SizedBox(width: 5),
      Flexible(child: Text(text, style: Txt.bodySoft)),
    ],
  );
}

/// Frase con viñeta de icono; el texto parte de línea sin meterse debajo.
class PointRow extends StatelessWidget {
  const PointRow(this.text, {super.key, this.icon = Icons.circle, this.iconSize = 5, this.color, this.style, this.number});
  final String text;

  /// En vez de icono, un número: cosas que se hacen en orden.
  final int? number;
  final IconData icon;
  final double iconSize;
  final Color? color;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final st = style ?? Txt.body.copyWith(fontSize: 15);
    // El icono, centrado con la primera línea, también con el texto agrandado.
    final line = MediaQuery.textScalerOf(context).scale(st.fontSize ?? 15) * (st.height ?? 1.4);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: number == null ? 24 : MediaQuery.textScalerOf(context).scale(20),
            height: line,
            child: Align(
              alignment: Alignment.centerLeft,
              child: number == null
                  ? Icon(icon, size: iconSize, color: color ?? Ui.inkSoft)
                  : Text('$number', maxLines: 1, style: st.copyWith(fontWeight: FontWeight.w700)),
            ),
          ),
          Expanded(child: Text(text, style: st)),
        ],
      ),
    );
  }
}

/// Una situación abierta en una lista: qué es, qué pide y cómo te toca.
class SituationRow extends StatelessWidget {
  const SituationRow({super.key, required this.situation, required this.now, required this.onTap, this.weak = false});
  final Situation situation;
  final DateTime now;
  final VoidCallback onTap;

  /// Señal débil: sin nivel, porque no pide nada.
  final bool weak;

  @override
  Widget build(BuildContext context) {
    final s = situation;
    return SurfaceCard(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (!weak) TierPill(s.tier),
              Fact(icon: domainLook(s.domain), text: [s.domain, ...s.also.where((d) => d != s.domain).take(2)].map(domainShort).join(', ')),
            ],
          ),
          const SizedBox(height: 10),
          TrText(
            s.title,
            style: Txt.title.copyWith(fontSize: 18, height: 1.25, letterSpacing: -0.3),
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          Text(SituationText.touch(s), style: Txt.body, maxLines: 3, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              Fact(icon: trendIcon(s.trend), text: SituationText.trend(s.trend)),
              Fact(icon: Icons.call_split_rounded, text: SituationText.origins(s)),
              Fact(icon: Icons.schedule_rounded, text: 'Cambió ${SituationText.ago(s.updatedAt, now)}'),
            ],
          ),
        ],
      ),
    );
  }
}

/// Fila que lleva a otra pantalla, dentro de una tarjeta.
class LinkRow extends StatelessWidget {
  const LinkRow({super.key, required this.icon, required this.title, this.detail, required this.onTap});
  final IconData icon;
  final String title;
  final String? detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(Ui.rInner),
    child: Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Icon(icon, size: 20, color: Ui.ink),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Txt.label.copyWith(fontSize: 15, height: 1.3)),
                if (detail != null) ...[const SizedBox(height: 2), Text(detail!, style: Txt.bodySoft)],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.chevron_right_rounded, color: Ui.inkSoft),
        ],
      ),
    ),
  );
}

/// Título de bloque sobre el fondo de la pantalla.
class BlockTitle extends StatelessWidget {
  const BlockTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
    child: Row(
      children: [
        Expanded(
          child: Semantics(header: true, child: Text(text, style: Txt.title.copyWith(fontSize: 19))),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Una frase suelta sobre el fondo, alineada con los títulos de bloque.
class BlockNote extends StatelessWidget {
  const BlockNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Text(text, style: Txt.body.copyWith(fontSize: 15)),
  );
}

/// Una parte de una ficha: título pequeño y su contenido, en tarjeta.
class SheetCard extends StatelessWidget {
  const SheetCard(this.title, this.children, {super.key});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: Txt.label.copyWith(fontSize: 14, fontWeight: FontWeight.w600, color: Ui.inkSoft)),
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    ),
  );
}

/// Cómo de probable es, como frecuencia y con su margen; o por qué no se da
/// una cifra.
class LikelihoodCard extends StatelessWidget {
  const LikelihoodCard({super.key, required this.outlook, this.why});
  final SituationOutlook? outlook;
  final String? why;

  @override
  Widget build(BuildContext context) {
    final o = outlook;
    if (o == null) {
      return SheetCard('Cómo de probable', [
        Text('No damos una cifra', style: Txt.title.copyWith(fontSize: 18)),
        const SizedBox(height: 8),
        Text(
          why ?? 'No hay historial de casos parecidos con el que calcularla de forma honesta.',
          style: Txt.body.copyWith(fontSize: 15),
        ),
      ]);
    }
    final often = SituationText.often(o.p);
    return SheetCard('Cómo de probable', [
      TrText(o.question, style: Txt.body.copyWith(fontSize: 15)),
      const SizedBox(height: 10),
      Text('${often[0].toUpperCase()}${often.substring(1)}', style: Txt.title),
      const SizedBox(height: 4),
      Text(
        '${SituationText.percent(o.p)}, entre ${SituationText.percent(o.low)} y ${SituationText.percent(o.high)}, '
        '${SituationText.horizon(o.horizon)}.',
        style: Txt.body.copyWith(fontSize: 15),
      ),
      const SizedBox(height: 14),
      _RangeBar(outlook: o),
      const SizedBox(height: 12),
      PointRow(SituationText.versusNormal(o)),
      if (o.basis.isNotEmpty) PointRow(o.basis),
      PointRow(
        o.scored == 0
            ? 'Todavía no se ha comprobado ningún pronóstico de esta clase: tómalo con cautela.'
            : o.scored == 1
            ? 'Se ha comprobado 1 pronóstico de esta clase: aún es muy poco.'
            : 'Se han comprobado ${o.scored} pronósticos de esta clase${o.scored < 20 ? ': aún son pocos' : ''}.',
      ),
    ]);
  }
}

/// El intervalo entero, el punto central y la marca de lo normal, de 0 a 100 %.
class _RangeBar extends StatelessWidget {
  const _RangeBar({required this.outlook});
  final SituationOutlook outlook;

  @override
  Widget build(BuildContext context) => Semantics(
    label:
        'De 0 a 100 %: entre ${SituationText.percent(outlook.low)} y ${SituationText.percent(outlook.high)}. '
        'Lo normal, ${SituationText.percent(outlook.baseRate)}.',
    excludeSemantics: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 22,
          width: double.infinity,
          child: CustomPaint(
            painter: _RangePainter(outlook, track: Ui.track, range: Ui.inkSoft, point: Ui.ink, normal: Tone.blue.fg),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 14,
          runSpacing: 4,
          children: [
            const Fact(icon: Icons.circle, text: 'Ahora, con su margen'),
            Fact(icon: Icons.height_rounded, text: 'Lo normal: ${SituationText.percent(outlook.baseRate)}'),
          ],
        ),
      ],
    ),
  );
}

class _RangePainter extends CustomPainter {
  _RangePainter(this.o, {required this.track, required this.range, required this.point, required this.normal});
  final SituationOutlook o;
  final Color track, range, point, normal;

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 7.0;
    final y = size.height / 2;
    double x(double p) => pad + p.clamp(0.0, 1.0) * (size.width - 2 * pad);
    final line = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 8;
    canvas
      ..drawLine(Offset(x(0), y), Offset(x(1), y), line..color = track)
      ..drawLine(Offset(x(o.low), y), Offset(x(o.high), y), line..color = range.withValues(alpha: 0.45))
      ..drawLine(
        Offset(x(o.baseRate), 1),
        Offset(x(o.baseRate), size.height - 1),
        Paint()
          ..strokeWidth = 2.5
          ..color = normal,
      )
      ..drawCircle(Offset(x(o.p), y), 7, Paint()..color = point);
  }

  @override
  bool shouldRepaint(_RangePainter old) => old.o != o || old.track != track || old.point != point;
}

/// Una prueba con su origen, su tipo, su hora y su enlace.
class EvidenceCard extends StatelessWidget {
  const EvidenceCard({super.key, required this.evidence, required this.now});
  final SituationEvidence evidence;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final e = evidence;
    // Los medios sancionados en la UE no se enlazan.
    final url = EuSanctions.isBlockedUrl(e.url) ? null : e.url;
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      onTap: url == null ? null : () => openSource(url),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TrText(e.title, style: Txt.body.copyWith(fontSize: 15, fontWeight: FontWeight.w500)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              Fact(icon: Icons.call_split_rounded, text: 'Origen: ${e.origin}'),
              if (e.outlet.isNotEmpty && e.outlet != e.origin) Fact(icon: Icons.article_outlined, text: 'Leído en ${e.outlet}'),
              Fact(icon: Icons.fact_check_outlined, text: e.kind.label),
              Fact(icon: Icons.schedule_rounded, text: SituationText.ago(e.at, now)),
              if (url != null) const Fact(icon: Icons.open_in_new_rounded, text: 'Abrir la fuente'),
            ],
          ),
        ],
      ),
    );
  }
}
