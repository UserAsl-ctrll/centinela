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
import 'app/screens/accuracy_screen.dart';
import 'app/screens/cbrn_screen.dart';
import 'app/screens/day_screen.dart';
import 'app/screens/first_run_screen.dart';
import 'app/screens/forecasts_screen.dart';
import 'app/screens/health_screen.dart';
import 'app/screens/more_screen.dart';
import 'app/screens/press_screen.dart';
import 'app/screens/quick_settings_screen.dart';
import 'app/screens/situation_screen.dart';
import 'app/screens/threats_screen.dart';
import 'app/screens/today_screen.dart';
import 'core/backup.dart';
import 'core/brain.dart';
import 'core/forecast.dart';
import 'core/module_host.dart';
import 'core/news.dart';
import 'core/situation.dart';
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
      _p('SITU ${s.tier.name} ${s.domain.name} alc=${s.reach} orig=${s.origins.length} [${s.places.take(5).join(',')}] ${s.title} | ${s.evidence.take(2).map((e) => '${e.origin}:${e.title}').toList()}');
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

  await w(90);
  _p('FOTO hoy-2min');
  await w(200);
  _p('FOTO hoy-5min');
  await w(6);
  await show('primeros', () => FirstRunScreen(board: b, bus: bus, onFinish: (_) {}));
  await show('vermas', () => Scaffold(body: DayScreen(host: host)), scroll: const [900, 1800]);
  for (final (i, s) in (b.latest<SituationBoard>()?.situations ?? const <Situation>[]).take(2).indexed) {
    await show('ficha$i', () => SituationScreen(id: s.id, board: b, bus: bus), scroll: const [700, 1400, 2200, 3000]);
  }
  await show('amenazas', () => Scaffold(body: ThreatsScreen(board: b, bus: bus)), scroll: const [900]);
  for (final (i, t) in (b.latest<ThreatBoard>()?.threats ?? const <Threat>[]).take(2).indexed) {
    await show('amenaza$i', () => ThreatScreen(id: t.id, board: b, bus: bus), scroll: const [900]);
  }
  await show('pronosticos', () => ForecastsScreen(board: b, bus: bus), scroll: const [900]);
  await show('mas', () => Scaffold(body: MoreScreen(host: host, onSearch: ({section}) {})));
  await show('ajustes', () => QuickSettingsScreen(host: host), scroll: const [900]);
  await show('nuclear', () => CbrnScreen(board: b));
  await show('acierta', () => AccuracyScreen(board: b, bus: bus));
  await show('prensa', () => Scaffold(body: PressScreen(board: b, bus: bus)));
  await show('salud', () => HealthScreen(host: host), scroll: const [900]);
  unawaited(SosScreen.open(n.context, host));
  await w(10);
  _p('FOTO sos');
  await w(5);
  n.pop();
  _p('COPIA dice: ${await BackupClient.save(bus)}');
  final h = b.latest<SourceHealthReport>();
  _p('SALUD fuentes=${h?.sources.length}');
  await w(3);
  _p('FIN');
}
