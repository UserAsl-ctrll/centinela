import 'dart:async';

import '../../core/ble_scan_hub.dart';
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

class _HubScanner implements BleScanner {
  _HubScanner(this._hub);
  final BleScanHub _hub;

  @override
  Future<Availability> prepare() => bluetoothAvailability();

  @override
  Stream<({String id, int rssi, String? name})> get results =>
      _hub.results.map((r) => (id: r.id, rssi: r.rssi, name: r.name));

  /// Sin filtro: el radar quiere ver cualquier dispositivo.
  @override
  Future<void> start() => _hub.demand('radar_ble');

  @override
  Future<void> stop() => _hub.release('radar_ble');
}

/// Radar de proximidad: detecta emisores Bluetooth (móviles, relojes,
/// auriculares…) y si se acercan. No detecta a quien no lleve electrónica.
class RadarBleModule implements SurvivalModule {
  RadarBleModule({BleScanHub? hub, BleScanner? scanner, ProximityTracker? tracker})
    : _scanner = scanner ?? _HubScanner(hub ?? UniversalBleScanHub()),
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
