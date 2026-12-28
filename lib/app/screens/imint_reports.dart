import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/imint.dart';
import '../../core/vhr.dart';
import '../imint/client_pdf.dart';
import '../imint/client_report.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import '../vhr/vhr_service.dart';
import 'vhr_image.dart';
import 'vhr_shared.dart';
import 'watch_imint.dart' show ImintSiteScreen;

// Informes IMINT: la tarjeta del centro de inteligencia, la lista (el último
// está en ImintBoard.lastReport; el historial, en la pizarra), la vista de
// un informe con formato profesional, el PDF para el cliente y los ajustes
// (modo cliente y tope de compra de la alta resolución).

/// Los informes conocidos, el más nuevo primero.
List<ImintReport> imintReports(Blackboard board) {
  final out = <String, ImintReport>{};
  for (final e in board.recent<ImintReportReady>()) {
    out.putIfAbsent(e.report.id, () => e.report);
  }
  if (board.latest<ImintBoard>()?.lastReport case final r?) out.putIfAbsent(r.id, () => r);
  return out.values.toList()..sort((a, b) => b.at.compareTo(a.at));
}

/// «hace 7 h», «hace 2 días».
String _ago(DateTime at, DateTime now) {
  final m = now.difference(at).inMinutes;
  if (m < 60) return 'hace ${m < 1 ? 1 : m}\u00A0min';
  final h = m ~/ 60;
  return h < 48 ? 'hace $h\u00A0h' : 'hace ${h ~/ 24}\u00A0días';
}

Widget _section(String t) => Padding(
  padding: const EdgeInsets.only(top: 22, bottom: 8),
  child: Text(t, style: Txt.caption),
);

Tone _confTone(ImintConfidence c) => switch (c) {
  ImintConfidence.high => Tone.green,
  ImintConfidence.medium => Tone.amber,
  ImintConfidence.low => Tone.neutral,
};

/// Confianza: punto de color y texto.
class ImintConfidencePill extends StatelessWidget {
  const ImintConfidencePill(this.confidence, {super.key});
  final ImintConfidence confidence;

  @override
  Widget build(BuildContext context) {
    final tone = _confTone(confidence);
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
      decoration: BoxDecoration(color: tone.bg, borderRadius: BorderRadius.circular(99)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: tone.fg, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text('Confianza ${confidence.label}', style: Txt.label.copyWith(fontSize: 11.5, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

Widget _byPill(ImintReport r) => Container(
  padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
  decoration: BoxDecoration(color: Ui.track, borderRadius: BorderRadius.circular(99)),
  child: Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(r.byRules ? Icons.rule_rounded : Icons.auto_awesome_outlined, size: 13, color: Ui.inkSoft),
      const SizedBox(width: 5),
      Flexible(
        child: Text(
          r.byRules ? 'Por reglas' : 'Con la IA del móvil',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Txt.label.copyWith(fontSize: 11.5, color: Ui.inkSoft),
        ),
      ),
    ],
  ),
);

Widget _bullet(String t) => Padding(
  padding: const EdgeInsets.only(top: 6),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: 5,
        height: 5,
        margin: const EdgeInsets.only(top: 7, right: 10),
        decoration: BoxDecoration(color: Ui.accent, shape: BoxShape.circle),
      ),
      Expanded(child: Text(t, style: Txt.body.copyWith(fontSize: 13.5, height: 1.45))),
    ],
  ),
);

// ──────────────────────────────────────────────────────────────── Tarjeta ──

/// Tarjeta del centro de inteligencia: el BLUF del último informe y las zonas
/// activas.
class ImintReportsCard extends StatelessWidget {
  const ImintReportsCard({super.key, required this.board, required this.now, this.onOpen});
  final ImintBoard? board;
  final DateTime now;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final r = board?.lastReport;
    final active = board?.active ?? const <ImintActiveZone>[];
    final names = {for (final s in board?.sites ?? const <ImintSite>[]) s.id: s.name};
    final shown = [for (final z in active.take(3)) names[z.siteId] ?? z.siteId];
    return SurfaceCard(
      key: const ValueKey('imint-reports-card'),
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: TagPill(
              icon: Icons.summarize_outlined,
              label: 'Informes IMINT',
              tone: r == null ? Tone.neutral : _confTone(r.confidence),
            ),
            trailing: r == null ? 'cada 48 h' : _ago(r.at, now),
            trailingColor: Ui.inkSoft,
          ),
          const SizedBox(height: 10),
          if (r == null)
            Text(
              'Cada 48 h el vigía escribe un informe con lo medido y lo revisado. Aún no hay ninguno.',
              style: Txt.bodySoft.copyWith(fontSize: 13),
            )
          else ...[
            Text(r.bluf, style: Txt.body.copyWith(fontSize: 14, height: 1.45), maxLines: 5, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [ImintConfidencePill(r.confidence), _byPill(r)]),
          ],
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.track_changes_rounded, size: 16, color: active.isEmpty ? Ui.inkSoft : Tone.red.fg),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  active.isEmpty
                      ? 'Sin zonas activas.'
                      : 'Zonas activas: ${shown.join(', ')}${active.length > shown.length ? ' y ${active.length - shown.length} más' : ''}.',
                  style: Txt.body.copyWith(fontSize: 12.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text('Ver los informes', style: Txt.label.copyWith(fontSize: 12, color: Tone.blue.fg)),
        ],
      ),
    );
  }
}

