import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/brain.dart';
import '../../core/module.dart';
import '../../core/module_host.dart';
import '../../modules/sos/sos_module.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'emergency_card.dart';

String _hour(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// Botón de emergencia: ponerlo en marcha, ver qué ha salido de verdad y
/// dejarlo preparado antes de necesitarlo.
class SosScreen extends StatefulWidget {
  const SosScreen({super.key, required this.sos, this.dial = EmergencyCard.dial});
  final SosModule sos;

  /// Abre el teléfono con el número puesto (sin llamar). Se cambia en las pruebas.
  final Future<void> Function(String number) dial;

  /// Se llama desde la portada. Si el módulo no está, no hace nada.
  static Future<void> open(BuildContext context, ModuleHost host) async {
    final sos = host.modules.whereType<SosModule>().firstOrNull;
    if (sos == null) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SosScreen(sos: sos)));
  }

  /// El contacto de los primeros pasos. Lo guarda y pide el permiso de SMS, que
  /// allí ya se ha explicado: así no se pide en mitad de una emergencia.
  static Future<void> saveFirst(ModuleHost host, SosContact contact) async {
    final sos = host.modules.whereType<SosModule>().firstOrNull;
    if (sos == null || !sos.supported) throw const ModuleFailure('El botón de emergencia no está en este móvil.');
    await sos.addContact(contact);
    await sos.ask(SosPermission.sms);
  }

  @override
  State<SosScreen> createState() => _SosScreenState();
}

class _SosScreenState extends State<SosScreen> with WidgetsBindingObserver {
  SosModule get sos => widget.sos;

  /// Por qué no se ha podido empezar o parar.
  String? _problem;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Al volver de los ajustes de Android, los permisos pueden haber cambiado.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    if (!sos.supported) return;
    try {
      await sos.refresh();
    } on Exception {
      if (mounted) setState(() => _problem = 'No puedo leer el estado de la alarma.');
    }
  }

  Future<void> _save(SosSettings s) async {
    try {
      await sos.save(s);
    } on Exception {
      if (mounted) setState(() => _problem = 'No se ha podido guardar.');
    }
  }

  Future<void> _begin({bool drill = false}) async {
    setState(() => _problem = null);
    if (!sos.supported) {
      await widget.dial(sos.snapshot.value.can.number);
      return;
    }
    final problem = await sos.begin(drill: drill);
    if (mounted && problem != null) setState(() => _problem = problem);
  }

  Future<void> _stop() async {
    final s = sos.snapshot.value;
    bool? tell = true;
    // En la cuenta atrás y en un simulacro no hay nada que confirmar.
    if (!s.drill && s.phase == SosPhase.active) {
      tell = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('¿Estás bien de verdad?'),
          content: const Text('Si paras, dejo de mandar tu ubicación.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Seguir con la alarma')),
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Parar sin avisar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Parar y avisar de que estoy bien')),
          ],
        ),
      );
    }
    if (tell == null) return;
    final problem = await sos.stopAlarm(tellOk: tell);
    if (mounted) setState(() => _problem = problem);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: const Text('Emergencia'), backgroundColor: Ui.bg),
    body: ValueListenableBuilder<SosSnapshot>(
      valueListenable: sos.snapshot,
      builder: (context, s, _) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: [
          if (_problem != null) ...[
            _ProblemCard(text: _problem!, number: s.can.number, dial: widget.dial),
            const SizedBox(height: Ui.gap),
          ],
          if (s.running)
            _RunningCard(s: s, onSee: () => sos.open(SosOpen.screen), onStop: _stop)
          else ...[
            _StartCard(s: s, supported: sos.supported, onBegin: _begin),
            if (s.phase == SosPhase.ended && s.lines.isNotEmpty) ...[const SizedBox(height: Ui.gap), _LastCard(s: s)],
          ],
          if (sos.supported) ...[
            const SizedBox(height: Ui.gap),
            _ReadyCard(s: s, sos: sos),
            const SizedBox(height: Ui.gap),
            _ContactsCard(s: s, sos: sos, onSave: _save),
            const SizedBox(height: Ui.gap),
            if (!s.running) ...[
              _DrillCard(onDrill: () => _begin(drill: true)),
              const SizedBox(height: Ui.gap),
            ],
            _SettingsCard(settings: s.settings, onSave: _save),
            const SizedBox(height: Ui.gap),
            _ShortcutsCard(s: s, sos: sos),
          ],
          const SizedBox(height: Ui.gap),
          const _LimitsCard(),
        ],
      ),
    ),
  );
}

