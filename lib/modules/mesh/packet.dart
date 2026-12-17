import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// Tipos de paquete. Los desconocidos se reenvían igualmente (compatibilidad
/// hacia delante) pero no se entregan.
enum PacketType {
  text(1),
  alert(2),

  /// Cifrado con la clave del grupo; dentro va otro paquete completo y firmado.
  sealed(3),

  /// Mensaje privado: solo lo puede leer el destinatario (X25519 + ChaCha20).
  direct(4),

  /// Confirmación de recepción de uno o varios mensajes.
  ack(5),

  /// Presencia: nombre y clave para recibir mensajes privados.
  announce(6),

  /// Petición de auxilio (o su cancelación), con la posición si la hay.
  sos(7),

  /// Posición GPS compartida con el grupo.
  position(8),

  /// Pase de lista: "¿estáis bien?".
  rollCall(10),

  /// Respuesta a un pase de lista (dirigida a quien preguntó).
  rollCallReply(11),

  /// Aviso oficial o suceso grave cercano, descargado por un móvil con
  /// cobertura y repartido al grupo (fuente, nivel, zona, hora).
  official(12),

  /// Sincronización con un vecino (filtro Bloom de lo que ya tengo). Nunca se reenvía.
  sync(9);

  const PacketType(this.code);
  final int code;
  static PacketType? fromCode(int c) => PacketType.values.where((t) => t.code == c).firstOrNull;
}

/// Paquete de la malla. Formato binario versionado (v2):
///
/// | 0 versión | 1 tipo | 2 ttl | 3 saltos | 4 flags | 5–12 id | 13–16 origen | 17–20 hora (s) |
/// | [destinatario 4 B si flags&2] | [clave pública 32 B + firma 64 B si flags&1] | carga… |
///
/// La firma (Ed25519) cubre todo salvo `ttl` y `saltos`, que cambian al
/// reenviar: así un nodo intermedio no puede alterar nada más. Incluidos los
/// indicadores `ephemeral` y `latestOnly`, que deciden qué se guarda y qué se
/// borra del almacén.
class MeshPacket {
  MeshPacket({
    required this.typeCode,
    required this.ttl,
    required this.hops,
    required this.id,
    required this.origin,
    required this.sentAt,
    Uint8List? payload,
    Map<String, dynamic>? body,
    this.recipient,
    this.signerKey,
    this.signature,
    this.replayed = false,
    this.ephemeral = false,
    this.latestOnly = false,
  }) : payload = payload ?? Uint8List.fromList(utf8.encode(jsonEncode(body ?? const <String, dynamic>{})));

  static const version = 2;
  static const headerSize = 21;
  static const flagSigned = 1;
  static const flagAddressed = 2;
  static const flagEphemeral = 4;
  static const flagLatestOnly = 8;
  static const signerKeyLength = 32;
  static const signatureLength = 64;

  /// Tope de carga para no saturar una malla lenta (≈ 6 paquetes LoRa).
  /// Cabe un mensaje privado de 300 bytes firmado y cifrado dos veces.
  static const maxPayloadBytes = 1200;
  static const defaultTtl = 7;

  final int typeCode;
  final int ttl;
  final int hops;

  /// 8 bytes en hexadecimal (16 caracteres).
  final String id;

  /// 4 bytes en hexadecimal (8 caracteres).
  final String origin;
  final DateTime sentAt;

  /// JSON (texto, alerta…) o binario (cifrados, sincronización).
  final Uint8List payload;

  /// Nodo destinatario (4 bytes hex) de un mensaje privado; null = todos.
  final String? recipient;

  /// Clave pública Ed25519 del autor y su firma.
  final Uint8List? signerKey;
  final Uint8List? signature;

  /// Recuperado del almacén local al arrancar (historial), no recién llegado.
  /// No viaja por el aire.
  final bool replayed;

  /// Caduca enseguida (presencia): no se guarda ni se lleva a otros grupos.
  /// Va firmado: cambiarlo invalida el paquete.
  final bool ephemeral;