// ────────────────────────────────────────────────────────────────── Lista ──

/// La lista de informes, con «Analizar ahora».
class ImintReportsScreen extends StatefulWidget {
  const ImintReportsScreen({super.key, required this.board, required this.bus, required this.now});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  /// Cuánto se espera un informe pedido (la IA tiene hasta 10 minutos).
  static const wait = Duration(minutes: 12);

  static Future<void> open(
    BuildContext context, {
    required Blackboard board,
    required EventBus bus,
    required DateTime Function() now,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => ImintReportsScreen(board: board, bus: bus, now: now)),
  );

  @override
  State<ImintReportsScreen> createState() => _ImintReportsScreenState();
}

class _ImintReportsScreenState extends State<ImintReportsScreen> {
  DateTime? _asked;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _analyze() {
    final t = widget.now();
    widget.bus.publish(ImintReportNow(source: 'ui', at: t));
    _timer?.cancel();
    _timer = Timer(ImintReportsScreen.wait, () {
      if (mounted) setState(() => _asked = null);
    });
    setState(() => _asked = t);
  }

  void _open(ImintReport r) => ImintReportScreen.open(context, board: widget.board, bus: widget.bus, now: widget.now, report: r);

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(
      title: const Text('Informes IMINT'),
      backgroundColor: Ui.bg,
      actions: [
        IconButton(
          tooltip: 'Ajustes del informe',
          icon: const Icon(Icons.tune_rounded),
          onPressed: () => ImintReportSettingsScreen.open(context, board: widget.board, bus: widget.bus, now: widget.now),
        ),
      ],
    ),
    body: ListenableBuilder(
      listenable: widget.board,
      builder: (context, _) {
        final t = widget.now();
        final reports = imintReports(widget.board);
        final asked = _asked;
        final waiting = asked != null && !reports.any((r) => !r.at.isBefore(asked));
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CardHeader(
                    tag: const TagPill(icon: Icons.schedule_rounded, label: 'Cada 48 h, solo', tone: Tone.blue),
                    trailing: reports.isEmpty ? null : 'el último ${_ago(reports.first.at, t)}',
                    trailingColor: Ui.inkSoft,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'El vigía reúne lo medido y lo revisado y lo pone por escrito. La IA del móvil solo redacta: los '
                    'números salen de las medidas.',
                    style: Txt.body.copyWith(fontSize: 13.5),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    key: const ValueKey('imint-report-now'),
                    onPressed: waiting ? null : _analyze,
                    icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                    label: Text(waiting ? 'Analizando…' : 'Analizar ahora'),
                  ),
                  if (waiting) ...[
                    const SizedBox(height: 10),
                    const LinearProgressIndicator(minHeight: 2),
                    const SizedBox(height: 6),
                    Text(
                      'El informe llega en unos minutos (la IA del móvil tiene hasta 10).',
                      style: Txt.bodySoft.copyWith(fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
            _section(reports.isEmpty ? 'INFORMES' : 'INFORMES · ${reports.length}'),
            if (reports.isEmpty)
              Text('Aún no hay informes: el primero sale tras la primera vuelta del vigía.', style: Txt.bodySoft.copyWith(fontSize: 13)),
            for (final r in reports) ...[
              _ReportTile(report: r, now: t, onTap: () => _open(r)),
              const SizedBox(height: Ui.gap),
            ],
          ],
        );
      },
    ),
  );
}

class _ReportTile extends StatelessWidget {
  const _ReportTile({required this.report, required this.now, required this.onTap});
  final ImintReport report;
  final DateTime now;
  final VoidCallback onTap;