// ─────────────────────────────────────────────────────────── Empezar ──

class _StartCard extends StatelessWidget {
  const _StartCard({required this.s, required this.supported, required this.onBegin});
  final SosSnapshot s;
  final bool supported;
  final VoidCallback onBegin;

  /// Qué va a pasar, con lo que hay ahora mismo.
  static String plan(SosSnapshot s, {required bool supported}) {
    final phone = 'se abre el teléfono con el ${s.can.number}: llamar lo tocas tú';
    if (!supported) return 'En este móvil solo $phone.';
    final wait = s.settings.countdown == 0 ? 'Sin cuenta atrás' : '${s.settings.countdown} segundos para cancelar';
    final who = s.settings.texted;
    if (who.isEmpty) return '$wait. No tienes contactos: no sale ningún mensaje. Solo $phone.';
    final names = who.map((c) => c.name.isEmpty ? c.phone : c.name).join(', ');
    if (!s.can.sms) return '$wait. Falta el permiso de SMS: ahora mismo no saldría nada a $names. Sí $phone.';
    final call = s.settings.discreet ? 'En modo discreto no se abre el teléfono' : 'Luego $phone';
    return '$wait. SMS con tu ubicación a $names. $call.';
  }

  @override
  Widget build(BuildContext context) => SurfaceCard(
    child: Column(
      children: [
        const SizedBox(height: 8),
        SosHoldButton(onHeld: onBegin),
        const SizedBox(height: 16),
        Text('Mantén pulsado un segundo', style: Txt.title, textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Text(plan(s, supported: supported), style: Txt.bodySoft, textAlign: TextAlign.center),
      ],
    ),
  );
}

/// Botón grande que solo cuenta si se mantiene pulsado un segundo entero.
class SosHoldButton extends StatefulWidget {
  const SosHoldButton({super.key, required this.onHeld});
  final VoidCallback onHeld;

  static const hold = Duration(seconds: 1);

  @override
  State<SosHoldButton> createState() => _SosHoldButtonState();
}

class _SosHoldButtonState extends State<SosHoldButton> with SingleTickerProviderStateMixin {
  late final AnimationController _fill = AnimationController(vsync: this, duration: SosHoldButton.hold)
    ..addStatusListener((st) {
      if (st != AnimationStatus.completed) return;
      _fill.value = 0;
      unawaited(HapticFeedback.heavyImpact());
      widget.onHeld();
    });

  @override
  void dispose() {
    _fill.dispose();
    super.dispose();
  }

  Offset _from = Offset.zero;

