import 'dart:typed_data';

/// Codificador mínimo del protocolo Meshtastic (protobuf), solo con los
/// campos que necesita el puente. Escrito a mano para no depender de protoc;
/// los tests lo comparan byte a byte con la librería protobuf oficial.
///
/// Referencia: github.com/meshtastic/protobufs (meshtastic/mesh.proto).
class Meshtastic {
  /// UUIDs del servicio Bluetooth del firmware (src/BluetoothCommon.h).
  static const serviceUuid = '6ba1b218-15a8-461f-9fa8-5dcae273eafd';
  static const toRadioUuid = 'f75c76d2-129e-4dad-a1dd-7866124401e7';
  static const fromRadioUuid = '2c55e69e-4993-11ed-b878-0242ac120002';
  static const fromNumUuid = 'ed9da18c-a800-4f66-a670-aa7547e34453';

  /// PortNum.PRIVATE_APP: tráfico de aplicaciones propias.
  static const privateAppPort = 256;

  /// Constants.DATA_PAYLOAD_LEN: máximo de carga útil por paquete LoRa.
  static const maxPayload = 233;

  /// Nonce especial del firmware: pide solo la configuración, sin la lista
  /// de nodos (conexión más rápida).
  static const wantConfigOnlyConfig = 69420;

  static const broadcastAddr = 0xFFFFFFFF;

  /// ToRadio { want_config_id = 3 }
  static Uint8List wantConfig([int nonce = wantConfigOnlyConfig]) => (_Writer()..varintField(3, nonce)).bytes;

  /// ToRadio { packet = 1: MeshPacket { to, channel, decoded: Data { portnum, payload }, hop_limit } }
  static Uint8List sendPacket(
    Uint8List payload, {
    int port = privateAppPort,
    int to = broadcastAddr,
    int channel = 0,
    int hopLimit = 3,
  }) {
    if (payload.length > maxPayload) throw ArgumentError('Carga LoRa > $maxPayload bytes');
    final data = _Writer()
      ..varintField(1, port)
      ..bytesField(2, payload);
    final packet = _Writer()
      ..fixed32Field(2, to)
      ..varintField(3, channel)
      ..bytesField(4, data.bytes)
      ..varintField(9, hopLimit);
    return (_Writer()..bytesField(1, packet.bytes)).bytes;
  }

  /// Decodifica un FromRadio. Nunca lanza: devuelve null si es ilegible.
  static FromRadio? decodeFromRadio(Uint8List bytes) {
    try {
      final out = FromRadio();
      final r = _Reader(bytes);
      while (!r.done) {
        final (field, wire) = r.tag();
        switch ((field, wire)) {
          case (1, 0):
            out.id = r.varint();
          case (2, 2):
            out.packet = _decodePacket(r.lengthDelimited());
          case (3, 2):
            final my = _Reader(r.lengthDelimited());
            while (!my.done) {
              final (f, w) = my.tag();
              (f, w) == (1, 0) ? out.myNodeNum = my.varint() : my.skip(w);
            }
          case (7, 0):
            out.configCompleteId = r.varint();
          case (8, 0):
            out.rebooted = r.varint() != 0;
          default:
            r.skip(wire);
        }
      }
      return out;
    } catch (_) {
      return null;
    }
  }

  static RadioPacket _decodePacket(Uint8List bytes) {
    final p = RadioPacket();
    final r = _Reader(bytes);
    while (!r.done) {
      final (field, wire) = r.tag();
      switch ((field, wire)) {
        case (1, 5):
          p.from = r.fixed32();
        case (2, 5):
          p.to = r.fixed32();
        case (3, 0):
          p.channel = r.varint();
        case (4, 2):
          final d = _Reader(r.lengthDelimited());
          p.port = 0;
          p.payload = Uint8List(0);
          while (!d.done) {
            final (f, w) = d.tag();
            switch ((f, w)) {
              case (1, 0):
                p.port = d.varint();
              case (2, 2):
                p.payload = d.lengthDelimited();
              default:
                d.skip(w);
            }
          }
        case (6, 5):
          p.id = r.fixed32();
        case (8, 5):
          p.rxSnr = ByteData.sublistView(r.raw(4)).getFloat32(0, Endian.little);
        case (9, 0):
          p.hopLimit = r.varint();
        case (12, 0):
          p.rxRssi = r.varint().toSigned(32);
        case (15, 0):
          p.hopStart = r.varint();
        default:
          r.skip(wire); // incluido `encrypted` (5): el nodo no pudo descifrarlo
      }
    }
    return p;
  }
}

class FromRadio {
  int? id;
  RadioPacket? packet;
  int? myNodeNum;
  int? configCompleteId;
  bool rebooted = false;
}

class RadioPacket {
  int from = 0;
  int to = 0;
  int channel = 0;
  int id = 0;

  /// Null si el paquete llegó cifrado (sin `decoded`).
  int? port;
  Uint8List? payload;
  double? rxSnr;
  int? rxRssi;
  int hopLimit = 0;
  int hopStart = 0;

  /// Saltos LoRa recorridos (hop_start − hop_limit), si el firmware lo informa.
  int? get loraHops => hopStart > 0 ? hopStart - hopLimit : null;
}

// ----------------------------------------------------------- protobuf base --

class _Writer {
  final _b = BytesBuilder();
  Uint8List get bytes => _b.toBytes();

  void _varint(int v) {
    var x = v;
    while (x >= 0x80 || x < 0) {
      _b.addByte((x & 0x7F) | 0x80);
      x = x >>> 7;
    }
    _b.addByte(x);
  }

  void _tag(int field, int wire) => _varint((field << 3) | wire);

  /// proto3: los valores por defecto (0) no se escriben.
  void varintField(int field, int v) {
    if (v == 0) return;
    _tag(field, 0);
    _varint(v);
  }

  void fixed32Field(int field, int v) {
    if (v == 0) return;
    _tag(field, 5);
    _b.add((ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
  }

  void bytesField(int field, Uint8List v) {
    if (v.isEmpty) return;
    _tag(field, 2);
    _varint(v.length);
    _b.add(v);
  }
}

class _Reader {
  _Reader(this._d);
  final Uint8List _d;
  int _i = 0;
  bool get done => _i >= _d.length;

  int varint() {
    var result = 0, shift = 0;
    while (true) {
      final b = _d[_i++];
      result |= (b & 0x7F) << shift;
      if (b < 0x80) return result;
      shift += 7;
      if (shift > 63) throw const FormatException('varint demasiado largo');
    }
  }

  (int, int) tag() {
    final t = varint();
    return (t >>> 3, t & 7);
  }

  Uint8List raw(int n) {
    if (_i + n > _d.length) throw const FormatException('fin inesperado');
    final out = Uint8List.sublistView(_d, _i, _i + n);
    _i += n;
    return out;
  }

  int fixed32() => ByteData.sublistView(raw(4)).getUint32(0, Endian.little);
  Uint8List lengthDelimited() => Uint8List.fromList(raw(varint()));

  void skip(int wire) {
    switch (wire) {
      case 0:
        varint();
      case 1:
        raw(8);
      case 2:
        raw(varint());
      case 5:
        raw(4);
      default:
        throw FormatException('tipo de cable $wire no soportado');
    }
  }
}
