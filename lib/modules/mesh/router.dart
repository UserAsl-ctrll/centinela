import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'packet.dart';
import 'packet_store.dart';

/// Medio físico de la malla (Bluetooth, LoRa…). Entrega y envía tramas
/// completas; el troceado es asunto de cada transporte.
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

/// Transporte que distingue vecinos concretos (Bluetooth sí; LoRa no). Hace
/// falta para sincronizar con quien acaba de aparecer.
abstract class PeerAwareTransport implements MeshTransport {
  /// Un vecino aparece (o vuelve tras perderse).
  Stream<String> get peerJoined;

  /// Vecinos al alcance ahora mismo.
  Iterable<String> get peers;

  /// Envía solo a [peer].
  Future<void> sendTo(String peer, Uint8List frame);
}

/// Inundación gestionada (como Meshtastic y Knit) + guardar y llevar (como
/// bitchat y Briar).
///
/// - Cada nodo entrega y reenvía cada paquete una sola vez, hasta agotar su
///   TTL (máximo 7). Sin tablas de rutas: robusto con nodos que se mueven.
/// - Con [relayJitter], antes de reenviar espera un tiempo aleatorio; si
///   mientras tanto oye a [suppressAfter] vecinos más reenviarlo, se calla:
///   en zonas con mucha gente se ahorra batería y aire.
/// - Con [store], guarda lo reciente y, al encontrarse con un vecino, le pasa
///   lo que le falta (filtro Bloom). Al arrancar, lo guardado se vuelve a
///   entregar marcado como `replayed` (historial).
/// - Con [isTrusted], solo lo comprobado (firma y, si hay, clave del grupo)
///   entra en [store]. Lo que no se puede comprobar (otro grupo, manipulado,
///   falso) se sigue reenviando a ciegas, pero se guarda aparte en [foreign],
///   un cupo pequeño que vive en memoria: así nadie puede llenar el almacén
///   con basura y desplazar los mensajes del grupo.
class MeshRouter {
  MeshRouter(
    this.transport, {
    required this.nodeId,
    this.seenCapacity = 2048,
    this.store,
    this.relayJitter = Duration.zero,
    this.suppressAfter = 2,
    this.syncBatch = 40,
    this.isTrusted,
    int foreignCapacity = 40,
    Random? random,
    DateTime Function()? clock,
  }) : foreign = PacketStore(capacity: foreignCapacity, perOrigin: foreignCapacity, honorLatestOnly: false),
       _rng = random ?? Random(),
       _now = clock ?? DateTime.now;

  final MeshTransport transport;

  /// 4 bytes hex que identifican a este móvil.
  final String nodeId;
  final int seenCapacity;
  final PacketStore? store;

  /// ¿Se puede comprobar este paquete? Null = se confía en todo (router suelto).
  final Future<bool> Function(MeshPacket p)? isTrusted;

  /// Lo que se lleva para otros sin poder comprobarlo. No se guarda en disco
  /// ni se entrega como historial.
  final PacketStore foreign;
  final Duration relayJitter;
  final int suppressAfter;

  /// Máximo de paquetes que se pasan a un vecino por sincronización.
  final int syncBatch;
  final Random _rng;
  final DateTime Function() _now;

  /// Ruta aprendida: por qué vecino me llega cada nodo (como Meshtastic 2.6).
  final _routes = <String, _Route>{};

  /// Una ruta más vieja que esto ya no se usa (la gente se mueve).
  static const routeTtl = Duration(minutes: 10);

  final _seen = <String>{}; // LinkedHashSet: conserva el orden de inserción
  final _delivered = StreamController<MeshPacket>.broadcast();
  final _pending = <String, _PendingRelay>{};
  final _subs = <StreamSubscription<dynamic>>[];

  /// Paquetes de otros nodos que llegan aquí por primera vez, más el
  /// historial guardado al arrancar (`replayed`).
  /// `hops` ya cuenta el último salto (1 = vecino directo).
  Stream<MeshPacket> get delivered => _delivered.stream;

