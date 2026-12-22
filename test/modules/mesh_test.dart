import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:centinela/core/ble_scan_hub.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/geo.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/modules/intel/intel_module.dart';
import 'package:centinela/modules/mesh/contacts.dart';
import 'package:centinela/modules/mesh/fragments.dart';
import 'package:centinela/modules/mesh/mesh_module.dart';
import 'package:centinela/modules/mesh/packet.dart';
import 'package:centinela/modules/mesh/packet_store.dart';
import 'package:centinela/modules/mesh/personal_keys.dart';
import 'package:centinela/modules/mesh/router.dart';
import 'package:centinela/core/key_value_store.dart';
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

  /// Se encuentran (p. ej. alguien llega caminando): enlace + aviso de vecino nuevo.
  void meet(String a, String b) {
    link(a, b);
    nodes[a]!._joined.add(b);
    nodes[b]!._joined.add(a);
  }
}

class _FakeTransport implements PeerAwareTransport {
  _FakeTransport(this.id, this.air);
  final String id;
  final _Air air;
  final _in = StreamController<({String peer, Uint8List frame})>.broadcast();
  final _peers = StreamController<int>.broadcast();
  final _joined = StreamController<String>.broadcast();

  @override
  Stream<({String peer, Uint8List frame})> get incoming => _in.stream;
  @override
  Stream<int> get peerCount => _peers.stream;
  @override
  Stream<String> get peerJoined => _joined.stream;
  @override
  Iterable<String> get peers => air.links[id] ?? const <String>{};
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

  @override
  Future<void> sendTo(String peer, Uint8List frame) async {
    if (!(air.links[id]?.contains(peer) ?? false)) return;
    air.framesOnAir++;
    air.nodes[peer]!._in.add((peer: id, frame: frame));
  }

  /// Inyecta una trama como si la enviara [from] (para simular atacantes).
  void inject(String from, Uint8List frame) => _in.add((peer: from, frame: frame));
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

/// Deja correr las tareas pendientes (criptografía, reenvíos…).
Future<void> _settle() async {
  for (var i = 0; i < 4; i++) {
    await pumpEventQueue(times: 50);
  }
}

/// Un móvil simulado con su malla.
class _Phone {
  _Phone(
    _Air air,
    String airId,
    this.nodeId,
    String name, {
    KeyValueStore? storage,
    bool intel = false,
    DateTime Function()? clock,
  }) : storage = storage ?? MemoryStore() {
    mesh = MeshModule(
      transport: air.node(airId),
      identity: _MemIdentity(nodeId, name),
      keys: _MemKeys(),
      storage: this.storage,
      deriveKey: _fastDerive,
    );
    host = ModuleHost(modules: [if (intel) IntelModule(), mesh], clock: clock);
  }

  final String nodeId;
  final KeyValueStore storage;
  late final MeshModule mesh;
  late final ModuleHost host;

