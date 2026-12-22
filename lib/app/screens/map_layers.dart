import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/imagery.dart';
import '../map/offline_areas.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';

/// El mapa de fondo, como en Google Maps: el propio, el topográfico o la foto aérea.
enum MapBase {
  own('Mapa', 'OpenStreetMap, todo el mundo: caminos, fuentes, refugios', 'assets/map/capas/mapa.jpg'),
  topo('Topográfico', 'Oficial 1:25.000 del IGN (España); fuera, el mapa', 'assets/map/capas/topo.jpg'),
  satellite('Satélite', 'Foto aérea del PNOA, hasta 30 cm', 'assets/map/capas/satelite.jpg');

  const MapBase(this.label, this.detail, this.preview);
  final String label;
  final String detail;
  final String preview;

  TileSource? get source => switch (this) {
    MapBase.own => null,
    MapBase.topo => Ign.topo,
    MapBase.satellite => Ign.satellite,
  };
}

String fmtBytes(int b) => b >= 1 << 30
    ? '${(b / (1 << 30)).toStringAsFixed(1).replaceAll('.', ',')} GB'
    : b >= 1 << 20
    ? '${(b / (1 << 20)).round()} MB'
    : '${(b / 1024).ceil()} KB';

String fmtCount(int n) {
  final s = '$n';
  final out = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write('.');
    out.write(s[i]);
  }
  return out.toString();
}

/// Capas: el mapa de fondo, la cuadrícula militar y los mapas guardados sin conexión.
Future<void> showLayersSheet(
  BuildContext context, {
  required MapBase base,
  required bool grid,
  required ValueChanged<MapBase> onBase,
  required ValueChanged<bool> onGrid,
  bool signals = false,
  int signalCount = 0,
  ValueChanged<bool>? onSignals,
  required OfflineAreas areas,
  required VoidCallback onDownload,
  required VoidCallback onPacks,
  required ValueChanged<OfflineArea> onShowArea,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheet) => ListenableBuilder(
        listenable: areas,
        builder: (ctx, _) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.85),
            child: ListView(
              shrinkWrap: true,
              children: [
                Text('Capas', style: Txt.title),
                const SizedBox(height: 16),
                Caption('Tipo de mapa'),
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (final b in MapBase.values) ...[
                      if (b != MapBase.values.first) const SizedBox(width: 12),
                      Expanded(
                        child: _BaseTile(
                          base: b,
                          selected: b == base,
                          onTap: () {
                            setSheet(() => base = b);
                            onBase(b);
                          },
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Text(base.detail, style: Txt.bodySoft.copyWith(fontSize: 12.5)),
                const SizedBox(height: 18),
                Caption('Encima'),
                const SizedBox(height: 4),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: grid,
                  activeThumbColor: Ui.onInk,
                  activeTrackColor: Ui.ink,
                  onChanged: (v) {
                    setSheet(() => grid = v);
                    onGrid(v);
                  },
                  secondary: Icon(Icons.grid_4x4_rounded, color: Ui.ink),
                  title: Text('Cuadrícula militar (MGRS)', style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    'Cuadros de 1 km con sus cifras, como los mapas del Ejército y ATAK',
                    style: Txt.bodySoft.copyWith(fontSize: 12.5),
                  ),
                ),
                if (onSignals != null)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: signals,
                    activeThumbColor: Ui.onInk,
                    activeTrackColor: Ui.ink,
                    onChanged: (v) {
                      setSheet(() => signals = v);
                      onSignals(v);
                    },
                    secondary: Icon(Icons.crisis_alert_rounded, color: Ui.ink),
                    title: Text('Avisos del vigía', style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      signalCount == 0
                          ? 'Terremotos, fuegos, avisos y lo que citan los canales, en su sitio. Ahora no hay ninguno.'
                          : '$signalCount con sitio: terremotos, fuegos, avisos y coordenadas que citan los canales',
                      style: Txt.bodySoft.copyWith(fontSize: 12.5),
                    ),
                  ),
                const SizedBox(height: 14),
                Caption('Sin conexión'),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    onDownload();
                  },
                  icon: const Icon(Icons.download_for_offline_outlined),
                  label: const Text('Descargar esta zona'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Ui.ink,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Guarda lo que ves en pantalla, en cualquier país. Después funciona sin cobertura.',
                  style: Txt.bodySoft.copyWith(fontSize: 12.5),
                ),
                for (final a in areas.areas.reversed) ...[
                  const SizedBox(height: 10),
                  _AreaRow(
                    area: a,
                    onShow: () {
                      Navigator.pop(ctx);
                      onShowArea(a);
                    },
                    onDelete: () => _confirmDelete(ctx, areas, a),
                  ),
                ],
                const SizedBox(height: 14),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.layers_outlined, color: Ui.ink),
                  title: Text('Paquetes de zona', style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    'Curvas de nivel, relieve sombreado y altitudes para el mapa',
                    style: Txt.bodySoft.copyWith(fontSize: 12.5),
                  ),
                  trailing: Icon(Icons.chevron_right_rounded, color: Ui.inkSoft),
                  onTap: () {
                    Navigator.pop(ctx);
                    onPacks();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _confirmDelete(BuildContext context, OfflineAreas areas, OfflineArea a) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('¿Borrar «${a.name}»?'),
      content: Text('Libera ${fmtBytes(a.bytes)}. Sin conexión ya no se verá ese mapa.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Borrar')),
      ],
    ),
  );
  if (ok == true) await areas.remove(a);
}

