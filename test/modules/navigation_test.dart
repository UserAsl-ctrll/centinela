import 'dart:async';

import 'package:centinela/core/events.dart';
import 'package:centinela/core/geo.dart';
import 'package:centinela/core/module.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/modules/intel/intel_module.dart';
import 'package:centinela/modules/navigation/navigation_module.dart';
import 'package:centinela/modules/navigation/track.dart';
import 'package:flutter_test/flutter_test.dart';

const madrid = GeoPoint(40.4168, -3.7038);
const toledo = GeoPoint(39.8628, -4.0273);

/// Desplaza [m] metros hacia el norte.
GeoPoint north(GeoPoint p, double m) => GeoPoint(p.lat + m / 111195, p.lon);

class _FakeGps implements LocationSource {
  final ctl = StreamController<RawFix>.broadcast();
  bool? lastSaver;
  @override
  Future<Availability> availability() async => const Availability.ok();
  @override
  Stream<RawFix> positions({required bool saver}) {
    lastSaver = saver;
    return ctl.stream;
  }

  void fix(GeoPoint p, [double acc = 5]) => ctl.add((point: p, accuracyM: acc, altitudeM: null, speedMps: null));
}

class _MemStore implements NavStore {
  (List<GeoPoint>, double)? track;
  List<Waypoint> wps = [];
  @override
  Future<(List<GeoPoint>, double)?> loadTrack() async => track;
  @override
  Future<void> saveTrack(List<GeoPoint> p, double l) async => track = (p, l);
  @override
  Future<List<Waypoint>> loadWaypoints() async => wps;
  @override
  Future<void> saveWaypoints(List<Waypoint> w) async => wps = w;
  List<MapZone> zones = [];
  @override
  Future<List<MapZone>> loadZones() async => zones;
  @override
  Future<void> saveZones(List<MapZone> z) async => zones = z;
}

