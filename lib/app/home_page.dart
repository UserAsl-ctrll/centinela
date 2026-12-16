import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/module_host.dart';
import 'screens/dashboard_screen.dart';
import 'screens/group_screen.dart';
import 'screens/map_screen.dart';
import 'screens/modules_screen.dart';
import 'screens/radar_screen.dart';
import 'ui/components.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.host, this.initialTab = 0});
  final ModuleHost host;
  final int initialTab;

  static const tabs = [
    (icon: Icons.space_dashboard_outlined, label: 'Panel'),
    (icon: Icons.map_outlined, label: 'Mapa'),
    (icon: Icons.radar_rounded, label: 'Radar'),
    (icon: Icons.forum_outlined, label: 'Grupo'),
    (icon: Icons.account_tree_outlined, label: 'Módulos'),
  ];

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late int _tab = widget.initialTab;

  @override
  void initState() {
    super.initState();
    // Tras el primer frame, para que los diálogos de permisos puedan mostrarse.
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.host.startAll());
  }

  @override
  void dispose() {
    widget.host.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final host = widget.host;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        body: Stack(
          children: [
            Positioned.fill(
              child: ListenableBuilder(
                listenable: host.blackboard,
                builder: (context, _) => switch (_tab) {
                  0 => DashboardScreen(host: host),
                  1 => MapScreen(board: host.blackboard, bus: host.bus),
                  2 => RadarScreen(board: host.blackboard),
                  3 => GroupScreen(board: host.blackboard, bus: host.bus),
                  _ => ModulesScreen(host: host),
                },
              ),
            ),
            // La barra se oculta con el teclado abierto para no tapar el campo.
            if (MediaQuery.viewInsetsOf(context).bottom == 0)
              Positioned(
                left: 0,
                right: 0,
                bottom: 16 + MediaQuery.paddingOf(context).bottom,
                child: Center(
                  child: FloatingNavBar(items: HomePage.tabs, index: _tab, onSelect: (i) => setState(() => _tab = i)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
