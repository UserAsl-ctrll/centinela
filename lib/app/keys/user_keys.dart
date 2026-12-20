import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../modules/watch/watch_module.dart';

/// Una clave opcional del usuario para una fuente.
class KeySpec {
  const KeySpec({
    required this.id,
    required this.service,
    required this.label,
    required this.help,
    required this.url,
    this.secret = true,
  });

  /// Nombre con el que la leen los recolectores (CollectContext.keys).
  final String id;
  final String service;
  final String label;

  /// Cómo conseguirla, en una o dos frases.
  final String help;
  final String url;

  /// Se oculta al escribirla.
  final bool secret;
}

abstract final class UserKeySpecs {
  static const cdseId = 'cdse_id';
  static const cdseSecret = 'cdse_secret';

  static const all = <KeySpec>[
    KeySpec(
      id: cdseId,
      service: 'Copernicus Data Space',
      label: 'Client ID',
      secret: false,
      url: 'https://dataspace.copernicus.eu',
      help:
          'Cuenta gratuita. En el Dashboard: User Settings → OAuth clients → Create. Copia el client ID y el secret '
          'enseguida (el secret no se vuelve a mostrar). Da imágenes recientes de Sentinel-2, vegetación, quemado y '
          'radar Sentinel-1 (10.000 unidades al mes).',
    ),
    KeySpec(
      id: cdseSecret,
      service: 'Copernicus Data Space',
      label: 'Client secret',
      url: 'https://dataspace.copernicus.eu',
      help: 'El secret del mismo cliente OAuth.',
    ),
    KeySpec(
      id: 'earthdata',
      service: 'NASA Earthdata',
      label: 'Token',
      url: 'https://urs.earthdata.nasa.gov',
      help: 'Opcional: datos de luces de noche de más detalle. Sin él, la app usa las capas públicas.',
    ),
    KeySpec(
      id: 'metaculus',
      service: 'Metaculus',
      label: 'Token',
      url: 'https://www.metaculus.com',
      help: 'Opcional: pronósticos agregados como segunda opinión.',
    ),
    KeySpec(
      id: 'cloudflare',
      service: 'Cloudflare Radar',
      label: 'Token',
      url: 'https://radar.cloudflare.com',
      help: 'Opcional: cortes de internet y ciberataques por país.',
    ),
    KeySpec(
      id: 'agsi',
      service: 'GIE AGSI+',
      label: 'Clave',
      url: 'https://agsi.gie.eu',
      help: 'Opcional: gas almacenado en Bélgica y la UE.',
    ),
    KeySpec(
      id: 'entsoe',
      service: 'ENTSO-E',
      label: 'Token',
      url: 'https://transparency.entsoe.eu',
      help: 'Opcional: electricidad europea (generación, cortes).',
    ),
  ];
}

/// Dónde se guardan: cifrado en el móvil (Keystore de Android). Nunca se
/// registran ni se mandan a otro sitio que su propio servicio.
abstract class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String? value);
}

class DeviceSecretStore implements SecretStore {
  const DeviceSecretStore();
  static const _s = FlutterSecureStorage();
  static const _prefix = 'centinela.key.';

  @override
  Future<String?> read(String key) async {
    try {
      return await _s.read(key: '$_prefix$key');
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, String? value) async {
    if (value == null || value.isEmpty) {
      await _s.delete(key: '$_prefix$key');
    } else {
      await _s.write(key: '$_prefix$key', value: value);
    }
  }
}

class MemorySecretStore implements SecretStore {
  MemorySecretStore([Map<String, String>? data]) : data = data ?? {};
  final Map<String, String> data;

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String? value) async {
    if (value == null || value.isEmpty) {
      data.remove(key);
    } else {
      data[key] = value;
    }
  }
}

/// Las claves del usuario.
class UserKeys {
  UserKeys([this.store = const DeviceSecretStore()]);
  final SecretStore store;

  Future<String?> get(String id) => store.read(id);

  Future<void> set(String id, String? value) => store.write(id, value?.trim());

  /// Todas las que hay (para los recolectores).
  Future<Map<String, String>> all() async => {
    for (final s in UserKeySpecs.all)
      if ((await store.read(s.id)) case final v? when v.isNotEmpty) s.id: v,
  };

  Future<({String id, String secret})?> copernicus() async {
    final id = await store.read(UserKeySpecs.cdseId);
    final secret = await store.read(UserKeySpecs.cdseSecret);
    if (id == null || id.isEmpty || secret == null || secret.isEmpty) return null;
    return (id: id, secret: secret);
  }
}

/// Para el centro de inteligencia: lee las claves del móvil en cada vuelta.
class AppWatchKeys implements WatchKeys {
  AppWatchKeys([UserKeys? keys]) : keys = keys ?? UserKeys();
  final UserKeys keys;

  @override
  Future<Map<String, String>> read() => keys.all();
}
