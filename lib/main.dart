import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/backup_buttons.dart';
import 'app/first_run.dart';
import 'app/home_page.dart';
import 'app/home_slots.dart';
import 'app/imint/cloud_vision.dart';
import 'app/registry.dart';
import 'app/screens/sos_screen.dart';
import 'app/translate/translations.dart';
import 'app/ui/appearance.dart';
import 'app/ui/tokens.dart';
import 'app/vhr/detect.dart';
import 'app/vhr/open/open_vhr.dart';
import 'app/vhr/skyfi.dart';
import 'app/vhr/vhr_service.dart';
import 'app/library/downloads.dart';
import 'app/library/library.dart';
import 'app/map/map_packs.dart';
import 'app/map/map_screen.dart';
import 'app/map/map_sheets.dart';
import 'app/map/map_tiles.dart';
import 'app/sat/photo_tiles.dart';
import 'core/atlas.dart';
import 'package:flutter/gestures.dart';
import 'app/library/plant_photos.dart';
import 'app/library/saber.dart';
import 'app/screens/chat_screen.dart';
import 'app/screens/garden_screen.dart';
import 'app/screens/manual_screen.dart';
import 'app/screens/plant_screen.dart';
import 'app/screens/saber_screen.dart';
import 'app/screens/skill_screens.dart';
import 'app/screens/survival_screen.dart';
import 'app/screens/video_screens.dart';
import 'core/plants.dart';
import 'core/saber/chat.dart';
import 'core/saber/garden.dart';
import 'app/screens/accuracy_screen.dart';
import 'app/screens/cbrn_screen.dart';
import 'app/screens/day_screen.dart';
import 'app/screens/first_run_screen.dart';
import 'app/screens/forecasts_screen.dart';
import 'app/screens/health_screen.dart';
import 'app/screens/more_screen.dart';
import 'app/screens/press_screen.dart';
import 'app/screens/remedy_card.dart';
import 'app/screens/quick_settings_screen.dart';
import 'app/screens/situation_screen.dart';
import 'app/screens/threats_screen.dart';
import 'app/screens/today_screen.dart';
import 'core/backup.dart';
import 'core/brain.dart';
import 'core/events.dart';
import 'core/forecast.dart';
import 'core/module_host.dart';
import 'core/news.dart';
import 'core/situation.dart';
import 'core/translate.dart';
import 'core/watch.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await FirstRun.finish();
  final host = ModuleHost(modules: buildModules());
  Translations.attach(host.bus);
  // Segunda opinión del vigía por satélite con la IA en la nube del usuario.
  CloudVisionService().attach(host.bus);
  // Recuadros propuestos en las imágenes de alta resolución, con la misma clave.
  VhrDetectService().attach(host.bus);
  // Centro de alta resolución: catálogo (gratis primero), pedidos con tope,
  // imágenes y análisis. SkyFi (de pago) solo con la clave del usuario.
  VhrService(sources: [OpenVhr(), SkyfiSource()]).attach(host.bus);
  _diag(host);
  final appearance = Appearance()..load();
  runApp(CentinelaApp(host: host, appearance: appearance));
  unawaited(_walk(host));
  // Tras reiniciar el móvil no hay pantalla que ponga en marcha los módulos: se
  // hace aquí. Con la app abierta ya lo hizo la pantalla y esto no hace nada.
  // Recién instalada, espera a los primeros pasos (los permisos, con su motivo).
  Timer(const Duration(seconds: 5), () {
    if (!FirstRun.waiting) unawaited(host.startAll());
  });
}

class CentinelaApp extends StatelessWidget {
  const CentinelaApp({super.key, required this.host, required this.appearance});
  final ModuleHost host;
  final Appearance appearance;

  @override
  Widget build(BuildContext context) {
    return AppearanceScope(
      appearance: appearance,
      builder: (context) => MaterialApp(
        title: 'Centinela',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: HomePage(
          host: host,
          slots: HomeSlots(
            sos: (context) => SosScreen.open(context, host),
            saveContact: (contact) => SosScreen.saveFirst(host, contact),
            saveBackup: (_) => BackupButtons.save(host.bus),
            restoreBackup: (context) => BackupButtons.restore(context, host.bus),
          ),
        ),
      ),
    );
  }
}

void _p(String s) {
  // ignore: avoid_print
  print('DIAG $s'.replaceAll('\n', ' '));
}

