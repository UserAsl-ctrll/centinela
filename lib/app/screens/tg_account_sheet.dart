import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/blackboard.dart';
import '../../core/channels.dart';
import '../../core/event_bus.dart';
import '../ui/tokens.dart';
import 'world_screen.dart' show fmtAgo;

/// Tu cuenta de Telegram, paso a paso: clave de aplicación, número, código,
/// contraseña (si la tienes) y qué grupos leer.
class TgAccountSheet extends StatefulWidget {
  const TgAccountSheet({super.key, required this.board, required this.bus, this.now = DateTime.now});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  static Future<void> show(
    BuildContext context, {
    required Blackboard board,
    required EventBus bus,
    DateTime Function()? now,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => TgAccountSheet(board: board, bus: bus, now: now ?? DateTime.now),
  );

  @override
  State<TgAccountSheet> createState() => _TgAccountSheetState();
}

class _TgAccountSheetState extends State<TgAccountSheet> {
  final _a = TextEditingController();
  final _b = TextEditingController();
  final _filter = TextEditingController();
  TgStep? _lastStep;
  bool _hide = true;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    _filter.dispose();
    super.dispose();
  }

  void _do(TgDo what, [String? value, String? value2]) =>
      widget.bus.publish(TgAction(source: 'ui', at: widget.now(), what: what, value: value, value2: value2));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.board,
    builder: (context, _) {
      final s = widget.board.latest<TgState>();
      final step = s?.step ?? TgStep.unavailable;
      if (step != _lastStep) {
        // Paso nuevo: campos vacíos.
        _lastStep = step;
        _a.clear();
        _b.clear();
      }
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
            children: [
              Text('Tu cuenta de Telegram', style: Txt.title),
              const SizedBox(height: 4),
              Text(
                'Para leer también los grupos y canales privados en los que ya estás. Centinela solo lee: '
                'no escribe, no marca nada como leído y no te pone «en línea». La sesión queda cifrada en el móvil.',
                style: Txt.bodySoft.copyWith(fontSize: 12.5),
              ),
              const SizedBox(height: 16),
              ...switch (step) {
                TgStep.unavailable => _unavailable(s),
                TgStep.needsApi => _api(s),
                TgStep.busy => [_busy()],
                TgStep.needsPhone => _ask(
                  s,
                  'Tu número de teléfono',
                  'Con el prefijo del país, por ejemplo +34 600 000 000. Telegram te mandará un código.',
                  'Enviar código',
                  TgDo.phone,
                  keyboard: TextInputType.phone,
                ),
                TgStep.needsCode => _ask(
                  s,
                  'Código',
                  s?.hint ?? 'Mira la app de Telegram o tus SMS.',
                  'Entrar',
                  TgDo.code,
                  keyboard: TextInputType.number,
                ),
                TgStep.needsPassword => _ask(
                  s,
                  'Contraseña de Telegram',
                  'Tienes la verificación en dos pasos. ${s?.hint ?? ''}'.trim(),
                  'Entrar',
                  TgDo.password,
                  secret: true,
                ),
                TgStep.blocked => [_error(s?.error), const SizedBox(height: 12), _logoutButton()],
                TgStep.ready => _ready(s!),
              },
            ],
          ),
        ),
      );
    },
  );

  List<Widget> _unavailable(TgState? s) => [
    _note(
      s?.error ??
          'Esta versión de la app aún no lleva la librería de Telegram (TDLib). '
              'Llegará en la siguiente versión.',
    ),
  ];

  List<Widget> _api(TgState? s) => [
    Text('1. La clave de aplicación', style: Txt.body.copyWith(fontWeight: FontWeight.w700)),
    const SizedBox(height: 6),
    Text(
      'Telegram pide que cada app tenga su clave. Es gratis y se saca una vez:\n'
      '• Entra en my.telegram.org con tu número.\n'
      '• «API development tools» → rellena nombre y descripción (lo que quieras) → «Create application».\n'
      '• Copia aquí el api_id (un número) y el api_hash (32 letras y cifras).\n'
      'Se guardan cifrados en el móvil y solo se usan para hablar con Telegram.',
      style: Txt.bodySoft.copyWith(fontSize: 13, height: 1.45),
    ),
    const SizedBox(height: 8),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () => launchUrl(Uri.parse('https://my.telegram.org/apps'), mode: LaunchMode.externalApplication),
        icon: const Icon(Icons.open_in_new_rounded, size: 18),
        label: const Text('Abrir my.telegram.org'),
        style: TextButton.styleFrom(foregroundColor: Ui.ink, padding: EdgeInsets.zero),
      ),
    ),
    const SizedBox(height: 8),
    _field(_a, 'api_id', keyboard: TextInputType.number),
    const SizedBox(height: 10),
    _field(_b, 'api_hash'),
    if (s?.error != null) ...[const SizedBox(height: 10), _error(s!.error)],
    const SizedBox(height: 14),
    _button('Guardar y seguir', () => _do(TgDo.setApi, _a.text, _b.text)),
  ];

  List<Widget> _ask(
    TgState? s,
    String label,
    String help,
    String action,
    TgDo what, {
    TextInputType? keyboard,
    bool secret = false,
  }) => [
    Text(label, style: Txt.body.copyWith(fontWeight: FontWeight.w700)),
    const SizedBox(height: 6),
    Text(help, style: Txt.bodySoft.copyWith(fontSize: 13)),
    const SizedBox(height: 10),
    _field(
      _a,
      label,
      keyboard: keyboard,
      secret: secret && _hide,
      suffix: secret
          ? IconButton(
              tooltip: _hide ? 'Mostrar' : 'Ocultar',
              onPressed: () => setState(() => _hide = !_hide),
              icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20),
            )
          : null,
      onSubmit: () => _do(what, _a.text),
    ),
    if (s?.error != null) ...[const SizedBox(height: 10), _error(s!.error)],
    const SizedBox(height: 14),
    _button(action, () => _do(what, _a.text)),
    const SizedBox(height: 6),
    TextButton(
      onPressed: () => _do(TgDo.forgetApi),
      style: TextButton.styleFrom(foregroundColor: Ui.inkSoft),
      child: const Text('Cambiar la clave de aplicación'),
    ),
  ];

  List<Widget> _ready(TgState s) {
    final q = _filter.text.trim().toLowerCase();
    final chats = s.chats.where((c) => q.isEmpty || c.title.toLowerCase().contains(q)).toList();
    final n = s.chats.where((c) => c.following).length;
    return [
      Row(
        children: [
          Icon(Icons.check_circle_rounded, color: Tone.green.fg, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text('Conectado${s.me == null ? '' : ' como ${s.me}'}', style: Txt.body)),
        ],
      ),
      const SizedBox(height: 14),
      Text(
        n == 0 ? 'Elige qué grupos leer' : 'Lees $n ${n == 1 ? 'grupo' : 'grupos'}',
        style: Txt.body.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 4),
      Text(
        'Sus mensajes salen en el centro de inteligencia, en el mapa si nombran un sitio.',
        style: Txt.bodySoft.copyWith(fontSize: 12.5),
      ),
      const SizedBox(height: 10),
      if (s.chats.length > 8) ...[
        _field(_filter, 'Buscar grupo', onChanged: (_) => setState(() {})),
        const SizedBox(height: 6),
      ],
      if (s.chats.isEmpty) _note('Cargando tus grupos y canales…'),
      for (final c in chats.take(120))
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: c.following,
          onChanged: (on) => _do(on ? TgDo.follow : TgDo.unfollow, '${c.id}'),
          title: Text(c.title, style: Txt.body, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            [c.kind, if (c.lastAt != null) 'último ${fmtAgo(c.lastAt!, widget.now())}'].join(' · '),
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
        ),
      if (s.error != null) ...[const SizedBox(height: 10), _error(s.error)],
      const SizedBox(height: 16),
      _logoutButton(),
    ];
  }

  Widget _logoutButton() => Align(
    alignment: Alignment.centerLeft,
    child: OutlinedButton.icon(
      onPressed: () => _do(TgDo.logout),
      icon: const Icon(Icons.logout_rounded, size: 18),
      label: const Text('Cerrar sesión y borrar sus mensajes'),
      style: OutlinedButton.styleFrom(foregroundColor: Tone.red.fg),
    ),
  );

  Widget _busy() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Row(
      children: [
        const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        const SizedBox(width: 12),
        Text('Hablando con Telegram…', style: Txt.bodySoft),
      ],
    ),
  );

  Widget _note(String text) => Text(text, style: Txt.bodySoft.copyWith(fontSize: 13));

  Widget _error(String? text) =>
      text == null ? const SizedBox.shrink() : Text(text, style: Txt.body.copyWith(color: Tone.red.fg, fontSize: 13));

  Widget _button(String label, VoidCallback onPressed) => SizedBox(
    width: double.infinity,
    child: FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(backgroundColor: Ui.ink, padding: const EdgeInsets.symmetric(vertical: 14)),
      child: Text(label),
    ),
  );

  Widget _field(
    TextEditingController c,
    String hint, {
    TextInputType? keyboard,
    bool secret = false,
    Widget? suffix,
    VoidCallback? onSubmit,
    ValueChanged<String>? onChanged,
  }) => TextField(
    controller: c,
    keyboardType: keyboard,
    obscureText: secret,
    autocorrect: false,
    enableSuggestions: false,
    style: Txt.body,
    onChanged: onChanged,
    onSubmitted: onSubmit == null ? null : (_) => onSubmit(),
    decoration: InputDecoration(
      hintText: hint,
      isDense: true,
      filled: true,
      fillColor: Ui.card,
      suffixIcon: suffix,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(Ui.rInner), borderSide: BorderSide.none),
    ),
  );
}
