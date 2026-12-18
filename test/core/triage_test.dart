import 'package:centinela/app/screens/triage_sheet.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/triage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('START', () {
    test('cada camino del algoritmo', () {
      expect(Start.classify([true]), TriageColor.green, reason: 'anda');
      expect(Start.classify([false, false, false]), TriageColor.black, reason: 'no respira ni con la vía abierta');
      expect(Start.classify([false, false, true]), TriageColor.red, reason: 'respira al abrir la vía');
      expect(Start.classify([false, true, true]), TriageColor.red, reason: 'más de 30 por minuto');
      expect(Start.classify([false, true, false, true]), TriageColor.red, reason: 'sin pulso radial o relleno lento');
      expect(Start.classify([false, true, false, false, false]), TriageColor.red, reason: 'no obedece');
      expect(Start.classify([false, true, false, false, true]), TriageColor.yellow);
      expect(() => Start.classify([false]), throwsArgumentError);
    });

    test('negro no abandona: con pocos heridos, reanimación', () {
      expect(TriageColor.black.action, contains('RCP'));
    });
  });

  testWidgets('paso a paso, con recuento y corrección', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(child: TextButton(onPressed: () => TriageSheet.show(context), child: const Text('abrir'))),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('¿Puede andar?'), findsOneWidget);
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    expect(find.text('¿Respira?'), findsOneWidget);
    await tester.tap(find.text('Sí'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No')); // no más de 30
    await tester.pumpAndSettle();
    await tester.tap(find.text('No')); // tiene pulso
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sí')); // obedece
    await tester.pumpAndSettle();
    expect(find.text('AMARILLO · Puede esperar'), findsOneWidget);
    expect(find.text('HERIDOS CLASIFICADOS: 1'), findsOneWidget);
    await tester.tap(find.text('Corregir la última respuesta'));
    await tester.pumpAndSettle();
    expect(find.text('¿Obedece órdenes sencillas?'), findsOneWidget);
    expect(find.text('HERIDOS CLASIFICADOS: 1'), findsNothing);
  });
}
