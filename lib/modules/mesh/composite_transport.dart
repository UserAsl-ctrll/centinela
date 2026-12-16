import 'dart:async';
import 'dart:typed_data';

import 'router.dart';

/// Une varios transportes (Bluetooth + LoRa) en uno para el router.
///
/// Lo que llega por uno se reenvía por todos (así se hace el puente),
/// excepto al vecino concreto del que llegó.
class CompositeTransport implements MeshTransport {
  CompositeTransport(this.parts);

  /// Nombre → transporte. El nombre prefija los ids de vecino: `ble/abc`.
  final Map<String, MeshTransport> parts;

  final _incoming = StreamController<({String peer, Uint8List frame})>.broadcast();
  final _peerCount = StreamController<int>.broadcast();
  final _counts = <String, int>{};
  final _subs = <StreamSubscription<dynamic>>[];

  @override
  Stream<({String peer, Uint8List frame})> get incoming => _incoming.stream;

  @override
  Stream<int> get peerCount => _peerCount.stream;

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
