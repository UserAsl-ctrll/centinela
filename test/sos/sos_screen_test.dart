import 'package:centinela/app/screens/sos_screen.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/brain.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/modules/sos/sos_module.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_sos.dart';

final at = DateTime(2026, 12, 23, 14, 2);
const ana = SosContact(name: 'Ana', phone: '+32470000001');

void main() {
  late FakeSosBridge native;
  late SosModule sos;
  late List<String> dialed;

  Future<void> open(WidgetTester t, FakeSosBridge b, {bool android = true, double scale = 1}) async {
    t.view.physicalSize = const Size(390, 3600) * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    native = b;
    dialed = [];
    sos = SosModule(bridge: b, isAndroid: android);
    final host = ModuleHost(modules: [sos], clock: () => at);
    addTearDown(host.dispose);
    await host.startAll();
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: SosScreen(sos: sos, dial: (n) async => dialed.add(n)),
      ),
    );
    await t.pumpAndSettle();
    b.calls.clear();
  }

  Future<void> hold(WidgetTester t, Duration d) async {
    final g = await t.startGesture(t.getCenter(find.byType(SosHoldButton)));
    await t.pump();
    await t.pump(d);
    await t.pump();
    await g.up();
    await t.pumpAndSettle();
  }

  const withAna = SosSettings(contacts: [ana]);

  testWidgets('el botón solo cuenta si se mantiene un segundo', (t) async {
    await open(t, FakeSosBridge(settings: withAna));
    await hold(t, const Duration(milliseconds: 600));
    expect(native.calls, isEmpty);
    await hold(t, const Duration(milliseconds: 1100));
    expect(native.calls, ['begin']);
  });

  testWidgets('arrastrar la página desde el botón no lo dispara', (t) async {
    await open(t, FakeSosBridge(settings: withAna));
    final g = await t.startGesture(t.getCenter(find.byType(SosHoldButton)));
    await t.pump();
    await g.moveBy(const Offset(0, -80));
    await t.pump(const Duration(milliseconds: 1200));
    await g.up();
    await t.pumpAndSettle();
    expect(native.calls, isEmpty);
  });

  testWidgets('sin contactos se dice antes, y el botón funciona igual', (t) async {
    await open(t, FakeSosBridge());
    expect(find.textContaining('No tienes contactos: no sale ningún mensaje'), findsOneWidget);
    expect(find.textContaining('se abre el teléfono con el 112'), findsOneWidget);
    await hold(t, const Duration(milliseconds: 1100));
    expect(native.calls, ['begin']);
  });

  testWidgets('sin permiso de SMS se dice antes, con su motivo, y se pide aquí', (t) async {
    await open(t, FakeSosBridge(settings: withAna, can: {...FakeSosBridge.ready, 'sms': false}));
    expect(find.text('Falta para que funcione'), findsOneWidget);
    expect(find.textContaining('ahora mismo no saldría nada a Ana'), findsOneWidget);
    await t.tap(find.text('Dar permiso'));
    await t.pumpAndSettle();
    expect(native.calls, ['ask:sms']);
    expect(find.text('El móvil está listo'), findsOneWidget);
  });

  testWidgets('si Android niega el SMS, explica el ajuste restringido', (t) async {
    await open(t, FakeSosBridge(settings: withAna, can: {...FakeSosBridge.ready, 'sms': false})..grants = false);
    await t.tap(find.text('Dar permiso'));
    await t.pumpAndSettle();
    expect(find.textContaining('Permitir ajustes restringidos'), findsOneWidget);
    await t.tap(find.text('Abrir'));
    await t.pumpAndSettle();
    expect(native.opened, [SosOpen.app]);
  });

  testWidgets('estado honesto: enviado, entregado, no salió y por qué', (t) async {
    await open(t, FakeSosBridge(settings: withAna));
    final ms = at.millisecondsSinceEpoch;
    native.push({
      'phase': 'active',
      'startedAt': ms,
      'lines': [
        {'name': 'Ana', 'phone': '+1', 'sentAt': ms},
        {'name': 'Leo', 'phone': '+2', 'sentAt': ms, 'deliveredAt': ms + 60000},
        {'name': 'Eva', 'phone': '+3', 'sentAt': 0, 'error': 'sin cobertura'},
        {'name': 'Iker', 'phone': '+4', 'sentAt': 0, 'flyingId': 4},
      ],
    });
    await t.pumpAndSettle();
    expect(find.text('Alarma en marcha desde las 14:02'), findsOneWidget);
    expect(find.text('SMS enviado a Ana 14:02'), findsOneWidget);
    expect(find.text('SMS entregado a Leo 14:03'), findsOneWidget);
    expect(find.text('No salió a Eva: sin cobertura, reintento'), findsOneWidget);
    expect(find.text('Enviando a Iker'), findsOneWidget);
    expect(find.byType(SosHoldButton), findsNothing);
    expect(find.text('Hacer un simulacro'), findsNothing);
  });

  testWidgets('parar pide confirmar y pregunta si avisa', (t) async {
    await open(t, FakeSosBridge(settings: withAna));
    native.push({'phase': 'active', 'startedAt': at.millisecondsSinceEpoch, 'lines': <Object>[]});
    await t.pumpAndSettle();
    await t.tap(find.text('Estoy bien, parar'));
    await t.pumpAndSettle();
    await t.tap(find.text('Seguir con la alarma'));
    await t.pumpAndSettle();
    expect(native.calls, isEmpty);
    await t.tap(find.text('Estoy bien, parar'));
    await t.pumpAndSettle();
    await t.tap(find.text('Parar y avisar de que estoy bien'));
    await t.pumpAndSettle();
    expect(native.calls, ['stop:ok']);
  });

  testWidgets('en la cuenta atrás, cancelar es inmediato', (t) async {
    await open(t, FakeSosBridge(settings: withAna));
    native.push({'phase': 'countdown', 'startedAt': at.millisecondsSinceEpoch});
    await t.pumpAndSettle();
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    expect(native.calls, hasLength(1));
    expect(native.calls.single, startsWith('stop'));
  });

  testWidgets('el simulacro se pide como simulacro y nunca dice «enviado»', (t) async {
    await open(t, FakeSosBridge(settings: withAna));
    await t.tap(find.text('Hacer un simulacro'));
    await t.pumpAndSettle();
    expect(native.calls, ['begin:drill']);
    native.push({
      'phase': 'active',
      'drill': true,
      'startedAt': at.millisecondsSinceEpoch,
      'lines': [
        {'name': 'Ana', 'phone': '+1', 'sentAt': at.millisecondsSinceEpoch},
      ],
    });
    await t.pumpAndSettle();
    expect(find.text('Simulacro en marcha'), findsOneWidget);
    expect(find.text('Simulado: no se ha enviado nada a Ana'), findsOneWidget);
    expect(find.textContaining('SMS enviado'), findsNothing);
  });

  testWidgets('añadir un contacto a mano exige prefijo; de la agenda, se revisa antes', (t) async {
    await open(t, FakeSosBridge());
    await t.tap(find.text('Escribirlo'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Nombre'), 'Ana');
    await t.enterText(find.widgetWithText(TextField, 'Teléfono, con prefijo'), '112');
    await t.tap(find.text('Guardar'));
    await t.pumpAndSettle();
    expect(find.textContaining('Escríbelo con el prefijo'), findsOneWidget);
    expect(native.calls, isEmpty);
    await t.enterText(find.widgetWithText(TextField, 'Teléfono, con prefijo'), '+32 470 00 00 01');
    await t.tap(find.text('Guardar'));
    await t.pumpAndSettle();
    expect(sos.snapshot.value.settings.contacts.single.phone, '+32470000001');

    native.picked = (name: 'Leo', phone: '+32470000002', raw: '0470 00 00 02');
    await t.tap(find.text('Elegir de la agenda'));
    await t.pumpAndSettle();
    await t.tap(find.text('Guardar'));
    await t.pumpAndSettle();
    expect([for (final c in sos.snapshot.value.settings.contacts) c.name], ['Ana', 'Leo']);
    await t.tap(find.byTooltip('Quitar a Ana'));
    await t.pumpAndSettle();
    expect([for (final c in sos.snapshot.value.settings.contacts) c.name], ['Leo']);
  });

  testWidgets('si la alarma no arranca, lo dice y ofrece el teléfono', (t) async {
    await open(t, FakeSosBridge(settings: withAna)..refuse = 'Android no lo permite.');
    await hold(t, const Duration(milliseconds: 1100));
    expect(find.text('Android no lo permite.'), findsOneWidget);
    await t.tap(find.text('Abrir el teléfono con el 112'));
    expect(dialed, ['112']);
  });

  testWidgets('fuera de Android el botón abre el teléfono, y lo dice', (t) async {
    await open(t, FakeSosBridge(), android: false);
    expect(find.textContaining('En este móvil solo se abre el teléfono con el 112'), findsOneWidget);
    await hold(t, const Duration(milliseconds: 1100));
    expect(dialed, ['112']);
    expect(native.calls, isEmpty);
  });

  testWidgets('los ajustes se guardan y el modo discreto cambia lo que se promete', (t) async {
    await open(t, FakeSosBridge(settings: withAna));
    await t.tap(find.text('10 s'));
    await t.pumpAndSettle();
    await t.tap(find.text('Nederlands'));
    await t.pumpAndSettle();
    await t.tap(find.byType(SwitchListTile));
    await t.pumpAndSettle();
    final s = sos.snapshot.value.settings;
    expect((s.countdown, s.lang, s.discreet), (10, 'nl', true));
    expect(find.textContaining('En modo discreto no se abre el teléfono'), findsOneWidget);
  });

  testWidgets('el contacto de los primeros pasos se suma a los que hay y pide el SMS una vez', (t) async {
    await open(t, FakeSosBridge(settings: withAna, can: {...FakeSosBridge.ready, 'sms': false}));
    final host = ModuleHost(modules: [sos]);
    await SosScreen.saveFirst(host, const SosContact(name: 'Leo', phone: '+32470000002'));
    await t.pumpAndSettle();
    expect([for (final c in sos.snapshot.value.settings.contacts) c.name], ['Ana', 'Leo']);
    expect(native.calls, ['save', 'ask:sms']);
    await expectLater(SosScreen.saveFirst(ModuleHost(modules: []), ana), throwsException, reason: 'quien llama lo guarda en otro sitio');
  });

  testWidgets('desde la portada, SOS abre esta pantalla', (t) async {
    final host = ModuleHost(modules: [SosModule(bridge: FakeSosBridge(settings: withAna), isAndroid: true)]);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (c) => TextButton(onPressed: () => SosScreen.open(c, host), child: const Text('SOS')),
        ),
      ),
    );
    await t.tap(find.text('SOS'));
    await t.pumpAndSettle();
    expect(find.byType(SosHoldButton), findsOneWidget);
  });

  testWidgets('cabe con la letra al doble', (t) async {
    await open(t, FakeSosBridge(settings: withAna, can: const {}), scale: 2);
    expect(t.takeException(), isNull);
  });
}
