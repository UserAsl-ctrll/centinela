import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai.dart';
import '../../core/central.dart';
import '../../core/channels.dart';
import '../../core/events.dart';
import '../../core/module_host.dart';
import '../../core/news.dart';
import '../../core/situation.dart';
import '../../core/today.dart';
import '../../core/translate.dart';
import '../../core/watch.dart';
import '../battery_row.dart';
import '../translate/languages_screen.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import 'central_card.dart';

/// «Salud de Centinela»: si cada pieza funciona, cuándo fue la última vez y
/// qué falla, con palabras. Se puede copiar entero para pedir ayuda.
class HealthScreen extends StatelessWidget {
  const HealthScreen({super.key, required this.host, this.now = DateTime.now});
  final ModuleHost host;
  final DateTime Function() now;

  static Future<void> open(BuildContext context, ModuleHost host, {DateTime Function() now = DateTime.now}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => HealthScreen(host: host, now: now)));

  static String _ago(DateTime? at, DateTime now) {
    if (at == null) return 'todavía nada';
    final m = now.difference(at).inMinutes;
    return m < 1
        ? 'ahora mismo'
        : m < 60
        ? 'hace $m min'
        : 'hace ${m ~/ 60} h';
  }

  /// (nombre, detalle, bien / a medias / mal)
  static List<({String name, String text, Tone tone})> report(ModuleHost host, DateTime now) {
    final b = host.blackboard;
    final news = b.latest<NewsBoard>();
    final world = b.latest<WorldSnapshot>();
    final trouble = b.latest<WorldTrouble>();
    final health = b.latest<SourceHealthReport>();
    final feed = b.latest<ChannelFeed>();
    final tr = b.latest<TranslationState>();
    final ai = b.latest<AiState>();
    final ok = health?.sources.where((s) => health.health[s.id]?.alive(now) ?? false).length ?? 0;
    final stuck = [
      for (final m in host.modules)
        if (host.status.value[m.id] case final s? when s.state == ModuleState.error) '${m.name}: ${s.message}',
    ];
    final missing = [
      for (final l in tr?.needed.keys ?? const <String>[])
        if (tr!.supported.contains(l) && !tr.downloaded.contains(l)) Langs.name(l),
    ];
    final sit = b.latest<SituationBoard>();
    final cover = b.latest<CoverageBoard>();
    final layers = cover?.layers ?? sit?.coverage ?? const <LayerCoverage>[];
    final blind = [for (final l in layers) if (l.blind) l];
    final score = b.latest<ActionScore>();
    final failing = [
      for (final e in health?.parts.entries ?? const <MapEntry<String, SourceHealth>>[])
        if (e.value.lastError case final err?) '${e.key}: $err',
    ];
    final late = sit != null && now.difference(sit.at) > TodayModel.staleAfter;
    final central = b.latest<CentralState>();
    return [
      if (central != null)
        (
          name: 'Central',
          text: CentralText.detail(central, now),
          tone: !central.on ? Tone.neutral : (central.alive(now) ? Tone.green : Tone.amber),
        ),
      (
        name: 'Situaciones',
        text: sit == null
            ? 'Primera vuelta en marcha.'
            : blind.isEmpty
            ? 'Última vuelta ${_ago(sit.at, now)}. ${layers.isEmpty ? 'No sabemos qué capas se ven.' : 'Se ven ${layers.length} capas.'}'
            : 'Última vuelta ${_ago(sit.at, now)}. ${cover?.line ?? 'A ciegas'}: ${[for (final c in blind) c.domain.label.toLowerCase()].join(', ')}.',
        tone: late
            ? Tone.red
            : sit == null || blind.isNotEmpty || layers.isEmpty
            ? Tone.amber
            : Tone.green,
      ),
      (
        name: 'Noticias',
        text: news == null
            ? 'Primera vuelta en marcha.'
            : '${news.outletsOk} de ${news.outletsTotal} medios, ${news.headlines} titulares, ${_ago(news.at, now)}.',
        // Con cientos de medios, cinco no son noticias de todas las partes.
        tone: news == null || news.outletsOk < 5 || news.outletsOk * 4 < news.outletsTotal ? Tone.amber : Tone.green,
      ),
      (
        name: 'Mundo',
        text: world == null
            ? (trouble == null ? 'Primera vuelta en marcha.' : 'Falló: ${trouble.why}')
            : '${world.items.length} avisos, ${_ago(world.at, now)}.',
        tone: world != null ? Tone.green : (trouble == null ? Tone.amber : Tone.red),
      ),
      (
        name: 'Centro de inteligencia',
        text: health == null ? 'Primera vuelta en marcha.' : 'Responden $ok de ${health.sources.length} fuentes.',
        tone: health == null || ok < health.sources.length ~/ 2 ? Tone.amber : Tone.green,
      ),
      (
        name: 'Canales',
        text: feed == null ? 'Primera lectura en marcha.' : '${feed.posts.length} mensajes, ${feed.posts.where((p) => p.textEs != null).length} traducidos.',
        tone: feed == null || feed.posts.isEmpty ? Tone.amber : Tone.green,
      ),
      (
        name: 'Traductor',
        text: tr == null
            ? 'Arrancando.'
            : !tr.available
            ? (tr.reason ?? 'No disponible en este móvil.')
            : tr.failed.isNotEmpty
            ? 'No pudo bajar ${tr.failed.keys.map(Langs.name).join(', ')}: ${tr.failed.values.first}'
            : tr.downloading.isNotEmpty
            ? 'Bajando ${tr.downloading.map(Langs.name).join(', ')}.'
            : tr.downloaded.isEmpty
            ? 'Sin idiomas bajados todavía.'
            : 'Tiene ${tr.downloaded.map(Langs.name).join(', ')}${missing.isEmpty ? '' : '; falta ${missing.join(', ')}'}.',
        tone: tr == null || tr.downloading.isNotEmpty
            ? Tone.amber
            : !tr.available || tr.failed.isNotEmpty || tr.downloaded.isEmpty
            ? Tone.red
            : Tone.green,
      ),
      (
        name: 'Inteligencia',
        text: ai == null
            ? 'Arrancando.'
            : !ai.supported
            ? (ai.reason ?? 'Este móvil no puede con ella.')
            : ai.active.containsKey(AiTask.intel)
            ? 'Lista: investiga sola los sucesos principales.'
            : 'Sin activar: las noticias salen igual, sin su explicación.',
        tone: ai?.active.containsKey(AiTask.intel) ?? false ? Tone.green : Tone.neutral,
      ),
      (
        name: 'Avisos',
        text: score == null || score.note.isEmpty ? 'Todavía no ha sonado ninguno.' : score.note,
        tone: score == null || !score.enough
            ? Tone.neutral
            : score.precision! >= ActionScore.target
            ? Tone.green
            : Tone.amber,
      ),
      for (final f in failing) (name: 'Pieza con fallo', text: f, tone: Tone.amber),
      for (final s in stuck) (name: 'Módulo con fallo', text: s, tone: Tone.red),
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(
      title: const Text('Salud de Centinela'),
      backgroundColor: Ui.bg,
      actions: [
        IconButton(
          tooltip: 'Copiar el informe',
          icon: const Icon(Icons.copy_rounded),
          onPressed: () async {
            final r = report(host, now());
            await Clipboard.setData(ClipboardData(text: [for (final x in r) '${x.name}: ${x.text}'].join('\n')));
            if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Informe copiado')));
          },
        ),
      ],
    ),
    body: ListenableBuilder(
      listenable: Listenable.merge([host.blackboard, host.status]),
      builder: (context, _) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          for (final r in report(host, now())) ...[
            SurfaceCard(
              onTap: r.name == 'Traductor'
                  ? () => LanguagesScreen.open(context, board: host.blackboard, bus: host.bus, now: now)
                  : null,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Container(width: 10, height: 10, decoration: BoxDecoration(color: r.tone.fg, shape: BoxShape.circle)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r.name, style: Txt.label),
                        const SizedBox(height: 2),
                        Text(r.text, style: Txt.bodySoft.copyWith(fontSize: 13)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
          const SurfaceCard(child: BatteryRow()),
        ],
      ),
    ),
  );
}