  /// Solo vale el último de este autor (su posición): al guardarlo para
  /// llevarlo, sustituye al anterior. Así viaja la última posición de cada
  /// persona sin llenar el almacén. Va firmado: si no, un intermediario
  /// podría marcar un mensaje ajeno y borrar los anteriores de esa persona.
  final bool latestOnly;

  PacketType? get type => PacketType.fromCode(typeCode);
  bool get isSigned => signerKey != null && signature != null;

  Map<String, dynamic>? _body;

  /// La carga como JSON. Vacío si no es JSON.
  Map<String, dynamic> get body => _body ??= _parseJson(payload);

  static Map<String, dynamic> _parseJson(Uint8List b) {
    try {
      final v = jsonDecode(utf8.decode(b));
      return v is Map<String, dynamic> ? v : const <String, dynamic>{};
    } catch (_) {
      return const <String, dynamic>{};
    }
  }

  int get _flags =>
      (isSigned ? flagSigned : 0) | (recipient != null ? flagAddressed : 0) | (ephemeral ? flagEphemeral : 0) |
      (latestOnly ? flagLatestOnly : 0);

  /// Campos que no cambian al reenviar (versión, id, origen, hora). Lo que el
  /// cifrado del grupo autentica para que nadie los altere ni reutilice.
  Uint8List immutableHeader() => (BytesBuilder()
        ..addByte(version)
        ..add(_hexToBytes(id, 8))
        ..add(_hexToBytes(origin, 4))
        ..add(_u32(sentAt)))
      .toBytes();

  /// Cabecera inmutable + destinatario: lo que autentica el cifrado privado.
  Uint8List addressedHeader() => (BytesBuilder()
        ..add(immutableHeader())
        ..add(_hexToBytes(recipient ?? '', 4)))
      .toBytes();

  /// Bytes que firma el autor: todo salvo ttl y saltos (y la propia firma).
  Uint8List signedPortion(List<int> signerKey) {
    final b = BytesBuilder()
      ..add([
        version,
        typeCode,
        flagSigned |
            (recipient != null ? flagAddressed : 0) |
            (ephemeral ? flagEphemeral : 0) |
            (latestOnly ? flagLatestOnly : 0),
      ])
      ..add(_hexToBytes(id, 8))
      ..add(_hexToBytes(origin, 4))
      ..add(_u32(sentAt));
    if (recipient != null) b.add(_hexToBytes(recipient!, 4));
    b
      ..add(signerKey)
      ..add(payload);
    return b.toBytes();
  }

  factory MeshPacket.create(
    PacketType type,
    String origin,
    Map<String, dynamic> body, {
    DateTime? now,
    String? recipient,
    int ttl = defaultTtl,
    bool ephemeral = false,
    bool latestOnly = false,
  }) => MeshPacket(
    typeCode: type.code,
    ttl: ttl,
    hops: 0,
    id: randomHex(8),
    origin: origin,
    sentAt: now ?? DateTime.now(),
    body: body,
    recipient: recipient,
    ephemeral: ephemeral,
    latestOnly: latestOnly,
  );

  factory MeshPacket.raw(
    PacketType type,
    String origin,
    Uint8List payload, {
    DateTime? now,
    String? recipient,
    int ttl = defaultTtl,
  }) => MeshPacket(
    typeCode: type.code,
    ttl: ttl,
    hops: 0,
    id: randomHex(8),
    origin: origin,
    sentAt: now ?? DateTime.now(),
    payload: payload,
    recipient: recipient,
  );

  MeshPacket copyWith({int? ttl, int? hops, bool? replayed}) => MeshPacket(
    typeCode: typeCode,
    ttl: ttl ?? this.ttl,
    hops: hops ?? this.hops,
    id: id,
    origin: origin,
    sentAt: sentAt,
    payload: payload,
    recipient: recipient,
    signerKey: signerKey,
    signature: signature,
    replayed: replayed ?? this.replayed,
    ephemeral: ephemeral,
    latestOnly: latestOnly,
  );

