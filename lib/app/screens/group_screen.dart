import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';

/// Chat del grupo por la malla (Bluetooth y, si hay nodo, LoRa).
class GroupScreen extends StatefulWidget {
  const GroupScreen({super.key, required this.board, required this.bus, this.now = DateTime.now});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  /// Mensajes rápidos: un toque los escribe, otro los envía.
  static const quick = [
    (Icons.check_circle_outline_rounded, 'Estoy bien'),
    (Icons.sos_rounded, 'Necesito ayuda'),
    (Icons.place_outlined, 'Voy al punto de encuentro'),
  ];

  @override
  State<GroupScreen> createState() => _GroupScreenState();
}

class _GroupScreenState extends State<GroupScreen> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  void _send() {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    widget.bus.publish(MeshSendText(source: 'ui', at: widget.now(), text: t));
    _text.clear();
  }

  void _fill(String text) {
    _text
      ..text = text
      ..selection = TextSelection.collapsed(offset: text.length);
    _focus.requestFocus();
  }

  Future<void> _rename(String current) async {
    final c = TextEditingController(text: current);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Tu nombre en el grupo', style: Txt.title),
        content: TextField(
          controller: c,
          maxLength: 24,
          autofocus: true,
          decoration: const InputDecoration(border: UnderlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Guardar')),
        ],
      ),
    );
    if (name != null) widget.bus.publish(MeshSetName(source: 'ui', at: widget.now(), name: name));
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  static String greeting(int hour) => hour < 6
      ? 'Buenas noches,'
      : hour < 13
      ? 'Buenos días,'
      : hour < 21
      ? 'Buenas tardes,'
      : 'Buenas noches,';

  @override
  Widget build(BuildContext context) {
    final b = widget.board;
    final me = b.latest<MeshIdentity>();
    if (me == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const IconSquare(icon: Icons.hub_outlined, color: Ui.card, iconColor: Ui.inkSoft, size: 56),
              const SizedBox(height: 16),
              Text('La malla no está activa', style: Txt.title),
              const SizedBox(height: 6),
              Text('Revisa la pestaña Módulos.', style: Txt.bodySoft, textAlign: TextAlign.center),
            ],
          ),
        ),
      );
    }

    final peers = b.latest<MeshPeers>()?.count ?? 0;
    final lora = b.latest<MeshLink>();
    final messages = b.recent<MeshMessage>(); // del más nuevo al más viejo

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 16, 0),
      child: Row(
        children: [
          InitialsAvatar(name: me.name),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(greeting(widget.now().hour), style: Txt.bodySoft.copyWith(fontSize: 12)),
                Text(me.name, style: Txt.label.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          RoundOutlineButton(
            icon: Icons.settings_outlined,
            tooltip: 'Cambiar nombre',
            onPressed: () => _rename(me.name),
          ),
        ],
      ),
    );

    final status = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          SoftChip(
            icon: Icons.groups_rounded,
            iconColor: peers > 0 ? Tone.green.fg : null,
            label: '$peers ${peers == 1 ? 'móvil' : 'móviles'} al alcance',
          ),
          SoftChip(
            icon: Icons.cell_tower_rounded,
            iconColor: lora?.connected == true ? Tone.green.fg : null,
            label: lora?.connected == true ? 'Puente LoRa activo' : 'LoRa sin nodo',
            onTap: () => _showLoraInfo(lora),
          ),
        ],
      ),
    );

    final prompt = PromptBar(
      controller: _text,
      focusNode: _focus,
      hint: 'Escribe al grupo…',
      maxLength: 280,
      onSend: _send,
    );

    final suggestions = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          for (final (icon, text) in GroupScreen.quick) ...[
            SoftChip(icon: icon, label: text, onTap: () => _fill(text)),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          header,
          status,
          Expanded(
            child: messages.isEmpty
                ? Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: Ui.navClearance - 40),
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 32),
                            child: Column(
                              children: [
                                Text(
                                  '¿Qué quieres decirle al grupo?',
                                  style: Txt.headline,
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'Llega a los móviles a tu alcance y salta hasta 7 veces, sin cobertura.',
                                  style: Txt.bodySoft,
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 22),
                          Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: prompt),
                          const SizedBox(height: 12),
                          suggestions,
                        ],
                      ),
                    ),
                  )
                : Column(
                    children: [
                      Expanded(
                        child: ListView.builder(
                          reverse: true,
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                          itemCount: messages.length,
                          itemBuilder: (_, i) => _Bubble(messages[i]),
                        ),
                      ),
                      suggestions,
                      Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, Ui.navClearance - 20), child: prompt),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  void _showLoraInfo(MeshLink? lora) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(lora?.connected == true ? 'Puente LoRa activo' : 'Puente LoRa (opcional)', style: Txt.title),
            const SizedBox(height: 8),
            Text(
              lora == null
                  ? 'Empareja un nodo Meshtastic para llegar a varios kilómetros.'
                  : lora.connected
                  ? '${lora.detail}. Los mensajes viajan también por radio.'
                  : lora.detail,
              style: Txt.bodySoft.copyWith(fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.m);
  final MeshMessage m;

  @override
  Widget build(BuildContext context) {
    final mine = m.outgoing;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 300),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(
          color: mine ? Ui.ink : Ui.card,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(20),
            topRight: const Radius.circular(20),
            bottomLeft: Radius.circular(mine ? 20 : 6),
            bottomRight: Radius.circular(mine ? 6 : 20),
          ),
          boxShadow: mine ? null : Ui.shadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!mine)
              Text(
                m.fromName,
                style: Txt.label.copyWith(fontSize: 12, color: Tone.violet.fg, fontWeight: FontWeight.w600),
              ),
            Text(m.text, style: Txt.body.copyWith(color: mine ? Colors.white : Ui.ink)),
            const SizedBox(height: 3),
            Text(
              mine
                  ? 'enviado · ${fmtClock(m.at)}'
                  : '${m.hops} ${m.hops == 1 ? 'salto' : 'saltos'} · ${fmtClock(m.at)}',
              style: Txt.caption.copyWith(
                letterSpacing: 0,
                fontWeight: FontWeight.w500,
                color: mine ? const Color(0xFF8A8A86) : Ui.inkFaint,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
