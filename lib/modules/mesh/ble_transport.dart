import 'dart:async';
import 'dart:typed_data';

import 'package:universal_ble/universal_ble.dart';

import '../../core/ble_scan_hub.dart';
import 'fragments.dart';
import 'router.dart';

/// Transporte Bluetooth LE de la malla.
///
/// - Cada móvil anuncia [serviceUuid] y expone un servidor GATT con una
///   característica de escritura ([rxUuid]): así recibe.
/// - Para enviar, se conecta al vecino, escribe TODO lo que tenga pendiente
///   para él (troceado al MTU) y se desconecta. Agrupar por vecino ahorra
///   conexiones, que son lo lento y lo que gasta batería.
class BleMeshTransport implements PeerAwareTransport {
  BleMeshTransport(this._hub);

  static const serviceUuid = '6e9c0001-5f3a-4d2b-9c41-ce7a1a5e0b01';
  static const rxUuid = '6e9c0002-5f3a-4d2b-9c41-ce7a1a5e0b01';

  /// Un vecino que no se ve en este tiempo deja de contar.
  static const peerTtl = Duration(seconds: 45);
  static const _defaultMaxWrite = 20; // MTU mínimo (23) − 3

  /// Tramas pendientes por vecino como máximo (las más viejas se descartan).
  static const maxQueuedPerPeer = 120;

  final BleScanHub _hub;
  final _incoming = StreamController<({String peer, Uint8List frame})>.broadcast();
  final _peerCount = StreamController<int>.broadcast();
  final _joined = StreamController<String>.broadcast();
  final _reassembler = Reassembler();
  final _peers = <String, DateTime>{};
  final _queue = <String, List<Uint8List>>{};
  bool _flushing = false;
  StreamSubscription<BleScanResult>? _scanSub;
  Timer? _prune;

  @override
  Stream<({String peer, Uint8List frame})> get incoming => _incoming.stream;

  @override
  Stream<int> get peerCount => _peerCount.stream;

  @override
  Stream<String> get peerJoined => _joined.stream;

  @override
  Iterable<String> get peers => _peers.keys.toList();

  /// Comprueba que el móvil puede anunciarse (no todos pueden).
  static Future<bool> canAdvertise() async {
    try {
      final caps = await UniversalBlePeripheral.getCapabilities();
      if (!caps.supportsPeripheralMode) return false;
      final state = await UniversalBlePeripheral.getAvailabilityState();
      // "unauthorized": el permiso de anunciar se pide al empezar a anunciar.
      return state == PeripheralReadinessState.ready || state == PeripheralReadinessState.unauthorized;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> start() async {
    // --- recibir: servidor GATT + anuncio
    UniversalBlePeripheral.setWriteRequestHandlers((deviceId, characteristicId, offset, value) {
      if (characteristicId.toLowerCase() == rxUuid && value != null) {
        final frame = _reassembler.add(deviceId, value, DateTime.now());
        if (frame != null) _incoming.add((peer: deviceId, frame: frame));
      }
      return null; // null = escritura aceptada
    });
    await UniversalBlePeripheral.clearServices();
    await UniversalBlePeripheral.addService(
      BlePeripheralService(
        uuid: serviceUuid,
        characteristics: [
          BlePeripheralCharacteristic(
            uuid: rxUuid,
            properties: [CharacteristicProperty.write],
            permissions: [PeripheralAttributePermission.writeable],
          ),
        ],
      ),
    );
    await UniversalBlePeripheral.startAdvertising(services: [serviceUuid]);

    // --- descubrir vecinos: escaneo filtrado (sigue con la pantalla apagada en Android)
    _scanSub = _hub.results.where((r) => r.services.contains(serviceUuid)).listen((r) {
      final isNew = !_peers.containsKey(r.id);
      _peers[r.id] = DateTime.now();
      if (isNew) {
        _peerCount.add(_peers.length);
        _joined.add(r.id); // encuentro: momento de sincronizar
      }
    });
    await _hub.demand('mesh', services: [serviceUuid]);
    _prune = Timer.periodic(const Duration(seconds: 10), (_) {
      final before = _peers.length;
      _peers.removeWhere((_, seen) => DateTime.now().difference(seen) > peerTtl);
      _queue.removeWhere((p, _) => !_peers.containsKey(p));
      if (_peers.length != before) _peerCount.add(_peers.length);
    });
  }

  @override
  Future<void> broadcast(Uint8List frame, {String? exceptPeer}) async {
    for (final p in _peers.keys) {
      if (p != exceptPeer) _enqueue(p, frame);
    }
    _flush();
  }

  /// El id de quien nos escribe (cliente GATT) puede no coincidir con el que
  /// anuncia (direcciones privadas de Bluetooth). Si no lo conocemos como
  /// vecino, se envía a todos los vecinos: el duplicado se descarta solo.
  @override
  Future<void> sendTo(String peer, Uint8List frame) async {
    if (_peers.containsKey(peer)) {
      _enqueue(peer, frame);
      _flush();
    } else {
      await broadcast(frame);
    }
  }

  void _enqueue(String peer, Uint8List frame) {
    final q = _queue.putIfAbsent(peer, () => []);
    q.add(frame);
    if (q.length > maxQueuedPerPeer) q.removeAt(0);
  }

  /// Una conexión por vecino para todo lo pendiente.
  /// El Bluetooth no admite varias conexiones salientes a la vez de forma fiable.
  void _flush() {
    if (_flushing) return;
    _flushing = true;
    unawaited(() async {
      try {
        while (_queue.isNotEmpty) {
          final peer = _queue.keys.first;
          final frames = _queue.remove(peer)!;
          await _sendTo(peer, frames);
        }
      } finally {
        _flushing = false;
      }
    }());
  }

  Future<void> _sendTo(String peer, List<Uint8List> frames) async {
    try {
      await UniversalBle.connect(peer, timeout: const Duration(seconds: 8));
      var maxWrite = _defaultMaxWrite;
      try {
        maxWrite = (await UniversalBle.requestMtu(peer, 247)) - 3;
      } catch (_) {
        /* iOS negocia el MTU solo; seguimos con el mínimo */
      }
      await UniversalBle.discoverServices(peer);
      for (final frame in frames) {
        for (final chunk in Fragments.split(frame, maxWrite.clamp(_defaultMaxWrite, 244))) {
          await UniversalBle.write(peer, serviceUuid, rxUuid, chunk);
        }
      }
    } catch (_) {
      // Vecino fuera de alcance u ocupado: la inundación o la próxima
      // sincronización lo harán llegar por otra ruta.
    } finally {
      try {
        await UniversalBle.disconnect(peer);
      } catch (_) {}
    }
  }

  @override
  Future<void> stop() async {
    _prune?.cancel();
    _queue.clear();
    await _scanSub?.cancel();
    await _hub.release('mesh');
    try {
      await UniversalBlePeripheral.stopAdvertising();
      UniversalBlePeripheral.setWriteRequestHandlers(null);
    } catch (_) {}
  }
}
