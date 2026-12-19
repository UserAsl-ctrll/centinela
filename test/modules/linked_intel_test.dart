import 'package:centinela/core/events.dart';
import 'package:centinela/core/family_plan.dart';
import 'package:centinela/core/geo.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/personal.dart';
import 'package:centinela/modules/intel/intel_module.dart';
import 'package:centinela/modules/osint/delta.dart';
import 'package:centinela/modules/osint/engine/impact.dart';
import 'package:centinela/modules/osint/fetcher.dart';
import 'package:centinela/modules/osint/osint_module.dart';
import 'package:flutter_test/flutter_test.dart';

import 'osint_test.dart' show FakeFetcher;

/// Cómo cooperan las funciones nuevas con las de siempre: plan familiar con la
/// malla, el GPS y los puntos marcados; tu perfil con el motor y el ahorro de
/// batería; las hipótesis con «¿Y si…?».
void main() {
  final now = DateTime.utc(2026, 12, 19, 18);
  const home = GeoPoint(50.8466, 4.3528); // Grand-Place, Bruselas
  const school = GeoPoint(50.8550, 4.3600);

  group('plan familiar en la inteligencia', () {
    late ModuleHost host;
    late List<Alert> alerts;

    setUp(() async {
      host = ModuleHost(modules: [IntelModule()], clock: () => now);
      alerts = [];
      host.bus.on<Alert>().listen(alerts.add);
      await host.startAll();
      host.bus
        ..publish(
          FamilyPlanChanged(
            source: 'ui',
            at: now,
            plan: const FamilyPlan(meeting: 'Colegio', backup: 'Casa de la abuela', outsideContact: 'Tía Ana'),
          ),
        )
        ..publish(LocationFix(source: 'gps', at: now, point: home, accuracyM: 10))
        ..publish(
          WaypointsChanged(
            source: 'nav',
            at: now,
            waypoints: [Waypoint(id: 'w1', kind: WaypointKind.other, name: 'colegio', point: school, at: now)],
          ),
        );
      await pumpEventQueue();
      alerts.clear(); // la luz del día, la vuelta…: aquí no interesan
    });

    tearDown(() => host.dispose());

    test('un SOS del grupo trae el plan en el mismo aviso: encuentro, distancia y a quién avisar', () async {
      host.bus.publish(
        PeerAlert(
          source: 'mesh',
          at: now,
          fromName: 'Luis',
          level: AlertLevel.critical,
          title: 'SOS',
          body: 'Necesita ayuda urgente.',
          hops: 2,
          sos: true,
          point: const GeoPoint(50.8400, 4.3500),
        ),
      );
      await pumpEventQueue();
      final a = alerts.single;
      expect(a.title, 'Luis: SOS');
      expect(a.body, contains('Luis está a'));
      expect(a.body, contains('Plan: encuentro en Colegio (a 1,1 km al NE de ti'));
      expect(a.body, contains('min andando'));
      expect(a.body, contains('Si no se puede: Casa de la abuela.'));
      expect(a.body, contains('Avisa a Tía Ana.'));
    });

    test('«necesito ayuda» en el pase de lista es urgente y trae el plan', () async {
      host.bus.publish(
        MeshRollCallReply(source: 'mesh', at: now, requestId: 'r', byNode: 'n', byName: 'Eva', ok: false),
      );
      await pumpEventQueue();
      expect(alerts.single.title, 'Eva necesita ayuda');
      expect(alerts.single.level, AlertLevel.critical);
      expect(alerts.single.body, contains('encuentro en Colegio'));
    });

    test('con el grupo junto y sin simulacro reciente, propone uno (una vez por semana)', () async {
      host.bus
        ..publish(MeshPeers(source: 'mesh', at: now, count: 1))
        ..publish(MeshPeers(source: 'mesh', at: now, count: 3))
        ..publish(MeshPeers(source: 'mesh', at: now, count: 3));
      await pumpEventQueue();
      expect(alerts.single.ruleId, 'plan:drill');
      expect(alerts.single.level, AlertLevel.info);
    });
  });

  group('tu perfil con el motor', () {
    test('tus puntos débiles en riesgo ahora: el gemelo cruzado con el impacto', () {
      const p = PersonalProfile(deps: {Dependency.remoteWork, Dependency.cardPayments, Dependency.medication});
      final calm = Impact.simulate('home_blackout', 0.05, 'BE', personal: p);
      expect(p.atRisk(calm), isEmpty);
      final dark = Impact.simulate('home_blackout', 1, 'BE', personal: p);
      final r = p.atRisk(dark);
      expect(r.first.point.service, LifeService.power, reason: 'de la luz cuelga todo lo demás');
      expect(r.map((x) => x.point.service), containsAll([LifeService.internet, LifeService.payments]));
      expect(r.first.impact.level, greaterThanOrEqualTo(2));
    });

    test('en modo ahorro, con perfil, solo notifica lo tuyo', () {
      final far = WorldItem(
        id: 'x',
        feed: 'state',
        hazard: WorldHazard.unrest,
        level: WorldLevel.high,
        title: 't',
        at: now,
        country: 'PE',
        change: WorldChange.fresh,
      );
      const p = PersonalProfile(countries: {'ES'});
      expect(OsintModule.personalTier(far, p), WorldTier.priority);
      expect(OsintModule.personalTier(far, p, saving: true), WorldTier.routine);
      expect(OsintModule.personalTier(far, const PersonalProfile(), saving: true), WorldTier.priority, reason: 'sin perfil, como siempre');
    });
  });

  test('«¿Y si pasa?» desde un país: enciende cada papel que tiene en el mapa de causas', () async {
    final m = OsintModule(
      fetcher: FakeFetcher()..offline = true,
      earlyWarning: false,
      store: MemoryWorldStore(),
      personalStore: MemoryWorldStore(),
      autoSchedule: false,
    );
    final host = ModuleHost(modules: [m], clock: () => now);
    final results = <WhatIfResult>[];
    host.bus.on<WhatIfResult>().listen(results.add);
    await host.startAll();

    host.bus.publish(WhatIfRequest(source: 'ui', at: now, scenario: countryScenario('IR', 'Irán'), strength: 1));
    await pumpEventQueue();
    final energy = results.last.impacts.firstWhere((i) => i.domain == ImpactDomain.energy);
    expect(energy.level, greaterThanOrEqualTo(2));
    expect(energy.chains.first.origin, contains('Irán'));

    host.bus.publish(WhatIfRequest(source: 'ui', at: now, scenario: countryScenario('RU', 'Rusia'), strength: 1));
    await pumpEventQueue();
    final origins = {for (final i in results.last.impacts) for (final c in i.chains) c.origin};
    expect(origins.length, greaterThanOrEqualTo(2), reason: 'Rusia es proveedor de energía y vecino de la UE: $origins');
    await host.stopAll();
  });
}
