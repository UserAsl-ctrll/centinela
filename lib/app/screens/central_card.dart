import 'package:material_ui/material_ui.dart';

import '../../core/blackboard.dart';
import '../../core/central.dart';
import '../../core/event_bus.dart';
import '../../core/today.dart' show SituationText;
import '../battery_row.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'situation_widgets.dart';
import 'skill_screens.dart' show SkillHeader;

abstract final class CentralText {
  /// Para la portada: de cuándo es lo que se lee y de cuántas fuentes sale.
  static String line(CentralState s, DateTime now) =>
      'Actualizado ${SituationText.ago(s.made!, now)}${s.sourcesOk == 0 ? '' : ', con ${s.sourcesOk} fuentes'}.';

  static String title(CentralState s, DateTime now) {
    if (!s.on) return 'Apagada';
    if (s.alive(now)) return 'Al día';
    if (s.busy || (s.made == null && s.problem == null)) return 'Recogiendo';
    return 'No contesta';
  }

  static IconData icon(CentralState s, DateTime now) => s.alive(now)
      ? Icons.cloud_done_outlined
      : s.on && (s.busy || (s.made == null && s.problem == null))
      ? Icons.cloud_download_outlined
      : Icons.cloud_off_outlined;

  static String detail(CentralState s, DateTime now) {
    if (!s.on) return 'Apagada: tu móvil lee las fuentes él solo.';
    if (s.busy) return 'Recogiendo lo último…';
    final made = s.made;
    if (made == null) return s.problem ?? 'Preguntando por primera vez…';
    final ago = SituationText.ago(made, now);
    if (!s.alive(now)) {
      return 'Lo último es de $ago. ${s.problem == null ? 'Mientras vuelve' : '${s.problem} Mientras tanto'}, tu móvil lee las fuentes él solo.';
    }
    return 'Lo último, $ago: ${s.sourcesOk} de ${s.sourcesTotal} fuentes y ${s.headlines} titulares${s.byAi ? ', ya analizados por la IA' : ''}.';
  }
}

/// La central en una tarjeta: si está al día y, al tocarla, qué es.
class CentralCard extends StatelessWidget {
  const CentralCard({super.key, required this.board, required this.bus, required this.now});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) {
    final s = board.latest<CentralState>();
    if (s == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SurfaceCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: LinkRow(
          icon: CentralText.icon(s, now()),
          title: 'Central',
          detail: CentralText.detail(s, now()),
          onTap: () => CentralScreen.open(context, board: board, bus: bus, now: now),
        ),
      ),
    );
  }
}

/// Qué hace la central, cómo va y qué permisos hacen falta para que avise sola.
class CentralScreen extends StatelessWidget {
  const CentralScreen({super.key, required this.board, required this.bus, this.now = DateTime.now});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  static Future<void> open(BuildContext context, {required Blackboard board, required EventBus bus, DateTime Function() now = DateTime.now}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CentralScreen(board: board, bus: bus, now: now)));

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    body: SafeArea(
      child: ListenableBuilder(
        listenable: board,
        builder: (context, _) {
          final s = board.latest<CentralState>() ?? CentralState(source: 'ui', at: now());
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              const SkillHeader(title: 'Central', note: 'Un servidor lee, traduce y analiza las noticias a todas horas. Tu móvil recoge el resultado.'),
              SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(CentralText.icon(s, now()), color: Ui.ink),
                        const SizedBox(width: 12),
                        Expanded(child: Text(CentralText.title(s, now()), style: Txt.label.copyWith(fontSize: 17))),
                        Switch(
                          value: s.on,
                          onChanged: (v) => bus.publish(CentralSwitch(source: 'ui', at: now(), on: v)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(CentralText.detail(s, now()), style: Txt.body),
                    if (s.on) ...[
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: s.busy ? null : () => bus.publish(CentralRefresh(source: 'ui', at: now())),
                        icon: const Icon(Icons.refresh_rounded, size: 20),
                        label: const Text('Mirar ahora'),
                      ),
                    ],
                  ],
                ),
              ),
              const BlockTitle('Para que avise sin abrirla'),
              const SurfaceCard(child: BatteryRow()),
              const BlockTitle('Lo que sabe de ti'),
              SurfaceCard(
                child: Text(
                  'Nada. Publica lo mismo para todos y no guarda quién lo lee; GitHub, donde está, ve la conexión como cualquier web. Tu ubicación, tu perfil y tus avisos se calculan dentro del móvil. '
                  'Si la apagas o falla, el móvil lee las fuentes por su cuenta: tarda más y gasta más batería.',
                  style: Txt.body,
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
