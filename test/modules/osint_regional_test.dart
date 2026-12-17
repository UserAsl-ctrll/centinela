import 'dart:io';

import 'package:centinela/core/events.dart';
import 'package:centinela/modules/osint/regional.dart';
import 'package:flutter_test/flutter_test.dart';

/// Aviso real de AEMET (viento amarillo en el Valle del Tajo), tal cual lo
/// sirve el servidor público de alertas de KDE.
final capXml = File('test/fixtures/cap_aemet_viento.xml').readAsStringSync();

const toledo = GeoPoint(39.86, -4.02); // dentro de la zona del aviso
const madrid = GeoPoint(40.42, -3.70); // fuera, a unos 30 km

String capWith({String status = 'Actual', String msgType = 'Alert', String colour = 'amarillo', String id = 'X1'}) =>
    capXml
        .replaceFirst('<status>Actual</status>', '<status>$status</status>')
        .replaceFirst('<msgType>Alert</msgType>', '<msgType>$msgType</msgType>')
        .replaceAll('<value>amarillo</value>', '<value>$colour</value>')
        .replaceFirst(RegExp(r'<identifier>[^<]+</identifier>'), '<identifier>$id</identifier>');

Map<String, Object?> emsc(List<Map<String, Object?>> quakes) => {
  'type': 'FeatureCollection',
  'metadata': {'count': quakes.length},
  'features': [
    for (final q in quakes)
      {
        'type': 'Feature',
        'geometry': {
          'type': 'Point',
          'coordinates': [q['lon'], q['lat'], -10.0],
        },
        'id': q['id'],
        'properties': {
          'source_id': '1',
          'source_catalog': 'EMSC-RTS',
          'lastupdate': '2026-12-17T07:00:00Z',
          'time': q['time'] ?? '2026-12-17T06:42:29.65Z',
          'flynn_region': q['region'] ?? 'STRAIT OF GIBRALTAR',
          'lat': q['lat'],
          'lon': q['lon'],
          'depth': 10.0,
          'evtype': 'ke',
          'auth': 'IGN',
          'mag': q['mag'],
          'magtype': 'ml',
          'unid': q['id'],
        },
      },
  ],
};

const firmsHeader =
    'latitude,longitude,bright_ti4,scan,track,acq_date,acq_time,satellite,confidence,version,bright_ti5,frp,daynight';

String firmsRow(double lat, double lon, {String conf = 'nominal', double frp = 3, String time = '1236'}) =>
    '$lat,$lon,330.1,0.4,0.4,2026-12-17,$time,N20,$conf,2.0NRT,290.2,$frp,D';

