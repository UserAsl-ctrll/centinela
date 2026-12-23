import 'dart:convert';
import 'dart:io';

import 'package:centinela/core/base_rates.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/forecast.dart';
import 'package:centinela/core/key_value_store.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/personal.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/core/track_record.dart';
import 'package:centinela/core/warning.dart';
import 'package:centinela/modules/forecast/book.dart';
import 'package:centinela/modules/forecast/forecast_module.dart';
import 'package:centinela/modules/forecast/resolver.dart';
import 'package:flutter_test/flutter_test.dart';

final t0 = DateTime.utc(2026, 12, 23, 12);
DateTime day(num d) => t0.add(Duration(minutes: (d * 1440).round()));

const quakeRule = ResolutionRule(kind: ResolutionKind.quake, min: 7, feed: 'usgs');

RegisterForecast reg(
  String id, {
  double? p = 0.3,
  double? base,
  DateTime? at,
  int days = 7,
  bool? outcome,
  ResolutionRule? rule = quakeRule,
  List<String> known = const [],
}) => RegisterForecast(
  source: 't',
  at: at ?? t0,
  id: id,
  question: '¿$id?',
  criterion: '',
  refClass: 'x',
  probability: p,
  baseRate: base,
  resolveBy: (at ?? t0).add(Duration(days: days)),
  outcome: outcome,
  rule: rule,
  known: known,
);

WorldItem quake(String mag, DateTime at) => WorldItem(
  id: 'usgs:$mag$at',
  feed: 'usgs',
  hazard: WorldHazard.earthquake,
  level: WorldLevel.high,
  title: 'Terremoto M$mag',
  at: at,
);

WorldSnapshot world(DateTime at, {List<WorldItem> items = const [], Set<String> ok = const {'usgs', 'swpc'}, bool cache = false}) =>
    WorldSnapshot(
      source: 'osint',
      at: at,
      checkedAt: at,
      items: items,
      fromCache: cache,
      feeds: [for (final f in ok) WorldFeedStatus(id: f, name: f, ok: true)],
      index: 0,
      trend: WorldTrend.steady,
    );

class BrokenStore implements KeyValueStore {
  bool broken = true;
  final inner = MemoryStore();
  int writes = 0;
  @override
  Future<String?> read(String key) async => broken ? throw StateError('sin disco') : inner.read(key);
  @override
  Future<void> write(String key, String? value) async {
    writes++;
    await inner.write(key, value);
  }
}

class Rig {
  Rig({KeyValueStore? store, this.now}) : store = store ?? MemoryStore() {
    module = ForecastModule(store: this.store, readAsset: (p) => File(p).readAsString());
    host = ModuleHost(modules: [module], clock: () => now ?? t0);
  }
  final KeyValueStore store;
  DateTime? now;
  late final ForecastModule module;
  late final ModuleHost host;

  Future<void> start() async {
    now ??= t0;
    await host.startAll();
    await settle();
  }

  Future<void> settle() async {
    await pumpEventQueue();
    await module.idle;
    await pumpEventQueue();
  }

  Future<void> send(AppEvent e, {DateTime? at}) async {
    if (at != null) now = at;
    host.bus.publish(e);
    await settle();
  }

  ForecastBook get book => host.blackboard.latest<ForecastBook>()!;
}

