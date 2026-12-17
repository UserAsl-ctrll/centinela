import 'dart:async';
import 'dart:typed_data';

import 'router.dart';

/// Une varios transportes (Bluetooth + LoRa) en uno para el router.
///
/// Lo que llega por uno se reenvía por todos (así se hace el puente),
/// excepto al vecino concreto del que llegó.
class CompositeTransport implements PeerAwareTransport {
  CompositeTransport(this.parts);

  /// Nombre → transporte. El nombre prefija los ids de vecino: `ble/abc`.
  final Map<String, MeshTransport> parts;

  final _incoming = StreamController<({String peer, Uint8List frame})>.broadcast();
  final _peerCount = StreamController<int>.broadcast();
  final _joined = StreamController<String>.broadcast();
  final _counts = <String, int>{};
  final _subs = <StreamSubscription<dynamic>>[];

  @override
  Stream<({String peer, Uint8List frame})> get incoming => _incoming.stream;

  @override
  Stream<int> get peerCount => _peerCount.stream;

  @override
  Stream<String> get peerJoined => _joined.stream;

  @override
  Iterable<String> get peers => [
    for (final MapEntry(key: name, value: t) in parts.entries)
      if (t is PeerAwareTransport)
        for (final p in t.peers) '$name/$p',
  ];

  @override
  Future<void> start() async {
    for (final MapEntry(key: name, value: t) in parts.entries) {
      _subs
        ..add(t.incoming.listen((m) => _incoming.add((peer: '$name/${m.peer}', frame: m.frame))))
        ..add(
          t.peerCount.listen((n) {
            _counts[name] = n;
            _peerCount.add(_counts.values.fold(0, (a, b) => a + b));
          }),
        );
      if (t is PeerAwareTransport) _subs.add(t.peerJoined.listen((p) => _joined.add('$name/$p')));
    }
    for (final t in parts.values) {
      await t.start();
    }
  }

  @override
  Future<void> broadcast(Uint8List frame, {String? exceptPeer}) => Future.wait([
    for (final MapEntry(key: name, value: t) in parts.entries)
      t.broadcast(
        frame,
        exceptPeer: exceptPeer != null && exceptPeer.startsWith('$name/')
            ? exceptPeer.substring(name.length + 1)
            : null,
      ),
  ]);

  /// Solo por transportes que distinguen vecinos: por LoRa no se envía nada
  /// dirigido (sería una emisión a todos y gastaría mucho aire).
  @override
  Future<void> sendTo(String peer, Uint8List frame) async {
    final slash = peer.indexOf('/');
    if (slash < 0) return;
    final t = parts[peer.substring(0, slash)];
    if (t is PeerAwareTransport) await t.sendTo(peer.substring(slash + 1), frame);
  }

  @override
  Future<void> stop() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    for (final t in parts.values) {
      await t.stop();
    }
  }
}