  void _release() {
    if (_fill.isAnimating) _fill.reverse();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Pedir ayuda',
    hint: 'Mantén pulsado para empezar la cuenta atrás',
    // Con lector de pantalla, la pulsación larga del lector ya es deliberada.
    onLongPress: widget.onHeld,
    excludeSemantics: true,
    child: Listener(
      onPointerDown: (e) {
        _from = e.position;
        _fill.forward(from: 0);
      },
      // Quien arrastra está moviendo la página, no pidiendo ayuda.
      onPointerMove: (e) {
        if ((e.position - _from).distance > 30) _release();
      },
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: SizedBox.square(
        dimension: 208,
        child: AnimatedBuilder(
          animation: _fill,
          builder: (context, _) => Stack(
            alignment: Alignment.center,
            children: [
              SizedBox.square(
                dimension: 204,
                child: CircularProgressIndicator(
                  value: _fill.value,
                  strokeWidth: 10,
                  color: Tone.red.fg,
                  backgroundColor: Tone.red.bg,
                ),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(color: Color(0xFFC62828), shape: BoxShape.circle),
                child: SizedBox.square(
                  dimension: 172,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.notifications_active_rounded, size: 52, color: Colors.white),
                      SizedBox(height: 6),
                      // El círculo no crece: con letra grande, el texto se ajusta a él.
                      SizedBox(
                        width: 140,
                        height: 32,
                        child: FittedBox(
                          child: Text(
                            'Pedir ayuda',
                            style: TextStyle(
                              fontFamily: Ui.font,
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ProblemCard extends StatelessWidget {
  const _ProblemCard({required this.text, required this.number, required this.dial});
  final String text;
  final String number;
  final Future<void> Function(String) dial;

  @override
  Widget build(BuildContext context) => SurfaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, style: Txt.label.copyWith(color: Tone.red.fg, fontSize: 15)),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: () => dial(number),
          icon: const Icon(Icons.call_rounded),
          label: Text('Abrir el teléfono con el $number'),
        ),
      ],
    ),
  );
}

// ───────────────────────────────────────────────────────── En marcha ──

/// Lo que ha pasado con cada contacto, sin adornos.
String sosLineText(SosLine l, {required bool drill, required bool running}) {
  final sent = l.sentAt;
  if (drill && sent != null) return 'Simulado: no se ha enviado nada a ${l.name}';
  if (l.error.isNotEmpty) {
    final again = running ? ', reintento' : '';
    return sent == null
        ? 'No salió a ${l.name}: ${l.error}$again'
        : 'SMS enviado a ${l.name} ${_hour(sent)}. El siguiente no salió: ${l.error}$again';
  }
  if (sent == null) return running ? 'Enviando a ${l.name}' : 'No se envió nada a ${l.name}';
  final arrived = l.deliveredAt;
  return arrived != null && !arrived.isBefore(sent)
      ? 'SMS entregado a ${l.name} ${_hour(arrived)}'
      : 'SMS enviado a ${l.name} ${_hour(sent)}';
}

class _Lines extends StatelessWidget {
  const _Lines(this.s);
  final SosSnapshot s;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final l in s.lines)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                l.error.isNotEmpty
                    ? Icons.error_outline_rounded
                    : l.sentAt != null
                    ? Icons.check_rounded
                    : Icons.schedule_rounded,
                size: 18,
                color: l.error.isNotEmpty ? Tone.red.fg : Ui.inkSoft,
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(sosLineText(l, drill: s.drill, running: s.running), style: Txt.body)),
            ],
          ),
        ),
    ],
  );
}

class _RunningCard extends StatelessWidget {
  const _RunningCard({required this.s, required this.onSee, required this.onStop});
  final SosSnapshot s;
  final VoidCallback onSee;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final started = s.startedAt;
    final waiting = s.phase == SosPhase.countdown;
    final title = s.drill
        ? 'Simulacro en marcha'
        : waiting
        ? 'La alarma está a punto de empezar'
        : 'Alarma en marcha${started == null ? '' : ' desde las ${_hour(started)}'}';
    final fixAt = s.fixAt;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Txt.title.copyWith(color: Tone.red.fg)),
          const SizedBox(height: 6),
          Text(
            fixAt == null
                ? (s.can.locationOn ? 'Buscando tu posición.' : 'La ubicación del móvil está apagada.')
                : 'Tu posición: ±${(s.accuracyM ?? 0).round()} m, de las ${_hour(fixAt)}.',
            style: Txt.bodySoft,
          ),
          if (!waiting && s.lines.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Sin contactos: no ha salido ningún mensaje.', style: Txt.body),
            ),
          if (!waiting) _Lines(s),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: onSee,
            child: const Text('Ver la alarma, llamar o WhatsApp'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: onStop,
            child: Text(
              waiting
                  ? 'Cancelar'
                  : s.drill
                  ? 'Terminar el simulacro'
                  : 'Estoy bien, parar',
            ),
          ),
        ],
      ),
    );
  }
}

