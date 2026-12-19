import 'dart:convert';

import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/personal.dart';
import 'package:centinela/modules/osint/fetcher.dart';
import 'package:centinela/modules/osint/osint_module.dart';
import 'package:flutter_test/flutter_test.dart';

import 'osint_test.dart' show FakeFetcher;

void main() {
  final now = DateTime.utc(2026, 12, 19, 12);

  test('el vigía guarda tu perfil solo en el móvil, lo publica y responde a «¿Y si…?»', () async {
    final personal = MemoryWorldStore()
      ..data = jsonEncode({
        'profile': const PersonalProfile(countries: {'ES'}).toJson(),
      });
    final m = OsintModule(
      fetcher: FakeFetcher()..offline = true,
      earlyWarning: false,
      store: MemoryWorldStore(),
      personalStore: personal,
      gdeltGap: Duration.zero,
      retryWait: Duration.zero,
      autoSchedule: false,
    );
    final host = ModuleHost(modules: [m], clock: () => now);
    final states = <PersonalState>[];
    final results = <WhatIfResult>[];
    host.bus.on<PersonalState>().listen(states.add);
    host.bus.on<WhatIfResult>().listen(results.add);
    await host.startAll();
    await pumpEventQueue();
    expect(states.last.profile.countries, {'ES'}, reason: 'lo guardado se carga al arrancar');

    host.bus.publish(
      PersonalProfileChanged(source: 'ui', at: now, profile: const PersonalProfile(deps: {Dependency.remoteWork})),
    );
    await pumpEventQueue();
    expect(states.last.profile.deps, {Dependency.remoteWork});
    expect(personal.data, contains('remoteWork'));

    host.bus.publish(WhatIfRequest(source: 'ui', at: now, scenario: whatIfScenarios.first, strength: 1));
    await pumpEventQueue();
    final r = results.single;
    expect(r.scenario.id, 'blackout');
    final infra = r.impacts.firstWhere((i) => i.domain == ImpactDomain.infrastructure);
    expect(infra.level, 3);
    expect(infra.personal, ['Trabajo por internet']);
    await host.stopAll();
  });
}
