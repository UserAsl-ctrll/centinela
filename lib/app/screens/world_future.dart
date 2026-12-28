import 'package:material_ui/material_ui.dart';

import '../../core/events.dart';
import '../../core/track_record.dart';
import '../../core/precedents.dart';
import 'world_home.dart' show openSource;
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'world_screen.dart' show fmtAgo, hazardIcon, levelName, toneOf;

/// "Lo que puede venir": lo primero de la pestaña Mundo. No cuenta lo que ya
/// ha pasado, sino lo que se está fraguando y por qué: qué señales se cruzan en
/// un país, qué explicaciones compiten y qué falta para confirmarlo. Debajo,
/// los indicios y previsiones sueltos que se vigilan.
class FutureSection extends StatelessWidget {
  const FutureSection({super.key, required this.snapshot, required this.now, required this.onItem, this.links = const FutureLinks()});
  final WorldSnapshot snapshot;
  final FutureLinks links;
  final DateTime now;
  final void Function(WorldItem item) onItem;

  @override
  Widget build(BuildContext context) {
    final sets = [
      for (final s in snapshot.hypotheses)
        if (s.top.id != 'routine') s,
    ];
    final inSets = {for (final s in snapshot.hypotheses) for (final e in s.evidence) e.id};
    final watch = [
      for (final i in snapshot.items)
        if (i.claim != Claim.fact && !inSets.contains(i.id)) i,
    ]..sort((a, b) => b.level.index - a.level.index);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sets.isEmpty)
          _Calm(snapshot: snapshot)
        else ...[
          _FutureHero(set: sets.first, now: now, onItem: onItem, links: links),
          for (final s in sets.skip(1).take(3)) ...[const SizedBox(height: 10), _FutureRow(set: s, now: now, onItem: onItem, links: links)],
        ],
        if (watch.isNotEmpty) ...[const SizedBox(height: Ui.gap), _Watchlist(items: watch.take(5).toList(), now: now, onItem: onItem)],
      ],
    );
  }
}

// --------------------------------------------------------------- ayudas --

Tone likelihoodTone(Likelihood l) => switch (l) {
  Likelihood.veryLikely || Likelihood.likely => Tone.red,
  Likelihood.evenChance => Tone.amber,
  _ => Tone.neutral,
};

IconData kindIcon(SignalKind k) => switch (k) {
  SignalKind.evacuation => Icons.directions_run_rounded,
  SignalKind.airspace => Icons.airplanemode_inactive_rounded,
  SignalKind.travelBan => Icons.do_not_disturb_on_outlined,
  SignalKind.currency => Icons.trending_down_rounded,
  SignalKind.blackout => Icons.wifi_off_rounded,
  SignalKind.disaster => Icons.warning_amber_rounded,
  SignalKind.forecast => Icons.query_stats_rounded,
  SignalKind.words => Icons.campaign_outlined,
  SignalKind.militaryAir => Icons.flight_rounded,
  SignalKind.shipping => Icons.directions_boat_outlined,
};

/// Tipo de señal de un suceso, como lo cuenta el motor (aquí, para pintar).
SignalKind? kindOfItem(WorldItem i) => switch (i.feed) {
  'state' when i.id.endsWith(':od') => SignalKind.evacuation,
  'state' => SignalKind.travelBan,
  'easa' => SignalKind.airspace,
  'fx' => SignalKind.currency,
  'ioda' => SignalKind.blackout,
  'poly' => SignalKind.forecast,
  'adsb' => SignalKind.militaryAir,
  'sky' => SignalKind.airspace,
  'ships' => SignalKind.shipping,
  'gdelt' => SignalKind.words,
  _ => i.claim == Claim.fact ? SignalKind.disaster : null,
};

IconData itemIcon(WorldItem i) {
  final k = kindOfItem(i);
  return k == null ? hazardIcon(i.hazard) : kindIcon(k);
}

