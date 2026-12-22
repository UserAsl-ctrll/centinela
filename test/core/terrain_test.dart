import 'dart:math';
import 'dart:io';
import 'dart:typed_data';

import 'package:centinela/app/map/world_map.dart';
import 'package:centinela/core/geo.dart';
import 'package:centinela/core/terrain.dart';
import 'package:flutter_test/flutter_test.dart';

/// Rejilla de prueba de 0,1° × 0,1° (120 × 120 celdas de 3″) con una función de altura.
ElevationGrid grid(double Function(double lat, double lon) f) {
  const n = 120;
  final h = Int16List(n * n);
  for (var r = 0; r < n; r++) {
    for (var c = 0; c < n; c++) {
      h[r * n + c] = f(37.1 - (r + 0.5) * 0.1 / n, -3.1 + (c + 0.5) * 0.1 / n).round();
    }
  }
  return ElevationGrid(n, n, -3.1, 37.0, -3.0, 37.1, h);
}

void main() {
  test('el paquete de Cabo de Gata trae sus alturas, y cuadran con las cumbres', () {
    final map = WorldMap.parse(File('test/fixtures/cabo_de_gata.cwp').readAsBytesSync());
    final t = map.terrain!;
    expect(t.cols, 480);
    expect(t.rows, 300);
    // Las cumbres con altura en el nombre («Cerro Rellana 478 m»): la rejilla de
    // 90 m, suavizada, se queda algo por debajo de la cima pero cerca.
    final peaks = map.pointsOf({MapKind.peak}).where((p) => RegExp(r' (\d+) m$').hasMatch(p.name)).toList();
    expect(peaks.length, greaterThan(20));
    var close = 0;
    for (final p in peaks) {
      final want = double.parse(RegExp(r' (\d+) m$').firstMatch(p.name)![1]!);
      final got = t.at(p.point)!;
      if ((got - want).abs() < 40) close++;
    }
    expect(close / peaks.length, greaterThan(0.85));
    // En el mar, cero (o casi).
    expect(t.at(const GeoPoint(36.71, -1.97))!.abs(), lessThan(5));
  });

  test('perfil: desnivel, tiempo con Tobler y línea de visión tras una loma', () {
    // Una loma de 200 m a medio camino, de norte a sur.
    final g = grid((lat, lon) => 100 + 200 * exp(-pow((lon + 3.05) / 0.005, 2)));
    final terrain = Terrain([g]);
    const a = GeoPoint(37.05, -3.09), b = GeoPoint(37.05, -3.01);
    final p = terrain.profile(a, b)!;
    expect(p.maxM, closeTo(300, 10));
    expect(p.ascentM, closeTo(200, 10));
    expect(p.descentM, closeTo(200, 10));
    expect(p.sight.visible, isFalse);
    expect(p.sight.blockedAtM! / p.lengthM, closeTo(0.45, 0.1));
    // Subir y bajar cuesta más que el llano.
    expect(p.walkMinutes, greaterThan(Geo.walkMinutes(p.lengthM)));

    final flat = Terrain([grid((lat, lon) => 100)]).profile(a, b)!;
    expect(flat.sight.visible, isTrue);
    expect(flat.ascentM, 0);
    // En llano, lo mismo que el resto de Centinela.
    expect(flat.walkMinutes, closeTo(Geo.walkMinutes(flat.lengthM), 1));
  });

  test('fuera de la rejilla no inventa', () {
    final t = Terrain([grid((lat, lon) => 100)]);
    expect(t.at(const GeoPoint(40, -3.05)), isNull);
    expect(t.profile(const GeoPoint(37.05, -3.05), const GeoPoint(37.5, -3.05)), isNull);
  });

  test('una sección dañada no se lee', () {
    expect(() => ElevationGrid.parse(Uint8List.fromList('DEM1xxxx'.codeUnits)), throwsFormatException);
  });
}
