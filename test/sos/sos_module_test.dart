import 'package:centinela/core/brain.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/modules/sos/sos_module.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_sos.dart';

final at = DateTime(2026, 12, 23, 14, 2);
int ms(DateTime t) => t.millisecondsSinceEpoch;

void main() {
  late FakeSosBridge native;
  late SosModule sos;
  late ModuleHost host;
  late List<SosState> states;

  Future<void> boot({bool android = true, Map<String, Object?> run = const {}}) async {
    native = FakeSosBridge()..run = {...run};
    sos = SosModule(bridge: native, isAndroid: android);
    host = ModuleHost(modules: [sos], clock: () => at);
    states = [];
    host.bus.on<SosState>().listen(states.add);
    await host.startAll();
    await pumpEventQueue();
    addTearDown(host.dispose);
  }

  test('los contactos entran en la copia; al recuperar se suman y no pisan lo de ahora', () async {
    await boot();
    expect(await sos.exported(), isNull, reason: 'sin nada puesto no hay nada que copiar');
    await sos.save(
      const SosSettings(
        name: 'Alex',
        contacts: [
          SosContact(name: 'Ana', phone: '+32470000001'),
          SosContact(name: 'Leo', phone: '+32470000002'),
        ],
      ),
    );
    final copy = await sos.exported();
    await boot();
    await sos.save(const SosSettings(contacts: [SosContact(name: 'Ana nueva', phone: '+32470000001')]));
    await sos.imported(copy!);
    final now = (await native.get()).settings;
    expect(now.name, 'Alex');
    expect([for (final c in now.contacts) c.name], ['Ana nueva', 'Leo']);
  });

  test('publica cada estado del servicio: cuenta atrás, en marcha, enviado, fallo y fin', () async {
    await boot();
    expect(states.last.phase, SosPhase.idle);
    native.push({'phase': 'countdown', 'startedAt': ms(at)});
    await pumpEventQueue();
    expect(states.last.phase, SosPhase.countdown);
    expect(states.last.sent, isEmpty);

    native.push({
      'phase': 'active',
      'startedAt': ms(at),
      'fix': {'lat': 50.85, 'lon': 4.35, 'acc': 12, 'at': ms(at)},
      'lines': [
        {'name': 'Ana', 'phone': '+32470000001', 'sentAt': ms(at), 'deliveredAt': 0, 'error': ''},
        {'name': 'Leo', 'phone': '+32470000002', 'sentAt': 0, 'error': 'sin cobertura'},
      ],
    });
    await pumpEventQueue();
    final s = host.blackboard.latest<SosState>()!;
    expect(s.phase, SosPhase.active);
    expect(s.sent, {'+32470000001': at});
    expect(s.delivered, isEmpty, reason: 'enviado no es entregado');
    expect(s.failed, {'+32470000002': 'sin cobertura'});
    expect(s.names['+32470000001'], 'Ana');
    expect((s.lat, s.accuracyM, s.fixAt), (50.85, 12, at));

    native.push({'phase': 'ended'});
    await pumpEventQueue();
    expect(states.last.phase, SosPhase.ended);
  });

  test('las órdenes del bus llegan al servicio, y el simulacro va marcado', () async {
    await boot();
    native.calls.clear();
    host.bus
      ..publish(SosCommand(source: 't', at: at, start: true, drill: true))
      ..publish(SosCommand(source: 't', at: at, start: true))
      ..publish(SosCommand(source: 't', at: at, start: false))
      ..publish(SosCommand(source: 't', at: at, start: false, tellOk: true));
    await pumpEventQueue();
    expect(native.calls, ['begin:drill', 'begin', 'stop', 'stop:ok']);
  });

  test('si Android no deja empezar, se dice', () async {
    await boot();
    native.refuse = 'Android no deja empezar la alarma con la app cerrada: usa el widget.';
    host.bus.publish(SosCommand(source: 't', at: at, start: true));
    await pumpEventQueue();
    expect(states.last.phase, SosPhase.idle);
    expect(states.last.problem, contains('usa el widget'));
  });

  test('le pasa el número del país y la última posición, sin repetirla a cada lectura', () async {
    await boot();
    native.calls.clear();
    const be = EmergencyContact(countryCode: 'be', country: 'Bélgica', number: '112', reaches: 'todo');
    LocationFix fix(int min) => LocationFix(
      source: 't',
      at: at.add(Duration(minutes: min)),
      point: GeoPoint(50.0 + min, 4),
      accuracyM: 10,
    );
    host.bus
      ..publish(EmergencyInfo(source: 't', at: at, contact: EmergencyContact.unknown))
      ..publish(EmergencyInfo(source: 't', at: at, contact: be, fromMemory: true))
      ..publish(EmergencyInfo(source: 't', at: at, contact: be))
      ..publish(fix(0))
      ..publish(fix(2))
      ..publish(fix(5));
    await pumpEventQueue();
    expect(native.calls, ['emergency:112:be:false', 'emergency:112:be:true', 'fix:50.0,4.0', 'fix:55.0,4.0']);
  });

  test('al volver a abrir la app con la alarma en marcha, se ve y se pide que siga', () async {
    await boot(run: {'phase': 'active', 'startedAt': ms(at), 'lines': <Object>[]});
    expect(states.last.phase, SosPhase.active);
    expect(native.calls, contains('resume'));
  });

  test('parar el módulo no para la alarma', () async {
    await boot(run: {'phase': 'active'});
    await host.stopAll();
    expect(native.calls.where((c) => c.startsWith('stop')), isEmpty);
  });

  test('fuera de Android lo dice y no toca nada', () async {
    await boot(android: false);
    expect(host.status.value['sos']!.state, ModuleState.unavailable);
    expect(native.calls, isEmpty);
  });

  test('un estado vacío o a medias no rompe nada', () {
    final s = SosSnapshot.parse('{}');
    expect(s.phase, SosPhase.idle);
    expect(s.settings.countdown, 5);
    expect(s.can.sms, isFalse, reason: 'sin saberlo, no se promete');
    expect(SosSnapshot.parse('{"run":{"phase":"otra","lines":[{}],"log":[{"at":0}]}}').lines, hasLength(1));
  });

  test('el canal de verdad: mismos nombres y datos que espera el lado nativo', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final seen = <MethodCall>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('centinela/sos');
    messenger.setMockMethodCallHandler(channel, (c) async {
      seen.add(c);
      return c.method == 'get' || c.method == 'setConfig' ? '{}' : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final b = ChannelSosBridge();
    await b.get();
    await b.save(const SosSettings(contacts: [SosContact(name: 'Ana', phone: '+32470000001', whatsapp: false)]));
    await b.begin(drill: true);
    await b.stop(tellOk: true);
    await b.rememberFix(lat: 1, lon: 2, accuracyM: 3, at: at);
    expect(seen.map((c) => c.method), ['get', 'setConfig', 'begin', 'stop', 'rememberFix']);
    expect(seen[1].arguments, contains('"contacts":[{"name":"Ana","phone":"+32470000001","sms":true,"whatsapp":false}]'));
    expect(seen[2].arguments, {'drill': true});
    expect(seen[3].arguments, {'tellOk': true});
    expect(seen[4].arguments, {'lat': 1.0, 'lon': 2.0, 'acc': 3.0, 'at': ms(at)});
  });
}
