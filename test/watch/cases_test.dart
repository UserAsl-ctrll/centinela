import 'dart:io';

import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/watch.dart';
import 'package:centinela/core/watch_cases.dart';
import 'package:centinela/modules/watch/cases/cases_part.dart';
import 'package:centinela/modules/watch/cases/extract.dart';
import 'package:centinela/modules/watch/part.dart';
import 'package:centinela/modules/watch/store.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 20, 12);

const gru = 'prva-iskra:h:gru';
const west = 'prva-iskra:h:occidente';
const accident = 'prva-iskra:h:accidente';

IntelClaim claim(
  String id, {
  Set<String> supports = const {},
  Set<String> contradicts = const {},
  EvidenceType evidence = EvidenceType.none,
  Reliability reliability = Reliability.b,
  Credibility credibility = Credibility.possible,
  ClaimStatus status = ClaimStatus.unverified,
  String? origin,
  Bloc bloc = Bloc.intl,
}) => IntelClaim(
  id: id,
  caseId: 'c',
  text: id,
  claimant: id,
  claimantBloc: bloc,
  at: now,
  sourceId: 's',
  evidence: evidence,
  reliability: reliability,
  credibility: credibility,
  status: status,
  supports: supports,
  contradicts: contradicts,
  origin: origin ?? id,
);

const ha = Hypothesis(id: 'a', caseId: 'c', label: 'A', actor: 'RU');
const hb = Hypothesis(id: 'b', caseId: 'c', label: 'B');

class Harness {
  Harness() {
    board = Blackboard(bus);
  }
  final bus = EventBus();
  late final Blackboard board;
  final store = WatchStore();
  final published = <AppEvent>[];
  final alerts = <IntelAlert>[];
  final part = CasesPart(load: (p) => File(p).readAsString());

  Future<void> run({List<Observation> fresh = const [], DateTime? at}) => part.analyze(
    WatchRun(
      now: at ?? now,
      store: store,
      home: 'BE',
      board: board,
      publish: published.add,
      alert: alerts.add,
      fresh: fresh,
    ),
  );

  T last<T>() => published.whereType<T>().last;
}