void _diag(ModuleHost host) {
  final t0 = DateTime.now();
  var last = t0;
  Timer.periodic(const Duration(seconds: 1), (_) {
    final n = DateTime.now();
    final lag = n.difference(last).inMilliseconds - 1000;
    last = n;
    if (lag > 700) _p('bloqueo ${lag}ms a los ${n.difference(t0).inSeconds}s');
  });
  host.bus.on<AlertDelivery>().listen((d) => _p('ENTREGA suena=${d.sound} ${d.tier.name}/${d.kind.name} cola=${d.queued} | ${d.title} | ${d.why.lastOrNull}'));
  host.bus.on<SituationAnalysis>().listen((a) => _p('ANALISIS ia=${a.byAi} ${a.situationId} que=${a.what} | acuerdo=${[for (final f in a.agreed) '${f.standing.name}:${f.text}']} | disputa=${[for (final f in a.disputed) '${f.standing.name}:${f.text}']} | versiones=${[for (final v in a.versions) '${v.side}: ${v.says} / gana ${v.interest}']} | sigue=${a.next}'));
  host.bus.on<BackupState>().listen((b) => _p('COPIA ${b.phase.name} ${b.line} oferta=${b.offer} ${b.lastName}'));
  Timer.periodic(const Duration(seconds: 30), (_) {
    final b = host.blackboard;
    final sb = b.latest<SituationBoard>();
    _p('SIT abiertas=${sb?.situations.length} debiles=${sb?.weak.length} leidos=${sb?.read} pasan=${sb?.kept} ciegas=${b.latest<CoverageBoard>()?.line} pron=${b.latest<ForecastBook>()?.all.length} cerebro=${b.latest<BrainState>()?.phase.name}:${b.latest<BrainState>()?.line} noticias=${b.latest<NewsBoard>()?.stories.length}');
    final d = b.latest<DayDigest>();
    if (d != null) _p('DIA ia=${d.byAi} ${d.line} || ${[for (final x in d.happened) '${x.text} -> ${x.effect}']} || ${[for (final x in d.advice) '${x.urgency.name}: ${x.text}']}');
    for (final t in (b.latest<ThreatBoard>()?.threats ?? const <Threat>[]).take(12)) {
      _p('AMENAZA ${t.stage.name} g${t.severity} alc=${t.reach} p=${t.outlook?.p.toStringAsFixed(2)} ${t.title} | ${t.weakness} | ${t.why.take(2).toList()} | ${[for (final a in t.advice) a.text]}');
    }
    for (final s in sb?.situations ?? const <Situation>[]) {
      _p('SITU ${s.tier.name} ${s.domain.name} alc=${s.reach} orig=${s.origins.length} [${s.places.take(5).join(',')}] ${s.title} | HA PASADO ${s.events.map((e) => '${e.origins}x ${e.title}').toList()} | haz=${s.actions}');
    }
  });
}