class _BaseTile extends StatelessWidget {
  const _BaseTile({required this.base, required this.selected, required this.onTap});
  final MapBase base;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: selected ? Ui.ink : Ui.line, width: selected ? 2.5 : 1),
                image: DecorationImage(image: AssetImage(base.preview), fit: BoxFit.cover),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            base.label,
            style: Txt.label.copyWith(
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? Ui.ink : Ui.inkSoft,
            ),
          ),
        ],
      ),
    ),
  );
}

class _AreaRow extends StatelessWidget {
  const _AreaRow({required this.area, required this.onShow, required this.onDelete});
  final OfflineArea area;
  final VoidCallback onShow;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final layers = [
      if (area.layers.containsKey(Ign.topo.id)) 'topográfico',
      if (area.layers.containsKey(Ign.satellite.id)) 'satélite',
    ].join(' y ');
    final d = area.date;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(color: Ui.bg, borderRadius: BorderRadius.circular(Ui.rInner)),
      child: Row(
        children: [
          Icon(
            area.complete ? Icons.offline_pin_rounded : Icons.error_outline_rounded,
            color: area.complete ? Tone.green.fg : Tone.amber.fg,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(area.name, style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                Text(
                  '${layers[0].toUpperCase()}${layers.substring(1)} · ${fmtBytes(area.bytes)} · '
                  '${d.day}/${d.month}/${d.year}${area.complete ? '' : ' · a medias'}',
                  style: Txt.bodySoft.copyWith(fontSize: 12),
                ),
              ],
            ),
          ),
          TextButton(onPressed: onShow, child: const Text('Ver')),
          IconButton(
            tooltip: 'Borrar ${area.name}',
            onPressed: onDelete,
            icon: Icon(Icons.delete_outline_rounded, color: Ui.inkSoft),
          ),
        ],
      ),
    );
  }
}

