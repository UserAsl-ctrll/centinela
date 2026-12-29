import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:centinela/app/map/map_packs.dart';
import 'package:centinela/app/map/map_screen.dart';
import 'package:centinela/app/map/map_tiles.dart';
import 'package:centinela/app/map/map_view.dart';
import 'package:centinela/app/sat/photo_tiles.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/atlas.dart';
import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/geo.dart';
import 'package:centinela/modules/intel/rules.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Hace de módulo de navegación: guarda lo que se le manda.
class _Nav {
  _Nav(this.bus) {
    bus.on<MarkWaypoint>().listen((c) {
      points = [
        ...points.where((w) => w.id != c.id),
        Waypoint(id: c.id!, kind: c.kind, name: c.name!, point: c.point!, at: c.at, note: c.note),
      ];
      bus.publish(WaypointsChanged(source: 'nav', at: c.at, waypoints: points));
    });
    bus.on<RemoveWaypoint>().listen((c) {
      points = [...points.where((w) => w.id != c.id)];
      bus.publish(WaypointsChanged(source: 'nav', at: c.at, waypoints: points));
    });
    bus.on<SaveZone>().listen((c) {
      zones = [...zones.where((z) => z.id != c.zone.id), c.zone];
      bus.publish(ZonesChanged(source: 'nav', at: c.at, zones: zones));
    });
  }
  final EventBus bus;
  var points = <Waypoint>[];
  var zones = <MapZone>[];
}

