import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/module_host.dart';
import '../../core/situation.dart';
import '../features.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'accuracy_screen.dart';
import 'central_card.dart';
import 'downloads_screen.dart';
import 'group_screen.dart';
import 'health_screen.dart';
import 'intel_hub.dart';
import 'intel_screen.dart' show openChannels;
import 'press_screen.dart';
import 'quick_settings_screen.dart';
import 'situation_widgets.dart';
import 'watch_imint.dart';
import 'world_screen.dart';

/// Pestaña «Más»: lo que no hace falta cada día, cada cosa en un solo sitio.
class MoreScreen extends StatelessWidget {
  const MoreScreen({
    super.key,
    required this.host,
    required this.onSearch,
    this.now = DateTime.now,
    this.group = Features.group,
  });
  final ModuleHost host;
  final VoidCallback onSearch;
  final DateTime Function() now;

  /// En pausa en la app (ver `features.dart`).
  final bool group;

  Blackboard get _board => host.blackboard;
  EventBus get _bus => host.bus;

  @override
  Widget build(BuildContext context) {
    final b = _board.latest<SituationBoard>();
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Semantics(header: true, child: Text('Más', style: Txt.headline)),
          ),
          const SizedBox(height: 14),
          CentralCard(board: _board, bus: _bus, now: now),
          _links([
            LinkRow(icon: Icons.search_rounded, title: 'Buscar en Centinela', onTap: onSearch),
            LinkRow(
              icon: Icons.tune_rounded,
              title: 'Ajustes',
              detail: 'Inteligencia, avisos, tu casa, idiomas y tema.',
              onTap: () => QuickSettingsScreen.open(context, host, now: now),
            ),
          ]),
          const SizedBox(height: 8),
          _links([
            LinkRow(
              icon: Icons.download_done_rounded,
              title: 'Sin internet',
              detail: 'Descargas: la inteligencia, libros, vídeos y mapas.',
              onTap: () => DownloadsScreen.open(context, board: _board, bus: _bus, now: now),
            ),
          ]),
          const BlockTitle('Mirar más a fondo'),
          _links([
            LinkRow(
              icon: Icons.public_rounded,
              title: 'Mundo',
              detail: 'Desastres, conflictos y lo que hay cerca de ti.',
              onTap: () => WorldScreen.open(context, board: _board, bus: _bus, now: now),
            ),
            LinkRow(
              icon: Icons.hub_outlined,
              title: 'Centro de inteligencia',
              detail: 'Casos, versiones por bloques y tu país a fondo.',
              onTap: () => IntelHubScreen.open(context, board: _board, bus: _bus, now: now),
            ),
            LinkRow(
              icon: Icons.satellite_alt_outlined,
              title: 'Satélite',
              detail: 'Fotos de sitios vigilados: qué ha cambiado.',
              onTap: () => ImintScreen.open(context, board: _board, bus: _bus, now: now),
            ),
            LinkRow(
              icon: Icons.forum_outlined,
              title: 'Canales en directo',
              detail: 'Lo que cuentan ahora los canales públicos, traducido.',
              onTap: () => openChannels(context, _board, _bus, now: now),
            ),
            LinkRow(
              icon: Icons.newspaper_rounded,
              title: 'Prensa leída',
              detail: b == null || b.read == 0 ? 'Los titulares, sin filtrar.' : '${b.read} titulares leídos, ${b.kept} pasaron el filtro.',
              onTap: () => PressScreen.open(context, board: _board, bus: _bus, now: now),
            ),
          ]),
          const BlockTitle('Sobre Centinela'),
          _links([
            LinkRow(
              icon: Icons.fact_check_outlined,
              title: '¿Acierta Centinela?',
              detail: 'Los avisos que sonaron, con sus fallos a la vista.',
              onTap: () => AccuracyScreen.open(context, board: _board, now: now),
            ),
            LinkRow(
              icon: Icons.monitor_heart_outlined,
              title: 'Salud de Centinela',
              detail: 'Qué pieza funciona y cuál no.',
              onTap: () => HealthScreen.open(context, host, now: now),
            ),
            if (group)
              LinkRow(
                icon: Icons.groups_outlined,
                title: 'Grupo',
                detail: 'Mensajes entre móviles sin cobertura.',
                onTap: () => GroupScreen.open(context, board: _board, bus: _bus, now: now),
              ),
          ]),
        ],
      ),
    );
  }

  static Widget _links(List<Widget> rows) => SurfaceCard(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: Column(children: rows),
  );
}
