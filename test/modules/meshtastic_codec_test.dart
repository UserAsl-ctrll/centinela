import 'dart:typed_data';

import 'package:centinela/modules/mesh/lora/meshtastic_codec.dart';
import 'package:flutter_test/flutter_test.dart';

/// Vectores generados con la librería protobuf oficial (Python) a partir de
/// meshtastic/protobufs. Si el codificador propio difiere en un solo byte,
/// estos tests fallan.
const _ref = {
  'wantConfig': '18ac9e04',
  'toRadioPacket': '0a1815ffffffff220f088002120a000102030405060708094803',
  'fromRadioPacket':
      '0805122e0d4d3c2b1a15ffffffff22090880021204686f6c61354d000000450000d0404802609bffffffffffffffff017803',
  'fromRadioConfigComplete': '080938ac9e04',
  'fromRadioMyInfo': '08011a0808cdf8acd1014004',
  'fromRadioText': '12120d0700000015ffffffff2206080112026869',
  'fromRadioEncrypted': '120f0d0700000015ffffffff2a03010203',
  'fromRadioNodeInfo': '0803220e082a120a1204426173651a024253',
};

Uint8List _hex(String h) =>
    Uint8List.fromList([for (var i = 0; i < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)]);
String _toHex(Uint8List b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

void main() {
  test('want_config idéntico al oficial', () {
    expect(_toHex(Meshtastic.wantConfig()), _ref['wantConfig']);
  });

  test('envío de paquete PRIVATE_APP idéntico al oficial', () {
    final bytes = Meshtastic.sendPacket(Uint8List.fromList(List.generate(10, (i) => i)));
    expect(_toHex(bytes), _ref['toRadioPacket']);
  });

  test('decodifica un paquete recibido con señal y saltos', () {
    final f = Meshtastic.decodeFromRadio(_hex(_ref['fromRadioPacket']!))!;
    final p = f.packet!;
    expect(f.id, 5);
    expect(p.from, 0x1a2b3c4d);
    expect(p.to, 0xffffffff);
    expect(p.id, 77);
    expect(p.port, Meshtastic.privateAppPort);
    expect(String.fromCharCodes(p.payload!), 'hola');
    expect(p.rxSnr, 6.5);
    expect(p.rxRssi, -101);
    expect(p.loraHops, 1);
  });

  test('fin de configuración y número de nodo propio', () {
    expect(Meshtastic.decodeFromRadio(_hex(_ref['fromRadioConfigComplete']!))!.configCompleteId, 69420);
    expect(Meshtastic.decodeFromRadio(_hex(_ref['fromRadioMyInfo']!))!.myNodeNum, 0x1a2b3c4d);
  });

  test('otros puertos, paquetes cifrados y mensajes desconocidos no rompen nada', () {
    expect(Meshtastic.decodeFromRadio(_hex(_ref['fromRadioText']!))!.packet!.port, 1);
    final enc = Meshtastic.decodeFromRadio(_hex(_ref['fromRadioEncrypted']!))!.packet!;
    expect(enc.port, isNull);
    final info = Meshtastic.decodeFromRadio(_hex(_ref['fromRadioNodeInfo']!))!;
    expect(info.id, 3);
    expect(info.packet, isNull);
  });

  test('bytes corruptos → null, nunca excepción', () {
    expect(Meshtastic.decodeFromRadio(Uint8List.fromList([0x12, 0x50, 0x01])), isNull);
  });

  test('rechaza cargas mayores que el límite LoRa', () {
    expect(() => Meshtastic.sendPacket(Uint8List(234)), throwsArgumentError);
  });
}
