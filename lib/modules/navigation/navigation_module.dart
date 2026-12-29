import 'dart:async';
import 'dart:io' show Platform;

import 'package:geolocator/geolocator.dart';

import '../../core/events.dart';
import '../../core/module.dart';
import '../../core/sealed_prefs.dart';
import 'track.dart';

typedef RawFix = ({GeoPoint point, double accuracyM, double? altitudeM, double? speedMps});

/// Acceso al GPS detrás de una interfaz pequeña (los tests usan uno falso).
abstract class LocationSource {
  Future<Availability> availability();
  Stream<RawFix> positions({required bool saver});
}

/// Guardado del camino y los puntos.
abstract class NavStore {
  Future<(List<GeoPoint>, double)?> loadTrack();
  Future<void> saveTrack(List<GeoPoint> points, double lengthM);
  Future<List<Waypoint>> loadWaypoints();
  Future<void> saveWaypoints(List<Waypoint> w);
  Future<List<MapZone>> loadZones();
  Future<void> saveZones(List<MapZone> z);
}

/// GPS, puntos marcados y camino de vuelta. Todo sin internet.
class NavigationModule implements SurvivalModule {
  NavigationModule({LocationSource? location, NavStore? store, this.saveEvery = const Duration(seconds: 30)})
    : _location = location ?? GeolocatorSource(),
      _store = store ?? _PrefsNavStore();

  final LocationSource _location;
  final NavStore _store;
  final Duration saveEvery;

  late TrackRecorder _track;
  var _waypoints = <Waypoint>[];
  var _zones = <MapZone>[];
  RawFix? _last;
  StreamSubscription<RawFix>? _gps;
  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _saveTimer;
  bool _dirty = false;
  ModuleContext? _ctx;

  static const names = {
    WaypointKind.camp: 'Campamento',
    WaypointKind.water: 'Agua',
    WaypointKind.vehicle: 'Vehículo',
    WaypointKind.shelter: 'Refugio',
    WaypointKind.danger: 'Peligro',
    WaypointKind.other: 'Punto',
    WaypointKind.home: 'Casa',
    WaypointKind.meeting: 'Encuentro',
    WaypointKind.friend: 'Amigos y familia',
    WaypointKind.food: 'Comida',
    WaypointKind.health: 'Salud',
    WaypointKind.emergency: 'Emergencia',
    WaypointKind.supplies: 'Reservas',
  };

  @override
  String get id => 'navigation';
  @override
  String get name => 'Navegación';
  @override
  String get description => 'GPS sin cobertura: puntos marcados y camino de vuelta.';
  @override
  EnergyCost get energyCost => EnergyCost.medium;

  @override
  Future<Availability> checkAvailability() => _location.availability();

  @override
  Future<void> start(ModuleContext ctx) async {
    _ctx = ctx;
    final saved = await _store.loadTrack();
    _track = TrackRecorder(initial: saved?.$1 ?? const [], initialLengthM: saved?.$2 ?? 0);
    _waypoints = await _store.loadWaypoints();
    _zones = await _store.loadZones();
    _publishWaypoints();
    _publishZones();
    _publishTrack();

    _listenGps();
    _saveTimer = Timer.periodic(saveEvery, (_) => _flush());
    _subs
      ..add(ctx.bus.on<EnergyModeChanged>().listen((_) => _listenGps()))
      ..add(ctx.bus.on<MarkWaypoint>().listen(_mark))
      ..add(
        ctx.bus.on<RemoveWaypoint>().listen((c) {
          _waypoints = [..._waypoints.where((w) => w.id != c.id)];
          _store.saveWaypoints(_waypoints);
          _publishWaypoints();
        }),
      )
      ..add(
        ctx.bus.on<SaveZone>().listen((c) {
          if (c.zone.ring.length < 3) return;
          final i = _zones.indexWhere((z) => z.id == c.zone.id);
          _zones = i < 0 ? [..._zones, c.zone] : ([..._zones]..[i] = c.zone);
          _store.saveZones(_zones);
          _publishZones();
        }),
      )
      ..add(
        ctx.bus.on<RemoveZone>().listen((c) {
          _zones = [..._zones.where((z) => z.id != c.id)];
          _store.saveZones(_zones);
          _publishZones();
        }),
      )
      ..add(
        ctx.bus.on<ClearTrack>().listen((_) {
          _track.clear();
          final f = _last;
          if (f != null) _track.add(f.point, f.accuracyM);
          _dirty = true;
          _publishTrack();
        }),
      );
  }

  void _listenGps() {
    final ctx = _ctx!;
    _gps?.cancel();
    _gps = _location.positions(saver: ctx.energyMode.value == EnergyMode.saver).listen((f) {
      _last = f;
      ctx.bus.publish(
        LocationFix(
          source: id,
          at: ctx.now(),
          point: f.point,
          accuracyM: f.accuracyM,
          altitudeM: f.altitudeM,
          speedMps: f.speedMps,
        ),
      );
      if (_track.add(f.point, f.accuracyM)) {
        _dirty = true;
        _publishTrack();
      }
    });
  }

