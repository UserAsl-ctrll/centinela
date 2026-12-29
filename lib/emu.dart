// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/eyes/eyes.dart';
import 'app/library/library.dart';
import 'app/library/saber.dart';
import 'app/map/map_packs.dart';
import 'app/map/map_screen.dart';
import 'app/map/map_tiles.dart';
import 'app/sat/photo_tiles.dart';
import 'app/offline_kit.dart';
import 'app/screens/chat_screen.dart';
import 'app/screens/downloads_screen.dart';
import 'app/screens/photo_screen.dart';
import 'app/screens/survival_screen.dart';
import 'core/ai.dart';
import 'core/brain.dart';
import 'core/depot.dart';
import 'core/events.dart';
import 'core/geo.dart';
import 'core/module_host.dart';
import 'core/search.dart';

void _p(String s) => print('DIAG $s'.replaceAll('\n', ' ¶ '));
Future<void> _w(int s) => Future<void>.delayed(Duration(seconds: s));

NavigatorState _nav() {
  NavigatorState? nav;
  void find(Element e) {
    if (nav != null) return;
    if (e is StatefulElement && e.state is NavigatorState) {
      nav = e.state as NavigatorState;
      return;
    }
    e.visitChildren(find);
  }

  WidgetsBinding.instance.rootElement!.visitChildren(find);
  return nav!;
}

Future<void> _show(String name, Widget page, {int wait = 8, List<double> scroll = const []}) async {
  final n = _nav();
  unawaited(n.push(MaterialPageRoute<void>(builder: (_) => page)));
  await _w(wait);
  _p('FOTO $name');
  await _w(5);
  var k = 0;
  for (final y in scroll) {
    ScrollableState? sc;
    void f(Element e) {
      if (e is StatefulElement && e.state is ScrollableState && (e.state as ScrollableState).position.axis == Axis.vertical) sc = e.state as ScrollableState;
      e.visitChildren(f);
    }

    WidgetsBinding.instance.rootElement!.visitChildren(f);
    final pos = sc?.position;
    if (pos == null) break;
    pos.jumpTo(y > pos.maxScrollExtent ? pos.maxScrollExtent : y);
    await _w(4);
    _p('FOTO $name-${++k}');
    await _w(5);
  }
  n.pop();
  await _w(1);
}

Future<File> _photo(String name) async {
  final b = await rootBundle.load('assets/emu/$name.jpg');
  final f = File('${(await getTemporaryDirectory()).path}/$name.jpg');
  await f.writeAsBytes(b.buffer.asUint8List());
  return f;
}

Future<void> walk(ModuleHost host, Depot depot) async {
  FlutterError.onError = (e) => _p('ERRORUI ${e.exceptionAsString()} ${e.context}');
  final sp = await SharedPreferences.getInstance();
  final stage = sp.getInt('emu') ?? 0;
  final t0 = DateTime.now();
  _p('ETAPA $stage en cola=${depot.jobs.length}');
  final bus = host.bus;
  Timer.periodic(const Duration(seconds: 5), (_) {
    final b = host.blackboard.latest<BrainState>();
    _p(
      'COLA ${DateTime.now().difference(t0).inSeconds}s cerebro=${b?.phase.name}:${b?.progress}:${b?.line} | '
      '${[for (final j in depot.jobs) '${j.id} ${j.state.name}${j.wait == null ? '' : '/${j.wait!.name}'} ${j.received >> 20}/${(j.size ?? 0) >> 20} ${(j.speed / (1 << 20)).toStringAsFixed(1)}MB/s ${j.note ?? ''}'].join(' ; ')} | '
      'fallo-mapa=${MapPacks.shared.last?.problem} mapa=${MapPacks.shared.job?.done}/${MapPacks.shared.job?.total} ${[for (final p in MapPacks.shared.packs) '${p.name} ${p.done}/${p.total}']}',
    );
  });
  var last = DateTime.now();
  Timer.periodic(const Duration(seconds: 1), (_) {
    final n = DateTime.now();
    if (n.difference(last).inMilliseconds > 1700) _p('bloqueo ${n.difference(last).inMilliseconds - 1000}ms');
    last = n;
  });
  for (final src in (await AerialAsset.load()).sources) {
    final (z, x, y) = switch (src.id) { 'be-wa' => (16, 33653, 22093), _ => (0, 0, 0) };
    if (z == 0) continue;
    for (final t in [src.tiles, ?src.tiles.fallback]) {
      try {
        final b = await TileCache.httpFetch(t.url(z, x, y));
        _p('TESELA-OK ${t.id} ${b.length}');
      } catch (e) {
        _p('TESELA-MAL ${t.id} $e');
      }
    }
  }
  await _w(25);
  bus.publish(MarkWaypoint(source: 'ui', at: DateTime.now(), kind: WaypointKind.home, name: 'Casa', point: const GeoPoint(50.4650, 4.8650), id: 'casa'));
  await _w(3);
  final kit = OfflineKit(board: host.blackboard, bus: bus, library: BookLibrary.shared);
  await _w(8);
  unawaited(kit.prepare(only: 'mapa'));
  unawaited(_show('descargas', DownloadsScreen(board: host.blackboard, bus: bus), wait: 12));
  await _w(12);
  for (var i = 0; i < 900 && !MapPacks.shared.packs.any((p) => p.complete); i++) {
    await _w(1);
  }
  _p('MAPA ${[for (final p in MapPacks.shared.packs) '${p.name} ${p.done}/${p.total} ${p.bytes >> 20}MB']} a los ${DateTime.now().difference(t0).inSeconds}s');
  await _show('listo', DownloadsScreen(board: host.blackboard, bus: bus));
  await _show('mapa', MapScreen(board: host.blackboard, bus: bus, start: (const GeoPoint(50.4650, 4.8650), 17)), wait: 25);
  _p('FIN');
}

DepotJob? Function() depotJob(Depot d) => () => d.job('modelo:${AiCatalog.visionModel}');

abstract final class BrainOn {
  static bool on(ModuleHost h) {
    final s = h.blackboard.latest<AiState>();
    return s?.active[AiTask.vision] != null && s?.active[AiTask.search] != null;
  }
}
