import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/alert_prefs.dart';
import '../core/family_plan.dart';
import '../core/module_host.dart';
import '../core/search.dart';
import 'features.dart';
import 'library/library.dart';
import 'map/packs.dart';
import 'screens/intel_screen.dart';
import 'screens/family_plan_sheet.dart';
import 'screens/dashboard_screen.dart';
import 'screens/group_screen.dart';
import 'screens/map_screen.dart';
import 'screens/prepare_screen.dart';
import 'screens/saber_screen.dart';
import 'screens/search_screen.dart';
import 'screens/situation_screen.dart';
import 'screens/today_screen.dart';
import 'screens/world_screen.dart';
import 'tapped_notice.dart';
import 'ui/components.dart';
import 'ui/tokens.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.host,
    this.initialTab = HomeTab.today,
    this.packs,
    this.books,
    this.now = DateTime.now,
    this.tapped = TappedNotice.take,
    this.radar = Features.radar,
    this.group = Features.group,
    this.map = Features.map,
  });
  final ModuleHost host;
  final HomeTab initialTab;

  /// Radar y Grupo, en pausa hasta la siguiente fase (ver `features.dart`). Los
  /// tests y las capturas los encienden para seguir probándolos.
  final bool radar;
  final bool group;

  /// Pestaña Mapa, quitada (ver `features.dart`); las capturas la encienden.
  final bool map;

  /// La situación de la notificación tocada, si se vino de una.
  final Future<String?> Function() tapped;

  /// Reloj de la interfaz (fijo en las capturas, para que salgan siempre igual).
  final DateTime Function() now;

  /// Paquetes de mapa de zona. Si no se da, se usa la carpeta de la app.
  final PackLibrary? packs;

  /// Libros de Saber (ZIM). Si no se da, se usa la carpeta de la app.
  final BookLibrary? books;

  /// Pestañas visibles, una por pregunta: ¿tengo que hacer algo?, ¿qué pasa en el
  /// mundo?, ¿estoy preparado? y ¿cómo se hace? Los canales se abren desde Mundo; el
  /// Panel, desde Preparar; los ajustes, desde Hoy.
  List<HomeTab> get tabs => [
    for (final t in HomeTab.values)
      if (t.inBar && _enabled(t)) t,
  ];

  bool _enabled(HomeTab t) => (t != HomeTab.group || group) && (t != HomeTab.map || map);

  @override
  State<HomePage> createState() => _HomePageState();
}

/// Las pestañas de la barra, en su orden.
enum HomeTab {
  today(Icons.wb_sunny_outlined, 'Hoy'),
  world(Icons.public_rounded, 'Mundo'),
  prepare(Icons.checklist_rounded, 'Preparar'),
  map(Icons.map_outlined, 'Mapa'),
  group(Icons.forum_outlined, 'Grupo'),
  saber(Icons.local_library_outlined, 'Saber'),

  // Fuera de la barra: se abren desde Mundo y desde Preparar.
  intel(Icons.radar_rounded, 'Canales', inBar: false),
  panel(Icons.space_dashboard_outlined, 'Panel', inBar: false);

  const HomeTab(this.icon, this.label, {this.inBar = true});
  final IconData icon;
  final String label;
  final bool inBar;
}

class _HomePageState extends State<HomePage> {
  late HomeTab _tab = widget._enabled(widget.initialTab) ? widget.initialTab : HomeTab.today;
  late final PackLibrary _packs = widget.packs ?? PackLibrary();

  /// Vive aquí y no en Saber: una descarga sigue aunque se cambie de pestaña.
  late final BookLibrary _books = widget.books ?? BookLibrary();
  late final AppLifecycleListener _life;

  /// Tocar un aviso lleva a su ficha: qué pasa, en qué se basa y qué hacer.
  Future<void> _openTapped() async {
    final id = await widget.tapped();
    if (id == null || !mounted) return;
    await SituationScreen.open(context, id, board: widget.host.blackboard, bus: widget.host.bus, now: widget.now);
  }

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: _openTapped);
    // Tras el primer frame, para que los diálogos de permisos puedan mostrarse.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.host.startAll();
      _openTapped();
      // El plan familiar, para que las reglas lo tengan a mano ante un SOS.
      FamilyPlanStore.load().then((p) {
        if (!p.isEmpty) widget.host.bus.publish(FamilyPlanChanged(source: 'ui', at: widget.now(), plan: p));
      });
      // Qué capas, cuántos avisos y a qué hora el resumen.
      AlertPrefsStore.load(widget.now()).then((p) {
        if (mounted) widget.host.bus.publish(p);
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
    _life.dispose();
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
                  HomeTab.today => TodayScreen(host: host, now: widget.now),
                  HomeTab.intel => IntelScreen(board: host.blackboard, bus: host.bus, now: widget.now),
                  HomeTab.world => WorldScreen(board: host.blackboard, bus: host.bus, now: widget.now),
                  HomeTab.prepare => PrepareScreen(
                    host: host,
                    now: widget.now,
                    packs: _packs,
                    radar: widget.radar,
                    group: widget.group,
                  ),
                  HomeTab.panel => DashboardScreen(
                    host: host,
                    now: widget.now,
                    packs: _packs,
                    radar: widget.radar,
                    group: widget.group,
                  ),
                  HomeTab.map => MapScreen(board: host.blackboard, bus: host.bus, packs: _packs, now: widget.now),
                  HomeTab.group => GroupScreen(board: host.blackboard, bus: host.bus, now: widget.now),
                  HomeTab.saber => SaberScreen(library: _books, onSearch: _search),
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
                          items: [for (final t in widget.tabs) (icon: t.icon, label: t.label)],
                          index: widget.tabs.indexOf(_tab),
                          onSelect: (i) => setState(() => _tab = widget.tabs[i]),
                        ),
                        const SizedBox(width: 8),
                        _SearchButton(onTap: _search),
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