/// Cinco segmentos: de "muy improbable" a "muy probable".
class LikelihoodMeter extends StatelessWidget {
  const LikelihoodMeter({super.key, required this.likelihood, required this.color, required this.track});
  final Likelihood likelihood;
  final Color color;
  final Color track;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Confianza: ${likelihood.label}',
      child: Row(
        children: [
          for (var i = 0; i < Likelihood.values.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: Container(
                height: 6,
                decoration: BoxDecoration(
                  color: i <= likelihood.index ? color : track,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- héroe --

/// La hipótesis más sólida, a lo grande: país, confianza, la cadena de señales
/// que se cruzan hasta la conclusión, las alternativas y qué la confirmaría.
class _FutureHero extends StatelessWidget {
  const _FutureHero({required this.set, required this.now, required this.onItem, required this.links});
  final FutureLinks links;
  final WorldHypothesisSet set;
  final DateTime now;
  final void Function(WorldItem) onItem;

  @override
  Widget build(BuildContext context) {
    final h = set.top;
    final fg = Ui.onInk;
    final soft = fg.withValues(alpha: 0.65);
    // El bloque va en el color de la tinta (oscuro en claro, claro en oscuro): el
    // acento lima solo se lee sobre oscuro.
    final hot = likelihoodTone(h.likelihood) != Tone.red
        ? fg
        : Ui.isDark
        ? Tone.red.fg
        : Ui.lime;
    final others = set.hypotheses.skip(1).toList();
    return Container(
      padding: const EdgeInsets.all(Ui.pad),
      decoration: BoxDecoration(color: Ui.ink, borderRadius: BorderRadius.circular(Ui.rCard), boxShadow: Ui.shadow),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.radar_rounded, size: 16, color: hot),
              const SizedBox(width: 6),
              Text('Lo que puede venir', style: Txt.caption.copyWith(color: hot)),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            [set.countryName, if (set.distanceKm case final km?) 'a ${km.round()} km de ti'].join(' · '),
            style: Txt.label.copyWith(color: soft),
          ),
          const SizedBox(height: 4),
          Text(h.title, style: Txt.title.copyWith(color: fg, fontSize: 22, height: 1.2)),
          const SizedBox(height: 12),
          Row(
            children: [
              Text(h.likelihood.label, style: Txt.label.copyWith(color: hot)),
              const SizedBox(width: 12),
              Expanded(child: LikelihoodMeter(likelihood: h.likelihood, color: hot, track: fg.withValues(alpha: 0.15))),
            ],
          ),
          const SizedBox(height: 18),
          Text('POR QUÉ: SE CRUZAN ${set.evidence.length} SEÑALES', style: Txt.caption.copyWith(color: soft)),
          const SizedBox(height: 10),
          _Chain(evidence: set.evidence, conclusion: h.mechanism, now: now, onItem: onItem, fg: fg, soft: soft, hot: hot),
          if (h.missing.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text('Lo confirmaría', style: Txt.caption.copyWith(color: soft)),
            const SizedBox(height: 4),
            Text(h.missing.first, style: Txt.body.copyWith(color: fg)),
          ],
          if (others.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text('Otras explicaciones', style: Txt.caption.copyWith(color: soft)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final o in others)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      border: Border.all(color: fg.withValues(alpha: 0.25)),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text('${_short(o.title)} · ${o.likelihood.label.toLowerCase()}', style: Txt.bodySoft.copyWith(color: soft, fontSize: 12)),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: fg, padding: EdgeInsets.zero),
              onPressed: () => HypothesisSheet.show(context, set, now, onItem, links: links),
              icon: const Icon(Icons.account_tree_outlined, size: 18),
              label: const Text('Ver el razonamiento completo'),
            ),
          ),
        ],
      ),
    );
  }

  /// "Crisis interna (económica o política), sin guerra abierta" → "Crisis interna".
  static String _short(String t) => t.split(RegExp(r' \(|,| en las ')).first;
}

/// Señales unidas por una línea que baja hasta la conclusión.
class _Chain extends StatelessWidget {
  const _Chain({
    required this.evidence,
    required this.conclusion,
    required this.now,
    required this.onItem,
    required this.fg,
    required this.soft,
    required this.hot,
  });
  final List<WorldItem> evidence;
  final String conclusion;
  final DateTime now;
  final void Function(WorldItem) onItem;
  final Color fg, soft, hot;

  @override
  Widget build(BuildContext context) {
    final line = fg.withValues(alpha: 0.25);
    Widget node(IconData icon, Color color, {bool filled = false}) => Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: filled ? color : Colors.transparent,
        border: Border.all(color: color, width: 1.5),
      ),
      child: Icon(icon, size: 16, color: filled ? Ui.ink : color),
    );
    final rows = <Widget>[];
    for (final e in evidence.take(5)) {
      final k = kindOfItem(e);
      rows.add(
        InkWell(
          onTap: () => onItem(e),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 30,
                  child: Column(
                    children: [
                      node(itemIcon(e), fg),
                      Expanded(child: Center(child: Container(width: 1.5, color: line))),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12, top: 2),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(e.title, style: Txt.body.copyWith(color: fg), maxLines: 2, overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 2),
                        Text(
                          [k?.label ?? e.claim.label, fmtAgo(e.at, now)].join(' · '),
                          style: Txt.bodySoft.copyWith(color: soft, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    rows.add(
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          node(Icons.arrow_downward_rounded, hot, filled: true),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(conclusion, style: Txt.label.copyWith(color: hot)),
            ),
          ),
        ],
      ),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows);
  }
}

