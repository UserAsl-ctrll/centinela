import 'dart:async';

import 'package:universal_ble/universal_ble.dart';

import 'module.dart';

/// Resultado de escaneo Bluetooth, independiente del plugin.
class BleScanResult {
  const BleScanResult({required this.id, required this.rssi, this.name, this.services = const []});
  final String id;
  final int rssi;
  final String? name;

  /// UUIDs de servicio anunciados, en minúsculas.
  final List<String> services;
}

/// El escáner Bluetooth es un recurso único del móvil. Varios módulos lo
/// comparten a través de este hub: cada uno declara qué necesita y el hub
/// decide un solo escaneo que satisface a todos.
abstract class BleScanHub {
  Stream<BleScanResult> get results;

  /// [services] null = escaneo sin filtro (ve todo). Con filtro, Android
  /// sigue escaneando con la pantalla apagada; sin filtro, no.
  Future<void> demand(String owner, {List<String>? services});
  Future<void> release(String owner);
}

class UniversalBleScanHub implements BleScanHub {
  final _demands = <String, List<String>?>{};
  ScanPlan? _active;
  Future<void> _pending = Future.value();

  @override
  Stream<BleScanResult> get results => UniversalBle.scanStream
      .where((d) => d.rssi != null)
      .map(
        (d) => BleScanResult(
          id: d.deviceId,
          rssi: d.rssi!,
          name: d.name,
          services: [for (final s in d.services) s.toLowerCase()],
        ),
      );

  @override
  Future<void> demand(String owner, {List<String>? services}) {
    _demands[owner] = services?.map((s) => s.toLowerCase()).toList();
    return _apply();
  }

  @override
  Future<void> release(String owner) {
    _demands.remove(owner);
    return _apply();
  }

  /// Serializa los cambios: el plugin no tolera start/stop solapados.
  Future<void> _apply() => _pending = _pending.then((_) => _reconcile()).catchError((_) {});

  Future<void> _reconcile() async {
    final wanted = ScanPlan.from(_demands);
    if (wanted == _active) return;
    if (_active != null) await UniversalBle.stopScan();
    _active = wanted;
    if (wanted == null) return;
    await UniversalBle.startScan(
      scanFilter: wanted.services == null ? null : ScanFilter(withServices: wanted.services!),
    );
  }
}

/// Qué escaneo hace falta para satisfacer todas las demandas. Público para tests.
class ScanPlan {
  const ScanPlan(this.services);
  final List<String>? services;

  /// Sin demandas → no escanear. Alguien sin filtro → sin filtro. Si no,
  /// la unión de los filtros.
  static ScanPlan? from(Map<String, List<String>?> demands) {
    if (demands.isEmpty) return null;
    if (demands.values.any((s) => s == null)) return const ScanPlan(null);
    return ScanPlan(({for (final s in demands.values) ...s!}.toList()..sort()));
  }

  @override
  bool operator ==(Object other) =>
      other is ScanPlan &&
      ((services == null && other.services == null) ||
          (services != null && other.services != null && services!.join(',') == other.services!.join(',')));

  @override
  int get hashCode => services?.join(',').hashCode ?? 0;
}

/// Pide permisos de Bluetooth y comprueba que está encendido. Compartido
/// por todos los módulos que usan Bluetooth.
Future<Availability> bluetoothAvailability() async {
  try {
    await UniversalBle.requestPermissions();
  } catch (_) {
    return const Availability.unavailable('Permiso de Bluetooth denegado.');
  }
  final state = await UniversalBle.getBluetoothAvailabilityState();
  return switch (state) {
    AvailabilityState.poweredOn => const Availability.ok(),
    AvailabilityState.poweredOff => const Availability.unavailable('Bluetooth apagado. Actívalo y reinicia la app.'),
    AvailabilityState.unsupported => const Availability.unavailable('Este dispositivo no tiene Bluetooth LE.'),
    AvailabilityState.unauthorized => const Availability.unavailable('Permiso de Bluetooth denegado.'),
    _ => const Availability.unavailable('Bluetooth no disponible ahora mismo.'),
  };
}
