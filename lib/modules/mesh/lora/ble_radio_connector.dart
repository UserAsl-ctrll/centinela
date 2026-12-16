import 'dart:async';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:universal_ble/universal_ble.dart';

import '../../../core/ble_scan_hub.dart';
import 'lora_transport.dart';
import 'meshtastic_codec.dart';

/// Encuentra y conecta por Bluetooth un nodo Meshtastic. Recuerda el último
/// nodo usado y lo prefiere; si no, elige el de mejor señal.
class BleRadioConnector implements RadioConnector {
  BleRadioConnector(this._hub, {this.searchFor = const Duration(seconds: 12)});

  final BleScanHub _hub;
  final Duration searchFor;
  static const _prefKey = 'lora.nodeId';

  @override
  Future<RadioLink> connect(void Function(LinkStatus) onStatus) async {
    onStatus((state: LinkState.searching, detail: 'Buscando nodo Meshtastic…'));
    final prefs = await SharedPreferences.getInstance();
    final remembered = prefs.getString(_prefKey);

    final seen = <String, ({int rssi, String? name})>{};
    final done = Completer<void>();
    final sub = _hub.results.where((r) => r.services.contains(Meshtastic.serviceUuid)).listen((r) {
      seen[r.id] = (rssi: r.rssi, name: r.name);
      if (r.id == remembered && !done.isCompleted) done.complete();
    });
    await _hub.demand('lora', services: [Meshtastic.serviceUuid]);
    await done.future.timeout(searchFor, onTimeout: () {});
    await sub.cancel();
    await _hub.release('lora');

    if (seen.isEmpty) throw const RadioNotFound();
    final id = seen.containsKey(remembered)
        ? remembered!
        : (seen.entries.toList()..sort((a, b) => b.value.rssi.compareTo(a.value.rssi))).first.key;
    final name = seen[id]!.name?.isNotEmpty == true ? seen[id]!.name! : 'Meshtastic';

    onStatus((state: LinkState.connecting, detail: name));
    await UniversalBle.connect(id, timeout: const Duration(seconds: 15));
    try {
      await UniversalBle.requestMtu(id, 512); // ToRadio puede ocupar hasta 512 B
    } catch (_) {
      /* iOS negocia solo */
    }
    await UniversalBle.discoverServices(id);
    var notifications = true;
    try {
      // Escribir/leer una característica protegida dispara el emparejamiento
      // (PIN en la pantalla del nodo, o 123456 si no tiene pantalla).
      await UniversalBle.subscribeNotifications(id, Meshtastic.serviceUuid, Meshtastic.fromNumUuid);
    } catch (_) {
      notifications = false; // se cubre con el sondeo periódico
    }
    await prefs.setString(_prefKey, id);
    return _BleRadioLink(id, name, notifications: notifications);
  }

  @override
  Future<void> cancel() => _hub.release('lora');
}

class _BleRadioLink implements RadioLink {
  _BleRadioLink(this.id, this.name, {required this.notifications});
  final String id;
  @override
  final String name;
  final bool notifications;

  @override
  Future<void> write(Uint8List toRadio) =>
      UniversalBle.write(id, Meshtastic.serviceUuid, Meshtastic.toRadioUuid, toRadio);

  @override
  Future<Uint8List> read() => UniversalBle.read(id, Meshtastic.serviceUuid, Meshtastic.fromRadioUuid);

  @override
  Stream<void> get dataAvailable =>
      notifications ? UniversalBle.characteristicValueStream(id, Meshtastic.fromNumUuid) : const Stream.empty();

  @override
  Stream<void> get disconnected => UniversalBle.connectionStream(id).where((c) => !c);

  @override
  Future<void> close() async {
    try {
      await UniversalBle.disconnect(id);
    } catch (_) {}
  }
}
