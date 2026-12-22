import 'package:path_provider/path_provider.dart';

import '../core/ble_scan_hub.dart';
import '../core/module.dart';
import '../modules/ai/ai_module.dart';
import '../modules/ai/edge_runtime.dart';
import '../modules/ai/vector_cache.dart';
import '../core/translate.dart';
import 'imint/network_kind.dart';
import 'keys/user_keys.dart';
import 'translate/mlkit_engine.dart';
import 'features.dart';
import 'night_probe.dart';
import '../modules/background/background_module.dart';
import '../modules/channels/channels_module.dart';
import '../modules/telegram/tdlib_link.dart';
import '../modules/telegram/telegram_module.dart';
import '../modules/compass/compass_module.dart';
import '../modules/pdr/pdr_module.dart';
import '../modules/emergency/emergency_module.dart';
import '../modules/energy/energy_module.dart';
import '../modules/environment/environment_module.dart';
import '../modules/intel/intel_module.dart';
import '../modules/mesh/mesh_module.dart';
import '../modules/navigation/navigation_module.dart';
import '../modules/osint/osint_module.dart';
import '../modules/watch/brief/brief_part.dart';
import '../modules/watch/cases/cases_part.dart';
import '../modules/watch/dims/dims_part.dart';
import '../modules/watch/east/east_part.dart';
import '../modules/watch/imint/imint_part.dart';
import '../modules/watch/store.dart';
import '../modules/watch/sweep/sweep_part.dart';
import '../modules/watch/voices/voices_part.dart';
import '../modules/watch/watch_module.dart';
import '../modules/radar_ble/radar_ble_module.dart';

/// ÚNICO sitio donde se conectan los módulos a la app.
/// Para añadir un módulo: créalo en `lib/modules/<nombre>/` y añádelo aquí.
///
/// Orden: inteligencia primero (no pierde eventos); segundo plano al final,
/// porque Android exige que los permisos de Bluetooth ya estén concedidos
/// antes de arrancar el servicio.
List<SurvivalModule> buildModules() {
  // Un solo escáner compartido; solo si algún módulo de Bluetooth está activo.
  final bleHub = Features.radar || Features.group ? UniversalBleScanHub() : null;
  // Un traductor para el vigía y los canales: comparten modelos y caché.
  final translator = Translator(engine: MlKitEngine.maybe());
  return [
    IntelModule(),
    WatchModule(
      parts: [
        SweepPart(),
        EastPart(),
        VoicesPart(),
        DimsPart(),
        CasesPart(),
        // Vigía por satélite: tope de datos de 300 MB al día con wifi, 25 MB sin él.
        ImintPart(unmetered: NetworkKind().unmetered),
        BriefPart(),
      ],
      disk: FileWatchDisk(),
      keys: AppWatchKeys(),
      // Traducción al español en el móvil (ML Kit); fuera de Android/iOS,
      // solo la IA local si la hay.
      translator: translator,
    ),
    // Centro de inteligencia: canales OSINT de Telegram, situados en el mapa.
    ChannelsModule(translator: translator),
    // Tu cuenta de Telegram (grupos privados), con TDLib. No se abre hasta que
    // la persona pone su clave de aplicación. Ver README, «Tu cuenta de Telegram».
    TelegramModule(
      connect: TdlibLink.open,
      dir: () async => '${(await getApplicationSupportDirectory()).path}/telegram',
    ),
    EnergyModule(),
    EnvironmentModule(),
    // En pausa hasta la siguiente fase (ver features.dart).
    if (Features.radar) RadarBleModule(hub: bleHub),
    if (Features.group) MeshModule(hub: bleHub),
    NavigationModule(),
    EmergencyModule(),
    CompassModule(),
    PdrModule(),
    OsintModule(worldEvery: const Duration(hours: 1), night: FlutterNightProbe(), translator: translator),
    AiModule(runtime: EdgeAiRuntime(), vectors: FileVectorCache()),
    BackgroundModule(),
  ];
}
