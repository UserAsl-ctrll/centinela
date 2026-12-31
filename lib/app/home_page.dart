import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/alert_prefs.dart';
import '../core/brain.dart';
import '../core/central.dart';
import '../core/depot.dart';
import '../core/events.dart';
import '../core/family_plan.dart';
import '../core/module_host.dart';
import '../core/search.dart';
import 'features.dart';
import 'first_run.dart';
import 'home_slots.dart';
import 'library/library.dart';
import 'screens/emergency_card.dart';
import 'screens/family_plan_sheet.dart';
import 'screens/first_run_screen.dart';
import 'screens/more_screen.dart';
import 'screens/search_screen.dart';
import 'screens/situation_screen.dart';
import 'screens/survival_screen.dart';
import 'screens/threats_screen.dart';
import 'screens/today_screen.dart';
import 'tapped_notice.dart';
import 'ui/components.dart';
import 'ui/tokens.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.host,
    this.initialTab = HomeTab.today,
    this.slots = const HomeSlots(),
    this.books,
    this.now = DateTime.now,
    this.tapped = TappedNotice.take,
    this.firstRun = FirstRun.check,
    this.permissions = const Permissions(),
    this.radar = Features.radar,
    this.group = Features.group,
  });
  final ModuleHost host;
  final HomeTab initialTab;

  /// Lo que ponen otras partes: emergencia, contactos y copia de seguridad.
  final HomeSlots slots;

  /// Radar y Grupo, en pausa hasta la siguiente fase (ver `features.dart`). Los
  /// tests y las capturas los encienden para seguir probándolos.
  final bool radar;
  final bool group;

  /// La situación de la notificación tocada, si se vino de una.
  final Future<String?> Function() tapped;

  /// Si toca enseñar los primeros pasos.
  final Future<FirstRunState> Function() firstRun;
  final Permissions permissions;

  /// Reloj de la interfaz (fijo en las capturas, para que salgan siempre igual).
  final DateTime Function() now;

  /// Libros de la biblioteca (ZIM). Si no se da, se usa la carpeta de la app.
  final BookLibrary? books;

  @override
  State<HomePage> createState() => _HomePageState();
}

/// Las pestañas, en su orden: cómo está el día, qué puede ir a peor, cómo se
/// sale de esta, y todo lo demás.
enum HomeTab {
  today(Icons.wb_sunny_outlined, 'Hoy'),
  threats(Icons.warning_amber_rounded, 'Amenazas'),
  survival(Icons.local_fire_department_outlined, 'Supervivencia'),
  more(Icons.menu_rounded, 'Más');

  const HomeTab(this.icon, this.label);
  final IconData icon;
  final String label;
}

class _HomePageState extends State<HomePage> {
  late HomeTab _tab = widget.initialTab;

  late final BookLibrary _books = widget.books ?? BookLibrary.shared;
  late final AppLifecycleListener _life;
  FirstRunState _first = FirstRunState.done;