class _LastCard extends StatelessWidget {
  const _LastCard({required this.s});
  final SosSnapshot s;

  @override
  Widget build(BuildContext context) => SurfaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CardHeader(
          tag: TagPill(
            icon: Icons.history_rounded,
            label: s.drill ? 'Último simulacro' : 'Última alarma',
            tone: Tone.neutral,
          ),
          trailing: s.startedAt == null ? null : _hour(s.startedAt!),
        ),
        _Lines(s),
      ],
    ),
  );
}

// ─────────────────────────────────────────────────────────── Preparar ──

class _ReadyCard extends StatelessWidget {
  const _ReadyCard({required this.s, required this.sos});
  final SosSnapshot s;
  final SosModule sos;

  @override
  Widget build(BuildContext context) {
    final can = s.can;
    Future<void> sms() async {
      if (await sos.ask(SosPermission.sms) || !context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 12),
          content: const Text(
            'Sin este permiso no sale ningún SMS. Si Android dice «ajuste restringido», abre los datos de la app, '
            'toca los tres puntos y «Permitir ajustes restringidos», y vuelve a probar.',
          ),
          action: SnackBarAction(label: 'Abrir', onPressed: () => sos.open(SosOpen.app)),
        ),
      );
    }

    Future<void> askOr(SosPermission p, SosOpen otherwise) async {
      if (!await sos.ask(p)) await sos.open(otherwise);
    }

    // Lo que impide que funcione y lo que solo lo mejora van aparte.
    final must = <Widget>[
      if (s.settings.texted.isEmpty)
        const _Need(title: 'Alguien a quien avisar', why: 'Añade un contacto aquí abajo. Sin nadie, solo se abre el teléfono.'),
      if (!can.telephony)
        const _Need(title: 'Este móvil no puede enviar SMS', why: 'Solo se abrirá el teléfono y WhatsApp.')
      else if (!can.sim)
        const _Need(title: 'No hay SIM lista', why: 'Sin SIM no salen los SMS. En muchos países sí se puede llamar a emergencias.'),
      if (!can.sms && can.telephony)
        _Need(
          title: 'Permiso para enviar SMS',
          why: 'Es lo único que Android deja mandar solo. Solo se usa con la alarma en marcha, a tus contactos.',
          action: 'Dar permiso',
          onTap: sms,
        ),
      if (!can.location)
        _Need(
          title: 'Permiso de ubicación precisa',
          why: 'Para que sepan dónde estás. Se lee mientras dure la alarma.',
          action: 'Dar permiso',
          onTap: () => askOr(SosPermission.location, SosOpen.app),
        ),
      if (!can.locationOn)
        _Need(
          title: 'La ubicación del móvil está apagada',
          why: 'Android no deja que una app la encienda sola: déjala encendida.',
          action: 'Encenderla',
          onTap: () => sos.open(SosOpen.location),
        ),
      if (!can.notifications)
        _Need(
          title: 'Permiso de notificaciones',
          why: 'La alarma en marcha se ve y se para desde su notificación.',
          action: 'Dar permiso',
          onTap: () => askOr(SosPermission.notifications, SosOpen.app),
        ),
    ];
    final better = <Widget>[
      if (can.location && !can.background)
        _Need(
          title: 'Ubicación «Permitir siempre»',
          why: 'Opcional. Si el móvil se reinicia con la alarma puesta, puede seguir leyendo tu posición sin que lo toques.',
          action: 'Permitir',
          onTap: () => askOr(SosPermission.background, SosOpen.app),
        ),
      if (!can.battery)
        const _Need(
          title: 'Ahorro de batería puesto',
          why: 'Opcional. Quítaselo a Centinela en Salud: así Android la deja volver sola si la cierra.',
        ),
    ];
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            must.isEmpty ? 'El móvil está listo' : 'Falta para que funcione',
            style: Txt.title.copyWith(color: must.isEmpty ? null : Tone.red.fg),
          ),
          if (must.isEmpty && better.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Haz un simulacro para comprobarlo.', style: Txt.bodySoft),
            ),
          ...must,
          ...better,
        ],
      ),
    );
  }
}

