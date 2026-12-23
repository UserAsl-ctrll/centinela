import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../../core/family_message.dart';
import '../../core/family_plan.dart';
import '../../core/situation.dart';
import '../../core/today.dart';
import '../translate/translations.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'family_plan_sheet.dart';

typedef ShareText = Future<void> Function(String text);

/// Avisar a la familia. Centinela escribe el borrador; la persona lo lee, lo
/// cambia y pulsa. Nada sale del móvil sin ese toque.
class FamilyMessageSheet extends StatefulWidget {
  const FamilyMessageSheet._({
    required this.board,
    required this.bus,
    required this.now,
    required this.share,
    this.situation,
    this.partial = false,
    this.fine = false,
  });

  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;
  final ShareText share;

  /// De qué se avisa; null: «hoy no hay que hacer nada».
  final Situation? situation;

  /// Hay capas a ciegas: el mensaje de calma lo dice.
  final bool partial;

  /// Es un «Estoy bien».
  final bool fine;

  static Future<void> systemShare(String text) async => SharePlus.instance.share(ShareParams(text: text));

  static Future<void> _show(BuildContext context, FamilyMessageSheet sheet) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Ui.bg,
    builder: (_) => sheet,
  );

  static Future<void> show(
    BuildContext context, {
    required Blackboard board,
    required EventBus bus,
    required DateTime Function() now,
    Situation? situation,
    bool partial = false,
    ShareText share = systemShare,
  }) => _show(
    context,
    FamilyMessageSheet._(board: board, bus: bus, now: now, share: share, situation: situation, partial: partial),
  );

  /// «Estoy bien», con la posición apagada.
  static Future<void> showFine(
    BuildContext context, {
    required Blackboard board,
    required EventBus bus,
    required DateTime Function() now,
    ShareText share = systemShare,
  }) => _show(context, FamilyMessageSheet._(board: board, bus: bus, now: now, share: share, fine: true));

  @override
  State<FamilyMessageSheet> createState() => _FamilyMessageSheetState();
}

class _FamilyMessageSheetState extends State<FamilyMessageSheet> {
  /// El último idioma elegido se queda para la próxima vez.
  static MessageLang _last = MessageLang.es;

  final _text = TextEditingController();
  MessageLang _lang = _last;
  FamilyPlan _plan = const FamilyPlan();
  late bool _withPlan = !widget.fine && (widget.situation?.tier.index ?? 0) >= ActionTier.prepare.index;
  bool _withPlace = false;
  bool _edited = false;

  /// Lo que la persona había escrito antes de cambiar idioma u opciones.
  String? _mine;
  String? _note;

  @override
  void initState() {
    super.initState();
    _write();
    if (widget.board.latest<FamilyPlanChanged>()?.plan case final p?) {
      _plan = p;
      _write();
    } else {
      _loadPlan();
    }
  }

  Future<void> _loadPlan() async {
    final p = await FamilyPlanStore.load();
    if (!mounted || p.isEmpty) return;
    setState(() {
      _plan = p;
      if (!_edited) _write();
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  LocationFix? get _fix => widget.board.latest<LocationFix>();

  void _write() {
    final plan = _withPlan ? _plan : const FamilyPlan();
    final s = widget.situation;
    _text.text = widget.fine
        ? FamilyMessage.imFine(lang: _lang, now: widget.now(), where: _withPlace ? _fix : null, plan: plan)
        : s == null
        ? FamilyMessage.calm(lang: _lang, now: widget.now(), partial: widget.partial, plan: plan)
        : FamilyMessage.situation(s, lang: _lang, now: widget.now(), plan: plan, title: Translations.es(s.title));
    _edited = false;
  }

  void _set(VoidCallback change) => setState(() {
    if (_edited) _mine = _text.text;
    change();
    _write();
  });

  Future<void> _share() async {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    try {
      await widget.share(t);
    } catch (_) {
      if (mounted) setState(() => _note = 'No se pudo abrir el menú de compartir. Copia el texto y pégalo en tu chat.');
    }
  }

  void _mesh() {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    widget.bus.publish(MeshSendText(source: 'ui', at: widget.now(), text: t));
    setState(() => _note = 'Mandado al grupo por la malla. Verás en Grupo quién lo recibe.');
  }

  @override
  Widget build(BuildContext context) {
    final mesh = widget.board.latest<MeshIdentity>() != null;
    final fix = _fix;
    final hasPlan = !_plan.isEmpty;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.fine ? 'Estoy bien' : 'Avisar a mi familia', style: Txt.title),
            const SizedBox(height: 6),
            Text('Es un borrador. Léelo, cámbialo si quieres y elige a quién. No se envía nada hasta que pulses.', style: Txt.body),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final l in MessageLang.values)
                  ChoiceChip(label: Text(l.label), selected: _lang == l, onSelected: (_) => _set(() => _last = _lang = l)),
              ],
            ),
            const SizedBox(height: 10),
            DecoratedBox(
              decoration: BoxDecoration(color: Ui.card, borderRadius: BorderRadius.circular(Ui.rInner)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: TextField(
                  key: const Key('family-message'),
                  controller: _text,
                  onChanged: (_) => _edited = true,
                  minLines: 4,
                  maxLines: null,
                  style: Txt.body.copyWith(fontSize: 15),
                  decoration: const InputDecoration(hintText: 'Escribe tu mensaje'),
                ),
              ),
            ),
            if (_mine case final m?)
              TextButton(
                onPressed: () => setState(() {
                  _text.text = m;
                  _mine = null;
                  _edited = true;
                }),
                child: const Text('Recuperar lo que habías escrito'),
              ),
            if (_lang != MessageLang.es && widget.situation != null) ...[
              const SizedBox(height: 8),
              Text(
                'El título y los consejos propios de esta situación están en español. Aquí va la versión general: repásala antes de enviar.',
                style: Txt.bodySoft,
              ),
            ],
            const SizedBox(height: 6),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _withPlan && hasPlan,
              title: Text('Incluir nuestro plan', style: Txt.label.copyWith(fontSize: 15)),
              subtitle: Text(
                hasPlan ? 'Punto de encuentro y a quién avisar.' : 'Aún no tenéis plan. Se pone en Preparar.',
                style: Txt.bodySoft,
              ),
              onChanged: hasPlan ? (v) => _set(() => _withPlan = v) : null,
            ),
            if (widget.fine)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _withPlace && fix != null,
                title: Text('Decir dónde estoy', style: Txt.label.copyWith(fontSize: 15)),
                subtitle: Text(
                  fix == null
                      ? 'Todavía no hay posición.'
                      : 'Posición de ${SituationText.ago(fix.at, widget.now())}, con ${fix.accuracyM.round()} m de margen. La verá quien reciba el mensaje.',
                  style: Txt.bodySoft,
                ),
                onChanged: fix == null ? null : (v) => _set(() => _withPlace = v),
              ),
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: _share,
              icon: const Icon(Icons.send_rounded),
              label: const Text('Elegir a quién'),
            ),
            if (mesh) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: _mesh,
                icon: const Icon(Icons.forum_outlined),
                label: const Text('Mandar al grupo sin red'),
              ),
            ],
            if (_note case final n?) ...[
              const SizedBox(height: 10),
              Semantics(liveRegion: true, child: Text(n, style: Txt.body)),
            ],
          ],
        ),
      ),
    );
  }
}
