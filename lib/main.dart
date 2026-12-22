import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app/home_page.dart';
import 'app/imint/cloud_vision.dart';
import 'app/registry.dart';
import 'app/translate/translations.dart';
import 'app/ui/appearance.dart';
import 'app/ui/tokens.dart';
import 'core/events.dart';
import 'core/module_host.dart';
import 'core/translate.dart';
import 'core/watch.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final host = ModuleHost(modules: buildModules());
  Translations.attach(host.bus);
  // Segunda opinión del vigía por satélite con la IA en la nube del usuario.
  CloudVisionService().attach(host.bus);
  final t0 = DateTime.now();
  var last = DateTime.now();
  Timer.periodic(const Duration(seconds: 1), (_) {
    final n = DateTime.now();
    final lag = n.difference(last).inMilliseconds - 1000;
    last = n;
    // ignore: avoid_print
    if (lag > 700) print('DIAG bloqueo ${lag}ms a los ${n.difference(t0).inSeconds}s');
  });
  final counts = <String, int>{};
  host.bus.all.listen((e) {
    final k = '${e.runtimeType}';
    counts[k] = (counts[k] ?? 0) + 1;
    // ignore: avoid_print
    if (counts[k] == 1) print('DIAG primer $k a los ${DateTime.now().difference(t0).inSeconds}s');
  });
  Timer.periodic(const Duration(seconds: 20), (_) {
    final b = host.blackboard;
    final h = b.latest<SourceHealthReport>();
    final w = b.latest<WorldSnapshot>();
    final tr = b.latest<TranslationState>();
    // ignore: avoid_print
    print('DIAG ${DateTime.now().difference(t0).inSeconds}s modulos=${{for (final e in host.status.value.entries) e.key: '${e.value.state.name}:${e.value.message ?? ''}'}}');
    // ignore: avoid_print
    print('DIAG fuentes=${h?.sources.length} ok=${h?.health.values.where((x) => x.failures == 0 && x.lastOk != null).length} mundo=${w?.items.length} tit=${w?.headlines.length}');
    // ignore: avoid_print
    print('DIAG tr disp=${tr?.available} bajados=${tr?.downloaded} bajando=${tr?.downloading} pedidos=${tr?.needed} wifi=${tr?.prefs.wifiOnly}');
    // ignore: avoid_print
    print('DIAG fallos=${h?.health.values.where((x) => x.failures > 0).map((x) => '${x.sourceId}:${x.lastError}'.replaceAll('\n', ' ')).take(12).toList()}');
  });
  final appearance = Appearance()..load();
  runApp(CentinelaApp(host: host, appearance: appearance));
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
        home: HomePage(host: host),
      ),
    );
  }
}