class _Need extends StatelessWidget {
  const _Need({required this.title, required this.why, this.action, this.onTap});
  final String title;
  final String why;
  final String? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Txt.label.copyWith(fontSize: 15)),
        const SizedBox(height: 2),
        Text(why, style: Txt.bodySoft.copyWith(fontSize: 13)),
        if (action != null) ...[const SizedBox(height: 6), OutlinedButton(onPressed: onTap, child: Text(action!))],
      ],
    ),
  );
}

// ────────────────────────────────────────────────────────── Contactos ──

class _ContactsCard extends StatelessWidget {
  const _ContactsCard({required this.s, required this.sos, required this.onSave});
  final SosSnapshot s;
  final SosModule sos;
  final Future<void> Function(SosSettings) onSave;

  Future<void> _pick(BuildContext context) async {
    PickedContact? c;
    try {
      c = await sos.pickContact();
    } on Exception {
      if (context.mounted) await _edit(context);
      return;
    }
    if (c == null || !context.mounted) return;
    // Siempre se revisa antes de guardar: el prefijo puede no ser el que toca.
    await _edit(context, name: c.name, phone: c.phone ?? c.raw);
  }

  Future<void> _edit(BuildContext context, {String name = '', String phone = ''}) async {
    final added = await showDialog<SosContact>(
      context: context,
      builder: (_) => _ContactDialog(sos: sos, name: name, phone: phone),
    );
    if (added == null) return;
    await onSave(sos.snapshot.value.settings.withContact(added));
  }

  Future<void> _replace(SosContact old, SosContact? fresh) => onSave(
    s.settings.copyWith(
      contacts: [
        for (final c in s.settings.contacts)
          if (c.phone != old.phone) c else ?fresh,
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final list = s.settings.contacts;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('A quién aviso', style: Txt.title),
          const SizedBox(height: 4),
          Text(
            list.isEmpty
                ? 'Nadie todavía. Elige a personas que cojan el teléfono a cualquier hora.'
                : 'Diles que un SMS tuyo que empiece por «SOS» va en serio. Los números no salen de este móvil.',
            style: Txt.bodySoft.copyWith(fontSize: 13),
          ),
          for (final c in list)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                children: [
                  InitialsAvatar(name: c.name.isEmpty ? '?' : c.name, size: 36),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(c.name.isEmpty ? c.phone : c.name, style: Txt.label.copyWith(fontSize: 15)),
                        Text(c.phone, style: Txt.bodySoft.copyWith(fontSize: 12)),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            _Toggle('SMS', c.sms, (v) => _replace(c, _with(c, sms: v))),
                            _Toggle('WhatsApp', c.whatsapp, (v) => _replace(c, _with(c, whatsapp: v))),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Quitar a ${c.name}',
                    onPressed: () => _replace(c, null),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 14),
          if (list.length >= SosSettings.maxContacts)
            Text('Hasta ${SosSettings.maxContacts} contactos: con más, los SMS tardan en salir.', style: Txt.bodySoft)
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () => _pick(context),
                  icon: const Icon(Icons.person_add_alt_rounded, size: 18),
                  label: const Text('Elegir de la agenda'),
                ),
                OutlinedButton(onPressed: () => _edit(context), child: const Text('Escribirlo')),
              ],
            ),
        ],
      ),
    );
  }

  static SosContact _with(SosContact c, {bool? sms, bool? whatsapp}) =>
      SosContact(name: c.name, phone: c.phone, sms: sms ?? c.sms, whatsapp: whatsapp ?? c.whatsapp);
}

