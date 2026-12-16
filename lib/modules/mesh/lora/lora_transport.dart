import 'dart:async';
import 'dart:typed_data';

import '../fragments.dart';
import '../router.dart';
import 'meshtastic_codec.dart';

enum LinkState { searching, connecting, connected, failed }

typedef LinkStatus = ({LinkState state, String detail});

/// Un nodo Meshtastic ya conectado (por Bluetooth hoy; USB/serie encajaría igual).
abstract class RadioLink {
  String get name;
  Future<void> write(Uint8List toRadio);

  /// Lee un FromRadio. Vacío = no hay más datos pendientes.
  Future<Uint8List> read();

  /// El nodo avisa de que tiene datos (característica FromNum).
  Stream<void> get dataAvailable;
  Stream<void> get disconnected;
  Future<void> close();
}

/// Busca y conecta un nodo. Lanza [RadioNotFound] si no hay ninguno cerca.
abstract class RadioConnector {
  Future<RadioLink> connect(void Function(LinkStatus) onStatus);
  Future<void> cancel();
}

class RadioNotFound implements Exception {
  const RadioNotFound();
}

/// Transporte LoRa de la malla a través de un nodo Meshtastic.
///
/// - Envía cada trama como paquetes PRIVATE_APP en difusión (troceada a 233 B).
/// - Lo que llega por LoRa NO se vuelve a emitir por LoRa: Meshtastic ya hace
///   su propia malla por radio. Sí se reenvía por Bluetooth: ese es el puente.
class LoraTransport implements MeshTransport {
  LoraTransport(
    this._connector, {
    this.retryDelay = const Duration(seconds: 30),
    this.pollEvery = const Duration(seconds: 15),
    this.sendSpacing = const Duration(milliseconds: 800),
  });

  final RadioConnector _connector;
  final Duration retryDelay;

  /// Respaldo por si se pierde algún aviso de FromNum.
  final Duration pollEvery;

  /// Pausa entre trozos: el firmware tiene una cola de envío corta.
  final Duration sendSpacing;

  /// Peer con el que se marca todo lo recibido por radio.
  static const radioPeer = 'radio';

  final _incoming = StreamController<({String peer, Uint8List frame})>.broadcast();
  final _status = StreamController<LinkStatus>.broadcast();
  final _reassembler = Reassembler(timeout: const Duration(minutes: 2));
  RadioLink? _link;
  bool _running = false;
  bool _draining = false;
  final _linkSubs = <StreamSubscription<void>>[];
  Timer? _poll;
  Future<void> _sendQueue = Future.value();
  LinkStatus _last = (state: LinkState.searching, detail: '');

  int framesSent = 0;
  int framesReceived = 0;

  @override
  Stream<({String peer, Uint8List frame})> get incoming => _incoming.stream;

  /// LoRa no informa de vecinos directos de forma fiable: no suma al contador.
  @override
  Stream<int> get peerCount => const Stream.empty();

  Stream<LinkStatus> get status => _status.stream;
  LinkStatus get lastStatus => _last;
  bool get isConnected => _link != null;

  void _emit(LinkState s, [String detail = '']) {
    _last = (state: s, detail: detail);
    if (!_status.isClosed) _status.add(_last);
  }

  /// No bloquea: si no hay nodo, la malla sigue por Bluetooth y se reintenta.
  @override
  Future<void> start() async {
    _running = true;
    unawaited(_connectLoop());
  }

  Future<void> _connectLoop() async {
    while (_running && _link == null) {
      try {
        final link = await _connector.connect((s) => _emit(s.state, s.detail));
        if (!_running) {
          await link.close();
          return;
        }
        await _attach(link);
        return;
      } on RadioNotFound {
        _emit(LinkState.searching, 'Ningún nodo Meshtastic cerca (opcional).');
      } catch (e) {
        _emit(LinkState.failed, 'No se pudo conectar: $e');
      }
      await Future<void>.delayed(retryDelay);
    }
  }

  Future<void> _attach(RadioLink link) async {
    _link = link;
    _linkSubs
      ..add(link.dataAvailable.listen((_) => _drain()))
      ..add(link.disconnected.listen((_) => _onLost()));
    // El firmware solo entrega paquetes tras pedir la configuración.
    await link.write(Meshtastic.wantConfig());
    await _drain();
    _poll = Timer.periodic(pollEvery, (_) => _drain());
    _emit(LinkState.connected, link.name);
  }

  Future<void> _drain() async {
    final link = _link;
    if (link == null || _draining) return;
    _draining = true;
    try {
      for (var i = 0; i < 100; i++) {
        final bytes = await link.read();
        if (bytes.isEmpty) break;
        _handle(Meshtastic.decodeFromRadio(bytes));
      }
    } catch (_) {
      // Un fallo de lectura suele preceder a la desconexión; la gestiona _onLost.
    } finally {
      _draining = false;
    }
  }

  void _handle(FromRadio? msg) {
    final p = msg?.packet;
    if (p == null || p.port != Meshtastic.privateAppPort || p.payload == null) return;
    final frame = _reassembler.add('lora:${p.from}', p.payload!, DateTime.now());
    if (frame == null) return;
    framesReceived++;
    _incoming.add((peer: radioPeer, frame: frame));
  }

  Future<void> _onLost() async {
    await _detach();
    _emit(LinkState.searching, 'Nodo desconectado. Reintentando…');
    if (_running) unawaited(_connectLoop());
  }

  Future<void> _detach() async {
    _poll?.cancel();
    for (final s in _linkSubs) {
      await s.cancel();
    }
    _linkSubs.clear();
    final link = _link;
    _link = null;
    try {
      await link?.close();
    } catch (_) {}
  }

  @override
  Future<void> broadcast(Uint8List frame, {String? exceptPeer}) {
    if (exceptPeer == radioPeer) return Future.value(); // ya viaja por LoRa
    return _sendQueue = _sendQueue.then((_) async {
      final link = _link;
      if (link == null) return; // sin nodo: el mensaje va solo por Bluetooth
      try {
        for (final chunk in Fragments.split(frame, Meshtastic.maxPayload)) {
          await link.write(Meshtastic.sendPacket(chunk));
          await Future<void>.delayed(sendSpacing);
        }
        framesSent++;
      } catch (_) {
        // Si el nodo se ha ido, _onLost reconecta.
      }
    });
  }

  @override
  Future<void> stop() async {
    _running = false;
    await _connector.cancel();
    await _detach();
  }
}
