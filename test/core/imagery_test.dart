import 'dart:typed_data';

import 'package:centinela/app/keys/user_keys.dart';
import 'package:centinela/app/night_probe.dart';
import 'package:centinela/app/sat/sat_service.dart';
import 'package:centinela/app/screens/satellite_sheet.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/imagery.dart';
import 'package:centinela/core/warning.dart';
import 'package:centinela/modules/osint/engine/series.dart';
import 'package:centinela/modules/osint/night.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime.utc(2026, 12, 20, 10);

void main() {
  group('GIBS', () {
    test('el recorte va en latitud-longitud (WMS 1.3.0) y del día pedido', () {
      final u = Gibs.wms(Gibs.trueColor30m, 50.85, 4.35, DateTime.utc(2026, 12, 3), km: 20);
      final q = u.queryParameters;
      expect(q['LAYERS'], 'HLS_S30_Nadir_BRDF_Adjusted_Reflectance');
      expect(q['TIME'], '2026-12-03');
      final bbox = q['BBOX']!.split(',').map(double.parse).toList();
      expect(bbox[0], closeTo(50.76, 0.01));
      expect(bbox[2], closeTo(50.94, 0.01));
      expect(bbox[3] - bbox[1], greaterThan(bbox[2] - bbox[0]), reason: 'a 50° un grado de longitud es más corto');
      expect(q['FORMAT'], 'image/jpeg');
      expect(Gibs.wms(Gibs.nightLights, 0, 0, now, png: true).queryParameters['TRANSPARENT'], 'TRUE');
    });

    test('enlaces para mirarlo uno mismo', () {
      expect(Gibs.worldview(50.85, 4.35, now).toString(), contains('t=2026-12-20'));
      expect(Gibs.copernicus(50.85, 4.35, now).queryParameters['lat'], '50.8500');
    });
  });

  group('catálogo CMR', () {
    final json = {
      'feed': {
        'entry': [
          {'time_start': '2026-12-18T10:42:00.000Z', 'cloud_cover': '80'},
          {'time_start': '2026-12-15T10:42:00.000Z', 'cloud_cover': '12'},
          {'time_start': '2026-12-02T10:42:00.000Z', 'cloud_cover': '3'},
          {'time_start': '2026-11-20T10:42:00.000Z', 'cloud_cover': '40'},
          {'time_start': 'basura'},
        ],
      },
    };

    test('lee las pasadas y sus nubes', () {
      final s = Cmr.parse(json, mission: 'Sentinel-2');
      expect(s, hasLength(4));
      expect(s.first.day, DateTime.utc(2026, 12, 18));
      expect(s.first.cloud, 80);
      expect(s.first.mission, 'Sentinel-2');
      expect(Cmr.uri('HLSS30', 50.85, 4.35, now, now).queryParameters['point'], '4.3500,50.8500');
    });

    test('antes y después: las más limpias a cada lado del suceso', () {
      final p = Cmr.pair(Cmr.parse(json), DateTime.utc(2026, 12, 10));
      expect(p.before!.day, DateTime.utc(2026, 12, 2));
      expect(p.after!.day, DateTime.utc(2026, 12, 15), reason: 'la del 18 tiene demasiadas nubes');
      expect(Cmr.pair(Cmr.parse(json), DateTime.utc(2026, 12, 25)).after, isNull);
    });
  });

  group('luces de noche', () {
    test('dos noches muy oscuras frente a lo normal', () {
      final normal = List<double?>.filled(12, 0.4);
      expect(NightLights.darkening([...normal, 0.1, 0.12]), closeTo(0.275, 0.001));
      expect(NightLights.darkening([...normal, 0.1, 0.35]), isNull, reason: 'una sola noche puede ser una nube');
      expect(NightLights.darkening([...normal, null, 0.1]), isNull);
      expect(NightLights.darkening([0.4, 0.4, 0.1, 0.1]), isNull, reason: 'pocas noches para saber lo normal');
      expect(NightLights.darkening([...List<double?>.filled(12, 0.01), 0.0, 0.0]), isNull, reason: 'campo oscuro siempre');
    });

    test('mira las capitales de los países vigilados y la de casa', () {
      final board = WarningBoard(
        source: 't',
        at: now,
        countries: [
          WarningCountry(
            code: 'UA',
            name: 'Ucrania',
            indicators: const [
              WarningIndicator(dim: WarningDim.military, label: 'x'),
              WarningIndicator(dim: WarningDim.legal, label: 'y'),
            ],
          ),
          const WarningCountry(code: 'FR', name: 'Francia', indicators: [WarningIndicator(dim: WarningDim.social, label: 'z')]),
        ],
      );
      expect(NightWatch.targets(board, 'BE'), ['BE', 'UA']);
      expect(NightWatch.image('UA', now).queryParameters['TIME'], '2026-12-19');
    });

    test('una capital a oscuras se convierte en indicador de crisis interna', () {
      final book = SeriesBook();
      for (var d = 14; d >= 3; d--) {
        NightWatch.record(book, 'UA', now.subtract(Duration(days: d - 1)), 0.4);
      }
      NightWatch.record(book, 'UA', now.subtract(const Duration(days: 1)), 0.1);
      NightWatch.record(book, 'UA', now, 0.1);
      final i = NightWatch.indicators(book, now);
      expect(i['UA']!.dim, WarningDim.internal);
      expect(i['UA']!.label, contains('Kiev al 25 %'));
      expect(i['UA']!.url, contains('VIIRS_NOAA21_GapFilled'));
    });

    test('aprende las noches que faltan, de la más nueva a la más vieja', () {
      final book = SeriesBook();
      expect(NightWatch.missing(book, 'BE', now), [for (var i = 1; i <= NightWatch.nights; i++) i]);
      NightWatch.record(book, 'BE', now, 0.4, ago: 2);
      expect(NightWatch.missing(book, 'BE', now), isNot(contains(2)));
      expect(NightWatch.image('BE', now, ago: 2).queryParameters['TIME'], '2026-12-18');
    });

    test('con la última noche aún sin publicar, el apagón se ve igual', () {
      final book = SeriesBook();
      for (var d = 4; d <= 14; d++) {
        NightWatch.record(book, 'UA', now, 0.4, ago: d);
      }
      NightWatch.record(book, 'UA', now, 0.1, ago: 3);
      NightWatch.record(book, 'UA', now, 0.1, ago: 2);
      expect(NightWatch.indicators(book, now)['UA'], isNotNull);
    });

    test('la luz media ignora los píxeles vacíos', () {
      final px = Uint8List.fromList([255, 255, 255, 255, 0, 0, 0, 255, 0, 0, 0, 0, 0, 0, 0, 0]);
      expect(FlutterNightProbe.luminance(px), closeTo(0.5, 0.001));
      expect(FlutterNightProbe.luminance(Uint8List.fromList([9, 9, 9, 0, 9, 9, 9, 0])), isNull);
    });
  });

  testWidgets('la hoja enseña el sitio, antes y después (sin clave) y los enlaces', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SatelliteSheet(
            name: 'Kiev',
            lat: 50.45,
            lon: 30.52,
            event: DateTime.utc(2026, 12, 10),
            now: now,
            service: SatService(net: FakeWatchNet(), keys: UserKeys(MemorySecretStore()), units: MemoryPuStore()),
            pairs: (v) async => SatPair(
              before: SatScene(day: DateTime.utc(2026, 12, 2), cloud: 3, mission: 'Sentinel-2', id: 'S2A_A', local: 0),
              after: SatScene(day: DateTime.utc(2026, 12, 15), cloud: 12, mission: 'Sentinel-2', id: 'S2B_B', local: 0.2),
              checked: 3,
              window: SatWindows.of(DateTime.utc(2026, 12, 10), now),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Kiev desde el satélite'), findsOneWidget);
    expect(find.textContaining('mosaico sin nubes'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Antes · 2/12/2026 · nubes aquí 0 %').last,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Después · 15/12/2026 · nubes aquí 20 %'), findsWidgets);
    expect(find.textContaining('Nubes comprobadas justo en este punto'), findsOneWidget);
    expect(find.text('Radar (a través de nubes)'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('NASA Worldview'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('NASA Worldview'), findsOneWidget);
  });
}
