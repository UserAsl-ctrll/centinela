// Capturas del botón de emergencia con datos inventados:
//   flutter test tool/screenshots/sos_test.dart --update-goldens
import 'dart:io';

import 'package:centinela/app/screens/sos_screen.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/brain.dart';
import 'package:centinela/modules/sos/sos_module.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../test/support/fake_sos.dart';

const _frame = ValueKey('marco');
const _people = SosSettings(
  name: 'Marta',
  contacts: [
    SosContact(name: 'Ana', phone: '+32470000001'),
    SosContact(name: 'Leo', phone: '+32470000002', whatsapp: false),
  ],
);

Future<void> _loadFonts() async {
  Future<ByteData> file(String path) async => ByteData.sublistView(await File(path).readAsBytes());
  final inter = FontLoader('Inter');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    inter.addFont(file('assets/fonts/Inter-$w.ttf'));
  }
  await inter.load();
  final root = Platform.environment['FLUTTER_ROOT'] ?? '/opt/sdk/flutter';
  await (FontLoader(
    'MaterialIcons',
  )..addFont(file('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'))).load();
}

void main() {
  setUpAll(_loadFonts);

  Future<void> shot(WidgetTester t, String name, FakeSosBridge b, {double height = 844, bool dark = false}) async {
    t.view.physicalSize = Size(390, height) * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    Ui.use(dark ? Palette.dark : Palette.light);
    addTearDown(() => Ui.use(Palette.light));
    await t.pumpWidget(
      RepaintBoundary(
        key: _frame,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          home: SosScreen(sos: SosModule(bridge: b, isAndroid: true)),
        ),
      ),
    );
    await t.pumpAndSettle();
    await expectLater(find.byKey(_frame), matchesGoldenFile('goldens/$name.png'));
  }

  final at = DateTime(2026, 12, 23, 14, 2).millisecondsSinceEpoch;

  testWidgets('listo', (t) => shot(t, 'sos_1_listo', FakeSosBridge(settings: _people), height: 2350));
  testWidgets('oscuro', (t) => shot(t, 'sos_2_oscuro', FakeSosBridge(settings: _people), dark: true));
  testWidgets(
    'recién instalada',
    (t) => shot(
      t,
      'sos_3_falta',
      FakeSosBridge(can: {...FakeSosBridge.ready, 'sms': false, 'fine': false, 'locationOn': false, 'background': false}),
      height: 1300,
    ),
  );
  testWidgets(
    'en marcha',
    (t) => shot(
      t,
      'sos_4_en_marcha',
      FakeSosBridge(settings: _people)
        ..run = {
          'phase': 'active',
          'startedAt': at,
          'fix': {'lat': 50.85, 'lon': 4.35, 'acc': 9, 'at': at},
          'lines': [
            {'name': 'Ana', 'phone': '+32470000001', 'sentAt': at, 'deliveredAt': at},
            {'name': 'Leo', 'phone': '+32470000002', 'sentAt': 0, 'error': 'sin cobertura'},
          ],
        },
    ),
  );
}
