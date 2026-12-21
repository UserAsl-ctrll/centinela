import 'package:centinela/app/map/tile_cache.dart';
import 'package:centinela/app/map/tile_map.dart';
import 'package:centinela/app/screens/intel_hub.dart';
import 'package:centinela/app/screens/watch_imint.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/imint.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/imint_demo.dart';

final now = DateTime.utc(2026, 12, 21, 12);

/// Sin red: las teselas fallan enseguida y el mapa pinta su fondo.
void noTiles() {
  final shared = TileCache.shared;
  TileCache.shared = TileCache(dir: () async => null, fetch: (_) async => throw const TileError('x', status: 404));
  addTearDown(() => TileCache.shared = shared);
}

void tall(WidgetTester tester, double height) {
  tester.view.physicalSize = Size(390 * 3, height * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.pump();
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pump();
}

void main() {
  testWidgets('tarjeta: sin tablero dice que empieza; con él, sitios, cambios de 7 días y tope de datos', (tester) async {
    var opened = 0;
    Future<void> card(ImintBoard? b) => tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: ListView(children: [ImintCard(board: b, now: now, onOpen: () => opened++)]),
        ),
      ),
    );
    await card(null);
    expect(find.textContaining('está empezando'), findsOneWidget);

    await card(imintDemoBoard(now, usedToday: 25 * 1024 * 1024));
    expect(find.textContaining('14 sitios vigilados'), findsOneWidget);
    expect(find.textContaining('(13 ya medidos)'), findsOneWidget, reason: 'Korzunovo aún sin pasadas');
    expect(find.text('3 EN 7 DÍAS'), findsOneWidget);
    // Lo importante primero; lo de «para saber» (Rukla) y lo de hace 16 días, fuera.
    expect(find.text('Kamenka (Víborg)'), findsOneWidget);
    expect(find.text('Más vehículos o material · hace 2\u00A0días'), findsOneWidget);
    expect(find.text('Smuravyevo'), findsOneWidget);
    expect(find.text('Obras o edificios nuevos · hace 4\u00A0días'), findsOneWidget);
    expect(find.text('Valuyki (estación)'), findsOneWidget);
    expect(find.text('Más vehículos o material · hace 24\u00A0h'), findsOneWidget);
    expect(find.textContaining('Rukla'), findsNothing);
    expect(find.textContaining('Novaya Vilga'), findsNothing);
    expect(find.text('Importante'), findsNWidgets(2));
    expect(find.text('Vigilar'), findsOneWidget);
    expect(find.text('Última pasada: hace 7\u00A0h (radar).'), findsOneWidget);
    expect(find.textContaining('Tope de datos de hoy alcanzado'), findsOneWidget);
    await tester.tap(find.byType(ImintCard));
    await tester.pump();
    expect(opened, 1);

    // Un aviso del vigía va antes que el del tope.
    await card(imintDemoBoard(now, note: 'Sin conexión en la última vuelta.'));
    expect(find.text('Sin conexión en la última vuelta.'), findsOneWidget);
    expect(find.textContaining('Tope de datos'), findsNothing);
  });

  testWidgets('pantalla: mapa por estado, filtros por lado y por zona, cambios, sitios y datos de hoy', (tester) async {
    tall(tester, 3200);
    noTiles();
    final bus = EventBus();
    final board = Blackboard(bus);
    addTearDown(board.dispose);
    await tester.pumpWidget(
      MaterialApp(theme: buildTheme(), home: ImintScreen(board: board, bus: bus, now: () => now)),
    );
    expect(find.textContaining('está empezando'), findsOneWidget);

    bus.publish(imintDemoBoard(now));
    await tester.pump();
    await tester.pump();
    expect(find.byType(TileMap), findsOneWidget);
    expect(find.byTooltip('Kamenka (Víborg)'), findsOneWidget);
    expect(find.byTooltip('Rukla'), findsOneWidget);
    expect(find.text(imintHonest), findsOneWidget);
    expect(find.text('4,2 MB de 25,0 MB'), findsOneWidget);
    expect(find.text('Con cambio importante (2)'), findsOneWidget);
    expect(find.text('Vigilar (2)'), findsOneWidget);
    expect(find.text('Sin cambios (9)'), findsOneWidget);
    expect(find.text('Sin datos (1)'), findsOneWidget);
    expect(find.text('Kamenka (Víborg) · Más vehículos o material'), findsOneWidget);
    expect(find.text('LENINGRADO Y PSKOV · 3'), findsOneWidget);

    // Solo la OTAN: sus sitios y sus zonas.
    await tapKey(tester, 'side:nato');
    expect(find.text('Rukla'), findsOneWidget);
    expect(find.text('Kamenka (Víborg)'), findsNothing);
    expect(find.byTooltip('Kamenka (Víborg)'), findsNothing);
    expect(find.byKey(const ValueKey('zone:karelia')), findsNothing);
    expect(find.text('Rukla · Menos vehículos o material'), findsOneWidget);

    await tapKey(tester, 'zone:natoPoland');
    expect(find.text('Orzysz'), findsOneWidget);
    expect(find.text('Rukla'), findsNothing);
    expect(find.text('Sin cambios en estos sitios en los últimos 60 días.'), findsOneWidget);

    // Otro lado: la zona que ya no vale se quita.
    await tapKey(tester, 'side:belarus');
    expect(find.text('Asipovichy'), findsOneWidget);
    expect(find.text('Orzysz'), findsNothing);

    await tester.tap(find.text('Asipovichy'));
    await tester.pumpAndSettle();
    expect(find.text('Asipovichy'), findsOneWidget, reason: 'la ficha, con su nombre arriba');
    expect(find.textContaining('Aún sin explicación'), findsOneWidget);
    expect(find.textContaining('Sin imágenes de antes y después'), findsOneWidget);
  });

  testWidgets('ficha: lo medido, antes y después con las celdas, explicaciones y botones que piden a la IA', (tester) async {
    // La ficha entera cabe: así se ven a la vez los botones y las explicaciones.
    tall(tester, 4800);
    noTiles();
    final bus = EventBus();
    final board = Blackboard(bus);
    addTearDown(board.dispose);
    final asks = <ImintAsk>[];
    final sub = bus.on<ImintAsk>().listen(asks.add);
    addTearDown(sub.cancel);
    bus.publish(imintDemoBoard(now));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: ImintSiteScreen(board: board, bus: bus, now: () => now, siteId: imintDemoKamenka),
      ),
    );
    await tester.pump();

    expect(find.text('Kamenka (Víborg)'), findsOneWidget);
    expect(find.textContaining('Campamento militar junto a Finlandia'), findsOneWidget);
    expect(find.text('openstreetmap.org'), findsOneWidget);
    expect(find.text('es.wikipedia.org/wiki/Víborg'), findsOneWidget);
    expect(find.text('LO MEDIDO'), findsOneWidget);
    expect(
      find.text('Sube la señal del metal en 5 celdas (18 ha) al noroeste del recuadro; confirmado en 3 pasadas.'),
      findsOneWidget,
    );
    expect(find.text('al noroeste'), findsOneWidget);
    expect(ImintGrid.where(const [9, 10, 17, 18, 25]), 'al noroeste');
    expect(ImintGrid.where(const [54, 55, 62, 63]), 'al sureste');
    expect(ImintGrid.where(const [6, 7]), 'al noreste');
    expect(ImintGrid.where(const [56]), 'al suroeste');
    expect(find.text('18 ha (5 celdas)'), findsOneWidget);
    expect(find.text('82 %'), findsOneWidget);
    expect(find.text('Radar Sentinel-1 · asc:29'), findsOneWidget);
    expect(find.byType(BeforeAfter), findsOneWidget);
    expect(find.byType(TileMap), findsNWidgets(2), reason: 'antes y después, la misma escena del recuadro');

    // Lo que la IA cree ver, separado de lo medido; la segunda opinión, marcada.
    expect(find.text('Lo que la IA del móvil cree ver'), findsOneWidget);
    expect(find.text('Segunda opinión (nube)'), findsOneWidget);
    expect(find.text('Antes'), findsNWidgets(2));
    expect(find.text('Ahora'), findsNWidgets(2));
    expect(find.text('Qué cambió'), findsNWidgets(2));
    expect(find.text('Puede ser'), findsNWidgets(2));
    expect(find.text('Lo que no se puede saber'), findsNWidgets(2));
    expect(find.text('• Contenedores o material de obra.'), findsOneWidget);
    expect(find.text('Confianza media · escrita por Gemma 4 E2B · prompt imint-1'), findsOneWidget);
    expect(find.text('Confianza alta · escrita por gemini-3.8-flash · prompt imint-1'), findsOneWidget);
    expect(find.text('La validación quitó: un recuento de vehículos.'), findsOneWidget);

    // Explicar con la IA del móvil: publica la petición y espera.
    await tester.ensureVisible(find.text('Explicar con la IA del móvil'));
    await tester.pump();
    await tester.tap(find.text('Explicar con la IA del móvil'));
    await tester.pump();
    expect(asks, hasLength(1));
    expect((asks.single.changeId, asks.single.cloud), ('c-kamenka', false));
    expect(find.text('La IA del móvil está mirando las dos imágenes…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // Llega la explicación nueva al tablero: deja de esperar.
    bus.publish(
      imintDemoBoard(
        now,
        explanations: {
          'c-kamenka': [
            const ImintExplanation(
              before: 'Explanada vacía.',
              now: 'Explanada llena de objetos brillantes.',
              change: 'Se llena la explanada.',
              causes: [],
              cannotTell: 'Qué son.',
              confidence: ImintConfidence.low,
              by: 'Gemma 4 E2B · prompt imint-2',
            ),
            imintDemoCloud,
          ],
        },
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Explanada llena de objetos brillantes.'), findsOneWidget);

    // La segunda opinión avisa de que la imagen va a tu proveedor con tu clave.
    await tester.ensureVisible(find.text('Pedir segunda opinión'));
    await tester.pump();
    await tester.tap(find.text('Pedir segunda opinión'));
    await tester.pumpAndSettle();
    expect(find.textContaining('con tu clave, y solo a él'), findsOneWidget);
    await tester.tap(find.text('Mandar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(asks, hasLength(2));
    expect((asks.last.changeId, asks.last.cloud), ('c-kamenka', true));
    expect(find.text('Esperando la segunda opinión…'), findsOneWidget);

    // Si falla, dice por qué y se puede volver a pedir.
    bus.publish(ImintExplainResult(source: 'imint_cloud', at: now, id: 'c-kamenka', failed: 'No hay clave de ningún proveedor.'));
    await tester.pump();
    await tester.pump();
    expect(find.text('No hay clave de ningún proveedor.'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('antes y después: el «antes» se recorta en el deslizador y deja ver el «después»', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: const Center(
          child: SizedBox(
            width: 200,
            height: 100,
            child: BeforeAfter(
              before: ColoredBox(color: Color(0xFFFF0000)),
              after: ColoredBox(color: Color(0xFF0000FF)),
            ),
          ),
        ),
      ),
    );
    Rect shown() {
      final f = find.descendant(of: find.byType(BeforeAfter), matching: find.byType(ClipRect));
      return tester.widget<ClipRect>(f).clipper!.getClip(tester.getSize(f));
    }

    expect(shown().width, 100, reason: 'a la mitad al empezar');
    await tester.tapAt(tester.getTopLeft(find.byType(BeforeAfter)) + const Offset(30, 50));
    await tester.pump();
    expect(shown().width, 30, reason: 'el resto es el «después»');
  });

  testWidgets('centro de inteligencia: la tarjeta arriba y el botón abren el vigía por satélite', (tester) async {
    tall(tester, 1600);
    noTiles();
    final bus = EventBus();
    final board = Blackboard(bus);
    addTearDown(board.dispose);
    await tester.pumpWidget(
      MaterialApp(theme: buildTheme(), home: IntelHubScreen(board: board, bus: bus, now: () => now)),
    );
    await tester.pump();
    expect(find.textContaining('está empezando'), findsOneWidget);
    expect(find.text('Vigía por satélite'), findsOneWidget, reason: 'el botón; la tarjeta lo dice en mayúsculas');

    bus.publish(imintDemoBoard(now));
    await tester.pump();
    await tester.pump();
    expect(find.text('3 EN 7 DÍAS'), findsOneWidget);
    await tester.tap(find.byType(ImintCard));
    await tester.pumpAndSettle();
    expect(find.text(imintHonest), findsOneWidget);
  });
}
