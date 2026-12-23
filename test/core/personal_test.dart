import 'package:centinela/core/events.dart';
import 'package:centinela/core/family_plan.dart';
import 'package:centinela/core/personal.dart';
import 'package:centinela/core/track_record.dart';
import 'package:centinela/modules/osint/delta.dart';
import 'package:centinela/modules/osint/engine/impact.dart';
import 'package:centinela/modules/osint/osint_module.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 19, 12);

WorldHypothesisSet set(String country, Set<SignalKind> kinds, {String hyp = 'escalation', Likelihood l = Likelihood.likely}) =>
    WorldHypothesisSet(
      country: country,
      countryName: country,
      signals: kinds,
      hypotheses: [WorldHypothesis(id: hyp, title: 'Escalada', mechanism: '', likelihood: l)],
    );

void main() {
  group('perfil personal', () {
    const p = PersonalProfile(
      domains: {ImpactDomain.health},
      countries: {'ES'},
      deps: {Dependency.medication, Dependency.remoteWork, Dependency.cardPayments, Dependency.electricHeating},
      onlyMine: true,
    );

    test('se guarda y se lee igual', () {
      final q = PersonalProfile.fromJson(p.toJson());
      expect(q.domains, p.domains);
      expect(q.countries, p.countries);
      expect(q.deps, p.deps);
      expect(q.onlyMine, isTrue);
      expect(PersonalProfile.fromJson('basura').isEmpty, isTrue);
    });

    test('pesa más lo que vigilas y de lo que dependes, como mucho el doble', () {
      expect(p.factor(ImpactDomain.health), 2.0, reason: '1,25 × 1,6 = 2, el tope');
      expect(p.factor(ImpactDomain.laws), 1.0);
      expect(p.factor(ImpactDomain.infrastructure), closeTo(1.5 * 1.3, 1e-9));
      expect(p.because(ImpactDomain.health), ['Lo vigilas', 'Alguien en casa toma medicación a diario']);
      expect(p.caresAbout, containsAll([ImpactDomain.health, ImpactDomain.infrastructure, ImpactDomain.energy]));
    });

    test('gemelo: la luz es el punto más débil, con las caídas en cadena', () {
      final w = p.weakPoints();
      expect(w.first.service, LifeService.power);
      expect(w.first.dependents, hasLength(4), reason: 'calefacción, trabajo, pagos y, a través de la farmacia, la medicación');
      expect(w.first.via, containsAll([LifeService.internet, LifeService.payments]));
      expect(w.map((x) => x.service), contains(LifeService.pharmacy));
      expect(const PersonalProfile().weakPoints(), isEmpty);
    });
  });

  group('impacto con tu perfil y «¿Y si…?»', () {
    test('un apagón en tu país llega sobre todo a transporte, internet y suministros', () {
      final r = Impact.simulate('home_blackout', 1, 'BE');
      expect(r.first.domain, ImpactDomain.infrastructure);
      expect(r.first.level, 3);
      expect(Impact.simulate('home_blackout', 0.4, 'BE').first.level, lessThan(3), reason: 'más leve, menos impacto');
      expect(r.first.chains.single.origin, 'Apagón o caída de internet en tu país');
      expect(Impact.simulate('no_existe', 1, 'BE'), isEmpty);
    });

    test('con tu perfil, la misma epidemia te toca más', () {
      final base = Impact.simulate('outbreak_near', 0.4, 'BE').firstWhere((i) => i.domain == ImpactDomain.health);
      final mine = Impact.simulate(
        'outbreak_near',
        0.4,
        'BE',
        personal: const PersonalProfile(deps: {Dependency.medication, Dependency.elderly}),
      ).firstWhere((i) => i.domain == ImpactDomain.health);
      expect(mine.score, greaterThan(base.score));
      expect(mine.personal, contains('Cuido de personas mayores'));
      expect(base.personal, isEmpty);
    });

    test('todos los escenarios existen en el mapa de causas', () {
      for (final s in whatIfScenarios) {
        expect(Impact.simulate(s.node, 1, 'BE').first.score, greaterThan(0), reason: s.id);
      }
    });
  });

  group('avisos según lo que vigilas', () {
    WorldItem item(String country, WorldLevel level) => WorldItem(
      id: 'x:$country',
      feed: 'state',
      hazard: WorldHazard.unrest,
      level: level,
      title: 't',
      at: now,
      country: country,
      change: WorldChange.fresh,
    );

    test('lo de tus países sube a aviso; con «solo lo mío», lo de fuera se queda en la pestaña', () {
      const p = PersonalProfile(countries: {'ES'}, onlyMine: true);
      expect(WorldTier.of(item('ES', WorldLevel.elevated)), WorldTier.routine);
      expect(OsintModule.personalTier(item('ES', WorldLevel.elevated), p), WorldTier.priority);
      final far = item('PE', WorldLevel.high);
      expect(WorldTier.of(far), WorldTier.priority);
      expect(OsintModule.personalTier(far, p), WorldTier.routine);
      expect(OsintModule.personalTier(far, const PersonalProfile()), WorldTier.priority);
      final red = item('PE', WorldLevel.critical);
      expect(OsintModule.personalTier(red, p), WorldTier.of(red), reason: 'lo crítico avisa siempre');
    });
  });

  group('historial de aciertos', () {
    test('apunta lo probable, lo juzga a los 30 días y calcula los aciertos', () {
      var r = TrackRecord.update(const [], [
        set('IR', {SignalKind.airspace, SignalKind.words}),
        set('PE', {SignalKind.travelBan}, hyp: 'routine'),
        set('VE', {SignalKind.currency}, l: Likelihood.evenChance),
      ], now);
      expect(r.map((f) => f.country), ['IR'], reason: 'ni la rutina ni lo solo posible');

      // A los diez días aparece una evacuación: cuenta como acto nuevo.
      r = TrackRecord.update(r, [set('IR', {SignalKind.airspace, SignalKind.evacuation})], now.add(const Duration(days: 10)));
      expect(r.single.outcome, ForecastOutcome.open);
      r = TrackRecord.update(r, const [], now.add(const Duration(days: 31)));
      expect(r.single.outcome, ForecastOutcome.happened);
      expect(r.single.newActs, {SignalKind.evacuation});

      // Otro país: no aparece nada nuevo → no pasó.
      var q = TrackRecord.update(const [], [set('LB', {SignalKind.airspace})], now);
      q = TrackRecord.update(q, [set('LB', {SignalKind.airspace, SignalKind.words})], now.add(const Duration(days: 30)));
      expect(q.where((f) => f.outcome != ForecastOutcome.open).single.outcome, ForecastOutcome.didNot, reason: 'la prensa no es un acto');
      expect(q.where((f) => f.outcome == ForecastOutcome.open), hasLength(1), reason: 'sigue siendo probable: se apunta otra vez');

      final all = [...r, ...q];
      final likely = TrackRecord.stats(all).first;
      expect([likely.resolved, likely.hits, likely.rate], [2, 1, 0.5]);
      // «Probable» ya no vale 70 % porque sí: con dos casos no hay número.
      expect(likely.calibrated, isNull);
      expect(TrackRecord.probability(Likelihood.likely, all), isNull);
      final many = [for (var i = 0; i < 10; i++) ...all];
      expect(TrackRecord.probability(Likelihood.likely, many), closeTo(10.5 / 21, 1e-9), reason: 'con 20 casos, lo que ha pasado');
      final back = [for (final f in all) CountryCall.fromJson(f.toJson())!];
      expect(back.map((f) => f.outcome), all.map((f) => f.outcome));
    });
  });

  group('plan familiar', () {
    test('texto para el grupo, guardado y simulacro pendiente', () {
      final p = FamilyPlan(meeting: 'Colegio', outsideContact: 'Tía Ana, Madrid', lastDrill: now.subtract(const Duration(days: 100)));
      expect(p.toText(), contains('Encuentro: Colegio'));
      expect(p.toText(), contains('Contacto fuera de la zona: Tía Ana, Madrid'));
      expect(p.toText(), isNot(contains('Si no se puede')));
      expect(p.drillDue(now), isTrue);
      final q = FamilyPlan.fromJson(p.toJson());
      expect([q.meeting, q.outsideContact, q.when, q.lastDrill], [p.meeting, p.outsideContact, p.when, p.lastDrill]);
      expect(const FamilyPlan().isEmpty, isTrue);
    });

    test('resultado del simulacro: quién contestó, cuánto tardó y quién falta', () {
      MeshContact c(String id) => MeshContact(nodeId: id, name: id, code: '', lastSeen: now, hops: 1, canMessage: true, keyChanged: false);
      final call = MeshRollCallState(source: 'mesh', at: now, requestId: 'r1', asked: [c('ana'), c('luis'), c('eva')]);
      MeshRollCallReply r(String by, int s, {bool ok = true, String id = 'r1'}) =>
          MeshRollCallReply(source: 'mesh', at: now.add(Duration(seconds: s)), requestId: id, byNode: by, byName: by, ok: ok);
      final d = DrillResult.of(call, [r('ana', 40), r('luis', 130, ok: false), r('eva', 5, id: 'otro')]);
      expect([d.asked, d.answered, d.needHelp, d.slowest, d.missing], [3, 2, 1, const Duration(seconds: 130), ['eva']]);
    });
  });
}
