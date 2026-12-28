import 'package:material_ui/material_ui.dart';

import '../../core/alert_prefs.dart';
import '../../core/brain.dart';
import '../../core/countries.dart';
import '../../core/events.dart';
import '../../core/module_host.dart';
import '../../core/personal.dart';
import '../../core/situation.dart';
import '../battery_row.dart';
import '../keys/keys_screen.dart';
import '../translate/languages_screen.dart';
import '../ui/appearance.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'ai_sheet.dart';
import 'brain_card.dart';
import 'family_plan_sheet.dart';
import 'modules_screen.dart';
import 'situation_widgets.dart';
import 'world_personal.dart' show PersonalSheet;

/// Ajustes: la inteligencia, lo que ves y lo que suena. Lo técnico (modelos,
/// claves, módulos), al final, en Avanzado.
class QuickSettingsScreen extends StatelessWidget {
  const QuickSettingsScreen({super.key, required this.host, this.now = DateTime.now});
  final ModuleHost host;
  final DateTime Function() now;

  static Future<void> open(BuildContext context, ModuleHost host, {DateTime Function() now = DateTime.now}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => QuickSettingsScreen(host: host, now: now)));

  void _save(AlertPrefs p) {
    host.bus.publish(p);
    AlertPrefsStore.save(p).ignore();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: const Text('Ajustes'), backgroundColor: Ui.bg),
    body: ListenableBuilder(
      listenable: host.blackboard,
      builder: (context, _) {
        final b = host.blackboard;
        final p = b.latest<AlertPrefs>() ?? AlertPrefs(source: 'ui', at: now());
        final home = b.latest<SituationBoard>()?.home ?? b.latest<WorldSnapshot>()?.home?.code ?? 'BE';
        final profile = b.latest<PersonalState>()?.profile ?? const PersonalProfile();
        final also = [for (final c in profile.countries) Countries.byCode(c)?.name ?? c];
        AlertPrefs change({Set<SituationDomain>? layers, int? perDay, int? briefHour}) =>
            p.copyWith(at: now(), layers: layers, perDay: perDay, briefHour: briefHour);
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            BrainCard(board: b, bus: host.bus, now: now),
            if (BrainText.on(b.latest<BrainState>()?.phase))
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => host.bus.publish(BrainActivate(source: 'ui', at: now(), on: false)),
                  child: const Text('Apagar la inteligencia'),
                ),
              ),
            _section('Dónde vives', [
              Text(Countries.byCode(home)?.name ?? home, style: Txt.title.copyWith(fontSize: 19)),
              const SizedBox(height: 4),
              Text(
                'Por ahora Centinela está hecho para Bélgica y no se puede cambiar.'
                '${also.isEmpty ? '' : ' También sigues: ${also.join(', ')}.'}',
                style: Txt.body,
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => PersonalSheet.show(context, host.bus, profile, now),
                child: const Text('Mi casa y otros países'),
              ),
            ]),
            _section('Capas que te importan', [
              Text(
                p.layers.isEmpty
                    ? 'Las sigues todas. Elige alguna para ver solo esas en Hoy.'
                    : 'En Hoy salen estas, y las demás no suenan. Lo que pida actuar y lo oficial sale y suena siempre.',
                style: Txt.body,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final d in SituationDomain.values)
                    FilterChip(
                      avatar: Icon(domainLook(d), size: 16),
                      label: Text(domainShort(d)),
                      selected: p.layers.contains(d),
                      onSelected: (on) => _save(change(layers: on ? {...p.layers, d} : ({...p.layers}..remove(d)))),
                    ),
                ],
              ),
            ]),
            _section('Cuántos avisos aceptas al día', [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final n in AlertPrefs.perDayOptions)
                    ChoiceChip(label: Text('Hasta $n'), selected: p.perDay == n, onSelected: (_) => _save(change(perDay: n))),
                ],
              ),
              const SizedBox(height: 6),
              Text('Los que piden actuar ya y los oficiales no cuentan: suenan siempre.', style: Txt.body),
            ]),
            _section('Resumen de la mañana', [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final h in AlertPrefs.briefHours)
                    ChoiceChip(label: Text('$h:00'), selected: p.briefHour == h, onSelected: (_) => _save(change(briefHour: h))),
                ],
              ),
              const SizedBox(height: 6),
              Text('Llega a partir de esa hora, cuando el móvil hace su vuelta. No suena.', style: Txt.body),
            ]),
            const SizedBox(height: Ui.gap),
            const SurfaceCard(child: BatteryRow()),
            if (AppearanceScope.maybeOf(context) != null)
              _section('Tema', const [FittedBox(fit: BoxFit.scaleDown, child: AppearanceToggle())]),
            const SizedBox(height: Ui.gap),
            _links([
              LinkRow(
                icon: Icons.family_restroom_rounded,
                title: 'Plan familiar',
                onTap: () => FamilyPlanSheet.show(context, b, host.bus, now, mesh: b.latest<MeshIdentity>() != null),
              ),
              LinkRow(
                icon: Icons.translate_rounded,
                title: 'Idiomas y traducción',
                onTap: () => LanguagesScreen.open(context, board: b, bus: host.bus, now: now),
              ),
            ]),
            const BlockTitle('Avanzado'),
            _links([
              LinkRow(
                icon: Icons.memory_rounded,
                title: 'Modelos de la inteligencia',
                detail: 'Los elige sola según tu móvil. Aquí se ven y se cambian.',
                onTap: () => AiSheet.show(context, b, host.bus, now),
              ),
              LinkRow(icon: Icons.key_outlined, title: 'Fuentes y claves', onTap: () => KeysScreen.open(context)),
              LinkRow(icon: Icons.extension_outlined, title: 'Módulos', onTap: () => ModulesScreen.open(context, host)),
            ]),
          ],
        );
      },
    ),
  );

  static Widget _links(List<Widget> rows) => SurfaceCard(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: Column(children: rows),
  );

  static Widget _section(String title, List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      BlockTitle(title),
      SizedBox(
        width: double.infinity,
        child: SurfaceCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
        ),
      ),
    ],
  );
}
