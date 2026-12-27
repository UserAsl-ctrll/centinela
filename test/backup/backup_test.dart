import 'dart:convert';

import 'package:centinela/core/backup.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/key_value_store.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/modules/backup/backup_module.dart';
import 'package:centinela/modules/backup/public_folder.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 23, 12);
final before = DateTime.utc(2026, 12, 20, 12);

class FakeDevice implements BackupDevice {
  final files = <String, List<int>>{};
  List<int>? chosen;
  int restarts = 0;
  bool fails = false;

  @override
  Future<String> save(String name, List<int> bytes, {required int keep}) async {
    if (fails) throw StateError('sin sitio');
    files[name] = bytes;
    return 'Descargas/Centinela';
  }

  @override
  Future<List<int>?> pick() async => chosen;

  @override
  Future<bool> restart() async {
    restarts++;
    return true;
  }
}

String book(List<Map<String, Object?>> all) => jsonEncode({'v': 1, 'all': all, 'seen': <String, Object?>{}});

BackupContent content(Map<String, String> parts, {DateTime? made}) => BackupContent(
  made: made ?? before,
  parts: {for (final e in parts.entries) e.key: BackupPart(e.value, made ?? before)},
);

Matcher problem(BackupProblem p) => throwsA(isA<BackupException>().having((e) => e.problem, 'problema', p));

/// Una app de mentira con su almacén.
class Phone {
  Phone({MemoryStore? plain, MemoryStore? sealed, DateTime? at}) : plain = plain ?? MemoryStore(), sealed = sealed ?? MemoryStore(), clock = at ?? now;
  final MemoryStore plain;
  final MemoryStore sealed;
  final device = FakeDevice();
  DateTime clock;
  bool safe = true;
  late BackupModule module;
  late ModuleHost host;
  final states = <BackupState>[];

  Future<void> open() async {
    module = BackupModule(plain: plain, sealed: sealed, device: device, safeStorage: () async => safe, memory: 64, autoStart: false);
    host = ModuleHost(modules: [module], clock: () => clock);
    host.bus.on<BackupState>().listen(states.add);
    await host.startAll();
    await settle();
  }

  Future<void> settle() async {
    await pumpEventQueue();
    await module.idle;
    await pumpEventQueue();
  }

  Future<BackupState> send(AppEvent e) async {
    host.bus.publish(e);
    await settle();
    return states.last;
  }
}

