import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:centinela/core/ble_scan_hub.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/modules/intel/intel_module.dart';
import 'package:centinela/modules/mesh/fragments.dart';
import 'package:centinela/modules/mesh/mesh_module.dart';
import 'package:centinela/modules/mesh/packet.dart';
import 'package:centinela/modules/mesh/router.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// "Aire" simulado: cada nodo solo oye a los vecinos que le enlazamos.
class _Air {
  final nodes = <String, _FakeTransport>{};
  final links = <String, Set<String>>{};
  int framesOnAir = 0;

  _FakeTransport node(String id) => nodes[id] = _FakeTransport(id, this);

  void link(String a, String b) {
    links.putIfAbsent(a, () => {}).add(b);
    links.putIfAbsent(b, () => {}).add(a);
  }
}

class _FakeTransport implements MeshTransport {
  _FakeTransport(this.id, this.air);
  final String id;
  final _Air air;
  final _in = StreamController<({String peer, Uint8List frame})>.broadcast();
  final _peers = StreamController<int>.broadcast();

  @override
  Stream<({String peer, Uint8List frame})> get incoming => _in.stream;
  @override
  Stream<int> get peerCount => _peers.stream;
  @override
  Future<void> start() async => _peers.add(air.links[id]?.length ?? 0);
  @override
  Future<void> stop() async {}

  @override
  Future<void> broadcast(Uint8List frame, {String? exceptPeer}) async {
    for (final n in air.links[id] ?? <String>{}) {
      if (n == exceptPeer) continue;
      air.framesOnAir++;
      air.nodes[n]!._in.add((peer: id, frame: frame));
    }
  }
}

class _MemIdentity implements IdentityStore {
  _MemIdentity(this.nodeId, this.name);
  final String nodeId;
  String name;
  @override
  Future<({String nodeId, String name})> load() async => (nodeId: nodeId, name: name);
  @override
  Future<void> saveName(String n) async => name = n;
}

class _MemKeys implements KeyStore {
  List<int>? key;
  @override
  Future<List<int>?> load() async => key;
  @override
  Future<void> save(List<int>? k) async => key = k;
}

/// Derivación rápida para tests (la real son 100 000 rondas de PBKDF2).
Future<List<int>> _fastDerive(String p) async => sha256.convert(utf8.encode(p.trim().toLowerCase())).bytes;

