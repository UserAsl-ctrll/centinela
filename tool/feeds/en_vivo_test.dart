// Prueba con la red de verdad: el motor de la app lee el catálogo entero dos
// veces. No corre en la CI normal: la lanza .github/workflows/sonda_fuentes.yml
// y su salida queda en el registro.
import 'dart:io';

import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/news.dart';
import 'package:centinela/core/situations.dart';
import 'package:centinela/modules/situation/collect.dart';
import 'package:centinela/modules/watch/feeds/catalog.dart';
import 'package:centinela/modules/watch/feeds/poller.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:centinela/modules/watch/news/news_part.dart';
import 'package:centinela/modules/watch/store.dart';
import 'package:flutter_test/flutter_test.dart';

void say(String s) => stdout.writeln('EN VIVO: $s');

void main() {
  test('el sondeo, con la red de verdad', () async {
    final all = FeedCatalog.parse(File(FeedCatalog.asset).readAsStringSync());
    final poller = FeedPoller();
    final store = WatchStore();
    final net = HttpWatchNet();
    var now = DateTime.now().toUtc();

    Future<void> pass(String name, bool Function(FeedSource f) pick, Duration budget) async {
      final sw = Stopwatch()..start();
      final before = poller.spentToday;
      var read = 0, fresh = 0;
      for (var i = 0; i < 12; i++) {
        final due = poller.due(all, store, now, pick: pick);
        if (due.isEmpty) break;
        read += due.length;
        fresh += store.add(await poller.read(all, due, net, store, now, budget: budget)).length;
      }
      say('$name: $read lecturas, $fresh titulares nuevos, ${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s, '
          '${((poller.spentToday - before) / 1048576).toStringAsFixed(1)} MB');
    }

    bool first(FeedSource f) => f.level == FeedLevel.critical;
    await pass('primera fila', first, const Duration(seconds: 14));
    await pass('resto', (f) => !first(f), const Duration(seconds: 45));
    final bad = [
      for (final f in all.sources)
        if (store.health[f.sourceId]?.lastOk == null) '${f.id} (${store.health[f.sourceId]?.lastError})',
    ];
    say('${all.sources.length - bad.length} de ${all.sources.length} respondieron. Fallan: ${bad.join(', ')}');
    final quiet = [
      for (final f in all.sources)
        if (!store.observations(sourceId: f.sourceId).isNotEmpty && store.health[f.sourceId]?.lastOk != null) f.id,
    ];
    say('sin nada de las últimas 48 h: ${quiet.length} (${quiet.join(', ')})');

    final refs = [for (final o in store.observations(tag: 'news')) NewsPart.refOf(o, all.byId[o.sourceId])];
    NewsPart.rank(refs.take(300).toList(), now, 'BE');
    final sw = Stopwatch()..start();
    final stories = NewsPart.rank(refs, now, 'BE');
    final kept = store.observations(tag: FeedTags.strategic).length;
    say('${refs.length} titulares → ${stories.length} sucesos en ${sw.elapsedMilliseconds} ms; pasan el filtro o quedan débiles $kept');
    say('guardado: ${(store.encode().length / 1024).round()} kB');

    // Con todo eso, ¿sale algo que se pueda leer de un vistazo?
    final events = EventBus();
    final bb = Blackboard(events);
    events.publish(NewsBoard(source: 'watch', at: now, stories: stories, home: 'Bélgica', headlines: refs.length));
    await pumpEventQueue();
    final got = Collector.run(bb, now, 'BE');
    final t = Stopwatch()..start();
    final sit = SituationEngine().build(got.pieces, SituationContext(now: now));
    say('${got.pieces.length} pruebas → ${sit.situations.length} situaciones abiertas y ${sit.weak.length} señales débiles en ${t.elapsedMilliseconds} ms');
    for (final s in sit.situations) {
      say('  [${s.tier.label}] ${s.domain.label}: ${s.title} (${s.origins.length} orígenes, ${s.outlets.length} medios, ${s.evidence.length} pruebas)');
    }

    now = now.add(const Duration(minutes: 50));
    await pass('50 minutos después', (_) => true, const Duration(seconds: 45));
    expect(all.sources.length - bad.length, greaterThan(all.sources.length * 0.85));
    for (final o in store.observations(tag: 'news').take(3000)) {
      expect(o.title, isNot(contains('<')), reason: o.sourceId);
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