void main() {
  group('Geo', () {
    test('distancia y rumbo Madrid → Toledo', () {
      expect(Geo.distanceM(madrid, toledo), closeTo(67000, 1500));
      final b = Geo.bearingDeg(madrid, toledo);
      expect(b, inInclusiveRange(200, 220)); // hacia el SSO
      expect(Geo.compass(b), 'SO');
      expect(Geo.compass(0), 'N');
      expect(Geo.compass(359), 'N');
    });

    test('tiempo andando: 4 km/h y un 30 % más que la línea recta', () {
      expect(Geo.walkMinutes(4000), 78);
    });
  });

  group('TrackRecorder', () {
    test('ignora lo impreciso y lo que no se mueve', () {
      final t = TrackRecorder();
      expect(t.add(madrid, 5), isTrue);
      expect(t.add(north(madrid, 4), 5), isFalse); // ruido de estar quieto
      expect(t.add(north(madrid, 100), 80), isFalse); // GPS impreciso
      expect(t.add(north(madrid, 50), 5), isTrue);
      expect(t.points.length, 2);
      expect(t.lengthM, closeTo(50, 0.5));
    });

    test('con demasiados puntos aclara, conserva el último y la distancia andada', () {
      final t = TrackRecorder(maxPoints: 100);
      for (var i = 0; i <= 150; i++) {
        t.add(north(madrid, i * 20.0), 5);
      }
      expect(t.points.length, lessThanOrEqualTo(100));
      expect(t.points.last, north(madrid, 3000));
      expect(t.lengthM, closeTo(3000, 2));
    });

    test('guardado compacto: ida y vuelta con ~1 m de precisión', () {
      final pts = [madrid, toledo, const GeoPoint(-33.8688, 151.2093)];
      final s = NavCodec.encodeTrack(pts, 1234);
      final (back, len) = NavCodec.decodeTrack(s)!;
      expect(len, 1234);
      for (var i = 0; i < pts.length; i++) {
        expect(Geo.distanceM(back[i], pts[i]), lessThan(1.5));
      }
      expect(NavCodec.decodeTrack('basura'), isNull);
      final w = [Waypoint(id: 'a', kind: WaypointKind.water, name: 'Fuente', point: madrid, at: DateTime(2026))];
      expect(NavCodec.decodeWaypoints(NavCodec.encodeWaypoints(w)).single.kind, WaypointKind.water);
      expect(NavCodec.decodeWaypoints('{roto'), isEmpty);
    });
  });

  group('NavigationModule', () {
    late _FakeGps gps;
    late _MemStore store;
    late ModuleHost host;

    setUp(() async {
      gps = _FakeGps();
      store = _MemStore();
      host = ModuleHost(
        modules: [
          IntelModule(),
          NavigationModule(location: gps, store: store),
        ],
      );
      await host.startAll();
    });

    tearDown(() => host.dispose());

    test('publica posición y camino; marca puntos en la posición actual', () async {
      gps
        ..fix(madrid)
        ..fix(north(madrid, 200));
      await pumpEventQueue();
      expect(host.blackboard.latest<LocationFix>()!.point, north(madrid, 200));
      expect(host.blackboard.latest<TrackChanged>()!.points.length, 2);

      host.bus.publish(MarkWaypoint(source: 'ui', at: DateTime.now(), kind: WaypointKind.camp));
      host.bus.publish(MarkWaypoint(source: 'ui', at: DateTime.now(), kind: WaypointKind.camp, name: 'Base 2'));
      host.bus.publish(MarkWaypoint(source: 'ui', at: DateTime.now(), kind: WaypointKind.water));
      await pumpEventQueue();
      final wps = host.blackboard.latest<WaypointsChanged>()!.waypoints;
      expect(wps.map((w) => w.name), ['Base 2', 'Agua']); // un solo campamento
      expect(store.wps.length, 2);
      // Los estados grandes no acumulan historial en la pizarra.
      expect(host.blackboard.recent<TrackChanged>().length, 1);
    });

    test('zonas: se guardan, se cambian y se borran; un sitio se cambia sin repetirse', () async {
      final now = DateTime.now();
      const ring = [GeoPoint(40, -3), GeoPoint(40.1, -3), GeoPoint(40.1, -3.1)];
      MapZone zone(String name, {List<GeoPoint> r = ring}) =>
          MapZone(id: 'z', kind: WaypointKind.danger, name: name, ring: r, at: now);
      host.bus
        ..publish(SaveZone(source: 'ui', at: now, zone: zone('Uno')))
        ..publish(SaveZone(source: 'ui', at: now, zone: zone('Dos')))
        ..publish(SaveZone(source: 'ui', at: now, zone: zone('Mal', r: const [])))
        ..publish(MarkWaypoint(source: 'ui', at: now, kind: WaypointKind.friend, name: 'Ana', point: madrid, id: 'a'))
        ..publish(MarkWaypoint(source: 'ui', at: now, kind: WaypointKind.friend, name: 'Ana B', point: madrid, id: 'a', note: ' 2.º '));
      await pumpEventQueue();
      expect(host.blackboard.latest<ZonesChanged>()!.zones.single.name, 'Dos');
      expect(store.zones.single.name, 'Dos');
      final w = host.blackboard.latest<WaypointsChanged>()!.waypoints.single;
      expect((w.name, w.note), ('Ana B', '2.º'));
      host.bus.publish(RemoveZone(source: 'ui', at: now, id: 'z'));
      await pumpEventQueue();
      expect(store.zones, isEmpty);
    });

    test('borrar punto y empezar camino nuevo', () async {
      gps
        ..fix(madrid)
        ..fix(north(madrid, 100));
      host.bus.publish(MarkWaypoint(source: 'ui', at: DateTime.now(), kind: WaypointKind.vehicle));
      await pumpEventQueue();
      final id = host.blackboard.latest<WaypointsChanged>()!.waypoints.single.id;
      host.bus
        ..publish(RemoveWaypoint(source: 'ui', at: DateTime.now(), id: id))
        ..publish(ClearTrack(source: 'ui', at: DateTime.now()));
      await pumpEventQueue();
      expect(host.blackboard.latest<WaypointsChanged>()!.waypoints, isEmpty);
      expect(host.blackboard.latest<TrackChanged>()!.points.length, 1); // arranca donde estás
      expect(host.blackboard.latest<TrackChanged>()!.lengthM, 0);
    });

    test('modo ahorro reconfigura el GPS', () async {
      expect(gps.lastSaver, isFalse);
      host.setEnergyMode(EnergyMode.saver);
      await pumpEventQueue();
      expect(gps.lastSaver, isTrue);
    });

    test('al parar guarda el camino', () async {
      gps
        ..fix(madrid)
        ..fix(north(madrid, 300));
      await pumpEventQueue();
      await host.stopAll();
      expect(store.track!.$1.length, 2);
      expect(store.track!.$2, closeTo(300, 1));
    });

    test('inteligencia: lejos del campamento y con poca batería → vuelve ya', () async {
      host.bus.publish(MarkWaypoint(source: 'ui', at: DateTime.now(), kind: WaypointKind.camp, point: madrid));
      host.bus.publish(
        BatteryForecast(source: 'energy', at: DateTime.now(), level: 30, percentPerHour: 20, minutesToEmpty: 90),
      );
      gps.fix(north(madrid, 1000)); // 1 km: 20 min andando, sobra batería
      await pumpEventQueue();
      expect(host.blackboard.recent<Alert>().where((a) => a.ruleId.startsWith('return')), isEmpty);

      gps.fix(north(madrid, 5000)); // 5 km: ≈ 98 min > 80 % de 90 min
      await pumpEventQueue();
      // Usa la hora real: al atardecer también salta el aviso de luz. Aquí
      // solo importa el de la batería.
      final a = host.blackboard.recent<Alert>().lastWhere((a) => a.ruleId.startsWith('return'));
      expect(a.ruleId, 'return_critical');
      expect(a.title, 'Vuelve ya a Campamento');
      expect(a.body, contains('rumbo S'));
    });
  });
}