void main() {
  test('ida y vuelta: lo que entra sale igual, y dice qué lleva', () async {
    final c = content({
      'forecast.book.v1': book([
        {'id': 'a'},
        {'id': 'b'},
      ]),
      'mesh.contacts': '{"n1":{"n":"Ana"}}',
    });
    final back = await BackupFile.decode(await BackupFile.encode(c));
    expect(back.made, before);
    expect({for (final e in back.parts.entries) e.key: e.value.value}, {for (final e in c.parts.entries) e.key: e.value.value});
    expect(back.summary, '2 pronósticos, 1 contacto');
  });

  test('una copia cortada, tocada, de otra app o de una versión futura no entra', () async {
    final good = await BackupFile.encode(content({'emergency.country': 'BE'}));
    await expectLater(BackupFile.decode(good.sublist(0, good.length - 20)), problem(BackupProblem.damaged));
    final text = utf8.decode(good);
    await expectLater(BackupFile.decode(utf8.encode(text.replaceFirst('"BE"', '"FR"'))), problem(BackupProblem.damaged));
    await expectLater(BackupFile.decode(utf8.encode('{"hola":1}')), problem(BackupProblem.notOurs));
    await expectLater(BackupFile.decode(utf8.encode('no es json')), problem(BackupProblem.notOurs));
    await expectLater(BackupFile.decode(const []), problem(BackupProblem.notOurs));
    await expectLater(BackupFile.decode(utf8.encode(text.replaceFirst('"format":1', '"format":2'))), problem(BackupProblem.newer));
  });

  test('con contraseña: se abre con la buena, no con otra, y no se lee nada sin ella', () async {
    final lock = await BackupLock.of('caballo de mar 7', memory: 64, rounds: 1);
    final bytes = await BackupFile.encode(content({'mesh.contacts': '{"n1":{"n":"Ana"}}'}), lock: lock);
    expect(utf8.decode(bytes), isNot(contains('Ana')));
    expect(utf8.decode(bytes), isNot(contains('caballo')));
    await expectLater(BackupFile.decode(bytes), problem(BackupProblem.needsPassword));
    await expectLater(BackupFile.decode(bytes, password: 'otra'), problem(BackupProblem.badPassword));
    final back = await BackupFile.decode(bytes, password: 'caballo de mar 7');
    expect(back.parts['mesh.contacts']!.value, contains('Ana'));
    // Un fichero trucado no puede pedir gigas de memoria.
    final evil = utf8.decode(bytes).replaceFirst('"m":64', '"m":99999999');
    await expectLater(BackupFile.decode(utf8.encode(evil), password: 'x'), problem(BackupProblem.damaged));
  });

  test('ninguna clave de API sale en la copia, y la de la malla no está en la lista', () async {
    final c = content({'channels.config.v1': '{"x":"sk-ant-abcdefghijklmnopqrstuvwx"}', 'emergency.country': 'BE'});
    final text = utf8.decode(await BackupFile.encode(c));
    expect(text, isNot(contains('sk-ant')));
    expect(text, contains('emergency.country'));
    expect({for (final k in BackupPlan.keys) k.key}.where((k) => RegExp('seed|token|clave|secret|apikey', caseSensitive: false).hasMatch(k)), isEmpty);
  });

  group('lo nuevo no se pisa con lo viejo', () {
    Map<String, String> plan(Map<String, String> local, Map<String, String> saved, {DateTime? at, bool fresh = false}) =>
        BackupFile.plan({for (final e in local.entries) e.key: BackupPart(e.value, at ?? now)}, content(saved), fresh: fresh);

    test('los pronósticos se juntan y el resuelto gana al abierto', () {
      final out = plan(
        {
          'forecast.book.v1': book([
            {'id': 'nuevo'},
            {'id': 'x', 'o': true},
            {'id': 'y'},
          ]),
        },
        {
          'forecast.book.v1': book([
            {'id': 'viejo', 'o': false},
            {'id': 'x'},
            {'id': 'y', 'o': true},
          ]),
        },
      );
      final all = {for (final f in (jsonDecode(out['forecast.book.v1']!) as Map)['all'] as List) (f as Map)['id']: f['o']};
      expect(all, {'nuevo': null, 'x': true, 'y': true, 'viejo': false});
    });

    test('un ajuste suelto: gana el más reciente; recién instalada, la copia', () {
      expect(plan({'emergency.country': 'FR'}, {'emergency.country': 'BE'}), isEmpty);
      expect(plan({'emergency.country': 'FR'}, {'emergency.country': 'BE'}, at: before.subtract(const Duration(days: 1))), {'emergency.country': 'BE'});
      expect(plan({'emergency.country': 'FR'}, {'emergency.country': 'BE'}, fresh: true), {'emergency.country': 'BE'});
      expect(plan({}, {'emergency.country': 'BE'}), {'emergency.country': 'BE'});
    });

    test('el perfil vacío se rellena; el que ya tiene algo se queda', () {
      const mine = '{"profile":{"domains":[],"countries":["PL"],"deps":[],"onlyMine":false},"forecasts":[]}';
      const blank = '{"profile":{"domains":[],"countries":[],"deps":[],"onlyMine":false},"forecasts":[]}';
      const saved = '{"profile":{"domains":[],"countries":["LV"],"deps":["children"],"onlyMine":false},"forecasts":[]}';
      Object? countries(Map<String, String> out) =>
          ((jsonDecode(out['osint.personal.v1']!) as Map)['profile'] as Map)['countries'];
      expect(countries(plan({'osint.personal.v1': blank}, {'osint.personal.v1': saved})), ['LV']);
      expect(plan({'osint.personal.v1': mine}, {'osint.personal.v1': saved}), isEmpty);
    });

    test('contactos, lo hecho y los avisos se suman; una parte rota no tumba las demás', () {
      final out = plan(
        {'mesh.contacts': '{"a":1}', 'preparar.hecho.v1': '{"agua":200}', 'desk.v1': '{"v":1,"facts":[],"ledger":[{"id":"n","at":"2026-12-22"}],"out":[]}'},
        {
          'mesh.contacts': '{"b":2}',
          'preparar.hecho.v1': '{"agua":100,"radio":50}',
          'desk.v1': '{"v":1,"facts":[],"ledger":[{"id":"v","at":"2026-12-01"}],"out":[{"id":"tarde"}]}',
          'situaciones.v1': 'esto no es json',
        },
      );
      expect(jsonDecode(out['mesh.contacts']!), {'b': 2, 'a': 1});
      expect(jsonDecode(out['preparar.hecho.v1']!), {'agua': 200, 'radio': 50});
      final desk = jsonDecode(out['desk.v1']!) as Map;
      expect([for (final e in desk['ledger'] as List) (e as Map)['id']], ['n', 'v']);
      expect(desk['out'], isEmpty, reason: 'un aviso que esperaba en la copia ya no viene a cuento');
    });
  });

  group('módulo', () {
    test('copia una vez al día, no recién instalada, y se recupera en otro móvil', () async {
      final a = Phone();
      await a.plain.write('emergency.country', 'BE');
      await a.sealed.write('mesh.contacts', '{"n1":{"n":"Ana"}}');
      await a.open();
      expect(a.states.last.offer, isFalse, reason: 'ya había datos');
      await a.module.daily();
      expect(a.device.files, isEmpty);
      a.clock = now.add(const Duration(hours: 4));
      await a.module.daily();
      await a.module.daily();
      await a.settle();
      expect(a.device.files.length, 1);
      expect(a.states.last.phase, BackupPhase.saved);
      expect(a.states.last.line, contains('sin contraseña'));

      // El móvil nuevo: se ofrece recuperar, se elige el fichero y, al volver
      // a abrir, está todo.
      final b = Phone(at: now.add(const Duration(days: 1)));
      await b.open();
      expect(b.states.last.offer, isTrue);
      b.device.chosen = a.device.files.values.single;
      final look = await b.send(RestoreRequest(source: 't', at: now, id: '1', apply: false));
      expect(look.phase, BackupPhase.preview);
      expect(b.plain.data['emergency.country'], isNull, reason: 'mirar no toca nada');
      final done = await b.send(RestoreRequest(source: 't', at: now, id: '2'));
      expect(done.phase, BackupPhase.restored);
      expect(done.offer, isFalse);
      await b.host.dispose();
      final again = Phone(plain: b.plain, sealed: b.sealed, at: b.clock);
      await again.open();
      expect(b.plain.data['emergency.country'], 'BE');
      expect(b.sealed.data['mesh.contacts'], contains('Ana'));
      expect(b.sealed.data[BackupModule.pendingKey], isNull);
      await a.host.dispose();
      await again.host.dispose();
    });

    test('con contraseña: las diarias también van cifradas, la contraseña no se guarda y la mala se puede repetir', () async {
      final a = Phone();
      await a.plain.write('emergency.country', 'BE');
      await a.open();
      final s = await a.send(BackupRequest(source: 't', at: now, id: '1', password: BackupSecret('mi frase larga')));
      expect(s.phase, BackupPhase.saved);
      expect(s.encrypted, isTrue);
      expect('${a.plain.data}${a.sealed.data}', isNot(contains('mi frase larga')));
      await a.host.dispose();

      // Otro día, otro arranque: sigue cifrando sin preguntar.
      final again = Phone(plain: a.plain, sealed: a.sealed, at: now.add(const Duration(days: 1)));
      await again.open();
      await again.module.daily();
      final bytes = again.device.files.values.single;
      expect(utf8.decode(bytes), isNot(contains('emergency.country')));

      final b = Phone();
      await b.open();
      b.device.chosen = bytes;
      expect((await b.send(RestoreRequest(source: 't', at: now, id: '1'))).phase, BackupPhase.needsPassword);
      final bad = await b.send(RestoreRequest(source: 't', at: now, id: '1', password: BackupSecret('mal')));
      expect(bad.phase, BackupPhase.needsPassword);
      expect(bad.line, contains('No se ha tocado nada'));
      expect((await b.send(RestoreRequest(source: 't', at: now, id: '1', password: BackupSecret('mi frase larga')))).phase, BackupPhase.restored);
      await again.host.dispose();
      await b.host.dispose();
    });

    test('si se pierde la clave guardada, avisa en vez de copiar sin cifrar', () async {
      final a = Phone()..safe = false;
      await a.plain.write('emergency.country', 'BE');
      await a.open();
      await a.send(BackupRequest(source: 't', at: now, password: BackupSecret('frase')));
      expect(a.sealed.data[BackupModule.lockKey], isNull);
      await a.host.dispose();
      final again = Phone(plain: a.plain, sealed: a.sealed, at: now.add(const Duration(days: 1)));
      await again.open();
      await again.module.daily();
      await again.settle();
      expect(again.device.files, isEmpty);
      expect(again.states.last.phase, BackupPhase.failed);
      expect(again.states.last.line, contains('contraseña'));
      await again.host.dispose();
    });

    test('un fallo al guardar se dice; una copia rota no toca nada', () async {
      final a = Phone();
      await a.plain.write('emergency.country', 'BE');
      await a.open();
      a.device.fails = true;
      expect((await a.send(BackupRequest(source: 't', at: now))).phase, BackupPhase.failed);
      final r = await a.send(RestoreRequest(source: 't', at: now, bytes: utf8.encode('{"app":"centinela","format":1,')));
      expect(r.phase, BackupPhase.failed);
      expect(r.line, contains('dañada'));
      expect(a.plain.data['emergency.country'], 'BE');
      expect(a.sealed.data[BackupModule.pendingKey], isNull);
      await a.host.dispose();
    });

    test('lo que guarda otra parte entra y sale por su enganche', () async {
      String? got;
      BackupHooks.list.add(BackupHook(id: 'sos', read: () async => '["Ana"]', restore: (s) async => got = s));
      addTearDown(BackupHooks.list.clear);
      final a = Phone();
      await a.plain.write('emergency.country', 'BE');
      await a.open();
      await a.send(BackupRequest(source: 't', at: now));
      await a.send(RestoreRequest(source: 't', at: now, bytes: a.device.files.values.single));
      expect(got, '["Ana"]');
      await a.host.dispose();
    });

    test('la interfaz pide y recibe una frase', () async {
      final a = Phone();
      await a.plain.write('emergency.country', 'BE');
      await a.open();
      expect(await BackupClient.save(a.host.bus), contains('Descargas/Centinela'));
      a.device.chosen = null;
      expect(await BackupClient.restore(a.host.bus, askPassword: (_) async => null), 'No has elegido ningún fichero.');
      await a.host.dispose();
    });
  });
}
