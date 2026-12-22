import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/modules/mesh/composite_transport.dart';
import 'package:centinela/modules/mesh/lora/lora_transport.dart';
import 'package:centinela/modules/mesh/lora/meshtastic_codec.dart';
import 'package:centinela/modules/mesh/mesh_module.dart';
import 'package:centinela/modules/mesh/packet.dart';
import 'package:centinela/modules/mesh/router.dart';
import 'package:centinela/core/key_value_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Red LoRa simulada: todo lo que un nodo Meshtastic emite lo reciben los
/// demás nodos (como hace el firmware con su propia malla por radio).
class _LoraAir {
  final nodes = <_FakeNode>[];
  int packetsOnAir = 0;

  void transmit(_FakeNode from, Uint8List toRadio) {
    // Lo que escribe el móvil (ToRadio) se convierte en FromRadio en los demás.
    final payload = _extractPayload(toRadio);
    packetsOnAir++;
    for (final n in nodes) {
      if (n != from) n.receive(from.num, payload);
    }
  }

  /// ToRadio{packet{… decoded{port, payload}}}: reutilizamos el decodificador
  /// tratando el ToRadio como FromRadio (mismo layout del submensaje packet).
  static Uint8List _extractPayload(Uint8List toRadio) {
    // ToRadio.packet es el campo 1; FromRadio.packet es el 2: cambiamos la etiqueta.
    final asFromRadio = Uint8List.fromList(toRadio)..[0] = 0x12;
    return Meshtastic.decodeFromRadio(asFromRadio)!.packet!.payload!;
  }
}

/// Nodo Meshtastic falso emparejado con un móvil.
class _FakeNode implements RadioLink {
  _FakeNode(this.air, this.num) {
    air.nodes.add(this);
  }
  final _LoraAir air;
  final int num;
  final _queue = Queue<Uint8List>();
  final _data = StreamController<void>.broadcast();
  final _gone = StreamController<void>.broadcast();
  bool configRequested = false;

  @override
  String get name => 'Meshtastic_${num.toRadixString(16)}';

  void receive(int from, Uint8List payload) {
    // FromRadio{ packet(2){ from(1), decoded(4){ port(1)=256, payload(2) } } } construido a mano.
    final data = [0x08, 0x80, 0x02, ..._field(2, payload)];
    final packet = [0x0d, ...(ByteData(4)..setUint32(0, from, Endian.little)).buffer.asUint8List(), ..._field(4, data)];
    _queue.add(Uint8List.fromList(_field(2, packet)));
    _data.add(null);
  }

  /// Campo protobuf de longitud variable (la longitud es un varint).
  static List<int> _field(int number, List<int> bytes) {
    final len = <int>[];
    var n = bytes.length;
    while (n >= 0x80) {
      len.add((n & 0x7f) | 0x80);
      n >>= 7;
    }
    len.add(n);
    return [(number << 3) | 2, ...len, ...bytes];
  }

  @override
  Future<void> write(Uint8List toRadio) async {
    if (toRadio[0] == 0x18) {
      configRequested = true; // want_config
      _queue.add(Uint8List.fromList([0x38, 0xac, 0x9e, 0x04])); // config_complete_id
      return;
    }
    air.transmit(this, toRadio);
  }

  @override
  Future<Uint8List> read() async => _queue.isEmpty ? Uint8List(0) : _queue.removeFirst();
  @override
  Stream<void> get dataAvailable => _data.stream;
  @override
  Stream<void> get disconnected => _gone.stream;
  void unplug() => _gone.add(null);
  @override
  Future<void> close() async {}
}

class _Connector implements RadioConnector {
  _Connector(this.links);
  final List<RadioLink?> links; // null = no hay nodo cerca en ese intento
  int attempts = 0;
  @override
  Future<RadioLink> connect(void Function(LinkStatus) onStatus) async {
    final l = attempts < links.length ? links[attempts] : null;
    attempts++;
    if (l == null) throw const RadioNotFound();
    return l;
  }

  @override
  Future<void> cancel() async {}
}

/// Bluetooth simulado: solo oyen los vecinos enlazados.
class _BleAir {
  final nodes = <String, _BleNode>{};
  final links = <String, Set<String>>{};
  _BleNode node(String id) => nodes[id] = _BleNode(id, this);
  void link(String a, String b) {
    links.putIfAbsent(a, () => {}).add(b);
    links.putIfAbsent(b, () => {}).add(a);
  }
}

class _BleNode implements MeshTransport {
  _BleNode(this.id, this.air);
  final String id;
  final _BleAir air;
  final _in = StreamController<({String peer, Uint8List frame})>.broadcast();
  @override
  Stream<({String peer, Uint8List frame})> get incoming => _in.stream;
  @override
  Stream<int> get peerCount => const Stream.empty();
  @override
  Future<void> start() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> broadcast(Uint8List frame, {String? exceptPeer}) async {
    for (final n in air.links[id] ?? <String>{}) {
      if (n != exceptPeer) air.nodes[n]!._in.add((peer: id, frame: frame));
    }
  }
}

