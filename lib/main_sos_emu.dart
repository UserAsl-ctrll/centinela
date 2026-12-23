// Solo en la rama emu-sos: abre directamente la pantalla de emergencia en el
// Android virtual de la CI. No va en la app.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app/screens/sos_screen.dart';
import 'app/ui/tokens.dart';
import 'core/module_host.dart';
import 'modules/emergency/emergency_module.dart';
import 'modules/navigation/navigation_module.dart';
import 'modules/sos/sos_module.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final sos = SosModule();
  final host = ModuleHost(modules: [sos, NavigationModule(), EmergencyModule()]);
  unawaited(host.startAll());
  runApp(MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(), home: SosScreen(sos: sos)));
}