  /// Tocar un aviso lleva a su ficha: qué pasa, en qué se basa y qué hacer.
  Future<void> _openTapped() async {
    final id = await widget.tapped();
    if (id == null || !mounted) return;
    await SituationScreen.open(context, id, board: widget.host.blackboard, bus: widget.host.bus, now: widget.now);
  }

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onResume: () {
        Depot.shared.kick();
        widget.host.bus.publish(CentralRefresh(source: 'ui', at: DateTime.now()));
        unawaited(_openTapped());
      },
    );
    // Tras el primer frame, para que los diálogos de permisos puedan mostrarse.
    WidgetsBinding.instance.addPostFrameCallback((_) => _begin());
  }

  Future<void> _begin() async {
    final first = await widget.firstRun();
    if (!mounted) return;
    if (first != FirstRunState.done) setState(() => _first = first);
    if (first == FirstRunState.fresh) {
      FirstRun.waiting = true; // los permisos se piden allí, con su motivo
    } else {
      widget.host.startAll();
    }
    _openTapped();
    // El plan familiar, para que las reglas lo tengan a mano ante un SOS.
    FamilyPlanStore.load().then((p) {
      if (!p.isEmpty) widget.host.bus.publish(FamilyPlanChanged(source: 'ui', at: widget.now(), plan: p));
    });
    // Qué capas, cuántos avisos y a qué hora el resumen.
    AlertPrefsStore.load(widget.now()).then((p) {
      if (mounted) widget.host.bus.publish(p);
    });
    _books.load();
    // Los libros y las fichas a la IA: los prepara por significado por detrás.
    SearchScreen.publishCorpus(widget.host.bus, widget.now);
  }

  Future<void> _finishFirstRun(FirstRunChoice choice) async {
    setState(() => _first = FirstRunState.done);
    await FirstRun.finish();
    // La orden de activar va después de arrancar: antes no la oiría nadie.
    await widget.host.startAll();
    if (choice.activate) widget.host.bus.publish(BrainActivate(source: 'ui', at: widget.now()));
    if (choice.contact case final c?) await _saveContact(c);
  }

  /// Si aún no hay quien guarde los contactos de emergencia, va al plan
  /// familiar: lo escrito no se pierde.
  Future<void> _saveContact(SosContact c) async {
    if (widget.slots.saveContact case final save?) {
      try {
        return await save(c);
      } on Exception {
        // El botón de emergencia no ha podido guardarlo: que no se pierda.
      }
    }
    final plan = await FamilyPlanStore.load();
    final before = plan.outsideContact.trim();
    final next = plan.copyWith(outsideContact: '${before.isEmpty ? '' : '$before, '}${c.name} ${c.phone}');
    await FamilyPlanStore.save(next);
    widget.host.bus.publish(FamilyPlanChanged(source: 'ui', at: widget.now(), plan: next));
  }

  /// Emergencia: la pantalla de quien la ponga; si falta, a quién llamar aquí.
  /// Abrirla no llama ni avisa a nadie.
  void _sos() {
    if (widget.slots.sos case final open?) {
      open(context);
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 20),
        child: EmergencyCard(info: widget.host.blackboard.latest<EmergencyInfo>()),
      ),
    );
  }

  /// Buscar en todo Centinela.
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
    widget.host.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: Ui.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
    child: _first == FirstRunState.done ? _tabs(context) : _firstRun(),
  );

  Widget _firstRun() {
    final host = widget.host;
    return ListenableBuilder(
      listenable: host.blackboard,
      builder: (_, _) => FirstRunScreen(
        board: host.blackboard,
        bus: host.bus,
        now: widget.now,
        permissions: widget.permissions,
        onFinish: _finishFirstRun,
      ),
    );
  }

  Widget _tabs(BuildContext context) {
    final host = widget.host;
    return Scaffold(
      body: ListenableBuilder(
        listenable: host.blackboard,
        builder: (context, _) => switch (_tab) {
          HomeTab.today => TodayScreen(host: host, now: widget.now, restore: widget.slots.restoreBackup),
          HomeTab.threats => ThreatsScreen(board: host.blackboard, bus: host.bus, now: widget.now, slots: widget.slots),
          HomeTab.survival => SurvivalScreen(
            host: host,
            library: _books,
            onSearch: _search,
            now: widget.now,
            radar: widget.radar,
            group: widget.group,
          ),
          HomeTab.more => MoreScreen(host: host, onSearch: _search, now: widget.now, group: widget.group),
        },
      ),
      // Con el teclado abierto se quita, para no tapar lo que se escribe.
      bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
          ? null
          : HomeNavBar(
              items: [for (final t in HomeTab.values) (icon: t.icon, label: t.label)],
              index: _tab.index,
              onSelect: (i) => setState(() => _tab = HomeTab.values[i]),
              trailing: SosButton(onTap: _sos),
            ),
    );
  }
}
