import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'components.dart';
import 'tokens.dart';

enum AppearanceMode { system, light, dark }

/// Preferencia de tema. "Auto" sigue al sistema (muchos móviles ya pasan a
/// oscuro al anochecer). Se guarda en el móvil.
class Appearance extends ChangeNotifier {
  Appearance({this.persist = true});

  /// false en tests: no toca SharedPreferences.
  final bool persist;
  static const _key = 'ui.appearance';

  AppearanceMode _mode = AppearanceMode.system;
  AppearanceMode get mode => _mode;

  Future<void> load() async {
    if (!persist) return;
    try {
      final saved = (await SharedPreferences.getInstance()).getString(_key);
      final m = AppearanceMode.values.where((v) => v.name == saved).firstOrNull;
      if (m != null && m != _mode) {
        _mode = m;
        notifyListeners();
      }
    } on Object {
      // Sin almacenamiento: se queda en automático.
    }
  }

  Future<void> set(AppearanceMode m) async {
    if (m == _mode) return;
    _mode = m;
    notifyListeners();
    if (persist) await (await SharedPreferences.getInstance()).setString(_key, m.name);
  }

  Palette resolve(Brightness platform) => switch (_mode) {
    AppearanceMode.light => Palette.light,
    AppearanceMode.dark => Palette.dark,
    AppearanceMode.system => platform == Brightness.dark ? Palette.dark : Palette.light,
  };
}

/// Raíz visual: aplica la paleta vigente y, al cambiar, reconstruye toda la
/// interfaz sin perder su estado (pestaña abierta, textos, mapa…).
class AppearanceScope extends StatefulWidget {
  const AppearanceScope({super.key, required this.appearance, required this.builder});
  final Appearance appearance;
  final WidgetBuilder builder;

  static Appearance of(BuildContext context) => maybeOf(context)!;
  static Appearance? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_AppearanceInherited>()?.appearance;

  @override
  State<AppearanceScope> createState() => _AppearanceScopeState();
}

class _AppearanceScopeState extends State<AppearanceScope> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.appearance.addListener(_apply);
    Ui.use(_resolve());
  }

  @override
  void dispose() {
    widget.appearance.removeListener(_apply);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() => _apply();

  Palette _resolve() => widget.appearance.resolve(WidgetsBinding.instance.platformDispatcher.platformBrightness);

  void _apply() {
    final p = _resolve();
    if (identical(p, Ui.palette)) return;
    Ui.use(p);
    // Los widgets leen los colores de Ui al construirse: se marcan todos para
    // reconstruir. Es lo que hace la recarga en caliente; no pierde estado.
    void rebuild(Element e) {
      e.markNeedsBuild();
      e.visitChildren(rebuild);
    }

    if (mounted) (context as Element).visitChildren(rebuild);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => _AppearanceInherited(
    appearance: widget.appearance,
    child: Builder(builder: widget.builder),
  );
}

class _AppearanceInherited extends InheritedWidget {
  const _AppearanceInherited({required this.appearance, required super.child});
  final Appearance appearance;
  @override
  bool updateShouldNotify(_AppearanceInherited old) => old.appearance != appearance;
}

/// Selector Auto · Claro · Oscuro.
class AppearanceToggle extends StatelessWidget {
  const AppearanceToggle({super.key});

  @override
  Widget build(BuildContext context) {
    final a = AppearanceScope.of(context);
    return ListenableBuilder(
      listenable: a,
      builder: (context, _) => PillToggle<AppearanceMode>(
        value: a.mode,
        onChanged: a.set,
        options: const [
          (AppearanceMode.system, 'Auto'),
          (AppearanceMode.light, 'Claro'),
          (AppearanceMode.dark, 'Oscuro'),
        ],
      ),
    );
  }
}