void main() {
  setUpAll(() => BaseRates.use(File(BaseRates.asset).readAsStringSync()));

  group('el libro', () {
    test('no apunta dos veces, no toca lo cerrado y no acepta números imposibles', () {
      final b = BookLogic();
      expect(b.register(reg('a')), isTrue);
      expect(b.register(reg('a')), isFalse, reason: 'el mismo, con el mismo número');
      expect(b.all, hasLength(1));
      expect(b.register(reg('a', outcome: true)), isTrue);
      expect(b.register(reg('a', p: 0.9, outcome: false)), isFalse, reason: 'ya está resuelto');
      expect(b.of('a')!.outcome, isTrue);
      expect(b.register(reg('nan', p: double.nan)), isTrue);
      expect(b.of('nan')!.calibrated, isFalse);
      b.register(reg('dos', p: 2));
      expect(b.of('dos')!.calibrated, isFalse);
    });

    test('sí en cuanto aparece; lo de antes de abrirlo no cuenta', () {
      final b = BookLogic()..register(reg('q'));
      b.onWorld(world(day(1), items: [quake('7,4', day(-1)), quake('6,9', day(1))]));
      expect(b.of('q')!.open, isTrue, reason: 'uno es de antes y el otro se queda corto');
      b.onWorld(world(day(2), items: [quake('7,0', day(1.5))]));
      expect(b.of('q')!.outcome, isTrue);
      expect(b.of('q')!.evidence, contains('M7,0'));
    });

    test('no, solo si se estuvo mirando; si no, se anula y se cuenta aparte', () {
      final seen = BookLogic()..register(reg('q'));
      for (var d = 0; d <= 8; d++) {
        seen.onWorld(world(day(d)));
      }
      expect(seen.settle(day(7.5)), isFalse, reason: 'un día de margen');
      expect(seen.settle(day(8.1)), isTrue);
      expect(seen.of('q')!.outcome, isFalse);

      final blind = BookLogic()..register(reg('q'));
      for (final d in [0, 1, 2]) {
        blind.onWorld(world(day(d)));
      }
      blind.onWorld(world(day(5), ok: {'swpc'}));
      blind.onWorld(world(day(6), cache: true));
      blind.settle(day(8.1));
      final f = blind.of('q')!;
      expect((f.voided, f.outcome), (true, null), reason: 'sin datos no hay calma');
      expect(f.voidReason, contains('% del plazo'));
      final book = ForecastBook(source: 't', at: t0, all: blind.all);
      expect((book.voided.length, book.scored.length), (1, 0));
      expect(book.status, 'Aún no hay ninguno comprobado: 0 de 30. 1 se anuló por no poder comprobarse.');
    });

    test('un aviso nuevo de EASA no es la revisión de uno viejo', () {
      const rule = ResolutionRule(kind: ResolutionKind.newItem, feed: 'easa', memoryDays: 365);
      WorldItem easa(String id, DateTime at) =>
          WorldItem(id: 'easa:$id', feed: 'easa', hazard: WorldHazard.unrest, level: WorldLevel.high, title: id, at: at);
      final open = world(t0, items: [easa('czib-2026-04-r2', day(-50))], ok: {'easa'});
      final b = BookLogic()..register(reg('e', rule: rule, known: Resolver.known(rule, open)));
      b.onWorld(world(day(1), items: [easa('czib-2026-04-r3', day(1))], ok: {'easa'}));
      expect(b.of('e')!.open, isTrue);
      b.onWorld(world(day(2), items: [easa('czib-2026-10', day(2))], ok: {'easa'}));
      expect(b.of('e')!.outcome, isTrue);
    });

    test('lo que nadie comprueba se anula a los 14 días de vencer', () {
      final b = BookLogic()..register(reg('m', rule: const ResolutionRule(kind: ResolutionKind.manual)));
      b.settle(day(20));
      expect(b.of('m')!.open, isTrue);
      expect(ForecastBook(source: 't', at: t0, all: b.all).waiting(day(20)), hasLength(1));
      b.settle(day(21.5));
      expect(b.of('m')!.voided, isTrue);
    });

    test('nota: Brier y habilidad frente a la tasa base, a mano', () {
      final b = BookLogic();
      // 40 pronósticos: 10 pasan. Base 25 %. Decimos 0,7 a los que pasan y 0,1 al resto.
      for (var i = 0; i < 40; i++) {
        final yes = i < 10;
        b.register(reg('f$i', p: yes ? 0.7 : 0.1, base: 0.25, outcome: yes));
      }
      final book = ForecastBook(source: 't', at: t0, all: b.all);
      const ours = (10 * 0.09 + 30 * 0.01) / 40; // 0,03
      const usual = (10 * 0.5625 + 30 * 0.0625) / 40; // 0,1875
      expect(book.brier, closeTo(ours, 1e-12));
      expect(book.skill, closeTo(1 - ours / usual, 1e-12)); // 0,84
      expect(book.status, contains('mejoran la frecuencia normal un 84 %'));
      final some = ForecastBook(source: 't', at: t0, all: b.all.take(6).toList());
      expect(some.status, 'Aún no hay bastantes: 6 de 30.');
      expect(some.skill, isNull);
      expect(some.enough, isFalse);
    });

    test('decir siempre lo normal no es tener habilidad', () {
      final b = BookLogic();
      for (var i = 0; i < 40; i++) {
        b.register(reg('f$i', p: 0.25, base: 0.25, outcome: i < 10));
      }
      final book = ForecastBook(source: 't', at: t0, all: b.all);
      expect(book.skill, isNull);
      expect(book.brier, closeTo(0.1875, 1e-12));
      expect(book.status, contains('Todavía no se puede decir'));
    });

    test('lo que solo tiene palabras se cuenta, pero no da nota', () {
      final b = BookLogic()..register(reg('w', p: null, outcome: true));
      final book = ForecastBook(source: 't', at: t0, all: b.all);
      expect((book.resolved.length, book.scored.length, book.brier), (1, 0, null));
    });

    test('tope: se va lo resuelto más viejo, nunca lo abierto', () {
      final b = BookLogic()..register(reg('abierto', days: 5000, rule: null));
      for (var i = 0; i < BookLogic.maxKept + 20; i++) {
        b.register(reg('f$i', at: t0.add(Duration(minutes: i)), outcome: false));
      }
      b.settle(day(2));
      expect(b.all, hasLength(BookLogic.maxKept));
      expect(b.of('abierto'), isNotNull);
      expect(b.of('f0'), isNull);
    });
  });

  group('el módulo', () {
    test('en calma abre las preguntas fijas, una vez, y las resuelve solo', () async {
      final r = Rig();
      await r.start();
      await r.send(world(t0));
      final first = r.book.open.map((f) => f.refClass).toSet();
      expect(first, containsAll(['quake7', 'geomag3', 'radio3']));
      expect(first, isNot(contains('airspace_new')), reason: 'su fuente no responde');
      final n = r.book.all.length;
      await r.send(world(day(0.1)), at: day(0.1));
      expect(r.book.all, hasLength(n), reason: 'sin doble registro');
      for (var d = 1; d <= 9; d++) {
        await r.send(world(day(d)), at: day(d));
      }
      final q = r.book.resolved.where((f) => f.refClass == 'quake7').single;
      expect(q.outcome, isFalse);
      expect(r.book.open.where((f) => f.refClass == 'quake7'), hasLength(1), reason: 'se abre otra detrás');
      expect(BaseRates.scored['quake7'], 1);
      await r.host.stopAll();
    });

    test('una situación con probabilidad queda apuntada una vez, y se congela', () async {
      final r = Rig();
      await r.start();
      SituationBoard board(double p, List<String> ids) => SituationBoard(
        source: 's',
        at: r.now!,
        situations: [
          for (final id in ids)
            Situation(
              id: id,
              title: id,
              domain: SituationDomain.hybrid,
              tier: ActionTier.watch,
              firstAt: t0,
              updatedAt: t0,
              evidence: const [],
              outlook: SituationOutlook(
                forecastId: 'sit:baltic_cable',
                question: '¿Otro corte?',
                p: p,
                low: 0.1,
                high: 0.5,
                baseRate: 0.257,
                horizon: const Duration(days: 90),
              ),
            ),
        ],
      );
      await r.send(board(0.3, ['a', 'b']));
      await r.send(board(0.5, ['a']), at: day(1));
      final f = r.book.all.where((f) => f.emitter == 'situation').single;
      expect(f.history.single.p, 0.3);
      expect(f.baseRate, 0.257);
      expect(r.book.latestOf('sit:baltic_cable'), isNotNull);
      await r.host.stopAll();
    });

    test('las hipótesis de país entran sin número hasta que se lo ganan', () async {
      final r = Rig();
      await r.start();
      CountryCall call(int i, ForecastOutcome o) => CountryCall(
        country: 'IR',
        countryName: 'Irán',
        hypothesis: 'escalation',
        title: 'Escalada',
        likelihood: Likelihood.likely,
        at: day(-i * 31),
        due: day(-i * 31 + 30),
        startKinds: const {},
        outcome: o,
      );
      PersonalState state(List<CountryCall> c) => PersonalState(source: 'osint', at: t0, profile: const PersonalProfile(), forecasts: c);
      await r.send(state([call(0, ForecastOutcome.open)]));
      expect((r.book.all.single.calibrated, r.book.all.single.word), (false, 'Probable'));
      await r.send(state([call(0, ForecastOutcome.happened)]));
      expect(r.book.all.single.outcome, isTrue);
      expect(r.book.scored, isEmpty, reason: 'sin calibrar no da nota');

      final past = [for (var i = 1; i <= 20; i++) call(i, i.isEven ? ForecastOutcome.happened : ForecastOutcome.didNot)];
      final r2 = Rig();
      await r2.start();
      await r2.send(state([call(0, ForecastOutcome.open), ...past]));
      final open = r2.book.open.single;
      expect(open.p, closeTo(10.5 / 21, 1e-9));
      expect(r2.book.resolved, hasLength(20), reason: 'lo guardado antes no se pierde');
      expect(r2.book.scored, isEmpty, reason: 'ni se le pone número después de saber qué pasó');
      await r.host.stopAll();
      await r2.host.stopAll();
    });

    test('VIEWS: pocos, y anulados si nadie los comprueba', () async {
      final r = Rig();
      await r.start();
      await r.send(
        WarningBoard(
          source: 'osint',
          at: t0,
          countries: [
            for (final (i, c) in ['UA', 'SD', 'ML', 'SY', 'YE', 'IQ', 'BE'].indexed)
              WarningCountry(
                code: c,
                name: c,
                views: ViewsForecast(probability: c == 'BE' ? 0.001 : 0.9 - i / 10, fatalities: 1, year: 2027, month: 1),
              ),
          ],
        ),
      );
      expect(r.book.all, hasLength(5));
      await r.send(world(day(60)), at: day(60));
      expect(r.book.voided.where((f) => f.emitter == 'views'), hasLength(5));
      await r.host.stopAll();
    });

    test('tras reiniciar sigue todo, y lo pendiente se resuelve', () async {
      final store = MemoryStore();
      final a = Rig(store: store);
      await a.start();
      for (var d = 0; d <= 6; d++) {
        await a.send(world(day(d)), at: day(d));
      }
      final before = {for (final f in a.book.all) f.id};
      await a.host.stopAll();
      final b = Rig(store: store, now: day(7));
      await b.start();
      expect({for (final f in b.book.all) f.id}, before);
      await b.send(world(day(7)), at: day(7));
      await b.send(world(day(8.5)), at: day(8.5));
      expect(b.book.resolved.where((f) => f.refClass == 'quake7'), hasLength(1), reason: 'los días vistos antes también cuentan');
      await b.host.stopAll();
    });

    test('si el almacén falla al leer, no se escribe encima del historial', () async {
      final store = BrokenStore();
      await store.inner.write(ForecastModule.storeKey, jsonEncode((BookLogic()..register(reg('viejo', outcome: true))).toJson()));
      final r = Rig(store: store);
      await r.start();
      await r.send(reg('nuevo'));
      expect(store.writes, 0);
      await r.host.stopAll();
      expect(await store.inner.read(ForecastModule.storeKey), contains('viejo'));
    });

    test('la persona resuelve lo que la app no puede', () async {
      final r = Rig();
      await r.start();
      await r.send(reg('m', rule: const ResolutionRule(kind: ResolutionKind.manual)));
      await r.send(ResolveForecast(source: 'ui', at: t0, id: 'm', happened: true));
      expect(r.book.resolved.single.evidence, 'Lo dijiste tú.');
      await r.host.stopAll();
    });
  });

  test('magnitud: USGS y GDACS', () {
    expect(Resolver.magnitude(quake('7,1', t0)), 7.1);
    final g = WorldItem(
      id: 'gdacs:EQ:1',
      feed: 'gdacs',
      hazard: WorldHazard.earthquake,
      level: WorldLevel.high,
      title: 'Terremoto · Indonesia',
      detail: 'Magnitude 7.4M, Depth:10km',
      at: t0,
    );
    expect(Resolver.magnitude(g), 7.4);
  });
}
