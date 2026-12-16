import '../core/module.dart';
import '../modules/energy/energy_module.dart';
import '../modules/environment/environment_module.dart';
import '../modules/intel/intel_module.dart';
import '../modules/radar_ble/radar_ble_module.dart';

/// ÚNICO sitio donde se conectan los módulos a la app.
/// Para añadir un módulo: créalo en `lib/modules/<nombre>/` y añádelo aquí.
/// El orden importa poco: inteligencia primero para no perder eventos.
List<SurvivalModule> buildModules() => [IntelModule(), EnergyModule(), EnvironmentModule(), RadarBleModule()];
