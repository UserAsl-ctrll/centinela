import 'dart:async';
import 'dart:typed_data';

import 'packet.dart';

/// Medio físico de la malla (Bluetooth hoy, LoRa mañana). Entrega y envía
/// tramas completas; el troceado es asunto de cada transporte.
abstract class MeshTransport {
  /// Tramas recibidas y el id del vecino que las envió.
  Stream<({String peer, Uint8List frame})> get incoming;

  /// Número de vecinos al alcance directo.
  Stream<int> get peerCount;

  Future<void> start();
  Future<void> stop();

  /// Envía a todos los vecinos salvo [exceptPeer] (de quien llegó).
  Future<void> broadcast(Uint8List frame, {String? exceptPeer});
}

/// Inundación controlada: cada nodo entrega y reenvía cada paquete una sola
/// vez, hasta agotar su TTL. Sin tablas de rutas: robusto con nodos que se
/// mueven, que es lo normal en una malla de móviles.
class MeshRouter {
  MeshRouter(this.transport, {required this.nodeId, this.seenCapacity = 2048});

  final MeshTransport transport;

  /// 4 bytes hex que identifican a este móvil.
  final String nodeId;
  final int seenCapacity;

  final _seen = <String>{}; // LinkedHashSet: conserva el orden de inserción
  final _delivered = StreamController<MeshPacket>.broadcast();
  StreamSubscription<({String peer, Uint8List frame})>? _sub;

  /// Paquetes de otros nodos que llegan aquí por primera vez.
  /// `hops` ya cuenta el último salto (1 = vecino directo).
  Stream<MeshPacket> get delivered => _delivered.stream;

  int relayedCount = 0;
  int droppedDuplicates = 0;

  Future<void> start() async {
    _sub = transport.incoming.listen((m) => _onFrame(m.peer, m.frame));
    await transport.start();
  }

  Future<void> stop() async {
    await _sub?.cancel();
    await transport.stop();
  }

  Future<MeshPacket> send(PacketType type, Map<String, dynamic> body) =>
      sendPacket(MeshPacket.create(type, nodeId, body));

  /// Envía un paquete ya construido (p. ej. cifrado por el módulo).
  Future<MeshPacket> sendPacket(MeshPacket p) async {
    _markSeen(p.id);
    await transport.broadcast(p.encode());
    return p;
  }

  void _onFrame(String peer, Uint8List frame) {
    final p = MeshPacket.decode(frame);
    if (p == null) return;
    if (_seen.contains(p.id) || p.origin == nodeId) {
      droppedDuplicates++;
      return;
    }
    _markSeen(p.id);
    final arrived = p.relayed(); // cuenta el salto que acaba de hacer
    if (p.type != null) _delivered.add(arrived);
    if (arrived.ttl > 0) {
      relayedCount++;
      unawaited(transport.broadcast(arrived.encode(), exceptPeer: peer));
    }
  }

  void _markSeen(String id) {
    _seen.add(id);
    while (_seen.length > seenCapacity) {
      _seen.remove(_seen.first);
    }
  }

  Future<void> dispose() async {
    await stop();
    await _delivered.close();
  }
}
