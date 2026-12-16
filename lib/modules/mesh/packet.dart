import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// Tipos de paquete. Los desconocidos se reenvían igualmente (compatibilidad
/// hacia delante) pero no se entregan.
enum PacketType {
  text(1),
  alert(2),

  /// Cifrado con la clave del grupo; dentro va un `text` o un `alert`.
  sealed(3);

  const PacketType(this.code);
  final int code;
  static PacketType? fromCode(int c) => PacketType.values.where((t) => t.code == c).firstOrNull;
}

/// Paquete de la malla. Formato binario versionado (20 bytes de cabecera):
///
/// | 0 versión | 1 tipo | 2 ttl | 3 saltos | 4–11 id | 12–15 nodo origen | 16–19 hora (s) | 20… JSON |
class MeshPacket {
  MeshPacket({
    required this.typeCode,
    required this.ttl,
    required this.hops,
    required this.id,
    required this.origin,
    required this.sentAt,
    required this.body,
  });

  static const version = 1;
  static const headerSize = 20;

  /// Tope para no saturar una malla lenta: cabe un texto de 280 caracteres
  /// cifrado (≈ 4 paquetes LoRa).
  static const maxBodyBytes = 800;
  static const defaultTtl = 7;

  final int typeCode;
  final int ttl;
  final int hops;

  /// 8 bytes en hexadecimal (16 caracteres).
  final String id;

  /// 4 bytes en hexadecimal (8 caracteres).
  final String origin;
  final DateTime sentAt;
  final Map<String, dynamic> body;

  PacketType? get type => PacketType.fromCode(typeCode);

  /// Campos que no cambian al reenviar (versión, id, origen, hora): lo que el
  /// cifrado autentica para que nadie los altere ni reutilice el contenido.
  Uint8List immutableHeader() =>
      (BytesBuilder()
            ..addByte(version)
            ..add(_hexToBytes(id, 8))
            ..add(_hexToBytes(origin, 4))
            ..add((ByteData(4)..setUint32(0, sentAt.millisecondsSinceEpoch ~/ 1000)).buffer.asUint8List()))
          .toBytes();

  factory MeshPacket.create(PacketType type, String origin, Map<String, dynamic> body, {DateTime? now}) => MeshPacket(
    typeCode: type.code,
    ttl: defaultTtl,
    hops: 0,
    id: randomHex(8),
    origin: origin,
    sentAt: now ?? DateTime.now(),
    body: body,
  );

  /// Copia para reenviar: un salto más, un ttl menos.
  MeshPacket relayed() =>
      MeshPacket(typeCode: typeCode, ttl: ttl - 1, hops: hops + 1, id: id, origin: origin, sentAt: sentAt, body: body);

  Uint8List encode() {
    final json = utf8.encode(jsonEncode(body));
    if (json.length > maxBodyBytes) {
      throw ArgumentError('Mensaje demasiado largo (${json.length} bytes, máximo $maxBodyBytes).');
    }
    final b = BytesBuilder()
      ..add([version, typeCode, ttl, hops])
      ..add(_hexToBytes(id, 8))
      ..add(_hexToBytes(origin, 4))
      ..add((ByteData(4)..setUint32(0, sentAt.millisecondsSinceEpoch ~/ 1000)).buffer.asUint8List())
      ..add(json);
    return b.toBytes();
  }

  /// Devuelve null si los bytes no son un paquete válido (nunca lanza).
  static MeshPacket? decode(Uint8List data) {
    try {
      if (data.length < headerSize || data[0] != version) return null;
      final secs = ByteData.sublistView(data, 16, 20).getUint32(0);
      final body = jsonDecode(utf8.decode(data.sublist(headerSize)));
      if (body is! Map<String, dynamic>) return null;
      return MeshPacket(
        typeCode: data[1],
        ttl: data[2],
        hops: data[3],
        id: _bytesToHex(data.sublist(4, 12)),
        origin: _bytesToHex(data.sublist(12, 16)),
        sentAt: DateTime.fromMillisecondsSinceEpoch(secs * 1000),
        body: body,
      );
    } catch (_) {
      return null;
    }
  }

  static final _rng = Random.secure();
  static String randomHex(int bytes) =>
      List.generate(bytes, (_) => _rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join();

  static List<int> _hexToBytes(String hex, int len) {
    final out = List<int>.filled(len, 0);
    for (var i = 0; i < len && i * 2 + 1 < hex.length; i++) {
      out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  static String _bytesToHex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
}