  void say(String text) => host.bus.publish(MeshSendText(source: 'ui', at: DateTime.now(), text: text));
  MeshMessage? get lastMessage => host.blackboard.latest<MeshMessage>();
  List<MeshMessage> get messages => host.blackboard.recent<MeshMessage>();
}

void main() {
  SharedPreferences.setMockInitialValues({});

  group('MeshPacket v2', () {
    test('ida y vuelta conserva todo', () {
      final p = MeshPacket.create(PacketType.text, 'a1b2c3d4', {'n': 'Ana', 't': 'Hola ñandú 🌲'});
      final d = MeshPacket.decode(p.encode())!;
      expect(d.type, PacketType.text);
      expect(d.id, p.id);
      expect(d.origin, 'a1b2c3d4');
      expect(d.ttl, MeshPacket.defaultTtl);
      expect(d.body['t'], 'Hola ñandú 🌲');
      expect(d.recipient, isNull);
      expect(d.isSigned, isFalse);
    });

    test('destinatario y firma viajan y se recuperan', () async {
      final keys = await PersonalKeys.fromSeed(List.generate(64, (i) => i));
      final p = await keys.sign(MeshPacket.create(PacketType.text, 'a1b2c3d4', {'t': 'x'}, recipient: 'deadbeef'));
      final d = MeshPacket.decode(p.encode())!;
      expect(d.recipient, 'deadbeef');
      expect(d.signerKey, keys.signingKey);
      expect(await PersonalKeys.verify(d), isTrue);
    });

    test('basura o versión desconocida → null, nunca excepción', () {
      expect(MeshPacket.decode(Uint8List.fromList([1, 2, 3])), isNull);
      final bad = MeshPacket.create(PacketType.text, 'a1b2c3d4', {'t': 'x'}).encode()..[0] = 99;
      expect(MeshPacket.decode(bad), isNull);
      // Dice estar firmado pero le faltan bytes.
      final cut = MeshPacket.create(PacketType.text, 'a1b2c3d4', {'t': 'x'}).encode()..[4] = MeshPacket.flagSigned;
      expect(MeshPacket.decode(cut), isNull);
    });

    test('rechaza mensajes demasiado largos', () {
      final p = MeshPacket.create(PacketType.text, 'a1b2c3d4', {'t': 'x' * 1300});
      expect(p.encode, throwsArgumentError);
    });

    test('un TTL inflado se recorta al reenviar (nadie puede inundar más allá de 7)', () {
      final p = MeshPacket.create(PacketType.text, 'a1b2c3d4', {'t': 'x'}, ttl: 200);
      expect(p.relayed().ttl, MeshPacket.defaultTtl - 1);
    });
  });

  group('Firma personal', () {
    test('cambiar cualquier cosa salvo ttl y saltos invalida la firma', () async {
      final keys = await PersonalKeys.fromSeed(List.generate(64, (i) => i));
      final p = await keys.sign(MeshPacket.create(PacketType.text, 'a1b2c3d4', {'t': 'Subid al collado'}));
      expect(await PersonalKeys.verify(MeshPacket.decode(p.relayed().relayed().encode())!), isTrue);

      final wire = p.encode();
      final tampered = Uint8List.fromList(wire)..[wire.length - 3] ^= 1; // un bit del texto
      expect(await PersonalKeys.verify(MeshPacket.decode(tampered)!), isFalse);
      final otherOrigin = Uint8List.fromList(wire)..[13] ^= 1;
      expect(await PersonalKeys.verify(MeshPacket.decode(otherOrigin)!), isFalse);
    });

    test('un mensaje privado solo lo abre su destinatario', () async {
      final ana = await PersonalKeys.fromSeed(List.generate(64, (i) => i));
      final beto = await PersonalKeys.fromSeed(List.generate(64, (i) => 200 - i));
      final p = MeshPacket.create(PacketType.direct, 'a1b2c3d4', {'t': 'Solo para ti'}, recipient: 'b0b0b0b0');
      final sealed = await PersonalKeys.sealFor(beto.agreementKey, p.payload, p.addressedHeader());
      expect(utf8.decode(sealed, allowMalformed: true), isNot(contains('Solo para ti')));
      expect(utf8.decode((await beto.openForMe(sealed, p.addressedHeader()))!), contains('Solo para ti'));
      expect(await ana.openForMe(sealed, p.addressedHeader()), isNull);
      // Reutilizarlo en otro paquete (otra cabecera) no funciona.
      final other = MeshPacket.create(PacketType.direct, 'a1b2c3d4', {}, recipient: 'b0b0b0b0');
      expect(await beto.openForMe(sealed, other.addressedHeader()), isNull);
    });

    test('código de identidad estable y legible', () async {
      final k = await PersonalKeys.fromSeed(List.generate(64, (i) => i));
      expect(k.code, matches(RegExp(r'^[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}$')));
      expect((await PersonalKeys.fromSeed(List.generate(64, (i) => i))).code, k.code);
    });
  });

  group('Libreta de contactos (confianza en el primer uso)', () {
    test('fija la primera clave y avisa si cambia', () {
      final book = ContactBook();
      final good = Uint8List.fromList(List.filled(32, 1));
      final evil = Uint8List.fromList(List.filled(32, 2));
      final t0 = DateTime(2026);
      expect(book.observe('aaaaaaaa', good, at: t0, hops: 1, name: 'Ana'), Trust.fresh);
      expect(book.observe('aaaaaaaa', good, at: t0, hops: 2), Trust.known);
      expect(book.observe('aaaaaaaa', evil, at: t0, hops: 1, name: 'Ana (falsa)'), Trust.changed);
      expect(book['aaaaaaaa']!.name, 'Ana'); // el impostor no cambia nada
      expect(book['aaaaaaaa']!.keyChanged, isTrue);
      book.acceptNewKey('aaaaaaaa');
      expect(book.observe('aaaaaaaa', evil, at: t0, hops: 1), Trust.known);
      // Sobrevive a guardar y cargar.
      final again = ContactBook.fromJson(book.toJson());
      expect(again['aaaaaaaa']!.signingKey, evil);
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

    test('RUTA DIRECTA: lo dirigido va solo por el camino aprendido', () async {
      // A ─ B ─ C, y D colgando de B: D no debe recibir lo que A manda a C.
      final air = _Air();
      final r = {for (final id in ['A', 'B', 'C', 'D']) id: MeshRouter(air.node(id), nodeId: '${id.toLowerCase()}0000000')};
      air
        ..link('A', 'B')
        ..link('B', 'C')
        ..link('B', 'D');
      final atC = <MeshPacket>[], atD = <MeshPacket>[];
      r['C']!.delivered.listen(atC.add);
      r['D']!.delivered.listen(atD.add);
      for (final x in r.values) {
        await x.start();
      }
      await r['C']!.send(PacketType.text, {'t': 'aquí C'}); // todos aprenden por dónde llega C
      await pumpEventQueue();
      expect(r['A']!.nextHopTo('c0000000'), 'B');
      atD.clear();

      await r['A']!.sendPacket(
        MeshPacket.create(PacketType.direct, 'a0000000', {'t': 'solo para C'}, recipient: 'c0000000'),
      );
      await pumpEventQueue();
      expect(atC.last.body['t'], 'solo para C');
      expect(atD, isEmpty);
      expect(r['A']!.routedCount, 1);
      expect(r['B']!.routedCount, 1);
    });

    test('sin ruta conocida, lo dirigido se inunda (como siempre)', () async {
      final air = _Air();
      final a = MeshRouter(air.node('A'), nodeId: 'a0000000');
      final b = MeshRouter(air.node('B'), nodeId: 'b0000000');
      air.link('A', 'B');
      final atB = <MeshPacket>[];
      b.delivered.listen(atB.add);
      await a.start();
      await b.start();
      await a.sendPacket(MeshPacket.create(PacketType.direct, 'a0000000', {}, recipient: 'c0000000'));
      await pumpEventQueue();
      expect(atB, hasLength(1));
      expect(a.routedCount, 0);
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

    test('un TTL inflado por un atacante tampoco pasa de 7 saltos', () async {
      final air = _Air();
      final routers = [for (var i = 0; i < 12; i++) MeshRouter(air.node('N$i'), nodeId: '0000000${i.toRadixString(16)}')];
      for (var i = 0; i < 11; i++) {
        air.link('N$i', 'N${i + 1}');
      }
      final reached = <int>{};
      for (var i = 0; i < 12; i++) {
        routers[i].delivered.listen((_) => reached.add(i));
        await routers[i].start();
      }
      await routers[0].sendPacket(MeshPacket.create(PacketType.text, '00000000', {'t': 'x'}, ttl: 255));
      await pumpEventQueue();
      expect(reached.reduce(max), lessThanOrEqualTo(8));
    });

    test('inundación gestionada: en una zona densa muchos se callan', () async {
      final air = _Air();
      final ids = [for (var i = 0; i < 6; i++) 'N$i'];
      final routers = [
        for (final (i, id) in ids.indexed)
          MeshRouter(
            air.node(id),
            nodeId: '0000000$i',
            relayJitter: const Duration(milliseconds: 80),
            suppressAfter: 1,
            random: Random(i + 1),
          ),
      ];
      for (var i = 0; i < ids.length; i++) {
        for (var j = i + 1; j < ids.length; j++) {
          air.link(ids[i], ids[j]);
        }
      }
      final counts = List.filled(ids.length, 0);
      for (final (i, r) in routers.indexed) {
        r.delivered.listen((_) => counts[i]++);
        await r.start();
      }
      await routers[0].send(PacketType.text, {'t': 'x'});
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(counts, [0, 1, 1, 1, 1, 1]); // todos lo reciben, una vez
      final suppressed = routers.fold(0, (a, r) => a + r.suppressedCount);
      expect(suppressed, greaterThanOrEqualTo(3)); // y la mayoría no hizo falta que lo repitiera
      for (final r in routers) {
        await r.stop();
      }
    });

    test('GUARDAR Y LLEVAR: un mensaje llega a quien aparece después', () async {
      final air = _Air();
      final a = MeshRouter(air.node('A'), nodeId: 'aaaaaaaa', store: PacketStore());
      final b = MeshRouter(air.node('B'), nodeId: 'bbbbbbbb', store: PacketStore());
      final atB = <MeshPacket>[];
      b.delivered.listen(atB.add);
      await a.start();
      await b.start();

      await a.send(PacketType.text, {'t': 'Estamos en la cabaña'}); // nadie al alcance
      await pumpEventQueue();
      expect(atB, isEmpty);

      air.meet('A', 'B'); // B llega caminando
      await pumpEventQueue();
      expect(atB.single.body['t'], 'Estamos en la cabaña');
      expect(atB.single.ttl, MeshPacket.defaultTtl - 1); // TTL renovado: se difunde en el grupo de B
      expect(a.syncedOut, 1);

      // Volver a encontrarse no repite nada.
      air.meet('A', 'B');
      await pumpEventQueue();
      expect(atB, hasLength(1));
    });

    test('la presencia (efímera) no se guarda ni se lleva a otros', () async {
      final air = _Air();
      final store = PacketStore();
      final a = MeshRouter(air.node('A'), nodeId: 'aaaaaaaa', store: store);
      await a.start();
      await a.sendPacket(MeshPacket.create(PacketType.announce, 'aaaaaaaa', {'n': 'Ana'}, ephemeral: true));
      expect(store.length, 0);
      final wire = MeshPacket.create(PacketType.announce, 'aaaaaaaa', {}, ephemeral: true).encode();
      expect(MeshPacket.decode(wire)!.ephemeral, isTrue);
    });

    test('el cartero: A → (B camina) → C, sin estar nunca A y C cerca', () async {
      final air = _Air();
      final routers = {
        for (final id in ['A', 'B', 'C']) id: MeshRouter(air.node(id), nodeId: '${id.toLowerCase()}0000000', store: PacketStore()),
      };
      final atC = <MeshPacket>[];
      routers['C']!.delivered.listen(atC.add);
      for (final r in routers.values) {
        await r.start();
      }
      await routers['A']!.send(PacketType.text, {'t': 'El puente está cortado'});
      air.meet('A', 'B');
      await pumpEventQueue();
      air.links.clear(); // B se va
      air.meet('B', 'C'); // y llega al grupo de C
      await pumpEventQueue();
      expect(atC.single.body['t'], 'El puente está cortado');
    });

    test('historial: lo guardado se vuelve a entregar al arrancar', () async {
      final air = _Air();
      final store = PacketStore();
      final a = MeshRouter(air.node('A'), nodeId: 'aaaaaaaa', store: store);
      await a.start();
      await a.send(PacketType.text, {'t': 'primero'});
      await a.stop();

      final again = MeshRouter(air.node('A2'), nodeId: 'aaaaaaaa', store: PacketStore.fromJson(store.toJson(), DateTime.now()));
      final got = <MeshPacket>[];
      again.delivered.listen(got.add);
      await again.start();
      await pumpEventQueue();
      expect(got.single.body['t'], 'primero');
      expect(got.single.replayed, isTrue);
    });
  });

  group('Geo', () {
    test('describe distancia y rumbo en palabras', () {
      const base = GeoPoint(42.5, 1.5);
      expect(Geo.relative(base, const GeoPoint(42.5, 1.5)), 'a tu lado');
      expect(Geo.relative(base, const GeoPoint(42.5076, 1.5)), 'a 850 m al N de ti');
      expect(Geo.relative(base, const GeoPoint(42.48, 1.5)), 'a 2,2 km al S de ti');
    });
  });

  group('Filtro Bloom', () {
    test('sin falsos negativos y pocos falsos positivos', () {
      final bloom = IdBloom(Uint8List.fromList([1, 2, 3, 4]));
      final ids = [for (var i = 0; i < 300; i++) MeshPacket.randomHex(8)];
      ids.forEach(bloom.add);
      expect(ids.every(bloom.mightContain), isTrue);
      final others = [for (var i = 0; i < 2000; i++) MeshPacket.randomHex(8)];
      final fp = others.where(bloom.mightContain).length / others.length;
      expect(fp, lessThan(0.02));
      expect(IdBloom.fromBytes(bloom.toBytes())!.mightContain(ids.first), isTrue);
    });
  });

  group('MeshModule (cooperación entre móviles)', () {
    late _Air air;
    late _Phone a, b;

    setUp(() async {
      air = _Air();
      a = _Phone(air, 'A', 'aaaaaaaa', 'Ana', intel: true);
      b = _Phone(air, 'B', 'bbbbbbbb', 'Beto', intel: true);
      air.link('A', 'B');
      await a.host.startAll();
      await b.host.startAll();
      await a.mesh.announce(); // B arrancó después: que conozca a A
      await _settle();
    });

    tearDown(() async {
      await a.host.dispose();
      await b.host.dispose();
    });

    test('un texto escrito en A aparece en B con su autor', () async {
      a.say('  Estoy en el refugio  ');
      await _settle();

      final got = b.lastMessage!;
      expect(got.text, 'Estoy en el refugio');
      expect(got.fromName, 'Ana');
      expect(got.outgoing, isFalse);
      expect(got.verified, isTrue);
      expect(a.lastMessage!.outgoing, isTrue);
    });

    test('✓✓ A sabe que B lo ha recibido', () async {
      a.say('¿Me oís?');
      await _settle();
      final sent = a.lastMessage!;
      final acks = a.host.blackboard.recent<MeshDelivered>().where((d) => d.messageId == sent.id);
      expect(acks.single.byName, 'Beto');
    });

    test('una alerta de tormenta en A se convierte en alerta en B, sin bucle de vuelta', () async {
      a.host.bus.publish(
        PressureTrend(source: 't', at: DateTime.now(), currentHPa: 1000, changePer3h: -7, windowMinutes: 90),
      );
      await _settle();

      final inB = b.host.blackboard.recent<Alert>();
      expect(inB.single.title, 'Ana: Tormenta fuerte probable');
      expect(inB.single.level, AlertLevel.critical);
      // A no recibe de vuelta su propia alerta reenviada por B.
      expect(a.host.blackboard.recent<Alert>().length, 1);
    });

    test('cambiar el nombre se aplica a los siguientes mensajes', () async {
      a.host.bus.publish(MeshSetName(source: 'ui', at: DateTime.now(), name: 'Ana G.'));
      await _settle();
      a.say('hola');
      await _settle();
      expect(b.lastMessage!.fromName, 'Ana G.');
    });

    test('cada uno ve al otro en sus contactos, con su código de identidad', () async {
      final contacts = b.host.blackboard.latest<MeshContacts>()!.contacts;
      final ana = contacts.singleWhere((c) => c.nodeId == 'aaaaaaaa');
      expect(ana.name, 'Ana');
      expect(ana.canMessage, isTrue);
      expect(ana.code, a.mesh.personalKeys!.code);
      expect(a.host.blackboard.latest<MeshIdentity>()!.personalCode, a.mesh.personalKeys!.code);
    });

    test('SOS: llega como alerta crítica y se puede cancelar', () async {
      a.host.bus.publish(MeshSos(source: 'ui', at: DateTime.now(), active: true, note: 'Tobillo roto en la cascada'));
      await _settle();
      final sos = b.host.blackboard.recent<Alert>().single;
      expect(sos.level, AlertLevel.critical);
      expect(sos.title, 'Ana: SOS');
      expect(sos.body, contains('Tobillo roto'));
      expect(a.host.blackboard.latest<MeshSosState>()!.active, isTrue);

      a.host.bus.publish(MeshSos(source: 'ui', at: DateTime.now(), active: false));
      await _settle();
      expect(a.host.blackboard.latest<MeshSosState>()!.active, isFalse);
      expect(b.host.blackboard.latest<PeerAlert>()!.title, 'SOS cancelado');
    });

    test('UBICACIÓN: con "compartir" activo, B ve dónde está A', () async {
      a.host.bus
        ..publish(MeshShareLocation(source: 'ui', at: DateTime.now(), enabled: true))
        ..publish(LocationFix(source: 'gps', at: DateTime.now(), point: const GeoPoint(42.5, 1.5), accuracyM: 8));
      await _settle();
      final pos = b.host.blackboard.latest<PeerPosition>()!;
      expect(pos.fromName, 'Ana');
      expect(pos.point.lat, closeTo(42.5, 1e-5));
      expect(pos.accuracyM, 8);
      expect(a.host.blackboard.latest<MeshIdentity>()!.sharingLocation, isTrue);

      // Moverse 5 m no reenvía; 100 m, sí (pasados 30 s, el mínimo entre envíos).
      final before = b.host.blackboard.recent<PeerPosition>().length;
      a.host.bus.publish(LocationFix(source: 'gps', at: DateTime.now(), point: const GeoPoint(42.50004, 1.5), accuracyM: 8));
      await _settle();
      expect(b.host.blackboard.recent<PeerPosition>().length, before);
    });

    test('UBICACIÓN: sin "compartir" no se envía nada', () async {
      a.host.bus.publish(LocationFix(source: 'gps', at: DateTime.now(), point: const GeoPoint(42.5, 1.5), accuracyM: 8));
      await _settle();
      expect(b.host.blackboard.latest<PeerPosition>(), isNull);
    });

    test('posiciones y ✓✓ del grupo no llenan el almacén (los mensajes no se pierden)', () async {
      a.host.bus.publish(MeshShareLocation(source: 'ui', at: DateTime.now(), enabled: true));
      a.host.bus.publish(
        LocationFix(source: 'gps', at: DateTime.now(), point: const GeoPoint(42.5, 1.5), accuracyM: 8),
      );
      a.say('Seguimos por la pista');
      await _settle();
      expect(b.host.blackboard.latest<PeerPosition>(), isNotNull);
      expect(a.host.blackboard.recent<MeshDelivered>(), isNotEmpty);
      // Se guardan el texto y la posición, pero no la confirmación.
      expect(a.mesh.router!.store!.length, 2);
      expect(b.mesh.router!.store!.length, 2);
    });

    test('de cada persona solo se lleva su última posición', () async {
      final store = PacketStore();
      for (var i = 0; i < 5; i++) {
        final p = MeshPacket.create(
          PacketType.position,
          'aaaaaaaa',
          {'la': 42.0 + i / 100, 'lo': 1.5},
          now: DateTime(2026, 12, 17, 10, i),
          latestOnly: true,
        );
        store.add(p.id, p.encode(), DateTime(2026, 12, 17, 10, i));
      }
      final other = MeshPacket.create(PacketType.position, 'bbbbbbbb', {'la': 1, 'lo': 1}, latestOnly: true);
      store.add(other.id, other.encode(), DateTime(2026, 12, 17, 10));
      // Una copia vieja que llega tarde (sincronización) no sustituye a la nueva.
      final stale = MeshPacket.create(
        PacketType.position,
        'aaaaaaaa',
        {'la': 40, 'lo': 1.5},
        now: DateTime(2026, 12, 17, 9),
        latestOnly: true,
      );
      store.add(stale.id, stale.encode(), DateTime(2026, 12, 17, 11));
      expect(store.length, 2);
      final mine = store.oldestFirst.map((s) => MeshPacket.decode(s.wire)!).firstWhere((p) => p.origin == 'aaaaaaaa');
      expect(mine.body['la'], closeTo(42.04, 1e-9));
      expect(mine.latestOnly, isTrue);
    });

    test('una alerta local con un texto enorme se recorta y llega igual', () async {
      a.host.bus.publish(
        Alert(
          source: 'x',
          at: DateTime.now(),
          ruleId: 'x',
          level: AlertLevel.warning,
          title: 'T' * 500,
          body: 'Crecida del río. ' * 200,
        ),
      );
      await _settle();
      final got = b.host.blackboard.latest<PeerAlert>()!;
      expect(got.title.length, 80);
      expect(got.body.length, lessThanOrEqualTo(MeshModule.maxTextLength));
      expect(got.body, startsWith('Crecida del río.'));
    });

    test('si se para y vuelve a arrancar con el SOS puesto, sigue pidiendo ayuda', () async {
      a.host.bus.publish(MeshSos(source: 'ui', at: DateTime.now(), active: true));
      await _settle();
      final before = a.host.blackboard.latest<MeshSosState>()!.sentCount;
      await a.host.stopAll();
      await a.host.startAll();
      await _settle();
      final state = a.host.blackboard.latest<MeshSosState>()!;
      expect(state.active, isTrue);
      expect(state.sentCount, before + 1);
    });

    test('el SOS lleva la posición y dice a qué distancia y rumbo está', () async {
      b.host.bus.publish(LocationFix(source: 'gps', at: DateTime.now(), point: const GeoPoint(42.5, 1.5), accuracyM: 5));
      a.host.bus.publish(LocationFix(source: 'gps', at: DateTime.now(), point: const GeoPoint(42.509, 1.5), accuracyM: 5));
      await _settle();
      a.host.bus.publish(MeshSos(source: 'ui', at: DateTime.now(), active: true));
      await _settle();
      final sos = b.host.blackboard.latest<PeerAlert>()!;
      expect(sos.point, isNotNull);
      expect(sos.body, contains('Está a 1,0 km al N de ti'));
      expect(b.host.blackboard.latest<PeerPosition>()!.sos, isTrue);
    });

    test('PASE DE LISTA: B contesta y A ve quién está bien y quién no', () async {
      a.host.bus.publish(MeshRollCall(source: 'ui', at: DateTime.now()));
      await _settle();
      final state = a.host.blackboard.latest<MeshRollCallState>()!;
      expect(state.asked.map((c) => c.name), ['Beto']);
      final req = b.host.blackboard.latest<MeshRollCallRequest>()!;
      expect(req.fromName, 'Ana');

      b.host.bus.publish(
        MeshRollCallAnswer(source: 'ui', at: DateTime.now(), requestId: req.requestId, toNode: req.fromNode, ok: false),
      );
      await _settle();
      final reply = a.host.blackboard.latest<MeshRollCallReply>()!;
      expect(reply.requestId, state.requestId);
      expect(reply.byName, 'Beto');
      expect(reply.ok, isFalse);
    });

    test('un impostor que se hace pasar por Ana queda marcado', () async {
      final impostor = await PersonalKeys.fromSeed(List.filled(64, 9));
      final fake = await impostor.sign(
        MeshPacket.create(PacketType.text, 'aaaaaaaa', {'n': 'Ana', 't': 'Venid todos al río'}),
      );
      air.nodes['B']!.inject('X', fake.encode());
      await _settle();
      expect(b.lastMessage!.text, 'Venid todos al río');
      expect(b.lastMessage!.verified, isFalse);
      final ana = b.host.blackboard.latest<MeshContacts>()!.contacts.singleWhere((c) => c.nodeId == 'aaaaaaaa');
      expect(ana.keyChanged, isTrue);
    });

    test('un mensaje sin firma se ignora', () async {
      final before = b.mesh.rejectedCount;
      air.nodes['B']!.inject(
        'X',
        MeshPacket.create(PacketType.text, 'aaaaaaaa', {'n': 'Ana', 't': 'sin firma'}).encode(),
      );
      await _settle();
      expect(b.messages.where((m) => m.text == 'sin firma'), isEmpty);
      expect(b.mesh.rejectedCount, before + 1);
    });
  });

  group('Mensajes privados', () {
    // A ─ C ─ B: C reenvía pero no puede leer lo que A escribe a B.
    late _Air air;
    late Map<String, _Phone> p;

    setUp(() async {
      air = _Air();
      p = {
        'A': _Phone(air, 'A', 'aaaaaaaa', 'Ana'),
        'B': _Phone(air, 'B', 'bbbbbbbb', 'Beto'),
        'C': _Phone(air, 'C', 'cccccccc', 'Ciro'),
      };
      air
        ..link('A', 'C')
        ..link('C', 'B');
      for (final ph in p.values) {
        await ph.host.startAll();
      }
      for (final ph in p.values) {
        await ph.mesh.announce();
      }
      await _settle();
    });

    tearDown(() async {
      for (final ph in p.values) {
        await ph.host.dispose();
      }
    });

    test('solo B lo lee, aunque pase por C; y A recibe la confirmación', () async {
      p['A']!.host.bus.publish(MeshSendDirect(source: 'ui', at: DateTime.now(), toNode: 'bbbbbbbb', text: 'Te espero en el coche'));
      await _settle();

      final got = p['B']!.lastMessage!;
      expect(got.text, 'Te espero en el coche');
      expect(got.isPrivate, isTrue);
      expect(got.fromName, 'Ana');
      expect(got.hops, 2);
      expect(p['C']!.messages, isEmpty);

      final sent = p['A']!.lastMessage!;
      expect(sent.toName, 'Beto');
      expect(p['A']!.host.blackboard.recent<MeshDelivered>().single.messageId, sent.id);
      // El privado y su confirmación van por la ruta aprendida, sin inundar.
      expect(p['A']!.mesh.router!.routedCount, greaterThan(0));
      expect(p['B']!.mesh.router!.routedCount, greaterThan(0));
    });
  });

  group('Aviso si no respondo', () {
    test('avisa 10 min antes y, si no confirma, envía un SOS con su posición', () async {
      final air = _Air();
      var now = DateTime.now();
      final a = _Phone(air, 'A', 'aaaaaaaa', 'Ana', clock: () => now);
      final b = _Phone(air, 'B', 'bbbbbbbb', 'Beto');
      air.link('A', 'B');
      await a.host.startAll();
      await b.host.startAll();
      a.host.bus
        ..publish(LocationFix(source: 'gps', at: now, point: const GeoPoint(42.5, 1.5), accuracyM: 5))
        ..publish(MeshCheckIn(source: 'ui', at: now, interval: const Duration(minutes: 30)));
      await _settle();
      expect(a.host.blackboard.latest<MeshCheckInState>()!.armed, isTrue);

      now = now.add(const Duration(minutes: 21));
      await a.mesh.checkInTick();
      await _settle();
      expect(a.host.blackboard.latest<Alert>()!.title, 'Confirma que estás bien');
      expect(b.host.blackboard.latest<PeerAlert>(), isNull); // aún no

      now = now.add(const Duration(minutes: 10));
      a.host.bus.publish(LocationFix(source: 'gps', at: now, point: const GeoPoint(42.5, 1.5), accuracyM: 5));
      await _settle();
      await a.mesh.checkInTick();
      await _settle();
      expect(a.host.blackboard.latest<MeshSosState>()!.active, isTrue);
      expect(a.host.blackboard.latest<MeshCheckInState>()!.fired, isTrue);
      final sos = b.host.blackboard.latest<PeerAlert>()!;
      expect(sos.title, 'SOS');
      expect(sos.body, contains('Aviso automático'));
      expect(sos.point, isNotNull);
      await a.host.dispose();
      await b.host.dispose();
    });

    test('confirmar "Estoy bien" aplaza el plazo', () async {
      final air = _Air();
      var now = DateTime.now();
      final a = _Phone(air, 'A', 'aaaaaaaa', 'Ana', clock: () => now);
      await a.host.startAll();
      a.host.bus.publish(MeshCheckIn(source: 'ui', at: now, interval: const Duration(hours: 1)));
      await _settle();
      now = now.add(const Duration(minutes: 50));
      a.host.bus.publish(MeshCheckIn(source: 'ui', at: now, interval: const Duration(hours: 1)));
      await _settle();
      now = now.add(const Duration(minutes: 30)); // 80 min desde el primero, 30 desde la confirmación
      await a.mesh.checkInTick();
      await _settle();
      expect(a.host.blackboard.latest<MeshSosState>(), isNull);
      expect(a.host.blackboard.latest<MeshCheckInState>()!.deadline, now.add(const Duration(minutes: 30)));
      await a.host.dispose();
    });

    test('si el plazo vence con la app cerrada, el SOS sale al abrirla', () async {
      final air = _Air();
      final storage = MemoryStore();
      var now = DateTime.now();
      final a = _Phone(air, 'A', 'aaaaaaaa', 'Ana', storage: storage, clock: () => now);
      await a.host.startAll();
      a.host.bus.publish(MeshCheckIn(source: 'ui', at: now, interval: const Duration(minutes: 30)));
      await _settle();
      await a.host.dispose();

      now = now.add(const Duration(minutes: 40));
      final again = _Phone(air, 'A2', 'aaaaaaaa', 'Ana', storage: storage, clock: () => now);
      await again.host.startAll();
      await _settle();
      expect(again.host.blackboard.latest<MeshSosState>()!.active, isTrue);
      await again.host.dispose();
    });
  });

  group('Historial y guardar y llevar (módulo)', () {
    test('al reabrir la app se recupera la conversación, sin volver a avisar', () async {
      final air = _Air();
      final storage = MemoryStore();
      final a = _Phone(air, 'A', 'aaaaaaaa', 'Ana', storage: storage);
      await a.host.startAll();
      a.say('Salimos a las 7');
      await _settle();
      await a.host.dispose();

      final again = _Phone(air, 'A2', 'aaaaaaaa', 'Ana', storage: storage);
      await again.host.startAll();
      await _settle();
      final m = again.lastMessage!;
      expect(m.text, 'Salimos a las 7');
      expect(m.outgoing, isTrue);
      expect(m.historic, isTrue);
      // La identidad personal también sobrevive.
      expect(again.mesh.personalKeys!.code, isNotEmpty);
      await again.host.dispose();
    });

    test('quien llega más tarde recibe lo que se dijo antes', () async {
      final air = _Air();
      final a = _Phone(air, 'A', 'aaaaaaaa', 'Ana');
      final b = _Phone(air, 'B', 'bbbbbbbb', 'Beto');
      await a.host.startAll();
      await b.host.startAll();
      a.say('Vamos hacia el norte');
      await _settle();
      expect(b.messages, isEmpty);

      air.meet('A', 'B');
      await _settle();
      expect(b.lastMessage!.text, 'Vamos hacia el norte');
      // Y la confirmación vuelve a A.
      expect(a.host.blackboard.recent<MeshDelivered>().single.byName, 'Beto');
      await a.host.dispose();
      await b.host.dispose();
    });
  });

  group('Cifrado del grupo', () {
    // A ─ C ─ B, y D colgando de C. A y B comparten clave; C no tiene; D tiene otra.
    late _Air air;
    late Map<String, _Phone> phones;

    setUp(() async {
      air = _Air();
      phones = {
        for (final (id, name) in [('A', 'Ana'), ('B', 'Beto'), ('C', 'Ciro'), ('D', 'Dani')])
          id: _Phone(air, id, id.toLowerCase() * 8, name),
      };
      air
        ..link('A', 'C')
        ..link('C', 'B')
        ..link('C', 'D');
      for (final p in phones.values) {
        await p.host.startAll();
      }
      void key(String id, String phrase) =>
          phones[id]!.host.bus.publish(MeshSetKey(source: 'ui', at: DateTime.now(), passphrase: phrase));
      key('A', 'lobo río 7');
      key('B', '  Lobo  Río 7 ');
      key('D', 'otra clave');
      await _settle();
    });

    tearDown(() async {
      for (final p in phones.values) {
        await p.host.dispose();
      }
    });

    test('mismo código de clave en A y B; sin clave en C', () {
      final fp = phones['A']!.host.blackboard.latest<MeshIdentity>()!.keyFingerprint;
      expect(fp, isNotNull);
      expect(phones['B']!.host.blackboard.latest<MeshIdentity>()!.keyFingerprint, fp);
      expect(phones['D']!.host.blackboard.latest<MeshIdentity>()!.keyFingerprint, isNot(fp));
      expect(phones['C']!.host.blackboard.latest<MeshIdentity>()!.keyFingerprint, isNull);
    });

    test('B lo lee aunque pase por C, que no tiene la clave ni lo puede leer', () async {
      phones['A']!.say('Bajad por la pista');
      await _settle();
      expect(phones['B']!.lastMessage!.text, 'Bajad por la pista');
      expect(phones['B']!.lastMessage!.hops, 2);
      expect(phones['C']!.messages, isEmpty);
      expect(phones['D']!.messages, isEmpty);
      expect(phones['C']!.mesh.rejectedCount, greaterThan(0));
      expect(phones['D']!.mesh.rejectedCount, greaterThan(0));
    });

    test('quien no tiene la clave ni siquiera sabe quién habla', () async {
      phones['A']!.say('hola');
      await _settle();
      final cContacts = phones['C']!.host.blackboard.latest<MeshContacts>()!.contacts;
      expect(cContacts.where((c) => c.nodeId == 'aaaaaaaa'), isEmpty);
    });

    test('con clave, un mensaje o alerta sin cifrar (posible falso) se ignora', () async {
      phones['C']!.say('Venid al río');
      await _settle();
      expect(phones['B']!.messages, isEmpty);
      expect(phones['A']!.messages.where((m) => !m.outgoing), isEmpty);
      expect(phones['B']!.mesh.rejectedCount, greaterThan(0));
    });

    test('quitar la clave vuelve a los mensajes sin cifrar', () async {
      phones['A']!.host.bus.publish(MeshSetKey(source: 'ui', at: DateTime.now(), passphrase: null));
      await _settle();
      expect(phones['A']!.host.blackboard.latest<MeshIdentity>()!.keyFingerprint, isNull);
      phones['A']!.say('hola');
      await _settle();
      expect(phones['C']!.lastMessage!.text, 'hola');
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

  group('Arreglos de seguridad', () {
    test('cambiar "efímero" o "solo el último" por el camino invalida la firma', () async {
      final keys = await PersonalKeys.fromSeed(List.generate(64, (i) => i));
      final p = await keys.sign(MeshPacket.create(PacketType.text, 'a1b2c3d4', {'t': 'Subid al collado'}));
      final wire = p.encode();
      expect(await PersonalKeys.verify(MeshPacket.decode(wire)!), isTrue);
      for (final flag in [MeshPacket.flagEphemeral, MeshPacket.flagLatestOnly]) {
        final forged = Uint8List.fromList(wire)..[4] |= flag;
        final d = MeshPacket.decode(forged)!;
        expect(await PersonalKeys.verify(d), isFalse, reason: 'flag $flag');
      }
      // Y uno firmado con "solo el último" sigue siendo válido tal cual.
      final pos = await keys.sign(MeshPacket.create(PacketType.position, 'a1b2c3d4', {'la': 1, 'lo': 2}, latestOnly: true));
      final d = MeshPacket.decode(pos.encode())!;
      expect(d.latestOnly, isTrue);
      expect(await PersonalKeys.verify(d), isTrue);
    });

    test('el almacén limita lo que ocupa cada autor', () {
      final store = PacketStore(capacity: 50, perOrigin: 5);
      final t0 = DateTime.now();
      for (var i = 0; i < 20; i++) {
        final p = MeshPacket.create(PacketType.text, 'eeeeeeee', {'t': '$i'});
        store.add(p.id, p.encode(), t0.add(Duration(seconds: i)));
      }
      final ana = MeshPacket.create(PacketType.text, 'aaaaaaaa', {'t': 'Ana'});
      store.add(ana.id, ana.encode(), t0);
      expect(store.length, 6); // 5 del que inunda + el de Ana, que no se pierde
      expect(store.ids, contains(ana.id));
    });

    test('lo que no se puede comprobar se reenvía, pero no entra en el almacén', () async {
      final air = _Air();
      final a = MeshRouter(air.node('A'), nodeId: 'aaaaaaaa');
      final store = PacketStore();
      final b = MeshRouter(
        air.node('B'),
        nodeId: 'bbbbbbbb',
        store: store,
        isTrusted: (p) async => p.body['ok'] == true,
        foreignCapacity: 3,
        relayJitter: Duration.zero,
      );
      final c = MeshRouter(air.node('C'), nodeId: 'cccccccc', relayJitter: Duration.zero);
      final atC = <MeshPacket>[];
      c.delivered.listen(atC.add);
      air
        ..link('A', 'B')
        ..link('B', 'C');
      for (final r in [a, b, c]) {
        await r.start();
      }

      await a.send(PacketType.text, {'t': 'bueno', 'ok': true});
      for (var i = 0; i < 6; i++) {
        await a.send(PacketType.text, {'t': 'basura $i'});
      }
      await _settle();

      expect(store.length, 1); // solo lo comprobado
      expect(b.foreign.length, 3); // lo ajeno, con su cupo
      expect(atC, hasLength(7)); // reenviar sigue siendo a ciegas
    });

    test('el reensamblado no crece sin límite', () {
      final r = Reassembler(maxPartial: 10, maxPerSender: 3);
      final now = DateTime.now();
      for (var i = 0; i < 50; i++) {
        final first = Fragments.split(Uint8List(100), 20).first; // solo el primer trozo
        r.add('malo', first, now);
      }
      expect(r.pending, 3);
      for (var s = 0; s < 20; s++) {
        r.add('n$s', Fragments.split(Uint8List(100), 20).first, now);
      }
      expect(r.pending, 10);
      // Una trama completa sigue llegando bien.
      final frame = Uint8List.fromList(List.generate(90, (i) => i));
      Uint8List? out;
      for (final ch in Fragments.split(frame, 20)) {
        out = r.add('bueno', ch, now) ?? out;
      }
      expect(out, frame);
    });

    group('con la identidad cambiada (posible impostor)', () {
      late _Air air;
      late _Phone b;
      late MeshRouter evil;
      late PersonalKeys evilKeys;

      setUp(() async {
        air = _Air();
        final a = _Phone(air, 'A', 'aaaaaaaa', 'Ana');
        b = _Phone(air, 'B', 'bbbbbbbb', 'Beto');
        air.link('A', 'B');
        await a.host.startAll();
        await b.host.startAll();
        await a.mesh.announce(); // B conoce la clave de verdad de Ana
        await _settle();
        await a.host.dispose();
        air.links.clear();

        // Alguien dice ser Ana con otra clave.
        evilKeys = await PersonalKeys.fromSeed(List.generate(64, (i) => 250 - i));
        evil = MeshRouter(air.node('X'), nodeId: 'xxxxxxxx');
        await evil.start();
        air.link('X', 'B');
      });

      tearDown(() async => b.host.dispose());

      Future<void> fake(PacketType type, Map<String, dynamic> body) async {
        await evil.sendPacket(await evilKeys.sign(MeshPacket.create(type, 'aaaaaaaa', body)));
        await _settle();
      }

      test('su posición no mueve a Ana en el mapa', () async {
        await fake(PacketType.position, {'n': 'Ana', 'la': 40.5, 'lo': -3.9});
        expect(b.host.blackboard.latest<PeerPosition>(), isNull);
      });

      test('su SOS se avisa, pero marcado y sin punto en el mapa', () async {
        await fake(PacketType.sos, {'n': 'Ana', 'on': true, 'la': 40.5, 'lo': -3.9});
        final sos = b.host.blackboard.latest<PeerAlert>()!;
        expect(sos.title, 'SOS');
        expect(sos.body, startsWith(MeshModule.unverifiedNote));
        expect(b.host.blackboard.latest<PeerPosition>(), isNull);
      });

      test('su alerta no puede ser crítica y va marcada', () async {
        await fake(PacketType.alert, {'n': 'Ana', 'l': 'critical', 'ti': 'Evacuad', 'b': 'Id al norte'});
        final al = b.host.blackboard.latest<PeerAlert>()!;
        expect(al.level, AlertLevel.warning);
        expect(al.title, '¿? Evacuad');
        expect(al.body, '${MeshModule.unverifiedNote} Id al norte');
      });
    });

    test('un paquete manipulado no entra en el almacén de un móvil de verdad', () async {
      final air = _Air();
      final b = _Phone(air, 'B', 'bbbbbbbb', 'Beto');
      await b.host.startAll();
      final x = MeshRouter(air.node('X'), nodeId: 'xxxxxxxx');
      await x.start();
      air.link('X', 'B');
      await _settle();
      final before = b.mesh.router!.store!.length;

      final keys = await PersonalKeys.fromSeed(List.generate(64, (i) => i));
      Future<Uint8List> signed(String t) async =>
          (await keys.sign(MeshPacket.create(PacketType.text, 'a1b2c3d4', {'n': 'Ana', 't': t}))).encode();
      final wire = await signed('hola');
      final bad = MeshPacket.decode(Uint8List.fromList(wire)..[wire.length - 3] ^= 1)!;
      await x.sendPacket(bad);
      await _settle();
      expect(b.mesh.router!.store!.length, before);
      expect(b.mesh.router!.foreign.length, 1);

      // Otro paquete (otro id: el manipulado ya se dio por visto), intacto.
      await x.sendPacket(MeshPacket.decode(await signed('adiós'))!);
      await _settle();
      expect(b.mesh.router!.store!.length, before + 1);
      await b.host.dispose();
    });
  });

  group('Avisos del Vigía por la malla', () {
    final t0 = DateTime.utc(2026, 12, 17, 12);
    WorldItem cap({WorldLevel level = WorldLevel.high, double? km = 0, String? via}) => WorldItem(
      id: 'cap:es:tormenta-1',
      feed: 'cap',
      hazard: WorldHazard.storm,
      level: level,
      title: 'Tormentas fuertes',
      detail: 'Granizo y rachas de 90 km/h.',
      place: 'Sierra de Guadarrama',
      point: const GeoPoint(40.1234567, -4.0),
      url: 'https://meteoalarm.org/aviso/1',
      at: t0,
      distanceKm: km,
      via: via,
    );

    test('qué se reparte y qué no', () {
      expect(MeshModule.shouldShare(cap()), isTrue); // aviso oficial de mi zona
      expect(MeshModule.shouldShare(cap(km: 120)), isTrue); // de la comarca de al lado
      expect(MeshModule.shouldShare(cap(km: 900)), isFalse);
      expect(MeshModule.shouldShare(cap(level: WorldLevel.low)), isFalse);
      expect(MeshModule.shouldShare(cap(via: 'Ana · 1 salto')), isFalse); // ya llegó por la malla
      final quake = WorldItem(
        id: 'usgs:x',
        feed: 'usgs',
        hazard: WorldHazard.earthquake,
        level: WorldLevel.elevated,
        title: 'Terremoto',
        at: t0,
        distanceKm: 40,
      );
      expect(MeshModule.shouldShare(quake), isFalse); // amarillo lejano o cercano: no
      expect(MeshModule.shouldShare(quake.copyWith(level: WorldLevel.high)), isTrue);
    });

    test('ida y vuelta del contenido, sin distancia y con quién lo trajo', () {
      final body = jsonDecode(jsonEncode(MeshModule.worldBody('Ana', cap()))) as Map<String, dynamic>;
      final back = MeshModule.worldItemOf(body, via: 'Ana · 2 saltos')!;
      expect(back.id, 'cap:es:tormenta-1');
      expect(back.feed, 'cap');
      expect(back.hazard, WorldHazard.storm);
      expect(back.level, WorldLevel.high);
      expect(back.title, 'Tormentas fuertes');
      expect(back.place, 'Sierra de Guadarrama');
      expect(back.point!.lat, closeTo(40.1235, 1e-6));
      expect(back.url, 'https://meteoalarm.org/aviso/1');
      expect(back.at, t0);
      expect(back.distanceKm, isNull);
      expect(back.via, 'Ana · 2 saltos');
      expect(MeshModule.worldItemOf({'i': 'x'}, via: 'a'), isNull);
      expect(MeshModule.worldItemOf({...body, 'u': 'javascript:alert(1)'}, via: 'a')!.url, isNull);
    });

    test('A tiene cobertura y B no: B recibe el aviso; solo se repite si empeora', () async {
      final air = _Air();
      final a = _Phone(air, 'A', 'aaaaaaaa', 'Ana');
      final b = _Phone(air, 'B', 'bbbbbbbb', 'Beto');
      air.link('A', 'B');
      await a.host.startAll();
      await b.host.startAll();
      await a.mesh.announce();
      await _settle();
      final got = <MeshWorldItem>[];
      b.host.bus.on<MeshWorldItem>().listen(got.add);

      WorldSnapshot snap(WorldItem i, {bool cache = false}) => WorldSnapshot(
        source: 'osint',
        at: DateTime.now(),
        items: [i],
        feeds: const [],
        index: 10,
        trend: WorldTrend.steady,
        checkedAt: DateTime.now(),
        fromCache: cache,
      );

      a.host.bus.publish(snap(cap(), cache: true)); // lo guardado no se reparte
      await _settle();
      expect(got, isEmpty);

      a.host.bus.publish(snap(cap()));
      await _settle();
      expect(got.single.item.title, 'Tormentas fuertes');
      expect(got.single.item.via, 'Ana · 1 salto');
      expect(got.single.fromName, 'Ana');

      a.host.bus.publish(snap(cap())); // la vuelta siguiente, igual
      await _settle();
      expect(got, hasLength(1));

      a.host.bus.publish(snap(cap(level: WorldLevel.critical))); // empeora
      await _settle();
      expect(got, hasLength(2));
      expect(got.last.item.level, WorldLevel.critical);

      await a.host.dispose();
      await b.host.dispose();
    });
  });
}
