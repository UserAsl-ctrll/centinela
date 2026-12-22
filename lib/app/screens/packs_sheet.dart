import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/geo.dart';
import '../map/catalog.dart';
import '../map/packs.dart';
import '../map/world_map.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';

/// Abre un archivo elegido por el usuario. null = cancelado.
typedef PickBytes = Future<Uint8List?> Function();

/// Descarga desde un enlace, informando del avance.
typedef DownloadBytes = Future<Uint8List> Function(Uri url, void Function(int received, int? total) progress);

/// Selector de archivos del sistema.
Future<Uint8List?> pickPackFile() async {
  final f = await FilePicker.pickFile(dialogTitle: 'Elige un paquete de mapa (.cwp)');
  return f?.readAsBytes();
}

/// Descarga real por HTTPS.
Future<Uint8List> downloadPack(Uri url, void Function(int, int?) progress) =>
    PackLibrary.download(url, progress: progress);

/// Hoja para ver, instalar y borrar paquetes de zona.
Future<void> showPacksSheet(
  BuildContext context, {
  required PackLibrary library,
  required GeoPoint? here,
  required ValueChanged<PackInfo> onShow,
  PickBytes pick = pickPackFile,
  DownloadBytes download = downloadPack,
  Uri? catalogUrl,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (_) => _PacksSheet(
    library: library,
    here: here,
    onShow: onShow,
    pick: pick,
    download: download,
    catalogUrl: catalogUrl ?? PackCatalog.defaultUrl,
  ),
);

class _PacksSheet extends StatefulWidget {
  const _PacksSheet({
    required this.library,
    required this.here,
    required this.onShow,
    required this.pick,
    required this.download,
    required this.catalogUrl,
  });
  final PackLibrary library;
  final GeoPoint? here;
  final ValueChanged<PackInfo> onShow;
  final PickBytes pick;
  final DownloadBytes download;
  final Uri catalogUrl;

  @override
  State<_PacksSheet> createState() => _PacksSheetState();
}

class _PacksSheetState extends State<_PacksSheet> {
  final _url = TextEditingController();
  bool _askUrl = false;
  String? _busy; // texto de progreso
  double? _progress;
  (Tone, String)? _note;

  /// Catálogo de Cloudflare, una vez cargado.
  List<CatalogEntry>? _catalog;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _install(Future<Uint8List?> Function() source) async {
    setState(() {
      _busy = 'Preparando…';
      _progress = null;
      _note = null;
    });
    try {
      final bytes = await source();
      if (bytes == null) return; // cancelado
      setState(() {
        _busy = 'Comprobando el paquete…';
        _progress = null;
      });
      final pack = await widget.library.install(bytes);
      _note = (Tone.green, 'Instalado: ${pack.info.name} (${fmtBytes(pack.bytes)}). Ya funciona sin internet.');
      _askUrl = false;
      _url.clear();
    } on FormatException catch (e) {
      _note = (Tone.red, e.message);
    } on Object {
      _note = (Tone.red, 'No se pudo instalar el paquete.');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  void _onProgress(int got, int? total) {
    if (!mounted) return;
    setState(() {
      _busy = total == null ? 'Descargando ${fmtBytes(got)}…' : 'Descargando ${fmtBytes(got)} de ${fmtBytes(total)}…';
      _progress = total == null ? null : got / total;
    });
  }

  void _downloadFromField() {
    final uri = Uri.tryParse(_url.text.trim());
    if (uri == null || !uri.hasAuthority) {
      setState(() => _note = (Tone.red, 'Ese enlace no parece válido.'));
      return;
    }
    _install(() => widget.download(uri, _onProgress));
  }

  Future<void> _loadCatalog() async {
    setState(() {
      _busy = 'Buscando mapas disponibles…';
      _progress = null;
      _note = null;
    });
    try {
      final bytes = await widget.download(widget.catalogUrl, (_, _) {});
      final catalog = PackCatalog.parse(bytes, widget.catalogUrl);
      _catalog = catalog.sortedFor(widget.here);
      if (_catalog!.isEmpty) _note = (Tone.amber, 'Aún no hay mapas publicados.');
    } on FormatException catch (e) {
      _note = (Tone.red, e.message);
    } on Object {
      _note = (Tone.red, 'No se pudo cargar la lista de mapas.');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = _busy != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: ListenableBuilder(
        listenable: widget.library,
        builder: (context, _) {
          final packs = widget.library.packs;
          final installed = {for (final p in packs) p.info.name};
          final catalog = _catalog;
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Mapas de zona', style: Txt.title),
                const SizedBox(height: 4),
                Text(
                  'Senderos, pistas, fuentes, cumbres y refugios de OpenStreetMap. '
                  'Se instalan una vez y funcionan sin internet.',
                  style: Txt.bodySoft,
                ),
                const SizedBox(height: 16),
                if (packs.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Aún no tienes ninguno. Pide el archivo .cwp de tu zona a quien organice la salida, '
                      'o descárgalo con su enlace mientras tengas cobertura.',
                      style: Txt.body.copyWith(fontSize: 14),
                    ),
                  ),
                for (final p in packs)
                  _PackRow(pack: p, here: widget.here, onShow: widget.onShow, library: widget.library),
                const SizedBox(height: 12),
                if (catalog == null)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: busy ? null : _loadCatalog,
                      icon: const Icon(Icons.public_rounded, size: 18),
                      label: const Text('Mapas disponibles para descargar'),
                      style: FilledButton.styleFrom(
                        backgroundColor: Ui.ink,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  )
                else if (catalog.isNotEmpty) ...[
                  Text('Disponibles', style: Txt.caption.copyWith(letterSpacing: 0.8)),
                  const SizedBox(height: 4),
                  for (final e in catalog)
                    _CatalogRow(
                      entry: e,
                      here: widget.here,
                      installed: installed.contains(e.info.name),
                      onDownload: busy ? null : () => _install(() => widget.download(e.url, _onProgress)),
                    ),
                ],
                const SizedBox(height: 12),
                if (busy) ...[
                  Text(_busy!, style: Txt.bodySoft),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(value: _progress, color: Ui.ink, backgroundColor: Ui.track),
                  const SizedBox(height: 12),
                ],
                if (_note case (final tone, final text))
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: tone.bg, borderRadius: BorderRadius.circular(Ui.rInner)),
                    child: Text(text, style: Txt.label.copyWith(fontSize: 13, color: tone.fg)),
                  ),
                if (_askUrl) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    decoration: BoxDecoration(color: Ui.bg, borderRadius: BorderRadius.circular(Ui.rInner)),
                    child: TextField(
                      controller: _url,
                      enabled: !busy,
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      style: Txt.body,
                      onSubmitted: (_) => _downloadFromField(),
                      decoration: InputDecoration(
                        hintText: 'https://…/mi_zona.cwp',
                        hintStyle: Txt.body.copyWith(color: Ui.inkFaint),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: busy ? null : () => _install(widget.pick),
                        icon: const Icon(Icons.folder_open_rounded, size: 18),
                        label: const Text('Importar archivo'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Ui.ink,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: busy ? null : (_askUrl ? _downloadFromField : () => setState(() => _askUrl = true)),
                        icon: const Icon(Icons.link_rounded, size: 18),
                        label: Text(_askUrl ? 'Descargar' : 'Con un enlace'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Ui.ink,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _PackRow extends StatelessWidget {
  const _PackRow({required this.pack, required this.here, required this.onShow, required this.library});
  final InstalledPack pack;
  final GeoPoint? here;
  final ValueChanged<PackInfo> onShow;
  final PackLibrary library;

  @override
  Widget build(BuildContext context) {
    final info = pack.info;
    final inside = here != null && info.covers(here!);
    return InkWell(
      borderRadius: BorderRadius.circular(Ui.rInner),
      onTap: () {
        onShow(info);
        Navigator.pop(context);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            const IconSquare(icon: Icons.terrain_rounded, color: Ui.lime, iconColor: Ui.onAccent, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          info.name,
                          style: Txt.label.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (inside) ...[
                        const SizedBox(width: 8),
                        TagPill(icon: Icons.my_location_rounded, label: 'Estás aquí', tone: Tone.green),
                      ],
                    ],
                  ),
                  Text(
                    '${fmtBytes(pack.bytes)} · datos del ${_date(info.date)}',
                    style: Txt.bodySoft.copyWith(fontSize: 12),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Borrar ${info.name}',
              onPressed: () => library.remove(pack),
              icon: Icon(Icons.delete_outline_rounded, color: Ui.inkSoft),
            ),
          ],
        ),
      ),
    );
  }
}

class _CatalogRow extends StatelessWidget {
  const _CatalogRow({required this.entry, required this.here, required this.installed, required this.onDownload});
  final CatalogEntry entry;
  final GeoPoint? here;
  final bool installed;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    final info = entry.info;
    final h = here;
    final where = h == null
        ? null
        : info.covers(h)
        ? 'Estás aquí'
        : 'a ${Geo.formatDistance(Geo.distanceM(h, info.center))}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          IconSquare(icon: Icons.landscape_rounded, color: Ui.bg, iconColor: Ui.ink, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  info.name,
                  style: Txt.label.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  [fmtBytes(entry.bytes), 'datos del ${_date(info.date)}', ?where].join(' · '),
                  style: Txt.bodySoft.copyWith(fontSize: 12),
                ),
              ],
            ),
          ),
          if (installed)
            TagPill(icon: Icons.check_rounded, label: 'Instalado', tone: Tone.green)
          else
            IconButton(
              tooltip: 'Descargar ${info.name}',
              onPressed: onDownload,
              icon: Icon(Icons.download_rounded, color: Ui.ink),
            ),
        ],
      ),
    );
  }
}

/// "2026-12-17" → "17/12/2026".
String _date(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? iso : '${d.day}/${d.month}/${d.year}';
}
