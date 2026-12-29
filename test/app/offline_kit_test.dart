import 'dart:io';
import 'dart:typed_data';

import 'package:centinela/app/library/downloads.dart';
import 'package:centinela/app/library/library.dart';
import 'package:centinela/app/map/map_packs.dart';
import 'package:centinela/app/offline_kit.dart';
import 'package:centinela/app/screens/downloads_screen.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/atlas.dart';
import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/brain.dart';
import 'package:centinela/core/depot.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/geo.dart';
import 'package:centinela/core/saber/videos.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final at = DateTime(2026, 12, 29);
  final videos = SkillVideo.parse(File('assets/saber/videos.json').readAsStringSync());
  final books = CatalogBook.parse(File('assets/saber/biblioteca.json').readAsStringSync());

  test('lo del kit existe de verdad en los catálogos y cabe en un rato de wifi', () {
    for (final id in OfflineKit.videoIds) {
      expect(videos.where((v) => v.id == id), hasLength(1), reason: id);
    }
    for (final id in OfflineKit.bookIds) {
      expect(books.where((b) => b.id == id && b.lang == 'es'), hasLength(1), reason: id);
    }
    final bytes = videos.where((v) => OfflineKit.videoIds.contains(v.id)).fold(0, (s, v) => s + v.bytes);
    expect(bytes, lessThan(600 << 20));
  });

  OfflineKit kit(Blackboard board, EventBus bus, Depot depot) => OfflineKit(
    board: board,
    bus: bus,
    library: BookLibrary(directory: () async => throw const FileSystemException('no'), depot: depot),
    shelf: OfflineShelf(directory: () async => throw const FileSystemException('no'), depot: depot),
    packs: MapPacks(dir: () async => null),
    catalog: Future.value(books),
    videos: Future.value(videos),
    aerial: Future.value(const AerialBook([])),
    now: () => at,
  );

  testWidgets('dice qué falta, pide la IA y espera la ubicación para el mapa', (t) async {
    t.view.physicalSize = const Size(390 * 2, 1600 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final bus = EventBus();
    final board = Blackboard(bus);
    final asked = <BrainActivate>[];
    bus.on<BrainActivate>().listen(asked.add);
    final depot = Depot();
    final k = kit(board, bus, depot);
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: DownloadsScreen(board: board, bus: bus, kit: k, depot: depot)));
    await t.pumpAndSettle();
    expect(find.text('0 de 4'), findsOneWidget);
    expect(find.textContaining('marca tu casa en el mapa'), findsOneWidget);

    bus
      ..publish(LocationFix(source: 'gps', at: at, point: const GeoPoint(50.46, 4.86), accuracyM: 5))
      ..publish(BrainState(source: 'b', at: at, phase: BrainPhase.off, downloadBytes: 2752774144));
    await t.pumpAndSettle();
    expect(find.textContaining('Descargar todo · 3,'), findsOneWidget);

    await k.prepare(only: 'ia');
    await t.pump();
    expect(asked, hasLength(1));
    bus.publish(BrainState(source: 'b', at: at, phase: BrainPhase.unsupported, line: 'Este móvil tiene poca memoria.'));
    await t.pumpAndSettle();
    expect(find.text('0 de 3'), findsOneWidget); // no se le pide lo que no puede
    k.dispose();
    depot.dispose();
  });

  test('un mapa a medias sigue solo cuando vuelve la red', () async {
    final dir = Directory.systemTemp.createTempSync('kit');
    addTearDown(() => dir.deleteSync(recursive: true));
    final plan = MapPlan(const AerialBook([]), GeoBox.around(const GeoPoint(50.46, 4.86), 9000), MapDetail.high);
    var online = false, asked = 0;
    final packs = MapPacks(
      dir: () async => dir,
      fetch: (u) async {
        asked++;
        if (!online && asked > 5) throw const SocketException('sin red');
        return Uint8List.fromList([0xFF, 0xD8, 1]);
      },
    );
    await packs.download(plan, name: 'Casa');
    expect(packs.packs.single.complete, isFalse);

    final depot = Depot(platform: DepotPlatform(net: () async => (online: online, free: true)));
    packs.keepGoing(depot, (p) async => plan);
    await pumpEventQueue();
    expect(packs.packs.single.complete, isFalse); // sin red, ni lo intenta
    online = true;
    depot.kick();
    for (var i = 0; i < 400 && !packs.packs.single.complete; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(packs.packs.single.complete, isTrue);
    depot.dispose();
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('un mapa que paró la persona no sigue solo', () async {
    final dir = Directory.systemTemp.createTempSync('kit');
    addTearDown(() => dir.deleteSync(recursive: true));
    final plan = MapPlan(const AerialBook([]), GeoBox.around(const GeoPoint(50.46, 4.86), 9000), MapDetail.high);
    late MapPacks packs;
    packs = MapPacks(
      dir: () async => dir,
      fetch: (u) async {
        packs.job?.stop();
        return Uint8List.fromList([0xFF, 0xD8, 1]);
      },
    );
    await packs.download(plan, name: 'Casa');
    expect(packs.packs.single.held, isTrue);
    final depot = Depot();
    packs.keepGoing(depot, (p) async => plan);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(packs.job, isNull);
    expect(packs.packs.single.complete, isFalse);
    depot.dispose();
  });
}
