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
  final gemma = depotJob(depot);
  if (stage == 0) {
    await sp.setInt('emu', 1);
    await _w(30);
    bus.publish(MarkWaypoint(source: 'ui', at: DateTime.now(), kind: WaypointKind.home, name: 'Casa', point: const GeoPoint(50.4650, 4.8650), id: 'casa'));
    await _w(3);
    final kit = OfflineKit(board: host.blackboard, bus: bus, library: BookLibrary.shared);
    await _w(8);
    _p('KIT ${[for (final p in kit.parts) '${p.id}:${p.step.name}:${p.bytes >> 20}']}');
    bus.publish(AiInstallRequest(source: 'ui', at: DateTime.now(), modelId: AiCatalog.visionModel));
    await _w(4);
    await kit.prepare();
    unawaited(_show('descargas', DownloadsScreen(board: host.blackboard, bus: bus), wait: 12, scroll: const [600]));
    while ((gemma()?.received ?? 0) < 300 << 20) {
      await _w(1);
    }
    _p('RED off');
    await _w(25);
    _p('FOTO sin-red');
    await _w(4);
    _p('RED on');
    while ((gemma()?.received ?? 0) < 700 << 20) {
      await _w(1);
    }
    _p('MATAR ${gemma()?.received}');
    return;
  }
  if (stage == 1) {
    await sp.setInt('emu', 2);
    await _w(3);
    _p('SIGUE ${gemma()?.state.name} desde ${gemma()?.received}');
    for (var i = 0; i < 700 && (depot.busy || MapPacks.shared.job != null || !BrainOn.on(host)); i++) {
      await _w(1);
    }
    _p('TODO BAJADO a los ${DateTime.now().difference(t0).inSeconds}s');
    final eyes = const Eyes();
    for (final n in ['Digitalis_purpurea', 'Convallaria_majalis', 'Hypericum_perforatum', 'Boletus_edulis']) {
      final w = Stopwatch()..start();
      try {
        final r = await eyes.plant([await _photo(n)]);
        _p('PLANTA $n ${r.verdict.name} ${[for (final g in r.guesses) '${g.scientific} ${g.score.toStringAsFixed(3)}']} ${w.elapsedMilliseconds}ms');
      } catch (e) {
        _p('PLANTA $n FALLO $e');
      }
    }
    try {
      final l = await eyes.label(await _photo('etiqueta'));
      _p('ETIQUETA ${l.text} || ${[for (final d in l.dates) '${d.date} ${d.kind.name}']} ${l.allergens}');
    } catch (e) {
      _p('ETIQUETA FALLO $e');
    }
    bus.on<AiAnswer>().where((a) => !a.working).listen((a) => _p('IA contesta a «${a.query}»: ${a.text} fallo=${a.failed}'));
    bus.on<AiLookAnswer>().where((a) => !a.working).listen((a) => _p('IA mira: ${a.text} fallo=${a.failed}'));
    _p('MODELOS ${host.blackboard.latest<AiState>()?.active} ${host.blackboard.latest<AiState>()?.models.map((k, v) => MapEntry(k, '${v.status.name} ${v.error ?? ''}'))}');
    final lib = BookLibrary.shared;
    await _show('listo', DownloadsScreen(board: host.blackboard, bus: bus), scroll: const [900]);
    await _show('supervivencia', Scaffold(body: SurvivalScreen(host: host, library: lib, onSearch: ({section}) {})));
    await _show('planta', PhotoScreen(ask: PhotoAsk.plant, board: host.blackboard, bus: bus, photo: await _photo('Convallaria_majalis')), wait: 15, scroll: const [700]);
    await _show('etiqueta', PhotoScreen(ask: PhotoAsk.label, board: host.blackboard, bus: bus, photo: await _photo('etiqueta')), wait: 12);
    await _show('agua', ChatScreen(board: host.blackboard, bus: bus, library: lib, initial: '¿Dónde hay agua cerca?'), wait: 15);
    await _show('dia', ChatScreen(board: host.blackboard, bus: bus, library: lib, initial: '¿Qué pasa hoy?'), wait: 90);
    await _show('mirar', PhotoScreen(ask: PhotoAsk.look, board: host.blackboard, bus: bus, photo: await _photo('Digitalis_purpurea')), wait: 200);
    await _show('pregunta', ChatScreen(board: host.blackboard, bus: bus, library: lib, initial: '¿Cuántas gotas de lejía por litro de agua?'), wait: 120);
    _p('GUIAS ${(await SaberAssets.guides()).guides.length} ${SearchSection.saber.name}');
    _p('FIN');
  }
}

DepotJob? Function() depotJob(Depot d) => () => d.job('modelo:${AiCatalog.visionModel}');

abstract final class BrainOn {
  static bool on(ModuleHost h) {
    final s = h.blackboard.latest<AiState>();
    return s?.active[AiTask.vision] != null && s?.active[AiTask.search] != null;
  }
}
