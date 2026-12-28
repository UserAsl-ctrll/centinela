import 'dart:convert';
import 'dart:io';

import 'package:centinela/core/advice.dart';
import 'package:centinela/core/base_rates.dart';
import 'package:centinela/core/brain.dart';
import 'package:centinela/core/forecast.dart';
import 'package:centinela/core/key_value_store.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/personal.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/core/threats.dart';
import 'package:centinela/core/warning.dart';
import 'package:centinela/modules/forecast/forecast_module.dart';
import 'package:centinela/modules/threats/threats_module.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 24, 12);

SituationEvidence ev(String origin, {EvidenceKind kind = EvidenceKind.press, String title = 'x'}) =>
    SituationEvidence(id: '$origin:$title', kind: kind, origin: origin, title: title, at: now, url: 'https://example.org/$origin');

Situation sit(
  String title, {
  SituationDomain domain = SituationDomain.energy,
  ActionTier tier = ActionTier.watch,
  int reach = 2,
  int trend = 0,
  Set<String> places = const {'BE'},
  List<SituationEvidence>? evidence,
}) => Situation(
  id: 'sit:$title',
  title: title,
  domain: domain,
  tier: tier,
  reach: reach,
  trend: trend,
  places: places,
  firstAt: now,
  updatedAt: now,
  evidence: evidence ?? [ev('a')],
);

ThreatInputs inputs({List<Situation> on = const [], List<Situation> weak = const [], DateTime? at, WarningBoard? warning, PersonalProfile profile = const PersonalProfile(), CoverageBoard? coverage}) =>
    ThreatInputs(
      now: at ?? now,
      board: SituationBoard(source: 't', at: at ?? now, situations: on, weak: weak),
      warning: warning,
      profile: profile,
      coverage: coverage,
    );

ThreatProposal proposal(String title, {String id = 'p1', List<SituationEvidence>? evidence, String quote = 'La red aguanta mal una ola de frío.', DateTime? at}) =>
    ThreatProposal(
      source: 'ai',
      at: at ?? now,
      id: id,
      title: title,
      domain: SituationDomain.energy,
      weakness: 'Falta margen en invierno.',
      quote: quote,
      evidence: evidence ?? [ev('operador')],
      countries: const {'BE'},
      byAi: true,
    );

