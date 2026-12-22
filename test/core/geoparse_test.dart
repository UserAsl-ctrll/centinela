import 'package:centinela/app/map/signals.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/geoparse.dart';
import 'package:centinela/core/watch.dart';
import 'package:centinela/core/watch_voices.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('coordenadas en texto libre: decimales, grados-minutos-segundos y MGRS', () {
    final a = GeoParse.find('Explosión cerca de la central (47.5123, 34.5856). Sin heridos.');
    expect(a.single.point.lat, closeTo(47.5123, 1e-9));
    expect(a.single.point.lon, closeTo(34.5856, 1e-9));
    expect(a.single.raw, '47.5123, 34.5856');

    final b = GeoParse.find('Columna vista en 48°30\'44"N 35°02\'46"E a las 06:10');
    expect(b.single.point.lat, closeTo(48.5122, 1e-3));
    expect(b.single.point.lon, closeTo(35.0461, 1e-3));

    // MGRS del Ejército: 30S WF 81 73 está en Cabo de Gata (ver coords_test).
    final c = GeoParse.find('Punto de reunión 30S WF 81000 73000, a las 22:00.');
    expect(c.single.point.lat, closeTo(36.8, 0.1));
    expect(c.single.point.lon, closeTo(-2.1, 0.1));

    // Hemisferio con letra: sur y oeste en negativo.
    final d = GeoParse.find('Avistamiento: 33.4489 S, 70.6693 W');
    expect(d.single.point.lat, closeTo(-33.4489, 1e-9));
    expect(d.single.point.lon, closeTo(-70.6693, 1e-9));
  });

  test('sin falsos positivos: cifras, horas, versiones, 0,0 y repeticiones', () {
    for (final t in [
      'El 12.5 % de la población, 3.2 millones',
      'Subió a 1.234 y bajó a 1.230 dólares', // tres decimales pero no son un sitio con separador
      'Versión 2.10.3 publicada a las 14.30',
      'Coordenadas 0.000, 0.000 sin datos',
      'Teléfono 112 y 091',
      'ab 30swf 1234 5678', // MGRS en minúsculas: no se fía
    ]) {
      expect(GeoParse.find(t), isEmpty, reason: t);
    }
    // El mismo sitio dicho dos veces cuenta una.
    expect(GeoParse.find('En 40.4168, -3.7038 (40.41681, -3.70381)'), hasLength(1));
    // Fuera del mundo: no.
    expect(GeoParse.find('Lectura 95.1234, 200.5678'), isEmpty);
  });

  test('señales: las que traen sitio y las que lo llevan escrito, sin las viejas', () {
    final now = DateTime.utc(2026, 12, 22, 12);
    final world = WorldSnapshot(
      source: 'osint',
      at: now,
      index: 20,
      trend: WorldTrend.steady,
      checkedAt: now,
      feeds: const [WorldFeedStatus(id: 'usgs', name: 'USGS · terremotos', ok: true, count: 2)],
      items: [
        WorldItem(
          id: 'usgs:1',
          feed: 'usgs',
          hazard: WorldHazard.earthquake,
          level: WorldLevel.high,
          title: 'Terremoto M6,1',
          at: now.subtract(const Duration(hours: 3)),
          point: const GeoPoint(38.1, 20.4),
        ),
        WorldItem(
          id: 'cap:2',
          feed: 'cap',
          hazard: WorldHazard.wildfire,
          level: WorldLevel.elevated,
          title: 'Incendio forestal',
          detail: 'Frente activo en 37.1234, -3.4567. Evitar la zona.',
          at: now.subtract(const Duration(hours: 1)),
        ),
        WorldItem(
          id: 'usgs:viejo',
          feed: 'usgs',
          hazard: WorldHazard.earthquake,
          level: WorldLevel.critical,
          title: 'Terremoto de hace un mes',
          at: now.subtract(const Duration(days: 30)),
          point: const GeoPoint(10, 10),
        ),
        WorldItem(
          id: 'gdelt:3',
          feed: 'gdelt',
          hazard: WorldHazard.unrest,
          level: WorldLevel.low,
          title: 'Sin sitio',
          at: now,
        ),
      ],
    );
    final voices = VoicesBoard(
      source: 'watch',
      at: now,
      volume: const {},
      sources: const [],
      topics: [
        VoiceTopic(
          id: 't',
          label: 'Ucrania',
          headline: 'x',
          firstAt: now,
          lastAt: now,
          slots: [
            VoiceSlot(
              bloc: Bloc.values.first,
              items: [
                VoiceItem(
                  sourceId: 'canal',
                  sourceName: 'Canal público',
                  bloc: Bloc.values.first,
                  kind: WatchSourceKind.values.first,
                  reliability: Reliability.values.first,
                  title: 'Ataque con drones en 37U DQ 12345 67890',
                  url: 'https://t.me/s/canal/1',
                  at: now.subtract(const Duration(hours: 2)),
                ),
              ],
            ),
          ],
        ),
      ],
    );
    final s = MapSignals.collect(world: world, voices: voices, now: now);
    expect(s.map((x) => x.title), ['Terremoto M6,1', 'Incendio forestal', 'Ataque con drones en 37U DQ 12345 67890']);
    expect(s[0].source, 'USGS · terremotos');
    expect(s[0].fromText, isFalse);
    expect(s[1].written, '37.1234, -3.4567');
    expect(s[1].point.lon, closeTo(-3.4567, 1e-9));
    expect(s[2].fromText, isTrue);
    expect(s[2].source, startsWith('Canal público'));
    expect(s[2].url, 'https://t.me/s/canal/1');
  });
}
