import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';

/// Ajustes del grupo: nombre visible y clave compartida.
class GroupSettingsSheet extends StatefulWidget {
  const GroupSettingsSheet({super.key, required this.me, required this.bus});
  final MeshIdentity me;
  final EventBus bus;

  static Future<void> show(BuildContext context, MeshIdentity me, EventBus bus) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => GroupSettingsSheet(me: me, bus: bus),
  );

  /// Frase aleatoria fácil de dictar (12 caracteres sin 0/O ni 1/I, ≈ 60 bits).
  /// La misma regla que usa la malla; aquí solo se propone.
  static String suggestPassphrase([Random? rng]) {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = rng ?? Random.secure();
    final c = List.generate(12, (_) => alphabet[r.nextInt(alphabet.length)]).join();
    return '${c.substring(0, 4)}-${c.substring(4, 8)}-${c.substring(8)}';
  }

  static const minPassphrase = 8;

  @override
  State<GroupSettingsSheet> createState() => _GroupSettingsSheetState();
}

class _GroupSettingsSheetState extends State<GroupSettingsSheet> {
  late final _name = TextEditingController(text: widget.me.name);
  final _key = TextEditingController();
  String? _error;
  late bool _share = widget.me.sharingLocation;

  @override
  void dispose() {
    _name.dispose();
    _key.dispose();
    super.dispose();
  }

  void _save() {
    final phrase = _key.text.trim();
    if (phrase.isNotEmpty && phrase.length < GroupSettingsSheet.minPassphrase) {
      setState(() => _error = 'Mínimo ${GroupSettingsSheet.minPassphrase} caracteres. Mejor: pulsa «Generar».');
      return;
    }
    final now = DateTime.now();
    if (_name.text.trim() != widget.me.name) {
      widget.bus.publish(MeshSetName(source: 'ui', at: now, name: _name.text));
    }
    if (phrase.isNotEmpty) widget.bus.publish(MeshSetKey(source: 'ui', at: now, passphrase: phrase));
    Navigator.pop(context);
  }

  void _removeKey() {
    widget.bus.publish(MeshSetKey(source: 'ui', at: DateTime.now(), passphrase: null));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final fp = widget.me.keyFingerprint;
    final field = BoxDecoration(color: Ui.bg, borderRadius: BorderRadius.circular(Ui.rInner));
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Ajustes del grupo', style: Txt.title),
            const SizedBox(height: 18),
            const Caption('Tu nombre'),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: field,
              child: TextField(
                controller: _name,
                maxLength: 24,
                style: Txt.body,
                decoration: const InputDecoration(counterText: ''),
              ),
            ),
            if (widget.me.personalCode != null) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  const Expanded(child: Caption('Tu código de identidad')),
                  TagPill(icon: Icons.verified_user_outlined, label: widget.me.personalCode!, tone: Tone.violet),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Tus mensajes van firmados. Quien compruebe este código contigo en persona sabrá que nadie '
                'se hace pasar por ti.',
                style: Txt.bodySoft,
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                const Expanded(child: Caption('Compartir mi ubicación')),
                Switch(
                  value: _share,
                  onChanged: (v) {
                    setState(() => _share = v);
                    widget.bus.publish(MeshShareLocation(source: 'ui', at: DateTime.now(), enabled: v));
                  },
                ),
              ],
            ),
            Text(
              _share
                  ? 'Tu grupo te ve en el mapa (cada 10 min, o al moverte 25 m). Sin cobertura: va por la malla.'
                  : 'Solo se envía con un SOS. Actívalo para que tu grupo te vea en el mapa.',
              style: Txt.bodySoft,
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                const Expanded(child: Caption('Clave del grupo')),
                fp == null
                    ? const TagPill(icon: Icons.lock_open_rounded, label: 'Sin cifrar', tone: Tone.amber)
                    : TagPill(icon: Icons.lock_rounded, label: fp, tone: Tone.green),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              fp == null
                  ? 'Sin clave, cualquiera cerca puede leer los mensajes o enviar alertas falsas. '
                        'Poned todos la misma clave: dictadla en persona, nunca por la malla.'
                  : 'Cifrado activo. Todos los del grupo deben ver el código $fp. '
                        'Los mensajes sin cifrar o de otra clave se ignoran.',
              style: Txt.bodySoft,
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
              decoration: field,
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _key,
                      style: Txt.body.copyWith(letterSpacing: 1),
                      autocorrect: false,
                      enableSuggestions: false,
                      onChanged: (_) => setState(() => _error = null),
                      decoration: InputDecoration(
                        hintText: fp == null ? 'Escribe o genera una clave' : 'Nueva clave (opcional)',
                        hintStyle: Txt.body.copyWith(color: Ui.inkFaint),
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => setState(() {
                      _key.text = GroupSettingsSheet.suggestPassphrase();
                      _error = null;
                    }),
                    icon: const Icon(Icons.casino_outlined, size: 18),
                    label: const Text('Generar'),
                    style: TextButton.styleFrom(foregroundColor: Ui.ink),
                  ),
                ],
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 6),
              Text(_error!, style: Txt.bodySoft.copyWith(color: Tone.red.fg)),
            ],
            const SizedBox(height: 22),
            Row(
              children: [
                if (fp != null)
                  TextButton(
                    onPressed: _removeKey,
                    style: TextButton.styleFrom(foregroundColor: Tone.red.fg),
                    child: const Text('Quitar clave'),
                  ),
                const Spacer(),
                FilledButton(
                  onPressed: _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: Ui.ink,
                    padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                  ),
                  child: const Text('Guardar'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