  /// Misma cabecera con otra carga (p. ej. ya cifrada). Quita la firma.
  MeshPacket withPayload(Uint8List newPayload) => MeshPacket(
    typeCode: typeCode,
    ttl: ttl,
    hops: hops,
    id: id,
    origin: origin,
    sentAt: sentAt,
    payload: newPayload,
    recipient: recipient,
    replayed: replayed,
    ephemeral: ephemeral,
    latestOnly: latestOnly,
  );

  MeshPacket withSignature(Uint8List key, Uint8List sig) => MeshPacket(
    typeCode: typeCode,
    ttl: ttl,
    hops: hops,
    id: id,
    origin: origin,
    sentAt: sentAt,
    payload: payload,
    recipient: recipient,
    signerKey: key,
    signature: sig,
    replayed: replayed,
    ephemeral: ephemeral,
    latestOnly: latestOnly,
  );

  /// Copia para reenviar: un salto más, un ttl menos. El TTL nunca supera
  /// [defaultTtl], aunque alguien lo envíe más alto para inundar la malla.
  MeshPacket relayed() => copyWith(ttl: min(ttl, defaultTtl) - 1, hops: min(hops + 1, 255));

  Uint8List encode() {
    if (payload.length > maxPayloadBytes) {
      throw ArgumentError('Mensaje demasiado largo (${payload.length} bytes, máximo $maxPayloadBytes).');
    }
    final b = BytesBuilder()
      ..add([version, typeCode, ttl.clamp(0, 255), hops.clamp(0, 255), _flags])
      ..add(_hexToBytes(id, 8))
      ..add(_hexToBytes(origin, 4))
      ..add(_u32(sentAt));
    if (recipient != null) b.add(_hexToBytes(recipient!, 4));
    if (isSigned) {
      b
        ..add(signerKey!)
        ..add(signature!);
    }
    b.add(payload);
    return b.toBytes();
  }

  /// Devuelve null si los bytes no son un paquete válido (nunca lanza).
  static MeshPacket? decode(Uint8List data) {
    try {
      if (data.length < headerSize || data[0] != version) return null;
      final flags = data[4];
      var o = headerSize;
      String? to;
      if (flags & flagAddressed != 0) {
        if (data.length < o + 4) return null;
        to = _bytesToHex(data.sublist(o, o + 4));
        o += 4;
      }
      Uint8List? key, sig;
      if (flags & flagSigned != 0) {
        if (data.length < o + signerKeyLength + signatureLength) return null;
        key = Uint8List.fromList(data.sublist(o, o + signerKeyLength));
        o += signerKeyLength;
        sig = Uint8List.fromList(data.sublist(o, o + signatureLength));
        o += signatureLength;
      }
      final payload = Uint8List.fromList(data.sublist(o));
      if (payload.length > maxPayloadBytes) return null;
      final secs = ByteData.sublistView(data, 17, 21).getUint32(0);
      return MeshPacket(
        typeCode: data[1],
        ttl: data[2],
        hops: data[3],
        id: _bytesToHex(data.sublist(5, 13)),
        origin: _bytesToHex(data.sublist(13, 17)),
        sentAt: DateTime.fromMillisecondsSinceEpoch(secs * 1000),
        payload: payload,
        recipient: to,
        signerKey: key,
        signature: sig,
        ephemeral: flags & flagEphemeral != 0,
        latestOnly: flags & flagLatestOnly != 0,
      );
    } catch (_) {
      return null;
    }
  }

  static final _rng = Random.secure();
  static String randomHex(int bytes) =>
      List.generate(bytes, (_) => _rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join();

  static Uint8List randomBytes(int n) => Uint8List.fromList(List.generate(n, (_) => _rng.nextInt(256)));

  static Uint8List _u32(DateTime t) =>
      (ByteData(4)..setUint32(0, (t.millisecondsSinceEpoch ~/ 1000).clamp(0, 0xFFFFFFFF))).buffer.asUint8List();

  static List<int> hexToBytes(String hex, int len) => _hexToBytes(hex, len);

  static List<int> _hexToBytes(String hex, int len) {
    final out = List<int>.filled(len, 0);
    for (var i = 0; i < len && i * 2 + 1 < hex.length; i++) {
      out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  static String bytesToHex(List<int> b) => _bytesToHex(b);
  static String _bytesToHex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
}