  static const _months = ['ENE', 'FEB', 'MAR', 'ABR', 'MAY', 'JUN', 'JUL', 'AGO', 'SEPT', 'OCT', 'NOV', 'DIC'];

  @override
  Widget build(BuildContext context) {
    final r = report;
    final d = r.at.toUtc();
    return SurfaceCard(
      key: ValueKey('imint-report:${r.id}'),
      padding: const EdgeInsets.fromLTRB(16, 16, 18, 16),
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 52,
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(color: Ui.track, borderRadius: BorderRadius.circular(14)),
            child: Column(
              children: [
                Text('${d.day}', style: Txt.title.copyWith(fontSize: 22, height: 1)),
                const SizedBox(height: 3),
                Text(_months[d.month - 1], style: Txt.caption.copyWith(fontSize: 10)),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.zonesLine, style: Txt.label.copyWith(fontSize: 14, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text('${r.periodText} · ${_ago(r.at, now)}', style: Txt.caption.copyWith(fontSize: 10.5, letterSpacing: 0)),
                const SizedBox(height: 6),
                Text(r.bluf, style: Txt.body.copyWith(fontSize: 13, height: 1.4), maxLines: 3, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [ImintConfidencePill(r.confidence), _byPill(r)]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────── Un informe ──

/// Un informe con formato profesional y su exportación en PDF.
class ImintReportScreen extends StatefulWidget {
  const ImintReportScreen({
    super.key,
    required this.board,
    required this.bus,
    required this.now,
    required this.report,
    this.onExport,
  });
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;
  final ImintReport report;

  /// Dónde va el PDF (las pruebas lo recogen); por defecto, compartir.
  final Future<void> Function(Uint8List bytes, String name)? onExport;

  /// Hechos que se ven sin pedir más.
  static const facts = 14;

  static Future<void> open(
    BuildContext context, {
    required Blackboard board,
    required EventBus bus,
    required DateTime Function() now,
    required ImintReport report,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => ImintReportScreen(board: board, bus: bus, now: now, report: report)),
  );

  @override
  State<ImintReportScreen> createState() => _ImintReportScreenState();
}

class _ImintReportScreenState extends State<ImintReportScreen> {
  ImintClientRules _rules = const ImintClientRules();
  bool _exporting = false;
  bool _allFacts = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadRules());
  }

  Future<void> _loadRules() async {
    final r = await ImintClientRules.load();
    if (mounted) setState(() => _rules = r);
  }

  Future<void> _export(ImintClientPlan plan, List<ImintSite> sites) async {
    setState(() => _exporting = true);
    final r = widget.report;
    try {
      final fonts = await ImintPdfFonts.load();
      final bytes = await ImintClientPdf.build(report: r, plan: plan, fonts: fonts, now: widget.now(), sites: sites);
      final name = ImintClientPdf.fileName(r);
      final out = widget.onExport;
      if (out != null) {
        await out(bytes, name);
      } else {
        final dir = await getTemporaryDirectory();
        final f = File('${dir.path}/$name');
        await f.writeAsBytes(bytes, flush: true);
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(f.path, mimeType: 'application/pdf')],
            subject: 'Informe IMINT · ${vhrDay(r.to)}',
            title: 'Informe IMINT',
          ),
        );
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo exportar: $e')));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Widget _cover(ImintReport r) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: Ui.accent, shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
          Text('INFORME IMINT · CENTINELA', style: Txt.caption.copyWith(letterSpacing: 1.2)),
        ],
      ),
      const SizedBox(height: 10),
      Text(r.zonesLine, style: Txt.headline.copyWith(fontSize: 26)),
      const SizedBox(height: 6),
      Text(r.periodText, style: Txt.bodySoft.copyWith(fontSize: 13)),
      const SizedBox(height: 12),
      Wrap(spacing: 6, runSpacing: 6, children: [ImintConfidencePill(r.confidence), _byPill(r)]),
    ],
  );

  Widget _bluf(ImintReport r) => Container(
    key: const ValueKey('imint-bluf'),
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
    decoration: BoxDecoration(color: Ui.ink, borderRadius: BorderRadius.circular(Ui.rCard)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('LO ESENCIAL · BLUF', style: Txt.caption.copyWith(color: Ui.onInk.withValues(alpha: 0.6), letterSpacing: 1.1)),
        const SizedBox(height: 10),
        Text(r.bluf, style: Txt.prose.copyWith(fontSize: 17, height: 1.5, color: Ui.onInk)),
      ],
    ),
  );

