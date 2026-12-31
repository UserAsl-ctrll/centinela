// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'app/screens/central_card.dart';
import 'app/screens/more_screen.dart';
import 'app/screens/now_screen.dart';
import 'app/screens/press_screen.dart';
import 'app/screens/situation_screen.dart';
import 'core/brain.dart';
import 'core/central.dart';
import 'core/depot.dart';
import 'core/events.dart';
import 'core/module_host.dart';
import 'core/news.dart';
import 'core/now.dart';
import 'core/situation.dart';
import 'core/translate.dart';
import 'modules/central/net.dart';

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

Future<void> _show(String name, Widget page, {int wait = 6}) async {
  final n = _nav();
  unawaited(n.push(MaterialPageRoute<void>(builder: (_) => page)));
  await _w(wait);
  _p('FOTO $name');
  await _w(5);
  n.pop();
  await _w(1);
}

Future<void> _foto(String name) async {
  _p('FOTO $name');
  await _w(5);
}

Future<String> stageOf() async {
  try {
    return '${(await Process.run('getprop', ['debug.centinela'])).stdout}'.trim();
  } catch (_) {
    return '';
  }
}

/// Antes de montar los módulos: de dónde lee la central en esta prueba.
Future<void> prepare() async {
  final s = await stageOf();
  HttpCentralNet.home = Uri.parse(
    s == 'muerta' ? 'https://raw.githubusercontent.com/UserAsl-ctrll/centinela/no-existe/' : 'https://raw.githubusercontent.com/UserAsl-ctrll/centinela/datos-prueba/',
  );
}

Future<void> walk(ModuleHost host, Depot depot) async {
  FlutterError.onError = (e) => _p('ERRORUI ${e.exceptionAsString()} ${e.context}');
  final stage = await stageOf();
  final t0 = DateTime.now();
  int secs() => DateTime.now().difference(t0).inSeconds;
  final b = host.blackboard;
  _p('ETAPA "$stage"');
  String how() {
    final c = b.latest<CentralState>();
    final n = b.latest<NewsBoard>();
    final book = b.latest<TranslationBook>();
    final refs = [for (final s in n?.stories.take(40) ?? const <NewsStory>[]) s.refs.first];
    final es = refs.where((r) => r.lang == 'es' || r.titleEs != null || book?.of(r.title) != null).length;
    final sit = b.latest<SituationBoard>();
    return 'central=${c?.made?.toIso8601String().substring(11, 19)}/${c?.busy}/${c?.problem} ${c?.sourcesOk} | noticias=${n?.stories.length} es=$es/${refs.length} | '
        'situaciones=${sit?.situations.length} leido=${sit?.read} | analisis=${b.recent<SituationAnalysis>().where((x) => x.byAi).length} | HOY ${b.latest<DayDigest>()?.line} | amenazas=${b.latest<ThreatBoard>()?.threats.length} | cerebro=${b.latest<BrainState>()?.phase.name}';
  }

  var last = DateTime.now();
  Timer.periodic(const Duration(seconds: 1), (_) {
    final n = DateTime.now();
    if (n.difference(last).inMilliseconds > 1700) _p('bloqueo ${n.difference(last).inMilliseconds - 1000}ms a los ${secs()}s');
    last = n;
  });
  host.bus.on<VigilTick>().listen((_) => _p('LATIDO a los ${secs()}s'));
  DateTime? made;
  host.bus.on<CentralState>().listen((c) {
    if (c.made != made) _p('CENTRAL a los ${secs()}s made=${made = c.made}');
  });
  var first = false;
  Timer.periodic(const Duration(seconds: 2), (_) {
    if (!first && (b.latest<NewsBoard>()?.stories.isNotEmpty ?? false) && (b.latest<SituationBoard>()?.situations.isNotEmpty ?? false)) {
      first = true;
      _p('PRIMERAS-NOTICIAS a los ${secs()}s ${how()}');
    }
  });
  Timer.periodic(const Duration(seconds: 15), (_) => _p('ESTADO ${secs()}s $stage ${how()}'));

  // Solo con pantalla: despertada por Android no la hay.
  if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) await _w(8);
  if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return _p('SIN PANTALLA');
  final name = stage.isEmpty ? 'primera' : stage;
  await _w(12);
  await _foto('$name-12s');
  for (var i = 0; i < (stage == 'muerta' ? 420 : 90) && !first; i++) {
    await _w(1);
  }
  await _w(20);
  await _foto('$name-hoy');
  await _show('$name-central', CentralScreen(board: b, bus: host.bus));
  await _show('$name-prensa', PressScreen(board: b, bus: host.bus));
  if (stage.isEmpty) {
    final news = b.latest<NowBoard>();
    for (final k in NowKind.values) {
      _p('AHORA ${k.name} ${news?.of(k).length}: ${news?.of(k).take(3).map((i) => i.title).join(' | ')}');
    }
    await _show('$name-ahora', NowScreen(board: b, bus: host.bus));
    for (final (i, x) in (news?.items ?? const <NowItem>[]).where((x) => x.situationId != null).take(2).indexed) {
      await _show('$name-noticia$i', NowItemScreen(id: x.id, board: b, bus: host.bus));
    }
    await _show('$name-mas', MoreScreen(host: host, onSearch: () {}));
    for (final (i, s) in (b.latest<SituationBoard>()?.situations ?? const <Situation>[]).take(2).indexed) {
      await _show('$name-situacion$i', SituationScreen(id: s.id, board: b, bus: host.bus));
    }
    await _w(120);
    await _foto('$name-hoy-luego');
  }
  if (stage == 'muerta') {
    await _w(180);
    await _foto('$name-hoy-luego');
  }
  _p('ESTADO final ${secs()}s ${how()}');
  _p('FIN-$name');
}
