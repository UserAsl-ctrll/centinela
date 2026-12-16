/// Contratos de eventos compartidos entre módulos.
///
/// Regla de arquitectura: los módulos NO se importan entre sí. Cooperan
/// publicando y escuchando estos eventos a través del [EventBus].
/// Un evento nuevo que vaya a consumir otro módulo se añade aquí.
library;

/// Base de todo evento. Inmutable, con origen y marca de tiempo.
abstract class AppEvent {
  const AppEvent({required this.source, required this.at});

  /// Id del módulo que lo publicó.
  final String source;
  final DateTime at;
}

// ---------------------------------------------------------------- entorno --

/// Lectura cruda de presión atmosférica.
class PressureSample extends AppEvent {
  const PressureSample({required super.source, required super.at, required this.hPa});
  final double hPa;
}

/// Tendencia de presión extrapolada a 3 horas (convención meteorológica).
class PressureTrend extends AppEvent {
  const PressureTrend({
    required super.source,
    required super.at,
    required this.currentHPa,
    required this.changePer3h,
    required this.windowMinutes,
  });
  final double currentHPa;

  /// hPa por 3 h. Negativo = la presión cae.
  final double changePer3h;

  /// Minutos de datos que respaldan la tendencia.
  final int windowMinutes;
}

// ---------------------------------------------------------------- energía --

class BatteryStatus extends AppEvent {
  const BatteryStatus({required super.source, required super.at, required this.level, required this.charging});

  /// 0–100.
  final int level;
  final bool charging;
}

class BatteryForecast extends AppEvent {
  const BatteryForecast({
    required super.source,
    required super.at,
    required this.level,
    required this.percentPerHour,
    required this.minutesToEmpty,
  });
  final int level;

  /// Ritmo de descarga observado (positivo = se descarga).
  final double percentPerHour;

  /// Minutos hasta el 5 %. Null si no se descarga o faltan datos.
  final int? minutesToEmpty;
}

// ------------------------------------------------------------------ radar --

/// Un emisor de radio cercano (p. ej. un móvil o reloj por Bluetooth).
class ProximityDetected extends AppEvent {
  const ProximityDetected({
    required super.source,
    required super.at,
    required this.key,
    required this.rssi,
    required this.distanceM,
    required this.approaching,
    this.label,
  });

  /// Identificador anónimo (hash con sal de sesión), nunca la MAC real.
  final String key;
  final int rssi;

  /// Estimación aproximada; el RSSI es ruidoso (±50 %).
  final double distanceM;
  final bool approaching;
  final String? label;
}

// ------------------------------------------------------------ inteligencia --

enum AlertLevel { info, warning, critical }

class Alert extends AppEvent {
  const Alert({
    required super.source,
    required super.at,
    required this.ruleId,
    required this.level,
    required this.title,
    required this.body,
    this.confidence = 1.0,
  });
  final String ruleId;
  final AlertLevel level;
  final String title;
  final String body;

  /// 0–1. Sube cuando varias fuentes independientes coinciden.
  final double confidence;
}

// ------------------------------------------------------------------ núcleo --

enum EnergyMode {
  /// Todos los sensores a ritmo alto.
  patrol,

  /// Muestreo espaciado para durar más.
  saver,
}

class EnergyModeChanged extends AppEvent {
  const EnergyModeChanged({required super.source, required super.at, required this.mode});
  final EnergyMode mode;
}