  Widget _sectionCard(ImintReportSection s, Map<String, ImintSite> sites) => SurfaceCard(
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(s.title, style: Txt.title.copyWith(fontSize: 18)),
        if (s.text.trim().isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(s.text.trim(), style: Txt.body.copyWith(fontSize: 14, height: 1.5)),
        ],
        for (final b in s.bullets) _bullet(b),
        if (s.siteIds.any(sites.containsKey)) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final id in s.siteIds)
                if (sites[id] case final site?)
                  ActionChip(
                    avatar: const Icon(Icons.place_outlined, size: 15),
                    label: Text(site.name),
                    onPressed: () => ImintSiteScreen.open(
                      context,
                      board: widget.board,
                      bus: widget.bus,
                      now: widget.now,
                      siteId: site.id,
                    ),
                  ),
            ],
          ),
        ],
      ],
    ),
  );

  Widget _facts(List<(String, String)> rows) {
    final shown = _allFacts ? rows : rows.take(ImintReportScreen.facts).toList();
    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
      child: Column(
        children: [
          for (final (i, (k, v)) in shown.indexed) ...[
            if (i > 0) Divider(height: 1, color: Ui.line),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Text(k, style: Txt.body.copyWith(fontSize: 13, color: Ui.inkSoft))),
                  const SizedBox(width: 12),
                  Text(v, style: Txt.label.copyWith(fontSize: 14, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ],
          if (rows.length > shown.length)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _allFacts = true),
                child: Text('Ver los ${rows.length} hechos'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _images(ImintReport r, VhrBoard? hub, ImintClientPlan plan, Map<String, ImintSite> sites) {
    final byId = {for (final i in hub?.images ?? const <VhrImage>[]) i.id: i};
    final inPdf = {for (final i in plan.images) i.image.id};
    String why(VhrImage im) {
      if (inPdf.contains(im.id)) return 'Entra en el PDF';
      if (plan.personal.contains(im)) return 'Uso personal: no va al cliente';
      if (plan.recent.contains(im)) return 'Menos de ${plan.rules.delayHours}\u00A0h: no entra';
      return 'Sin revisar: revísala';
    }

    final list = [for (final id in r.imageIds) ?byId[id]];
    return SizedBox(
      height: 232,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: list.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final im = list[i];
          final ok = inPdf.contains(im.id);
          return SizedBox(
            width: 168,
            child: InkWell(
              key: ValueKey('imint-report-image:${im.id}'),
              borderRadius: BorderRadius.circular(14),
              onTap: () => VhrImageScreen.open(
                context,
                board: widget.board,
                bus: widget.bus,
                now: widget.now,
                image: im,
                siteName: sites[im.siteId]?.name,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      width: 168,
                      height: 168,
                      child: VhrBoxesView(image: im, analysis: hub?.analyses[im.id], labels: false, cacheWidth: 420),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${sites[im.siteId]?.name ?? im.provider} · ${vhrDayShort(im.capturedAt)}',
                    style: Txt.label.copyWith(fontSize: 12.5, fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Icon(
                        ok ? Icons.check_circle_rounded : Icons.remove_circle_outline_rounded,
                        size: 13,
                        color: ok ? Tone.green.fg : Tone.amber.fg,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          why(im),
                          style: Txt.caption.copyWith(fontSize: 10.5, letterSpacing: 0),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _exportCard(ImintClientPlan plan, List<ImintSite> sites) {
    final blocked = plan.blocked;
    Widget line(IconData icon, Color color, String text) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: Txt.body.copyWith(fontSize: 12.5))),
        ],
      ),
    );
    final n = plan.images.length;
    return SurfaceCard(
      key: const ValueKey('imint-export-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHeader(
            tag: TagPill(
              icon: Icons.picture_as_pdf_outlined,
              label: 'PDF para el cliente',
              tone: plan.ok ? Tone.green : Tone.amber,
            ),
            trailing: 'retraso ${plan.rules.delayHours} h',
            trailingColor: Ui.inkSoft,
          ),
          const SizedBox(height: 10),
          Text(
            n == 0
                ? 'Sin imágenes submétricas: el PDF lleva el texto, los hechos y los créditos.'
                : '${n == 1 ? '1 imagen revisada entra' : '$n imágenes revisadas entran'} en el PDF, con sus recuadros, '
                      'su ficha y su crédito.',
            style: Txt.body.copyWith(fontSize: 13.5),
          ),
          for (final note in plan.notes) line(Icons.info_outline_rounded, Tone.amber.fg, note),
          if (blocked != null) line(Icons.block_rounded, Tone.red.fg, blocked),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey('imint-export'),
              onPressed: plan.ok && !_exporting ? () => unawaited(_export(plan, sites)) : null,
              icon: Icon(plan.ok ? Icons.ios_share_rounded : Icons.lock_outline_rounded, size: 18),
              label: Text(_exporting ? 'Preparando el PDF…' : plan.button),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Pie en cada página: «${ImintClientPdf.footer(plan.rules)}» Nunca imágenes de Wayback ni capas no comerciales.',
            style: Txt.caption.copyWith(fontSize: 10.5, letterSpacing: 0),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
              onPressed: () async {
                await ImintReportSettingsScreen.open(context, board: widget.board, bus: widget.bus, now: widget.now);
                await _loadRules();
              },
              child: const Text('Reglas del modo cliente'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: Text('Informe del ${vhrDay(widget.report.at)}'), backgroundColor: Ui.bg),
    body: ListenableBuilder(
      listenable: widget.board,
      builder: (context, _) {
        final r = widget.report;
        final imint = widget.board.latest<ImintBoard>();
        final hub = widget.board.latest<VhrBoard>();
        final siteList = imint?.sites ?? const <ImintSite>[];
        final sites = {for (final s in siteList) s.id: s};
        final plan = ImintClientPlan.of(r, hub, _rules, widget.now());
        final facts = ImintFacts.rows(r, siteList);
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            _cover(r),
            const SizedBox(height: 18),
            _bluf(r),
            for (final s in r.mainSections) ...[
              _section(s.title.toUpperCase()),
              _sectionCard(s, sites),
            ],
            if (facts.isNotEmpty) ...[_section('HECHOS CLAVE'), _facts(facts)],
            if (r.imageIds.isNotEmpty) ...[_section('IMÁGENES DEL INFORME'), _images(r, hub, plan, sites)],
            _section('CONFIANZA'),
            SurfaceCard(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ImintConfidencePill(r.confidence),
                  const SizedBox(height: 8),
                  Text(imintConfidenceText(r.confidence), style: Txt.body.copyWith(fontSize: 13.5, height: 1.45)),
                ],
              ),
            ),
            if (r.alternatives.isNotEmpty) ...[
              _section('OTRAS EXPLICACIONES POSIBLES'),
              SurfaceCard(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final a in r.alternatives) _bullet(a)]),
              ),
            ],
            if (r.limitations.isNotEmpty) ...[
              _section('LIMITACIONES'),
              SurfaceCard(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final l in r.limitations) _bullet(l)]),
              ),
            ],
            _section('CRÉDITOS Y AUTORÍA'),
            for (final c in r.credits)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(c, style: Txt.caption.copyWith(fontSize: 11, letterSpacing: 0, height: 1.35)),
              ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(r.byRules ? Icons.rule_rounded : Icons.auto_awesome_outlined, size: 16, color: Ui.inkSoft),
                const SizedBox(width: 8),
                Expanded(child: Text(r.author, style: Txt.body.copyWith(fontSize: 12.5, color: Ui.inkSoft))),
              ],
            ),
            _section('PARA EL CLIENTE'),
            _exportCard(plan, siteList),
          ],
        );
      },
    ),
  );
}

