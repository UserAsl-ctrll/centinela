import 'package:centinela/core/coords.dart';
import 'package:centinela/core/geo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Valores de referencia calculados con PROJ (pyproj, EPSG:326xx/327xx).
  const refs = [
    (40.416775, -3.703790, '30T 440291 4474255'), // Madrid, Puerta del Sol
    (36.8123, -2.1234, '30S 578189 4074409'), // Cabo de Gata
    (-33.8688, 151.2093, '56H 334369 6250948'), // Sídney
    (64.1466, -21.9426, '27W 454138 7113690'), // Reikiavik
    (43.0, 0.5, '31T 296225 4763848'), // Pirineo, al este del meridiano 0
  ];

  test('UTM como PROJ, al metro', () {
    for (final (lat, lon, text) in refs) {
      final p = GeoPoint(lat, lon);
      final want = text.split(' ');
      final u = Coords.utm(p)!;
      expect('${u.zone}${u.band}', want[0]);
      expect((u.easting - int.parse(want[1])).abs(), lessThanOrEqualTo(1), reason: text);
      expect((u.northing - int.parse(want[2])).abs(), lessThanOrEqualTo(1), reason: text);
    }
  });

  test('de UTM a grados y vuelta, a menos de un metro', () {
    for (final (lat, lon, _) in refs) {
      final p = GeoPoint(lat, lon);
      final u = Coords.utm(p)!;
      final back = Coords.fromUtm(u.zone, lat >= 0, u.easting.toDouble(), u.northing.toDouble());
      expect(Geo.distanceM(p, back), lessThan(1));
    }
  });

  test('lee las formas habituales de escribir una posición', () {
    const madrid = GeoPoint(40.416775, -3.703790);
    for (final text in [
      '40.416775, -3.703790',
      '40,416775 -3,703790',
      '40.416775 N 3.703790 W',
      'N 40.416775 O 3.703790',
      '40°25\'00.4"N 3°42\'13.6"W',
      '40° 25′ 0.4″ N  3° 42′ 13.6″ O',
      '40 25.0065 N 3 42.2274 W',
      '30T 440291 4474255',
    ]) {
      final p = Coords.parse(text);
      expect(p, isNotNull, reason: text);
      expect(Geo.distanceM(p!, madrid), lessThan(5), reason: text);
    }
  });

  test('rechaza lo que no es una posición', () {
    for (final text in ['', 'hola', '95.0, 10.0', '10, 200', '1 2 3', '30T 12 34']) {
      expect(Coords.parse(text), isNull, reason: text);
    }
  });

  test('grados, minutos y segundos para dictar', () {
    expect(Coords.dms(const GeoPoint(40.416775, -3.703790)), '40°25′00″ N  3°42′14″ O');
    expect(Coords.utmText(const GeoPoint(40.416775, -3.703790)), '30T 440291 4474255');
  });

  test('MGRS como la librería de referencia (mgrs, de Howard Butler)', () {
    const refs = [
      (40.416775, -3.703790, '30T VK 40291 74254'),
      (36.8123, -2.1234, '30S WF 78188 74408'),
      (-33.8688, 151.2093, '56H LH 34368 50948'),
      (64.1466, -21.9426, '27W VM 54138 13689'),
      (43.0, 0.5, '31T BH 96224 63847'),
      (28.1, -15.43, '28R DS 57760 08354'),
      (51.5007, -0.1246, '30U XC 99567 09427'),
    ];
    for (final (lat, lon, text) in refs) {
      final p = GeoPoint(lat, lon);
      expect(Coords.mgrs(p), text);
      // Y de vuelta: juntas, separadas y con menos precisión.
      expect(Geo.distanceM(Coords.parse(text)!, p), lessThan(2), reason: text);
      expect(Geo.distanceM(Coords.parse(text.replaceAll(' ', ''))!, p), lessThan(2), reason: text);
      final ten = text.split(' ');
      final coarse = '${ten[0]} ${ten[1]} ${ten[2].substring(0, 3)} ${ten[3].substring(0, 3)}';
      expect(Geo.distanceM(Coords.parse(coarse)!, p), lessThan(150), reason: coarse);
    }
    expect(Coords.parse('30T VK 4029 742'), isNull); // cifras desiguales
  });
}