/// Descargar lo que se ve en pantalla: qué capas, con cuánto detalle y cuánto ocupa.
Future<void> showDownloadSheet(
  BuildContext context, {
  required OfflineAreas areas,
  required double west,
  required double south,
  required double east,
  required double north,
  required String suggestedName,
}) {
  final name = TextEditingController(text: suggestedName);
  final inSpain = Ign.covers((north + south) / 2, (west + east) / 2);
  var osm = true;
  var topo = inSpain;
  var satZoom = inSpain ? 17 : 0; // 0 = sin satélite
  String? error;
  OfflineArea? done;
  AreaJob? running; // sigue a la vista hasta que llega el resultado

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheet) => ListenableBuilder(
        listenable: areas,
        builder: (ctx, _) {
          final layers = {
            if (osm) Osm.source: Osm.source.maxZoom,
            if (topo && inSpain) Ign.topo: Ign.topo.maxZoom,
            if (satZoom > 0 && inSpain) Ign.satellite: satZoom,
          };
          var tiles = 0, bytes = 0;
          for (final MapEntry(key: src, value: z) in layers.entries) {
            final n = TileMath.count(west, south, east, north, z);
            tiles += n;
            bytes += n * OfflineAreas.averageBytes(src.id);
          }
          final tooBig = OfflineAreas.tooBig(west, south, east, north, layers);
          final widthKm = (east - west) * 111.32 * _cosDeg((north + south) / 2);
          final heightKm = (north - south) * 110.57;

          Widget body;
          if (areas.job case final j?) running = j;
          final job = running;
          if (job != null && done == null && error == null) {
            body = ListenableBuilder(
              listenable: job,
              builder: (ctx, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Descargando «${job.name}»', style: Txt.title),
                  const SizedBox(height: 16),
                  LinearProgressIndicator(
                    value: job.total == 0 ? null : job.done / job.total,
                    color: Ui.ink,
                    backgroundColor: Ui.track,
                    minHeight: 6,
                    borderRadius: BorderRadius.circular(3),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${fmtCount(job.done)} de ${fmtCount(job.total)} teselas · ${fmtBytes(job.bytes)}'
                    '${job.failed > 0 ? ' · ${job.failed} fallidas' : ''}',
                    style: Txt.bodySoft,
                  ),
                  const SizedBox(height: 4),
                  Text('Puedes cerrar esto: sigue descargando.', style: Txt.bodySoft.copyWith(fontSize: 12.5)),
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: job.cancelled ? null : job.cancel,
                    child: Text(job.cancelled ? 'Cancelando…' : 'Cancelar'),
                  ),
                ],
              ),
            );
          } else if (done case final a?) {
            body = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(
                  a.complete ? Icons.offline_pin_rounded : Icons.error_outline_rounded,
                  size: 40,
                  color: a.complete ? Tone.green.fg : Tone.amber.fg,
                ),
                const SizedBox(height: 10),
                Text(
                  a.complete ? '«${a.name}» guardada' : '«${a.name}» guardada a medias',
                  style: Txt.title,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 6),
                Text(
                  a.complete
                      ? '${fmtBytes(a.bytes)}. Ya funciona sin cobertura.'
                      : '${fmtBytes(a.bytes)}. Faltan teselas (sin red o cancelada): vuelve a descargarla para completarla.',
                  style: Txt.bodySoft,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: FilledButton.styleFrom(backgroundColor: Ui.ink),
                  child: const Text('Listo'),
                ),
              ],
            );
          } else {
            body = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Descargar esta zona', style: Txt.title),
                const SizedBox(height: 4),
                Text('Lo que ves en pantalla: ${_km(widthKm)} × ${_km(heightKm)}.', style: Txt.bodySoft),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                  decoration: BoxDecoration(color: Ui.bg, borderRadius: BorderRadius.circular(Ui.rInner)),
                  child: TextField(
                    controller: name,
                    style: Txt.body,
                    decoration: const InputDecoration(labelText: 'Nombre'),
                  ),
                ),
                const SizedBox(height: 8),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: osm,
                  activeColor: Ui.ink,
                  onChanged: (v) => setSheet(() => osm = v ?? false),
                  title: Text('Mapa', style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    'OpenStreetMap: caminos, pueblos, fuentes, refugios, hospitales y zonas militares',
                    style: Txt.bodySoft.copyWith(fontSize: 12.5),
                  ),
                ),
                if (inSpain) ...[
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: topo,
                    activeColor: Ui.ink,
                    onChanged: (v) => setSheet(() => topo = v ?? false),
                    title: Text('Topográfico', style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                    subtitle: Text('1:25.000, curvas, caminos y nombres', style: Txt.bodySoft.copyWith(fontSize: 12.5)),
                  ),
                  const SizedBox(height: 4),
                  Text('Satélite', style: Txt.body.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (z, label) in [(0, 'No'), (17, 'Normal (1 m)'), (18, 'Máximo (50 cm)')])
                        ChoiceChip(
                          label: Text(label),
                          selected: satZoom == z,
                          onSelected: (_) => setSheet(() => satZoom = z),
                        ),
                    ],
                  ),
                ] else
                  Text(
                    'El topográfico y el satélite del IGN solo cubren España.',
                    style: Txt.bodySoft.copyWith(fontSize: 12.5),
                  ),
                const SizedBox(height: 14),
                Text(
                  tooBig ?? 'Ocupará unos ${fmtBytes(bytes)} (${fmtCount(tiles)} teselas).',
                  style: Txt.body.copyWith(color: tooBig != null ? Tone.red.fg : Ui.ink),
                ),
                if (error case final e?) ...[
                  const SizedBox(height: 6),
                  Text(e, style: Txt.bodySoft.copyWith(color: Tone.red.fg)),
                ],
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: tooBig != null || tiles == 0
                      ? null
                      : () async {
                          final future = areas.download(
                            name: name.text.trim().isEmpty ? suggestedName : name.text.trim(),
                            west: west,
                            south: south,
                            east: east,
                            north: north,
                            layers: layers,
                          );
                          setSheet(() {}); // ya hay job: pasa a la barra de progreso
                          try {
                            final a = await future;
                            if (ctx.mounted) setSheet(() => done = a);
                          } on Object catch (e) {
                            if (ctx.mounted) {
                              setSheet(() {
                                running = null;
                                error = e is FormatException ? e.message : 'No se pudo descargar: $e';
                              });
                            }
                          }
                        },
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('Descargar'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Ui.ink,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'OpenStreetMap (ODbL) vía OpenFreeMap${inSpain ? ' e IGN (CC BY 4.0)' : ''}. '
                  'Hace falta internet solo ahora.',
                  style: Txt.caption.copyWith(letterSpacing: 0),
                  textAlign: TextAlign.center,
                ),
              ],
            );
          }
          return Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(ctx).bottom),
            child: SingleChildScrollView(child: body),
          );
        },
      ),
    ),
  );
}

double _cosDeg(double d) => cos(d * pi / 180);

String _km(double km) => km >= 10 ? '${km.round()} km' : '${km.toStringAsFixed(1).replaceAll('.', ',')} km';