/// Otros países con señales cruzadas, en una línea.
class _FutureRow extends StatelessWidget {
  const _FutureRow({required this.set, required this.now, required this.onItem, required this.links});
  final FutureLinks links;
  final WorldHypothesisSet set;
  final DateTime now;
  final void Function(WorldItem) onItem;

  @override
  Widget build(BuildContext context) {
    final h = set.top;
    final tone = likelihoodTone(h.likelihood);
    return SurfaceCard(
      onTap: () => HypothesisSheet.show(context, set, now, onItem, links: links),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  [set.countryName, if (set.distanceKm case final km?) '${km.round()} km'].join(' · '),
                  style: Txt.label.copyWith(fontSize: 14),
                ),
              ),
              Text(h.likelihood.label, style: Txt.caption.copyWith(color: tone.fg, letterSpacing: 0)),
            ],
          ),
          const SizedBox(height: 4),
          Text(h.title, style: Txt.bodySoft, maxLines: 2, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final k in set.signals) ...[Icon(kindIcon(k), size: 16, color: Ui.inkSoft), const SizedBox(width: 6)],
              const SizedBox(width: 6),
              Expanded(child: LikelihoodMeter(likelihood: h.likelihood, color: tone.fg, track: Ui.track)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Sin señales cruzadas: lo dice, y cuenta qué se vigila.
class _Calm extends StatelessWidget {
  const _Calm({required this.snapshot});
  final WorldSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      child: Row(
        children: [
          IconSquare(icon: Icons.radar_rounded, color: Tone.green.bg, iconColor: Tone.green.fg, size: 34),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Lo que puede venir: nada se cruza', style: Txt.label.copyWith(fontSize: 14)),
                const SizedBox(height: 2),
                Text(
                  'Ningún país junta ahora dos tipos de señal (evacuaciones, cielo cerrado, monedas, apuestas…).',
                  style: Txt.bodySoft,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Indicios y previsiones sueltos: lo que se vigila aunque no cuadre aún con nada.
class _Watchlist extends StatelessWidget {
  const _Watchlist({required this.items, required this.now, required this.onItem});
  final List<WorldItem> items;
  final DateTime now;
  final void Function(WorldItem) onItem;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CardHeader(tag: TagPill(icon: Icons.visibility_outlined, label: 'Se vigila', tone: Tone.violet)),
          const SizedBox(height: 4),
          Text('Indicios y previsiones: pueden anticipar algo, o no.', style: Txt.bodySoft.copyWith(fontSize: 12)),
          for (final i in items)
            InkWell(
              onTap: () => onItem(i),
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    IconSquare(
                      icon: itemIcon(i),
                      color: toneOf(i.level).bg,
                      iconColor: toneOf(i.level).fg,
                      size: 30,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(i.title, style: Txt.label.copyWith(fontSize: 14, fontWeight: FontWeight.w500), maxLines: 2, overflow: TextOverflow.ellipsis),
                          Text(
                            '${i.claim.label} · ${levelName(i.level).toLowerCase()} · ${fmtAgo(i.at, now)}',
                            style: Txt.bodySoft.copyWith(fontSize: 12),
                          ),
                        ],
                      ),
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

// --------------------------------------------------------- razonamiento --

/// El razonamiento entero de un país: señales, y cada hipótesis con lo que la
/// apoya, lo que la contradice y lo que falta.
class HypothesisSheet extends StatelessWidget {
  const HypothesisSheet({super.key, required this.s, required this.now, required this.onItem, this.links = const FutureLinks()});
  final FutureLinks links;
  final WorldHypothesisSet s;
  final DateTime now;
  final void Function(WorldItem) onItem;

  static Future<void> show(
    BuildContext context,
    WorldHypothesisSet s,
    DateTime now,
    void Function(WorldItem) onItem, {
    FutureLinks links = const FutureLinks(),
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Ui.bg,
    builder: (_) => HypothesisSheet(s: s, now: now, onItem: onItem, links: links),
  );

  @override
  Widget build(BuildContext context) {
    Widget list(String title, IconData icon, Color color, List<String> items) => items.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Txt.caption),
                for (final i in items)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(icon, size: 16, color: color),
                        const SizedBox(width: 6),
                        Expanded(child: Text(i, style: Txt.body)),
                      ],
                    ),
                  ),
              ],
            ),
          );
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          Text(s.countryName, style: Txt.headline.copyWith(fontSize: 22)),
          const SizedBox(height: 4),
          Text(
            '${s.signals.length} tipos de señal en las últimas semanas: ${s.signals.map((k) => k.label.toLowerCase()).join(', ')}.',
            style: Txt.bodySoft,
          ),
          const SizedBox(height: 4),
          Text(
            'Se apoya en ${s.signals.where((k) => k.isAction).length} hechos y ${s.signals.where((k) => !k.isAction).length} dichos o apuestas: '
            'lo que se hace pesa más que lo que se dice.',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
          if (s.reading case final r?)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '${r.label}: la prensa mundial habla de conflicto en ${s.countryName} '
                '×${s.press!.toStringAsFixed(1).replaceAll('.', ',')} de lo normal.',
                style: Txt.body.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: r == PressReading.silence ? Tone.red.fg : Ui.ink,
                ),
              ),
            ),
          const SizedBox(height: 16),
          for (final h in s.hypotheses)
            Padding(
              padding: const EdgeInsets.only(bottom: Ui.gap),
              child: SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(h.likelihood.label.toUpperCase(), style: Txt.caption.copyWith(color: likelihoodTone(h.likelihood).fg))),
                        SizedBox(width: 110, child: LikelihoodMeter(likelihood: h.likelihood, color: likelihoodTone(h.likelihood).fg, track: Ui.track)),
                      ],
                    ),
                    if (links.calibration(h.likelihood) case final c?) ...[
                      const SizedBox(height: 4),
                      Text(c, style: Txt.bodySoft.copyWith(fontSize: 11)),
                    ],
                    const SizedBox(height: 8),
                    Text(h.title, style: Txt.label),
                    const SizedBox(height: 4),
                    Text(h.mechanism, style: Txt.bodySoft.copyWith(fontSize: 12)),
                    list('A FAVOR', Icons.add_circle_outline_rounded, Tone.green.fg, h.forIt),
                    list('En contra', Icons.remove_circle_outline_rounded, Tone.red.fg, h.against),
                    list('Falta para confirmarlo', Icons.help_outline_rounded, Ui.inkSoft, h.missing),
                    list('Lo descartaría', Icons.block_rounded, Ui.inkSoft, h.refutedBy),
                  ],
                ),
              ),
            ),
          if (links.onWhatIf case final go?) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: SoftChip(
                icon: Icons.science_outlined,
                label: '¿Y si pasa? Qué llegaría a tu vida',
                onTap: () => go(context, s),
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (Precedents.forKinds(s.signals) case final ps when ps.isNotEmpty) ...[
            Text('La historia ya lo vio', style: Txt.caption),
            const SizedBox(height: 4),
            for (final p in ps)
              InkWell(
                onTap: () => openSource(p.url),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${p.title} (${p.year})', style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                      Text(p.text, style: Txt.bodySoft.copyWith(fontSize: 12)),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 12),
          ],
          const Caption('Las señales'),
          const SizedBox(height: 8),
          for (final e in s.evidence)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(itemIcon(e), color: Ui.inkSoft),
              title: Text(e.title, style: Txt.body),
              subtitle: Text('${e.claim.label} · verificación ${e.verification.letter} · ${fmtAgo(e.at, now)}', style: Txt.bodySoft),
              onTap: () => onItem(e),
            ),
          const SizedBox(height: 12),
          Text(
            'Varias explicaciones compiten y siempre está "precaución o coincidencia". La confianza va en palabras, '
            'nunca "seguro"; lo que se hace (evacuar, cerrar el cielo) pesa más que lo que se dice o se apuesta.',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// Lo que une «Lo que puede venir» con lo personal: abrir «¿Y si…?» con el
/// país de la hipótesis y decir cuánto acierta Centinela con cada grado de
/// confianza (del historial de aciertos).
class FutureLinks {
  const FutureLinks({this.onWhatIf, this.track = const []});
  final void Function(BuildContext context, WorldHypothesisSet set)? onWhatIf;
  final List<TrackStats> track;

  /// Con al menos 5 previsiones juzgadas de ese grado.
  String? calibration(Likelihood l) {
    for (final t in track) {
      if (t.likelihood != l || t.resolved < 5) continue;
      return 'Cuando Centinela dice «${l.label.toLowerCase()}», ha pasado ${t.hits} de ${t.resolved} veces '
          '${t.calibrated == null ? '(sin calibrar: aún son pocas)' : '(${(t.calibrated! * 100).round()} %)'}.';
    }
    return null;
  }
}