void main() {
  const home = GeoPoint(50.8467, 4.3525);
  final now = DateTime(2026, 12, 29, 12);
  final book = AerialBook.parse(File('assets/mapa/fuentes.json').readAsStringSync());

  Future<(_Nav, List<(String, String)>)> open(WidgetTester t, {Uint8List? file, bool gps = true}) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(824, 1830);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    StreetTiles.source = Streets.source('https://tiles.openfreemap.org/planet/v/{z}/{x}/{y}.pbf');
    final bus = EventBus();
    final board = Blackboard(bus);
    final nav = _Nav(bus);
    final sent = <(String, String)>[];
    final packs = MapPacks(dir: () async => null);
    final cache = TileCache(dir: () async => null, fetch: (_) async => throw const TileError('sin red'));
    if (gps) bus.publish(LocationFix(source: 'gps', at: now, point: home, accuracyM: 8));
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: MapScreen(
          board: board,
          bus: bus,
          now: () => now,
          book: book,
          packs: packs,
          images: TileImages(packs: packs, cache: cache),
          streets: StreetTiles(packs: packs, cache: cache),
          start: (home, 16),
          pickFile: () async => file,
          shareFile: (n, s) async => sent.add((n, s)),
          freeMb: () async => 20000,
        ),
      ),
    );
    await t.pump();
    return (nav, sent);
  }

  /// Un toque suelto: el mapa espera por si viene otro (doble toque: acercar).
  Future<void> touch(WidgetTester t, Offset o) async {
    await t.tapAt(o);
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
  }

  Offset center(WidgetTester t) => t.getCenter(find.byKey(const Key('mapa')));

  testWidgets('pulsación larga: marca a un amigo donde se toca, con su nota', (t) async {
    final (nav, _) = await open(t);
    await t.longPressAt(center(t) + const Offset(0, -80));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(ChoiceChip, 'Amigos y familia'));
    await t.enterText(find.byKey(const Key('marca-nombre')), 'Casa de Ana');
    await t.enterText(find.byKey(const Key('marca-nota')), 'Tercero B');
    await t.ensureVisible(find.text('Guardar'));
    await t.tap(find.text('Guardar'));
    await t.pumpAndSettle();
    final w = nav.points.single;
    expect((w.kind, w.name, w.note), (WaypointKind.friend, 'Casa de Ana', 'Tercero B'));
    expect(Geo.distanceM(w.point, home), inInclusiveRange(80, 160)); // 80 px a zoom 16, hacia el norte
    expect(w.point.lat, greaterThan(home.lat));

    // Al tocarla: a cuánto está, y se puede borrar y deshacer.
    await touch(t, center(t) + const Offset(0, -80));
    expect(find.text('Casa de Ana'), findsOneWidget);
    expect(find.text('Tercero B'), findsOneWidget);
    expect(find.textContaining('min andando'), findsOneWidget);
    await t.tap(find.text('Borrar'));
    await t.pump();
    expect(nav.points, isEmpty);
    await t.tap(find.text('Deshacer'));
    await t.pumpAndSettle();
    expect(nav.points.single.name, 'Casa de Ana');
  });

  testWidgets('dibujar una zona de peligro con tres toques', (t) async {
    final (nav, _) = await open(t);
    await t.tap(find.text('Marcar'));
    await t.pumpAndSettle();
    await t.tap(find.text('Una zona'));
    await t.pumpAndSettle();
    for (final o in const [Offset(-90, -200), Offset(90, -200), Offset(0, -40)]) {
      await touch(t, center(t) + o);
    }
    expect(find.textContaining('Zona de '), findsOneWidget);
    await t.tap(find.text('Siguiente'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('marca-nombre')), 'Fábrica');
    await t.ensureVisible(find.text('Guardar'));
    await t.tap(find.text('Guardar'));
    await t.pumpAndSettle();
    final z = nav.zones.single;
    expect((z.kind, z.name, z.ring.length), (WaypointKind.danger, 'Fábrica', 3));
    // Tocar dentro la abre.
    await touch(t, center(t) + const Offset(-30, -170));
    expect(find.text('Fábrica'), findsOneWidget);
  });

  testWidgets('un círculo alrededor del centro', (t) async {
    final (nav, _) = await open(t);
    await t.tap(find.text('Marcar'));
    await t.pumpAndSettle();
    await t.tap(find.text('Una zona'));
    await t.pumpAndSettle();
    await t.tap(find.text('Hacer un círculo'));
    await t.pumpAndSettle();
    expect(find.textContaining('Círculo de'), findsOneWidget);
    await t.tap(find.text('Siguiente'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Guardar'));
    await t.tap(find.text('Guardar'));
    await t.pumpAndSettle();
    expect(Geo.distanceM(Areas.center(nav.zones.single.ring), home), lessThan(3));
  });

  testWidgets('descargar: dice lo que pesa y no deja bajar medio país', (t) async {
    await open(t);
    await t.tap(find.byTooltip('Mapas en el móvil'));
    await t.pumpAndSettle();
    await t.tap(find.text('Descargar una zona'));
    await t.pumpAndSettle();
    expect(find.textContaining('Unos '), findsOneWidget);
    expect(find.textContaining('libres'), findsOneWidget);
    await t.tap(find.text('20 km'));
    await t.pumpAndSettle();
    expect(find.textContaining('Demasiado grande'), findsOneWidget);
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Descargar')).onPressed, isNull);
    await t.tap(find.text('Detalle alto'));
    await t.pumpAndSettle();
    expect(find.textContaining('Demasiado grande'), findsNothing);
  });

  testWidgets('enviar mis marcas y traerlas en otro móvil', (t) async {
    final (nav, sent) = await open(t);
    nav.bus
      ..publish(MarkWaypoint(source: 't', at: now, kind: WaypointKind.water, name: 'Fuente', point: home, id: 'a'))
      ..publish(
        SaveZone(
          source: 't',
          at: now,
          zone: MapZone(id: 'z', kind: WaypointKind.food, name: 'Huerto', ring: Areas.circle(home, 200), at: now),
        ),
      );
    await t.pumpAndSettle();
    await t.tap(find.text('Sitios'));
    await t.pumpAndSettle();
    expect(find.text('Fuente'), findsOneWidget);
    await t.tap(find.text('Enviar mis marcas'));
    await t.pumpAndSettle();
    final (name, text) = sent.single;
    expect(name, endsWith('.geojson'));

    await t.pumpWidget(const SizedBox());
    final (other, _) = await open(t, file: Uint8List.fromList(utf8.encode(text)));
    for (var i = 0; i < 2; i++) {
      await t.tap(find.text('Sitios'));
      await t.pumpAndSettle();
      if (find.text('Traer marcas de un archivo').evaluate().isEmpty) {
        await t.tap(find.text('Mis marcas'));
        await t.pumpAndSettle();
      }
      await t.tap(find.text('Traer marcas de un archivo'));
      await t.pumpAndSettle();
      // La segunda vez no las repite.
      expect((other.points.length, other.zones.length), (1, 1));
    }
    expect(other.zones.single.name, 'Huerto');
  });

  testWidgets('sin GPS lo dice, no falla', (t) async {
    await open(t, gps: false);
    await t.tap(find.byTooltip('Dónde estoy'));
    await t.pump();
    expect(find.textContaining('Aún no sé dónde estás'), findsOneWidget);
    await t.pump(const Duration(seconds: 7));
    expect(find.textContaining('Aún no sé dónde estás'), findsNothing);
  });

  testWidgets('con la letra muy grande, todo cabe', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await open(t);
    await t.tap(find.text('Marcar'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Una zona'));
    await t.tap(find.text('Una zona'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  test('el cuadrado de la descarga: donde estabas mirando y del tamaño pedido', () {
    final c = MapCamera()..size = const Size(400, 900);
    for (final km in [1.0, 5.0, 20.0]) {
      c.fitFrame(km * 1000, center: home);
      final b = c.frame(km * 1000);
      expect(Geo.distanceM(b.center, home), lessThan(20));
      final px = c.at(GeoPoint(b.north, b.east)) - c.at(GeoPoint(b.south, b.west));
      expect(px.dx, closeTo(328, 3)); // el 82 % del ancho
      expect(c.at(GeoPoint(b.south, b.west)).dy, lessThan(900 * .56), reason: 'el panel no lo tapa');
    }
  });

  test('un borde de país, recortado a la pantalla', () {
    const screen = Rect.fromLTWH(0, 0, 400, 800);
    const far = [Offset(-1e7, -1e7), Offset(200, -1e7), Offset(200, 1e7), Offset(-1e7, 1e7)];
    final r = cropRing(far, screen);
    expect(r, hasLength(4));
    expect(r.every((o) => o.dx > -.01 && o.dx < 200.01 && o.dy > -.01 && o.dy < 800.01), isTrue);
    expect(cropRing(const [Offset(900, 0), Offset(1000, 0), Offset(1000, 90)], screen), isEmpty);
  });

  test('avisa al entrar en una zona de peligro, una vez', () async {
    final bus = EventBus();
    final board = Blackboard(bus);
    final rule = DangerZoneRule();
    bus.publish(
      ZonesChanged(
        source: 't',
        at: now,
        zones: [
          MapZone(id: 'p', kind: WaypointKind.danger, name: 'Fábrica', ring: Areas.circle(home, 100), at: now),
          MapZone(id: 'h', kind: WaypointKind.food, name: 'Huerto', ring: Areas.circle(home, 500), at: now),
        ],
      ),
    );
    await Future<void>.delayed(Duration.zero);
    Alert? at(double lat, {double acc = 10}) =>
        rule.evaluate(LocationFix(source: 'gps', at: now, point: GeoPoint(lat, home.lon), accuracyM: acc), board, now);
    expect(at(home.lat + .01), isNull);
    expect(at(home.lat, acc: 400), isNull, reason: 'un GPS tan malo no dice dónde estás');
    expect(at(home.lat)!.title, 'Has entrado en «Fábrica»');
    expect(at(home.lat), isNull, reason: 'ya estaba dentro');
    expect(at(home.lat + .01), isNull);
    expect(at(home.lat), isNotNull, reason: 'ha salido y vuelve a entrar');
  });
}