void main() {
  group('ACH', () {
    test('gana la de menos inconsistencias, no la de más apoyos; un origen cuenta una vez', () {
      final m = Ach.matrix(
        [ha, hb],
        [
          claim('a1', supports: {'a'}),
          claim('a2', supports: {'a'}),
          claim('a3', supports: {'a'}),
          claim('x1', contradicts: {'a'}, origin: 'nyt'),
          claim('x2', contradicts: {'a'}, origin: 'nyt'),
          claim('b1', supports: {'b'}),
        ],
      );
      expect(m.support['a']! > m.support['b']!, isTrue);
      expect(m.leader!.id, 'b', reason: 'A tiene inconsistencias, B ninguna');
      final one = claim('x1', contradicts: {'a'});
      expect(m.inconsistency['a'], closeTo(CaseMath.weight(one), 1e-9), reason: 'dos citas del mismo artículo = una');
      expect(m.rows.first.cells['a'], AchCell.consistent);
      expect(m.rows[3].cells['a'], AchCell.inconsistent);
      expect(m.rows[3].cells['b'], AchCell.neutral);
    });

    test('la negación de la parte señalada pesa un cuarto', () {
      final denial = claim('d', contradicts: {'a'}, bloc: Bloc.russia);
      final other = claim('o', contradicts: {'a'}, bloc: Bloc.euNato);
      expect(CaseMath.diagnosticity(denial, ha), 0.25);
      expect(CaseMath.diagnosticity(other, ha), 1);
    });
  });

  group('ICD 203 y Admiralty', () {
    test('con solo móvil y declaraciones nada pasa de «tan probable como no»', () {
      final a = Ach.assess(
        [ha, hb],
        [
          for (var i = 0; i < 6; i++)
            claim('m$i', supports: {'a'}, evidence: EvidenceType.motive, credibility: Credibility.confirmed),
        ],
      );
      final pa = a.firstWhere((x) => x.hypothesisId == 'a');
      expect(pa.probability, lessThanOrEqualTo(0.5));
      expect(pa.band, IcdBand.evenChance);
      expect(pa.confidence, Confidence.low);
      expect(pa.rationale, contains('no puede pasar'));
    });

    test('con prueba técnica confirmada por varias fuentes sube y gana confianza', () {
      final a = Ach.assess(
        [ha, hb],
        [
          claim('t1', supports: {'a'}, evidence: EvidenceType.technical, status: ClaimStatus.official, reliability: Reliability.a),
          claim('t2', supports: {'a'}, evidence: EvidenceType.technical),
          claim('t3', supports: {'a'}, evidence: EvidenceType.judicial),
          claim('n', contradicts: {'b'}),
        ],
      );
      final pa = a.firstWhere((x) => x.hypothesisId == 'a');
      expect(pa.probability, greaterThan(0.8));
      expect(pa.band.index, greaterThanOrEqualTo(IcdBand.veryLikely.index));
      expect(pa.confidence, Confidence.high);
    });

    test('la credibilidad sube con corroboración independiente y cae al desmentirse', () {
      final eff = CaseMath.effective([
        claim('c', supports: {'a'}, credibility: Credibility.unknown),
        claim('t1', supports: {'a'}, evidence: EvidenceType.technical),
        claim('t2', supports: {'a'}, evidence: EvidenceType.pattern),
        claim('t3', supports: {'a'}, evidence: EvidenceType.pattern, origin: 't2'),
        claim('d', supports: {'a'}, status: ClaimStatus.denied),
        claim('o', status: ClaimStatus.official, credibility: Credibility.unknown),
      ]);
      final c = eff.firstWhere((x) => x.id == 'c');
      expect(c.credibility, Credibility.probable, reason: 'dos orígenes independientes');
      expect(c.status, ClaimStatus.corroborated);
      expect(c.code, 'B2');
      expect(eff.firstWhere((x) => x.id == 'd').credibility, Credibility.improbable);
      expect(eff.firstWhere((x) => x.id == 'o').credibility, Credibility.confirmed);
    });
  });

  group('Prva Iskra (caso semilla)', () {
    test('carga y evalúa como el análisis: sabotaje ruso tan probable como no, confianza baja; falsa bandera, improbable', () async {
      final h = Harness();
      await h.run();
      final board = h.last<CasesBoard>();
      final v = board.cases.firstWhere((c) => c.data.id == 'case:prva-iskra');
      expect(v.data.claims.length, greaterThanOrEqualTo(15));
      expect(v.leaderId, gru);
      expect(v.ach.leader!.id, gru, reason: 'también la de menos inconsistencias');
      final g = v.assessmentOf(gru)!;
      expect(g.band, IcdBand.evenChance);
      expect(g.confidence, Confidence.low);
      expect(v.assessmentOf(west)!.band, IcdBand.unlikely);
      expect(v.assessmentOf(accident)!.band, IcdBand.unlikely, reason: 'no descartado');
      expect(v.missing, contains('No hay pruebas técnicas ni judiciales'));
      expect(v.devil, contains('Contra «Sabotaje de un actor estatal ruso (GRU)»'));
      expect(v.data.interests.join(' '), contains('nunca para confirmarlas'));
      // Las negaciones rusas de la hipótesis rusa pesan poco.
      final denial = v.data.claims.firstWhere((c) => c.id.endsWith('zajarova-1218'));
      expect(CaseMath.diagnosticity(denial, v.data.hypotheses.firstWhere((x) => x.id == gru)), 0.25);

      final actors = h.last<ActorBook>();
      expect(actors.cards, hasLength(30));
      expect(actors.of('BE')!.wants.join(' '), contains('Euroclear'));
      expect(actors.cards.every((a) => a.sources.isNotEmpty && a.wants.isNotEmpty && a.fears.isNotEmpty), isTrue);

      final brief = h.last<BriefContribution>();
      expect(brief.part, 'cases');
      final topic = brief.items.firstWhere((i) => i.section == BriefSection.topic);
      expect(topic.text, contains('tan probable como no'));
      expect(topic.confidence, Confidence.low);
      expect(brief.items.where((i) => i.section == BriefSection.scenarios), hasLength(3));
      expect(brief.items.any((i) => i.section == BriefSection.changes), isTrue, reason: 'afirmación del 20-12');

      final q = h.last<QualityBoard>();
      expect(q.open, 3, reason: 'un pronóstico por hipótesis');
      expect(q.forecasts.first.criterion, contains('confirmada oficialmente'));
    });

    test('si una afirmación se retracta, sale una rectificación y se recalcula', () async {
      final h = Harness();
      await h.run();
      final before = h.last<CasesBoard>().cases.first.assessmentOf(gru)!.probability;
      h.part.setStatus('case:prva-iskra:nyt', ClaimStatus.retracted);
      await h.run(at: now.add(const Duration(hours: 1)));
      final fix = h.alerts.where((a) => a.priority == IntelPriority.correction).single;
      expect(fix.key, 'fix:case:prva-iskra:nyt');
      expect(fix.what, contains('retractada'));
      final after = h.last<CasesBoard>().cases.first.assessmentOf(gru)!.probability;
      expect(after, lessThan(before));
      // Persistido: otra instancia sabe que ya se avisó.
      final h2 = Harness()..store.setPart('cases', h.store.part('cases'));
      await h2.run(at: now.add(const Duration(hours: 2)));
      expect(h2.alerts.where((a) => a.priority == IntelPriority.correction), isEmpty);
    });

    test('una confirmación oficial resuelve los pronósticos', () async {
      final h = Harness();
      await h.run();
      h.part.setStatus('case:prva-iskra:director', ClaimStatus.official);
      await h.run(at: now.add(const Duration(days: 1)));
      final q = h.last<QualityBoard>();
      final acc = q.forecasts.firstWhere((f) => f.hypothesisId == accident);
      expect(acc.outcome, isTrue);
      expect(q.forecasts.firstWhere((f) => f.hypothesisId == gru).outcome, isFalse);
      expect(q.resolvedCount, 3);
      expect(q.brier, isNotNull);
    });
  });

  group('casos detectados por el vigía', () {
    Observation obs(String id, String title, {Set<String> countries = const {'PL'}, String? url}) => Observation(
      id: id,
      sourceId: 'mod-pl',
      at: now,
      title: title,
      dimension: Dimension.eastFlank,
      countries: countries,
      url: url ?? 'https://example.org/$id',
    );

    test('acusación y negación crean un caso con hipótesis, accidente incluido', () async {
      final h = Harness();
      h.bus.publish(
        SourceHealthReport(
          source: 'watch',
          at: now,
          sources: const [
            IntelSource(id: 'mod-pl', name: 'Ministerio de Defensa de Polonia', bloc: Bloc.euNato, kind: WatchSourceKind.official, reliability: Reliability.b, url: 'https://www.gov.pl'),
          ],
          health: const {},
        ),
      );
      await pumpEventQueue();
      await h.run(
        fresh: [
          obs('o1', 'Poland accuses Russia of sabotage after explosion at arms depot'),
          obs('o2', 'Kremlin denies involvement in Polish arms depot explosion'),
          obs('o3', 'Weather in Warsaw is mild'),
        ],
      );
      final v = h.last<CasesBoard>().cases.firstWhere((c) => c.auto);
      expect(v.data.hypotheses.map((x) => x.actor), containsAll(['RU', null]));
      expect(v.data.hypotheses.any((x) => x.label.contains('Accidente')), isTrue);
      final ru = v.data.hypotheses.firstWhere((x) => x.actor == 'RU');
      final acc = v.data.claims.firstWhere((c) => c.supports.contains(ru.id));
      expect(acc.claimant, 'Polonia');
      expect(acc.reliability, Reliability.b);
      final den = v.data.claims.firstWhere((c) => c.contradicts.contains(ru.id) && c.supports.isEmpty);
      expect(den.claimant, 'Rusia');
      expect(den.claimantBloc, Bloc.russia);
      expect(v.data.eventIds, containsAll(['o1', 'o2']));
    });

    test('sin país, lo dice el titular; sucesos de sitios distintos no comparten caso', () async {
      final h = Harness();
      await h.run(
        fresh: [
          obs('d1', 'Trump accuses Cuba of preparing drone attack on the United States', countries: const {}),
          obs('d2', 'Russia accuses Ukraine of drone attack during truce', countries: const {}),
          obs('d3', 'Company blamed for drone show accident', countries: const {}),
        ],
      );
      final auto = h.last<CasesBoard>().cases.where((c) => c.auto).toList();
      expect(auto, hasLength(2));
      expect({for (final c in auto) c.data.countries.contains('CU')}, {true, false});
      expect(auto.expand((c) => c.data.eventIds), isNot(contains('d3')));
    });

    test('el origen real cuenta para la independencia', () {
      final o = Observation(
        id: 'x',
        sourceId: 's',
        at: now,
        title: 'US officials blame GRU, according to the New York Times',
        dimension: Dimension.world,
        url: 'https://another.example/x',
      );
      expect(CaseRules.originOf(o), 'nyt');
      expect(CaseRules.evidenceOf('Police arrested two suspects'), EvidenceType.judicial);
      expect(CaseRules.evidenceOf('Video shows a drone'), EvidenceType.unauthenticatedMedia);
      expect(CaseRules.actorsIn('Москва отрицает').map((a) => a.actor.code), ['RU']);
      expect(CaseRules.deny.hasMatch('Москва отрицает причастность'), isTrue);
    });

    test('las observaciones de un caso semilla se le añaden', () async {
      final h = Harness();
      await h.run(
        fresh: [
          Observation(
            id: 'n',
            sourceId: 's',
            at: now,
            title: 'Serbia accuses Ukraine over Prva Iskra explosion',
            dimension: Dimension.world,
            countries: const {'RS'},
          ),
        ],
      );
      final v = h.last<CasesBoard>().cases.firstWhere((c) => c.data.id == 'case:prva-iskra');
      expect(v.data.claims.any((c) => c.supports.contains(west) && c.text.contains('Serbia accuses')), isTrue);
    });
  });

  group('pronósticos', () {
    Forecast f(String id, double p, bool o, {String k = 'x'}) => Forecast(
      id: id,
      question: id,
      criterion: '',
      refClass: k,
      createdAt: now,
      resolveBy: now,
      history: [(at: now, p: p)],
      outcome: o,
    );

    test('Brier, mejora sobre la tasa base, logarítmica y calibración', () {
      final outcomes = [true, false, false, false, false, false, false, false, false, true];
      final good = [for (final (i, o) in outcomes.indexed) f('g$i', o ? 0.9 : 0.1, o)];
      final lazy = [for (final (i, o) in outcomes.indexed) f('l$i', 0.5, o)];
      expect(Scoring.brier(good), closeTo(0.01, 1e-9));
      expect(Scoring.brier(lazy), closeTo(0.25, 1e-9));
      expect(Scoring.brierSkill(good)!, greaterThan(0.5));
      expect(Scoring.brierSkill(lazy)!, lessThan(0), reason: 'decir 50 % no mejora a la tasa base (20 %)');
      expect(Scoring.logScore(good)!, closeTo(-0.10536, 1e-4));
      final cal = Scoring.calibration(good);
      expect(cal[1].n, 8);
      expect(cal[1].enough, isTrue);
      expect(cal[9].n, 2);
      expect(cal[9].enough, isFalse);
      final voided = Forecast(id: 'v', question: '', criterion: '', refClass: 'x', createdAt: now, resolveBy: now, history: const [], voided: true);
      expect(Scoring.scorable([...good, voided]), hasLength(10));
    });

    test('otras partes registran y resuelven pronósticos por el bus', () async {
      final h = Harness();
      h.bus.publish(
        RegisterForecast(
          source: 'east',
          at: now,
          id: 'east:gps',
          question: '¿Seguirá la interferencia GPS por encima del percentil 95?',
          criterion: 'Celdas con interferencia > p95 de 90 días el 27-12',
          refClass: 'flanco-este',
          probability: 0.3,
          resolveBy: now.add(const Duration(days: 7)),
        ),
      );
      await pumpEventQueue();
      await h.run();
      expect(h.last<QualityBoard>().forecasts.any((x) => x.id == 'east:gps'), isTrue);
      h.bus.publish(
        RegisterForecast(
          source: 'east',
          at: now.add(const Duration(days: 7)),
          id: 'east:gps',
          question: '',
          criterion: '',
          refClass: 'flanco-este',
          probability: 0.3,
          resolveBy: now.add(const Duration(days: 7)),
          outcome: false,
        ),
      );
      await pumpEventQueue();
      await h.run(at: now.add(const Duration(days: 7, minutes: 1)));
      final g = h.last<QualityBoard>().forecasts.firstWhere((x) => x.id == 'east:gps');
      expect(g.outcome, isFalse);
      expect(g.question, contains('GPS'), reason: 'se conserva el original');
    });

    test('se guarda y se recupera', () {
      final x = f('a', 0.3, true);
      final back = Forecast.fromJson(x.toJson())!;
      expect(back.p, 0.3);
      expect(back.outcome, isTrue);
      expect(back.refClass, 'x');
    });
  });
}