  void _mark(MarkWaypoint c) {
    final point = c.point ?? _last?.point;
    if (point == null) return; // la interfaz no ofrece marcar sin posición
    final ctx = _ctx!;
    final name = (c.name?.trim().isNotEmpty ?? false) ? c.name!.trim() : names[c.kind]!;
    final w = Waypoint(
      id: c.id ?? Waypoint.newId(ctx.now()),
      kind: c.kind,
      name: name.length > 32 ? name.substring(0, 32) : name,
      point: point,
      at: ctx.now(),
      note: c.note.trim(),
    );
    // Un solo campamento: es la "base" a la que volver.
    _waypoints = [
      ..._waypoints.where((x) => x.id != w.id && !(c.kind == WaypointKind.camp && x.kind == WaypointKind.camp)),
      w,
    ];
    _store.saveWaypoints(_waypoints);
    _publishWaypoints();
  }

  void _publishWaypoints() =>
      _ctx!.bus.publish(WaypointsChanged(source: id, at: _ctx!.now(), waypoints: List.unmodifiable(_waypoints)));

  void _publishZones() => _ctx!.bus.publish(ZonesChanged(source: id, at: _ctx!.now(), zones: List.unmodifiable(_zones)));

  void _publishTrack() =>
      _ctx!.bus.publish(TrackChanged(source: id, at: _ctx!.now(), points: _track.points, lengthM: _track.lengthM));

  Future<void> _flush() async {
    if (!_dirty) return;
    _dirty = false;
    await _store.saveTrack(_track.points, _track.lengthM);
  }

  @override
  Future<void> stop() async {
    await _gps?.cancel();
    _gps = null;
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    _saveTimer?.cancel();
    await _flush();
  }
}

class GeolocatorSource implements LocationSource {
  @override
  Future<Availability> availability() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return const Availability.unavailable('Activa la ubicación (GPS) del móvil.');
    }
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    return switch (p) {
      LocationPermission.denied => const Availability.unavailable('Sin permiso de ubicación.'),
      LocationPermission.deniedForever => const Availability.unavailable(
        'Permiso de ubicación denegado: actívalo en los ajustes del móvil.',
      ),
      _ => const Availability.ok(),
    };
  }

  @override
  Stream<RawFix> positions({required bool saver}) {
    final accuracy = saver ? LocationAccuracy.medium : LocationAccuracy.high;
    final distance = saver ? 20 : 5;
    final LocationSettings settings = Platform.isAndroid
        ? AndroidSettings(
            accuracy: accuracy,
            distanceFilter: distance,
            intervalDuration: saver ? const Duration(seconds: 30) : const Duration(seconds: 5),
          )
        : Platform.isIOS
        ? AppleSettings(
            accuracy: accuracy,
            distanceFilter: distance,
            activityType: ActivityType.fitness,
            pauseLocationUpdatesAutomatically: false,
            allowBackgroundLocationUpdates: true,
            showBackgroundLocationIndicator: true,
          )
        : LocationSettings(accuracy: accuracy, distanceFilter: distance);
    return Geolocator.getPositionStream(locationSettings: settings).map(
      (p) => (
        point: GeoPoint(p.latitude, p.longitude),
        accuracyM: p.accuracy,
        altitudeM: p.altitude == 0 ? null : p.altitude,
        speedMps: p.speed < 0 ? null : p.speed,
      ),
    );
  }
}

class _PrefsNavStore implements NavStore {
  static const _trackKey = 'nav.track';
  static const _wpKey = 'nav.waypoints';
  static const _zonesKey = 'nav.zones';

  // Cifrados en el móvil: dicen dónde has estado y dónde duermes.
  static final _s = SealedPrefsStore.device;

  @override
  Future<(List<GeoPoint>, double)?> loadTrack() async {
    final s = await _s.read(_trackKey);
    return s == null ? null : NavCodec.decodeTrack(s);
  }

  @override
  Future<void> saveTrack(List<GeoPoint> points, double lengthM) =>
      _s.write(_trackKey, NavCodec.encodeTrack(points, lengthM));

  @override
  Future<List<Waypoint>> loadWaypoints() async {
    final s = await _s.read(_wpKey);
    return s == null ? const [] : NavCodec.decodeWaypoints(s);
  }

  @override
  Future<void> saveWaypoints(List<Waypoint> w) => _s.write(_wpKey, NavCodec.encodeWaypoints(w));

  @override
  Future<List<MapZone>> loadZones() async {
    final s = await _s.read(_zonesKey);
    return s == null ? const [] : NavCodec.decodeZones(s);
  }

  @override
  Future<void> saveZones(List<MapZone> z) => _s.write(_zonesKey, NavCodec.encodeZones(z));
}