class _Toggle extends StatelessWidget {
  const _Toggle(this.label, this.on, this.onChanged);
  final String label;
  final bool on;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    toggled: on,
    child: SoftChip(
      icon: on ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
      iconColor: on ? Ui.ink : null,
      label: label,
      onTap: () => onChanged(!on),
    ),
  );
}

class _ContactDialog extends StatefulWidget {
  const _ContactDialog({required this.sos, required this.name, required this.phone});
  final SosModule sos;
  final String name;
  final String phone;

  @override
  State<_ContactDialog> createState() => _ContactDialogState();
}

class _ContactDialogState extends State<_ContactDialog> {
  late final _name = TextEditingController(text: widget.name);
  late final _phone = TextEditingController(text: widget.phone);
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    String? phone;
    try {
      phone = await widget.sos.normalize(_phone.text.trim());
    } on Exception {
      phone = null;
    }
    if (!mounted) return;
    if (phone == null) {
      setState(() => _error = 'Escríbelo con el prefijo del país: +32, +34…');
      return;
    }
    Navigator.pop(context, SosContact(name: _name.text.trim(), phone: phone));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Contacto de emergencia'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _name,
          maxLength: 30,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Nombre', counterText: ''),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(labelText: 'Teléfono, con prefijo', hintText: '+32…', errorText: _error, errorMaxLines: 2),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
      FilledButton(onPressed: _save, child: const Text('Guardar')),
    ],
  );
}

// ───────────────────────────────────────────────── Simulacro y ajustes ──

class _DrillCard extends StatelessWidget {
  const _DrillCard({required this.onDrill});
  final VoidCallback onDrill;

  @override
  Widget build(BuildContext context) => SurfaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Simulacro', style: Txt.title),
        const SizedBox(height: 4),
        Text('Recorre todo como si fuera verdad, sin enviar nada ni llamar a nadie.', style: Txt.bodySoft),
        const SizedBox(height: 10),
        OutlinedButton(onPressed: onDrill, child: const Text('Hacer un simulacro')),
      ],
    ),
  );
}

class _SettingsCard extends StatefulWidget {
  const _SettingsCard({required this.settings, required this.onSave});
  final SosSettings settings;
  final Future<void> Function(SosSettings) onSave;

  @override
  State<_SettingsCard> createState() => _SettingsCardState();
}

