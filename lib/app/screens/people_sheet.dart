import 'package:material_ui/material_ui.dart';

import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../../core/geo.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';

/// Personas del grupo: quién está, hace cuánto, a cuántos saltos, y su
/// código de identidad para comprobarlo en persona.
class PeopleSheet extends StatelessWidget {
  const PeopleSheet({
    super.key,
    required this.me,
    required this.contacts,
    required this.bus,
    required this.onPrivate,
    this.positions = const {},
    this.myPoint,
    this.now = DateTime.now,
  });

  final MeshIdentity me;
  final List<MeshContact> contacts;

  /// Última posición conocida de cada nodo.
  final Map<String, PeerPosition> positions;
  final GeoPoint? myPoint;
  final EventBus bus;
  final void Function(MeshContact) onPrivate;
  final DateTime Function() now;

  static Future<void> show(
    BuildContext context, {
    required MeshIdentity me,
    required List<MeshContact> contacts,
    required EventBus bus,
    required void Function(MeshContact) onPrivate,
    Map<String, PeerPosition> positions = const {},
    GeoPoint? myPoint,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => PeopleSheet(
      me: me,
      contacts: contacts,
      bus: bus,
      onPrivate: onPrivate,
      positions: positions,
      myPoint: myPoint,
    ),
  );

  /// La más reciente de cada nodo (la lista viene del más nuevo al más viejo
  /// por llegada; se elige por hora de la posición).
  static Map<String, PeerPosition> latestPositions(Iterable<PeerPosition> all) {
    final out = <String, PeerPosition>{};
    for (final p in all) {
      final prev = out[p.fromNode];
      if (prev == null || p.at.isAfter(prev.at)) out[p.fromNode] = p;
    }
    return out;
  }

  /// "a 850 m al NE de ti (hace 5 min)" o "posición hace 5 min".
  String? whereIs(String nodeId, DateTime t) {
    final p = positions[nodeId];
    if (p == null) return null;
    final mine = myPoint;
    final when = ago(p.at, t);
    return mine == null ? 'posición $when' : '${Geo.relative(mine, p.point)} ($when)';
  }

  /// "ahora", "hace 5 min", "hace 2 h", "hace 1 d".
  static String ago(DateTime t, DateTime now) {
    final d = now.difference(t);
    if (d.inMinutes < 1) return 'ahora';
    if (d.inHours < 1) return 'hace ${d.inMinutes} min';
    if (d.inDays < 1) return 'hace ${d.inHours} h';
    return 'hace ${d.inDays} d';
  }

  @override
  Widget build(BuildContext context) {
    final t = now();
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        children: [
          Text('Personas del grupo', style: Txt.title),
          const SizedBox(height: 6),
          Text(
            'Comprobad en persona que el código coincide: así nadie puede hacerse pasar por otro.',
            style: Txt.bodySoft,
          ),
          if (me.personalCode != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const Expanded(child: Caption('Tu código')),
                TagPill(icon: Icons.verified_user_outlined, label: me.personalCode!, tone: Tone.violet),
              ],
            ),
          ],
          const SizedBox(height: 16),
          if (contacts.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'Todavía no has visto a nadie. Aparecerán cuando sus móviles estén cerca o te lleguen sus mensajes.',
                style: Txt.bodySoft,
                textAlign: TextAlign.center,
              ),
            ),
          for (final c in contacts) ...[
            _PersonRow(
              contact: c,
              subtitle: '${ago(c.lastSeen, t)} · ${c.hops} ${c.hops == 1 ? 'salto' : 'saltos'} · ${c.code}',
              where: whereIs(c.nodeId, t),
              onPrivate: c.canMessage && !c.keyChanged
                  ? () {
                      Navigator.pop(context);
                      onPrivate(c);
                    }
                  : null,
              onTrust: c.keyChanged
                  ? () {
                      bus.publish(MeshTrustContact(source: 'ui', at: t, nodeId: c.nodeId));
                      Navigator.pop(context);
                    }
                  : null,
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({required this.contact, required this.subtitle, this.where, this.onPrivate, this.onTrust});
  final MeshContact contact;
  final String subtitle;
  final String? where;
  final VoidCallback? onPrivate;
  final VoidCallback? onTrust;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: contact.keyChanged ? Tone.red.bg : Ui.bg,
        borderRadius: BorderRadius.circular(Ui.rInner),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              InitialsAvatar(name: contact.name, size: 36),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(contact.name, style: Txt.label.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
                    Text(subtitle, style: Txt.bodySoft.copyWith(fontSize: 12)),
                    if (where != null)
                      Row(
                        children: [
                          Icon(Icons.place_outlined, size: 13, color: Tone.violet.fg),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(where!, style: Txt.bodySoft.copyWith(fontSize: 12, color: Tone.violet.fg)),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              if (onPrivate != null)
                TextButton.icon(
                  onPressed: onPrivate,
                  icon: const Icon(Icons.lock_outline_rounded, size: 16),
                  label: const Text('Privado'),
                  style: TextButton.styleFrom(foregroundColor: Ui.ink),
                ),
            ],
          ),
          if (contact.keyChanged) ...[
            const SizedBox(height: 8),
            Text(
              '¡Su identidad ha cambiado! Puede haber reinstalado la app… o ser un impostor. '
              'Pídele su código en persona antes de fiarte.',
              style: Txt.bodySoft.copyWith(color: Tone.red.fg, fontSize: 13),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: onTrust,
                style: TextButton.styleFrom(foregroundColor: Tone.red.fg),
                child: const Text('Lo he comprobado: aceptar'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
