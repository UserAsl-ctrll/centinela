import 'dart:async';

import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/emergency.dart';
import '../../core/events.dart';
import '../../core/geo.dart';
import '../../core/module.dart';

/// Carga las fronteras y los números (en los tests, unos falsos).
typedef DirectoryLoader = Future<EmergencyDirectory> Function();

/// Recuerda el último país entre sesiones (sin GPS al arrancar, vale el de ayer).
abstract class CountryMemory {
  Future<String?> load();
  Future<void> save(String cc);
}

/// Número de emergencia del país donde estás, sin conexión.
///
/// Mira el GPS como mucho una vez cada [checkEvery] o al moverte [checkKm]: saber
/// el país cuesta recorrer unas fronteras (~1 ms), no merece hacerlo en cada lectura.
class EmergencyModule implements SurvivalModule {
  EmergencyModule({DirectoryLoader? load, CountryMemory? memory})
    : _load = load ?? _assets,
      _memory = memory ?? _PrefsMemory();

  final DirectoryLoader _load;
  final CountryMemory _memory;
  EmergencyDirectory? _dir;
  StreamSubscription<LocationFix>? _sub;
  GeoPoint? _checkedAt;
  DateTime? _checkedWhen;
  String? _cc;
  bool _confirmed = false; // _cc visto con el GPS en esta sesión

  static const checkEvery = Duration(minutes: 10);
  static const checkKm = 3.0;

  static Future<EmergencyDirectory> _assets() async {
    final borders = await rootBundle.load('assets/emergency/paises.bin');
    final numbers = await rootBundle.loadString('assets/emergency/numeros.json');
    return EmergencyDirectory.parse(borders.buffer.asUint8List(borders.offsetInBytes, borders.lengthInBytes), numbers);
  }

  @override
  String get id => 'emergency';
  @override
  String get name => 'Emergencias';
  @override
  String get description => 'Número de emergencia del país donde estás, también sin cobertura.';
  @override
  EnergyCost get energyCost => EnergyCost.low;

  @override
  Future<Availability> checkAvailability() async => const Availability.ok();

  @override
  Future<void> start(ModuleContext ctx) async {
    final dir = _dir = await _load();
    final saved = await _memory.load();
    _cc = saved;
    ctx.bus.publish(
      EmergencyInfo(
        source: id,
        at: ctx.now(),
        contact: saved == null ? EmergencyContact.unknown : dir.forCountry(saved),
        fromMemory: saved != null,
      ),
    );
    _sub = ctx.bus.on<LocationFix>().listen((fix) => _onFix(ctx, fix));
  }

  void _onFix(ModuleContext ctx, LocationFix fix) {
    final dir = _dir;
    if (dir == null) return;
    final now = ctx.now();
    final last = _checkedAt;
    final recent = _checkedWhen != null && now.difference(_checkedWhen!) < checkEvery;
    if (last != null && recent && Geo.distanceM(last, fix.point) < checkKm * 1000) return;
    _checkedAt = fix.point;
    _checkedWhen = now;
    final cc = dir.countryAt(fix.point);
    // En alta mar se queda el último país; el mismo país, ya confirmado, no se repite.
    if (cc == null || (cc == _cc && _confirmed)) return;
    _cc = cc;
    _confirmed = true;
    ctx.bus.publish(EmergencyInfo(source: id, at: now, contact: dir.forCountry(cc)));
    unawaited(_memory.save(cc));
  }

  @override
  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    _checkedAt = null;
    _checkedWhen = null;
    _confirmed = false;
  }
}

class _PrefsMemory implements CountryMemory {
  static const _key = 'emergency.country';

  @override
  Future<String?> load() async => (await SharedPreferences.getInstance()).getString(_key);

  @override
  Future<void> save(String cc) async => (await SharedPreferences.getInstance()).setString(_key, cc);
}
