import 'package:material_ui/material_ui.dart';

import '../../core/imagery.dart';
import '../../core/warning.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'satellite_sheet.dart';
import 'world_home.dart' show openSource;

Tone warningTone(WarningLevel l) => switch (l) {
  WarningLevel.alert => Tone.red,
  WarningLevel.convergence => Tone.red,
  WarningLevel.attention => Tone.amber,
  WarningLevel.watch => Tone.blue,
  WarningLevel.quiet => Tone.green,
};

/// Las diez dimensiones de un país, de un vistazo: encendidas o no.
class WarningStrip extends StatelessWidget {
  const WarningStrip({super.key, required this.country, this.big = false});
  final WarningCountry country;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final on = country.dims;
    final tone = warningTone(country.level);
    return Row(
      children: [
        for (final d in WarningDim.values)
          Expanded(
            child: Tooltip(
              message: d.label,
              child: Container(
                height: big ? 10 : 6,
                margin: const EdgeInsets.only(right: 3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(3),
                  color: on.contains(d) ? (d.act ? tone.fg : tone.fg.withValues(alpha: 0.55)) : Ui.line,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Tarjeta del mundo: los países donde más dimensiones convergen.
class WarningCard extends StatelessWidget {
  const WarningCard({super.key, required this.board, required this.now});
  final WarningBoard board;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final top = board.countries.where((c) => c.level.index >= WarningLevel.attention.index).take(4).toList();
    final first = top.firstOrNull ?? board.countries.firstOrNull;
    final tone = warningTone(first?.level ?? WarningLevel.quiet);
    return SurfaceCard(
      onTap: () => WarningSheet.show(context, board, now),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: TagPill(icon: Icons.radar_outlined, label: 'Señales previas a una guerra', tone: tone),
            trailing: (first?.level ?? WarningLevel.quiet).label.toUpperCase(),
          ),
          const SizedBox(height: 8),
          Text(
            top.isEmpty
                ? 'Ningún país con varias dimensiones encendidas a la vez.'
                : 'Donde más dimensiones se encienden a la vez',
            style: Txt.label.copyWith(fontSize: 15),
          ),
          const SizedBox(height: 10),
          for (final c in top) ...[
            Row(
              children: [
                Expanded(child: Text(c.name, style: Txt.body.copyWith(fontSize: 13))),
                Text(
                  '${c.dims.length}/10${c.views == null ? '' : ' · VIEWS ${(c.views!.probability * 100).round()} %'}',
                  style: Txt.caption.copyWith(fontSize: 11),
                ),
              ],
            ),
            const SizedBox(height: 4),
            WarningStrip(country: c),
            const SizedBox(height: 10),
          ],
          Text(
            'Una señal sola no dice nada; avisa la convergencia. Probabilidad, no certeza.',
            style: Txt.bodySoft.copyWith(fontSize: 11),
          ),
          const SizedBox(height: 6),
          Text('Ver las diez dimensiones', style: Txt.label.copyWith(fontSize: 12, color: Tone.blue.fg)),
        ],
      ),
    );
  }
}

class WarningSheet extends StatelessWidget {
  const WarningSheet({super.key, required this.board, required this.now});
  final WarningBoard board;
  final DateTime now;

  static Future<void> show(BuildContext context, WarningBoard board, DateTime now) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Ui.bg,
    builder: (_) => WarningSheet(board: board, now: now),
  );

  Widget _section(String title) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Text(title, style: Txt.caption),
  );

  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.92,
    builder: (context, scroll) => ListView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      children: [
        Text('Señales previas a una guerra', style: Txt.headline.copyWith(fontSize: 22)),
        const SizedBox(height: 6),
        Text(
          'Como un centro de alerta temprana: diez dimensiones por país (diplomacia, economía, militar, sociedad, '
          'propaganda, leyes, logística, alianzas, crisis interna y estructura). Cuenta la convergencia: '
          'tres o más a la vez, con algún hecho, es «convergencia»; cinco con dos hechos, «alerta». '
          'Lo que se hace pesa más que lo que se dice. Al lado, la segunda opinión de VIEWS (Uppsala y PRIO), '
          'un modelo publicado y medido.',
          style: Txt.bodySoft.copyWith(fontSize: 12),
        ),
        _section('PAÍSES'),
        if (board.countries.isEmpty) Text('Aún sin datos de esta vuelta.', style: Txt.bodySoft),
        for (final c in board.countries.take(15)) _CountryBlock(country: c, now: now),
        _section('LO QUE CENTINELA NO PUEDE VER'),
        for (final b in WarningBoard.blindSpots)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('• $b', style: Txt.body.copyWith(fontSize: 12)),
          ),
        _section('FUENTES'),
        Text(
          'Hechos del vigía (embajadas, espacio aéreo, aviones militares, monedas, cortes de internet, barcos), '
          'prensa mundial por dimensión frente a lo normal de cada país (GDELT), desgaste largo (FMI y Banco Mundial) '
          'y VIEWS${board.viewsRun == null ? '' : ' (edición ${board.viewsRun})'}, CC BY-SA 4.0.',
          style: Txt.bodySoft.copyWith(fontSize: 12),
        ),
      ],
    ),
  );
}

class _CountryBlock extends StatelessWidget {
  const _CountryBlock({required this.country, required this.now});
  final WarningCountry country;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = country;
    final tone = warningTone(c.level);
    final sync = c.synchrony(now);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(c.name, style: Txt.label.copyWith(fontSize: 16))),
                TagPill(icon: Icons.radar_outlined, label: c.level.label, tone: tone),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${c.dims.length} de 10 dimensiones · ${c.acts} con hechos'
              '${sync > 0 ? ' · $sync encendidas en el último mes' : ''}',
              style: Txt.bodySoft.copyWith(fontSize: 12),
            ),
            const SizedBox(height: 8),
            WarningStrip(country: c, big: true),
            if (c.views case final v?) ...[
              const SizedBox(height: 8),
              Text(
                'VIEWS: ${(v.probability * 100).round()} % de conflicto armado el próximo mes'
                ' (~${v.fatalities.round()} muertes previstas).',
                style: Txt.body.copyWith(fontSize: 12),
              ),
            ],
            if (Capitals.all[c.code] case (final city, final lat, final lon)) ...[
              const SizedBox(height: 4),
              SatelliteButton(name: city, lat: lat, lon: lon, event: now, now: now),
            ],
            if (c.disagreement case final d?) ...[
              const SizedBox(height: 4),
              Text(d, style: Txt.body.copyWith(fontSize: 12, color: Tone.amber.fg)),
            ],
            const SizedBox(height: 8),
            for (final d in WarningDim.values)
              if (c.indicators.where((i) => i.dim == d).toList() case final list when list.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 2),
                  child: Text('${d.label.toUpperCase()}${d.act ? ' · HECHO' : ''}', style: Txt.caption.copyWith(fontSize: 10)),
                ),
                for (final i in list.take(3))
                  InkWell(
                    onTap: i.url == null ? null : () => openSource(i.url!),
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(
                        '${i.strong ? '▲ ' : '• '}${i.label}${i.detail == null || i.detail!.isEmpty ? '' : ' — ${i.detail}'}',
                        style: Txt.body.copyWith(fontSize: 12),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
              ],
          ],
        ),
      ),
    );
  }
}
