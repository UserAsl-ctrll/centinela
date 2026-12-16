import 'package:material_ui/material_ui.dart';

import '../core/blackboard.dart';
import '../core/event_bus.dart';
import '../core/events.dart';

/// Chat del grupo por la malla.
class MeshView extends StatefulWidget {
  const MeshView({super.key, required this.board, required this.bus});
  final Blackboard board;
  final EventBus bus;

  @override
  State<MeshView> createState() => _MeshViewState();
}

class _MeshViewState extends State<MeshView> {
  final _text = TextEditingController();

  void _send() {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    widget.bus.publish(MeshSendText(source: 'ui', at: DateTime.now(), text: t));
    _text.clear();
  }

  Future<void> _rename(String current) async {
    final c = TextEditingController(text: current);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tu nombre en el grupo'),
        content: TextField(controller: c, maxLength: 24, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Guardar')),
        ],
      ),
    );
    if (name != null) widget.bus.publish(MeshSetName(source: 'ui', at: DateTime.now(), name: name));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.board;
    final me = b.latest<MeshIdentity>();
    final peers = b.latest<MeshPeers>()?.count ?? 0;
    final lora = b.latest<MeshLink>();
    final messages = b.recent<MeshMessage>(); // del más nuevo al más viejo
    final scheme = Theme.of(context).colorScheme;

    if (me == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('La malla no está activa. Revisa la pestaña Módulos.', textAlign: TextAlign.center),
        ),
      );
    }

    return Column(
      children: [
        ListTile(
          leading: Icon(Icons.hub, color: peers > 0 ? scheme.primary : null),
          title: Text('$peers ${peers == 1 ? 'móvil' : 'móviles'} al alcance directo'),
          subtitle: Text('Tú: ${me.name}. Los mensajes saltan hasta 7 móviles (~50–100 m por salto).'),
          trailing: IconButton(
            icon: const Icon(Icons.edit),
            tooltip: 'Cambiar nombre',
            onPressed: () => _rename(me.name),
          ),
        ),
        ListTile(
          dense: true,
          leading: Icon(Icons.cell_tower, color: lora?.connected == true ? scheme.primary : null),
          title: Text(lora?.connected == true ? 'Puente LoRa activo' : 'Puente LoRa (opcional)'),
          subtitle: Text(
            lora == null
                ? 'Empareja un nodo Meshtastic para llegar a varios km.'
                : lora.connected
                ? '${lora.detail}. Los mensajes viajan también por radio (km).'
                : lora.detail,
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: messages.isEmpty
              ? const Center(child: Text('Sin mensajes todavía'))
              : ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(8),
                  itemCount: messages.length,
                  itemBuilder: (_, i) {
                    final m = messages[i];
                    return Align(
                      alignment: m.outgoing ? Alignment.centerRight : Alignment.centerLeft,
                      child: Card(
                        color: m.outgoing ? scheme.primaryContainer : null,
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (!m.outgoing) Text(m.fromName, style: Theme.of(context).textTheme.labelMedium),
                              Text(m.text),
                              Text(
                                m.outgoing ? 'enviado' : '${m.hops} ${m.hops == 1 ? 'salto' : 'saltos'}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _text,
                    maxLength: 280,
                    decoration: const InputDecoration(hintText: 'Mensaje al grupo', counterText: ''),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                IconButton.filled(icon: const Icon(Icons.send), onPressed: _send),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
