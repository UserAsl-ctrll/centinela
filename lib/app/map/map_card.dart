import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../screens/situation_widgets.dart' show LinkRow;
import '../screens/video_screens.dart' show videoSize;
import '../ui/components.dart';
import 'map_packs.dart';
import 'map_screen.dart';

/// La entrada al mapa: qué hay marcado y qué hay guardado.
class MapCard extends StatefulWidget {
  const MapCard({super.key, required this.board, required this.bus, required this.now, this.packs});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;
  final MapPacks? packs;

  @override
  State<MapCard> createState() => _MapCardState();
}

class _MapCardState extends State<MapCard> {
  late final MapPacks _packs = widget.packs ?? MapPacks.shared;

  @override
  void initState() {
    super.initState();
    unawaited(_packs.load());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_packs, widget.board]),
    builder: (context, _) {
      final n =
          (widget.board.latest<WaypointsChanged>()?.waypoints.length ?? 0) +
          (widget.board.latest<ZonesChanged>()?.zones.length ?? 0);
      final saved = _packs.packs;
      return SurfaceCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: LinkRow(
          icon: Icons.map_outlined,
          title: 'Mapa de tu zona',
          detail: [
            if (saved.isEmpty)
              'Foto aérea de tu zona, descargada en el móvil.'
            else
              'Sin internet: ${saved.take(2).map((p) => p.name).join(', ')}${saved.length > 2 ? ' y más' : ''} (${videoSize(_packs.bytes)}).',
            if (n == 0) 'Marca tu casa, amigos, comida, agua y zonas de peligro.' else 'Tienes $n ${n == 1 ? 'marca' : 'marcas'}.',
          ].join(' '),
          onTap: () => unawaited(MapScreen.open(context, board: widget.board, bus: widget.bus, now: widget.now)),
        ),
      );
    },
  );
}
