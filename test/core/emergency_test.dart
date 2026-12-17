import 'dart:async';
import 'dart:io';

import 'package:centinela/app/map/nearby_help.dart';
import 'package:centinela/app/map/world_map.dart';
import 'package:centinela/app/screens/emergency_card.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/emergency.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/module.dart';
import 'package:centinela/modules/emergency/emergency_module.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Los datos reales que lleva la app (tool/emergency/build_emergency.py).
final directory = EmergencyDirectory.parse(
  File('assets/emergency/paises.bin').readAsBytesSync(),
  File('assets/emergency/numeros.json').readAsStringSync(),
);

class _Memory implements CountryMemory {
  _Memory([this.cc]);
  String? cc;
  @override
  Future<String?> load() async => cc;
  @override
  Future<void> save(String cc) async => this.cc = cc;
}

void main() {
  group('país y número sin conexión', () {
    final cases = {
      'Madrid': (const GeoPoint(40.4168, -3.7038), 'es', '112'),
      'París': (const GeoPoint(48.8566, 2.3522), 'fr', '112'),
      'Nueva York': (const GeoPoint(40.7128, -74.006), 'us', '911'),
      'Londres': (const GeoPoint(51.5074, -0.1278), 'gb', '999'),
      'Sídney': (const GeoPoint(-33.8688, 151.2093), 'au', '000'),
      'Tokio': (const GeoPoint(35.6762, 139.6503), 'jp', '119'),
      'Ciudad de México': (const GeoPoint(19.4326, -99.1332), 'mx', '911'),
      'Rabat': (const GeoPoint(34.0209, -6.8416), 'ma', '15'),
      'Basilea': (const GeoPoint(47.5596, 7.5886), 'ch', '112'),
      'Andorra la Vella': (const GeoPoint(42.5063, 1.5218), 'ad', '112'),
      'Ceuta': (const GeoPoint(35.8894, -5.3213), 'es', '112'),
      'Melilla': (const GeoPoint(35.2923, -2.9381), 'es', '112'),
      'Gibraltar': (const GeoPoint(36.1408, -5.3536), 'gi', '112'),
      'Mónaco': (const GeoPoint(43.7384, 7.4246), 'mc', '112'),
      'Buenos Aires': (const GeoPoint(-34.6037, -58.3816), 'ar', '911'),
    };
    for (final MapEntry(key: name, value: (p, cc, number)) in cases.entries) {
      test(name, () {
        final c = directory.at(p);
        expect(c.countryCode, cc);
        expect(c.number, number);
      });
    }

    test('en el mar cerca de la costa vale el país más cercano; en alta mar, el 112', () {
      expect(directory.countryAt(const GeoPoint(36.65, -2.10)), 'es'); // ~10 km frente a Cabo de Gata
      final ocean = directory.at(const GeoPoint(35, -40)); // Atlántico
      expect(ocean.known, isFalse);
      expect(ocean.number, '112');
      expect(ocean.reaches, 'gsm');
    });

    test('con números por servicio, el principal llega a la ambulancia y los demás se ofrecen aparte', () {
      final jp = directory.forCountry('jp');
      expect(jp.reaches, 'ambulancia');
      expect(jp.others, [('Policía', '110')]);
      expect(directory.forCountry('es').others, isEmpty);
      expect(directory.forCountry('es').country, 'España');
    });

    test('todo país con frontera tiene número, y todo número son 2 a 5 cifras', () {
      for (final cc in ['es', 'pt', 'fr', 'de', 'it', 'us', 'ca', 'br', 'cn', 'in', 'ru', 'za', 'nz']) {
        expect(directory.forCountry(cc).known, isTrue, reason: cc);
      }
      final json = File('assets/emergency/numeros.json').readAsStringSync();
      for (final m in RegExp(r'"(?:n|policia|ambulancia|bomberos)":"([^"]*)"').allMatches(json)) {
        expect(m.group(1), matches(RegExp(r'^\d{2,5}$')));
      }
    });
  });

  group('módulo', () {
    late EventBus bus;
    late List<EmergencyInfo> seen;
    late StreamSubscription<EmergencyInfo> sub;
    var now = DateTime.utc(2026, 12, 17, 10);

    ModuleContext ctx() => ModuleContext(
      bus: bus,
      blackboard: Blackboard(bus),
      energyMode: ValueNotifier(EnergyMode.patrol),
      clock: () => now,
    );

    setUp(() {
      bus = EventBus();
      seen = [];
      sub = bus.on<EmergencyInfo>().listen(seen.add);
    });
    tearDown(() async {
      await sub.cancel();
      await bus.dispose();
    });

    Future<void> fix(GeoPoint p) async {
      bus.publish(LocationFix(source: 't', at: now, point: p, accuracyM: 10));
      await pumpEventQueue();
    }

    test('arranca con el país de la última vez y lo confirma con el GPS', () async {
      final memory = _Memory('es');
      final m = EmergencyModule(load: () async => directory, memory: memory);
      await m.start(ctx());
      await pumpEventQueue();
      expect(seen.single.fromMemory, isTrue);
      expect(seen.single.contact.number, '112');

      await fix(const GeoPoint(40.4168, -3.7038)); // Madrid
      expect(seen.length, 2);
      expect(seen.last.fromMemory, isFalse);

      // Al cruzar a Francia cambia; quieto en Francia, no repite.
      now = now.add(const Duration(hours: 1));
      await fix(const GeoPoint(42.70, 2.89)); // Perpiñán
      expect(seen.last.contact.countryCode, 'fr');
      expect(memory.cc, 'fr');
      final count = seen.length;
      await fix(const GeoPoint(42.701, 2.891));
      now = now.add(const Duration(hours: 1));
      await fix(const GeoPoint(42.71, 2.90));
      expect(seen.length, count);

      // En alta mar se queda Francia.
      now = now.add(const Duration(hours: 1));
      await fix(const GeoPoint(40, 5));
      expect(seen.length, count);
      await m.stop();
    });

    test('sin memoria ni GPS ofrece el 112', () async {
      final m = EmergencyModule(load: () async => directory, memory: _Memory());
      await m.start(ctx());
      await pumpEventQueue();
      expect(seen.single.contact.known, isFalse);
      expect(seen.single.contact.number, '112');
      await m.stop();
    });
  });

  group('lo más cercano', () {
    final pack = WorldMap.parse(File('test/fixtures/cabo_de_gata.cwp').readAsBytesSync());

    test('el paquete trae hospitales y farmacias con su posición dentro de la zona', () {
      final points = pack.emergencyPoints;
      expect(points.where((p) => p.kind == MapKind.pharmacy), isNotEmpty);
      expect(points.where((p) => p.kind == MapKind.hospital), isNotEmpty);
      final info = pack.info!;
      for (final p in points) {
        expect(info.covers(p.point), isTrue, reason: p.name);
      }
    });

    test('uno por tipo, el hospital primero, con distancia y rumbo', () {
      const sanJose = GeoPoint(36.765, -2.105);
      final help = NearbyHelp.nearest([pack], sanJose);
      expect(help.first.point.kind, MapKind.hospital);
      expect(help.map((h) => h.point.kind).toSet().length, help.length);
      for (final h in help) {
        expect(h.distanceM, lessThan(NearbyHelp.maxKm * 1000));
        expect(h.where, matches(RegExp(r'^[\d,]+ k?m al (N|NE|E|SE|S|SO|O|NO)$')));
      }
      expect(NearbyHelp.nearest([pack], const GeoPoint(40.4, -3.7)), isEmpty); // Madrid: fuera de alcance
    });
  });

  group('tarjeta', () {
    setUp(() => Ui.use(Palette.light));

    Future<List<String>> pump(WidgetTester tester, EmergencyInfo? info, {List<NearbyHelp> help = const []}) async {
      final calls = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: EmergencyCard(info: info, help: help, hasFix: true, onCall: calls.add),
            ),
          ),
        ),
      );
      return calls;
    }

    testWidgets('muestra el número del país y llama al pulsar', (tester) async {
      final info = EmergencyInfo(source: 't', at: DateTime(2026), contact: directory.forCountry('jp'));
      final calls = await pump(tester, info);
      expect(find.text('JAPÓN'), findsOneWidget);
      expect(find.text('119'), findsOneWidget);
      await tester.tap(find.text('Llamar al 119'));
      await tester.tap(find.text('Policía 110'));
      expect(calls, ['119', '110']);
      expect(find.textContaining('Descarga el mapa de tu zona'), findsOneWidget);
    });

    testWidgets('sin país conocido ofrece el 112', (tester) async {
      await pump(tester, null);
      expect(find.text('PAÍS SIN IDENTIFICAR'), findsOneWidget);
      expect(find.text('Llamar al 112'), findsOneWidget);
    });
  });
}