void main() {
  final now = DateTime.utc(2026, 12, 17, 8);

  group('avisos oficiales (CAP)', () {
    test('lee un aviso real de AEMET en español', () {
      final a = Regional.parseCap(capXml)!;
      expect(a.sender, 'http://www.aemet.es');
      expect(a.event, 'Aviso de vientos de nivel amarillo');
      expect(a.severity, 'Moderate');
      expect(a.colour, 'amarillo');
      expect(a.areaDesc, 'Valle del Tajo');
      expect(a.description, startsWith('Rachas máximas: 70 km/h'));
      expect(a.onset, DateTime.utc(2026, 12, 19, 11));
      expect(a.expires, DateTime.utc(2026, 12, 19, 18, 59, 59));
      expect(a.polygons.single, hasLength(greaterThan(50)));
    });

    test('dentro de la zona = te afecta; fuera, la distancia al borde', () {
      final a = Regional.parseCap(capXml)!;
      expect(a.distanceKm(toledo), 0);
      expect(a.distanceKm(madrid), inInclusiveRange(15, 40));

      final inside = Regional.capItem(a, toledo, now)!;
      expect(inside.feed, 'cap');
      expect(inside.affectsYou, isTrue);
      expect(inside.isNear, isTrue);
      expect(inside.level, WorldLevel.elevated);
      expect(inside.hazard, WorldHazard.wind);
      expect(inside.place, 'Valle del Tajo');
      expect(inside.detail, contains('70 km/h'));
      expect(inside.detail, contains('(AEMET'));
      expect(inside.url, 'https://www.aemet.es/es/eltiempo/prediccion/avisos');

      final outside = Regional.capItem(a, madrid, now)!;
      expect(outside.affectsYou, isFalse);
      expect(outside.isNear, isTrue);
    });

    test('el mismo aviso reemitido en naranja conserva el id y sube de nivel', () {
      final yellow = Regional.capItem(Regional.parseCap(capWith(id: 'A'))!, toledo, now)!;
      final orange = Regional.capItem(Regional.parseCap(capWith(id: 'B', colour: 'naranja'))!, toledo, now)!;
      expect(orange.id, yellow.id);
      expect(orange.level, WorldLevel.high);
      final red = Regional.parseCap(capWith(colour: 'rojo'))!;
      expect(Regional.capItem(red, toledo, now)!.level, WorldLevel.critical);
    });

    test('pruebas, cancelaciones, caducados y basura no cuentan', () {
      expect(Regional.parseCap(capWith(status: 'Exercise')), isNull);
      expect(Regional.parseCap(capWith(msgType: 'Cancel')), isNull);
      expect(Regional.parseCap('<html>302 Found</html>'), isNull);
      expect(Regional.parseCap('no es xml <<<'), isNull);
      final a = Regional.parseCap(capXml)!;
      expect(Regional.capItem(a, toledo, DateTime.utc(2026, 12, 20)), isNull);
    });

    test('tipo de amenaza por las palabras del aviso', () {
      expect(Regional.capHazard('Aviso de nevadas de nivel amarillo NE;Nevadas'), WorldHazard.snow);
      expect(Regional.capHazard('Aviso de temperaturas máximas de nivel naranja'), WorldHazard.heat);
      expect(Regional.capHazard('Aviso de temperaturas mínimas de nivel amarillo'), WorldHazard.cold);
      expect(Regional.capHazard('Aviso de tormentas de nivel amarillo'), WorldHazard.storm);
      expect(Regional.capHazard('Moderate flooding warning'), WorldHazard.flood);
      expect(Regional.capHazard('Aviso de fenómenos costeros'), WorldHazard.other);
      expect(Regional.capHazard('Riesgo de incendio forestal'), WorldHazard.wildfire);
    });

    test('la consulta pide un recuadro pequeño alrededor de ti', () {
      final u = Regional.capAreaUri(madrid);
      expect(u.host, 'alerts.kde.org');
      expect(u.path, '/alert/area');
      expect(double.parse(u.queryParameters['min_lat']!), closeTo(40.17, 0.001));
      expect(double.parse(u.queryParameters['max_lat']!), closeTo(40.67, 0.001));
      expect(double.parse(u.queryParameters['min_lon']!), lessThan(-3.95));
      expect(Regional.parseCapIds(['a', 1, null, 'b']), ['a', 'b']);
      expect(Regional.parseCapIds({'x': 1}), isEmpty);
    });
  });

  group('terremotos cercanos (EMSC)', () {
    test('nivel según magnitud y distancia; nombre de la zona legible', () {
      final items = Regional.parseEmsc(
        emsc([
          {'id': 'a', 'mag': 4.6, 'lat': 37.0, 'lon': -3.6, 'region': 'SOUTHERN SPAIN'},
          {'id': 'b', 'mag': 2.6, 'lat': 36.5, 'lon': -3.7},
          {'id': 'c', 'mag': 3.8, 'lat': 37.3, 'lon': -3.7},
        ]),
        const GeoPoint(37.18, -3.6), // Granada
      );
      expect(items.map((i) => i.id), ['emsc:a', 'emsc:b', 'emsc:c']);
      expect(items[0].level, WorldLevel.high);
      expect(items[0].title, 'Terremoto M4,6');
      expect(items[0].place, 'Southern Spain');
      expect(items[0].distanceKm, closeTo(20, 2));
      expect(items[0].detail, contains('Se nota en la zona'));
      expect(items[0].url, 'https://www.seismicportal.eu/eventdetails.html?unid=a');
      expect(items[1].level, WorldLevel.low);
      expect(items[1].place, 'Strait of Gibraltar');
      expect(items[2].level, WorldLevel.elevated);
    });

    test('reglas de nivel', () {
      expect(Regional.quakeLevel(6.8, 100), WorldLevel.critical);
      expect(Regional.quakeLevel(5.6, 280), WorldLevel.high);
      expect(Regional.quakeLevel(4.6, 280), WorldLevel.elevated);
      expect(Regional.quakeLevel(3.6, 150), WorldLevel.low);
      expect(Regional.parseEmsc(null, madrid), isEmpty);
      expect(Regional.parseEmsc({'features': 'x'}, madrid), isEmpty);
    });
  });

  group('fuegos por satélite (FIRMS)', () {
    test('agrupa focos cercanos, ignora los lejanos y los de baja confianza', () {
      final csv = [
        firmsHeader,
        firmsRow(40.45, -3.70, time: '0130'), // ≈ 3 km
        firmsRow(40.452, -3.702, frp: 12, time: '1236'), // mismo fuego
        firmsRow(40.60, -3.70), // ≈ 20 km, aislado
        firmsRow(40.43, -3.69, conf: 'low'), // baja confianza
        firmsRow(48.27, 14.33), // Austria
        '40.1,bad',
      ].join('\n');
      final items = Regional.parseFirms(csv, madrid, now);
      expect(items, hasLength(2));
      final near = items.first;
      expect(near.hazard, WorldHazard.wildfire);
      expect(near.level, WorldLevel.elevated, reason: 'dos focos a menos de 10 km');
      expect(near.detail, startsWith('2 focos de calor'));
      expect(near.detail, contains('calor de una industria'));
      expect(near.at, DateTime.utc(2026, 12, 17, 12, 36));
      expect(near.distanceKm, closeTo(3.4, 0.5));
      expect(items[1].level, WorldLevel.low);
      expect(items[1].place, 'A 20 km de ti');
      expect(Regional.parseFirms('', madrid, now), isEmpty);
      expect(Regional.parseFirms('a,b\n1,2', madrid, now), isEmpty);
    });

    test('fichero de la región según dónde estás', () {
      expect(Regional.firmsUri(madrid)!.path, endsWith('J1_VIIRS_C2_Europe_24h.csv'));
      expect(Regional.firmsUri(const GeoPoint(28.1, -15.4))!.path, contains('Europe'), reason: 'Canarias');
      expect(Regional.firmsUri(const GeoPoint(34.05, -118.25))!.path, contains('USA_contiguous'));
      expect(Regional.firmsUri(const GeoPoint(-33.45, -70.66))!.path, contains('South_America'));
      expect(Regional.firmsUri(const GeoPoint(0, -30)), isNull, reason: 'en mitad del Atlántico');
    });
  });

  test('fecha local corta para los avisos', () {
    final s = Regional.fmtLocal(DateTime.utc(2026, 12, 19, 11));
    expect(s, matches(RegExp(r'^(lun|mar|mié|jue|vie|sáb|dom) \d{1,2}/12 \d\d:\d\d$')));
  });
}
