import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'family_plan_sheet.dart';
import 'group_settings_sheet.dart';
import 'people_sheet.dart';

/// Chat del grupo por la malla (Bluetooth y, si hay nodo, LoRa).
class GroupScreen extends StatefulWidget {
  const GroupScreen({super.key, required this.board, required this.bus, this.now = DateTime.now});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  static Future<void> open(
    BuildContext context, {
    required Blackboard board,
    required EventBus bus,
    DateTime Function() now = DateTime.now,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        backgroundColor: Ui.bg,
        appBar: AppBar(title: const Text('Grupo'), backgroundColor: Ui.bg),
        body: ListenableBuilder(
          listenable: board,
          builder: (_, _) => GroupScreen(board: board, bus: bus, now: now),
        ),
      ),
    ),
  );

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

  /// Destinatario de un mensaje privado; null = al grupo.
  MeshContact? _to;

  void _send() {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    final to = _to;
    widget.bus.publish(
      to == null
          ? MeshSendText(source: 'ui', at: widget.now(), text: t)
          : MeshSendDirect(source: 'ui', at: widget.now(), toNode: to.nodeId, text: t),
    );
    _text.clear();
  }

  void _openPeople(MeshIdentity me) => PeopleSheet.show(
    context,
    me: me,
    contacts: widget.board.latest<MeshContacts>()?.contacts ?? const [],
    positions: PeopleSheet.latestPositions(widget.board.recent<PeerPosition>()),
    myPoint: widget.board.latest<LocationFix>()?.point,
    bus: widget.bus,
    onPrivate: (c) {
      setState(() => _to = c);
      _focus.requestFocus();
    },
  );

  Future<void> _askSos() async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Enviar SOS al grupo?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Llegará como alerta crítica a todos los móviles del grupo, con tu última posición GPS, '
              'y se repetirá cada 2 minutos hasta que lo canceles.',
              style: Txt.bodySoft,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: note,
              maxLength: 120,
              style: Txt.body,
              decoration: InputDecoration(
                hintText: 'Qué pasa y dónde (opcional)',
                hintStyle: Txt.body.copyWith(color: Ui.inkFaint),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Tone.red.fg),
            child: const Text('Enviar SOS'),
          ),
        ],
      ),
    );
    if (ok == true) {
      widget.bus.publish(MeshSos(source: 'ui', at: widget.now(), active: true, note: note.text));
    }
  }

  void _fill(String text) {
    _text
      ..text = text
      ..selection = TextSelection.collapsed(offset: text.length);
    _focus.requestFocus();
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
              IconSquare(icon: Icons.hub_outlined, color: Ui.card, iconColor: Ui.inkSoft, size: 56),
              const SizedBox(height: 16),
              Text('La malla no está activa', style: Txt.title),
              const SizedBox(height: 6),
              Text('Míralo en Ajustes, Módulos.', style: Txt.bodySoft, textAlign: TextAlign.center),
            ],
          ),
        ),
      );
    }

    final peers = b.latest<MeshPeers>()?.count ?? 0;
    final links = b.recent<MeshLink>();
    final lora = links.where((l) => l.transport == 'lora').firstOrNull;
    final wifi = links.where((l) => l.transport == 'wifi').firstOrNull;
    final messages = b.recent<MeshMessage>(); // del más nuevo al más viejo
    final sosState = b.latest<MeshSosState>();
    final mySos = sosState?.active == true;
    final sosSent = sosState?.sentCount ?? 0;
    final activeSos = _activeSos(b.recent<PeerAlert>(since: const Duration(minutes: 15)));

    // Pases de lista de otros, de la última hora, que aún no he contestado.
    final answered = {for (final a in b.recent<MeshRollCallAnswer>()) a.requestId};
    final pending = {
      // del más viejo al más nuevo: queda el último de cada persona
      for (final r in b.recent<MeshRollCallRequest>(since: const Duration(hours: 1)).reversed) r.fromNode: r,
    }.values.where((r) => !answered.contains(r.requestId)).toList();
    // Mi último pase de lista (si es de la última hora) y sus respuestas.
    final myCall = b.recent<MeshRollCallState>(since: const Duration(hours: 1)).firstOrNull;
    final checkIn = b.latest<MeshCheckInState>();

    // Quién ha confirmado cada mensaje mío (✓✓).
    final receivedBy = <String, Set<String>>{};
    for (final d in b.recent<MeshDelivered>()) {
      receivedBy.putIfAbsent(d.messageId, () => {}).add(d.byName);
    }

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
          IconButton(
            tooltip: 'SOS',
            onPressed: mySos ? null : _askSos,
            style: IconButton.styleFrom(backgroundColor: Tone.red.fg, foregroundColor: Colors.white),
            icon: const Icon(Icons.sos_rounded, size: 20),
          ),
          const SizedBox(width: 4),
          RoundOutlineButton(
            icon: Icons.people_alt_outlined,
            tooltip: 'Personas del grupo',
            onPressed: () => _openPeople(me),
          ),
          const SizedBox(width: 4),
          RoundOutlineButton(
            icon: Icons.settings_outlined,
            tooltip: 'Ajustes del grupo',
            onPressed: () => GroupSettingsSheet.show(context, me, widget.bus),
          ),
        ],
      ),
    );

    // SOS propio activo, o de alguien del grupo en los últimos 15 minutos.
    final banners = <Widget>[
      if (mySos)
        _Banner(
          tone: Tone.red,
          icon: Icons.sos_rounded,
          text: 'SOS activo · enviado $sosSent ${sosSent == 1 ? 'vez' : 'veces'}. '
              'Se repite cada 2 min.',
          action: 'Cancelar',
          onAction: () => widget.bus.publish(MeshSos(source: 'ui', at: widget.now(), active: false)),
        ),
      for (final s in activeSos)
        _Banner(
          tone: Tone.red,
          icon: Icons.warning_amber_rounded,
          text: '${s.fromName} pide ayuda: ${s.body} (${PeopleSheet.ago(s.at, widget.now())}, '
              '${s.hops} ${s.hops == 1 ? 'salto' : 'saltos'})',
        ),
      for (final r in pending)
        _Banner(
          tone: Tone.violet,
          icon: Icons.fact_check_outlined,
          text: '${r.fromName} pasa lista: ¿estás bien?',
          action: 'Estoy bien',
          onAction: () => _answer(r, true),
          action2: 'Ayuda',
          onAction2: () => _answer(r, false),
        ),
      if (myCall != null) _rollCallBanner(myCall, b.recent<MeshRollCallReply>()),
      if (checkIn != null && checkIn.armed)
        _Banner(
          tone: Tone.amber,
          icon: Icons.timer_outlined,
          text: 'Aviso si no respondo: confirma antes de las ${fmtClock(checkIn.deadline!)} '
              'o se enviará un SOS con tu posición.',
          action: 'Estoy bien',
          onAction: () => widget.bus.publish(MeshCheckIn(source: 'ui', at: widget.now(), interval: checkIn.interval)),
        ),
    ];

    final status = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          SoftChip(
            icon: me.keyFingerprint == null ? Icons.lock_open_rounded : Icons.lock_rounded,
            iconColor: me.keyFingerprint == null ? Tone.amber.fg : Tone.green.fg,
            label: me.keyFingerprint == null ? 'Sin cifrar' : 'Cifrado · ${me.keyFingerprint}',
            onTap: () => GroupSettingsSheet.show(context, me, widget.bus),
          ),
          SoftChip(
            icon: Icons.groups_rounded,
            iconColor: peers > 0 ? Tone.green.fg : null,
            label: '$peers ${peers == 1 ? 'móvil' : 'móviles'} al alcance',
          ),
          SoftChip(
            icon: Icons.fact_check_outlined,
            label: 'Pasar lista',
            onTap: () => widget.bus.publish(MeshRollCall(source: 'ui', at: widget.now())),
          ),
          SoftChip(
            icon: Icons.family_restroom_rounded,
            label: 'Plan familiar',
            onTap: () => FamilyPlanSheet.show(context, widget.board, widget.bus, widget.now),
          ),
          SoftChip(
            icon: Icons.timer_outlined,
            iconColor: checkIn?.armed == true ? Tone.amber.fg : null,
            label: checkIn?.armed == true ? 'Aviso activo' : 'Aviso si no respondo',
            onTap: () => _checkInSheet(checkIn),
          ),
          if (wifi != null)
            SoftChip(
              icon: wifi.connected ? Icons.wifi_rounded : Icons.wifi_off_rounded,
              iconColor: wifi.connected ? Tone.green.fg : null,
              label: wifi.connected ? 'Wi-Fi Aware activo' : 'Wi-Fi Aware: ${wifi.detail}',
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

    final to = _to;
    final prompt = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (to != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: InputChip(
                avatar: const Icon(Icons.lock_outline_rounded, size: 16),
                label: Text('Privado para ${to.name}'),
                onDeleted: () => setState(() => _to = null),
                deleteButtonTooltipMessage: 'Volver al grupo',
              ),
            ),
          ),
        PromptBar(
          controller: _text,
          focusNode: _focus,
          hint: to == null ? 'Escribe al grupo…' : 'Escribe a ${to.name} en privado…',
          leading: to == null ? Icons.chat_bubble_outline : Icons.lock_outline_rounded,
          maxLength: 280,
          onSend: _send,
        ),
      ],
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
          for (final w in banners) Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 0), child: w),
          Expanded(
            child: messages.isEmpty
                ? Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: 24),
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
                                  'Llega a los móviles a tu alcance y salta hasta 7 veces, sin cobertura. '
                                  'Si alguien no está cerca, le llegará cuando se cruce con el grupo.',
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
                          itemBuilder: (_, i) => _Bubble(messages[i], receivedBy[messages[i].id]),
                        ),
                      ),
                      suggestions,
                      Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 16), child: prompt),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  void _answer(MeshRollCallRequest r, bool ok) => widget.bus.publish(
    MeshRollCallAnswer(source: 'ui', at: widget.now(), requestId: r.requestId, toNode: r.fromNode, ok: ok),
  );

  Widget _rollCallBanner(MeshRollCallState call, List<MeshRollCallReply> allReplies) {
    final replies = {
      for (final r in allReplies.reversed) // del más viejo al más nuevo: gana la última respuesta
        if (r.requestId == call.requestId) r.byNode: r,
    };
    final ok = replies.values.where((r) => r.ok).length;
    final help = replies.values.where((r) => !r.ok).map((r) => r.byName).toList();
    final silent = [for (final c in call.asked) if (!replies.containsKey(c.nodeId)) c.name];
    final parts = [
      '$ok bien',
      if (help.isNotEmpty) '${help.join(', ')} ${help.length == 1 ? 'necesita' : 'necesitan'} ayuda',
      if (silent.isNotEmpty) '${silent.length} sin responder (${silent.join(', ')})',
    ];
    return _Banner(
      tone: help.isNotEmpty ? Tone.red : Tone.green,
      icon: Icons.fact_check_outlined,
      text: 'Pase de lista (${PeopleSheet.ago(call.at, widget.now())}): ${parts.join(' · ')}',
    );
  }

  void _checkInSheet(MeshCheckInState? state) {
    const options = [Duration(minutes: 30), Duration(hours: 1), Duration(hours: 2), Duration(hours: 4), Duration(hours: 8)];
    String label(Duration d) => d.inMinutes < 60 ? '${d.inMinutes} min' : '${d.inHours} h';
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Aviso si no respondo', style: Txt.title),
            const SizedBox(height: 6),
            Text(
              'Si no confirmas que estás bien antes del plazo, el móvil enviará solo un SOS al grupo con tu '
              'última posición. Te avisa 10 minutos antes. Útil si sales solo o vas a un sitio con riesgo.',
              style: Txt.bodySoft,
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final d in options)
                  SoftChip(
                    icon: Icons.timer_outlined,
                    label: 'Cada ${label(d)}',
                    onTap: () {
                      widget.bus.publish(MeshCheckIn(source: 'ui', at: widget.now(), interval: d));
                      Navigator.pop(ctx);
                    },
                  ),
              ],
            ),
            if (state?.armed == true) ...[
              const SizedBox(height: 12),
              TextButton(
                onPressed: () {
                  widget.bus.publish(MeshCheckIn(source: 'ui', at: widget.now()));
                  Navigator.pop(ctx);
                },
                style: TextButton.styleFrom(foregroundColor: Tone.red.fg),
                child: const Text('Desactivar el aviso'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// SOS de otros aún activos: el último de cada persona, si no lo canceló.
  static List<PeerAlert> _activeSos(List<PeerAlert> recent) {
    final last = <String, PeerAlert>{};
    for (final a in recent.where((a) => a.sos)) {
      last.putIfAbsent(a.fromNode ?? a.fromName, () => a); // vienen del más nuevo al más viejo
    }
    return [for (final a in last.values) if (a.level == AlertLevel.critical) a];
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
  const _Bubble(this.m, this.receivedBy);
  final MeshMessage m;

  /// Quién ha confirmado este mensaje (solo los míos).
  final Set<String>? receivedBy;

  String get _status {
    final n = receivedBy?.length ?? 0;
    if (m.isPrivate) return n > 0 ? '✓✓ entregado' : '✓ enviado';
    if (n == 0) return '✓ enviado';
    if (n == 1) return '✓✓ lo ha recibido ${receivedBy!.first}';
    return '✓✓ lo han recibido $n';
  }

  @override
  Widget build(BuildContext context) {
    final mine = m.outgoing;
    final soft = mine ? Ui.onInk.withValues(alpha: 0.55) : Ui.inkFaint;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 300),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(
          color: mine ? Ui.ink : (m.verified ? Ui.card : Tone.red.bg),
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
            if (m.isPrivate)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_outline_rounded, size: 12, color: mine ? soft : Tone.violet.fg),
                  const SizedBox(width: 4),
                  Text(
                    mine ? 'Privado para ${m.toName ?? 'contacto'}' : 'Privado de ${m.fromName}',
                    style: Txt.caption.copyWith(letterSpacing: 0, color: mine ? soft : Tone.violet.fg),
                  ),
                ],
              )
            else if (!mine)
              Text(
                m.fromName,
                style: Txt.label.copyWith(fontSize: 12, color: Tone.violet.fg, fontWeight: FontWeight.w600),
              ),
            if (!m.verified)
              Text(
                '⚠ Identidad distinta a la conocida: puede ser un impostor.',
                style: Txt.caption.copyWith(letterSpacing: 0, color: Tone.red.fg),
              ),
            Text(m.text, style: Txt.body.copyWith(color: mine ? Ui.onInk : Ui.ink)),
            const SizedBox(height: 3),
            Text(
              mine
                  ? '$_status · ${fmtClock(m.at)}'
                  : '${m.hops} ${m.hops == 1 ? 'salto' : 'saltos'} · ${fmtClock(m.at)}',
              style: Txt.caption.copyWith(letterSpacing: 0, fontWeight: FontWeight.w500, color: soft),
            ),
          ],
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.tone,
    required this.icon,
    required this.text,
    this.action,
    this.onAction,
    this.action2,
    this.onAction2,
  });
  final Tone tone;
  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;
  final String? action2;
  final VoidCallback? onAction2;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(color: tone.bg, borderRadius: BorderRadius.circular(Ui.rInner)),
      child: Row(
        children: [
          Icon(icon, size: 20, color: tone.fg),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: Txt.body.copyWith(color: tone.fg, fontSize: 13))),
          if (action2 != null)
            TextButton(
              onPressed: onAction2,
              style: TextButton.styleFrom(foregroundColor: tone.fg),
              child: Text(action2!),
            ),
          if (action != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(foregroundColor: tone.fg),
              child: Text(action!),
            ),
        ],
      ),
    );
  }
}
