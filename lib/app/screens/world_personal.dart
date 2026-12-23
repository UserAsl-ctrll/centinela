import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/countries.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../../core/personal.dart';
import '../../core/track_record.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'world_home.dart' show ImpactSheet, domainIcon, impactTone;

/// Todos los países (para buscar los que quieres vigilar).
final List<Country> _allCountries = () {
  const abc = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  final out = <Country>[
    for (final a in abc.split(''))
      for (final b in abc.split('')) ?Countries.byCode('$a$b'),
  ];
  out.sort((x, y) => x.name.compareTo(y.name));
  return out;
}();

String _pct(double v) => '${(v * 100).round()} %';

// ------------------------------------------------------------- tarjeta --

/// «Lo tuyo»: qué vigilas, tu punto más débil, cómo va acertando Centinela y
/// la entrada a «¿Y si…?».
class PersonalCard extends StatelessWidget {
  const PersonalCard({super.key, required this.board, required this.bus, required this.now, this.home});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;
  final String? home;

  @override
  Widget build(BuildContext context) {
    final state = board.latest<PersonalState>();
    final p = state?.profile ?? const PersonalProfile();
    final forecasts = state?.forecasts ?? const <Forecast>[];
    final weak = p.weakPoints();
    final impacts = board.latest<WorldSnapshot>()?.impacts ?? const <HomeImpact>[];
    final risks = p.atRisk(impacts);
    final resolved = forecasts.where((f) => f.outcome != ForecastOutcome.open).toList();
    final hits = resolved.where((f) => f.outcome == ForecastOutcome.happened).length;
    final open = forecasts.length - resolved.length;
    final countries = [for (final c in p.countries) Countries.byCode(c)?.name ?? c];
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: const TagPill(icon: Icons.person_pin_circle_outlined, label: 'Lo tuyo', tone: Tone.violet),
            trailing: p.isEmpty ? null : 'Solo en tu móvil',
          ),
          const SizedBox(height: 6),
          if (p.isEmpty)
            Text(
              'Dime qué quieres vigilar y de qué depende tu día a día. Centinela pesará más lo que te toca, '
              'te avisará una vez cuando varias señales apunten a lo mismo y te dirá dónde eres más frágil. '
              'Nada de esto sale de tu móvil.',
              style: Txt.bodySoft.copyWith(fontSize: 12),
            )
          else ...[
            Text(
              [
                'Vigilas ${p.domains.isEmpty ? 'todos los ámbitos' : [for (final d in p.domains) d.label.toLowerCase()].join(', ')}',
                if (countries.isNotEmpty) 'y además ${countries.join(', ')}',
              ].join(' '),
              style: Txt.body.copyWith(fontSize: 13),
            ),
            if (risks.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Ahora en riesgo: ${[for (final r in risks.take(2)) r.point.service.label.toLowerCase()].join(' y ')}, '
                'por ${risks.first.impact.chains.firstOrNull?.origin.toLowerCase() ?? risks.first.impact.domain.label.toLowerCase()}. '
                '${risks.first.point.service.backup}',
                style: Txt.body.copyWith(fontSize: 13, color: impactTone(risks.first.impact).fg),
              ),
            ] else if (weak.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Tu punto más débil: ${weak.first.service.label.toLowerCase()}. '
                'De ahí cuelgan ${weak.first.dependents.length} ${weak.first.dependents.length == 1 ? 'cosa tuya' : 'cosas tuyas'}.',
                style: Txt.body.copyWith(fontSize: 13),
              ),
            ],
          ],
          const SizedBox(height: 8),
          Text(
            resolved.isEmpty
                ? (open == 0
                      ? 'Historial de aciertos: aún sin previsiones. Cada vez que algo sea «probable», se apunta y se juzga a los 30 días.'
                      : 'Historial de aciertos: $open ${open == 1 ? 'previsión abierta' : 'previsiones abiertas'}; se juzgan a los 30 días.')
                : 'Historial de aciertos: pasó lo previsto en $hits de ${resolved.length} (${_pct(hits / resolved.length)}).',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SoftChip(
                icon: Icons.tune_rounded,
                label: p.isEmpty ? 'Decir qué me importa' : 'Cambiar',
                onTap: () => PersonalSheet.show(context, bus, p, now),
              ),
              if (weak.isNotEmpty)
                SoftChip(icon: Icons.hub_outlined, label: 'Puntos débiles', onTap: () => TwinSheet.show(context, p, impacts)),
              SoftChip(icon: Icons.science_outlined, label: '¿Y si…?', onTap: () => WhatIfSheet.show(context, board, bus, now, home)),
              SoftChip(icon: Icons.fact_check_outlined, label: 'Aciertos', onTap: () => TrackSheet.show(context, forecasts, now())),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------- tu perfil --

class PersonalSheet extends StatefulWidget {
  const PersonalSheet({super.key, required this.bus, required this.profile, required this.now});
  final EventBus bus;
  final PersonalProfile profile;
  final DateTime Function() now;

  static Future<void> show(BuildContext context, EventBus bus, PersonalProfile p, DateTime Function() now) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Ui.bg,
        builder: (_) => PersonalSheet(bus: bus, profile: p, now: now),
      );

  @override
  State<PersonalSheet> createState() => _PersonalSheetState();
}

