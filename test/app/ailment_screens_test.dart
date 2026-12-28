import 'dart:io';

import 'package:centinela/app/library/own_videos.dart';
import 'package:centinela/app/screens/ailment_screens.dart';
import 'package:centinela/app/screens/chat_screen.dart';
import 'package:centinela/app/screens/own_videos_section.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/remedies.dart';
import 'package:centinela/core/saber/ailments.dart';
import 'package:centinela/core/saber/docs.dart';
import 'package:centinela/core/saber/guides.dart';
import 'package:centinela/core/safety.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  String read(String f) => File('assets/saber/$f.json').readAsStringSync();
  final guides = GuideBook.parse(read('guias'));
  final ailments = AilmentBook.parse(read('dolencias'));
  final remedies = Remedies.parse(read('remedios'));
  final safety = Safety.parse(read('seguridad'));

  Future<void> show(WidgetTester t, Widget home) async {
    t.view.physicalSize = const Size(390 * 2, 6000 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: home));
    await t.pumpAndSettle();
  }

  testWidgets('lista: las 25 por grupos, y se filtra', (t) async {
    await show(t, AilmentsScreen(ailments: ailments, remedies: remedies, guides: guides));
    expect(find.text('Gripe'), findsOneWidget);
    expect(find.text('Heridas y cortes'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'cistitis');
    await t.pumpAndSettle();
    expect(find.text('Infección de orina'), findsOneWidget);
    expect(find.text('Gripe'), findsNothing);
  });

  testWidgets('ficha: lo grave primero, el 112 lo marca la persona, y las plantas según quién', (t) async {
    final dialed = <String>[];
    await show(t, AilmentScreen(ailment: ailments['gripe']!, remedies: remedies, guides: guides, dial: dialed.add));
    expect(
      t.getTopLeft(find.text('Llama al 112 si…')).dy,
      lessThan(t.getTopLeft(find.text('Plantas que ayudan')).dy),
    );
    expect(dialed, isEmpty);
    await t.tap(find.text('Llamar al 112'));
    expect(dialed, ['112']);
    expect(find.text('Corteza de sauce'), findsOneWidget);
    await t.tap(find.widgetWithText(ChoiceChip, 'Niño'));
    await t.pumpAndSettle();
    expect(find.text('Corteza de sauce'), findsNothing);
    expect(find.textContaining('que la fuente no admite para esta persona'), findsOneWidget);
    expect(find.textContaining('Ningún sanitario ha revisado'), findsOneWidget);
  });

  testWidgets('pregunta: contesta la dolencia, con pasos y plantas para esa edad', (t) async {
    final bus = EventBus();
    await show(
      t,
      ChatScreen(
        board: Blackboard(bus),
        bus: bus,
        initial: 'mi hijo de 5 años tiene gripe',
        sources: Future.value(
          ChatSources(
            index: DocsIndex.build(guides: guides, ailments: ailments),
            guides: guides,
            safety: safety,
            remedies: remedies,
          ),
        ),
      ),
    );
    expect(find.text('Gripe'), findsWidgets);
    expect(find.textContaining('112 si:'), findsOneWidget);
    expect(find.text('Corteza de sauce'), findsNothing);
    expect(find.text('Flor de tila'), findsOneWidget);
  });

  test('mis vídeos: se copian dentro, se recuerdan y se borran', () async {
    final tmp = await Directory.systemTemp.createTemp('videos');
    addTearDown(() => tmp.delete(recursive: true));
    final dir = await Directory('${tmp.path}/dentro').create();
    final src = await File('${tmp.path}/Mi trampa (1).mp4').writeAsBytes(List.filled(100, 1));
    final own = OwnVideos(directory: () async => dir);
    final v = await own.add(src.path, title: 'Mi trampa', topic: 'trampas');
    expect(v.name, 'propio_1.mp4');
    expect(v.bytes, 100);
    expect(src.existsSync(), isTrue, reason: 'el original no se toca');
    final again = OwnVideos(directory: () async => dir);
    await again.load();
    expect(again.of('trampas').single.title, 'Mi trampa');
    await again.remove(again.all.single);
    expect(v.file.existsSync(), isFalse);
    expect(again.all, isEmpty);
  });

  testWidgets('mis vídeos: si se cancela, no pasa nada', (t) async {
    final own = OwnVideos(directory: () async => throw const FileSystemException('sin carpeta'), pick: () async => null);
    await show(t, Scaffold(body: ListView(children: [OwnVideosSection(topics: guides.topics, videos: own)])));
    await t.tap(find.text('Añadir un vídeo'));
    await t.pumpAndSettle();
    expect(find.text('Añadir un vídeo'), findsOneWidget);
    expect(find.textContaining('No se pudo'), findsNothing);
  });
}
