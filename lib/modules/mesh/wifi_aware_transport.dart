import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'fragments.dart';
import 'router.dart';

/// Transporte Wi-Fi Aware (NAN) de la malla, como Knit: los móviles se
/// descubren y se escriben directamente por Wi-Fi, sin router ni internet,
/// con más alcance que el Bluetooth (decenas de metros más, según el móvil).
///
/// Solo Android 8+ con hardware compatible (muchos Pixel y Samsung recientes).
/// El Wi-Fi debe estar encendido (no hace falta conectarse a ninguna red).
/// La parte nativa está en `WifiAwareMesh.kt`.
class WifiAwareTransport implements PeerAwareTransport {
  static const _channel = MethodChannel('centinela/aware');
  static const _activity = MethodChannel('centinela/activity');
  static const _events = EventChannel('centinela/aware/events');

  final _incoming = StreamController<({String peer, Uint8List frame})>.broadcast();
  final _peerCount = StreamController<int>.broadcast();
  final _joined = StreamController<String>.broadcast();
  final _status = StreamController<String>.broadcast();
  final _reassembler = Reassembler();
  final _peers = <String>{};
  StreamSubscription<dynamic>? _sub;
  int _maxMessage = 0;
  bool _active = false;

  /// Activo y con sesión Wi-Fi Aware abierta.
  bool get active => _active;

  /// Texto para la interfaz cuando cambia el estado.
  Stream<String> get status => _status.stream;

  @override
  Stream<({String peer, Uint8List frame})> get incoming => _incoming.stream;

  @override
  Stream<int> get peerCount => _peerCount.stream;

  @override
  Stream<String> get peerJoined => _joined.stream;

  @override
  Iterable<String> get peers => _peers.toList();

  /// ¿Tiene este móvil Wi-Fi Aware? (false en iOS y en Android sin hardware).
  static Future<bool> isSupported() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('isSupported') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Nunca lanza: si no se puede, la malla sigue por Bluetooth.
  @override
  Future<void> start() async {
    try {
      try {
        await _activity.invokeMethod<bool>('requestNearbyWifi');
      } catch (_) {
        // Sin pantalla abierta no se puede pedir; quizá ya esté concedido.
      }
      _sub = _events.receiveBroadcastStream().listen(_onEvent, onError: (_) {});
      _active = await _channel.invokeMethod<bool>('start') ?? false;
      _maxMessage = await _channel.invokeMethod<int>('maxMessage') ?? 0;
      if (_maxMessage <= Fragments.headerSize) _active = false;
      // Arranca aunque el Wi-Fi esté apagado: al encenderlo llega un evento "state".
      _status.add(_active ? 'Buscando móviles por Wi-Fi…' : 'Wi-Fi apagado o no disponible');
    } catch (e) {
      _active = false;
      _status.add(e is PlatformException && e.code == 'permission' ? 'Falta el permiso de Wi-Fi cercano' : 'No disponible');
    }
  }

  void _onEvent(dynamic e) {
    if (e is! Map) return;
    if (e['type'] == 'state') {
      // El Wi-Fi se apagó (se pierden los vecinos) o volvió (se busca otra vez).
      _active = e['active'] == true && _maxMessage > Fragments.headerSize;
      if (!_active) _forgetPeers();
      _status.add(_active ? 'Buscando móviles por Wi-Fi…' : 'Wi-Fi apagado o no disponible');
      return;
    }
    final peer = e['peer'];
    if (peer is! String) return;
    switch (e['type']) {
      case 'peer':
        if (_peers.add(peer)) {
          _peerCount.add(_peers.length);
          _joined.add(peer);
        }
      case 'lost':
        if (_peers.remove(peer)) _peerCount.add(_peers.length);
      case 'data':
        final data = e['data'];
        if (data is! Uint8List) return;
        final frame = _reassembler.add(peer, data, DateTime.now());
        if (frame != null) _incoming.add((peer: peer, frame: frame));
    }
  }

  @override
  Future<void> broadcast(Uint8List frame, {String? exceptPeer}) async {
    for (final p in _peers.toList()) {
      if (p != exceptPeer) await _send(p, frame);
    }
  }

  /// A quien me escribió ("p:…") se le responde aunque no lo haya descubierto yo.
  @override
  Future<void> sendTo(String peer, Uint8List frame) => _send(peer, frame);

  Future<void> _send(String peer, Uint8List frame) async {
    if (!_active) return;
    try {
      for (final chunk in Fragments.split(frame, _maxMessage)) {
        final ok = await _channel.invokeMethod<bool>('send', {'peer': peer, 'data': chunk}) ?? false;
        if (!ok) return; // vecino perdido: lo llevará otra ruta
      }
    } catch (_) {
      // La malla tolera pérdidas: la inundación y la sincronización lo reintentan.
    }
  }

  void _forgetPeers() {
    if (_peers.isEmpty) return;
    _peers.clear();
    _peerCount.add(0);
  }

  @override
  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    _forgetPeers();
    _active = false;
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (_) {}
  }
}