// ──────────────────────────────────────────────────────────────── Ajustes ──

/// Ajustes del informe: el modo cliente (retraso mínimo y reglas fijas) y el
/// tope de compra de la alta resolución, que es de pago.
class ImintReportSettingsScreen extends StatefulWidget {
  const ImintReportSettingsScreen({super.key, required this.board, required this.bus, required this.now});
  final Blackboard board;
  final EventBus bus;
  final DateTime Function() now;

  static Future<void> open(
    BuildContext context, {
    required Blackboard board,
    required EventBus bus,
    required DateTime Function() now,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => ImintReportSettingsScreen(board: board, bus: bus, now: now)),
  );

  @override
  State<ImintReportSettingsScreen> createState() => _ImintReportSettingsScreenState();
}

class _ImintReportSettingsScreenState extends State<ImintReportSettingsScreen> {
  ImintClientRules? _rules;
  final _cap = TextEditingController();
  bool _capReady = false;

  @override
  void initState() {
    super.initState();
    ImintClientRules.load().then((r) {
      if (mounted) setState(() => _rules = r);
    }).ignore();
  }

  @override
  void dispose() {
    _cap.dispose();
    super.dispose();
  }

  void _snack(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _delay(int h) async {
    final r = ImintClientRules(delayHours: h);
    setState(() => _rules = r);
    await r.save();
  }

  void _saveCap() {
    final v = double.tryParse(_cap.text.trim().replaceAll(',', '.'));
    if (v == null || !v.isFinite || v < 0) {
      _snack('Escribe una cifra en USD (0 = no se compra nada).');
      return;
    }
    widget.bus.publish(VhrSettings(source: 'ui', at: widget.now(), capMonthUsd: v));
    FocusScope.of(context).unfocus();
    _snack(v <= 0 ? 'Tope a 0 USD: no se compra nada.' : 'Tope mensual de ${vhrMoney(v)}.');
  }

  Future<void> _auto(bool on, double cap) async {
    if (on) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Compra automática'),
          content: Text(
            'Pide imágenes de pago de las zonas activas sin preguntarte cada vez, hasta el tope de ${vhrMoney(cap)} al '
            'mes. Se cobra en tu cuenta de SkyFi.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Encender')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    widget.bus.publish(VhrSettings(source: 'ui', at: widget.now(), autoBuy: on));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ui.bg,
    appBar: AppBar(title: const Text('Ajustes del informe'), backgroundColor: Ui.bg),
    body: ListenableBuilder(
      listenable: widget.board,
      builder: (context, _) {
        final hub = widget.board.latest<VhrBoard>();
        final cap = hub?.capMonthUsd ?? 0;
        if (!_capReady && hub != null) {
          _capReady = true;
          _cap.text = vhrNum(cap);
        }
        final rules = _rules ?? const ImintClientRules();
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            _section('MODO CLIENTE (PDF)'),
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Retraso mínimo', style: Txt.label.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(
                    'Las imágenes más nuevas no entran en el PDF: así nunca es información del momento.',
                    style: Txt.bodySoft.copyWith(fontSize: 12.5),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final h in ImintClientRules.choices)
                        ChoiceChip(
                          key: ValueKey('client-delay:$h'),
                          label: Text(h == 168 ? '7 días' : '$h h'),
                          selected: rules.delayHours == h,
                          showCheckmark: false,
                          onSelected: (_) => unawaited(_delay(h)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Divider(height: 1, color: Ui.line),
                  const SizedBox(height: 6),
                  for (final f in ImintClientRules.fixed)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.check_circle_outline_rounded, size: 17, color: Tone.green.fg),
                          const SizedBox(width: 8),
                          Expanded(child: Text(f, style: Txt.body.copyWith(fontSize: 13))),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            _section('ALTA RESOLUCIÓN DE PAGO'),
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: Tone.amber.bg, borderRadius: BorderRadius.circular(12)),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.payments_outlined, size: 18, color: Tone.amber.fg),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Comprar imágenes cuesta dinero: se cobra en tu cuenta de SkyFi. Con el tope a 0 USD no se '
                            'compra nada. Lo gratuito (datos abiertos y Esri Wayback) no usa el tope.',
                            style: Txt.body.copyWith(fontSize: 12.5, height: 1.35),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!(hub?.hasKey ?? false)) ...[
                    const SizedBox(height: 10),
                    Text('Sin clave de SkyFi: solo fuentes gratuitas.', style: Txt.bodySoft.copyWith(fontSize: 12.5)),
                  ],
                  const SizedBox(height: 14),
                  Text('Tope mensual', style: Txt.label.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('vhr-cap'),
                          controller: _cap,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            suffixText: 'USD al mes',
                            filled: true,
                            fillColor: Ui.track,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton(key: const ValueKey('vhr-cap-save'), onPressed: _saveCap, child: const Text('Guardar')),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    hub == null
                        ? 'El centro de alta resolución aún no ha dado su estado.'
                        : 'Gastado este mes: ${vhrMoney(hub.spentMonthUsd)}${cap > 0 ? ' de ${vhrMoney(cap)}' : ''}.',
                    style: Txt.caption.copyWith(fontSize: 11, letterSpacing: 0),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Compra automática', style: Txt.label.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 2),
                            Text(
                              cap <= 0
                                  ? 'Sube antes el tope: con 0 USD se queda apagada.'
                                  : 'Imágenes de pago de las zonas activas, sin preguntar, hasta el tope.',
                              style: Txt.bodySoft.copyWith(fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        key: const ValueKey('vhr-auto'),
                        value: hub?.autoBuy ?? false,
                        onChanged: cap <= 0 ? null : (on) => unawaited(_auto(on, cap)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}
