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

  final t0 = DateTime.now();
  final src = await ChatSources.load();
  _p('GUIAS ${DateTime.now().difference(t0).inMilliseconds} ms, ${src.plants?.plants.length} plantas');
  final full = await src.full;
  _p('INDICE ${DateTime.now().difference(t0).inMilliseconds} ms, ${full.docs.length} trozos');
  for (final q in ['¿Cómo hago fuego con lluvia?', '¿cómo se construye una balsa?', 'receta de tiramisú', 'me duelen las muelas']) {
    final t1 = DateTime.now();
    final a = SkillAnswer.of(full, q);
    _p('PREGUNTA $q ${DateTime.now().difference(t1).inMilliseconds} ms → ${a.lead?.title} | ${[for (final d in a.rest) d.title]}');
  }
  final lib = BookLibrary();
  await show('supervivencia', () => Scaffold(body: SurvivalScreen(host: host, library: lib, onSearch: ({section}) {})), scroll: const [700, 1400]);
  await show('charla', () => ChatScreen(board: b, bus: bus, library: lib, initial: '¿Cómo limpio una herida?'), scroll: const [700]);
  await show('charla-nada', () => ChatScreen(board: b, bus: bus, library: lib, initial: 'receta de tiramisú'));
  await show('charla-urgente', () => ChatScreen(board: b, bus: bus, library: lib, initial: 'mi padre no respira'), scroll: const [700]);
  final g = await SaberAssets.guides();
  await show('guia', () => SkillGuideScreen(guide: g['salud_hemorragia']!, book: g), scroll: const [700, 1500]);
  await show('manual', () => const ManualScreen(id: 'kephart', page: 212), scroll: const [1500]);
  final vids = await SaberAssets.videos();
  await show('videos', () => VideosScreen(videos: vids, topics: g.topics), scroll: const [900]);
  await show('huerto', () => FutureBuilder<GardenBook>(future: SaberAssets.garden(), builder: (_, s) => s.data == null ? const SizedBox() : GardenScreen(garden: s.data!, guides: g)), scroll: const [700, 1500]);
  await show('plantas', () => Scaffold(body: SaberScreen(library: lib)), scroll: const [600, 6000]);
  for (final n0 in ['Convallaria majalis', 'Heracleum mantegazzianum']) {
    final p = src.plants!.plants.firstWhere((p) => p.shortScientific == n0);
    await show('planta-${n0.split(' ').first.toLowerCase()}', () => PlantScreen(plant: p, photos: PlantPhotos.of(lib)), scroll: const [700]);
  }
  for (final id in ['torniquete-sof', 'espejo-senales', 'ak-fnh-01285-4']) {
    final v = vids.firstWhere((v) => v.id == id);
    final t2 = DateTime.now();
    final it = OfflineItem(name: '$id.${v.url.path.split('.').last}', url: v.url, sha256: v.sha256, bytes: v.bytes);
    await OfflineShelf.shared.load();
    await OfflineShelf.shared.fetch(it).timeout(const Duration(minutes: 4), onTimeout: () {});
    final f = OfflineShelf.shared.file(it.name);
    _p('VIDEO $id ${f?.lengthSync()} de ${v.bytes} en ${DateTime.now().difference(t2).inSeconds}s error=${OfflineShelf.shared.progress(it.name)?.error}');
    if (f != null) await show('video-$id'.replaceAll('_', '-'), () => VideoScreen(video: v, file: f), wait: 14);
  }
  await show('hoy', () => Scaffold(body: TodayScreen(host: host)));
  _p('FIN');
}
