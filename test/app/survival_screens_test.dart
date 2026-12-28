import 'dart:io';

import 'package:centinela/app/screens/chat_screen.dart';
import 'package:centinela/app/screens/garden_screen.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/ai.dart';
import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/saber/docs.dart';
import 'package:centinela/core/saber/garden.dart';
import 'package:centinela/core/saber/guides.dart';
import 'package:centinela/core/safety.dart';
import 'package:centinela/core/search.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _guides = '''
{"revisado":"2026-12-28","temas":[{"id":"agua","titulo":"Agua","de":"Limpiarla."}],
 "guias":[{"id":"agua_potabilizar","tema":"agua","titulo":"Hacer potable el agua","para":"Para no enfermar.",
 "ojo":["Hervir no quita los químicos."],
 "pasos":["Cuela el agua con un paño.","Hiérvela 1 minuto a borbotones.","Con lejía, 2 gotas por litro y espera 30 minutos."],
 "palabras":["potable","hervir"],"fuentes":[["CDC"]]}]}''';

void main() {
  final book = GuideBook.parse(_guides);
  // Uno por prueba: un Future hecho fuera del reloj falso no avanza dentro.
  ChatSources sources() => ChatSources(
    index: DocsIndex.build(guides: book),
    guides: book,
    safety: Safety.parse(File('assets/saber/seguridad.json').readAsStringSync()),
  );

  Future<(EventBus, Blackboard)> chat(WidgetTester t, String q, {bool ai = false}) async {
    final bus = EventBus();
    final board = Blackboard(bus);
    if (ai) {
      bus.publish(
        AiState(source: 'ai', at: DateTime(2026), supported: true, active: const {AiTask.intel: 'gemma'}),
      );
      await t.pump();
    }
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: ChatScreen(board: board, bus: bus, initial: q, sources: Future.value(sources())),
      ),
    );
    return (bus, board);
  }

  testWidgets('sin IA: enseña la guía entera, tal cual', (t) async {
    await chat(t, '¿Cómo potabilizo agua?');
    await t.pumpAndSettle();
    expect(find.text('Hacer potable el agua'), findsOneWidget);
    expect(find.text('Hiérvela 1 minuto a borbotones.'), findsOneWidget);
    expect(find.textContaining('IA del móvil'), findsNothing);
  });

  testWidgets('lo que no está, no se inventa', (t) async {
    await chat(t, 'receta de tiramisú');
    await t.pumpAndSettle();
    expect(find.text('No está en la documentación'), findsOneWidget);
  });

  testWidgets('en una urgencia no se dice que no está', (t) async {
    await chat(t, 'mi padre no respira');
    await t.pumpAndSettle();
    expect(find.textContaining('Llamar al 112'), findsOneWidget);
    expect(find.text('No está en la documentación'), findsNothing);
  });

  testWidgets('con IA: solo pasan las frases que están en lo que cita', (t) async {
    final asked = <AiAnswerRequest>[];
    final bus = EventBus();
    bus.on<AiAnswerRequest>().listen(asked.add);
    final board = Blackboard(bus);
    bus.publish(AiState(source: 'ai', at: DateTime(2026), supported: true, active: const {AiTask.intel: 'gemma'}));
    await t.pump();
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: ChatScreen(board: board, bus: bus, initial: '¿Cuánto hiervo el agua?', sources: Future.value(sources())),
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(asked, hasLength(1));
    expect(asked.single.strict, isTrue);
    expect(find.text('Hiérvela 1 minuto a borbotones.'), findsOneWidget, reason: 'lo escrito no espera a la IA');
    bus.publish(
      AiAnswer(
        source: 'ai',
        at: DateTime(2026),
        query: '¿Cuánto hiervo el agua?',
        text: 'Hierve el agua 1 minuto [E1]. Con lejía, echa 2 gotas por litro [E1]. Con lejía, echa 9 gotas por litro [E1].',
        docs: asked.single.docs,
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Hierve el agua 1 minuto.'), findsOneWidget);
    expect(find.textContaining('9 gotas'), findsNothing);
    expect(find.textContaining('Se han quitado 1 frase'), findsOneWidget);
  });

  testWidgets('huerto: cambia de quincena y calcula', (t) async {
    t.view.physicalSize = const Size(390 * 2, 1600 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final g = GardenBook.parse(
      '{"fuentes":[],"cultivos":[{"id":"patata","nombre":"Patata","grupo":"solanáceas","entre":35,"filas":70,'
      '"kcal":77,"guardar":"A oscuras.","consejo":"Tierra al pie.","planta":[6,7],"cosecha":[14],"kg":[3.0,4.5]}]}',
    );
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: GardenScreen(garden: g, guides: book, now: () => DateTime(2026, 4, 3)),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Ahora toca'), findsOneWidget);
    expect(find.text('Primera quincena de abril'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'Patata'), findsOneWidget);
    await t.tap(find.byTooltip('Quincena anterior'));
    await t.pumpAndSettle();
    expect(find.text('Tocará'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'Patata'), findsNothing);
  });
}
