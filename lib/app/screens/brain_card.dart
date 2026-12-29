import 'package:material_ui/material_ui.dart';

import '../../core/ai.dart';
import '../../core/blackboard.dart';
import '../../core/brain.dart';
import '../../core/event_bus.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';

/// Lo que se dice de la inteligencia, igual en todas las pantallas y sin
/// nombres de modelos.
abstract final class BrainText {
  static const pitch = 'Lee cientos de medios, compara versiones y te dice qué hacer.';
  static const local = 'Funciona dentro de tu móvil: tus datos no salen. Si busca en Internet, solo envía lo que busca.';
  /// Donde no cabe el modelo que analiza: se dice, no se promete lo mismo.
  static const light =
      'En este móvil cabe la parte ligera: agrupa noticias y busca por significado. '
      'El análisis sale de reglas: la completa pide 8 GB de memoria.';
  static const lost =
      'Te quedas sin la comparación de versiones ni las búsquedas. Las fuentes, los avisos y los consejos siguen igual.';

  static bool on(BrainPhase? p) => p == BrainPhase.ready || p == BrainPhase.working;

  /// Lo que ocupa, si se sabe.
  static String size(BrainState? s) {
    final b = s?.downloadBytes ?? 0;
    if (b <= 0) {
      // Aún no se sabe qué elegirá para este móvil: lo de los recomendados.
      final guess = [
        for (final m in AiCatalog.all)
          if (m.available && m.recommended && (m.task == AiTask.intel || m.task == AiTask.search)) m.sizeBytes,
      ].fold<int>(0, (a, b) => a + b);
      return 'Puede ocupar unos ${fmt1(guess / (1 << 30))} GB, según tu móvil: mejor con wifi.';
    }
    const gb = 1 << 30;
    final n = b >= gb ~/ 10 ? '${fmt1(b / gb)} GB' : fmtBytes(b);
    return 'Ocupa unos $n: mejor con wifi.';
  }

  /// La línea pequeña de la portada cuando ya funciona.
  static String line(BrainState s) => s.line.trim().isNotEmpty
      ? s.line.trim()
      : s.readToday > 0
      ? 'Hoy ha leído ${s.readToday} titulares'
      : 'Inteligencia activa';
}

/// Activar la inteligencia: la misma tarjeta en la portada, en el primer
/// arranque y en Ajustes. Un solo botón; después, cómo va.
class BrainCard extends StatefulWidget {
  const BrainCard({super.key, required this.board, required this.bus, required this.now, this.onActivate});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  /// En el primer arranque aún no hay quien reciba la orden: se guarda.
  final VoidCallback? onActivate;

  @override
  State<BrainCard> createState() => _BrainCardState();
}

class _BrainCardState extends State<BrainCard> {
  /// Cuándo se pulsó, mientras no haya respuesta. Pasado un rato vuelve el
  /// botón: mejor eso que un «Empezando…» eterno.
  DateTime? _askedAt;

  bool get _asked =>
      _askedAt != null &&
      (widget.onActivate != null || widget.now().difference(_askedAt!) < const Duration(minutes: 1));

  void _activate({bool onMobileData = false}) {
    setState(() => _askedAt = widget.now());
    if (widget.onActivate case final f?) return f();
    widget.bus.publish(BrainActivate(source: 'ui', at: widget.now(), onMobileData: onMobileData));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.board.latest<BrainState>();
    final phase = s?.phase ?? BrainPhase.off;
    final line = s?.line.trim() ?? '';
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: switch (phase) {
          BrainPhase.off => [
            _title('Activa la inteligencia'),
            const SizedBox(height: 6),
            Text('${s?.analyses ?? true ? BrainText.pitch : BrainText.light} ${BrainText.local} ${BrainText.size(s)}', style: Txt.body),
            const SizedBox(height: 10),
            _asked ? _wait(widget.onActivate == null ? 'Empezando…' : 'Empieza al terminar estos pasos.') : _button('Activar', _activate),
          ],
          BrainPhase.unsupported => [
            _title('Este móvil no puede con la inteligencia'),
            const SizedBox(height: 6),
            Text([if (line.isNotEmpty) _end(line), BrainText.lost].join(' '), style: Txt.body),
          ],
          BrainPhase.downloading || BrainPhase.preparing => [
            _title(phase == BrainPhase.downloading ? 'Descargando la inteligencia' : 'Preparando la inteligencia'),
            const SizedBox(height: 10),
            Semantics(
              label: 'Progreso',
              value: '${s!.progress} %',
              excludeSemantics: true,
              child: Row(
                children: [
                  Expanded(child: ToneBar(value: s.progress / 100, tone: Tone.blue, height: 10)),
                  const SizedBox(width: 12),
                  Text('${s.progress} %', style: Txt.label.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(line.isEmpty ? 'Puedes seguir usando Centinela mientras tanto.' : line, style: Txt.bodySoft),
          ],
          BrainPhase.paused => [
            _title('La inteligencia está en pausa'),
            const SizedBox(height: 6),
            Text(line.isEmpty ? 'Sigue sola cuando haya wifi y batería.' : _end(line), style: Txt.body),
            if (s!.progress > 0 && s.progress < 100) ...[
              const SizedBox(height: 10),
              ToneBar(value: s.progress / 100, tone: Tone.blue, height: 10),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                _button('Seguir ahora', _activate),
                TextButton(onPressed: () => _activate(onMobileData: true), child: const Text('Usar datos móviles')),
              ],
            ),
          ],
          BrainPhase.failed => [
            _title('No se ha podido activar la inteligencia'),
            const SizedBox(height: 6),
            Text(line.isEmpty ? 'Comprueba la conexión y el espacio libre.' : _end(line), style: Txt.body),
            const SizedBox(height: 10),
            _button('Reintentar', _activate),
          ],
          BrainPhase.ready || BrainPhase.working => [
            _title('La inteligencia está activa'),
            const SizedBox(height: 6),
            Text([BrainText.line(s!), if (!s.analyses) BrainText.light].map(_end).join(' '), style: Txt.body),
          ],
        },
      ),
    );
  }

  static String _end(String s) => RegExp(r'[.!?…]$').hasMatch(s) ? s : '$s.';

  Widget _title(String t) => Semantics(
    header: true,
    child: Text(t, style: Txt.title.copyWith(fontSize: 18)),
  );

  Widget _wait(String t) => Row(
    children: [
      const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
      const SizedBox(width: 10),
      Expanded(child: Text(t, style: Txt.body)),
    ],
  );

  Widget _button(String label, VoidCallback onPressed) => FilledButton(
    key: const Key('inteligencia-activar'),
    style: FilledButton.styleFrom(minimumSize: const Size(120, 48)),
    onPressed: onPressed,
    child: Text(label),
  );
}

/// La misma tarjeta en una hoja, para las pantallas que la necesitan.
abstract final class BrainSheet {
  static Future<void> show(BuildContext context, Blackboard board, EventBus bus, DateTime Function() now) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
          child: ListenableBuilder(
            listenable: board,
            builder: (_, _) => BrainCard(board: board, bus: bus, now: now),
          ),
        ),
      );
}