void main() {
  setUpAll(() {
    AdviceBook.use(File(AdviceBook.asset).readAsStringSync());
    Weaknesses.use(File(Weaknesses.asset).readAsStringSync());
    BaseRates.use(File(BaseRates.asset).readAsStringSync());
  });
  setUp(() => AdviceBook.done = const {});

  group('el registro de puntos débiles', () {
    test('cada uno tiene fuente, fecha, algo que lo despierta y algo que aconsejar', () {
      expect(Weaknesses.all.length, inInclusiveRange(40, 60));
      expect({for (final w in Weaknesses.all) w.id}.length, Weaknesses.all.length);
      for (final w in Weaknesses.all) {
        expect(w.source.url, startsWith('https://'), reason: w.id);
        expect(w.published, matches(RegExp(r'^\d{4}-\d{2}$')), reason: w.id);
        expect(w.wakes, isNotEmpty, reason: w.id);
        expect(w.topics, isNotEmpty, reason: w.id);
        expect(w.title.length, lessThan(100), reason: w.id);
        if (w.rate != null) expect(BaseRates.byId(w.rate!), isNotNull, reason: '${w.id}: ${w.rate}');
        expect(AdviceBook.cards.any((c) => c.topics.any(w.topics.contains)), isTrue, reason: w.id);
      }
    });

    test('leídas y vistas en resultados se distinguen', () {
      expect(Weaknesses.all.where((w) => w.source.read), isNotEmpty);
      expect(Weaknesses.all.where((w) => !w.source.read), isNotEmpty);
    });
  });

  group('horizonte', () {
    test('sin nada en marcha todo está en el horizonte, y sin tasa base no hay número', () {
      final b = ThreatEngine().build(inputs());
      expect(b.length, Weaknesses.all.length);
      expect(b.every((t) => t.stage == ThreatStage.horizon), isTrue);
      final none = b.firstWhere((t) => t.id == 'horizonte:medicinas');
      expect(none.outlook, isNull);
      expect(none.noOutlook, contains('No hay una cifra honesta'));
      final cable = b.firstWhere((t) => t.id == 'horizonte:cables_mar');
      expect(cable.outlook!.forecastId, 'amenaza:baltic_cable');
      expect(cable.outlook!.basis, contains('sin ajustar'));
    });

    test('una señal lo despierta, sigue despierto dos días y se vuelve a dormir', () {
      final e = ThreatEngine();
      e.build(inputs());
      Threat gas(List<Threat> b) => b.firstWhere((t) => t.id == 'horizonte:medicinas');
      final weak = sit('Faltan medicamentos en farmacias belgas', domain: SituationDomain.health);
      final up = gas(e.build(inputs(weak: [weak])));
      expect(up.stage, ThreatStage.building);
      expect(up.why.first, contains('Faltan medicamentos'));
      expect(up.confidence, Confidence.low, reason: 'un solo origen');
      expect(up.firstAt, now);
      expect(gas(e.build(inputs(at: now.add(const Duration(days: 1))))).stage, ThreatStage.building);
      expect(gas(e.build(inputs(at: now.add(const Duration(days: 3))))).stage, ThreatStage.horizon);
    });

    test('un tablero de país también despierta', () {
      WarningCountry tw(int n) => WarningCountry(
        code: 'TW',
        name: 'Taiwán',
        indicators: [
          for (final d in WarningDim.values.take(n)) WarningIndicator(dim: d, label: d.label, strong: true),
        ],
      );
      Threat t(WarningCountry c) => ThreatEngine()
          .build(inputs(warning: WarningBoard(source: 't', at: now, countries: [c])))
          .firstWhere((t) => t.id == 'horizonte:taiwan');
      expect(t(tw(0)).stage, ThreatStage.horizon);
      expect(t(tw(8)).stage, ThreatStage.building);
    });
  });

  group('situaciones', () {
    test('la que va a más entra tomando forma; la confirmada, ya está pasando; la quieta no es amenaza', () {
      final b = ThreatEngine().build(
        inputs(
          on: [
            sit('Falla la fibra en Gante', domain: SituationDomain.political),
            sit('Apagón en Namur', tier: ActionTier.act, evidence: [ev('elia', kind: EvidenceKind.official)]),
            sit('Protestas en aumento', domain: SituationDomain.social, trend: 1, evidence: [ev('a'), ev('b'), ev('c')]),
          ],
        ),
      );
      Threat? of(String s) => b.where((t) => t.id == 'amenaza:sit:$s').firstOrNull;
      expect(of('Falla la fibra en Gante'), isNull);
      expect(of('Apagón en Namur')!.stage, ThreatStage.active);
      expect(of('Apagón en Namur')!.weakness, isNotEmpty, reason: 'toca un punto débil conocido');
      expect(of('Apagón en Namur')!.advice, isNotEmpty);
      expect(of('Protestas en aumento')!.stage, ThreatStage.building);
      expect(b.first.id, 'amenaza:sit:Apagón en Namur', reason: 'grave, aquí y pasando ya');
    });

    test('unas elecciones no son una amenaza militar; un ataque con misiles, sí', () {
      Situation board(String title) => Situation(
        id: 'sit:balcanes:1',
        title: 'Balcanes occidentales',
        domain: SituationDomain.military,
        tier: ActionTier.watch,
        reach: 1,
        trend: 1,
        places: const {'RS'},
        firstAt: now,
        updatedAt: now,
        evidence: [ev('a'), ev('b'), ev('c')],
        events: [
          SituationEvent(title: title, at: now, evidence: const ['a:x'], origins: 3),
        ],
      );
      List<Threat> of(String t) => [for (final x in ThreatEngine().build(inputs(on: [board(t)]))) if (x.situationId != null) x];
      expect(of('Serbia vota en las elecciones presidenciales'), isEmpty);
      expect(of('Missile strike hits army base in Kosovo'), hasLength(1));
    });

    test('gravedad y probabilidad van por separado', () {
      final far = sit('Guerra lejana', domain: SituationDomain.military, reach: 0, tier: ActionTier.act, places: const {'SD'});
      final near = sit('Guerra aquí', domain: SituationDomain.military, tier: ActionTier.act);
      expect(ThreatEngine.severityOf(far), lessThan(ThreatEngine.severityOf(near)));
      final t = ThreatEngine().build(inputs(on: [near])).firstWhere((t) => t.situationId == near.id);
      expect(t.severity, 3);
      expect(t.outlook, isNull);
      expect(t.noOutlook, contains('cifra honesta'));
    });

    test('lo que depende de tu casa pesa más', () {
      final t = ThreatEngine().build(inputs()).firstWhere((t) => t.id == 'horizonte:medicinas');
      expect(
        ThreatEngine.weigh(t, const PersonalProfile(deps: {Dependency.medication})),
        greaterThan(ThreatEngine.weigh(t, const PersonalProfile())),
      );
    });
  });

  group('lo que propone la inteligencia', () {
    test('sin cita o sin enlace no entra', () {
      final e = ThreatEngine();
      expect(e.propose(proposal('Riesgo de cortes en la red de Flandes', quote: '')), isFalse);
      expect(
        e.propose(proposal('Riesgo de cortes en la red de Flandes', evidence: [SituationEvidence(id: 'x', kind: EvidenceKind.press, origin: 'x', title: 'x', at: now)])),
        isFalse,
      );
      expect(e.proposals, 0);
    });

    test('entra sin confirmar; con un segundo origen sube; y caduca', () {
      final e = ThreatEngine();
      expect(e.propose(proposal('Posible falta de margen en subestaciones de Flandes')), isTrue);
      Threat of(List<Threat> b) => b.firstWhere((t) => t.id.startsWith('ia:'));
      final one = of(e.build(inputs()));
      expect(one.unconfirmed, isTrue);
      expect(one.stage, ThreatStage.horizon);
      expect(one.why.join(' '), contains('Sin confirmar'));
      expect(one.reach, 2);
      expect(one.advice.every((a) => a.urgency == AdviceUrgency.calm), isTrue);
      // El mismo origen otra vez no confirma nada; otro distinto, sí.
      e.propose(proposal('Posible falta de margen en subestaciones de Flandes', id: 'p2'));
      expect(of(e.build(inputs())).unconfirmed, isTrue);
      e.propose(proposal('Falta de margen en las subestaciones de Flandes', id: 'p3', evidence: [ev('regulador', kind: EvidenceKind.official)]));
      final two = of(e.build(inputs()));
      expect(e.proposals, 1, reason: 'es la misma idea');
      expect(two.unconfirmed, isFalse);
      expect(two.stage, ThreatStage.building);
      final later = e.build(inputs(at: now.add(const Duration(days: 11))));
      expect(later.where((t) => t.id.startsWith('ia:')), isEmpty);
    });
  });

  group('¿acaba pasando?', () {
    ThreatInputs day(int d, {List<Situation> on = const []}) => inputs(at: now.add(Duration(days: d)), on: on);

    test('abre una comprobación por punto débil, sin número y sin repetir', () {
      final e = ThreatEngine();
      final out = e.measure(e.build(inputs()), inputs());
      expect(out.length, Weaknesses.all.length);
      expect(out.every((f) => f.probability == null && f.word == 'En el horizonte'), isTrue);
      expect(e.measure(e.build(day(1)), day(1)), isEmpty);
    });

    test('si pasa y está confirmado, acierta', () {
      final e = ThreatEngine();
      e.measure(e.build(inputs()), inputs());
      final i = day(5, on: [sit('Apagón en toda Bélgica', tier: ActionTier.act, evidence: [ev('elia', kind: EvidenceKind.official)])]);
      final out = e.measure(e.build(i), i);
      expect(out.where((f) => f.outcome == true).map((f) => f.id), contains(startsWith('horizonte:horizonte:red_2028@')));
    });

    test('al vencer: «no pasó» solo si se estuvo mirando; si no, se anula', () {
      List<RegisterForecast> run({required bool watching}) {
        final e = ThreatEngine();
        e.measure(e.build(inputs()), inputs());
        for (var d = 1; watching && d <= 90; d++) {
          e.measure(e.build(day(d)), day(d));
        }
        return [for (final f in e.measure(e.build(day(91)), day(91))) if (f.outcome != null || f.voided) f];
      }

      final seen = run(watching: true);
      expect(seen, isNotEmpty);
      expect(seen.every((f) => f.outcome == false && !f.voided), isTrue);
      final blind = run(watching: false);
      expect(blind.every((f) => f.voided && f.outcome == null), isTrue);
    });

    test('la memoria va y vuelve', () {
      final e = ThreatEngine()..propose(proposal('Posible falta de margen en subestaciones de Flandes'));
      e.measure(e.build(inputs()), inputs());
      final saved = jsonEncode(e.toJson());
      final back = ThreatEngine()..load(jsonDecode(saved));
      expect(jsonEncode(back.toJson()), saved);
      expect(back.measure(back.build(day(1)), day(1)), isEmpty, reason: 'no abre otra vez lo mismo');
      ThreatEngine().load('basura');
    });
  });

  group('módulo', () {
    test('publica el tablero, apunta los pronósticos y recuerda lo hecho', () async {
      final store = MemoryStore();
      Future<String> read(String p) async => File(p).readAsStringSync();
      final m = ThreatsModule(store: store, readAsset: read, autoStart: false);
      final f = ForecastModule(store: MemoryStore(), readAsset: read);
      final host = ModuleHost(modules: [f, m], clock: () => now);
      await host.startAll();
      host.bus.publish(PersonalState(source: 't', at: now, profile: const PersonalProfile(deps: {Dependency.medication})));
      host.bus.publish(proposal('Posible falta de margen en subestaciones de Flandes'));
      await pumpEventQueue();
      final b = (await m.evaluate())!;
      await pumpEventQueue();
      expect(host.blackboard.latest<ThreatBoard>()!.threats.length, b.threats.length);
      expect(b.threats.any((t) => t.unconfirmed), isTrue);
      final book = host.blackboard.latest<ForecastBook>()!;
      expect(book.open.where((x) => x.id.startsWith('horizonte:')), isNotEmpty);
      final rate = book.open.where((x) => x.id.startsWith('amenaza:baltic_cable@')).single;
      expect(rate.calibrated, isTrue);
      expect(rate.p, closeTo(rate.baseRate!, 1e-9));

      // «Hecho» desde cualquier pantalla: se guarda y deja de salir.
      final advice = b.threats.firstWhere((t) => t.id == 'horizonte:medicinas').advice.first;
      host.bus.publish(AdviceMark(source: 'ui', at: now, adviceId: advice.id));
      await pumpEventQueue();
      await m.idle;
      final after = (await m.evaluate())!;
      expect(after.threats.expand((t) => t.advice).where((a) => a.id == advice.id), isEmpty);
      expect(store.data[AdviceBook.doneKey], contains(advice.id));
      await host.dispose();
      expect(store.data[ThreatsModule.storeKey], isNotNull);
    });

    test('con los ficheros rotos sigue dando las situaciones', () async {
      final kept = Weaknesses.all;
      expect(kept, isNotEmpty);
      final m = ThreatsModule(readAsset: (_) async => throw StateError('no está'), autoStart: false);
      final host = ModuleHost(modules: [m], clock: () => now);
      await host.startAll();
      host.bus.publish(SituationBoard(source: 't', at: now, situations: [sit('Apagón en Namur', tier: ActionTier.act)]));
      await pumpEventQueue();
      final b = await m.evaluate();
      expect(b!.threats.any((t) => t.situationId == 'sit:Apagón en Namur'), isTrue);
      await host.dispose();
    });
  });
}
