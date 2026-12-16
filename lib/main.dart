import 'package:material_ui/material_ui.dart';

import 'app/home_page.dart';
import 'app/registry.dart';
import 'core/module_host.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final host = ModuleHost(modules: buildModules());
  runApp(CentinelaApp(host: host));
}

class CentinelaApp extends StatelessWidget {
  const CentinelaApp({super.key, required this.host});
  final ModuleHost host;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Centinela',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF4E7D4A), brightness: Brightness.dark),
        useMaterial3: true,
      ),
      home: HomePage(host: host),
    );
  }
}
