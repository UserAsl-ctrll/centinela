import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/imagery.dart';
import '../ui/tokens.dart';
import 'world_home.dart' show openSource;

/// "Ver desde el satélite": antes y después de un suceso, en color real a
/// 30 m (las pasadas con menos nubes), y las luces de noche. Imágenes de la
/// NASA, abiertas y sin clave.
class SatelliteSheet extends StatefulWidget {
  const SatelliteSheet({
    super.key,
    required this.name,
    required this.lat,
    required this.lon,
    required this.event,
    required this.now,
    this.scenes,
  });
  final String name;
  final double lat;
  final double lon;

  /// Cuándo pasó (o hoy): separa el antes del después.
  final DateTime event;
  final DateTime now;

  /// Para pruebas: las pasadas ya conocidas (sin ir al catálogo).
  final Future<List<SatScene>>? scenes;

  static Future<void> show(
    BuildContext context, {
    required String name,
    required double lat,
    required double lon,
    required DateTime event,
    required DateTime now,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Ui.bg,
    builder: (_) => SatelliteSheet(name: name, lat: lat, lon: lon, event: event, now: now),
  );

  /// Las pasadas de HLS (Sentinel-2 y Landsat) de los últimos 60 días.
  static Future<List<SatScene>> catalog(double lat, double lon, DateTime now) async {
    final from = now.subtract(const Duration(days: 60));
    final out = <SatScene>[];
    for (final MapEntry(key: short, value: mission) in Cmr.missions.entries) {
      try {
        out.addAll(Cmr.parse(await _json(Cmr.uri(short, lat, lon, from, now)), mission: mission));
      } catch (_) {}
    }
    return out;
  }

  static Future<Object?> _json(Uri u) async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await c.getUrl(u);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final res = await req.close().timeout(const Duration(seconds: 25));
      if (res.statusCode != 200) throw HttpException('${res.statusCode}');
      return jsonDecode(await res.transform(utf8.decoder).join());
    } finally {
      c.close(force: true);
    }
  }

  @override
  State<SatelliteSheet> createState() => _SatelliteSheetState();
}

class _SatelliteSheetState extends State<SatelliteSheet> {
  late final Future<List<SatScene>> _scenes = widget.scenes ?? SatelliteSheet.catalog(widget.lat, widget.lon, widget.now);

  String _d(DateTime d) => '${d.day}/${d.month}/${d.year}';

  Widget _pair(String a, Uri ua, String b, Uri ub) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: _Shot(label: a, uri: ua)),
      const SizedBox(width: 8),
      Expanded(child: _Shot(label: b, uri: ub)),
    ],
  );

  Widget _section(String t) => Padding(padding: const EdgeInsets.only(top: 20, bottom: 8), child: Text(t, style: Txt.caption));

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final yesterday = w.now.subtract(const Duration(days: 1));
    final beforeNight = w.event.subtract(const Duration(days: 14));
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          Text('${w.name} desde el satélite', style: Txt.headline.copyWith(fontSize: 22)),
          const SizedBox(height: 6),
          Text(
            'Imágenes abiertas de la NASA. A 30 m se ven incendios, humo, inundaciones, zonas quemadas, campamentos '
            'grandes o ciudades a oscuras; no se ven tanques ni tropas (eso es satélite de pago).',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
          _section('COLOR REAL · 30 M · ANTES Y DESPUÉS'),
          FutureBuilder<List<SatScene>>(
            future: _scenes,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
              }
              final p = Cmr.pair(snap.data ?? const [], w.event);
              if (p.before == null || p.after == null) {
                final from = w.event.subtract(const Duration(days: 10));
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sin pasadas a 30 m con pocas nubes antes y después. Va la imagen diaria a 250 m (MODIS):',
                      style: Txt.bodySoft.copyWith(fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    _pair(
                      'Antes · ${_d(from)}',
                      Gibs.wms(Gibs.trueColorDaily, w.lat, w.lon, from, km: 120),
                      'Ayer · ${_d(yesterday)}',
                      Gibs.wms(Gibs.trueColorDaily, w.lat, w.lon, yesterday, km: 120),
                    ),
                  ],
                );
              }
              final b = p.before!, a = p.after!;
              return _pair(
                'Antes · ${_d(b.day)} · ${b.mission} · nubes ${b.cloud.round()} %',
                Gibs.wms(Gibs.trueColor30m, w.lat, w.lon, b.day),
                'Después · ${_d(a.day)} · ${a.mission} · nubes ${a.cloud.round()} %',
                Gibs.wms(Gibs.trueColor30m, w.lat, w.lon, a.day),
              );
            },
          ),
          _section('LUCES DE NOCHE · 500 M'),
          _pair(
            'Hace dos semanas · ${_d(beforeNight)}',
            Gibs.wms(Gibs.nightLights, w.lat, w.lon, beforeNight, km: 60),
            'Anoche · ${_d(yesterday)}',
            Gibs.wms(Gibs.nightLights, w.lat, w.lon, yesterday, km: 60),
          ),
          const SizedBox(height: 6),
          Text(
            'Una ciudad que se apaga puede ser un apagón (ataques a la red, cortes)… o nubes. Compara varias noches.',
            style: Txt.bodySoft.copyWith(fontSize: 12),
          ),
          _section('MIRARLO TÚ'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => openSource(Gibs.worldview(w.lat, w.lon, yesterday).toString()),
                icon: const Icon(Icons.public_rounded, size: 18),
                label: const Text('NASA Worldview'),
              ),
              OutlinedButton.icon(
                onPressed: () => openSource(Gibs.copernicus(w.lat, w.lon, w.now).toString()),
                icon: const Icon(Icons.satellite_alt_rounded, size: 18),
                label: const Text('Copernicus (10 m)'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text('Imágenes: NASA GIBS (HLS, MODIS, VIIRS), dominio público.', style: Txt.caption.copyWith(fontSize: 10)),
        ],
      ),
    );
  }
}

class _Shot extends StatelessWidget {
  const _Shot({required this.label, required this.uri});
  final String label;
  final Uri uri;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AspectRatio(
          aspectRatio: 1,
          child: ColoredBox(
            color: Ui.card,
            child: Image.network(
              uri.toString(),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Center(child: Text('Sin imagen', style: Txt.bodySoft.copyWith(fontSize: 11))),
              loadingBuilder: (_, child, p) =>
                  p == null ? child : const Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
            ),
          ),
        ),
      ),
      const SizedBox(height: 4),
      Text(label, style: Txt.caption.copyWith(fontSize: 10), maxLines: 2),
    ],
  );
}

/// Botón para abrir la hoja desde cualquier sitio.
class SatelliteButton extends StatelessWidget {
  const SatelliteButton({
    super.key,
    required this.name,
    required this.lat,
    required this.lon,
    required this.event,
    required this.now,
  });
  final String name;
  final double lat;
  final double lon;
  final DateTime event;
  final DateTime now;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: () => SatelliteSheet.show(context, name: name, lat: lat, lon: lon, event: event, now: now),
    icon: Icon(Icons.satellite_alt_outlined, size: 18, color: Tone.blue.fg),
    label: Text('Ver $name desde el satélite', style: Txt.label.copyWith(fontSize: 12, color: Tone.blue.fg)),
  );
}
