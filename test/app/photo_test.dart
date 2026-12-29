import 'dart:io';
import 'dart:typed_data';

import 'package:centinela/app/eyes/eyes.dart';
import 'package:centinela/app/screens/chat_screen.dart';
import 'package:centinela/app/screens/photo_screen.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/ai.dart';
import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/plants.dart';
import 'package:centinela/core/saber/docs.dart';
import 'package:centinela/core/saber/guides.dart';
import 'package:centinela/core/saber/label.dart';
import 'package:centinela/core/saber/plant_eye.dart';
import 'package:centinela/core/safety.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class FakeEyes extends Eyes {
  const FakeEyes({this.sight = const PlantSight(PlantVerdict.none, []), this.text = ''});
  final PlantSight sight;
  final String text;

  @override
  Future<File?> pick({required bool camera}) async => File('nada.jpg');
  @override
  Future<File?> lost() async => null;
  @override
  Future<PlantSight> plant(List<File> photos, {PlantBook? book, Safety? safety}) async => sight;
  @override
  Future<LabelRead> label(File photo) async => LabelReader.read(text);
  @override
  Future<Uint8List> small(File photo) async => Uint8List(4);
}

void main() {
  final safety = Safety.parse(File('assets/saber/seguridad.json').readAsStringSync());
  final guides = GuideBook.parse(File('assets/saber/guias.json').readAsStringSync(), manualRef: (id) => id);
  final sources = ChatSources(index: DocsIndex.build(guides: guides), guides: guides, safety: safety);

  Future<EventBus> open(WidgetTester t, PhotoAsk ask, Eyes eyes, {bool ai = false}) async {
    t.view.physicalSize = const Size(390 * 2, 2400 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final bus = EventBus();
    final board = Blackboard(bus);
    if (ai) {
      bus.publish(AiState(source: 'ai', at: DateTime(2026), supported: true, active: const {AiTask.vision: AiCatalog.visionModel}));
      await t.pump();
    }
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: PhotoScreen(
          ask: ask,
          board: board,
          bus: bus,
          eyes: eyes,
          sources: Future.value(sources),
          now: () => DateTime(2026, 12, 29),
        ),
      ),
    );
    await t.pump();
    return bus;
  }

  testWidgets('planta: candidatas, límites a la vista y nunca «comestible»', (t) async {
    await open(
      t,
      PhotoAsk.plant,
      const FakeEyes(sight: PlantSight(PlantVerdict.several, [PlantGuess(scientific: 'Anthriscus cerefolium', score: .6)])),
    );
    await t.tap(find.text('Hacer foto'));
    await t.pumpAndSettle();
    expect(find.text('Puede ser una de estas'), findsOneWidget);
    expect(find.text('No comas nada por lo que diga una foto.'), findsOneWidget);
    expect(find.textContaining('familia de la cicuta'), findsOneWidget);
    expect(find.textContaining('No tengo ficha de esta planta'), findsOneWidget);
    expect(find.textContaining('comestible'), findsNothing);
  });

  testWidgets('etiqueta: qué fecha es y qué significa', (t) async {
    await open(t, PhotoAsk.label, const FakeEyes(text: 'Te gebruiken tot 20/12/2026\nBevat melk'));
    await t.tap(find.text('Elegir'));
    await t.pumpAndSettle();
    expect(find.text('Caducó hace 9 días'), findsOneWidget);
    expect(find.text('Leche'), findsOneWidget);
    expect(find.textContaining('20 de diciembre de 2026'), findsOneWidget);
  });

  testWidgets('lo que hay: la IA cuenta y la guía dice qué hacer', (t) async {
    final bus = await open(t, PhotoAsk.look, const FakeEyes(), ai: true);
    final asked = <AiLookRequest>[];
    bus.on<AiLookRequest>().listen(asked.add);
    await t.tap(find.text('Hacer foto'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(asked, hasLength(1));
    bus.publish(
      AiLookAnswer(
        source: 'ai',
        at: DateTime(2026),
        id: asked.single.id,
        text: 'VEO: Una garrapata clavada en la piel.\nPELIGROS: picadura de garrapata\nNO SE SABE: cuánto lleva.\nRESPUESTA: Es seguro.',
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Una garrapata clavada en la piel.'), findsOneWidget);
    expect(find.text('Es seguro.'), findsNothing);
    expect(find.text('Qué dicen las guías'), findsOneWidget);
    expect(find.textContaining('garrapata'), findsWidgets);
  });

  testWidgets('sin la IA grande: lo dice y ofrece activarla', (t) async {
    await open(t, PhotoAsk.look, const FakeEyes());
    await t.pumpAndSettle();
    expect(find.text('Activa la inteligencia'), findsOneWidget);
  });
}