class _SettingsCardState extends State<_SettingsCard> {
  late final _name = TextEditingController(text: widget.settings.name);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    // Se guarda al salir del campo, no a cada letra.
    _focus.addListener(() {
      if (!_focus.hasFocus) _saveName();
    });
  }

  @override
  void didUpdateWidget(_SettingsCard old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && old.settings.name != widget.settings.name) _name.text = widget.settings.name;
  }

  @override
  void dispose() {
    _focus.dispose();
    _name.dispose();
    super.dispose();
  }

  void _saveName() {
    final n = _name.text.trim();
    if (n != widget.settings.name) unawaited(widget.onSave(widget.settings.copyWith(name: n)));
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.settings;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Ajustes', style: Txt.title),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            focusNode: _focus,
            maxLength: 30,
            textCapitalization: TextCapitalization.words,
            onSubmitted: (_) => _saveName(),
            decoration: const InputDecoration(
              labelText: 'Tu nombre en el mensaje',
              hintText: 'Como te conocen tus contactos',
              counterText: '',
            ),
          ),
          const SizedBox(height: 16),
          _Choices(
            title: 'Tiempo para cancelar',
            options: {for (final n in SosSettings.countdowns) n: n == 0 ? 'Nada' : '$n s'},
            value: v.countdown,
            onChanged: (n) => widget.onSave(v.copyWith(countdown: n)),
          ),
          _Choices(
            title: 'Idioma de los mensajes',
            options: SosSettings.languages,
            value: v.lang,
            onChanged: (l) => widget.onSave(v.copyWith(lang: l)),
          ),
          _Choices(
            title: 'Tope de SMS de actualización al día',
            options: {for (final n in SosSettings.caps) n: '$n'},
            value: v.dailyCap,
            onChanged: (n) => widget.onSave(v.copyWith(dailyCap: n)),
          ),
          Text(
            'Mando tu posición si te mueves más de 200 m, y si no cada 10 minutos la primera hora y luego cada 30. '
            'Tu operador puede cobrarte cada SMS. El primer aviso, los de batería y «Estoy bien» salen aunque se pase el tope.',
            style: Txt.bodySoft.copyWith(fontSize: 13),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: v.discreet,
            onChanged: (b) => widget.onSave(v.copyWith(discreet: b)),
            title: Text('Modo discreto', style: Txt.label.copyWith(fontSize: 15)),
            subtitle: Text(
              'Para quien no pueda delatarse: sin vibrar, pantalla casi negra que se quita sola, notificación sin '
              'explicar qué es y sin abrir el teléfono.',
              style: Txt.bodySoft.copyWith(fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

class _Choices<T> extends StatelessWidget {
  const _Choices({required this.title, required this.options, required this.value, required this.onChanged});
  final String title;
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Txt.label.copyWith(fontSize: 15)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final MapEntry(key: k, value: label) in options.entries)
              Semantics(
                selected: k == value,
                child: SoftChip(
                  icon: k == value ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                  iconColor: k == value ? Ui.ink : null,
                  label: label,
                  onTap: () => onChanged(k),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

// ───────────────────────────────────────────────────── Accesos y límites ──

class _ShortcutsCard extends StatelessWidget {
  const _ShortcutsCard({required this.s, required this.sos});
  final SosSnapshot s;
  final SosModule sos;

  @override
  Widget build(BuildContext context) => SurfaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Tenerlo a mano', style: Txt.title),
        const SizedBox(height: 4),
        Text(
          'También manteniendo pulsado el icono de Centinela. Todos abren la cuenta atrás, así un toque por error se cancela.',
          style: Txt.bodySoft.copyWith(fontSize: 13),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton(
              onPressed: () => sos.open(SosOpen.widget),
              child: Text(s.can.widget ? 'Poner otro widget' : 'Poner el widget en el inicio'),
            ),
            OutlinedButton(onPressed: () => sos.open(SosOpen.tile), child: const Text('Añadir al panel rápido')),
          ],
        ),
        const SizedBox(height: 16),
        Text('Pulsar 5 veces el botón de encendido', style: Txt.label.copyWith(fontSize: 15)),
        const SizedBox(height: 2),
        Text(
          'Android no deja que una app use ese botón, pero trae su propio SOS, y ese sí puede llamar solo a emergencias. '
          'Actívalo en Ajustes, «Seguridad y emergencia», «SOS de emergencia». En algunos móviles tiene otro nombre: '
          'busca «SOS» en Ajustes. Funciona aparte de este botón: pon allí también a tus contactos.',
          style: Txt.bodySoft.copyWith(fontSize: 13),
        ),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: () => sos.open(SosOpen.settings), child: const Text('Abrir los ajustes de Android')),
      ],
    ),
  );
}

class _LimitsCard extends StatelessWidget {
  const _LimitsCard();

  static const items = [
    'Un SMS puede tardar o no llegar. «Enviado» quiere decir que salió de tu móvil; «entregado», que llegó al otro.',
    'La llamada la tocas tú: Android no deja que una app llame sola a emergencias.',
    'WhatsApp se abre con el mensaje escrito, contacto a contacto. Enviar lo tocas tú.',
    'Si el móvil se apaga, la alarma sigue cuando lo enciendas y lo desbloquees por primera vez.',
    'Si fuerzas el cierre de Centinela en los ajustes de Android, la alarma se para hasta que abras la app.',
  ];

  @override
  Widget build(BuildContext context) => SurfaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Lo que no puede hacer', style: Txt.title),
        for (final t in items)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(t, style: Txt.bodySoft.copyWith(fontSize: 13)),
          ),
      ],
    ),
  );
}
