import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hashing;
import 'package:cryptography/cryptography.dart';

import 'packet.dart';

/// Identidad personal de este móvil en la malla (como bitchat o Knit):
///
/// - **Ed25519** para firmar todo lo que envía: nadie, ni siquiera alguien
///   con la clave del grupo, puede hacerse pasar por otra persona.
/// - **X25519** para recibir mensajes privados que solo este móvil puede leer.
///
/// Las dos claves salen de una semilla de 64 bytes guardada en el móvil.
class PersonalKeys {
  PersonalKeys._(this._signing, this._agreement, this.signingKey, this.agreementKey);

  final SimpleKeyPair _signing;
  final SimpleKeyPair _agreement;

  /// Clave pública Ed25519 (32 bytes): la identidad.
  final Uint8List signingKey;

  /// Clave pública X25519 (32 bytes): para que te escriban en privado.
  final Uint8List agreementKey;

  static const seedLength = 64;
  static final _ed = Ed25519();
  static final _x = X25519();
  static final _aead = Chacha20.poly1305Aead();
  static final _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  static const _dmInfo = 'centinela/dm/v1';
  static const _keyLength = 32;
  static const _nonceLength = 12;
  static const _macLength = 16;

  static Uint8List newSeed() => MeshPacket.randomBytes(seedLength);

  static Future<PersonalKeys> fromSeed(List<int> seed) async {
    if (seed.length != seedLength) throw ArgumentError('La semilla debe tener $seedLength bytes.');
    final signing = await _ed.newKeyPairFromSeed(seed.sublist(0, 32));
    final agreement = await _x.newKeyPairFromSeed(seed.sublist(32));
    final sPub = await signing.extractPublicKey();
    final aPub = await agreement.extractPublicKey();
    return PersonalKeys._(signing, agreement, Uint8List.fromList(sPub.bytes), Uint8List.fromList(aPub.bytes));
  }

  /// Código de 12 caracteres para comprobar en persona que es quien dice
  /// ser (como el "número de seguridad" de Signal).
  String get code => fingerprint(signingKey);

  static String fingerprint(List<int> signingKey) {
    final h = hashing.sha256.convert([...utf8.encode('centinela/id'), ...signingKey]).bytes;
    final hex = MeshPacket.bytesToHex(h.sublist(0, 6)).toUpperCase();
    return '${hex.substring(0, 4)}-${hex.substring(4, 8)}-${hex.substring(8)}';
  }

  /// Firma el paquete (todo salvo ttl y saltos).
  Future<MeshPacket> sign(MeshPacket p) async {
    final sig = await _ed.sign(p.signedPortion(signingKey), keyPair: _signing);
    return p.withSignature(signingKey, Uint8List.fromList(sig.bytes));
  }

  /// True si la firma es válida para la clave que trae el paquete.
  static Future<bool> verify(MeshPacket p) async {
    if (!p.isSigned) return false;
    try {
      return await _ed.verify(
        p.signedPortion(p.signerKey!),
        signature: Signature(p.signature!, publicKey: SimplePublicKey(p.signerKey!, type: KeyPairType.ed25519)),
      );
    } catch (_) {
      return false;
    }
  }

  /// Cifra [clear] para quien tenga la clave privada de [recipientKey].
  /// Clave efímera por mensaje (ECDH X25519 + HKDF-SHA256 + ChaCha20-Poly1305).
  /// Carga: | 32 clave efímera | 12 nonce | cifrado | 16 MAC |
  static Future<Uint8List> sealFor(List<int> recipientKey, List<int> clear, List<int> aad) async {
    final eph = await _x.newKeyPair();
    final ephPub = (await eph.extractPublicKey()).bytes;
    final key = await _dmKey(eph, recipientKey, ephPub, recipientKey);
    final box = await _aead.encrypt(clear, secretKey: key, nonce: _aead.newNonce(), aad: aad);
    return (BytesBuilder()
          ..add(ephPub)
          ..add(box.concatenation()))
        .toBytes();
  }

  /// Descifra un mensaje privado para este móvil. Null si no es para mí o
  /// está manipulado.
  Future<Uint8List?> openForMe(List<int> sealed, List<int> aad) async {
    if (sealed.length < _keyLength + _nonceLength + _macLength) return null;
    try {
      final ephPub = sealed.sublist(0, _keyLength);
      final key = await _dmKey(_agreement, ephPub, ephPub, agreementKey);
      final box = SecretBox.fromConcatenation(
        sealed.sublist(_keyLength),
        nonceLength: _nonceLength,
        macLength: _macLength,
      );
      return Uint8List.fromList(await _aead.decrypt(box, secretKey: key, aad: aad));
    } catch (_) {
      return null;
    }
  }

  static Future<SecretKey> _dmKey(
    SimpleKeyPair mine,
    List<int> theirs,
    List<int> ephPub,
    List<int> recipientPub,
  ) async {
    final shared = await _x.sharedSecretKey(
      keyPair: mine,
      remotePublicKey: SimplePublicKey(List.of(theirs), type: KeyPairType.x25519),
    );
    return _hkdf.deriveKey(secretKey: shared, nonce: [...ephPub, ...recipientPub], info: utf8.encode(_dmInfo));
  }
}
