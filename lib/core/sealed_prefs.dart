import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'vault.dart';
import 'key_value_store.dart';

/// La clave del móvil: 32 bytes al azar, creados la primera vez y guardados en
/// el almacén seguro del sistema (Android Keystore, iOS Keychain solo de este
/// dispositivo). No se copia a la nube ni a otro móvil.
abstract final class DeviceVault {
  static const _name = 'centinela.vault.v1';
  static const _storage = FlutterSecureStorage(
    // Legible con la pantalla bloqueada (el camino se guarda en segundo plano)
    // pero no antes del primer desbloqueo tras encender, ni en otro iPhone.
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  static Future<Vault?>? _vault;

  /// null si el almacén seguro no responde: se reintenta la próxima vez.
  static Future<Vault?> get() {
    final v = _vault ??= _load();
    v.then((x) {
      if (x == null && identical(_vault, v)) _vault = null;
    });
    return v;
  }

  /// Si el almacén seguro del sistema no contesta, se sigue sin cifrar lo
  /// nuevo (y sin tocar lo ya cifrado) en vez de bloquear la app.
  static const patience = Duration(seconds: 10);

  static Future<Vault?> _load() async {
    try {
      return await _open().timeout(patience);
    } catch (_) {
      return null;
    }
  }

  static Future<Vault?> _open() async {
    try {
      final saved = await _storage.read(key: _name);
      if (saved != null) return Vault(base64.decode(saved));
      final key = Vault.newKey();
      await _storage.write(key: _name, value: base64.encode(key));
      // Se relee: si no quedó guardada, cifrar con ella perdería los datos.
      return await _storage.read(key: _name) == base64.encode(key) ? Vault(key) : null;
    } catch (_) {
      return null;
    }
  }
}

/// Preferencias cifradas: lo mismo que [PrefsStore] pero cada valor va con
/// [Vault]. Lo que había en claro (versiones anteriores) se cifra al leerlo.
///
/// Si el almacén seguro no responde, lo nuevo se guarda en claro (mejor eso
/// que perder un punto) y lo que ya estaba cifrado no se toca: no se
/// sobrescribe una clave que no se ha podido leer.
class SealedPrefsStore implements KeyValueStore {
  SealedPrefsStore({KeyValueStore? inner, Future<Vault?> Function()? vault})
    : _inner = inner ?? PrefsStore(),
      _vault = vault ?? DeviceVault.get;

  /// El de la app: preferencias del móvil y la clave del almacén seguro.
  static final device = SealedPrefsStore();

  final KeyValueStore _inner;
  final Future<Vault?> Function() _vault;

  /// Claves cifradas que no se pudieron leer por falta de clave: no se pisan.
  final _locked = <String>{};

  @override
  Future<String?> read(String key) async {
    final stored = await _inner.read(key);
    if (stored == null) return null;
    final vault = await _vault();
    if (!Vault.isSealed(stored)) {
      // Dato antiguo en claro: se cifra ya, sin esperar a la próxima escritura.
      if (vault != null) await _inner.write(key, await vault.seal(stored));
      return stored;
    }
    if (vault == null) {
      _locked.add(key);
      return null;
    }
    _locked.remove(key);
    // Cifrado con otra clave (se perdió la del móvil): no hay forma de leerlo.
    return vault.open(stored);
  }

  @override
  Future<void> write(String key, String? value) async {
    if (_locked.contains(key)) return;
    if (value == null) return _inner.write(key, null);
    final vault = await _vault();
    await _inner.write(key, vault == null ? value : await vault.seal(value));
  }
}
