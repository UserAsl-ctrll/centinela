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
/// - Para enviar, se conecta a cada vecino visto hace poco, escribe la trama
///   troceada y se desconecta (conexión bajo demanda: evita el límite de
///   ~7 conexiones simultáneas de Android y ahorra batería).
class BleMeshTransport implements MeshTransport {
  BleMeshTransport(this._hub);

  static const serviceUuid = '6e9c0001-5f3a-4d2b-9c41-ce7a1a5e0b01';
  static const rxUuid = '6e9c0002-5f3a-4d2b-9c41-ce7a1a5e0b01';

  /// Un vecino que no se ve en este tiempo deja de contar.
  static const peerTtl = Duration(seconds: 45);
  static const _defaultMaxWrite = 20; // MTU mínimo (23) − 3

  final BleScanHub _hub;
  final _incoming = StreamController<({String peer, Uint8List frame})>.broadcast();
  final _peerCount = StreamController<int>.broadcast();
  final _reassembler = Reassembler();
  final _peers = <String, DateTime>{};
  StreamSubscription<BleScanResult>? _scanSub;
  Timer? _prune;
  Future<void> _sendQueue = Future.value();

  @override
  Stream<({String peer, Uint8List frame})> get incoming => _incoming.stream;

  @override
  Stream<int> get peerCount => _peerCount.stream;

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
      if (isNew) _peerCount.add(_peers.length);
    });
    await _hub.demand('mesh', services: [serviceUuid]);
    _prune = Timer.periodic(const Duration(seconds: 10), (_) {
      final before = _peers.length;
      _peers.removeWhere((_, seen) => DateTime.now().difference(seen) > peerTtl);
      if (_peers.length != before) _peerCount.add(_peers.length);
    });
  }

  @override
  Future<void> broadcast(Uint8List frame, {String? exceptPeer}) {
    // En cola: el Bluetooth no admite varias conexiones salientes a la vez de forma fiable.
    final targets = _peers.keys.where((p) => p != exceptPeer).toList();
    return _sendQueue = _sendQueue.then((_) async {
      for (final peer in targets) {
        await _sendTo(peer, frame);
      }
    });
  }

  Future<void> _sendTo(String peer, Uint8List frame) async {
    try {
      await UniversalBle.connect(peer, timeout: const Duration(seconds: 8));
      var maxWrite = _defaultMaxWrite;
      try {
        maxWrite = (await UniversalBle.requestMtu(peer, 247)) - 3;
      } catch (_) {
        /* iOS negocia el MTU solo; seguimos con el mínimo */
      }
      await UniversalBle.discoverServices(peer);
      for (final chunk in Fragments.split(frame, maxWrite.clamp(_defaultMaxWrite, 244))) {
        await UniversalBle.write(peer, serviceUuid, rxUuid, chunk);
      }
    } catch (_) {
      // Vecino fuera de alcance o ocupado: la inundación lo intentará por otra ruta.
    } finally {
      try {
        await UniversalBle.disconnect(peer);
      } catch (_) {}
    }
  }

  @override
  Future<void> stop() async {
    _prune?.cancel();
    await _scanSub?.cancel();
    await _hub.release('mesh');
    try {
      await UniversalBlePeripheral.stopAdvertising();
      UniversalBlePeripheral.setWriteRequestHandlers(null);
    } catch (_) {}
  }
}
