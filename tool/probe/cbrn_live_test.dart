import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/cbrn.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/modules/watch/cbrn/cbrn_part.dart';
import 'package:centinela/modules/watch/cbrn/radiation.dart';
import 'package:centinela/modules/watch/cbrn/travel.dart';
import 'package:centinela/modules/watch/net.dart';
import 'package:centinela/modules/watch/part.dart';
import 'package:centinela/modules/watch/store.dart';
import 'package:flutter_test/flutter_test.dart';

/// Los recolectores de verdad contra internet de verdad.
void main() {
  test('en vivo', () async {
    final part = CbrnPart();
    final store = WatchStore();
    final net = HttpWatchNet();
    final now = DateTime.now().toUtc();
    void out(Object? o) => printOnFailure('$o');
    for (final c in part.collectors) {
      final sw = Stopwatch()..start();
      try {
        final o = await c.collect(CollectContext(net: net, now: now, store: store, home: 'BE'));
        store.add(o);
        out('OK    ${c.id} ${sw.elapsedMilliseconds} ms, ${o.length} avisos ${[for (final x in o.take(4)) '${x.at.toIso8601String().substring(0, 16)} ${x.title.length > 70 ? x.title.substring(0, 70) : x.title} ${x.tags.join('/')} ${x.countries}']}');
      } catch (e) {
        out('FALLO ${c.id} ${sw.elapsedMilliseconds} ms: $e');
      }
    }
    // El resto de turnos de los que van por partes.
    for (var i = 0; i < 4; i++) {
      for (final c in part.collectors.where((c) => c.id == 'cbrn-travel-be' || c.id == 'cbrn-travel-uk')) {
        try {
          await c.collect(CollectContext(net: net, now: now, store: store, home: 'BE'));
        } catch (e) {
          out('FALLO turno $i ${c.id}: $e');
        }
      }
    }
    for (final n in RadParse.all) {
      final t = RadMemory.of(store, n.key).tracks(n.label);
      final v = [for (final x in t) x.nsv]..sort();
      out('RED ${n.label}: ${t.length} estaciones, ${t.where((x) => x.fresh(now)).length} al día; ${v.isEmpty ? '' : '${v.first} / ${v[v.length ~/ 2]} / ${v.last}'}');
    }
    final b = TravelBook.of(store);
    for (final e in b.levels.entries) {
      out('VIAJE ${e.key}: ${e.value.length} países; ${{for (final k in TravelFocus.pages.keys) k: e.value[k]}}');
    }
    final bus = EventBus();
    final signals = <StrategicSignal>[];
    CbrnBoard? board;
    await part.analyze(WatchRun(now: now, store: store, home: 'BE', board: Blackboard(bus), alert: (_) {}, publish: (e) {
      if (e is StrategicSignal) signals.add(e);
      if (e is CbrnBoard) board = e;
    }));
    out('TABLERO ${board!.radiation.label} | ${board!.note} | cerca: ${[for (final s in board!.nearby.take(5)) '${s.name} ${s.nsv} ${s.km!.round()} km']} | vivas ${board!.stationsAlive} | aprendiendo ${board!.learning}');
    for (final n in board!.notices) {
      out('AVISO ${n.kind.name} ${n.issuer}: ${n.title} km=${n.km?.round()} alerta=${n.warning} fin=${n.ended}');
    }
    for (final m in board!.moves) {
      out('DECISIÓN ${m.at.toIso8601String().substring(0, 10)} ${m.title} ${m.places}');
    }
    for (final s in signals) {
      out('SEÑAL ${s.domain.name} ${s.evidence.kind.name} ${s.id} ${s.headline}');
    }
    out('ALMACÉN ${store.encode().length} bytes');
    fail('fin del sondeo: lo de arriba es el resultado');
  }, timeout: const Timeout(Duration(minutes: 8)));
}
