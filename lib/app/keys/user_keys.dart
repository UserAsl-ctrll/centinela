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

  /// Segunda opinión con IA en la nube (vigía por satélite).
  static const gemini = 'gemini';
  static const geminiModel = 'gemini_model';
  static const openai = 'openai';
  static const openaiModel = 'openai_model';
  static const anthropic = 'anthropic';
  static const anthropicModel = 'anthropic_model';

  /// Las de la IA en la nube: solo las usa la segunda opinión, nunca los
  /// recolectores del vigía.
  static const ai = {gemini, geminiModel, openai, openaiModel, anthropic, anthropicModel};

  /// SkyFi (opcional, de pago): solo la usa el centro de alta resolución.
  static const skyfi = 'skyfi';

  static const _aiHelp =
      'Solo se usa cuando pides una segunda opinión en el vigía por satélite. Se manda el antes y el después del '
      'sitio (imágenes públicas Sentinel), sus datos públicos y lo medido; nada tuyo. Puede tener coste según tu '
      'cuenta. En «Modelo» puedes poner otro; vacío, se usa el recomendado.';

  static const all = <KeySpec>[
    KeySpec(
      id: cdseId,
      service: 'Copernicus Data Space',
      label: 'Client ID',
      secret: false,
      url: 'https://dataspace.copernicus.eu',
      help:
          'Opcional: sin ella ya se ven imágenes recientes, vegetación, quemado y radar (Planetary Computer). Con ella, '
          'además mosaicos de Copernicus con menos nubes y radar corregido del relieve (10.000 unidades al mes). '
          'En el Dashboard: User Settings → OAuth clients → Create; copia el client ID y el secret enseguida.',
    ),
    KeySpec(
      id: cdseSecret,
      service: 'Copernicus Data Space',
      label: 'Client secret',
      url: 'https://dataspace.copernicus.eu',
      help: 'El secret del mismo cliente OAuth.',
    ),
    KeySpec(
      id: 'esri',
      service: 'Esri (ArcGIS Location Platform)',
      label: 'API key',
      url: 'https://location.arcgis.com',
      help:
          'Opcional: satélite de mucho detalle (submétrico en muchas ciudades) en «Ver el mundo». Cuenta gratuita: '
          '2.000.000 teselas al mes. Crea una API key con permiso de «Basemaps».',
    ),
    KeySpec(
      id: 'maptiler',
      service: 'MapTiler',
      label: 'API key',
      url: 'https://cloud.maptiler.com',
      help:
          'Opcional: satélite y fotos aéreas de detalle. Plan gratuito: 100.000 peticiones al mes, solo uso personal '
          'o no comercial. La clave está en «API keys» de tu cuenta.',
    ),
    KeySpec(
      id: 'mapbox',
      service: 'Mapbox',
      label: 'Token público',
      url: 'https://account.mapbox.com',
      help:
          'Opcional: satélite de detalle. Cuenta gratuita: 750.000 teselas al mes. Usa el token público por defecto '
          '(empieza por pk.).',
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
      id: 'brave',
      service: 'Brave Search',
      label: 'API key',
      url: 'https://api-dashboard.search.brave.com',
      help:
          'Opcional: que la inteligencia busque en toda la web. Sin ella usa Wikipedia, GDELT y lo ya leído. Puede '
          'tener coste según tu cuenta: míralo antes de crearla.',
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
    KeySpec(
      id: gemini,
      service: 'Google Gemini',
      label: 'API key',
      url: 'https://aistudio.google.com/apikey',
      help: 'Opcional. $_aiHelp La clave se crea en Google AI Studio («Get API key») y solo va a Google.',
    ),
    KeySpec(
      id: geminiModel,
      service: 'Google Gemini',
      label: 'Modelo (opcional)',
      secret: false,
      url: 'https://aistudio.google.com/apikey',
      help: 'El modelo de Gemini que mira las imágenes.',
    ),
    KeySpec(
      id: openai,
      service: 'OpenAI',
      label: 'API key',
      url: 'https://platform.openai.com/api-keys',
      help: 'Opcional. $_aiHelp La clave se crea en «API keys» de tu cuenta y solo va a OpenAI.',
    ),
    KeySpec(
      id: openaiModel,
      service: 'OpenAI',
      label: 'Modelo (opcional)',
      secret: false,
      url: 'https://platform.openai.com/api-keys',
      help: 'El modelo de OpenAI que mira las imágenes.',
    ),
    KeySpec(
      id: anthropic,
      service: 'Anthropic (Claude)',
      label: 'API key',
      url: 'https://platform.claude.com',
      help: 'Opcional. $_aiHelp La clave se crea en la consola de Claude («API keys») y solo va a Anthropic.',
    ),
    KeySpec(
      id: anthropicModel,
      service: 'Anthropic (Claude)',
      label: 'Modelo (opcional)',
      secret: false,
      url: 'https://platform.claude.com',
      help: 'El modelo de Claude que mira las imágenes.',
    ),
    KeySpec(
      id: skyfi,
      service: 'SkyFi (opcional, de pago)',
      label: 'API key',
      url: 'https://app.skyfi.com',
      help:
          'Opcional y de pago: Centinela no lo necesita, porque usa primero lo gratuito (Esri Wayback y datos '
          'abiertos de Umbra, Capella y Satellogic). Con tu clave se ve también el catálogo de SkyFi (Vantor, '
          'Airbus, Planet…, desde unos 4 USD/km²). Ver el catálogo es gratis; comprar, no: cada compra se confirma '
          'en pantalla con el precio a la vista, se paga con tu cuenta de SkyFi y nunca pasa del tope mensual que '
          'pongas (0 USD por defecto: no se compra nada). La clave está en tu cuenta de SkyFi y solo va a SkyFi.',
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

  /// Todas las que hay para los recolectores (sin las de la IA en la nube ni
  /// la de SkyFi).
  Future<Map<String, String>> all() async => {
    for (final s in UserKeySpecs.all.where((s) => !UserKeySpecs.ai.contains(s.id) && s.id != UserKeySpecs.skyfi))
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