void main() {
  SharedPreferences.setMockInitialValues({}); // la clave del grupo se guarda ahí
  group('MeshPacket', () {
    test('ida y vuelta conserva todo', () {
      final p = MeshPacket.create(PacketType.text, 'a1b2c3d4', {'n': 'Ana', 't': 'Hola ñandú 🌲'});
      final d = MeshPacket.decode(p.encode())!;
      expect(d.type, PacketType.text);
      expect(d.id, p.id);
      expect(d.origin, 'a1b2c3d4');
      expect(d.ttl, MeshPacket.defaultTtl);
      expect(d.body['t'], 'Hola ñandú 🌲');
    });

    test('basura o versión desconocida → null, nunca excepción', () {
      expect(MeshPacket.decode(Uint8List.fromList([1, 2, 3])), isNull);
      final bad = MeshPacket.create(PacketType.text, 'a1b2c3d4', {'t': 'x'}).encode()..[0] = 99;
      expect(MeshPacket.decode(bad), isNull);
    });

    test('rechaza mensajes demasiado largos', () {
      final p = MeshPacket.create(PacketType.text, 'a1b2c3d4', {'t': 'x' * 900});
      expect(p.encode, throwsArgumentError);
    });
  });

  group('Fragmentos', () {
    test('trocea al MTU mínimo y recompone aunque lleguen desordenados', () {
      final frame = MeshPacket.create(PacketType.text, 'a1b2c3d4', {'t': 'y' * 200}).encode();
      final chunks = Fragments.split(frame, 20);
      expect(chunks.every((c) => c.length <= 20), isTrue);

      final r = Reassembler();
      final now = DateTime(2026);
      Uint8List? out;
      for (final c in chunks.reversed) {
        out = r.add('peer', c, now) ?? out;
      }
      expect(out, frame);
    });

    test('descarta tramas incompletas caducadas', () {
      final chunks = Fragments.split(Uint8List(100), 20);
      final r = Reassembler(timeout: const Duration(seconds: 30));
      r.add('p', chunks.first, DateTime(2026));
      for (final c in chunks.skip(1)) {
        expect(r.add('p', c, DateTime(2026).add(const Duration(minutes: 1))), isNull);
      }
    });
  });

  group('MeshRouter', () {
    test('A → B → C: llega a C por B aunque A y C no se oyen', () async {
      final air = _Air();
      final a = MeshRouter(air.node('A'), nodeId: 'aaaaaaaa');
      final b = MeshRouter(air.node('B'), nodeId: 'bbbbbbbb');
      final c = MeshRouter(air.node('C'), nodeId: 'cccccccc');
      air
        ..link('A', 'B')
        ..link('B', 'C');
      final atC = <MeshPacket>[];
      c.delivered.listen(atC.add);
      for (final r in [a, b, c]) {
        await r.start();
      }

      await a.send(PacketType.text, {'t': 'hola'});
      await pumpEventQueue();

      expect(atC.single.body['t'], 'hola');
      expect(atC.single.hops, 2);
      expect(b.relayedCount, 1);
    });

    test('en una malla con bucles cada nodo entrega una sola vez', () async {
      final air = _Air();
      final ids = ['A', 'B', 'C', 'D'];
      final routers = {for (final id in ids) id: MeshRouter(air.node(id), nodeId: '${id.toLowerCase()}0000000')};
      for (var i = 0; i < ids.length; i++) {
        for (var j = i + 1; j < ids.length; j++) {
          air.link(ids[i], ids[j]); // todos con todos: máximo de bucles
        }
      }
      final counts = {for (final id in ids) id: 0};
      for (final id in ids) {
        routers[id]!.delivered.listen((_) => counts[id] = counts[id]! + 1);
        await routers[id]!.start();
      }

      await routers['A']!.send(PacketType.text, {'t': 'x'});
      await pumpEventQueue();

      expect(counts, {'A': 0, 'B': 1, 'C': 1, 'D': 1});
      expect(air.framesOnAir, lessThan(20)); // inundación acotada, no infinita
    });

    test('el TTL limita la distancia: cadena de 10 nodos llega a 7 saltos', () async {
      final air = _Air();
      final routers = [for (var i = 0; i < 10; i++) MeshRouter(air.node('N$i'), nodeId: '0000000$i')];
      for (var i = 0; i < 9; i++) {
        air.link('N$i', 'N${i + 1}');
      }
      final reached = <int>{};
      for (var i = 0; i < 10; i++) {
        routers[i].delivered.listen((_) => reached.add(i));
        await routers[i].start();
      }
      await routers[0].send(PacketType.text, {'t': 'x'});
      await pumpEventQueue();
      expect(reached, {1, 2, 3, 4, 5, 6, 7});
    });
  });

  group('MeshModule (cooperación entre móviles)', () {
    late _Air air;
    late ModuleHost phoneA, phoneB;

    setUp(() async {
      air = _Air();
      phoneA = ModuleHost(
        modules: [
          IntelModule(),
          MeshModule(transport: air.node('A'), identity: _MemIdentity('aaaaaaaa', 'Ana')),
        ],
      );
      phoneB = ModuleHost(
        modules: [
          IntelModule(),
          MeshModule(transport: air.node('B'), identity: _MemIdentity('bbbbbbbb', 'Beto')),
        ],
      );
      air.link('A', 'B');
      await phoneA.startAll();
      await phoneB.startAll();
    });

    tearDown(() async {
      await phoneA.dispose();
      await phoneB.dispose();
    });

    test('un texto escrito en A aparece en B con su autor', () async {
      phoneA.bus.publish(MeshSendText(source: 'ui', at: DateTime.now(), text: '  Estoy en el refugio  '));
      await pumpEventQueue();

      final got = phoneB.blackboard.latest<MeshMessage>()!;
      expect(got.text, 'Estoy en el refugio');
      expect(got.fromName, 'Ana');
      expect(got.outgoing, isFalse);
      expect(phoneA.blackboard.latest<MeshMessage>()!.outgoing, isTrue);
    });

    test('una alerta de tormenta en A se convierte en alerta en B, sin bucle de vuelta', () async {
      phoneA.bus.publish(
        PressureTrend(source: 't', at: DateTime.now(), currentHPa: 1000, changePer3h: -7, windowMinutes: 90),
      );
      await pumpEventQueue();

      final inB = phoneB.blackboard.recent<Alert>();
      expect(inB.single.title, 'Ana: Tormenta fuerte probable');
      expect(inB.single.level, AlertLevel.critical);
      // A no recibe de vuelta su propia alerta reenviada por B.
      expect(phoneA.blackboard.recent<Alert>().length, 1);
    });

    test('cambiar el nombre se aplica a los siguientes mensajes', () async {
      phoneA.bus.publish(MeshSetName(source: 'ui', at: DateTime.now(), name: 'Ana G.'));
      await pumpEventQueue();
      phoneA.bus.publish(MeshSendText(source: 'ui', at: DateTime.now(), text: 'hola'));
      await pumpEventQueue();
      expect(phoneB.blackboard.latest<MeshMessage>()!.fromName, 'Ana G.');
    });
  });

  group('Cifrado del grupo', () {
    // A ─ C ─ B, y D colgando de C. A y B comparten clave; C no tiene; D tiene otra.
    late _Air air;
    late Map<String, ModuleHost> phones;
    late Map<String, MeshModule> mesh;

    setUp(() async {
      air = _Air();
      phones = {};
      mesh = {};
      for (final (id, name) in [('A', 'Ana'), ('B', 'Beto'), ('C', 'Ciro'), ('D', 'Dani')]) {
        final m = MeshModule(
          transport: air.node(id),
          identity: _MemIdentity(id.toLowerCase() * 8, name),
          keys: _MemKeys(),
          deriveKey: _fastDerive,
        );
        mesh[id] = m;
        phones[id] = ModuleHost(modules: [m]);
      }
      air
        ..link('A', 'C')
        ..link('C', 'B')
        ..link('C', 'D');
      for (final p in phones.values) {
        await p.startAll();
      }
      void key(String id, String phrase) =>
          phones[id]!.bus.publish(MeshSetKey(source: 'ui', at: DateTime.now(), passphrase: phrase));
      key('A', 'lobo río 7');
      key('B', '  Lobo  Río 7 ');
      key('D', 'otra clave');
      await pumpEventQueue();
    });

    tearDown(() async {
      for (final p in phones.values) {
        await p.dispose();
      }
    });

    test('mismo código de clave en A y B; sin clave en C', () {
      final fp = phones['A']!.blackboard.latest<MeshIdentity>()!.keyFingerprint;
      expect(fp, isNotNull);
      expect(phones['B']!.blackboard.latest<MeshIdentity>()!.keyFingerprint, fp);
      expect(phones['D']!.blackboard.latest<MeshIdentity>()!.keyFingerprint, isNot(fp));
      expect(phones['C']!.blackboard.latest<MeshIdentity>()!.keyFingerprint, isNull);
    });

    test('B lo lee aunque pase por C, que no tiene la clave ni lo puede leer', () async {
      phones['A']!.bus.publish(MeshSendText(source: 'ui', at: DateTime.now(), text: 'Bajad por la pista'));
      await pumpEventQueue();
      expect(phones['B']!.blackboard.latest<MeshMessage>()!.text, 'Bajad por la pista');
      expect(phones['B']!.blackboard.latest<MeshMessage>()!.hops, 2);
      expect(phones['C']!.blackboard.latest<MeshMessage>(), isNull);
      expect(phones['D']!.blackboard.latest<MeshMessage>(), isNull);
      expect(mesh['C']!.rejectedCount, 1);
      expect(mesh['D']!.rejectedCount, 1);
    });

    test('con clave, un mensaje o alerta sin cifrar (posible falso) se ignora', () async {
      phones['C']!.bus.publish(MeshSendText(source: 'ui', at: DateTime.now(), text: 'Venid al río'));
      await pumpEventQueue();
      expect(phones['B']!.blackboard.latest<MeshMessage>(), isNull);
      expect(phones['A']!.blackboard.latest<MeshMessage>(), isNull);
      expect(mesh['B']!.rejectedCount, 1);
    });

    test('quitar la clave vuelve a los mensajes sin cifrar', () async {
      phones['A']!.bus.publish(MeshSetKey(source: 'ui', at: DateTime.now(), passphrase: null));
      await pumpEventQueue();
      expect(phones['A']!.blackboard.latest<MeshIdentity>()!.keyFingerprint, isNull);
      phones['A']!.bus.publish(MeshSendText(source: 'ui', at: DateTime.now(), text: 'hola'));
      await pumpEventQueue();
      expect(phones['C']!.blackboard.latest<MeshMessage>()!.text, 'hola');
    });
  });

  group('ScanPlan (escáner compartido)', () {
    test('sin demandas no escanea; con una sin filtro, escanea todo', () {
      expect(ScanPlan.from({}), isNull);
      expect(
        ScanPlan.from({
          'radar': null,
          'mesh': ['x'],
        })!.services,
        isNull,
      );
    });

    test('solo filtros → unión ordenada', () {
      expect(
        ScanPlan.from({
          'mesh': ['b'],
          'otro': ['a', 'b'],
        })!.services,
        ['a', 'b'],
      );
    });
  });
}
