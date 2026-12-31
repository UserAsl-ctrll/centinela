import '../core/backup.dart';
import '../core/ble_scan_hub.dart';
import '../core/key_value_store.dart';
import '../core/module.dart';
import '../modules/ai/ai_module.dart';
import '../modules/ai/edge_runtime.dart';
import '../modules/ai/vector_cache.dart';
import '../core/translate.dart';
import 'imint/network_kind.dart';
import 'keys/user_keys.dart';
import 'translate/mlkit_engine.dart';
import 'translate/translations.dart';
import 'features.dart';
import 'night_probe.dart';
import '../modules/background/background_module.dart';
import '../modules/brain/brain_module.dart';
import '../modules/backup/backup_module.dart';
import '../modules/central/central_module.dart';
import '../modules/central/net.dart';
import '../modules/channels/channels_module.dart';
import '../modules/compass/compass_module.dart';
import '../modules/desk/desk_module.dart';
import '../modules/pdr/pdr_module.dart';
import '../modules/emergency/emergency_module.dart';
import '../modules/energy/energy_module.dart';
import '../modules/environment/environment_module.dart';
import '../modules/forecast/forecast_module.dart';
import '../modules/intel/intel_module.dart';
import '../modules/mesh/mesh_module.dart';
import '../modules/navigation/navigation_module.dart';
import '../modules/osint/osint_module.dart';
import '../modules/situation/situation_module.dart';
import '../modules/sos/sos_module.dart';
import '../modules/threats/threats_module.dart';
import '../modules/watch/brief/brief_part.dart';
import '../modules/watch/cases/cases_part.dart';
import '../modules/watch/cbrn/cbrn_part.dart';
import '../modules/watch/dims/dims_part.dart';
import '../modules/watch/east/east_part.dart';
import '../modules/watch/imint/imint_part.dart';
import '../modules/watch/news/news_part.dart';
import '../modules/watch/store.dart';
import '../modules/watch/sweep/sweep_part.dart';
import '../modules/watch/voices/voices_part.dart';
import '../modules/watch/watch_module.dart';
import '../modules/radar_ble/radar_ble_module.dart';

/// ÚNICO sitio donde se conectan los módulos a la app.
/// Para añadir un módulo: créalo en `lib/modules/<nombre>/` y añádelo aquí.
///
/// Orden: el mostrador de avisos lo primero de todo (así no se le escapa nada
/// de lo que digan los demás al arrancar), luego la inteligencia; segundo
/// plano al final,
/// porque Android exige que los permisos de Bluetooth ya estén concedidos
/// antes de arrancar el servicio.
List<SurvivalModule> buildModules() {
  // Un solo escáner compartido; solo si algún módulo de Bluetooth está activo.
  final bleHub = Features.radar || Features.group ? UniversalBleScanHub() : null;
  // Un traductor para el vigía y los canales: comparten modelos y caché.
  final translator = Translations.translator = Translator(engine: MlKitEngine.maybe());
  final sos = SosModule();
  // Los contactos de emergencia viven en Android: entran en la copia por aquí.
  BackupHooks.list
    ..removeWhere((h) => h.id == sos.id)
    ..add(BackupHook(id: sos.id, read: sos.exported, restore: sos.imported));
  // Los que saben partir de lo que ya ha hecho la central (el mismo motor en un
  // servidor, tool/central). El centro y el Mundo esperan a su respuesta unos
  // segundos antes de ponerse a leer cientos de fuentes por su cuenta.
  late final CentralModule central;
  Future<void> gate() => central.first();
  final situation = SituationModule(store: PrefsStore());
  final threats = ThreatsModule(store: PrefsStore());
  final watch = WatchModule(
    parts: [
      // Las noticias, lo primero: es lo que se enseña al abrir.
      // Cientos de fuentes: 36 MB al día como mucho con wifi, 15 MB sin él.
      NewsPart(unmetered: NetworkKind().unmetered),
      SweepPart(),
      EastPart(),
      VoicesPart(),
      DimsPart(),
      // Radiación, avisos químicos y biológicos, y consejos de viaje.
      CbrnPart(),
      CasesPart(),
      // Vigía por satélite: tope de datos de 300 MB al día con wifi, 25 MB sin él.
      ImintPart(unmetered: NetworkKind().unmetered),
      BriefPart(),
    ],
    disk: FileWatchDisk(),
    marks: PrefsStore(),
    keys: AppWatchKeys(),
    // Traducción al español en el móvil (ML Kit); fuera de Android/iOS,
    // solo la IA local si la hay.
    translator: translator,
    gate: gate,
  );
  final osint = OsintModule(worldEvery: const Duration(hours: 1), night: FlutterNightProbe(), translator: translator, gate: gate);
  // La inteligencia: después del motor, para saber qué hay instalado.
  final brain = BrainModule(store: PrefsStore(), unmetered: NetworkKind().unmetered, keys: AppWatchKeys().read);
  central = CentralModule(
    shares: [watch, osint, situation, threats, brain],
    disk: FileCentralDisk(),
    store: PrefsStore(),
    unmetered: NetworkKind().unmetered,
  );
  return [
    // La copia de seguridad, antes que nadie: escribe lo recuperado antes de
    // que los demás lean lo suyo.
    BackupModule(),
    // El único que decide qué llega a la persona y qué suena.
    DeskModule(store: PrefsStore()),
    // Junta todas las capas en unas pocas situaciones estratégicas. Antes que
    // las que recogen: enseña al momento lo último que se sabía.
    situation,
    // El libro de pronósticos, antes que quien los hace: no se pierde ninguno.
    ForecastModule(store: PrefsStore()),
    // Amenazas: lo que aún no ha pasado, con lo que conviene hacer.
    threats,
    IntelModule(),
    watch,
    // Centro de inteligencia: canales OSINT de Telegram, con el sitio del que hablan.
    ChannelsModule(translator: translator),
    EnergyModule(),
    EnvironmentModule(),
    // En pausa hasta la siguiente fase (ver features.dart).
    if (Features.radar) RadarBleModule(hub: bleHub),
    if (Features.group) MeshModule(hub: bleHub),
    // Antes que la ubicación y el número del país: los guarda para la alarma.
    sos,
    NavigationModule(),
    EmergencyModule(),
    CompassModule(),
    PdrModule(),
    osint,
    AiModule(runtime: EdgeAiRuntime(), vectors: FileVectorCache()),
    brain,
    // La última de las que recogen: reparte a los demás, que ya están en marcha.
    central,
    BackgroundModule(),
  ];
}
