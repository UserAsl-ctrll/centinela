import 'dart:async';

import 'package:material_ui/material_ui.dart';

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
import 'core/module_host.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final host = ModuleHost(modules: buildModules());
  Translations.attach(host.bus);
  // Segunda opinión del vigía por satélite con la IA en la nube del usuario.
  CloudVisionService().attach(host.bus);
  // Recuadros propuestos en las imágenes de alta resolución, con la misma clave.
  VhrDetectService().attach(host.bus);
  // Centro de alta resolución: catálogo (gratis primero), pedidos con tope,
  // imágenes y análisis. SkyFi (de pago) solo con la clave del usuario.
  VhrService(sources: [OpenVhr(), SkyfiSource()]).attach(host.bus);
  final appearance = Appearance()..load();
  runApp(CentinelaApp(host: host, appearance: appearance));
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
