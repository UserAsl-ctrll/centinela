import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

/// Cifra lo que Centinela guarda en el móvil (AES-256-GCM): quien coja el
/// móvil, o una copia de sus archivos, no lee el camino, los puntos, los
/// contactos ni los mensajes sin la clave, que vive aparte en el almacén
/// seguro del sistema (ver `DeviceVault`).
///
/// Formato de un valor guardado: `cv1:` + base64(nonce de 12 bytes + texto
/// cifrado + etiqueta de 16). GCM detecta cualquier cambio en el texto cifrado.
class Vault {
  Vault(List<int> key) : _key = SecretKey(List.unmodifiable(key)) {
    if (key.length != keyLength) throw ArgumentError('La clave tiene $keyLength bytes, no ${key.length}');
  }

  static const keyLength = 32;
  static const _tag = 'cv1:';
  static final _aes = AesGcm.with256bits();
  final SecretKey _key;

  /// Una clave nueva al azar (generador del sistema).
  static List<int> newKey() {
    final r = Random.secure();
    return List.generate(keyLength, (_) => r.nextInt(256));
  }

  /// Si el valor ya está cifrado (y no es un dato antiguo en claro).
  static bool isSealed(String stored) => stored.startsWith(_tag);

  Future<String> seal(String plain) async {
    final box = await _aes.encrypt(utf8.encode(plain), secretKey: _key);
    return '$_tag${base64.encode(box.concatenation())}';
  }

  /// El texto en claro. Un dato antiguo sin cifrar se devuelve tal cual (para
  /// migrarlo); uno cifrado con otra clave o estropeado da null.
  Future<String?> open(String stored) async {
    if (!isSealed(stored)) return stored;
    try {
      final box = SecretBox.fromConcatenation(
        base64.decode(stored.substring(_tag.length)),
        nonceLength: _aes.nonceLength,
        macLength: _aes.macAlgorithm.macLength,
      );
      return utf8.decode(await _aes.decrypt(box, secretKey: _key));
    } catch (_) {
      return null;
    }
  }
}