  int relayedCount = 0;
  int droppedDuplicates = 0;
  int suppressedCount = 0;
  int syncedOut = 0;

  /// Paquetes dirigidos enviados por la ruta aprendida, sin inundar.
  int routedCount = 0;

  /// Vecino por el que llegar a [node], si hay ruta reciente.
  String? nextHopTo(String node) {
    final r = _routes[node];
    if (r == null || _now().difference(r.at) > routeTtl) return null;
    return r.peer;
  }

  PeerAwareTransport? get _peerAware {
    final t = transport;
    if (t is PeerAwareTransport) return t;
    return null;
  }

  Future<void> start() async {
    _subs.add(transport.incoming.listen((m) => _onFrame(m.peer, m.frame)));
    final pa = _peerAware;
    if (pa != null && store != null) {
      _subs.add(pa.peerJoined.listen((p) => unawaited(requestSync(peer: p))));
    }
    _replayStored();
    await transport.start();
  }

  Future<void> stop() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    for (final p in _pending.values) {
      p.timer.cancel();
    }
    _pending.clear();
    await transport.stop();
  }

  Future<MeshPacket> send(PacketType type, Map<String, dynamic> body) =>
      sendPacket(MeshPacket.create(type, nodeId, body));

  /// Envía un paquete ya construido (firmado y, si toca, cifrado). Si va
  /// dirigido a alguien con ruta conocida, sale solo por ese vecino.
  Future<MeshPacket> sendPacket(MeshPacket p) async {
    _markSeen(p.id);
    final wire = p.encode();
    if (_storable(p)) store?.add(p.id, wire, _now());
    await _forward(p, wire, fromPeer: null);
    return p;
  }

  /// Vuelve a emitir un paquete ya enviado (reintento de un mensaje privado).
  /// Siempre inundando: si se reintenta es que la ruta directa no funcionó.
  Future<void> resend(MeshPacket p) => transport.broadcast(p.encode());

  /// Dirigido y con ruta → solo al siguiente salto; si no, a todos.
  Future<void> _forward(MeshPacket p, Uint8List wire, {required String? fromPeer}) {
    final to = p.recipient;
    final pa = _peerAware;
    if (to != null && pa != null) {
      final hop = nextHopTo(to);
      if (hop != null && hop != fromPeer) {
        routedCount++;
        return pa.sendTo(hop, wire);
      }
    }
    return transport.broadcast(wire, exceptPeer: fromPeer);
  }

  /// Pide a los vecinos lo que me falte. Sin [peer], a todos los vecinos
  /// conocidos (nunca por LoRa: no distingue vecinos y gastaría mucho aire).
  Future<void> requestSync({String? peer}) async {
    final s = store;
    final pa = _peerAware;
    if (s == null || pa == null) return;
    s.prune(_now());
    final bloom = IdBloom(MeshPacket.randomBytes(IdBloom.saltLength));
    for (final id in [...s.ids, ...foreign.ids]) {
      bloom.add(id);
    }
    final frame = MeshPacket.raw(PacketType.sync, nodeId, bloom.toBytes(), ttl: 0, now: _now()).encode();
    final targets = peer != null ? [peer] : pa.peers.toList();
    for (final t in targets) {
      await pa.sendTo(t, frame);
    }
  }

  void _onFrame(String peer, Uint8List frame) {
    final p = MeshPacket.decode(frame);
    if (p == null) return;
    if (p.type == PacketType.sync) {
      if (p.origin != nodeId) _answerSync(peer, p);
      return;
    }
    if (p.origin == nodeId) {
      droppedDuplicates++;
      return;
    }
    if (_seen.contains(p.id)) {
      droppedDuplicates++;
      _pending[p.id]?.heardFrom.add(peer);
      return;
    }
    _markSeen(p.id);
    _learnRoute(p.origin, peer, p.hops + 1);
    final arrived = p.relayed(); // cuenta el salto que acaba de hacer
    if (_storable(p) && store != null) unawaited(_keep(arrived));
    if (p.type != null) _delivered.add(arrived);
    // Lo que va dirigido a mí no se reenvía: ya ha llegado.
    if (arrived.ttl > 0 && p.recipient != nodeId) _relay(arrived, peer);
  }

  /// La primera copia que llega suele venir por el camino más corto; se
  /// cambia si llega otra con menos saltos o si la ruta ha caducado.
  void _learnRoute(String origin, String peer, int hops) {
    final r = _routes[origin];
    final now = _now();
    if (r == null || hops <= r.hops || now.difference(r.at) > routeTtl) {
      _routes[origin] = _Route(peer, hops, now);
    } else if (r.peer == peer) {
      _routes[origin] = _Route(peer, r.hops, now); // sigue funcionando: refrescar
    }
    if (_routes.length > seenCapacity) _routes.remove(_routes.keys.first);
  }

  /// Guarda para llevar: en el almacén si se puede comprobar, si no en el
  /// cupo de lo ajeno. Un tipo desconocido (versión futura) nunca se puede
  /// comprobar aquí: va a lo ajeno.
  Future<void> _keep(MeshPacket arrived) async {
    final check = isTrusted;
    var trusted = check == null;
    if (check != null && arrived.type != null) {
      try {
        trusted = await check(arrived);
      } catch (_) {
        trusted = false;
      }
    }
    final wire = arrived.encode();
    if (trusted) {
      store?.add(arrived.id, wire, _now());
    } else {
      foreign.add(arrived.id, wire, _now());
    }
  }

  /// La presencia caduca enseguida y la sincronización no se guarda.
  static bool _storable(MeshPacket p) => !p.ephemeral && p.type != PacketType.sync;

  void _relay(MeshPacket p, String fromPeer) {
    // Dirigido con ruta conocida: sin esperas ni inundación.
    final to = p.recipient;
    if (relayJitter <= Duration.zero || (to != null && nextHopTo(to) != null)) {
      relayedCount++;
      unawaited(_forward(p, p.encode(), fromPeer: fromPeer));
      return;
    }
    final delay = Duration(microseconds: _rng.nextInt(relayJitter.inMicroseconds + 1));
    final pending = _PendingRelay({fromPeer});
    pending.timer = Timer(delay, () {
      _pending.remove(p.id);
      // Si ya lo han reenviado bastantes vecinos, mi copia no aporta.
      if (pending.heardFrom.length > suppressAfter) {
        suppressedCount++;
        return;
      }
      relayedCount++;
      unawaited(transport.broadcast(p.encode(), exceptPeer: fromPeer));
    });
    _pending[p.id] = pending;
  }

  /// Un vecino dice lo que tiene: le paso lo que le falta, lo más nuevo primero.
  void _answerSync(String peer, MeshPacket request) {
    final s = store;
    final pa = _peerAware;
    if (s == null || pa == null) return;
    final bloom = IdBloom.fromBytes(request.payload);
    if (bloom == null) return;
    s.prune(_now());
    foreign.prune(_now());
    var sent = 0;
    // Primero lo comprobado; después, lo que se lleva para otros.
    for (final item in [...s.newestFirst, ...foreign.newestFirst]) {
      if (sent >= syncBatch) break;
      if (bloom.mightContain(item.id)) continue;
      final pkt = MeshPacket.decode(item.wire);
      if (pkt == null || pkt.origin == request.origin) continue;
      // TTL renovado: al llegar a otro grupo, se difunde allí entero.
      unawaited(pa.sendTo(peer, pkt.copyWith(ttl: MeshPacket.defaultTtl).encode()));
      sent++;
      syncedOut++;
    }
  }

  void _replayStored() {
    final s = store;
    if (s == null) return;
    s.prune(_now());
    for (final item in s.oldestFirst) {
      final p = MeshPacket.decode(item.wire);
      if (p == null) continue;
      _markSeen(p.id);
      if (p.type != null) _delivered.add(p.copyWith(replayed: true));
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

class _Route {
  const _Route(this.peer, this.hops, this.at);
  final String peer;
  final int hops;
  final DateTime at;
}

class _PendingRelay {
  _PendingRelay(this.heardFrom);
  final Set<String> heardFrom;
  late Timer timer;
}