class _PersonalSheetState extends State<PersonalSheet> {
  late final Set<ImpactDomain> _domains = {...widget.profile.domains};
  late Set<String> _countries = {...widget.profile.countries};
  late Set<Dependency> _deps = {...widget.profile.deps};
  late bool _onlyMine = widget.profile.onlyMine;
  String _query = '';

  void _save() {
    widget.bus.publish(
      PersonalProfileChanged(
        source: 'ui',
        at: widget.now(),
        profile: widget.profile.copyWith(domains: _domains, countries: _countries, deps: _deps, onlyMine: _onlyMine),
      ),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final matches = q.length < 2
        ? const <Country>[]
        : _allCountries
              .where((c) => !_countries.contains(c.code) && (c.name.toLowerCase().contains(q) || c.english.toLowerCase().contains(q)))
              .take(6)
              .toList();
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          Text('Lo que te importa', style: Txt.headline.copyWith(fontSize: 22)),
          const SizedBox(height: 6),
          Text('Se guarda solo en este móvil. No se manda a ninguna fuente ni por la malla.', style: Txt.bodySoft.copyWith(fontSize: 12)),
          const SizedBox(height: 16),
          Text('Ámbitos que vigilas', style: Txt.caption),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final d in ImpactDomain.values)
                FilterChip(
                  avatar: Icon(domainIcon(d), size: 16),
                  label: Text(d.label),
                  selected: _domains.contains(d),
                  onSelected: (v) => setState(() => v ? _domains.add(d) : _domains.remove(d)),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text('Países que vigilas además del tuyo', style: Txt.caption),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final c in _countries)
                InputChip(
                  label: Text(Countries.byCode(c)?.name ?? c),
                  onDeleted: () => setState(() => _countries = {..._countries}..remove(c)),
                ),
            ],
          ),
          TextField(
            decoration: const InputDecoration(hintText: 'Busca un país (familia, trabajo, viajes…)', prefixIcon: Icon(Icons.search_rounded)),
            onChanged: (v) => setState(() => _query = v),
          ),
          for (final c in matches)
            ListTile(
              dense: true,
              title: Text(c.name),
              trailing: const Icon(Icons.add_rounded),
              onTap: () => setState(() {
                _countries = {..._countries, c.code};
                _query = '';
              }),
            ),
          const SizedBox(height: 16),
          Text('De qué depende tu día a día', style: Txt.caption),
          const SizedBox(height: 4),
          for (final d in Dependency.values)
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(d.label, style: Txt.body.copyWith(fontSize: 14)),
              value: _deps.contains(d),
              onChanged: (v) => setState(() => _deps = v == true ? ({..._deps, d}) : ({..._deps}..remove(d))),
            ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Avisarme solo de lo mío', style: Txt.label),
            subtitle: Text(
              'Lo de fuera que no sea crítico ni esté cerca se queda en la pestaña, sin notificación. Lo crítico avisa siempre.',
              style: Txt.bodySoft.copyWith(fontSize: 12),
            ),
            value: _onlyMine,
            onChanged: (v) => setState(() => _onlyMine = v),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _save, child: const Text('Guardar')),
        ],
      ),
    );
  }
}

// ------------------------------------------------------- puntos débiles --

/// El gemelo de tu día a día: qué servicio sostiene más cosas tuyas y qué
/// tener preparado si falla.
class TwinSheet extends StatelessWidget {
  const TwinSheet({super.key, required this.profile, this.impacts = const []});
  final PersonalProfile profile;

  /// Impacto actual en tu país: marca lo que está en riesgo ahora.
  final List<HomeImpact> impacts;

