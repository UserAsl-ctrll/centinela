import 'dart:async';

import 'package:universal_ble/universal_ble.dart';

import '../../core/events.dart';
import '../../core/module.dart';
import 'proximity_tracker.dart';

/// Escáner Bluetooth inyectable (real o simulado en tests).
abstract class BleScanner {
  Future<Availability> prepare();
  Stream<({String id, int rssi, String? name})> get results;
  Future<void> start();
  Future<void> stop();
}

class _PlatformScanner implements BleScanner {
  @override
  Future<Availability> prepare() async {
    try {
      await UniversalBle.requestPermissions();
    } catch (_) {
      return const Availability.unavailable('Permiso de Bluetooth denegado.');
    }
    final state = await UniversalBle.getBluetoothAvailabilityState();
    return switch (state) {
      AvailabilityState.poweredOn => const Availability.ok(),
      AvailabilityState.poweredOff => const Availability.unavailable(
        'Bluetooth apagado. Actívalo y reinicia el módulo.',
      ),
      AvailabilityState.unsupported => const Availability.unavailable('Este dispositivo no tiene Bluetooth LE.'),
      AvailabilityState.unauthorized => const Availability.unavailable('Permiso de Bluetooth denegado.'),
      _ => const Availability.unavailable('Bluetooth no disponible ahora mismo.'),
    };
  }

  @override
  Stream<({String id, int rssi, String? name})> get results =>
      UniversalBle.scanStream.where((d) => d.rssi != null).map((d) => (id: d.deviceId, rssi: d.rssi!, name: d.name));

  @override
  Future<void> start() => UniversalBle.startScan();

  @override
  Future<void> stop() => UniversalBle.stopScan();
}

/// Radar de proximidad: detecta emisores Bluetooth (móviles, relojes,
/// auriculares…) y si se acercan. No detecta a quien no lleve electrónica.
class RadarBleModule implements SurvivalModule {
  RadarBleModule({BleScanner? scanner, ProximityTracker? tracker})
    : _scanner = scanner ?? _PlatformScanner(),
      _tracker = tracker ?? ProximityTracker();

  final BleScanner _scanner;
  final ProximityTracker _tracker;
  StreamSubscription<({String id, int rssi, String? name})>? _sub;
  Timer? _dutyCycle;
  ModuleContext? _ctx;
  bool _scanning = false;

  /// En modo ahorro: escanea [saverOn] de cada [saverPeriod].
  static const saverOn = Duration(seconds: 10);
  static const saverPeriod = Duration(seconds: 60);

  @override
  String get id => 'radar_ble';
  @override
  String get name => 'Radar Bluetooth';
  @override
  String get description => 'Detecta dispositivos cercanos y si se acercan (10–100 m).';
  @override
  EnergyCost get energyCost => EnergyCost.medium;

  @override
  Future<Availability> checkAvailability() => _scanner.prepare();

  @override
  Future<void> start(ModuleContext ctx) async {
    _ctx = ctx;
    _sub = _scanner.results.listen((r) {
      final reading = _tracker.observe(r.id, r.rssi, ctx.now(), name: r.name);
      if (reading == null) return;
      ctx.bus.publish(
        ProximityDetected(
          source: id,
          at: ctx.now(),
          key: reading.key,
          rssi: reading.rssi,
          distanceM: reading.distanceM,
          approaching: reading.approaching,
          label: reading.label,
        ),
      );
    });
    ctx.energyMode.addListener(_applyMode);
    await _applyMode();
  }

  Future<void> _applyMode() async {
    final ctx = _ctx;
    if (ctx == null) return;
    _dutyCycle?.cancel();
    if (ctx.energyMode.value == EnergyMode.patrol) {
      await _setScanning(true);
    } else {
      await _setScanning(false);
      _dutyCycle = Timer.periodic(saverPeriod, (_) async {
        await _setScanning(true);
        await Future<void>.delayed(saverOn);
        // Si mientras tanto se volvió a patrulla, el escaneo sigue.
        if (_ctx?.energyMode.value == EnergyMode.saver) await _setScanning(false);
      });
    }
  }

  Future<void> _setScanning(bool on) async {
    if (on == _scanning) return;
    _scanning = on;
    on ? await _scanner.start() : await _scanner.stop();
  }

  @override
  Future<void> stop() async {
    _ctx?.energyMode.removeListener(_applyMode);
    _dutyCycle?.cancel();
    await _setScanning(false);
    await _sub?.cancel();
    _ctx = null;
  }
}