class _MemIdentity implements IdentityStore {
  _MemIdentity(this.nodeId, this.name);
  final String nodeId;
  final String name;
  @override
  Future<({String nodeId, String name})> load() async => (nodeId: nodeId, name: name);
  @override
  Future<void> saveName(String n) async {}
}

LoraTransport _lora(RadioConnector c) =>
    LoraTransport(c, retryDelay: const Duration(milliseconds: 10), sendSpacing: Duration.zero);

Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await pumpEventQueue();
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  SharedPreferences.setMockInitialValues({}); // la clave del grupo se guarda ahí
  test('conecta al nodo, pide la configuración y emite el estado', () async {
    final node = _FakeNode(_LoraAir(), 0x1a2b);
    final t = _lora(_Connector([node]));
    final states = <LinkState>[];
    t.status.listen((s) => states.add(s.state));
    await t.start();
    await _settle();
    expect(node.configRequested, isTrue);
    expect(states.last, LinkState.connected);
    await t.stop();
  });

  test('sin nodo cerca no bloquea y reintenta hasta encontrarlo', () async {
    final node = _FakeNode(_LoraAir(), 1);
    final connector = _Connector([null, null, node]);
    final t = _lora(connector);
    await t.start(); // vuelve al instante
    await _settle();
    expect(connector.attempts, 3);
    expect(t.isConnected, isTrue);
    await t.stop();
  });

  test('reconecta si el nodo se desconecta', () async {
    final air = _LoraAir();
    final first = _FakeNode(air, 1), second = _FakeNode(air, 2);
    final t = _lora(_Connector([first, second]));
    await t.start();
    await _settle();
    first.unplug();
    await _settle();
    expect(t.isConnected, isTrue);
    expect(second.configRequested, isTrue);
    await t.stop();
  });

  test('una trama grande cruza LoRa troceada y llega entera', () async {
    final air = _LoraAir();
    final a = _lora(_Connector([_FakeNode(air, 1)]));
    final b = _lora(_Connector([_FakeNode(air, 2)]));
    final got = <Uint8List>[];
    b.incoming.listen((m) => got.add(m.frame));
    await a.start();
    await b.start();
    await _settle();

    final frame = MeshPacket.create(PacketType.text, 'aaaaaaaa', {'t': 'k' * 400}).encode();
    await a.broadcast(frame);
    await _settle();

    expect(air.packetsOnAir, greaterThan(1)); // hizo falta trocear
    expect(got.single, frame);
    await a.stop();
    await b.stop();
  });

  test('lo recibido por LoRa no se reemite por LoRa (Meshtastic ya lo propaga)', () async {
    final air = _LoraAir();
    final t = _lora(_Connector([_FakeNode(air, 1)]));
    await t.start();
    await _settle();
    await t.broadcast(Uint8List.fromList([1, 2, 3]), exceptPeer: LoraTransport.radioPeer);
    await _settle();
    expect(air.packetsOnAir, 0);
    await t.stop();
  });

  test('PUENTE: islas Bluetooth a km de distancia se hablan a través de LoRa', () async {
    // Isla 1: A (sin LoRa) ↔ B (con nodo).   Isla 2: C (con nodo) ↔ D (sin LoRa).
    // A y D están a kilómetros: solo B y C tienen radio LoRa.
    final ble = _BleAir();
    final lora = _LoraAir();
    final a = MeshRouter(ble.node('A'), nodeId: 'aaaaaaaa');
    final b = MeshRouter(
      CompositeTransport({
        'ble': ble.node('B'),
        'lora': _lora(_Connector([_FakeNode(lora, 0xB)])),
      }),
      nodeId: 'bbbbbbbb',
    );
    final c = MeshRouter(
      CompositeTransport({
        'ble': ble.node('C'),
        'lora': _lora(_Connector([_FakeNode(lora, 0xC)])),
      }),
      nodeId: 'cccccccc',
    );
    final d = MeshRouter(ble.node('D'), nodeId: 'dddddddd');
    ble
      ..link('A', 'B')
      ..link('C', 'D');

    final atD = <MeshPacket>[];
    d.delivered.listen(atD.add);
    for (final r in [a, b, c, d]) {
      await r.start();
    }
    await _settle();

    await a.send(PacketType.text, {'t': 'Necesito ayuda en el collado'});
    await _settle();

    expect(atD.single.body['t'], 'Necesito ayuda en el collado');
    expect(atD.single.hops, 3); // A→B (BLE), B→C (LoRa), C→D (BLE)
    expect(lora.packetsOnAir, 1); // una sola emisión LoRa, sin ecos
  });

  test('el módulo publica el estado del puente para la interfaz', () async {
    final host = ModuleHost(
      modules: [
        MeshModule(
          transport: _BleAir().node('X'),
          lora: _lora(_Connector([_FakeNode(_LoraAir(), 0x1a2b)])),
          identity: _MemIdentity('aaaaaaaa', 'Ana'),
          storage: MemoryStore(),
        ),
      ],
    );
    await host.startAll();
    await _settle();
    final link = host.blackboard.latest<MeshLink>()!;
    expect(link.connected, isTrue);
    expect(link.detail, 'Conectado a Meshtastic_1a2b');
    await host.dispose();
  });
}
