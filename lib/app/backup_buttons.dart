import 'package:material_ui/material_ui.dart';

import '../core/backup.dart';
import '../core/event_bus.dart';

/// Guardar y recuperar la copia, con la pregunta de la contraseña si la tiene.
abstract final class BackupButtons {
  static Future<String> save(EventBus bus) => BackupClient.save(bus);

  static Future<String> restore(BuildContext context, EventBus bus) => BackupClient.restore(
    bus,
    askPassword: (line) async => context.mounted ? _ask(context, line) : null,
  );

  static Future<String?> _ask(BuildContext context, String line) =>
      showDialog<String>(context: context, builder: (_) => _Password(line: line));
}

class _Password extends StatefulWidget {
  const _Password({required this.line});
  final String line;

  @override
  State<_Password> createState() => _PasswordState();
}

class _PasswordState extends State<_Password> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Contraseña de la copia'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.line),
        const SizedBox(height: 12),
        TextField(
          controller: _text,
          obscureText: true,
          autofocus: true,
          enableSuggestions: false,
          autocorrect: false,
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
      FilledButton(onPressed: () => Navigator.pop(context, _text.text), child: const Text('Recuperar')),
    ],
  );
}
