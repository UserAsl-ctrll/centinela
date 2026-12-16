import 'package:flutter/foundation.dart';

import 'blackboard.dart';
import 'event_bus.dart';
import 'events.dart';

/// Contrato que cumple todo módulo. Añadir un módulo = implementar esto y
/// registrarlo en `lib/app/registry.dart`. Nada más.
abstract class SurvivalModule {
  /// Id estable, en minúsculas (p. ej. `radar_ble`).
  String get id;

  /// Nombre para la interfaz.
  String get name;

  /// Qué hace, en una frase, para la interfaz.
  String get description;

  EnergyCost get energyCost;

  /// Comprueba hardware y permisos. Puede pedir permisos al usuario.
  Future<Availability> checkAvailability();

  Future<void> start(ModuleContext ctx);

  Future<void> stop();
}

enum EnergyCost { low, medium, high }

class Availability {
  const Availability.ok() : ok = true, reason = null;
  const Availability.unavailable(String this.reason) : ok = false;
  final bool ok;
  final String? reason;
}

/// Lo único que un módulo recibe del núcleo.
class ModuleContext {
  ModuleContext({required this.bus, required this.blackboard, required this.energyMode, DateTime Function()? clock})
    : now = clock ?? DateTime.now;

  final EventBus bus;
  final Blackboard blackboard;

  /// Modo de energía vigente. Los módulos ajustan su ritmo al cambiar.
  final ValueListenable<EnergyMode> energyMode;

  /// Reloj inyectable para tests.
  final DateTime Function() now;
}

/// Error con un mensaje pensado para el usuario (se muestra tal cual).
class ModuleFailure implements Exception {
  const ModuleFailure(this.message);
  final String message;
  @override
  String toString() => message;
}
