import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/family_plan.dart';
import '../core/module_host.dart';
import '../core/search.dart';
import 'library/library.dart';
import 'map/packs.dart';
import 'screens/family_plan_sheet.dart';
import 'screens/dashboard_screen.dart';
import 'screens/group_screen.dart';
import 'screens/map_screen.dart';
import 'screens/modules_screen.dart';
import 'screens/radar_screen.dart';
import 'screens/saber_screen.dart';
import 'screens/search_screen.dart';
import 'screens/world_screen.dart';
import 'ui/components.dart';
import 'ui/tokens.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.host,
    this.initialTab = 0,
    this.packs,
    this.books,
    this.now = DateTime.now,
  });
  final ModuleHost host;
  final int initialTab;

  /// Reloj de la interfaz (fijo en las capturas, para que salgan siempre igual).
  final DateTime Function() now;

  /// Paquetes de mapa de zona. Si no se da, se usa la carpeta de la app.
  final PackLibrary? packs;

  /// Libros de Saber (ZIM). Si no se da, se usa la carpeta de la app.
  final BookLibrary? books;

  /// [0] = Mundo (vigía mundial, la pestaña principal); [saber], la biblioteca. El resto
  /// son las secciones de Campo: todo lo de supervivencia sobre el terreno.
  static const tabs = [
    (icon: Icons.public_rounded, label: 'Mundo'),
    (icon: Icons.space_dashboard_outlined, label: 'Panel'),
    (icon: Icons.map_outlined, label: 'Mapa'),
    (icon: Icons.radar_rounded, label: 'Radar'),
    (icon: Icons.forum_outlined, label: 'Grupo'),
    (icon: Icons.account_tree_outlined, label: 'Módulos'),
    (icon: Icons.local_library_outlined, label: 'Saber'),
  ];

  /// Áreas propias, fuera de Campo: Mundo y Saber (plantas, primeros auxilios…).
  static const areas = [0, saber];
  static const saber = 6;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late int _tab = widget.initialTab;

  /// Última sección de Campo abierta: la píldora "Campo" vuelve a ella.
  late int _field = HomePage.areas.contains(widget.initialTab) ? 1 : widget.initialTab;
  late final PackLibrary _packs = widget.packs ?? PackLibrary();

  /// Vive aquí y no en Saber: una descarga sigue aunque se cambie de pestaña.
  late final BookLibrary _books = widget.books ?? BookLibrary();

  @override
  void initState() {
    super.initState();
    // Tras el primer frame, para que los diálogos de permisos puedan mostrarse.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.host.startAll();
      // El plan familiar, para que las reglas lo tengan a mano ante un SOS.
      FamilyPlanStore.load().then((p) {
        if (!p.isEmpty) widget.host.bus.publish(FamilyPlanChanged(source: 'ui', at: widget.now(), plan: p));
      });
      _packs.load(); // el Panel también los usa (hospital, farmacia… más cercanos)
      _books.load();
      // Saber a la IA: prepara la biblioteca por significado por detrás.
      SearchScreen.publishCorpus(widget.host.bus, widget.now);
    });
  }

  /// Buscar en todo Centinela (Saber, vigía, tensión, historia).
  void _search({SearchSection? section}) => SearchScreen.open(
    context,
    board: widget.host.blackboard,
    bus: widget.host.bus,
    now: widget.now,
    library: _books,
    section: section,
  );

  @override
  void dispose() {
    if (widget.packs == null) _packs.dispose();
    if (widget.books == null) _books.dispose();
    widget.host.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final host = widget.host;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Ui.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        body: Stack(
          children: [
            Positioned.fill(
              child: ListenableBuilder(
                listenable: host.blackboard,
                builder: (context, _) => switch (_tab) {
                  0 => WorldScreen(board: host.blackboard, bus: host.bus, now: widget.now),
                  1 => DashboardScreen(host: host, now: widget.now, packs: _packs),
                  2 => MapScreen(board: host.blackboard, bus: host.bus, packs: _packs, now: widget.now),
                  3 => RadarScreen(board: host.blackboard),
                  4 => GroupScreen(board: host.blackboard, bus: host.bus, now: widget.now),
                  HomePage.saber => SaberScreen(library: _books, onSearch: _search),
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
                  // En un móvil estrecho se encoge un poco antes que desbordarse.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        HomeNavBar(
                          items: HomePage.tabs,
                          index: _tab,
                          lastField: _field,
                          areas: HomePage.areas,
                          onSelect: (i) => setState(() {
                            _tab = i;
                            if (!HomePage.areas.contains(i)) _field = i;
                          }),
                        ),
                        // En Mundo y Saber la barra es corta: cabe el buscador al lado.
                        if (HomePage.areas.contains(_tab)) ...[
                          const SizedBox(width: 8),
                          _SearchButton(onTap: _search),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SearchButton extends StatelessWidget {
  const _SearchButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Buscar en Centinela',
    child: Material(
      color: Ui.palette.navBar,
      shape: const CircleBorder(),
      elevation: 0,
      child: InkWell(
        key: const Key('global-search'),
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 50,
          height: 50,
          child: Icon(Icons.search_rounded, size: 22, color: Ui.palette.navIcon),
        ),
      ),
    ),
  );
}
