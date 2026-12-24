import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/brain.dart';
import '../../core/event_bus.dart';
import '../first_run.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'brain_card.dart';

/// Lo que la persona decidió en los primeros pasos.
class FirstRunChoice {
  const FirstRunChoice({this.activate = false, this.contact});
  final bool activate;
  final SosContact? contact;
}

/// Los primeros pasos: activar la inteligencia, los permisos con su motivo y a
/// quién avisar. Tres, y todos se pueden saltar.
class FirstRunScreen extends StatefulWidget {
  const FirstRunScreen({
    super.key,
    required this.board,
    required this.bus,
    required this.onFinish,
    this.now = DateTime.now,
    this.permissions = const Permissions(),
  });
  final Blackboard board;
  final EventBus bus;
  final ValueChanged<FirstRunChoice> onFinish;
  final DateTime Function() now;
  final Permissions permissions;

  static const steps = 3;

  /// Con prefijo internacional: sin él, el aviso podría no llegar desde otro país.
  static String? phone(String text) {
    final t = text.replaceAll(RegExp(r'[\s().\-/]'), '').replaceFirst(RegExp('^00'), '+');
    return RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(t) ? t : null;
  }

  @override
  State<FirstRunScreen> createState() => _FirstRunScreenState();
}

class _FirstRunScreenState extends State<FirstRunScreen> {
  int _step = 0;
  bool _activate = false;
  final _granted = <String, bool>{};
  final _name = TextEditingController();
  final _phone = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _finish([SosContact? contact]) => widget.onFinish(FirstRunChoice(activate: _activate, contact: contact));

  void _next() {
    if (_step < FirstRunScreen.steps - 1) {
      setState(() => _step++);
      return;
    }
    final name = _name.text.trim(), typed = _phone.text.trim();
    if (name.isEmpty && typed.isEmpty) return _finish();
    final phone = FirstRunScreen.phone(typed);
    if (name.isEmpty || phone == null) {
      setState(
        () => _error = name.isEmpty
            ? 'Escribe un nombre.'
            : 'Escribe el teléfono con su prefijo, por ejemplo +32 y el número.',
      );
      return;
    }
    _finish(SosContact(name: name, phone: phone));
  }

  void _skip() => _step < FirstRunScreen.steps - 1 ? setState(() => _step++) : _finish();

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_step == 0) ...[
                        Image.asset('assets/brand/logo.png', height: 40, color: Ui.ink, semanticLabel: 'Centinela'),
                        const SizedBox(height: 20),
                      ],
                      Text('Paso ${_step + 1} de ${FirstRunScreen.steps}', style: Txt.bodySoft),
                      const SizedBox(height: 6),
                      Semantics(
                        header: true,
                        liveRegion: true,
                        child: Text(
                          switch (_step) {
                            0 => 'Que Centinela lea por ti',
                            1 => 'Lo que necesita para avisarte',
                            _ => 'A quién avisar en una emergencia',
                          },
                          style: Txt.headline,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                ...switch (_step) {
                  0 => [
                    BrainCard(
                      board: widget.board,
                      bus: widget.bus,
                      now: widget.now,
                      onActivate: () => setState(() => _activate = true),
                    ),
                  ],
                  1 => _permissions(),
                  _ => _contact(),
                },
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            // Mientras se decide lo de la inteligencia, el único botón lleno es
            // «Activar».
            child: _step == 0 && !_activate ? _later() : Row(
              children: [
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(88, 52)),
                  onPressed: _skip,
                  child: const Text('Saltar'),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                    onPressed: _next,
                    child: Text(_step < FirstRunScreen.steps - 1 ? 'Siguiente' : 'Terminar'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _later() => TextButton(
    style: TextButton.styleFrom(minimumSize: const Size.fromHeight(52)),
    onPressed: _skip,
    child: const Text('Ahora no'),
  );

  List<Widget> _permissions() => [
    for (final (id, icon, title, why, ask) in [
      (
        'avisos',
        Icons.notifications_none_rounded,
        'Avisos',
        'Para decirte a tiempo que hay que hacer algo. Lo que no pide nada no suena.',
        widget.permissions.notices,
      ),
      (
        'ubicacion',
        Icons.near_me_outlined,
        'Ubicación',
        'Para pedir los avisos de tu zona y saber el número de emergencia del país donde estás.',
        widget.permissions.location,
      ),
      (
        'bateria',
        Icons.battery_charging_full_rounded,
        'Batería',
        'Para vigilar con la pantalla apagada. Sin esto, Android puede retrasar un aviso.',
        widget.permissions.battery,
      ),
    ]) ...[
      SurfaceCard(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 22, color: Ui.ink),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Txt.title.copyWith(fontSize: 17)),
                  const SizedBox(height: 4),
                  Text(why, style: Txt.body),
                  const SizedBox(height: 8),
                  switch (_granted[id]) {
                    true => Row(
                      children: [
                        Icon(Icons.check_rounded, size: 18, color: Tone.green.fg),
                        const SizedBox(width: 6),
                        Expanded(child: Text('Permitido', style: Txt.label.copyWith(fontSize: 14))),
                      ],
                    ),
                    final said => Wrap(
                      spacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        OutlinedButton(
                          key: ValueKey('permiso:$id'),
                          onPressed: () async {
                            final ok = await ask();
                            if (mounted) setState(() => _granted[id] = ok);
                          },
                          child: const Text('Permitir'),
                        ),
                        if (said == false) Text('No concedido. Se puede cambiar en Ajustes.', style: Txt.bodySoft),
                      ],
                    ),
                  },
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 8),
    ],
  ];

  static InputDecoration _field(String label, String hint) => InputDecoration(
    labelText: label,
    hintText: hint,
    filled: true,
    fillColor: Ui.card,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(Ui.rInner), borderSide: BorderSide.none),
  );

  List<Widget> _contact() => [
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        'Una persona de confianza. No se le manda nada ahora: solo si tú lanzas la alarma. Al terminar, Android te pedirá permiso para enviar SMS: es lo que deja avisarla sin que toques nada más.',
        style: Txt.body.copyWith(fontSize: 15),
      ),
    ),
    const SizedBox(height: 16),
    TextField(
      key: const Key('contacto-nombre'),
      controller: _name,
      style: Txt.body.copyWith(fontSize: 16),
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.next,
      decoration: _field('Nombre', 'Mamá'),
    ),
    const SizedBox(height: 10),
    TextField(
      key: const Key('contacto-telefono'),
      controller: _phone,
      style: Txt.body.copyWith(fontSize: 16),
      keyboardType: TextInputType.phone,
      onSubmitted: (_) => _next(),
      decoration: _field('Teléfono con prefijo', '+32 …'),
    ),
    if (_error case final e?) ...[
      const SizedBox(height: 8),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(e, style: Txt.body.copyWith(color: Tone.red.fg)),
      ),
    ],
  ];
}