  static Future<void> show(BuildContext context, PersonalProfile p, [List<HomeImpact> impacts = const []]) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Ui.bg,
        builder: (_) => TwinSheet(profile: p, impacts: impacts),
      );

  @override
  Widget build(BuildContext context) {
    final weak = profile.weakPoints();
    final now = {for (final r in profile.atRisk(impacts)) r.point.service: r.impact};
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          Text('Tus puntos débiles', style: Txt.headline.copyWith(fontSize: 22)),
          const SizedBox(height: 6),
          Text(
            'Qué servicios sostienen más cosas de tu día a día, contando las caídas en cadena '
            '(sin luz no hay internet; sin internet no hay pagos con tarjeta).',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
          const SizedBox(height: 16),
          for (final w in weak)
            Padding(
              padding: const EdgeInsets.only(bottom: Ui.gap),
              child: SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(w.service.label, style: Txt.label.copyWith(fontSize: 15))),
                        Text(
                          '${w.dependents.length} ${w.dependents.length == 1 ? 'COSA' : 'COSAS'}',
                          style: Txt.caption.copyWith(color: (w.dependents.length >= 3 ? Tone.red : Tone.amber).fg),
                        ),
                      ],
                    ),
                    if (now[w.service] case final i?) ...[
                      const SizedBox(height: 4),
                      Text(
                        'AHORA EN RIESGO · ${i.domain.label.toUpperCase()} ${i.levelLabel.toUpperCase()}'
                        '${i.chains.firstOrNull == null ? '' : ' · ${i.chains.first.origin.toUpperCase()}'}',
                        style: Txt.caption.copyWith(color: impactTone(i).fg),
                      ),
                    ],
                    const SizedBox(height: 6),
                    for (final d in w.dependents) Text('• ${d.label}', style: Txt.body.copyWith(fontSize: 13)),
                    if (w.via.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'En cadena, a través de: ${[for (final v in w.via) v.label.toLowerCase()].join(', ')}.',
                        style: Txt.bodySoft.copyWith(fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Text('Ten preparado', style: Txt.caption),
                    const SizedBox(height: 2),
                    Text(w.service.backup, style: Txt.body.copyWith(fontSize: 13)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- ¿y si? --

class WhatIfSheet extends StatefulWidget {
  const WhatIfSheet({super.key, required this.board, required this.bus, required this.now, this.home, this.initial});
  final Blackboard board;

  /// Escenario con el que abrir (p. ej. la escalada de un país con señales).
  final WhatIfScenario? initial;
  final EventBus bus;
  final DateTime Function() now;
  final String? home;

  static Future<void> show(
    BuildContext context,
    Blackboard board,
    EventBus bus,
    DateTime Function() now,
    String? home, {
    WhatIfScenario? initial,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Ui.bg,
    builder: (_) => WhatIfSheet(board: board, bus: bus, now: now, home: home, initial: initial),
  );

  @override
  State<WhatIfSheet> createState() => _WhatIfSheetState();
}

class _WhatIfSheetState extends State<WhatIfSheet> {
  late WhatIfScenario _scenario = widget.initial ?? whatIfScenarios.first;
  late final List<WhatIfScenario> _options = [
    if (widget.initial case final i? when !whatIfScenarios.any((s) => s.id == i.id)) i,
    ...whatIfScenarios,
  ];
  double _strength = 0.7;

  static const _levels = [(0.4, 'Leve'), (0.7, 'Grave'), (1.0, 'Extremo')];

  void _run() => widget.bus.publish(WhatIfRequest(source: 'ui', at: widget.now(), scenario: _scenario, strength: _strength));

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  Widget build(BuildContext context) {
    final home = widget.home ?? 'tu país';
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      builder: (context, scroll) => ListenableBuilder(
        listenable: widget.board,
        builder: (context, _) {
          final r = widget.board.latest<WhatIfResult>();
          final mine = r != null && r.scenario.id == _scenario.id && r.strength == _strength ? r : null;
          final hit = [
            for (final i in mine?.impacts ?? const <HomeImpact>[])
              if (i.level > 0) i,
          ];
          return ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
            children: [
              Text('¿Y si…?', style: Txt.headline.copyWith(fontSize: 22)),
              const SizedBox(height: 6),
              Text(
                'Enciende a mano una causa del mapa y mira hasta dónde llega en $home, con tu perfil. '
                'Es un escenario con sus hipótesis a la vista, no una predicción.',
                style: Txt.bodySoft.copyWith(fontSize: 12),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final s in _options)
                    ChoiceChip(
                      label: Text(s.label),
                      selected: s.id == _scenario.id,
                      onSelected: (_) {
                        setState(() => _scenario = s);
                        _run();
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  for (final (v, l) in _levels)
                    ChoiceChip(
                      label: Text(l),
                      selected: _strength == v,
                      onSelected: (_) {
                        setState(() => _strength = v);
                        _run();
                      },
                    ),
                ],
              ),
              const SizedBox(height: 16),
              if (mine == null)
                Text('Calculando…', style: Txt.bodySoft)
              else if (hit.isEmpty)
                Text(
                  _scenario.node.isEmpty && (mine.impacts.isEmpty)
                      ? 'Este país no tiene un papel en el mapa de causas que llegue hasta ti (ni energía, ni rutas, ni socio comercial).'
                      : 'Con esta intensidad no llega con fuerza a ningún ámbito de tu vida.',
                  style: Txt.bodySoft,
                )
              else
                for (final i in hit)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SurfaceCard(
                      onTap: () => ImpactSheet.show(context, i, home, widget.now()),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          IconSquare(icon: domainIcon(i.domain), color: impactTone(i).bg, iconColor: impactTone(i).fg, size: 32),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(child: Text(i.domain.label, style: Txt.label.copyWith(fontSize: 14))),
                                    Text(i.levelLabel, style: Txt.caption.copyWith(color: impactTone(i).fg, letterSpacing: 0)),
                                  ],
                                ),
                                if (i.chains.firstOrNull case final c?)
                                  Text(
                                    [for (final s in c.steps) s.label].join(' → '),
                                    style: Txt.bodySoft.copyWith(fontSize: 12),
                                  ),
                                if (i.personal.isNotEmpty)
                                  Text('Te toca más: ${i.personal.join(', ').toLowerCase()}', style: Txt.bodySoft.copyWith(fontSize: 12)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

// ------------------------------------------------------------- aciertos --

class TrackSheet extends StatelessWidget {
  const TrackSheet({super.key, required this.forecasts, required this.now});
  final List<Forecast> forecasts;
  final DateTime now;

  static Future<void> show(BuildContext context, List<Forecast> f, DateTime now) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Ui.bg,
    builder: (_) => TrackSheet(forecasts: f, now: now),
  );

  @override
  Widget build(BuildContext context) {
    final stats = TrackRecord.stats(forecasts);
    final brier = TrackRecord.brier(forecasts);
    String day(DateTime t) => '${t.day}/${t.month}/${t.year}';
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          Text('Historial de aciertos', style: Txt.headline.copyWith(fontSize: 22)),
          const SizedBox(height: 6),
          Text(
            'Cada vez que Centinela dice que algo es probable, lo apunta y lo juzga a los 30 días. Pasó si apareció '
            'en ese país un acto nuevo (una evacuación, el cielo cerrado, un corte de internet, la moneda hundiéndose); '
            'si no, no pasó. Si está bien calibrado, «probable» debería cumplirse unas 7 de cada 10 veces.',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
          const SizedBox(height: 16),
          for (final s in stats)
            Text(
              s.rate == null
                  ? '${s.likelihood.label}: aún nada juzgado.'
                  : '${s.likelihood.label}: pasó en ${s.hits} de ${s.resolved} (${_pct(s.rate!)}; debería ser ~${_pct(s.expected)}).',
              style: Txt.body.copyWith(fontSize: 13),
            ),
          if (brier != null)
            Text(
              'Puntuación de Brier: ${brier.toStringAsFixed(2).replaceAll('.', ',')} (0 = perfecto; 0,25 = como tirar una moneda).',
              style: Txt.bodySoft.copyWith(fontSize: 12),
            ),
          const SizedBox(height: 16),
          if (forecasts.isEmpty) Text('Todavía no hay previsiones.', style: Txt.bodySoft),
          for (final f in forecasts)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(f.countryName, style: Txt.label)),
                        Text(
                          f.outcome.label.toUpperCase(),
                          style: Txt.caption.copyWith(
                            color: switch (f.outcome) {
                              ForecastOutcome.happened => Tone.red.fg,
                              ForecastOutcome.didNot => Tone.green.fg,
                              ForecastOutcome.open => Ui.inkSoft,
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(f.title, style: Txt.body.copyWith(fontSize: 13)),
                    Text(
                      [
                        '${f.likelihood.label} el ${day(f.at)}',
                        f.outcome == ForecastOutcome.open ? 'se juzga el ${day(f.due)}' : 'juzgada el ${day(f.due)}',
                        if (f.newActs.isNotEmpty) 'después: ${[for (final k in f.newActs) k.label.toLowerCase()].join(', ')}',
                      ].join(' · '),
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
