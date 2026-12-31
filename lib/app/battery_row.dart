import 'package:material_ui/material_ui.dart';

import 'battery_exemption.dart';
import 'ui/tokens.dart';

/// Pedir a Android que no recorte la vigilancia para ahorrar batería. Abre el
/// diálogo del sistema: decide la persona.
class BatteryRow extends StatefulWidget {
  const BatteryRow({super.key});

  @override
  State<BatteryRow> createState() => _BatteryRowState();
}

class _BatteryRowState extends State<BatteryRow> with WidgetsBindingObserver {
  bool? _ok;
  bool _autostart = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Al volver del diálogo del sistema, se mira otra vez.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final v = await BatteryExemption.granted();
    final a = await BatteryExemption.hasAutostart();
    if (mounted) {
      setState(() {
        _ok = v;
        _autostart = a;
      });
    }
  }

  Future<void> _ask() async {
    await BatteryExemption.request();
    await _check();
  }

  @override
  Widget build(BuildContext context) {
    final ok = _ok ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(ok ? Icons.battery_charging_full_rounded : Icons.battery_alert_outlined, size: 20, color: Ui.ink),
            const SizedBox(width: 14),
            Expanded(child: Text('Trabajar con la pantalla apagada', style: Txt.label.copyWith(fontSize: 15, height: 1.3))),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          ok
              ? 'Android deja a Centinela trabajar sin recortes.'
              : 'Android puede retrasar la vigilancia, y con ella un aviso, para ahorrar batería.',
          style: Txt.bodySoft,
        ),
        if (_ok == false) ...[
          const SizedBox(height: 8),
          OutlinedButton(onPressed: _ask, child: const Text('Quitar el ahorro de batería')),
        ],
        if (_autostart) ...[
          const SizedBox(height: 12),
          Text(
            'Tu móvil cierra las apps que no tienen permitido el inicio automático. Activa Centinela en esa lista para que te avise sin abrirla.',
            style: Txt.bodySoft,
          ),
          const SizedBox(height: 8),
          const OutlinedButton(onPressed: BatteryExemption.openAutostart, child: Text('Permitir el inicio automático')),
        ],
      ],
    );
  }
}
