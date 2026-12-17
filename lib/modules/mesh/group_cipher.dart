import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hashing;
import 'package:cryptography/cryptography.dart';

import 'packet.dart';

/// Cifrado de extremo a extremo del grupo con una clave compartida.
///
/// - Clave: PBKDF2-HMAC-SHA256 (100 000 rondas) sobre la frase del grupo.
/// - Cifrado: ChaCha20-Poly1305 (AEAD) con nonce aleatorio de 12 bytes.
/// - Dentro va el paquete completo y firmado: quien no tiene la clave no ve
///   ni el tipo, ni el autor, ni el destinatario.
/// - Se autentican también id, origen y hora del paquete exterior: nadie puede
///   cambiarlos ni reutilizar un contenido cifrado en otro paquete.
/// - Se rechazan paquetes de hace más de 24 h (reenvíos de capturas viejas).
///
/// Los nodos que reenvían no necesitan la clave: el router reenvía el paquete
/// cifrado tal cual. Solo quien tiene la clave puede leerlo.
class GroupCipher {
  GroupCipher._(this._key, this.keyId);

  final SecretKey _key;

  /// 4 bytes en hexadecimal que identifican la clave (no la revelan).
  final String keyId;

  static const iterations = 100000;
  static const _salt = 'centinela/mesh/v1';
  static const keyIdLength = 4;
  static const nonceLength = 12;
  static const macLength = 16;
  static const maxAge = Duration(hours: 24);
  static const maxClockSkew = Duration(hours: 1);
  static final _aead = Chacha20.poly1305Aead();

  /// Código para comprobar en voz alta que todos tienen la misma clave.
  String get fingerprint => '${keyId.substring(0, 4)}-${keyId.substring(4)}'.toUpperCase();

  /// "  Lobo  Río 7 " y "lobo río 7" dan la misma clave.
  static String normalize(String passphrase) => passphrase.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// Deriva la clave (≈ 1 s en un móvil). Va en otro isolate para no congelar la interfaz.
  static Future<Uint8List> deriveKey(String passphrase, {int rounds = iterations}) {
    final normalized = normalize(passphrase);
    return Isolate.run(() async {
      final k = await Pbkdf2(
        macAlgorithm: Hmac.sha256(),
        iterations: rounds,
        bits: 256,
      ).deriveKeyFromPassword(password: normalized, nonce: utf8.encode(_salt));
      return Uint8List.fromList(await k.extractBytes());
    });
  }

  factory GroupCipher.fromKey(List<int> key) {
    if (key.length != 32) throw ArgumentError('La clave debe tener 32 bytes.');
    final id = hashing.sha256.convert([...utf8.encode('centinela/keyid'), ...key]).bytes.sublist(0, keyIdLength);
    return GroupCipher._(SecretKey(List.of(key)), PacketWire.hex(id));
  }

  /// Envuelve el paquete completo (firmado) en uno de tipo [PacketType.sealed]
  /// con el mismo id, origen y hora.
  /// Carga: | 4 id de clave | 12 nonce | cifrado | 16 MAC |
  Future<MeshPacket> seal(MeshPacket inner) async {
    final outer = MeshPacket(
      typeCode: PacketType.sealed.code,
      ttl: inner.ttl,
      hops: inner.hops,
      id: inner.id,
      origin: inner.origin,
      sentAt: inner.sentAt,
      payload: Uint8List(0),
      ephemeral: inner.ephemeral,
      latestOnly: inner.latestOnly,
      // Pista visible para enrutar sin abrir el sobre. Solo es un id de nodo
      // (el origen ya va a la vista); el destinatario auténtico va dentro.
      recipient: inner.recipient,
    );
    final box = await _aead.encrypt(
      inner.copyWith(ttl: 0, hops: 0).encode(),
      secretKey: _key,
      nonce: _aead.newNonce(),
      aad: outer.immutableHeader(),
    );
    final payload = (BytesBuilder()
          ..add(MeshPacket.hexToBytes(keyId, keyIdLength))
          ..add(box.concatenation()))
        .toBytes();
    return outer.withPayload(payload);
  }

  /// Descifra. Null si no es de este grupo, está manipulado o es demasiado viejo.
  /// El paquete devuelto conserva el ttl, los saltos y `replayed` del exterior.
  Future<MeshPacket?> open(MeshPacket p, DateTime now) async {
    if (p.type != PacketType.sealed) return null;
    final raw = p.payload;
    if (raw.length < keyIdLength + nonceLength + macLength + MeshPacket.headerSize) return null;
    if (PacketWire.hex(raw.sublist(0, keyIdLength)) != keyId) return null;
    final age = now.difference(p.sentAt);
    if (age > maxAge || age < -maxClockSkew) return null;
    try {
      final box = SecretBox.fromConcatenation(
        raw.sublist(keyIdLength),
        nonceLength: nonceLength,
        macLength: macLength,
      );
      final clear = await _aead.decrypt(box, secretKey: _key, aad: p.immutableHeader());
      final inner = MeshPacket.decode(Uint8List.fromList(clear));
      if (inner == null || inner.type == PacketType.sealed) return null;
      // Lo de dentro debe ser el mismo paquete que lo de fuera.
      if (inner.id != p.id || inner.origin != p.origin || _secs(inner.sentAt) != _secs(p.sentAt)) return null;
      // Los indicadores de fuera (que deciden qué se guarda y qué se borra)
      // deben ser los de dentro, que van firmados por el autor.
      if (inner.ephemeral != p.ephemeral || inner.latestOnly != p.latestOnly) return null;
      return inner.copyWith(ttl: p.ttl, hops: p.hops, replayed: p.replayed);
    } catch (_) {
      return null; // MAC incorrecto o contenido inválido
    }
  }

  static int _secs(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;
}

/// Utilidades pequeñas compartidas por los cifrados.
class PacketWire {
  static String hex(List<int> b) => MeshPacket.bytesToHex(b);
}
