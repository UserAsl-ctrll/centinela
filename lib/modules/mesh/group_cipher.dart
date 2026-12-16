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
/// - Se autentican también id, origen y hora del paquete: nadie puede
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
    final id = hashing.sha256.convert([...utf8.encode('centinela/keyid'), ...key]).bytes.sublist(0, 4);
    return GroupCipher._(SecretKey(List.of(key)), id.map((b) => b.toRadixString(16).padLeft(2, '0')).join());
  }

  /// Devuelve el paquete con el mismo id, origen y hora, pero de tipo [PacketType.sealed].
  Future<MeshPacket> seal(MeshPacket plain) async {
    final clear = utf8.encode(jsonEncode({'y': plain.typeCode, 'b': plain.body}));
    final box = await _aead.encrypt(clear, secretKey: _key, nonce: _aead.newNonce(), aad: plain.immutableHeader());
    return MeshPacket(
      typeCode: PacketType.sealed.code,
      ttl: plain.ttl,
      hops: plain.hops,
      id: plain.id,
      origin: plain.origin,
      sentAt: plain.sentAt,
      body: {'k': keyId, 'c': base64.encode(box.concatenation())},
    );
  }

  /// Descifra. Null si no es de este grupo, está manipulado o es demasiado viejo.
  Future<MeshPacket?> open(MeshPacket p, DateTime now) async {
    if (p.type != PacketType.sealed || p.body['k'] != keyId) return null;
    final age = now.difference(p.sentAt);
    if (age > maxAge || age < -maxClockSkew) return null;
    try {
      final raw = base64.decode(p.body['c'] as String);
      if (raw.length < nonceLength + macLength) return null;
      final box = SecretBox.fromConcatenation(raw, nonceLength: nonceLength, macLength: macLength);
      final clear = await _aead.decrypt(box, secretKey: _key, aad: p.immutableHeader());
      final inner = jsonDecode(utf8.decode(clear));
      if (inner is! Map<String, dynamic> || inner['y'] is! int || inner['b'] is! Map<String, dynamic>) return null;
      return MeshPacket(
        typeCode: inner['y'] as int,
        ttl: p.ttl,
        hops: p.hops,
        id: p.id,
        origin: p.origin,
        sentAt: p.sentAt,
        body: inner['b'] as Map<String, dynamic>,
      );
    } catch (_) {
      return null; // MAC incorrecto, base64 o JSON inválidos
    }
  }
}
