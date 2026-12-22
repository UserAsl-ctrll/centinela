import '../../core/events.dart';
import '../../core/geoparse.dart';
import '../../core/watch_voices.dart';

/// Un aviso del vigía con sitio, listo para ponerlo en el mapa.
class MapSignal {
  const MapSignal({
    required this.id,
    required this.point,
    required this.title,
    required this.source,
    required this.at,
    required this.level,
    required this.hazard,
    this.detail = '',
    this.url,
    this.written,
  });
  final String id;
  final GeoPoint point;
  final String title;

  /// De dónde viene (el nombre de la fuente, no un id).
  final String source;
  final DateTime at;
  final WorldLevel level;
  final WorldHazard hazard;
  final String detail;
  final String? url;

  /// Si el sitio no lo da la fuente sino que va escrito en el texto (un canal
  /// que cita unas coordenadas), cómo venía escrito. Es un indicio: nadie lo
  /// ha comprobado.
  final String? written;
  bool get fromText => written != null;
}

/// Junta en una lista los avisos del vigía que tienen sitio: los que lo traen
/// de la fuente (terremotos, fuegos, avisos oficiales…) y los que lo llevan
/// escrito en el texto, también los de los canales que escucha Centinela.
abstract final class MapSignals {
  /// Lo de más de una semana ya no sirve para decidir nada sobre el terreno.
  static const maxAge = Duration(days: 7);

  static List<MapSignal> collect({WorldSnapshot? world, VoicesBoard? voices, required DateTime now}) {
    final out = <MapSignal>[];
    final seen = <String>{};
    void add(MapSignal s) {
      if (now.difference(s.at) > maxAge || !seen.add(s.id)) return;
      out.add(s);
    }

    if (world != null) {
      final names = {for (final f in world.feeds) f.id: f.name};
      for (final i in world.items) {
        final source = [names[i.feed] ?? i.feed, if (i.via != null) 'por la malla: ${i.via}'].join(' · ');
        if (i.point case final p?) {
          add(
            MapSignal(
              id: i.id,
              point: p,
              title: i.title,
              source: source,
              at: i.at,
              level: i.level,
              hazard: i.hazard,
              detail: i.detail,
              url: i.url,
            ),
          );
          continue;
        }
        final found = GeoParse.find('${i.title}\n${i.detail}');
        for (final (n, f) in found.indexed) {
          add(
            MapSignal(
              id: '${i.id}#$n',
              point: f.point,
              title: i.title,
              source: source,
              at: i.at,
              level: i.level,
              hazard: i.hazard,
              detail: i.detail,
              url: i.url,
              written: f.raw,
            ),
          );
        }
      }
    }

    if (voices != null) {
      for (final t in voices.topics) {
        for (final slot in t.slots) {
          for (final v in slot.items) {
            final found = GeoParse.find('${v.title}\n${v.summary}');
            for (final (n, f) in found.indexed) {
              add(
                MapSignal(
                  id: 'voz:${v.url ?? '${v.sourceId}:${v.title.hashCode}'}#$n',
                  point: f.point,
                  title: v.title,
                  source: '${v.sourceName} · ${v.voice}',
                  at: v.at,
                  level: WorldLevel.elevated,
                  hazard: WorldHazard.unrest,
                  detail: v.summary,
                  url: v.url,
                  written: f.raw,
                ),
              );
            }
          }
        }
      }
    }

    // Lo más grave primero: si hay que dejar fuera alguno, que sea lo leve.
    out.sort((a, b) {
      final l = b.level.index.compareTo(a.level.index);
      return l != 0 ? l : b.at.compareTo(a.at);
    });
    return out;
  }
}
