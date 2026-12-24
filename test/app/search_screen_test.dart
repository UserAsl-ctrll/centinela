import 'package:centinela/app/screens/search_screen.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/ai.dart';
import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/plants.dart';
import 'package:centinela/core/remedies.dart';
import 'package:centinela/core/safety.dart';
import 'package:centinela/core/search.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final now = DateTime.utc(2026, 12, 19, 12);
  final book = PlantBook([
    Plant(
      scientific: 'Sambucus nigra',
      family: 'Adoxaceae',
      names: ['Saúco'],
      group: 'planta',
      edible: false,
      toxic: false,
      danger: 0,
      medicine: [(title: 'Medicina', text: 'Infusión de flores para la tos.')],
      source: (work: 'Libro', page: 1, authors: 'Autores'),
    ),
  ]);

  testWidgets('busca en Saber y en el vigía a la vez, con filtros y lo que Centinela vigila', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final bus = EventBus();
    final board = Blackboard(bus);
    addTearDown(board.dispose);
    final requests = <AiSearchRequest>[];
    bus.on<AiSearchRequest>().listen(requests.add);
    bus.publish(
      WorldSnapshot(
        source: 'osint',
        at: now,
        items: [
          WorldItem(
            id: 'cap:1',
            feed: 'cap',
            hazard: WorldHazard.wildfire,
            level: WorldLevel.high,
            title: 'Incendio forestal con mucho humo y tos',
            at: now,
            distanceKm: 0,
          ),
        ],
        feeds: const [],
        index: 30,
        trend: WorldTrend.steady,
        checkedAt: now,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: SearchScreen(
          board: board,
          bus: bus,
          now: () => now,
          plants: Future.value(book),
          remedies: Future<Remedies>.error('sin fichas')..ignore(),
          safety: Future<Safety>.error('sin reglas')..ignore(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Sin pregunta: qué leer según lo que vigila Centinela.
    expect(find.text('Qué saber: Incendio'), findsOneWidget);
    expect(find.textContaining('Busca por palabras'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('search-field')), 'tos');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Saúco'), findsOneWidget);
    expect(find.text('Incendio forestal con mucho humo y tos'), findsOneWidget);
    expect(find.text('Supervivencia (1)'), findsOneWidget);
    expect(find.text('Mundo (1)'), findsOneWidget);
    expect(requests, isEmpty, reason: 'sin modelo de búsqueda no se pide nada a la IA');

    await tester.tap(find.text('Supervivencia (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Incendio forestal con mucho humo y tos'), findsNothing);
    expect(find.text('Saúco'), findsOneWidget);
  });

  testWidgets('con el modelo de búsqueda pide el orden por significado y lo aplica', (tester) async {
    final bus = EventBus();
    final board = Blackboard(bus);
    addTearDown(board.dispose);
    bus.publish(
      AiState(
        source: 'ai',
        at: now,
        supported: true,
        models: const {'embeddinggemma-270m': AiModelState(status: AiModelStatus.ready)},
        active: const {AiTask.search: 'embeddinggemma-270m'},
      ),
    );
    final requests = <AiSearchRequest>[];
    bus.on<AiSearchRequest>().listen(requests.add);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: SearchScreen(
          board: board,
          bus: bus,
          now: () => now,
          plants: Future.value(book),
          remedies: Future<Remedies>.error('sin fichas')..ignore(),
          safety: Future<Safety>.error('sin reglas')..ignore(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('search-field')), 'me arde la garganta');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(requests.single.query, 'me arde la garganta');
    expect(find.text('Saúco'), findsNothing, reason: 'por palabras no sale');

    bus.publish(AiSearchResult(source: 'ai', at: now, query: 'me arde la garganta', ids: const ['plant:Sambucus nigra']));
    await tester.pumpAndSettle();
    expect(find.text('Saúco'), findsOneWidget);
    expect(find.textContaining('por significado'), findsWidgets);
  });
}
