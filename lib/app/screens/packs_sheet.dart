import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/geo.dart';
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
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (_) => _PacksSheet(library: library, here: here, onShow: onShow, pick: pick, download: download),
);

class _PacksSheet extends StatefulWidget {
  const _PacksSheet({
    required this.library,
    required this.here,
    required this.onShow,
    required this.pick,
    required this.download,
  });
  final PackLibrary library;
  final GeoPoint? here;
  final ValueChanged<PackInfo> onShow;
  final PickBytes pick;
  final DownloadBytes download;

  @override
  State<_PacksSheet> createState() => _PacksSheetState();
}

class _PacksSheetState extends State<_PacksSheet> {
  final _url = TextEditingController();
  bool _askUrl = false;
  String? _busy; // texto de progreso
  double? _progress;
  (Tone, String)? _note;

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

  void _downloadFromField() {
    final uri = Uri.tryParse(_url.text.trim());
    if (uri == null || !uri.hasAuthority) {
      setState(() => _note = (Tone.red, 'Ese enlace no parece válido.'));
      return;
    }
    _install(
      () => widget.download(uri, (got, total) {
        if (!mounted) return;
        setState(() {
          _busy = total == null
              ? 'Descargando ${fmtBytes(got)}…'
              : 'Descargando ${fmtBytes(got)} de ${fmtBytes(total)}…';
          _progress = total == null ? null : got / total;
        });
      }),
    );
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
          return Column(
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
                    child: FilledButton.icon(
                      onPressed: busy ? null : (_askUrl ? _downloadFromField : () => setState(() => _askUrl = true)),
                      icon: const Icon(Icons.download_rounded, size: 18),
                      label: Text(_askUrl ? 'Descargar' : 'Con un enlace'),
                      style: FilledButton.styleFrom(
                        backgroundColor: Ui.ink,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                ],
              ),
            ],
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
            const IconSquare(icon: Icons.terrain_rounded, color: Ui.lime, iconColor: Ui.ink, size: 40),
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
              icon: const Icon(Icons.delete_outline_rounded, color: Ui.inkSoft),
            ),
          ],
        ),
      ),
    );
  }
}

/// "2026-12-17" → "17/12/2026".
String _date(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? iso : '${d.day}/${d.month}/${d.year}';
}