Future<void> _walk(ModuleHost host) async {
  Future<void> w(int s) => Future<void>.delayed(Duration(seconds: s));
  FlutterError.onError = (e) => _p('ERRORUI ${e.exceptionAsString()} ${e.context}');
  final sp = await SharedPreferences.getInstance();
  if (sp.getBool('emu') ?? false) {
    _p('SEGUNDA VEZ: sin recorrido');
    return;
  }
  await sp.setBool('emu', true);
  await w(25);
  _p('FOTO hoy-20s');
  NavigatorState? nav;
  void find(Element e) {
    if (nav != null) return;
    if (e is StatefulElement && e.state is NavigatorState) {
      nav = e.state as NavigatorState;
      return;
    }
    e.visitChildren(find);
  }

  WidgetsBinding.instance.rootElement!.visitChildren(find);
  final n = nav!;
  final b = host.blackboard;
  final bus = host.bus;
  const now = DateTime.now;
  Future<void> show(String name, Widget Function() page, {int wait = 12, List<double> scroll = const []}) async {
    try {
      unawaited(n.push(MaterialPageRoute<void>(builder: (_) => page())));
      await w(wait);
      _p('FOTO $name');
      await w(5);
      var k = 0;
      for (final y in scroll) {
        ScrollableState? sc;
        void f(Element e) {
          if (e is StatefulElement && e.state is ScrollableState && (e.state as ScrollableState).position.axis == Axis.vertical) sc = e.state as ScrollableState;
          e.visitChildren(f);
        }

        WidgetsBinding.instance.rootElement!.visitChildren(f);
        final pos = sc?.position;
        if (pos == null) break;
        pos.jumpTo(y > pos.maxScrollExtent ? pos.maxScrollExtent : y);
        await w(6);
        _p('FOTO $name-${++k}');
        await w(5);
      }
      n.pop();
      await w(1);
    } catch (e) {
      _p('ERRORUI $name $e');
    }
  }

  Offset? spot(String what) {
    Offset? at;
    void f(Element e) {
      final w = e.widget;
      if ((w is Text && w.data == what) || (w is Tooltip && w.message == what)) {
        final b = e.renderObject;
        if (b is RenderBox && b.hasSize) at = b.localToGlobal(b.size.center(Offset.zero));
      }
      e.visitChildren(f);
    }

    WidgetsBinding.instance.rootElement!.visitChildren(f);
    return at;
  }

  var pointer = 900;
  Future<void> tapAt(Offset o) async {
    pointer++;
    GestureBinding.instance.handlePointerEvent(PointerDownEvent(pointer: pointer, position: o));
    await Future<void>.delayed(const Duration(milliseconds: 60));
    GestureBinding.instance.handlePointerEvent(PointerUpEvent(pointer: pointer, position: o));
    await Future<void>.delayed(const Duration(milliseconds: 700));
  }

  Future<void> tap(String what) async {
    final o = spot(what);
    _p('TOCO $what $o');
    if (o != null) await tapAt(o);
  }

  const bru = GeoPoint(50.8385, 4.3630), nam = GeoPoint(50.4650, 4.8650);
  final at0 = DateTime.now();
  void mark(WaypointKind k, String n, double la, double lo, [String note = '']) =>
      bus.publish(MarkWaypoint(source: 'ui', at: at0, kind: k, name: n, point: GeoPoint(la, lo), id: n, note: note));
  mark(WaypointKind.home, 'Casa', 50.8392, 4.3622);
  mark(WaypointKind.friend, 'Ana', 50.8377, 4.3645, 'Tercero B. Tiene llave.');
  mark(WaypointKind.meeting, 'La plaza', 50.8399, 4.3642);
  bus.publish(SaveZone(source: 'ui', at: at0, zone: MapZone(id: 'z1', kind: WaypointKind.danger, name: 'Zona a evitar', at: at0, ring: const [GeoPoint(50.8384, 4.3609), GeoPoint(50.8390, 4.3625), GeoPoint(50.8379, 4.3634), GeoPoint(50.8374, 4.3617)])));
  final nw = n;
  Widget map(GeoPoint p, double z) => MapScreen(board: b, bus: bus, start: (p, z));
  await show('mapa-bruselas', () => map(bru, 17.2), wait: 25);
  await show('mapa-cerca', () => map(bru, 19.2), wait: 20);
  await show('mapa-lejos', () => map(bru, 10), wait: 15);
  await show('mapa-frontera', () => map(const GeoPoint(50.7270, 4.3990), 14.2), wait: 30);
  await show('mapa-namur', () => map(nam, 17.5), wait: 25);
  for (final (n, p) in const [('lu', GeoPoint(49.611, 6.131)), ('aquisgran', GeoPoint(50.776, 6.084)), ('madrid', GeoPoint(40.417, -3.703)), ('roma', GeoPoint(41.9, 12.5))]) {
    await show('mapa-$n', () => map(p, 16.5), wait: 18);
  }

  Future<void> foto(String n) async {
    await w(3);
    _p('FOTO $n');
    await w(5);
  }

  unawaited(nw.push(MaterialPageRoute<void>(builder: (_) => map(bru, 17.2))));
  await w(15);
  await tapAt(const Offset(206, 330));
  await foto('ui-tocado');
  await tap('Cerrar');
  await tap('Sitios');
  await foto('ui-sitios');
  await tap('Lo más cerca');
  await w(4);
  await foto('ui-cerca');
  await tapAt(const Offset(200, 60));
  await tap('Marcar');
  await foto('ui-marcar');
  await tap('Una zona');
  for (final o in const [Offset(80, 220), Offset(300, 200), Offset(330, 420), Offset(120, 440)]) {
    await tapAt(o);
  }
  await foto('ui-zona');
  await tap('Siguiente');
  await w(2);
  await foto('ui-guardar');
  await tapAt(const Offset(200, 60));
  await tap('Cancelar');
  await tap('Mapas en el móvil');
  await w(2);
  await tap('Descargar una zona');
  await w(10);
  await foto('ui-descargar');
  await tap('Cancelar');
  await tap('Qué se ve');
  await foto('ui-capas');
  nw.popUntil((r) => r.isFirst);

  final book = await AerialAsset.load();
  await StreetTiles.resolve(MapCache.shared);
  final plan = MapPlan(book, GeoBox.around(nam, 2000), MapDetail.max, streets: StreetTiles.source);
  final t0 = DateTime.now();
  final dl = MapPacks.shared.download(plan, name: 'Namur');
  await w(6);
  unawaited(nw.push(MaterialPageRoute<void>(builder: (_) => map(nam, 15.5))));
  await foto('ui-bajando');
  nw.popUntil((r) => r.isFirst);
  await dl.timeout(const Duration(minutes: 8), onTimeout: () => MapPacks.shared.job?.stop());
  final pk = MapPacks.shared.packs.first;
  _p('PAQUETE ${pk.done}/${pk.total} ${pk.bytes} estimado=${plan.bytes} en ${DateTime.now().difference(t0).inSeconds}s problema=${MapPacks.shared.last?.problem} fallos=${MapPacks.shared.last?.failed}');
  // Sin red de verdad: ni caché ni servidor, solo lo descargado.
  await MapCache.shared.clear();
  MapCache.shared.fetch = (_) async => throw const TileError('sin red');
  await show('mapa-sin-red', () => map(nam, 18), wait: 15);
  final near = await nearestPlaces(StreetTiles(), nam);
  _p('CERCA ${near.length} ${[for (final p in near.take(8)) '${p.what}:${p.name}']}');
  await show('supervivencia', () => Scaffold(body: SurvivalScreen(host: host, library: BookLibrary(), onSearch: ({section}) {})), scroll: const [300]);
  _p('FIN');
}
