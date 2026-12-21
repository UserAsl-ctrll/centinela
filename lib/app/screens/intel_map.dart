import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/events.dart';
import '../../core/imagery.dart';
import '../../core/warning.dart';
import '../../core/watch_east.dart';
import '../../core/watch_sweep.dart';
import '../map/tile_map.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'world_map_screen.dart';

/// Lo que el centro vigila, como marcas en "Ver el mundo": sucesos con
/// lugar, incidentes del Flanco Este, picos del barrido mundial y países del
/// tablero de guerra (estos tres, en su capital: es una posición aproximada).
List<MapMarker> intelMarkers(Blackboard board, DateTime now) {
  final out = <MapMarker>[];
  final seen = <String>{};
  void at(String cc, String label, Color color) {
    final c = Capitals.all[cc];
    if (c == null || !seen.add('$cc|$label')) return;
    out.add(MapMarker(lat: c.$2, lon: c.$3, label: '${c.$1}: $label', color: color));
  }

  for (final i in board.latest<WorldSnapshot>()?.items ?? const <WorldItem>[]) {
    if (i.point case final p?) {
      out.add(
        MapMarker(
          lat: p.lat,
          lon: p.lon,
          label: i.title,
          color: i.level.index >= WorldLevel.high.index ? Tone.red.fg : Tone.amber.fg,
        ),
      );
    }
  }
  final week = now.subtract(const Duration(days: 7));
  for (final e in board.latest<EastFlankBoard>()?.incidents ?? const <EastIncident>[]) {
    if (e.at.isAfter(week)) at(e.country, '${e.dim.label} · ${e.title}', Tone.red.fg);
  }
  for (final a in board.latest<GlobalSweep>()?.anomalies ?? const <SweepAnomaly>[]) {
    at(a.country, '${a.kind.label} (z ${a.z.toStringAsFixed(1)})', Tone.amber.fg);
  }
  for (final c in board.latest<WarningBoard>()?.countries ?? const <WarningCountry>[]) {
    if (c.level.index >= WarningLevel.convergence.index) at(c.code, 'señales previas a una guerra: ${c.level.label}', Tone.red.fg);
  }
  return out;
}

/// Abre "Ver el mundo" con lo vigilado y tu posición, si la hay.
Future<void> openWorldMap(BuildContext context, Blackboard board, DateTime now) {
  final fix = board.latest<LocationFix>();
  return WorldMapScreen.open(
    context,
    now: now,
    markers: intelMarkers(board, now),
    here: fix == null ? null : (fix.point.lat, fix.point.lon),
    lat: fix?.point.lat ?? 50.85,
    lon: fix?.point.lon ?? 4.35,
  );
}

/// Tarjeta de entrada a "Ver el mundo".
class WorldMapEntry extends StatelessWidget {
  const WorldMapEntry({super.key, required this.board, required this.now});
  final Blackboard board;
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) => SurfaceCard(
    onTap: () => openWorldMap(context, board, now()),
    child: Row(
      children: [
        Icon(Icons.satellite_alt_rounded, color: Tone.blue.fg),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Ver el mundo desde el satélite', style: Txt.title),
              const SizedBox(height: 2),
              Text(
                'Cualquier lugar, sin nubes a 10 m, con lo que vigila Centinela encima. '
                'Mantén pulsado un punto para ver qué ha cambiado.',
                style: Txt.bodySoft.copyWith(fontSize: 12),
              ),
            ],
          ),
        ),
        Icon(Icons.chevron_right_rounded, color: Ui.inkSoft),
      ],
    ),
  );
}
